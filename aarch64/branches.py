"""Plan fallthroughs and relax conditional branches in instruction units.

No padding or literal pools inside a function yet. Each non-pseudo operation
emits one instruction except direct branches, whose expansions are counted here.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Block, Operation, OperationName
from mir.arbitrary import ARBITRARY_STATE
from mir.mifunction import MIFunction
from mir.traits import NO_CODE
from passes.refusal import RefusedInputError

from .gen import instructions as i
from .jump_tables import JUMP_TABLE_DEST_INSTRUCTIONS, is_jump_table_dest

CONDITIONS = (
    "eq",
    "ne",
    "hs",
    "lo",
    "mi",
    "pl",
    "vs",
    "vc",
    "hi",
    "ls",
    "ge",
    "lt",
    "gt",
    "le",
    "al",
    "nv",
)


# Use EQ and NE for the zero and nonzero forms. Inversion then toggles
# the same bit as it does for Bcc.
BIT_TESTS = (i.I_TBZW, i.I_TBZX, i.I_TBNZW, i.I_TBNZX)
_REGISTER_COND: dict[OperationName, int] = {
    i.I_CBZW: 0,
    i.I_CBZX: 0,
    i.I_CBNZW: 1,
    i.I_CBNZX: 1,
    i.I_TBZW: 0,
    i.I_TBZX: 0,
    i.I_TBNZW: 1,
    i.I_TBNZX: 1,
}


def emits_instruction(op: Operation) -> bool:
    return (
        op.name not in (ARBITRARY_STATE, i.I_B, i.I_Bcc)
        and op.name not in _REGISTER_COND
        and not op.has_trait(NO_CODE)
    )


@dataclass(slots=True)
class Branch:
    target: Block
    cond: int | None = None
    expanded: bool = False


def _branches(block: Block, following: Block) -> list[Branch]:
    term = block.terminator()
    if term.name in (i.I_RET, i.I_BR) or not block.outs:
        return []
    target = block.outs[0].dest
    result = []
    if term.name is i.I_Bcc or term.name in _REGISTER_COND:
        other = block.outs[1].dest
        cond = (
            term.props(i.BccProperties).cond
            if term.name is i.I_Bcc
            else _REGISTER_COND[term.name]
        )
        # AL and NV both branch unconditionally.
        if target is not other and cond < 14:
            if target is following:
                target, other = other, target
                cond ^= 1
            result.append(Branch(target, cond))
            target = other
    elif term.name is not i.I_B:
        raise RefusedInputError(f"unsupported AArch64 terminator {term.name.name}")
    if target is not following:
        result.append(Branch(target))
    return result


def _body_size(block: Block) -> int:
    """Emitted instructions before the planned branches."""
    return sum(
        JUMP_TABLE_DEST_INSTRUCTIONS
        if is_jump_table_dest(op)
        else emits_instruction(op)
        for op in block
    )


def plan_branches(
    function: MIFunction, *, conditional_bits: int = 19, jump_bits: int = 26
) -> dict[Block, list[Branch]]:
    """Invert an out-of-range conditional branch over a B. Growth can push another
    branch out of range, so recompute positions until none grow."""
    blocks = function.blocks[:-1]
    branches = {
        b: _branches(b, n) for b, n in zip(blocks, function.blocks[1:], strict=True)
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
