"""Branch probabilities of MIR blocks, for block frequencies.

`mir_branch_probabilities(loops)` is what every frequency-driven pass
computes its block frequencies from. A block with
`MIBlockProperties.successor_probabilities` — LLVM's static estimate,
which `llvm2mir` attaches and later passes keep or derive — uses those.
Another block with several successors, made by a pass that has no better
idea, gets the local part of LLVM's estimate: every successor the default
weight, a dead end (no successors: `unreachable`, a trap after a call that
does not return) and a landing pad the lowest, and an edge leaving the
block's loop its weight divided by the trip count of the loop branch
heuristic. See doc/branch_probability.md.

`prefers_second(block, estimates)` says whether a branch whose targets
both need a jump should branch to the second: the likelier target takes
the conditional branch, the other the jump.

`estimate_zero_back_edges(loops)` replaces a profile's zero on a loop back
edge by the estimate, for block layout and emission only.

Probabilities are floats here and never zero: a probability of zero would
make a loop without another exit look like it runs forever.
"""

from __future__ import annotations

from collections.abc import Mapping

from analysis.block_frequency import BranchProbabilityInfo
from analysis.branch_probability import (
    LBH_NONTAKEN_WEIGHT,
    LBH_TAKEN_WEIGHT,
    WEIGHT_DEFAULT,
    WEIGHT_LOWEST_NON_ZERO,
    WEIGHT_NORETURN,
    WEIGHT_UNWIND,
    probabilities_from_weights,
)
from graph.loops import Loop, LoopInfo, LoopRegion, loop_regions
from ir.ir import Block

from .mifunction import (
    MIFunction,
    irr_loop_weight,
    is_landing_pad,
    set_successor_probabilities,
    successor_probabilities,
)
from .returns_twice import is_dispatch

_TRIP_COUNT = LBH_TAKEN_WEIGHT // LBH_NONTAKEN_WEIGHT


def _leaves(loops: LoopInfo[Block], source: Loop[Block], target: Block) -> bool:
    """Whether the edge into `target` leaves `source`, the innermost loop of
    its source block."""
    if source.depth == 0:
        return False
    loop: Loop[Block] | None = loops.node2loop[target]
    while loop is not None and loop.depth >= source.depth:
        if loop is source:
            return False
        loop = loop.parent
    return True


def estimated_weights(
    loops: LoopInfo[Block], block: Block, exit_block: Block
) -> list[int]:
    """The local part of LLVM's `calcEstimatedHeuristics()` for a block
    without probabilities."""
    source = loops.node2loop[block]
    weights = []
    for edge in block.outs:
        target = edge.dest
        if is_landing_pad(target) or is_dispatch(target):
            weight = WEIGHT_UNWIND
        elif not target.outs and target is not exit_block:
            weight = WEIGHT_NORETURN
        else:
            weight = WEIGHT_DEFAULT
        if _leaves(loops, source, target):
            weight = max(WEIGHT_LOWEST_NON_ZERO, weight // _TRIP_COUNT)
        weights.append(weight)
    return weights


def successor_weights(
    loops: LoopInfo[Block], block: Block, exit_block: Block
) -> tuple[int, ...]:
    """The weights of the successor slots of a block with several
    successors, each at least 1, which `mir_branch_probabilities()`
    normalizes: the block's own probabilities if it has them, otherwise
    the estimate."""
    numerators = successor_probabilities(block)
    if numerators is None:
        numerators = tuple(estimated_weights(loops, block, exit_block))
    return tuple(max(numerator, 1) for numerator in numerators)


def zero_back_edge(
    loops: LoopInfo[Block],
    block: Block,
    forward: Mapping[Block, Block],
    regions: dict[Loop[Block], LoopRegion[Block]] | None = None,
) -> bool:
    """Whether the probabilities of `block` give an edge back to the header
    of a loop around it zero, while another edge has some. `forward` maps a
    block that only jumps on to its final target, such as the block of a
    split back edge."""
    numerators = successor_probabilities(block)
    outs = block.outs
    if numerators is None or len(numerators) != len(outs) or not any(numerators):
        return False
    for numerator, edge in zip(numerators, outs, strict=True):
        if numerator:
            continue
        target = forward.get(edge.dest, edge.dest)
        loop = loops.node2loop.get(target)
        if loop is None or loop.depth == 0 or loop.members[0] is not target:
            continue
        if regions is None:
            regions = loop_regions(loops.root)
        elif not regions:
            regions.update(loop_regions(loops.root))
        if block in regions[loop]:
            return True
    return False


def estimate_zero_back_edges(
    loops: LoopInfo[Block], forward: Mapping[Block, Block]
) -> bool:
    """Return whether any probability changed.

    Give every block for which `zero_back_edge()` holds the estimate
    instead of its probabilities, which are then no longer profiled. The
    loop vectorizer gives its loops `!{i32 1, i32 0}` from its own estimate,
    not from what ran: a vector loop that runs once per entry is right to
    sink its increments onto the back edge, but the scalar loop behind
    runtime checks that fail runs every iteration, and laid out by the zero
    it would branch out and jump back each time. Block layout calls this
    when nothing moves code any more, so that a wrong zero costs at most a
    jump out of the loop (doc/block_layout.md, "Joins and profile data")."""
    changed = False
    exit_block: Block | None = None
    regions: dict[Loop[Block], LoopRegion[Block]] = {}
    for block in loops.node2loop:
        if not zero_back_edge(loops, block, forward, regions):
            continue
        if exit_block is None:
            function = block.parent
            assert isinstance(function, MIFunction)
            exit_block = function.exit()
        weights = estimated_weights(loops, block, exit_block)
        set_successor_probabilities(block, probabilities_from_weights(weights))
        changed = True
    return changed


def mir_branch_probabilities(loops: LoopInfo[Block]) -> BranchProbabilityInfo[Block]:
    """The probabilities of the successor slots of every block in `loops`,
    which must describe the function's current CFG."""
    successors: dict[Block, tuple[Block, ...]] = {}
    probabilities: dict[Block, tuple[float, ...]] = {}
    header_weights: dict[Block, int] = {}
    exit_block: Block | None = None
    for block in loops.node2loop:
        weight = irr_loop_weight(block)
        if weight is not None:
            header_weights[block] = weight
        outs = block.outs
        successors[block] = tuple(edge.dest for edge in outs)
        if len(outs) < 2:
            probabilities[block] = (1.0,) * len(outs)
            continue
        if exit_block is None:
            function = block.parent
            assert isinstance(function, MIFunction)
            exit_block = function.exit()
        weights = successor_weights(loops, block, exit_block)
        total = sum(weights)
        probabilities[block] = tuple(weight / total for weight in weights)
    return BranchProbabilityInfo(successors, probabilities, header_weights)


def prefers_second(
    block: Block, estimates: BranchProbabilityInfo[Block] | None = None
) -> bool:
    """Whether the second of the two successors of `block` is likelier than
    the first, by its probabilities, or without those by `estimates` (from
    `mir_branch_probabilities()`); with neither, no."""
    probabilities: tuple[float, ...] | tuple[int, ...] | None = successor_probabilities(
        block
    )
    if probabilities is None and estimates is not None:
        probabilities = estimates.probabilities.get(block)
    return (
        probabilities is not None
        and len(probabilities) == 2
        and probabilities[1] > probabilities[0]
    )
