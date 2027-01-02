"""Block merging and conditional tail duplication on AArch64.

`merge_aarch64_blocks()` runs after frame lowering, before block layout.
Two blocks share instructions only when the unwinder sees the same frame
and saves at their tops, and a shared tail only where it sees the same in
front of it: `unwind_entry_states()` and `unwind_state_after()` of
aarch64/unwind.py. Shared tails end in B. See doc/block_merging.md and
doc/aarch64_isel.md, "Block merging". After layout, copy short conditional
tails into loop paths that still jump to them (doc/tail_duplication.md).
"""

from __future__ import annotations

from copy import copy
from functools import partial

from ir.ir import Block, Operation
from mir import analyses
from mir.arbitrary import localize_unallocated_arbitrary
from mir.mifunction import COLD, MIFunction
from mir.mioperation import MIOperationProperties, new_mi_operation
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from scheduler.block_merging import (
    CommonTails,
    block_frequencies,
    block_visits,
    merge_identical_blocks,
)
from scheduler.tail_duplication import duplicate_branch_tails

from .gen import instructions as i
from .isel.jump_tables import is_jump_table_dest
from .policy import AArch64Policy
from .unwind import unwind_entry_states, unwind_state_after

# x86's limits: tails of three instructions or more, the B included, for
# blocks that run at most this often per call.
COMMON_TAILS = 3
COMMON_TAIL_FREQUENCY = 0.05
# Outside loops, tails that end in B from two instructions at any frequency,
# and those that end in RET for blocks a profile calls rare.
SHORT_TAILS = 2


def make_jump(block: Block) -> Operation:
    return new_mi_operation(i.I_B, block)


@managed_pass
def merge_aarch64_blocks(
    function: MIFunction,
    common_tails: int = COMMON_TAILS,
    common_tail_frequency: float = COMMON_TAIL_FREQUENCY,
    short_tails: int = SHORT_TAILS,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """One copy of blocks that emit the same instructions, lead to the same
    blocks and start under the same frame; of blocks that only end the same,
    one copy of at least `common_tails` such instructions for those that run
    at most `common_tail_frequency` times per call."""
    tails = None
    if common_tails > 0:
        tails = CommonTails(
            common_tails,
            common_tail_frequency,
            partial(block_visits, function),
            partial(unwind_state_after, function),
            make_jump,
            short_tails,
            calls=True,
            frequencies=partial(block_frequencies, function),
            returns_at_any_frequency=_zeroes_at_returns(function),
        )
    removed = merge_identical_blocks(
        function, partial(unwind_entry_states, function), tails, make_jump=make_jump
    )
    if not removed:
        analyses.preserve_flow(am)


def _zeroes_at_returns(function: MIFunction) -> bool:
    """Whether the function's returns zero call-used registers, a tail each
    return would repeat (aarch64/zero_call_used_regs.py)."""
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    return policy.zero_call_used_regs != "skip"


def _clone_properties(op: Operation) -> MIOperationProperties | None:
    # Operands carry the address registers. The remaining fields, including
    # page references, are immutable. The shared pass copies constraints.
    # A jump table is relative to the one anchor its address emits.
    if is_jump_table_dest(op):
        return None
    return copy(op.props(MIOperationProperties))


def duplicate_aarch64_branch_tails(function: MIFunction) -> None:
    """Copy through four instructions including the branch, as at LLVM -O3."""
    if function.has_property(COLD) or any(
        a.name in ("minsize", "optsize", "cold") and not a.is_string
        for a in function.attributes
    ):
        return
    duplicate_branch_tails(function, _clone_properties, 4, 0.25, skip_cold=True)
    localize_unallocated_arbitrary(function)
