"""Demanded bits shared across the lanes of a fixed integer vector."""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from llvm_ir.types import IntegerType, VectorType

from .. import generic_ops as ops
from .. import matchers as g
from .demanded_bits import DEMAND_DEPTH, LOW_BITS_OPERATIONS, POISON_FLAGS
from .known_bits import known_bits


def demanded_lane_bits(
    value: Value,
    flagged: list[Operation],
    depth: int = DEMAND_DEPTH,
    changed: Value | None = None,
) -> int:
    """Union of the bits observable in any lane by any reader of a vector.

    An unrecognized reader, including an edge use, demands the whole lane.
    As with demanded_low_bits, a caller that rewrites bits must clear the
    collected flags. Known bits describe facts common to every lane.
    """
    if changed is None:
        changed = value
    typ = g.value_type(value)
    assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
    width = typ.element_type.bits
    full = (1 << width) - 1
    demanded = 0
    for use in value.uses:
        if not isinstance(use, OpOperand) or depth == 0:
            return full
        user = use.owner
        name = user.name
        if (
            isinstance(user.properties, (ops.BinOpProperties, ops.CastProperties))
            and user.properties.flags & POISON_FLAGS
        ):
            flagged.append(user)
        if name is ops.I_Trunc:
            read = demanded_lane_bits(user.results[0], flagged, depth - 1, changed)
        elif name in LOW_BITS_OPERATIONS:
            read = demanded_lane_bits(user.results[0], flagged, depth - 1, changed)
            if name is ops.I_And or name is ops.I_Or:
                other = user.operands[1 - use.number].value
                if (known := known_bits(other, unknown_value=changed)) is not None:
                    read &= ~(known.zero if name is ops.I_And else known.one)
            elif name in (ops.I_Add, ops.I_Sub, ops.I_Mul):
                read = (1 << read.bit_length()) - 1
        elif name in (ops.I_Shl, ops.I_LShr) and use.number == 0:
            amount = known_bits(user.operands[1].value, unknown_value=changed)
            if amount is None or not amount.is_constant or amount.one >= width:
                return full
            output = demanded_lane_bits(user.results[0], flagged, depth - 1, changed)
            read = output >> amount.one if name is ops.I_Shl else output << amount.one
        else:
            return full
        demanded |= read & full
        if demanded == full:
            return full
    return demanded
