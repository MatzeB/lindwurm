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

`form_lcssa()` gives each value of a loop that is used after it a phi in the
exit block, as LLVM's LCSSA pass does: every use outside the loop then reads
the phi, and a pass that changes how the loop computes the value has one
place to rewrite. A use behind one exit reads that exit's phi. A use that
several exits reach, behind the join of the paths from them (the character
`getc` returned, read after either of two exits of SPASS's `dfg_lex`),
gets the value by SSA reconstruction, as LLVM's `SSAUpdater` gives it: each
of those exits has its phi, and a block where the paths of different exits
meet a phi of their phis. A join phi whose inputs are all one value is that
value, so a use one exit dominates reads its phi as before. Both kinds are
planned before anything changes; `form_lcssa()` declines, changing
nothing, where a path to a use leaves the loop at an exit that the value's
block does not dominate, or comes from an unreachable block or from the
function's entry without leaving the loop. It also declines where an exit
block is entered from outside the loop too, since the phi's input on such
an edge would itself be a use outside the loop, and where a value is
`swifterror` storage, which no phi may take. Tokens cannot go through a phi
either; their uses stay as they are, as LLVM's LCSSA leaves them
(`isLCSSAForm()` with `IgnoreTokens`).
`remove_trivial_phis()` folds such phis back afterwards: their block has a
single predecessor, or all its predecessors pass the same value, also once
the phis it reads are folded.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable

from graph.dominance import DominatorTree
from llvm_analysis.loops import LoopBlocks
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.instructions import Alloca, Br, DbgRecord, Phi, Switch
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


# Where a use outside the loop finds the loop's value: the phi of an exit
# block, or the phi of a block where the paths from several exits join.
type _Source = tuple[bool, BasicBlock]
_EXIT = True
_JOIN = False


class _Reconstruction:
    """The plan of the phis that carry one value of the loop to its uses
    behind several exits: `start[block]` is the source of the value at the
    start of a block on the way back from such a use to the exits, `inputs`
    those of each join's phi, one per incoming edge."""

    def __init__(self) -> None:
        self.start: dict[BasicBlock, _Source] = {}
        self.inputs: dict[BasicBlock, list[_Source]] = {}
        # Joins whose phi would be trivial, and the source they are.
        self.replaced: dict[BasicBlock, _Source] = {}

    def resolve(self, source: _Source) -> _Source:
        while source[0] is _JOIN and source[1] in self.replaced:
            source = self.replaced[source[1]]
        return source


def _plan_reconstruction(
    loop: LoopBlocks,
    dominators: DominatorTree[BasicBlock],
    available: list[BasicBlock],
    use_blocks: list[BasicBlock],
) -> _Reconstruction | None:
    """The sources of the value at `use_blocks`, from the phis of the exits
    in `available`; None where some path to a use does not leave the loop
    through one of them."""
    blocks = loop.blocks
    exits = dict.fromkeys(available)
    # Walk back from the uses to the exits; every block on the way is
    # reachable and outside the loop.
    region: dict[BasicBlock, None] = {}
    worklist = [block for block in use_blocks if block not in exits]
    while worklist:
        block = worklist.pop()
        if block in region:
            continue
        region[block] = None
        predecessors = block.predecessors()
        if not predecessors:
            return None
        for predecessor in predecessors:
            if predecessor in exits:
                continue
            if predecessor in blocks or not dominators.is_reachable(predecessor):
                return None
            worklist.append(predecessor)
    plan = _Reconstruction()
    for block in exits:
        plan.start[block] = (_EXIT, block)
    joins = [b for b in region if len(dict.fromkeys(b.predecessors())) > 1]
    for block in joins:
        plan.start[block] = (_JOIN, block)
    # The other blocks have one predecessor, and the value of that.
    for block in region:
        chain: list[BasicBlock] = []
        current = block
        while current not in plan.start:
            chain.append(current)
            (current,) = dict.fromkeys(current.predecessors())
        for link in chain:
            plan.start[link] = plan.start[current]
    for block in joins:
        plan.inputs[block] = [plan.start[p] for p in block.predecessors()]
    # A join whose inputs are one source besides itself is that source,
    # until none is left.
    changed = True
    while changed:
        changed = False
        for block in joins:
            own = (_JOIN, block)
            if block in plan.replaced:
                continue
            sources = {plan.resolve(s): None for s in plan.inputs[block]}
            sources.pop(own, None)
            if len(sources) == 1:
                (plan.replaced[block],) = sources
                changed = True
    return plan


def form_lcssa(
    loop: LoopBlocks,
    dominators: DominatorTree[BasicBlock],
    fresh_name: Callable[[str], str],
) -> list[Phi] | None:
    """Put `loop` into LCSSA form; return the phis added, those of exit
    blocks before those of joins, or None where a value cannot get them."""
    blocks = loop.blocks
    function = loop.header.parent
    ordered = [block for block in function.basic_blocks if block in blocks]
    exits: list[BasicBlock] = []
    for block in ordered:
        for successor in block.successors():
            if successor not in blocks and successor not in exits:
                exits.append(successor)
    # Plan first, so that declining changes nothing. A use reads the phi of
    # the exit that dominates it, or a source of the reconstruction.
    plan: list[
        tuple[
            Instruction,
            list[tuple[Instruction, int, BasicBlock, bool]],
            _Reconstruction | None,
        ]
    ] = []
    for block in ordered:
        for instruction in block.instructions:
            if instruction.type is typ_void or instruction.type is typ_token:
                continue
            rewrites: list[tuple[Instruction, int, BasicBlock, bool]] = []
            reconstructed: list[BasicBlock] = []
            for use in instruction.uses:
                user = use.user
                if not isinstance(user, Instruction) or isinstance(user, DbgRecord):
                    continue
                use_block = _use_block(user, use.index)
                if use_block in blocks:
                    continue
                if not dominators.is_reachable(use_block):
                    continue
                if isinstance(instruction, Alloca) and instruction.swifterror:
                    return None
                exit_block = next(
                    (
                        exit
                        for exit in exits
                        if dominators.dominates(block, exit)
                        and dominators.dominates(exit, use_block)
                    ),
                    None,
                )
                if exit_block is not None:
                    if any(p not in blocks for p in exit_block.predecessors()):
                        return None
                    rewrites.append((user, use.index, exit_block, True))
                    continue
                rewrites.append((user, use.index, use_block, False))
                reconstructed.append(use_block)
            if not rewrites:
                continue
            reconstruction = None
            if reconstructed:
                available = [
                    exit
                    for exit in exits
                    if dominators.dominates(block, exit)
                    and all(p in blocks for p in exit.predecessors())
                ]
                reconstruction = _plan_reconstruction(
                    loop, dominators, available, reconstructed
                )
                if reconstruction is None:
                    return None
            plan.append((instruction, rewrites, reconstruction))
    added: list[Phi] = []
    joined: list[Phi] = []
    for instruction, rewrites, reconstruction in plan:
        phis: dict[_Source, Phi] = {}
        for user, index, use_block, direct in rewrites:
            if direct:
                source: _Source = (_EXIT, use_block)
            else:
                assert reconstruction is not None
                source = reconstruction.resolve(reconstruction.start[use_block])
            phi = _source_phi(
                instruction, source, reconstruction, phis, added, joined, fresh_name
            )
            set_operand(user, index, phi)
    return added + joined


def _source_phi(
    instruction: Instruction,
    source: _Source,
    reconstruction: _Reconstruction | None,
    phis: dict[_Source, Phi],
    added: list[Phi],
    joined: list[Phi],
    fresh_name: Callable[[str], str],
) -> Phi:
    """The phi of `source`, made with those of the sources it reads."""
    phi = phis.get(source)
    if phi is not None:
        return phi
    kind, block = source
    operands: list[Value] = []
    for predecessor in block.predecessors():
        operands += [instruction, predecessor]
    phi = Phi(None, instruction.type, operands)
    name = instruction.name or ""
    phi.name = fresh_name(f"{name}.lcssa" if kind is _EXIT else name)
    phi._parent = block
    block.instructions.insert(0, phi)
    phis[source] = phi
    if kind is _EXIT:
        added.append(phi)
        return phi
    assert reconstruction is not None
    for number, input_source in enumerate(reconstruction.inputs[block]):
        resolved = reconstruction.resolve(input_source)
        value = _source_phi(
            instruction, resolved, reconstruction, phis, added, joined, fresh_name
        )
        set_operand(phi, 2 * number, value)
    # After the joins it reads, which fold first.
    joined.append(phi)
    return phi


def remove_trivial_phis(phis: Iterable[Phi]) -> None:
    """Replace each phi whose inputs are all one value by that value, until
    none is left: folding one phi can make another trivial."""
    pending = list(phis)
    changed = True
    while changed:
        changed = False
        for phi in pending:
            if phi._parent is None:
                continue
            values = {value: value for value in phi.operands[0::2] if value is not phi}
            if len(values) != 1:
                continue
            (value,) = values
            replace_all_uses_with(phi, value)
            erase_instruction(phi)
            changed = True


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
