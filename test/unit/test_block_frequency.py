from __future__ import annotations

from math import inf

import pytest

from analysis.block_frequency import (
    BlockFrequencyInfo,
    compute_block_frequencies,
    compute_branch_probabilities,
)
from graph.loops import compute_loopinfo


def _analyze[NodeT](
    graph: dict[NodeT, tuple[NodeT, ...]], entry: NodeT
) -> BlockFrequencyInfo[NodeT]:
    predecessors: dict[NodeT, list[NodeT]] = {node: [] for node in graph}
    for node, targets in graph.items():
        for target in targets:
            predecessors[target].append(node)
    loops = compute_loopinfo(entry, predecessors.__getitem__, graph.__getitem__)
    probabilities = compute_branch_probabilities(loops, graph.__getitem__)
    return compute_block_frequencies(loops, probabilities)


@pytest.mark.parametrize(
    ("graph", "expected"),
    [
        pytest.param({"entry": ()}, {"entry": 1}, id="entry-only"),
        pytest.param(
            {"entry": ("a", "b"), "a": ("exit",), "b": ("exit",), "exit": ()},
            {"entry": 1, "a": 0.5, "b": 0.5, "exit": 1},
            id="diamond",
        ),
        pytest.param(
            {"entry": ("a", "a", "b"), "a": (), "b": (), "dead": ("dead",)},
            {"entry": 1, "a": 2 / 3, "b": 1 / 3},
            id="parallel-edges-and-unreachable-cycle",
        ),
        pytest.param(
            {"entry": ("loop",), "loop": ("loop", "exit"), "exit": ()},
            {"entry": 1, "loop": 11, "exit": 1},
            id="self-loop",
        ),
        pytest.param(
            {"entry": ("loop",), "loop": ("loop", "x", "y"), "x": (), "y": ()},
            {"entry": 1, "loop": 6, "x": 0.5, "y": 0.5},
            id="multiple-exits",
        ),
        pytest.param(
            {"entry": ("a",), "a": ("b", "exit"), "b": ("a", "exit"), "exit": ()},
            {"entry": 1, "a": 121 / 21, "b": 110 / 21, "exit": 1},
            id="exits-from-different-blocks",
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
                "entry": 1,
                "outer": 11,
                "inner": 110,
                "body": 110,
                "latch": 10,
                "exit": 1,
            },
            id="nested-loops",
        ),
        pytest.param(
            {"entry": ("a",), "a": ("a", "b"), "b": ("b", "exit"), "exit": ()},
            {"entry": 1, "a": 11, "b": 11, "exit": 1},
            id="sibling-loops",
        ),
        pytest.param(
            {
                "entry": ("outer",),
                "outer": ("inner",),
                "inner": ("body",),
                "body": ("inner", "outer", "exit"),
                "exit": (),
            },
            {"entry": 1, "outer": 2, "inner": 12, "body": 12, "exit": 1},
            id="exit-across-two-loops-is-penalized-once",
        ),
        pytest.param(
            {
                "entry": ("outer",),
                "outer": ("a", "b", "exit"),
                "a": ("b",),
                "b": ("a", "outer"),
                "exit": (),
            },
            {"entry": 1, "outer": 21, "a": 210, "b": 220, "exit": 1},
            id="irreducible-inner-loop-in-reducible-outer-loop",
        ),
        pytest.param(
            {"entry": ("a", "b"), "a": ("b",), "b": ("a", "b", "exit"), "exit": ()},
            {"entry": 1, "a": 1.5, "b": 12, "exit": 1},
            id="irreducible-with-nested-self-loop",
        ),
        pytest.param(
            {
                "entry": ("a", "a", "b"),
                "a": ("b",),
                "b": ("a", "b", "exit"),
                "exit": (),
            },
            {"entry": 1, "a": 5 / 3, "b": 12, "exit": 1},
            id="unequal-irreducible-entries",
        ),
        pytest.param(
            {"entry": ("forever", "exit"), "forever": ("forever",), "exit": ()},
            {"entry": 1, "forever": inf, "exit": 0.5},
            id="closed-loop-does-not-invent-exit-flow",
        ),
        pytest.param(
            {"entry": ("a", "b"), "a": ("b",), "b": ("a", "b")},
            {"entry": 1, "a": inf, "b": inf},
            id="closed-irreducible-cycle",
        ),
    ],
)
def test_expected_frequencies(
    graph: dict[str, tuple[str, ...]], expected: dict[str, float]
) -> None:
    info = _analyze(graph, "entry")
    assert info.frequencies == pytest.approx(expected)
    assert info.frequency("dead") == 0
    # Check flow conservation independently of the hierarchical algorithm.
    incoming = dict.fromkeys(info.frequencies, 0.0)
    incoming["entry"] = 1.0
    for node, probabilities in info.branches.probabilities.items():
        assert sum(probabilities) == pytest.approx(1 if graph[node] else 0)
        for index, target in enumerate(graph[node]):
            incoming[target] += info.edge_frequency(node, index)
    assert incoming == pytest.approx(info.frequencies)


def test_an_unconditional_exit_is_not_discounted() -> None:
    graph = {"entry": ("a",), "a": ("a", "b"), "b": ("x", "y"), "x": (), "y": ()}
    info = _analyze(graph, "entry")
    assert info.branches.probabilities["entry"] == (1,)
    assert info.branches.probabilities["b"] == (0.5, 0.5)


def test_deep_cycle_and_none_node() -> None:
    graph: dict[int, tuple[int, ...]] = {node: (node + 1,) for node in range(1500)}
    graph[1500] = (1, 1501)
    graph[1501] = ()
    info = _analyze(graph, 0)
    assert info.frequency(750) == pytest.approx(11)
    assert info.frequency(1501) == pytest.approx(1)
    nullable_graph: dict[str | None, tuple[str | None, ...]] = {
        "entry": (None,),
        None: (None, "exit"),
        "exit": (),
    }
    assert _analyze(nullable_graph, "entry").frequency(None) == pytest.approx(11)


def test_bounded_weights_do_not_modify_frequencies() -> None:
    info = _analyze({"entry": ("a",), "a": ("a",)}, "entry")
    assert info.bounded_weight("a", 100) == 100
    assert info.frequency("a") == inf
    for maximum in (0, -1, inf, float("nan")):
        with pytest.raises(ValueError, match="maximum frequency"):
            info.bounded_weight("a", maximum)


@pytest.mark.parametrize("weight", [0.0, -1.0, inf, float("nan")])
def test_invalid_exit_weight(weight: float) -> None:
    graph = {"entry": ()}
    loops = compute_loopinfo("entry", lambda _: (), graph.__getitem__)
    with pytest.raises(ValueError, match="loop exit weight"):
        compute_branch_probabilities(loops, graph.__getitem__, loop_exit_weight=weight)
