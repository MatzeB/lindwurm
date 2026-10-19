"""Find quotient/remainder pairs that one native divide can implement.

Pair only equal-width scalar operands in one block, with no intervening stateful
operation. State edges, rather than list order, must prove either a shared input
or a direct first-output-to-second-input chain. This keeps a trapping divide at
its original state position. Constants retain their separate arithmetic lowering.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.mir_state import input_state
from llvm_ir.types import IntegerType
from mir.mifunction import MIFunction
from mir.mistate import type_state


@dataclass(slots=True, frozen=True)
class DivisionPair:
    first: Operation = field(repr=False)
    second: Operation = field(repr=False)


_COMPLEMENT = {
    ops.I_UDiv: ops.I_URem,
    ops.I_URem: ops.I_UDiv,
    ops.I_SDiv: ops.I_SRem,
    ops.I_SRem: ops.I_SDiv,
}


def _compatible(first: Operation, second: Operation) -> bool:
    if second.name is not _COMPLEMENT[first.name]:
        return False
    if g.value_type(first.results[0]) != g.value_type(second.results[0]):
        return False
    if any(
        a is not b
        for a, b in zip(g.data_inputs(first), g.data_inputs(second), strict=True)
    ):
        return False
    before = input_state(first)
    between = input_state(second)
    if before is between:
        return True
    return between is not None and between.owner is first and between.type is type_state


def division_pairs(function: MIFunction) -> dict[Operation, DivisionPair]:
    """Map both members of each disjoint, state-compatible pair to its plan."""
    result: dict[Operation, DivisionPair] = {}
    for block in function:
        previous: Operation | None = None
        for operation in block:
            if operation.name not in _COMPLEMENT:
                if any(value.type is type_state for value in operation.results):
                    previous = None
                continue
            typ = g.value_type(operation.results[0])
            if (
                not isinstance(typ, IntegerType)
                or not 1 <= typ.bits <= 64
                or g.int_constant(operation.operands[1].value) is not None
            ):
                previous = None
                continue
            if previous is not None and _compatible(previous, operation):
                pair = DivisionPair(previous, operation)
                result[previous] = result[operation] = pair
                previous = None
            else:
                previous = operation
    return result
