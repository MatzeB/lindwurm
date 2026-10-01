"""Expand llvm.load.relative in generic MIR before scalar legalization.

The signed i32 displacement is relative to the base pointer, not the entry
address. The intrinsic's integer suffix describes the byte index into the
table. The replacement load inherits the call's state dependencies; LLVM IR
and its metadata references remain unchanged.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.types import IntegerType, PointerType
from mir.mistate import type_state

from . import generic_ops as ops
from . import matchers as g
from .rewrite import emit_before, input_state


def _index(anchor: Operation, value: Value, index_type: IntegerType) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    if typ == index_type:
        return value
    name = ops.I_SExt if typ.bits < index_type.bits else ops.I_Trunc
    return emit_before(anchor, name, index_type, (value,)).results[0]


def rewrite_relative_load(call: Operation, layout: DataLayout) -> bool:
    """Replace a relative-load call with pointer adds and a stateful i32 load."""
    if call.name is not ops.I_Call:
        return False
    target = g.payload(call.operands[0].value)
    if not isinstance(target, Function) or not (target.name or "").startswith(
        "llvm.load.relative."
    ):
        return False
    arguments = g.call_arguments(call)
    offset_type = g.value_type(arguments[1]) if len(arguments) == 2 else None
    if (
        len(arguments) != 2
        or g.value_type(arguments[0]) != PointerType(0)
        or g.attr(call, "function_type").return_type != g.value_type(arguments[0])
        or not isinstance(offset_type, IntegerType)
        or target.name != f"llvm.load.relative.i{offset_type.bits}"
        or g.attr(call, "function_type").variable_arguments
        or g.attr(call, "bundles")
    ):
        raise ValueError(f"Invalid relative-load intrinsic {target.name}")
    base, offset = arguments
    index_type = IntegerType(layout.index_size_bits())
    pointer_type = g.value_type(base)
    address = emit_before(
        call, ops.I_PtrAdd, pointer_type, (base, _index(call, offset, index_type))
    )
    load = emit_before(
        call,
        ops.I_Load,
        IntegerType(32),
        (address.results[0],),
        align=4,
        metadata=[
            (key, node) for key, node in g.attr(call, "metadata") if key == "dbg"
        ],
    )
    load.add_operand(input_state(call))
    state = load.add_result(type_state)
    result = emit_before(
        call,
        ops.I_PtrAdd,
        pointer_type,
        (base, _index(call, load.results[0], index_type)),
    ).results[0]
    for old in call.results:
        replace_uses_with(old, state if old.type is type_state else result)
    invalidate_operation(call)
    return True
