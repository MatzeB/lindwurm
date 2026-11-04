"""Forward ordinary loads from explicit same-block memory histories.

Every required state path must reach an equal-address, equal-type ordinary
store of the same SSA value. Reads and provably disjoint ordinary stores may
be crossed; calls, atomic/volatile accesses, unknown aliases and block
boundaries stop the proof. Pointer comparisons include constant-displacement
arguments whose every incoming edge seeds or preserves that displacement.
There is no CFG memory dataflow or speculative read/write motion.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import MemoryAccessProperties
from isel.memory_disambiguate import pointer_difference
from isel.rewrite_utils import replace_pure
from isel.unread_loads import unordered_load
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_double, typ_float
from mir.mistate import input_state
from mir.state_join import STATE_JOIN


def _supported(typ: object) -> bool:
    if isinstance(typ, VectorType):
        if typ.scalable:
            return False
        typ = typ.element_type
    return typ in (typ_float, typ_double) or (
        isinstance(typ, IntegerType) and typ.bits in (8, 16, 32, 64)
    )


def forward_stored_load(operation: Operation, layout: DataLayout) -> bool:
    """Eliminate one ordinary load proven to read a preceding stored value."""
    if not unordered_load(operation):
        return False
    typ = g.value_type(operation.results[0])
    if not _supported(typ):
        return False
    pointer = operation.operands[0].value
    size = layout.store_size(typ)
    pending = [input_state(operation)]
    seen: set[Value] = set()
    replacement: Value | None = None
    while pending:
        state = pending.pop()
        if state in seen:
            continue
        seen.add(state)
        effect = state.owner
        if (
            len(seen) > 64
            or not isinstance(effect, Operation)
            or effect.block is not operation.block
        ):
            return False
        if effect.name is STATE_JOIN:
            pending.extend(operand.value for operand in effect.operands)
            continue
        if unordered_load(effect):
            pending.append(input_state(effect))
            continue
        if effect.name is not ops.I_Store:
            return False
        props = effect.props(MemoryAccessProperties)
        if props.volatile or props.ordering is not None:
            return False
        stored, destination = g.data_inputs(effect)
        distance = pointer_difference(pointer, destination, layout)
        if distance == 0 and g.value_type(stored) == typ:
            if replacement is not None and replacement is not stored:
                return False
            replacement = stored
            continue
        try:
            written_size = layout.store_size(g.value_type(stored))
        except LayoutError:
            return False
        pointer_type = g.value_type(pointer)
        assert isinstance(pointer_type, PointerType)
        bits = layout.pointer_size_bits(pointer_type.address_space_id)
        if distance is None or not size <= distance <= (1 << bits) - written_size:
            return False
        pending.append(input_state(effect))
    if replacement is None:
        return False
    replace_pure(operation, replacement)
    return True
