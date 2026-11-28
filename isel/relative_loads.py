"""Expand llvm.load.relative in generic MIR before scalar legalization.

The signed i32 displacement is relative to the base pointer, not the entry
address. The intrinsic's integer suffix describes the byte index into the
table. The replacement load inherits the call's state dependencies; LLVM IR
and its metadata references remain unchanged.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import BuiltinCallProperties, CastProperties, LoadProperties
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, PointerType
from mir.mioperation import MIOperationProperties
from mir.mistate import input_state, type_state

from . import generic_ops as ops
from . import matchers as g
from .generic_build import build, build_value


def _index(anchor: Operation, value: Value, index_type: IntegerType) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    if typ == index_type:
        return value
    name = ops.I_SExt if typ.bits < index_type.bits else ops.I_Trunc
    return build_value(anchor.block, name, index_type, (value,), CastProperties())


def rewrite_relative_load(call: Operation, layout: DataLayout) -> bool:
    """Replace a relative-load call with pointer adds and a stateful i32 load."""
    block = call.block
    if call.name is not ops.I_BuiltinCall:
        return False
    target_name = call.props(BuiltinCallProperties).callee_name
    if not target_name.startswith("llvm.load.relative."):
        return False
    arguments = g.call_arguments(call)
    offset_type = g.value_type(arguments[1]) if len(arguments) == 2 else None
    if (
        len(arguments) != 2
        or g.value_type(arguments[0]) != PointerType(0)
        or g.call_properties(call).function_type.return_type
        != g.value_type(arguments[0])
        or not isinstance(offset_type, IntegerType)
        or target_name != f"llvm.load.relative.i{offset_type.bits}"
        or g.call_properties(call).function_type.variable_arguments
        or g.call_properties(call).bundles
    ):
        raise ValueError(f"Invalid relative-load intrinsic {target_name}")
    base, offset = arguments
    index_type = IntegerType(layout.index_size_bits())
    pointer_type = g.value_type(base)
    address = build(
        block,
        I_PtrAdd,
        pointer_type,
        (base, _index(call, offset, index_type)),
        MIOperationProperties(),
    )
    load = build(
        block,
        ops.I_Load,
        IntegerType(32),
        (address.results[0],),
        LoadProperties(align=4),
    )
    load.add_operand(input_state(call))
    state = load.add_result(type_state)
    result = build_value(
        block,
        I_PtrAdd,
        pointer_type,
        (base, _index(call, load.results[0], index_type)),
        MIOperationProperties(),
    )
    for old in call.results:
        replace_uses_with(old, state if old.type is type_state else result)
    invalidate_operation(call)
    return True
