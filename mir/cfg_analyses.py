"""What the control flow analyses say about the printed MIR, for
`cg_test.py --print-analysis=cfg.NAME` (mir/notes.py, doc/mir_tests.md).

- `cfg.frequency`: each block's frequency, the frequency of each edge into
  it, and the probability of each edge out of it, as every
  frequency-driven pass computes them (mir/branch_probability.py,
  analysis/block_frequency.py).
- `cfg.dominators`: each block's immediate dominator, its children in the
  dominator tree and its dominance frontier (graph/dominance.py).
- `cfg.postdominators`: the same for the reversed CFG, whose root stands
  for every block without successors, `^exit` and traps alike.

The text is meant to be easy to reproduce by another implementation:
blocks by name, lists in the order of the function's blocks (edges in the
order of the block's edges), probabilities as reduced fractions of the
integer weights they come from, and frequencies, which are floating point,
with six decimals.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass
from fractions import Fraction

from analysis.block_frequency import BlockFrequencyInfo, compute_block_frequencies
from graph.dominance import compute_dominator_tree, dominance_frontiers
from graph.loops import compute_loopinfo
from ir.ir import Block, BlockEdge, predecessor_blocks, successor_blocks

from .branch_probability import mir_branch_probabilities, successor_weights
from .mifunction import MIFunction, get_value_name, successor_probabilities
from .notes import Notes


def _frequency_text(frequency: float) -> str:
    return f"{frequency:.6f}"


def _edge_frequency(frequencies: BlockFrequencyInfo[Block], edge: BlockEdge) -> float:
    source = edge.source
    if source not in frequencies.branches.probabilities:
        return 0.0
    index = next(i for i, out in enumerate(source.outs) if out is edge)
    return frequencies.edge_frequency(source, index)


def _probability_text(probability: Fraction) -> str:
    if probability.denominator == 1:
        return str(probability.numerator)
    return f"{probability.numerator}/{probability.denominator}"


def frequency_notes(function: MIFunction) -> Notes:
    """Per block `block F`, then `in` with the frequency of each edge into
    it, and `out` with the probability of each edge out of it, `recorded`
    when the block carries probabilities and `estimated` when they are
    guessed (doc/branch_probability.md). A block the entry does not reach
    is `unreachable`; a closed cycle runs `inf` times."""
    notes = Notes()
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    frequencies = compute_block_frequencies(loops, mir_branch_probabilities(loops))
    exit_block = function.exit()
    for block in function.blocks:
        if block not in loops.node2loop:
            notes.add(block, "unreachable")
            continue
        notes.add(block, f"block {_frequency_text(frequencies.frequency(block))}")
        incoming = " ".join(
            f"^{get_value_name(edge.source)} "
            f"{_frequency_text(_edge_frequency(frequencies, edge))}"
            for edge in block.ins
        )
        notes.add(block, f"in {incoming}".rstrip())
        outs = block.outs
        if len(outs) < 2:
            weights: tuple[int, ...] = (1,) * len(outs)
            source = ""
        else:
            weights = successor_weights(loops, block, exit_block)
            recorded = successor_probabilities(block) is not None
            source = " recorded" if recorded else " estimated"
        total = sum(weights)
        outgoing = " ".join(
            f"^{get_value_name(edge.dest)} {_probability_text(Fraction(weight, total))}"
            for edge, weight in zip(outs, weights, strict=True)
        )
        notes.add(block, f"out {outgoing}".rstrip() + source)
    return notes


def _block_list(blocks: Iterable[Block | None], order: dict[Block, int]) -> str:
    """The blocks by name in the function's order; the virtual root of the
    post-dominator tree, `None`, is left out."""
    listed = sorted(
        (block for block in blocks if block is not None), key=order.__getitem__
    )
    return " ".join(f"^{get_value_name(block)}" for block in listed)


def _add_tree_notes(
    notes: Notes,
    block: Block,
    parent: str,
    idom: Block | None,
    children: Iterable[Block | None],
    frontier: Iterable[Block | None],
    order: dict[Block, int],
) -> None:
    notes.add(block, f"{parent} {'-' if idom is None else f'^{get_value_name(idom)}'}")
    notes.add(block, f"children {_block_list(children, order)}".rstrip())
    notes.add(block, f"frontier {_block_list(frontier, order)}".rstrip())


def dominator_notes(function: MIFunction) -> Notes:
    """Per block `idom` (`-` for the entry), `children` and `frontier`; a
    block the entry does not reach is `unreachable`."""
    tree = compute_dominator_tree(
        function.entry(), predecessor_blocks, successor_blocks
    )
    frontiers = dominance_frontiers(tree, predecessor_blocks)
    order = {block: index for index, block in enumerate(function.blocks)}
    notes = Notes()
    for block in function.blocks:
        if not tree.is_reachable(block):
            notes.add(block, "unreachable")
            continue
        idom = tree.immediate_dominator(block)
        children = tree.children(block)
        _add_tree_notes(notes, block, "idom", idom, children, frontiers[block], order)
    return notes


@dataclass(slots=True)
class _ReversedCFG:
    """The CFG with its edges reversed and a virtual root, `None`, in front
    of the blocks without successors."""

    sinks: list[Block]

    def successors(self, node: Block | None) -> list[Block | None]:
        if node is None:
            return list(self.sinks)
        return list(predecessor_blocks(node))

    def predecessors(self, node: Block | None) -> list[Block | None]:
        if node is None:
            return []
        blocks: list[Block | None] = list(successor_blocks(node))
        if not blocks:
            blocks.append(None)
        return blocks


def postdominator_notes(function: MIFunction) -> Notes:
    """Per block `ipdom` (`-` where only the virtual root post-dominates
    it), `children` and `frontier`, the blocks whose branches decide
    whether it runs; a block from which no path ends is `no exit`."""
    graph = _ReversedCFG([block for block in function.blocks if not block.outs])
    tree = compute_dominator_tree(None, graph.predecessors, graph.successors)
    frontiers = dominance_frontiers(tree, graph.predecessors)
    order = {block: index for index, block in enumerate(function.blocks)}
    notes = Notes()
    for block in function.blocks:
        if not tree.is_reachable(block):
            notes.add(block, "no exit")
            continue
        ipdom = tree.immediate_dominator(block)
        children = tree.children(block)
        _add_tree_notes(notes, block, "ipdom", ipdom, children, frontiers[block], order)
    return notes
