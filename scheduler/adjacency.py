"""Target-requested instruction pairs, ignoring state-only pseudo operations.

Policies describe profitable producer/consumer pairs; the schedulers own
dependency, physical-register and pressure checks. No IR edges are changed.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence

from ir.ir import Operation
from mir.traits import NO_CODE, UNSCHEDULED

type ShouldScheduleAdjacent = Callable[[Operation, Operation], bool]
# Make the first operation of a pair read the result of `mover`, an
# instruction between the pair, in place of the value `mover` computes it
# from, where the target can express the same access that way (an address
# displacement absorbing the step); return a function that undoes it, or
# None.
type RebaseRead = Callable[[Operation, Operation], Callable[[], None] | None]


def emits_instruction(operation: Operation) -> bool:
    return not operation.has_trait(NO_CODE) and not operation.has_trait(UNSCHEDULED)


def requested_pairs(
    operations: Sequence[Operation], policy: ShouldScheduleAdjacent
) -> list[tuple[Operation, Operation]]:
    """Find local data-dependent pairs in stable consumer/operand order."""
    result: list[tuple[Operation, Operation]] = []
    used: set[Operation] = set()
    for second in reversed(operations):
        if second in used or not emits_instruction(second):
            continue
        for operand in second.operands:
            first = operand.value.owner
            if (
                isinstance(first, Operation)
                and first.block is second.block
                and first not in used
                and emits_instruction(first)
                and policy(first, second)
            ):
                result.append((first, second))
                used.update((first, second))
                break
    return result


def adjacent(
    operations: Sequence[Operation], first: Operation, second: Operation
) -> bool:
    start, end = operations.index(first), operations.index(second)
    return start < end and not any(
        emits_instruction(op) for op in operations[start + 1 : end]
    )


def clustered_order(
    operations: Sequence[Operation], first: Operation, second: Operation
) -> list[Operation] | None:
    """Delay the producer past independent instructions, preserving SSA order.

    State joins depending on the producer travel with it and emit no code.
    A real intermediate consumer makes adjacency impossible, even if it only
    reads the producer's arithmetic result rather than its flags.
    """
    start, end = operations.index(first), operations.index(second)
    if start >= end:
        return None
    cluster = [first]
    members = {first}
    earlier: list[Operation] = []
    for operation in operations[start + 1 : end]:
        if any(operand.value.owner in members for operand in operation.operands):
            if emits_instruction(operation):
                return None
            cluster.append(operation)
            members.add(operation)
        else:
            earlier.append(operation)
    return [*operations[:start], *earlier, *cluster, *operations[end:]]
