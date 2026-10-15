"""The loops of an LLVM function, as their headers and blocks."""

from __future__ import annotations

from dataclasses import dataclass, field

from graph.loops import Loop, LoopInfo, compute_loopinfo
from llvm_ir.basic_block import BasicBlock
from llvm_ir.function import Function


@dataclass(slots=True)
class LoopBlocks:
    """A loop's header and all its blocks, nested loops included."""

    header: BasicBlock
    blocks: set[BasicBlock] = field(repr=False)
    innermost: bool


def _members(loop: Loop[BasicBlock]) -> tuple[set[BasicBlock], bool]:
    """Every block of `loop`, and whether it has no nested loops."""
    result: set[BasicBlock] = set()
    innermost = True
    stack: list[Loop[BasicBlock] | BasicBlock] = list(loop.members)
    while stack:
        member = stack.pop()
        if isinstance(member, Loop):
            innermost = False
            stack.extend(member.members)
        else:
            result.add(member)
    return result, innermost


def function_loops(function: Function) -> list[LoopBlocks]:
    """Every loop of `function`, in the order of the blocks that first reach
    them: a loop's header comes first, so an enclosing loop precedes the
    loops in it, and innermost loops come in program order."""
    blocks = function.basic_blocks
    predecessors: dict[BasicBlock, list[BasicBlock]] = {block: [] for block in blocks}
    for block in blocks:
        for successor in block.successors():
            predecessors[successor].append(block)
    loops: LoopInfo[BasicBlock] = compute_loopinfo(
        blocks[0], predecessors.__getitem__, BasicBlock.successors
    )
    result: list[LoopBlocks] = []
    seen: set[int] = set()
    for block in blocks:
        loop = loops.node2loop.get(block)
        while loop is not None and loop.depth > 0:
            # id-ok: The live LoopInfo retains every loop throughout this walk.
            if id(loop) not in seen:
                # id-ok: The live LoopInfo retains every loop throughout this walk.
                seen.add(id(loop))
                header = loop.members[0]
                assert isinstance(header, BasicBlock)
                members, innermost = _members(loop)
                result.append(LoopBlocks(header, members, innermost))
            loop = loop.parent
    return result
