"""Order preference allocation by accumulated frequency and predecessor chains.

Adapt the intended determine_block_order() heuristic in libfirm's beprefalloc:
RPO supplies an acyclic scoring relation, then high-score predecessor chains
are emitted predecessor-first. This is an allocation walk, not block layout;
the function's block list and CFG remain untouched. See doc/regalloc_two_phase.md.
"""

from __future__ import annotations

from collections.abc import Mapping
from math import isnan
from sys import float_info

from analysis.block_frequency import (
    DEFAULT_MAX_FREQUENCY,
    BlockFrequencyInfo,
    compute_block_frequencies,
)
from graph.dfs import postorder
from graph.loops import compute_loopinfo
from ir.ir import Block, predecessor_blocks, successor_blocks
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import MIFunction


def allocation_frequencies(function: MIFunction) -> BlockFrequencyInfo[Block]:
    """Compute the shared frequency snapshot for ordering and affinities."""
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    probabilities = mir_branch_probabilities(loops)
    return compute_block_frequencies(loops, probabilities)


def preference_block_order(
    function: MIFunction, frequencies: Mapping[Block, float] | None = None
) -> list[Block]:
    """Return each block once, favoring high-score predecessor chains.

    Scores sum a block's frequency and earlier-RPO predecessor scores. Later
    predecessors and self edges contribute neither to scoring nor chain walks.
    Chains stop at an already visited predecessor; other join predecessors may
    be allocated later. Ties use stable RPO/edge order. Unreachable blocks are
    appended in storage order, including an unreachable ABI exit.

    An optional frequency map permits profile-derived weights or analysis reuse.
    Closed-loop frequencies and accumulated scores are capped to stay finite.
    After frequency analysis, time is O(V log V + E), space O(V + E).
    """
    if frequencies is None:
        frequencies = allocation_frequencies(function).frequencies
    rpo = postorder((function.entry(),), successors=successor_blocks)
    rpo.reverse()
    positions = {block: i for i, block in enumerate(rpo)}
    predecessors = {
        block: tuple(
            edge.source
            for edge in block.ins
            if positions.get(edge.source, len(rpo)) < positions[block]
        )
        for block in rpo
    }
    scores: dict[Block, float] = {}
    for block in rpo:
        frequency = frequencies.get(block, 0.0)
        if isnan(frequency) or frequency < 0:
            raise ValueError("allocation frequencies must be nonnegative")
        scores[block] = min(
            float_info.max,
            min(frequency, DEFAULT_MAX_FREQUENCY)
            + sum(scores[pred] for pred in predecessors[block]),
        )

    result: list[Block] = []
    seen: set[Block] = set()
    # Python's stable sort retains RPO order for equal scores.
    for seed in sorted(rpo, key=lambda block: -scores[block]):
        block = seed
        chain: list[Block] = []
        while block not in seen:
            seen.add(block)
            chain.append(block)
            incoming = predecessors[block]
            if not incoming:
                break
            # The inspected libfirm source compares the current block's score
            # here, despite its highest-predecessor-cost comment. Use the
            # predecessor score so incoming-edge order cannot override heat.
            block = max(incoming, key=scores.__getitem__)
        result.extend(reversed(chain))
    result.extend(block for block in function.blocks if block not in seen)
    return result
