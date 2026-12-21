from __future__ import annotations

from collections.abc import Mapping

import pytest

from graph.loops import Loop, compute_loopinfo, outermost_loops, verify_loop_tree


def _predecessors[NodeT](
    graph: Mapping[NodeT, tuple[NodeT, ...]],
) -> dict[NodeT, list[NodeT]]:
    result: dict[NodeT, list[NodeT]] = {node: [] for node in graph}
    for node, successors in graph.items():
        for successor in successors:
            result[successor].append(node)
    return result


@pytest.mark.parametrize(
    ("graph", "expected"),
    [
        pytest.param(
            {"entry": ()},
            {"entry": (None, 0, {"entry"})},
            id="entry-only",
        ),
        pytest.param(
            {"entry": ("a", "b"), "a": ("exit",), "b": ("exit",), "exit": ()},
            {"entry": (None, 0, {"entry", "a", "b", "exit"})},
            id="acyclic-diamond",
        ),
        pytest.param(
            {"entry": ("a",), "a": ("a", "exit"), "exit": ()},
            {"entry": (None, 0, {"entry", "exit"}), "a": ("entry", 1, {"a"})},
            id="self-loop-with-exit",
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
                "entry": (None, 0, {"entry", "exit"}),
                "outer": ("entry", 1, {"outer", "latch"}),
                "inner": ("outer", 2, {"inner", "body"}),
            },
            id="nested-loops",
        ),
        pytest.param(
            {
                "entry": ("a",),
                "a": ("b",),
                "b": ("a", "c"),
                "c": ("c", "exit"),
                "exit": (),
                "dead": ("dead", "b"),
            },
            {
                "entry": (None, 0, {"entry", "exit"}),
                "a": ("entry", 1, {"a", "b"}),
                "c": ("entry", 1, {"c"}),
            },
            id="sibling-loops-and-unreachable-predecessor",
        ),
        pytest.param(
            {"entry": ("a", "b"), "a": ("b",), "b": ("a", "b", "exit"), "exit": ()},
            {
                "entry": (None, 0, {"entry", "exit"}),
                "a": ("entry", 1, {"a"}),
                "b": ("a", 2, {"b"}),
            },
            id="irreducible-cycle-with-nested-self-loop",
        ),
    ],
)
def test_loop_tree(
    graph: dict[str, tuple[str, ...]],
    expected: dict[str, tuple[str | None, int, set[str]]],
) -> None:
    predecessors = _predecessors(graph)
    info = compute_loopinfo("entry", predecessors.__getitem__, graph.__getitem__)
    verify_loop_tree(info.root)
    verify_loop_tree(info.root, predecessors.__getitem__, graph.__getitem__)

    assert info.root is info.node2loop["entry"]
    assert set(info.node2loop) == set().union(
        *(nodes for _, _, nodes in expected.values())
    )
    assert len(set(info.node2loop.values())) == len(expected)
    for header, (parent, depth, direct_nodes) in expected.items():
        loop = info.node2loop[header]
        assert loop.members[0] == header
        assert loop.depth == depth
        assert loop.parent is (None if parent is None else info.node2loop[parent])
        assert {
            node for node in loop.members if not isinstance(node, Loop)
        } == direct_nodes
        assert all(info.node2loop[node] is loop for node in direct_nodes)


def test_deep_graph() -> None:
    # A long cycle exercises DFS without relying on Python's recursion limit.
    graph = {node: (node + 1,) for node in range(1500)}
    graph[1500] = (1,)
    predecessors = _predecessors(graph)
    info = compute_loopinfo(0, predecessors.__getitem__, graph.__getitem__)
    verify_loop_tree(info.root, predecessors.__getitem__, graph.__getitem__)
    loop = info.node2loop[1]
    assert loop.parent is info.root
    assert loop.depth == 1
    assert all(info.node2loop[node] is loop for node in range(1, 1501))


def test_outermost_loops() -> None:
    # A nest of three loops with two loops inside its middle one, and a loop
    # next to the nest.
    graph = {
        0: (1,),
        1: (2,),
        2: (3,),
        3: (3, 4),
        4: (4, 5),
        5: (2, 6),
        6: (1, 7),
        7: (7, 8),
        8: (),
    }
    info = compute_loopinfo(0, _predecessors(graph).__getitem__, graph.__getitem__)
    loops = info.node2loop
    assert [loops[node].depth for node in range(9)] == [0, 1, 2, 3, 3, 2, 1, 1, 0]
    outermost = outermost_loops(info.root)
    assert outermost.keys() == set(loops.values())
    assert outermost[info.root] is info.root
    assert all(outermost[loops[node]] is loops[1] for node in range(1, 7))
    assert outermost[loops[7]] is loops[7]


def test_nested_irreducible_components_follow_dfs_order() -> None:
    # A dispatcher can enter each part of one cyclic region. Removing each
    # successive header leaves another cyclic region inside it.
    size = 128
    graph = {0: tuple(range(1, size + 1))}
    graph[1] = (2,)
    for node in range(2, size):
        graph[node] = (node - 1, node + 1)
    graph[size] = (size - 1,)
    predecessors = _predecessors(graph)
    info = compute_loopinfo(0, predecessors.__getitem__, graph.__getitem__)
    assert list(info.node2loop) == list(range(size + 1))
    for node in range(1, size - 1):
        loop = info.node2loop[node]
        assert loop.depth == node
        assert loop.members == [node, info.node2loop[node + 1]]
    assert info.node2loop[size - 1].members == [size - 1, size]
    assert info.node2loop[size] is info.node2loop[size - 1]


@pytest.mark.parametrize(
    ("graph", "message"),
    [
        pytest.param(
            {"entry": ("a",), "a": ("exit",), "exit": ()},
            "internal edge",
            id="singleton-without-self-edge",
        ),
        pytest.param(
            {"entry": ("a",), "a": ("b",), "b": ("exit",), "exit": ()},
            "strongly connected",
            id="acyclic-region",
        ),
        pytest.param(
            {"entry": ("a",), "a": ("b",), "b": ("exit",), "exit": ("a",)},
            "strongly connected",
            id="return-path-outside-loop",
        ),
    ],
)
def test_verifier_rejects_non_loops(
    graph: dict[str, tuple[str, ...]], message: str
) -> None:
    root: Loop[str] = Loop(depth=0, members=["entry", "exit"])
    loop = Loop(
        depth=1,
        parent=root,
        members=[node for node in graph if node not in root.members],
    )
    root.members.append(loop)
    predecessors = _predecessors(graph)
    with pytest.raises(AssertionError, match=message):
        verify_loop_tree(root, predecessors.__getitem__, graph.__getitem__)


def test_verifier_rejects_duplicate_nodes_and_incorrect_links() -> None:
    root: Loop[str] = Loop(depth=0, members=["entry"])
    child = Loop(depth=1, parent=root, members=["a", "a"])
    root.members.append(child)
    with pytest.raises(AssertionError, match="more than once"):
        verify_loop_tree(root)

    root.members[1] = Loop(depth=1, members=["a"])
    with pytest.raises(AssertionError, match="parent link"):
        verify_loop_tree(root)

    root.members[1] = Loop(depth=2, parent=root, members=["a"])
    with pytest.raises(AssertionError, match="loop depth"):
        verify_loop_tree(root)


def test_verifier_rejects_incomplete_coverage() -> None:
    root: Loop[str] = Loop(depth=0, members=["entry"])
    graph = {"entry": ("exit",), "exit": ()}
    predecessors = _predecessors(graph)
    with pytest.raises(AssertionError, match="exactly the reachable graph"):
        verify_loop_tree(root, predecessors.__getitem__, graph.__getitem__)


def test_entry_must_have_no_predecessors() -> None:
    graph = {"entry": ("entry",)}
    with pytest.raises(AssertionError, match="Entry must not have predecessors"):
        compute_loopinfo("entry", graph.__getitem__, graph.__getitem__)
