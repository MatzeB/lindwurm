from __future__ import annotations

from collections import deque

from ir.ir import Block, Value, predecessor_blocks, successor_blocks
from mir.mifunction import MIFunction, get_value_name

# Stands in for "never used again". Distances saturate here rather than growing
# without bound, which is what makes a loop that never uses a value terminate:
# each trip round would otherwise add the loop body's length again.
NO_NEXT_USE = 1 << 30

# Distance, in operations, from a point to the next use of each value. A value
# missing from the mapping is not used again at all.
type NextUseDistances = dict[Value, int]

# Distances as they stand at each block's first operation.
type NextUseInfo = dict[Block, NextUseDistances]


def distances_at_exit(next_uses: NextUseInfo, block: Block) -> NextUseDistances:
    """How far the next use is from the end of `block`, down whichever path.

    The nearest successor wins: the allocator has to be ready for the path that
    needs the value soonest, and a value kept for that path is in place for the
    others too.
    """
    result: NextUseDistances = {}
    for successor in successor_blocks(block):
        for value, distance in next_uses[successor].items():
            if distance < result.get(value, NO_NEXT_USE):
                result[value] = distance
    return result


def _distances_at_entry(block: Block, at_exit: NextUseDistances) -> NextUseDistances:
    """Carry `at_exit` back to the top of `block`, past the uses on the way.

    Walking backwards, a result kills the value -- nothing above the definition
    is looking at it -- and an operand overwrites the distance with its own
    position, so the last write for a value is its earliest use in the block.
    """
    length = len(block.operations)
    distances: NextUseDistances = {
        value: min(distance + length, NO_NEXT_USE)
        for value, distance in at_exit.items()
    }
    for index in range(length - 1, -1, -1):
        operation = block.operations[index]
        for result in operation.results:
            distances.pop(result, None)
        for operand in operation.operands:
            value = operand.value
            if isinstance(value, Value):
                distances[value] = index
    for argument in block.arguments:
        distances.pop(argument, None)
    return distances


def compute_next_uses(function: MIFunction) -> NextUseInfo:
    """Next-use distance for every value live at every block's entry.

    The allocator's own numbering only reaches the end of the block it is
    walking, which cannot tell a value that is finished from one that the very
    next block needs. This is the same question asked across the whole function,
    so that a decision made where a value is idle -- at a merge, or when a
    register has to be found -- knows how long it stays that way.

    Distances only ever fall as the analysis learns about more paths, and they
    are bounded below, so the fixpoint terminates.
    """
    next_uses: NextUseInfo = {block: {} for block in function.blocks}

    worklist: deque[Block] = deque(function.blocks)
    in_worklist: set[Block] = set(function.blocks)
    while worklist:
        block = worklist.popleft()
        in_worklist.remove(block)

        at_entry = _distances_at_entry(block, distances_at_exit(next_uses, block))
        if at_entry == next_uses[block]:
            continue
        next_uses[block] = at_entry

        for predecessor in predecessor_blocks(block):
            if predecessor in in_worklist:
                continue
            in_worklist.add(predecessor)
            worklist.append(predecessor)

    return next_uses


def print_next_uses(function: MIFunction, next_uses: NextUseInfo) -> None:
    print("Next uses: ")
    for block in function.blocks:
        distances = next_uses[block]
        entries = sorted(
            (distance, get_value_name(value)) for value, distance in distances.items()
        )
        formatted = " ".join(
            f"{name}:{'inf' if distance >= NO_NEXT_USE else distance}"
            for distance, name in entries
        )
        print(f"- {block.name}: {formatted}")
