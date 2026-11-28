"""Reload a contiguous vector window instead of rebuilding its loaded prefix.

Run after vector/GEP legalization and before selection. InsertElement of a
loaded scalar in lane zero of a one-lane shifted vector load, or a shuffle
of an inserted scalar and the vector load, can become a load from the
scalar's address. The remaining lanes already read consecutive
bytes at that state; the scalar's bytes must be unchanged across every
intervening explicit state effect. Its byte range is covered by the original
reads; some bytes are reread. The replacement's state joins the original
vector read, retaining subsequent write ordering.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build
from isel.generic_ops import LoadProperties, MemoryAccessProperties
from isel.memory_disambiguate import (
    DisambiguationPolicy,
    address_difference,
    load_unchanged_at,
    memory_address,
)
from isel.rewrite_utils import replace_pure
from isel.unread_loads import unordered_load
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, VectorType, typ_double, typ_float
from mir.mistate import join_states, optional_input_state, state_result, type_state


def _window_inputs(operation: Operation, lanes: int) -> tuple[Value, Value] | None:
    """The scalar prefix and consecutive packed input of either spelling."""
    if operation.name is ops.I_InsertElement:
        shifted, prefix, index = g.data_inputs(operation)
        if (
            g.int_constant(index) != 0
            or not g.matches(shifted, ops.I_ShuffleVector)
            or len(shifted.uses) != 1
        ):
            return None
        mask = g.vector_mask(shifted)
        if mask is None or mask[1:] != tuple(range(lanes - 1)):
            return None
        return prefix, g.input_value(shifted, 0)
    inserted, packed, _ = g.data_inputs(operation)
    if (
        not g.matches(inserted, ops.I_InsertElement)
        or g.vector_mask(operation.results[0]) != (0, *range(lanes, 2 * lanes - 1))
        or g.int_constant(g.input_value(inserted, 2)) != 0
    ):
        return None
    return g.input_value(inserted, 1), packed


def rewrite_load_window(
    operation: Operation, layout: DataLayout, policy: DisambiguationPolicy
) -> bool:
    """Replace a shifted packed input with a loaded lane-zero prefix."""
    block = operation.block
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, VectorType) or typ.scalable or typ.num_elements < 2:
        return False
    element = typ.element_type
    if element not in (typ_float, typ_double) and not (
        isinstance(element, IntegerType) and element.bits in (8, 16, 32, 64)
    ):
        return False
    inputs = _window_inputs(operation, typ.num_elements)
    if inputs is None:
        return False
    prefix, packed = inputs
    scalar_load, packed_load = g.defining_op(prefix), g.defining_op(packed)
    if (
        scalar_load is None
        or packed_load is None
        or not unordered_load(scalar_load)
        or not unordered_load(packed_load)
        or scalar_load.block is not block
        or packed_load.block is not block
        or g.value_type(prefix) != element
        or g.value_type(packed) != typ
    ):
        return False
    after = optional_input_state(packed_load)
    if after is None:
        return False
    pointer = scalar_load.operands[0].value
    first = memory_address(pointer, layout, policy)
    second = memory_address(packed_load.operands[0].value, layout, policy)
    size = layout.store_size(element)
    if (
        first is None
        or second is None
        or address_difference(first, second) != size
        or not load_unchanged_at(scalar_load, after, layout, policy)
    ):
        return False
    load = build(
        block,
        ops.I_Load,
        typ,
        (pointer,),
        LoadProperties(align=scalar_load.props(MemoryAccessProperties).align or 1),
    )
    load.add_operand(after)
    output = load.add_result(type_state)
    original = state_result(packed_load)
    users = tuple(original.uses)
    joined = join_states(block, (original, output))
    for use in users:
        use.set(joined)
    replace_pure(operation, load.results[0])
    return True
