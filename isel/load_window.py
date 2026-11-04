"""Reload a contiguous vector window instead of rebuilding its loaded prefix.

Run after vector/GEP legalization and before selection. InsertElement of a
loaded scalar in lane zero of a one-lane shifted vector load can become a
load from the scalar's address. The remaining lanes already read consecutive
bytes at that state; the scalar's bytes must be unchanged across every
intervening explicit state effect. Its byte range is covered by the original
reads; some bytes are reread. The replacement's state joins the original
vector read, retaining subsequent write ordering.
"""

from __future__ import annotations

from ir.ir import Block, Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import MemoryAccessProperties
from isel.memory_address import (
    MemoryAddress,
    address_difference,
    disjoint_ranges,
    memory_address,
)
from isel.rewrite_utils import emit_before, replace_pure
from isel.unread_loads import unordered_load
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.types import IntegerType, VectorType, typ_double, typ_float
from mir.mistate import input_state, optional_input_state, state_result, type_state
from mir.state_join import STATE_JOIN, join_states


def _unchanged(
    address: MemoryAddress,
    size: int,
    before: Value,
    after: Value,
    block: Block,
    layout: DataLayout,
) -> bool:
    """All state paths back to `before` have only reads or disjoint stores."""
    pending = [after]
    seen: set[Value] = set()
    while pending:
        state = pending.pop()
        if state is before or state in seen:
            continue
        seen.add(state)
        owner = state.owner
        if (
            len(seen) > 64
            or not isinstance(owner, Operation)
            or owner.block is not block
        ):
            return False
        if owner.name is STATE_JOIN:
            pending.extend(operand.value for operand in owner.operands)
            continue
        if unordered_load(owner):
            previous = optional_input_state(owner)
            if previous is None:
                return False
            pending.append(previous)
            continue
        if owner.name is not ops.I_Store:
            return False
        props = owner.props(MemoryAccessProperties)
        if props.volatile or props.ordering is not None:
            return False
        value, pointer = g.data_inputs(owner)
        written = memory_address(pointer, layout)
        try:
            written_size = layout.store_size(g.value_type(value))
        except LayoutError:
            return False
        if written is None or not disjoint_ranges(address, size, written, written_size):
            return False
        pending.append(input_state(owner))
    return True


def rewrite_load_window(operation: Operation, layout: DataLayout) -> bool:
    """Replace an exclusively used shift plus loaded lane-zero insertion."""
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, VectorType) or typ.scalable or typ.num_elements < 2:
        return False
    element = typ.element_type
    if element not in (typ_float, typ_double) and not (
        isinstance(element, IntegerType) and element.bits in (8, 16, 32, 64)
    ):
        return False
    shifted, prefix, index = g.data_inputs(operation)
    if (
        g.int_constant(index) != 0
        or not g.matches(shifted, ops.I_ShuffleVector)
        or len(shifted.uses) != 1
    ):
        return False
    mask = g.vector_mask(shifted)
    if mask is None or mask[1:] != tuple(range(typ.num_elements - 1)):
        return False
    packed = g.input_value(shifted, 0)
    scalar_load, packed_load = g.defining_op(prefix), g.defining_op(packed)
    if (
        scalar_load is None
        or packed_load is None
        or not unordered_load(scalar_load)
        or not unordered_load(packed_load)
        or scalar_load.block is not operation.block
        or packed_load.block is not operation.block
        or g.value_type(prefix) != element
        or g.value_type(packed) != typ
    ):
        return False
    before = optional_input_state(scalar_load)
    after = optional_input_state(packed_load)
    if before is None or after is None:
        return False
    pointer = scalar_load.operands[0].value
    first = memory_address(pointer, layout)
    second = memory_address(packed_load.operands[0].value, layout)
    size = layout.store_size(element)
    if (
        first is None
        or second is None
        or address_difference(first, second) != size
        or not _unchanged(first, size, before, after, operation.block, layout)
    ):
        return False
    load = emit_before(
        operation,
        ops.I_Load,
        typ,
        (pointer,),
        align=scalar_load.props(MemoryAccessProperties).align or 1,
    )
    load.add_operand(after)
    output = load.add_result(type_state)
    original = state_result(packed_load)
    users = tuple(original.uses)
    joined = join_states(operation.block, (original, output))
    for use in users:
        use.set(joined)
    replace_pure(operation, load.results[0])
    return True
