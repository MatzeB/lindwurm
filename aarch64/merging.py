"""What block merging (scheduler/block_merging.py) takes from AArch64.

`merge_aarch64_blocks()` runs after frame lowering, before block layout.
Two blocks share instructions only when the unwinder sees the same frame
and saves at their tops, and a shared tail only where it sees the same in
front of it: `unwind_entry_states()` and `unwind_state_after()` of
aarch64/unwind.py. Shared tails end in B. See doc/block_merging.md and
doc/aarch64_isel.md, "Block merging".
"""

from __future__ import annotations

from functools import partial

from ir.ir import Block, Operation
from mir import analyses
from mir.mifunction import MIFunction
from mir.mioperation import new_mi_operation
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from scheduler.block_merging import CommonTails, block_visits, merge_identical_blocks

from .gen import instructions as i
from .unwind import unwind_entry_states, unwind_state_after

# x86's limits: tails of three instructions or more, the B included, for
# blocks that run at most this often per call.
COMMON_TAILS = 3
COMMON_TAIL_FREQUENCY = 0.05


def make_jump(block: Block) -> Operation:
    return new_mi_operation(i.I_B, block)


@managed_pass
def merge_aarch64_blocks(
    function: MIFunction,
    common_tails: int = COMMON_TAILS,
    common_tail_frequency: float = COMMON_TAIL_FREQUENCY,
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
        )
    removed = merge_identical_blocks(
        function, partial(unwind_entry_states, function), tails, make_jump=make_jump
    )
    if not removed:
        analyses.preserve_flow(am)
