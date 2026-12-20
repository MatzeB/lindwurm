"""Read-only MIR analyses and their full verification comparisons.

All graph views use the function entry and ordered outgoing successor slots.
The comparisons see two independent results for the same block objects.
"""

from __future__ import annotations

from collections.abc import Collection
from struct import pack

from analysis.block_frequency import (
    BlockFrequencyInfo,
    BranchProbabilityInfo,
    compute_block_frequencies,
)
from graph.dominance import DominatorTree, compute_dominator_tree
from graph.loops import Loop, LoopInfo, compute_loopinfo
from ir.ir import Block, predecessor_blocks, successor_blocks
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import MIFunction, get_value_name
from passes.analysis import CFG, AnalysisManager, analysis


def _label(block: Block | None) -> str:
    return "none" if block is None else f"^{get_value_name(block)}"


def _blocks(field: str, old: Collection[Block], new: Collection[Block]) -> str | None:
    if len(old) != len(new):
        return f"{field} length {len(old)} != {len(new)}"
    for i, (a, b) in enumerate(zip(old, new, strict=True)):
        if a is not b:
            return f"{field}[{i}] {_label(a)} != {_label(b)}"
    return None


def compare_dominators(
    _function: MIFunction, old: DominatorTree[Block], new: DominatorTree[Block]
) -> str | None:
    if old.root.node is not new.root.node:
        return f"root {_label(old.root.node)} != {_label(new.root.node)}"
    if diff := _blocks("preorder", old.preorder, new.preorder):
        return diff
    if diff := _blocks("reachable", old.nodes, new.nodes):
        return diff
    for block in new.preorder:
        a, b = old.nodes[block], new.nodes[block]
        if a.node is not b.node:
            return f"node {_label(a.node)} != {_label(b.node)}"
        x, y = old.immediate_dominator(block), new.immediate_dominator(block)
        if x is not y:
            return f"{_label(block)} idom {_label(x)} != {_label(y)}"
        left, right = (a.depth, a.pre, a.last), (b.depth, b.pre, b.last)
        if left != right:
            return f"{_label(block)} (depth, pre, last) {left} != {right}"
        if diff := _blocks("children", old.children(block), new.children(block)):
            return f"{_label(block)} {diff}"
    return None


@analysis(preserved_by=(CFG,), compare=compare_dominators)
def dominators(
    function: MIFunction, _am: AnalysisManager[MIFunction]
) -> DominatorTree[Block]:
    return compute_dominator_tree(
        function.entry(), predecessor_blocks, successor_blocks
    )


def _loop_pairs(old: LoopInfo[Block], new: LoopInfo[Block]) -> str | None:
    # Pair by ordered membership. Never recurse on the depth of a loop nest.
    pending = [(old.root, new.root)]
    while pending:
        left, right = pending.pop()
        if left.depth != right.depth:
            return f"loop depth {left.depth} != {right.depth}"
        if len(left.members) != len(right.members):
            return f"loop size {len(left.members)} != {len(right.members)}"
        for a, b in zip(left.members, right.members, strict=True):
            if isinstance(a, Loop) and isinstance(b, Loop):
                if a.parent is not left or b.parent is not right:
                    return "inconsistent loop parent"
                pending.append((a, b))
            elif isinstance(a, Block) and isinstance(b, Block):
                if a is not b:
                    return f"loop member {_label(a)} != {_label(b)}"
                if (
                    old.node2loop.get(a) is not left
                    or new.node2loop.get(b) is not right
                ):
                    return f"{_label(a)} has a different loop owner"
            else:
                return "loop nesting differs"
    return None


def compare_loops(
    _function: MIFunction, old: LoopInfo[Block], new: LoopInfo[Block]
) -> str | None:
    if old.root.parent is not None:
        return "loop root has a parent"
    return _blocks(
        "loop blocks", list(old.node2loop), list(new.node2loop)
    ) or _loop_pairs(old, new)


def _same_float(a: float, b: float) -> bool:
    return pack("!d", a) == pack("!d", b)


def compare_branches(
    _function: MIFunction,
    old: BranchProbabilityInfo[Block],
    new: BranchProbabilityInfo[Block],
) -> str | None:
    for name, left, right in (
        ("successors", old.successors, new.successors),
        ("probabilities", old.probabilities, new.probabilities),
        ("header weights", old.header_weights, new.header_weights),
    ):
        if diff := _blocks(name, left, right):
            return diff
    for block, targets in new.successors.items():
        if diff := _blocks("successors", old.successors[block], targets):
            return f"{_label(block)} {diff}"
        x, y = old.probabilities[block], new.probabilities[block]
        if len(x) != len(y):
            return f"{_label(block)} probability count {len(x)} != {len(y)}"
        for i, (a, b) in enumerate(zip(x, y, strict=True)):
            if not _same_float(a, b):
                return f"{_label(block)} probability[{i}] {a} != {b}"
    for block, weight in new.header_weights.items():
        if old.header_weights[block] != weight:
            return (
                f"{_label(block)} header weight {old.header_weights[block]} != {weight}"
            )
    return None


def compare_frequencies(
    function: MIFunction, old: BlockFrequencyInfo[Block], new: BlockFrequencyInfo[Block]
) -> str | None:
    if diff := compare_branches(function, old.branches, new.branches):
        return diff
    if diff := _blocks("frequencies", old.frequencies, new.frequencies):
        return diff
    for block, value in new.frequencies.items():
        cached = old.frequencies[block]
        if not _same_float(cached, value):
            return f"{_label(block)} frequency {cached} != {value}"
    if not _same_float(old.largest, new.largest):
        return f"largest frequency {old.largest} != {new.largest}"
    return None


@analysis(preserved_by=(CFG,), compare=compare_loops)
def loops(function: MIFunction, _am: AnalysisManager[MIFunction]) -> LoopInfo[Block]:
    return compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)


@analysis(compare=compare_branches)
def branch_probabilities(
    _function: MIFunction, am: AnalysisManager[MIFunction]
) -> BranchProbabilityInfo[Block]:
    return mir_branch_probabilities(am.get_analysis(loops))


@analysis(compare=compare_frequencies)
def frequencies(
    _function: MIFunction, am: AnalysisManager[MIFunction]
) -> BlockFrequencyInfo[Block]:
    return compute_block_frequencies(
        am.get_analysis(loops), am.get_analysis(branch_probabilities)
    )


def preserve_flow(am: AnalysisManager[MIFunction] | None) -> None:
    """For edits that keep the ordered CFG and every branch weight input."""
    if am is not None:
        am.mark_cfg_analyses_preserved()
        am.mark_analyses_preserved(branch_probabilities, frequencies)
