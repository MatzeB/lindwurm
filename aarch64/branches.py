"""Plan fallthroughs and relax conditional branches in instruction units.

A conditional branch whose targets both need a jump branches to the
likelier one, by the block's probabilities or the static estimate.

No padding or literal pools inside a function yet. Each non-pseudo operation
emits one instruction except direct branches, whose expansions are counted here.
An invoke continues on its normal edge. The abnormal dispatch emits no code.
"""

from __future__ import annotations

from dataclasses import dataclass

from analysis.block_frequency import BranchProbabilityInfo
from graph.loops import compute_loopinfo
from ir.ir import Block, Operation, predecessor_blocks, successor_blocks
from mir.arbitrary import ARBITRARY_STATE
from mir.branch_probability import mir_branch_probabilities, prefers_second
from mir.emitted_blocks import emitted_blocks
from mir.infinite_loops import LOOP_INFINITE
from mir.mifunction import MIFunction, successor_probabilities
from mir.mioperation import operand_constraints
from mir.registers import assigned_register
from mir.traits import NO_CODE
from mir.verify_quick import encoded_register
from passes.refusal import RefusedInputError

from .calls import BL_INVOKE, BLR_INVOKE, TAIL_JUMPS
from .gen import instructions as i
from .inline_asm import INLINEASM_BR, AsmProperties
from .instruction_lists import (
    BIT_TESTS,
    GUARD_LENGTHS,
    INLINE_ASM,
    REGISTER_CONDITIONS,
    TLS_LENGTHS,
)
from .isel.jump_tables import JUMP_TABLE_DEST_INSTRUCTIONS, is_jump_table_dest


def emits_instruction(op: Operation) -> bool:
    if op.name in (i.I_FMOVHr, i.I_FMOVSr, i.I_FMOVDr):
        # A low-lane transfer can use the existing H, S or D view. In the
        # widening direction the other lanes are undefined.
        src = encoded_register(
            operand_constraints(op)[0], assigned_register(op.operands[0].value)
        )
        dst = encoded_register(op.results[0].type, assigned_register(op.results[0]))
        return src is None or src is not dst
    return (
        op.name not in (ARBITRARY_STATE, LOOP_INFINITE, i.I_B, i.I_Bcc)
        and op.name not in REGISTER_CONDITIONS
        and not op.has_trait(NO_CODE)
    )


@dataclass(slots=True)
class Branch:
    target: Block
    cond: int | None = None
    expanded: bool = False


class _Estimates:
    """The static probabilities of a function's blocks, computed the first
    time a branch without its own needs them."""

    __slots__ = ("function", "info")

    def __init__(self, function: MIFunction) -> None:
        self.function = function
        self.info: BranchProbabilityInfo[Block] | None = None

    def get(self) -> BranchProbabilityInfo[Block]:
        if self.info is None:
            function = self.function
            loops = compute_loopinfo(
                function.entry(), predecessor_blocks, successor_blocks
            )
            self.info = mir_branch_probabilities(loops)
        return self.info


def _prefers_second(block: Block, estimates: _Estimates) -> bool:
    if successor_probabilities(block) is not None:
        return prefers_second(block)
    return prefers_second(block, estimates.get())


def _branches(block: Block, following: Block, estimates: _Estimates) -> list[Branch]:
    term = block.terminator()
    if term.name in (i.I_RET, i.I_BR, *TAIL_JUMPS) or not block.outs:
        return []
    target = block.outs[0].dest
    result = []
    if term.name is i.I_Bcc or term.name in REGISTER_CONDITIONS:
        other = block.outs[1].dest
        cond = (
            term.props(i.BccProperties).cond
            if term.name is i.I_Bcc
            else REGISTER_CONDITIONS[term.name]
        )
        # AL and NV both branch unconditionally.
        if target is not other and cond < 14:
            # Neither falls through: branch to the likelier target, such as
            # a loop's back edge, and jump to the other.
            if target is following or (
                other is not following and _prefers_second(block, estimates)
            ):
                target, other = other, target
                cond ^= 1
            result.append(Branch(target, cond))
            target = other
    elif term.name not in (i.I_B, LOOP_INFINITE, BL_INVOKE, BLR_INVOKE, INLINEASM_BR):
        raise RefusedInputError(f"unsupported AArch64 terminator {term.name.name}")
    if target is not following:
        result.append(Branch(target))
    return result


def _asm_size(template: str) -> int:
    """Budget one instruction per statement, like LLVM. Include both
    separator spellings, even in comments. Directives can emit more."""
    return 1 + template.count("\n") + template.count(";") + template.count("%%")


def _body_size(block: Block) -> int:
    """Emitted instructions before the planned branches."""
    return sum(
        _asm_size(op.props(AsmProperties).template)
        if op.name in INLINE_ASM
        else JUMP_TABLE_DEST_INSTRUCTIONS
        if is_jump_table_dest(op)
        else GUARD_LENGTHS[op.name]
        if op.name in GUARD_LENGTHS
        else TLS_LENGTHS.get(op.name, emits_instruction(op))
        for op in block
    )


def plan_branches(
    function: MIFunction, *, conditional_bits: int = 19, jump_bits: int = 26
) -> dict[Block, list[Branch]]:
    """Invert an out-of-range conditional branch over a B. Growth can push another
    branch out of range, so recompute positions until none grow."""
    layout = emitted_blocks(function.blocks)
    blocks = layout[:-1]
    estimates = _Estimates(function)
    branches = {
        b: _branches(b, n, estimates) for b, n in zip(blocks, layout[1:], strict=True)
    }
    sizes = {b: _body_size(b) for b in blocks}
    limit = 1 << (conditional_bits - 1)
    reach = 1 << (jump_bits - 1)
    while True:
        cursor = 0
        positions = {}
        for block in blocks:
            positions[block] = cursor
            cursor += sizes[block] + sum(1 + b.expanded for b in branches[block])
        changed = False
        for block in blocks:
            cursor = positions[block] + sizes[block]
            for branch in branches[block]:
                delta = positions[branch.target] - cursor
                if branch.cond is not None and not branch.expanded:
                    bound = 1 << 13 if block.terminator().name in BIT_TESTS else limit
                    if not -bound <= delta < bound:
                        branch.expanded = True
                        changed = True
                elif not -reach <= delta - branch.expanded < reach:
                    raise RefusedInputError(
                        f"@{function.name}: AArch64 B target out of range"
                    )
                cursor += 1 + branch.expanded
        if not changed:
            return branches
