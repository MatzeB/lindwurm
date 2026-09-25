"""Loop forms that LLVM's loop passes rely on, made for one loop at a time.

`form_lcssa()` gives each value of a loop that is used after it a phi in the
exit block, as LLVM's LCSSA pass does: every use outside the loop then reads
the phi, and a pass that changes how the loop computes the value has one
place to rewrite. Where several exits would have to merge the value, which
needs SSA reconstruction, it declines and changes nothing.
`remove_trivial_phis()` folds such phis back afterwards: their block has a
single predecessor, or all its predecessors pass the same value.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable

from graph.dominance import DominatorTree
from llvm_analysis.loops import LoopBlocks
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.instructions import DbgRecord, Phi
from llvm_ir.transform import erase_instruction, replace_all_uses_with, set_operand
from llvm_ir.types import typ_void
from llvm_ir.values import Value


def _use_block(user: Instruction, index: int) -> BasicBlock:
    """Where `user` reads its operand `index`: a phi at the end of the
    incoming block."""
    if isinstance(user, Phi):
        block = user.operands[index + 1]
        assert isinstance(block, BasicBlock)
        return block
    return user.parent


def form_lcssa(
    loop: LoopBlocks,
    dominators: DominatorTree[BasicBlock],
    fresh_name: Callable[[str], str],
) -> list[Phi] | None:
    """Put `loop` into LCSSA form; return the phis added, or None where that
    needs more than one phi per value and exit."""
    blocks = loop.blocks
    function = loop.header.parent
    ordered = [block for block in function.basic_blocks if block in blocks]
    exits: list[BasicBlock] = []
    for block in ordered:
        for successor in block.successors():
            if successor not in blocks and successor not in exits:
                exits.append(successor)
    # Plan first, so that declining changes nothing.
    plan: list[tuple[Instruction, list[tuple[Instruction, int, BasicBlock]]]] = []
    for block in ordered:
        for instruction in block.instructions:
            if instruction.type is typ_void:
                continue
            rewrites: list[tuple[Instruction, int, BasicBlock]] = []
            for use in instruction.uses:
                user = use.user
                if not isinstance(user, Instruction) or isinstance(user, DbgRecord):
                    continue
                use_block = _use_block(user, use.index)
                if use_block in blocks:
                    continue
                if not dominators.is_reachable(use_block):
                    continue
                exit_block = next(
                    (
                        exit
                        for exit in exits
                        if dominators.dominates(block, exit)
                        and dominators.dominates(exit, use_block)
                    ),
                    None,
                )
                if exit_block is None:
                    return None
                rewrites.append((user, use.index, exit_block))
            if rewrites:
                plan.append((instruction, rewrites))
    added: list[Phi] = []
    for instruction, rewrites in plan:
        phis: dict[BasicBlock, Phi] = {}
        for user, index, exit_block in rewrites:
            phi = phis.get(exit_block)
            if phi is None:
                operands: list[Value] = []
                for predecessor in exit_block.predecessors():
                    operands += [instruction, predecessor]
                phi = Phi(None, instruction.type, operands)
                phi.name = fresh_name(f"{instruction.name}.lcssa")
                phi._parent = exit_block
                exit_block.instructions.insert(0, phi)
                phis[exit_block] = phi
                added.append(phi)
            set_operand(user, index, phi)
    return added


def remove_trivial_phis(phis: Iterable[Phi]) -> None:
    """Replace each phi whose inputs are all one value by that value."""
    for phi in phis:
        if phi._parent is None:
            continue
        values = {id(value): value for value in phi.operands[0::2] if value is not phi}
        if len(values) != 1:
            continue
        (value,) = values.values()
        replace_all_uses_with(phi, value)
        erase_instruction(phi)
