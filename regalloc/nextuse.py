"""
Next-use analysis estimates the distance to a value's next use. Loop exit edges
add a fixed penalty so uses inside a loop take priority over uses after it.
"""

from __future__ import annotations

from collections import deque
from dataclasses import dataclass

from graph.loops import LoopInfo
from ir.ir import Block, Value, predecessor_blocks
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction, get_value_name
from mir.traits import NO_CODE

# Stands in for "never used again". Distances saturate here rather than growing
# without bound, which is what makes a loop that never uses a value terminate:
# each trip round would otherwise add the loop body's length again.
NO_NEXT_USE = 1 << 30

# Treat a loop exit as much farther away than ordinary instructions, while
# keeping the distance finite. Applied once per exit edge, even if it leaves
# multiple nested loops.
LOOP_EXIT_PENALTY = 1 << 20

# Distance, excluding NO_CODE operations, to the next use of each value. A value
# missing from the mapping is not used again at all.
type NextUseDistances = dict[Value, int]


# Distances as they stand at each block's first operation.
@dataclass(slots=True, frozen=True)
class NextUseInfo:
    block_entry_distances: dict[Block, NextUseDistances]
    loop_info: LoopInfo[Block]


def distances_at_exit(next_uses: NextUseInfo, block: Block) -> NextUseDistances:
    """How far the next use is from the end of `block`, down whichever path.

    The nearest successor wins: the allocator has to be ready for the path that
    needs the value soonest, and a value kept for that path is in place for the
    others too. Distances across loop exits include LOOP_EXIT_PENALTY.
    """
    result: NextUseDistances = {}
    loop_info = next_uses.loop_info
    # Loop analysis covers only reachable blocks. Keep the unweighted analysis
    # for unreachable blocks, which have no loop membership in this tree.
    loop = loop_info.node2loop.get(block, loop_info.root)
    for edge in block.outs:
        for operand in edge.operands:
            if not is_arbitrary(operand.value):
                result[operand.value] = 0
        successor = edge.dest
        successor_loop = loop_info.node2loop.get(successor, loop_info.root)
        # A successor stays inside loop if it belongs to loop or a descendant.
        # Comparing depths alone would miss exits into a sibling loop.
        while successor_loop.depth > loop.depth:
            parent = successor_loop.parent
            assert parent is not None
            successor_loop = parent
        penalty = LOOP_EXIT_PENALTY if successor_loop is not loop else 0
        for value, distance in next_uses.block_entry_distances[successor].items():
            distance = min(distance + penalty, NO_NEXT_USE)
            if distance < result.get(value, NO_NEXT_USE):
                result[value] = distance
    return result


def _compute_block_entry(block: Block, at_exit: NextUseDistances) -> NextUseDistances:
    """Carry `at_exit` back to the top of `block`, past the uses on the way.

    Walking backwards, a result kills the value -- nothing above the definition
    is looking at it -- and an operand overwrites the distance with its own
    position, so the last write for a value is its earliest use in the block.
    """
    length = sum(not operation.has_trait(NO_CODE) for operation in block.operations)
    distances: NextUseDistances = {
        value: min(distance + length, NO_NEXT_USE)
        for value, distance in at_exit.items()
    }
    index = length
    for operation in reversed(block.operations):
        index -= not operation.has_trait(NO_CODE)
        for result in operation.results:
            distances.pop(result, None)
        for operand in operation.operands:
            value = operand.value
            if isinstance(value, Value) and not is_arbitrary(value):
                distances[value] = index
    for argument in block.arguments:
        distances.pop(argument, None)
    return distances


def compute_next_uses(function: MIFunction, loop_info: LoopInfo[Block]) -> NextUseInfo:
    """Next-use distance for every value live at every block's entry.

    The allocator's own numbering only reaches the end of the block it is
    walking, which cannot tell a value that is finished from one that the very
    next block needs. This is the same question asked across the whole function,
    so that a decision made where a value is idle -- at a merge, or when a
    register has to be found -- knows how long it stays that way.

    loop_info must describe the function's current CFG. Its loop exit penalties
    are included both during the fixpoint and in later distances_at_exit queries.

    Distances only ever fall as the analysis learns about more paths, and they
    are bounded below, so the fixpoint terminates.
    """
    next_uses = NextUseInfo(
        block_entry_distances={block: {} for block in function.blocks},
        loop_info=loop_info,
    )

    worklist: deque[Block] = deque(function.blocks)
    in_worklist: set[Block] = set(function.blocks)
    while worklist:
        block = worklist.popleft()
        in_worklist.remove(block)

        at_entry = _compute_block_entry(block, distances_at_exit(next_uses, block))
        if at_entry == next_uses.block_entry_distances[block]:
            continue
        next_uses.block_entry_distances[block] = at_entry

        for predecessor in predecessor_blocks(block):
            if predecessor in in_worklist:
                continue
            in_worklist.add(predecessor)
            worklist.append(predecessor)

    return next_uses


def print_next_uses(function: MIFunction, next_uses: NextUseInfo) -> None:
    print("Next uses: ")
    for block in function.blocks:
        distances = next_uses.block_entry_distances[block]
        entries = sorted(
            (distance, get_value_name(value)) for value, distance in distances.items()
        )
        formatted = " ".join(
            f"{name}:{'inf' if distance >= NO_NEXT_USE else distance}"
            for distance, name in entries
        )
        print(f"- {get_value_name(block)}: {formatted}")
