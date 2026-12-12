"""Which blocks a profile calls cold.

`is_cold_frequency(function, frequency)` says whether a block that runs
`frequency` times per call of `function` is one that training ran no more
often than the module's cold count, as LLVM's
`ProfileSummaryInfo::isColdBlock()`: with `profile entry=100 cold=1` in the
function's header, a block of frequency 0.01 ran once and is cold, one of
0.02 ran twice and is not. Every block of a `COLD` function is cold, none
of a function without profile counts.

`cold_blocks(function)` computes the frequencies of the current CFG and
gives the cold blocks; a pass that has frequencies at hand asks
`is_cold_frequency()` instead. doc/cold_code.md lists who asks.
"""

from __future__ import annotations

from analysis.block_frequency import compute_block_frequencies
from graph.loops import compute_loopinfo
from ir.ir import Block, predecessor_blocks, successor_blocks
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import COLD, MIFunction


def is_cold_frequency(function: MIFunction, frequency: float) -> bool:
    if function.has_property(COLD):
        return True
    counts = function.profile_counts
    if counts is None:
        return False
    # The count LLVM compares is rounded to the nearest integer.
    return counts.entry == 0 or counts.entry * frequency < counts.cold + 0.5


def cold_blocks(function: MIFunction) -> set[Block]:
    """The cold blocks of `function`, for membership tests only: their order
    in the set is arbitrary."""
    if function.has_property(COLD):
        return set(function.blocks)
    if function.profile_counts is None:
        return set()
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    frequencies = compute_block_frequencies(loops, mir_branch_probabilities(loops))
    return {
        block
        for block in function.blocks
        if is_cold_frequency(function, frequencies.frequency(block))
    }
