"""Loop forms that LLVM's loop passes rely on, made for one loop at a time.

`simplify_loop()` brings a loop into LLVM's LoopSimplify form: a preheader,
the one block outside the loop that enters it and branches nowhere else; a
single latch; and exit blocks that only the loop reaches. It adds blocks as
`SplitBlockPredecessors()` does, with phis taking the values that arrive
along the edges moved; where those are all one value, including literals
from the module's constant pool, the phi takes it and the new block gets none. It
counts edges, not blocks: a predecessor that branches to the header twice
still needs a preheader or latch of its own. It
declines where a predecessor ends in something other than `br` or `switch`,
whose edges it cannot move, and checks that before it changes anything.

`enter_loop()` is what a loop around the one being transformed needs: one
block outside it at whose end code can go that its blocks read. It adds a
preheader only where there is no such block, and moves the normal edge of an
`invoke` as well.

`form_lcssa()` gives each value of a loop that is used after it a phi in the
exit block, as LLVM's LCSSA pass does: every use outside the loop then reads
the phi, and a pass that changes how the loop computes the value has one
place to rewrite. Where several exits would have to merge the value, which
needs SSA reconstruction, it declines and changes nothing. It also declines
where the exit block is entered from outside the loop too, since the phi's
input on such an edge would itself be a use outside the loop, and where a
value is `swifterror` storage, which no phi may take. Tokens cannot go
through a phi either; their uses stay as they are, as LLVM's LCSSA leaves
them (`isLCSSAForm()` with `IgnoreTokens`).
`remove_trivial_phis()` folds such phis back afterwards: their block has a
single predecessor, or all its predecessors pass the same value.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable

from graph.dominance import DominatorTree
from llvm_analysis.loops import LoopBlocks
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.instructions import Alloca, Br, DbgRecord, Invoke, Phi, Switch
from llvm_ir.transform import erase_instruction, replace_all_uses_with, set_operand
from llvm_ir.types import typ_token, typ_void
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
    ordered: list[BasicBlock],
) -> list[Phi] | None:
    """Put `loop` into LCSSA form; return the phis added, or None where that
    needs more than one phi per value and exit. `ordered` are its blocks in
    function order."""
    blocks = loop.blocks
    exits: list[BasicBlock] = []
    for block in ordered:
        for successor in block.successors():
            if successor not in blocks and successor not in exits:
                exits.append(successor)
    # Plan first, so that declining changes nothing.
    plan: list[tuple[Instruction, list[tuple[Instruction, int, BasicBlock]]]] = []
    for block in ordered:
        for instruction in block.instructions:
            if instruction.type is typ_void or instruction.type is typ_token:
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
                if any(p not in blocks for p in exit_block.predecessors()):
                    return None
                if isinstance(instruction, Alloca) and instruction.swifterror:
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
                phi.name = fresh_name(f"{instruction.name or ''}.lcssa")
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
        values = {value: value for value in phi.operands[0::2] if value is not phi}
        if len(values) != 1:
            continue
        (value,) = values
        replace_all_uses_with(phi, value)
        erase_instruction(phi)


def _split_predecessors(
    block: BasicBlock,
    predecessors: list[BasicBlock],
    name: str,
    position: int,
    fresh_name: Callable[[str], str],
) -> BasicBlock:
    """A new block at `position` of the function that `predecessors` branch
    to instead of `block`, and that branches to `block`."""
    function = block.parent
    new = BasicBlock()
    new.name = fresh_name(name)
    new._parent = function
    function.basic_blocks.insert(position, new)
    # Rewiring appends uses to the new block. LCSSA takes its predecessor
    # order from those uses, so preserve edge order instead of identity hashes.
    moved = dict.fromkeys(predecessors)
    for predecessor in moved:
        terminator = predecessor.terminator()
        for index, operand in enumerate(terminator.operands):
            if operand is block:
                set_operand(terminator, index, new)
    for phi in [inst for inst in block.instructions if isinstance(inst, Phi)]:
        kept: list[Value] = []
        incoming: list[Value] = []
        operands = phi.operands
        for index in range(0, len(operands), 2):
            if operands[index + 1] in moved:
                incoming += [operands[index], operands[index + 1]]
            else:
                kept += [operands[index], operands[index + 1]]
        values = dict.fromkeys(incoming[0::2])
        if len(set(incoming[1::2])) == 1:
            # Parallel edges from one block carry the same value.
            value = incoming[0]
        elif len(values) == 1:
            (value,) = values
        else:
            merged = Phi(None, phi.type, incoming)
            merged.name = fresh_name(f"{phi.name}.merge" if phi.name else "merge")
            merged._parent = new
            new.instructions.append(merged)
            value = merged
        for operand_index, operand in enumerate(phi.operands):
            operand.uses[:] = [
                use
                for use in operand.uses
                if not (use.user is phi and use.index == operand_index)
            ]
        phi.operands = [*kept, value, new]
        phi.__post_init__()
    branch = Br(new, [block])
    new.instructions.append(branch)
    return new


def _movable(predecessors: Iterable[BasicBlock]) -> bool:
    return all(
        isinstance(predecessor.terminator(), (Br, Switch))
        for predecessor in predecessors
    )


def enter_loop(loop: LoopBlocks, fresh_name: Callable[[str], str]) -> bool | None:
    """See that a single edge enters `loop` from outside, from a block that can
    compute in front of its terminator what the loop reads: a terminator with
    a result, an `invoke`, may define some of it. Return whether a preheader
    had to be added for that, None where there has to be one and the edges
    cannot be moved. The caller's loops miss the new block."""
    header = loop.header
    outside = [p for p in header.predecessors() if p not in loop.blocks]
    if len(outside) == 1 and outside[0].terminator().type is typ_void:
        return False
    for predecessor in outside:
        terminator = predecessor.terminator()
        if isinstance(terminator, Invoke):
            if terminator.unwind_destination is header:
                return None
        elif not isinstance(terminator, (Br, Switch)):
            return None
    if not outside:
        return None
    _split_predecessors(
        header,
        list(dict.fromkeys(outside)),
        f"{header.name or ''}.preheader",
        header.parent.basic_blocks.index(header),
        fresh_name,
    )
    return True


def simplify_loop(loop: LoopBlocks, fresh_name: Callable[[str], str]) -> bool:
    """Give `loop` a preheader, one latch and dedicated exits; return whether
    it has them. New blocks inside the loop join `loop.blocks`. Where it
    declines, the function is unchanged."""
    header = loop.header
    blocks = loop.blocks
    function = header.parent
    # One entry per edge, so that parallel edges count.
    outside = [p for p in header.predecessors() if p not in blocks]
    inside = [p for p in header.predecessors() if p in blocks]
    if not outside or not inside:
        return False
    needs_preheader = not (len(outside) == 1 and len(outside[0].successors()) == 1)
    needs_latch = len(inside) > 1
    # The backedge block branches only to the header, so it changes neither
    # the exits nor their predecessors in the loop: plan them all now.
    ordered = [block for block in function.basic_blocks if block in blocks]
    exits: list[BasicBlock] = []
    for block in ordered:
        for successor in block.successors():
            if successor not in blocks and successor not in exits:
                exits.append(successor)
    split_exits: list[tuple[BasicBlock, list[BasicBlock]]] = []
    for exit_block in exits:
        predecessors = list(dict.fromkeys(exit_block.predecessors()))
        if all(p in blocks for p in predecessors):
            continue
        split_exits.append((exit_block, [p for p in predecessors if p in blocks]))
    if needs_preheader and not _movable(outside):
        return False
    if needs_latch and not _movable(inside):
        return False
    if not all(_movable(from_loop) for _, from_loop in split_exits):
        return False
    if needs_preheader:
        position = function.basic_blocks.index(header)
        _split_predecessors(
            header,
            list(dict.fromkeys(outside)),
            f"{header.name or ''}.preheader",
            position,
            fresh_name,
        )
    if needs_latch:
        latches = list(dict.fromkeys(inside))
        position = max(function.basic_blocks.index(p) for p in latches) + 1
        backedge = _split_predecessors(
            header, latches, f"{header.name or ''}.backedge", position, fresh_name
        )
        blocks.add(backedge)
    for exit_block, from_loop in split_exits:
        position = function.basic_blocks.index(exit_block)
        _split_predecessors(
            exit_block, from_loop, f"{header.name or ''}.loopexit", position, fresh_name
        )
    return True
