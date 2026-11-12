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

Probabilities are floats here and never zero: a probability of zero would
make a loop without another exit look like it runs forever.
"""

from __future__ import annotations

from analysis.block_frequency import BranchProbabilityInfo
from analysis.branch_probability import (
    LBH_NONTAKEN_WEIGHT,
    LBH_TAKEN_WEIGHT,
    WEIGHT_DEFAULT,
    WEIGHT_LOWEST_NON_ZERO,
    WEIGHT_NORETURN,
    WEIGHT_UNWIND,
)
from graph.loops import Loop, LoopInfo
from ir.ir import Block

from .mifunction import (
    MIFunction,
    irr_loop_weight,
    is_landing_pad,
    successor_probabilities,
)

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
        if is_landing_pad(target):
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
