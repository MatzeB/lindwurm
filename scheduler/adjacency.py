"""Target-requested instruction pairs, ignoring state-only pseudo operations.

Policies describe profitable producer/consumer pairs; the schedulers own
dependency, physical-register and pressure checks. No IR edges are changed.
A second question, `NeighbourKey`, asks for pairs without an edge between
them, such as two loads that become one instruction once neighbours.
"""

from __future__ import annotations

from bisect import bisect_right
from collections.abc import Callable, Hashable, Sequence

from ir.ir import Operation
from mir.traits import NO_CODE, UNSCHEDULED

type ShouldScheduleAdjacent = Callable[[Operation, Operation], bool]
# Make the first operation of a pair read the result of `mover`, an
# instruction between the pair, in place of the value `mover` computes it
# from, where the target can express the same access that way (an address
# displacement absorbing the step); return a function that undoes it, or
# None.
type RebaseRead = Callable[[Operation, Operation], Callable[[], None] | None]
# For an operation that may pair with others without an edge between them:
# a group, a position and a step. Two operations of one group whose
# positions differ by the step gain from being neighbours.
type NeighbourKey = Callable[[Operation], tuple[Hashable, int, int] | None]
# How far apart, in operations, two neighbours are looked for: the corpus
# brings none together from further than 56.
NEIGHBOUR_REACH = 64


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


def requested_neighbours(
    operations: Sequence[Operation], key: NeighbourKey, reach: int
) -> list[tuple[Operation, Operation]]:
    """Pairs of one group at positions a step apart, at most `reach`
    operations apart, each operation in one pair, its partner the nearest
    later one."""
    keys: list[tuple[Hashable, int, int] | None] = []
    groups: dict[tuple[Hashable, int, int], list[int]] = {}
    for index, op in enumerate(operations):
        found = key(op) if emits_instruction(op) else None
        keys.append(found)
        if found is not None:
            groups.setdefault(found, []).append(index)
    result: list[tuple[Operation, Operation]] = []
    used: set[int] = set()
    for index, found in enumerate(keys):
        if found is None or index in used:
            continue
        group, position, step = found
        best = -1
        for other in (position - step, position + step):
            indices = groups.get((group, other, step), ())
            for candidate in indices[bisect_right(indices, index) :]:
                if candidate - index > reach or (0 <= best < candidate):
                    break
                if candidate not in used:
                    best = candidate
                    break
        if best >= 0:
            result.append((operations[index], operations[best]))
            used.update((index, best))
    return result


def neighbour_order(
    operations: Sequence[Operation], first: Operation, second: Operation
) -> list[Operation] | None:
    """Move the second up behind the first where its inputs are defined
    there, otherwise the first down as `clustered_order()` does."""
    start, end = operations.index(first), operations.index(second)
    between = set(operations[start + 1 : end])
    if not any(operand.value.owner in between for operand in second.operands):
        return [
            *operations[: start + 1],
            second,
            *operations[start + 1 : end],
            *operations[end + 1 :],
        ]
    return clustered_order(operations, first, second)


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
