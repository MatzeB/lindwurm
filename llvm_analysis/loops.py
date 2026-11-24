"""The natural loops of an LLVM function, as their headers and blocks: what
LLVM's LoopInfo calls loops, and all the transformations of LLVM IR loops
here (strength reduction, LoopSimplify, LCSSA, the counter rewrites) see.

A natural loop is a header with the back edges into it, edges from blocks
it dominates, and every block that reaches one of those without passing the
header; back edges to one header make one loop. The header dominates all of
it, so it is entered only there. A cycle entered elsewhere, an irreducible
one, is none: its blocks belong to the loops around it, and the natural
loops inside it are loops.

For example, in

    entry:  br i1 %c, label %a, label %b
    a:      br label %b
    b:      br i1 %d, label %a, label %c
    c:      br i1 %e, label %c, label %exit

the cycle of `a` and `b` is entered at both, so neither dominates the other
and it is no loop, while `c` and its self edge are one.

`graph.loops.compute_loopinfo()`, which the machine passes use, also calls
irreducible cycles loops, headed by the block a depth-first walk reaches
first; that is what their frequencies and costs want.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from graph.dominance import compute_dominator_tree
from llvm_ir.basic_block import BasicBlock
from llvm_ir.function import Function


@dataclass(slots=True)
class LoopBlocks:
    """A loop's header and all its blocks, nested loops included."""

    header: BasicBlock
    blocks: set[BasicBlock] = field(repr=False)
    innermost: bool


def function_loops(function: Function) -> list[LoopBlocks]:
    """Every natural loop of `function`, in the order of the blocks that
    first reach them: a loop's header comes first, so an enclosing loop
    precedes the loops in it, and innermost loops come in program order.
    Unreachable blocks are in none."""
    blocks = function.basic_blocks
    predecessors: dict[BasicBlock, list[BasicBlock]] = {block: [] for block in blocks}
    for block in blocks:
        for successor in block.successors():
            predecessors[successor].append(block)
    dominators = compute_dominator_tree(
        blocks[0], predecessors.__getitem__, BasicBlock.successors
    )
    loops: list[LoopBlocks] = []
    for header in dominators.preorder:
        latches = [
            block
            for block in predecessors[header]
            if dominators.is_reachable(block) and dominators.dominates(header, block)
        ]
        if not latches:
            continue
        # The blocks a latch is reached from inside the loop: the header
        # dominates each of them, so the walk back stops there.
        members = {header}
        worklist = latches
        while worklist:
            block = worklist.pop()
            if block in members:
                continue
            members.add(block)
            worklist.extend(
                pred for pred in predecessors[block] if dominators.is_reachable(pred)
            )
        loops.append(LoopBlocks(header, members, innermost=True))

    # Two natural loops are nested or disjoint. Larger ones first, each block
    # ends up in its innermost loop, and a loop's parent is the loop its
    # header was in until then.
    loops.sort(key=lambda loop: len(loop.blocks), reverse=True)
    innermost: dict[BasicBlock, LoopBlocks] = {}
    parents: dict[BasicBlock, LoopBlocks] = {}
    for loop in loops:
        parent = innermost.get(loop.header)
        if parent is not None:
            parent.innermost = False
            parents[loop.header] = parent
        for block in loop.blocks:
            innermost[block] = loop

    result: list[LoopBlocks] = []
    seen: set[BasicBlock] = set()
    for block in blocks:
        loop = innermost.get(block)
        while loop is not None and loop.header not in seen:
            seen.add(loop.header)
            result.append(loop)
            loop = parents.get(loop.header)
    return result
