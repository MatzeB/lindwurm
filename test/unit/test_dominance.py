from __future__ import annotations

import random
from collections.abc import Mapping

import pytest

from graph.dominance import DominatorTree, compute_dominator_tree

type Graph[NodeT] = Mapping[NodeT, tuple[NodeT, ...]]


def _predecessors[NodeT](graph: Graph[NodeT]) -> dict[NodeT, list[NodeT]]:
    result: dict[NodeT, list[NodeT]] = {node: [] for node in graph}
    for node, successors in graph.items():
        for successor in successors:
            result[successor].append(node)
    return result


def _tree[NodeT](graph: Graph[NodeT], entry: NodeT) -> DominatorTree[NodeT]:
    predecessors = _predecessors(graph)
    return compute_dominator_tree(entry, predecessors.__getitem__, graph.__getitem__)


def _reachable[NodeT](
    graph: Graph[NodeT], entry: NodeT, without: NodeT | None = None
) -> set[NodeT]:
    if entry == without:
        return set()
    seen = {entry}
    worklist = [entry]
    while worklist:
        for successor in graph[worklist.pop()]:
            if successor not in seen and successor != without:
                seen.add(successor)
                worklist.append(successor)
    return seen


def _dominators_by_definition[NodeT](
    graph: Graph[NodeT], entry: NodeT
) -> dict[NodeT, set[NodeT]]:
    """d dominates n when taking d away leaves n out of reach."""
    reachable = _reachable(graph, entry)
    result: dict[NodeT, set[NodeT]] = {node: {node} for node in reachable}
    for dominator in reachable:
        for node in reachable - _reachable(graph, entry, without=dominator):
            result[node].add(dominator)
    return result


def _check_against_definition[NodeT](graph: Graph[NodeT], entry: NodeT) -> None:
    tree = _tree(graph, entry)
    dominators = _dominators_by_definition(graph, entry)
    assert set(tree.nodes) == set(dominators)
    assert set(tree.preorder) == set(dominators)
    assert len(tree.preorder) == len(dominators)

    for node, expected in dominators.items():
        assert {d for d in dominators if tree.dominates(d, node)} == expected
        assert tree.depth(node) == len(expected) - 1
        assert not tree.strictly_dominates(node, node)
        idom = tree.immediate_dominator(node)
        if node == entry:
            assert idom is None
        else:
            # The closest strict dominator: every other one dominates it.
            assert idom is not None
            assert expected - {node} == dominators[idom]
            assert node in tree.children(idom)
        info = tree.nodes[node]
        assert tree.preorder[info.pre] == node
        assert info.pre <= info.last

    for a, dominators_a in dominators.items():
        for b, dominators_b in dominators.items():
            common = dominators_a & dominators_b
            nearest = tree.nearest_common_dominator(a, b)
            assert nearest in common
            assert common == dominators[nearest]

    # Dominators come before what they dominate.
    position = {node: index for index, node in enumerate(tree.preorder)}
    for node in dominators:
        idom = tree.immediate_dominator(node)
        if idom is not None:
            assert position[idom] < position[node]


@pytest.mark.parametrize(
    ("graph", "expected"),
    [
        pytest.param({"entry": ()}, {"entry": None}, id="entry-only"),
        pytest.param(
            {"entry": ("a", "b"), "a": ("exit",), "b": ("exit",), "exit": ()},
            {"entry": None, "a": "entry", "b": "entry", "exit": "entry"},
            id="diamond",
        ),
        pytest.param(
            {
                "entry": ("outer",),
                "outer": ("inner", "exit"),
                "inner": ("body",),
                "body": ("inner", "latch"),
                "latch": ("outer",),
                "exit": (),
            },
            {
                "entry": None,
                "outer": "entry",
                "inner": "outer",
                "body": "inner",
                "latch": "body",
                "exit": "outer",
            },
            id="nested-loops",
        ),
        pytest.param(
            {"entry": ("a", "b"), "a": ("b",), "b": ("a", "exit"), "exit": ()},
            {"entry": None, "a": "entry", "b": "entry", "exit": "b"},
            id="irreducible",
        ),
        pytest.param(
            {"entry": ("a",), "a": (), "dead": ("a", "dead2"), "dead2": ("dead",)},
            {"entry": None, "a": "entry"},
            id="unreachable-predecessor",
        ),
        pytest.param(
            # The flowgraph of the paper by Lengauer and Tarjan, figure 1.
            {
                "R": ("A", "B", "C"),
                "A": ("D",),
                "B": ("A", "D", "E"),
                "C": ("F", "G"),
                "D": ("L",),
                "E": ("H",),
                "F": ("I",),
                "G": ("I", "J"),
                "H": ("E", "K"),
                "I": ("K",),
                "J": ("I",),
                "K": ("I", "R"),
                "L": ("H",),
            },
            {
                "R": None,
                "A": "R",
                "B": "R",
                "C": "R",
                "D": "R",
                "E": "R",
                "F": "C",
                "G": "C",
                "H": "R",
                "I": "R",
                "J": "G",
                "K": "R",
                "L": "D",
            },
            id="lengauer-tarjan",
        ),
    ],
)
def test_immediate_dominators(
    graph: dict[str, tuple[str, ...]], expected: dict[str, str | None]
) -> None:
    entry = next(iter(graph))
    tree = _tree(graph, entry)
    assert {node: tree.immediate_dominator(node) for node in tree.nodes} == expected
    _check_against_definition(graph, entry)


def test_queries() -> None:
    graph = {
        "entry": ("head",),
        "head": ("then", "else"),
        "then": ("then.a", "then.b"),
        "then.a": ("join",),
        "then.b": ("join",),
        "else": ("join",),
        "join": (),
        "dead": ("join",),
    }
    tree = _tree(graph, "entry")
    assert tree.nearest_common_dominator("then.a", "then.b") == "then"
    assert tree.nearest_common_dominator("then.a", "else") == "head"
    assert tree.nearest_common_dominator("then", "then.a") == "then"
    assert tree.nearest_common_dominator("join", "join") == "join"
    assert tree.dominates("head", "join")
    assert not tree.dominates("then", "join")
    assert tree.strictly_dominates("entry", "join")
    # In the order the walk of the graph reaches them: `join` through `then.a`.
    assert tree.children("head") == ["then", "join", "else"]
    assert tree.preorder[0] == "entry"
    assert not tree.is_reachable("dead")
    with pytest.raises(KeyError):
        tree.dominates("entry", "dead")


@pytest.mark.parametrize("seed", range(200))
def test_random_graphs(seed: int) -> None:
    rng = random.Random(seed)  # noqa: S311
    count = rng.randint(1, 14)
    # Sparse graphs have the interesting dominator trees; dense ones collapse
    # to everything hanging off the entry.
    edges = rng.randint(0, 2 * count)
    successors: dict[int, list[int]] = {node: [] for node in range(count)}
    # The entry has no predecessors, as that of a function.
    for _ in range(edges):
        successors[rng.randrange(count)].append(rng.randrange(1, count + 1) % count)
    graph = {
        node: tuple(s for s in dict.fromkeys(targets) if s != 0)
        for node, targets in successors.items()
    }
    _check_against_definition(graph, 0)


def test_deep_graph_does_not_recurse() -> None:
    # A chain with an edge back from every node makes for long paths in both
    # the walk of the graph and the compression.
    count = 20000
    graph: dict[int, tuple[int, ...]] = {
        node: (node + 1, max(1, node - 1)) for node in range(count - 1)
    }
    graph[count - 1] = ()
    tree = _tree(graph, 0)
    assert tree.depth(count - 1) == count - 1
    assert tree.immediate_dominator(count - 1) == count - 2
    assert tree.nearest_common_dominator(count - 1, 5) == 5
