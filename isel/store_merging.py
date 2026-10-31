"""Merge adjacent constant stores in unscheduled generic MIR.

Run after GEP/constant-expression expansion and before scalar legalization.
Only a direct, exclusively used state edge between stores in the same block
can be contracted. This preserves read forks, joins, traps and observations
of either store. The target supplies the maximum access size; only little
endian layouts and equal power-of-two halves are supported.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import MemoryAccessProperties
from isel.rewrite_utils import emit_before
from llvm_ir.constants import ConstantInt
from llvm_ir.data_layout import DataLayout
from llvm_ir.globals import GlobalValue
from llvm_ir.types import IntegerType, PointerType, typ_void
from mir.mifunction import MIFunction
from mir.mistate import input_state, type_state


def base_offset(pointer: Value, layout: DataLayout) -> tuple[Value, int]:
    """Split constant PtrAdd offsets where index arithmetic cannot wrap narrowly."""
    offset = 0
    typ = g.value_type(pointer)
    assert isinstance(typ, PointerType)
    # Adding offsets across a narrow index wrap needs further reasoning.
    if layout.index_size_bits(typ.address_space_id) != layout.pointer_size_bits(
        typ.address_space_id
    ):
        return pointer, 0
    while g.matches(pointer, ops.I_PtrAdd):
        base, amount = g.data_inputs(g.operation(pointer))
        value = g.int_constant(amount)
        if value is None:
            break
        offset += value
        pointer = base
    return pointer, offset


def _mergeable(
    store: Operation, layout: DataLayout
) -> tuple[Value, int, int, int] | None:
    if (
        store.props(MemoryAccessProperties).volatile
        or store.props(MemoryAccessProperties).ordering is not None
    ):
        return None
    value, pointer = g.data_inputs(store)
    typ = g.value_type(value)
    constant = g.int_constant(value)
    if (
        constant is None
        or not isinstance(typ, IntegerType)
        or typ.bits not in (8, 16, 32)
    ):
        return None
    base, offset = base_offset(pointer, layout)
    return base, offset, typ.bits // 8, constant & ((1 << typ.bits) - 1)


def _merge(second: Operation, layout: DataLayout, max_bytes: int) -> bool:
    state = input_state(second)
    if not isinstance(state.owner, Operation) or len(state.uses) != 1:
        return False
    first = state.owner
    if first.name is not ops.I_Store or first.block is not second.block:
        return False
    a, b = _mergeable(first, layout), _mergeable(second, layout)
    if a is None or b is None:
        return False
    base_a, offset_a, size, value_a = a
    base_b, offset_b, size_b, value_b = b
    same_base = base_a is base_b or (
        isinstance(g.payload(base_a), GlobalValue)
        and g.payload(base_a) is g.payload(base_b)
    )
    if size != size_b or 2 * size > max_bytes or not same_base:
        return False
    if offset_b == offset_a + size:
        low, high, pointer = value_a, value_b, first
    elif offset_a == offset_b + size:
        low, high, pointer = value_b, value_a, second
    else:
        return False
    typ = IntegerType(16 * size)
    bits = low | high << (8 * size)
    if bits >> (typ.bits - 1):
        bits -= 1 << typ.bits
    merged = emit_before(
        second,
        ops.I_Store,
        typ_void,
        (ConstantInt(typ, bits), pointer.operands[1].value),
        align=pointer.props(MemoryAccessProperties).align,
    )
    merged.add_operand(input_state(first))
    result = merged.add_result(type_state)
    assert len(first.results) == len(second.results) == 1
    replace_uses_with(second.results[0], result)
    invalidate_operation(second)
    invalidate_operation(first)
    return True


def merge_constant_stores(function: MIFunction, max_bytes: int) -> bool:
    """Contract eligible store pairs to a fixed point, preserving state order."""
    layout = function.data_layout
    if not layout.little_endian or max_bytes < 2:
        return False
    changed = False
    again = True
    while again:
        again = False
        for block in function:
            for operation in tuple(block.operations):
                if operation.name is ops.I_Store and _merge(
                    operation, layout, max_bytes
                ):
                    again = changed = True
    return changed
