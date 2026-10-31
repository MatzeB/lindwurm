"""Find quotient/remainder pairs that one native divide can implement.

Pair equal-width scalar operands in one block. State edges prove a shared input
or a chain from the first divide through ordinary loads/stores to the second.
The first divide keeps its original state position; a duplicate cannot trap if
the first completed, and forwards its own incoming state after elimination.
Calls, volatile and atomic accesses remain barriers. Constants retain their
separate arithmetic lowering.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Operation, OperationName, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import MemoryAccessProperties
from llvm_ir.types import IntegerType
from mir.mifunction import MIFunction
from mir.mistate import optional_input_state, type_state


@dataclass(slots=True, frozen=True)
class DivisionPair:
    first: Operation = field(repr=False)
    second: Operation = field(repr=False)


_COMPLEMENT: dict[OperationName, OperationName] = {
    ops.I_UDiv: ops.I_URem,
    ops.I_URem: ops.I_UDiv,
    ops.I_SDiv: ops.I_SRem,
    ops.I_SRem: ops.I_SDiv,
}


def _ordinary_memory(operation: Operation) -> bool:
    return (
        operation.name in (ops.I_Load, ops.I_Store)
        and not operation.props(MemoryAccessProperties).volatile
        and operation.props(MemoryAccessProperties).ordering is None
    )


def _follows(first: Operation, incoming: Value | None) -> bool:
    seen: set[Value] = set()
    while incoming is not None and incoming not in seen:
        seen.add(incoming)
        owner = incoming.owner
        if owner is first:
            return incoming.type is type_state
        if (
            not isinstance(owner, Operation)
            or owner.block is not first.block
            or not _ordinary_memory(owner)
        ):
            return False
        incoming = optional_input_state(owner)
    return False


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
    before = optional_input_state(first)
    between = optional_input_state(second)
    if before is between:
        return True
    return _follows(first, between)


def division_pairs(function: MIFunction) -> dict[Operation, DivisionPair]:
    """Map both members of each disjoint, state-compatible pair to its plan."""
    result: dict[Operation, DivisionPair] = {}
    for block in function:
        previous: Operation | None = None
        for operation in block:
            if operation.name not in _COMPLEMENT:
                if not _ordinary_memory(operation) and any(
                    value.type is type_state for value in operation.results
                ):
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
