"""Read-only MIR analyses and their full verification comparisons.

All graph views use the function entry and ordered outgoing successor slots.
The comparisons see two independent results for the same block objects.
"""

from __future__ import annotations

from graph.dominance import DominatorTree, compute_dominator_tree
from ir.ir import Block, predecessor_blocks, successor_blocks
from mir.mifunction import MIFunction, get_value_name
from passes.analysis import CFG, AnalysisManager, analysis


def _label(block: Block | None) -> str:
    return "none" if block is None else f"^{get_value_name(block)}"


def _blocks(field: str, old: list[Block], new: list[Block]) -> str | None:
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
    if diff := _blocks("reachable", list(old.nodes), list(new.nodes)):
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
