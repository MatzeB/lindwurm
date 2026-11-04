from __future__ import annotations

import random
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


@pytest.mark.parametrize("seed", range(200))
def test_random_graphs_conserve_flow(seed: int) -> None:
    """The frequency of each block is the sum of the frequencies of the edges
    into it, the entry's plus 1, whatever loops, irreducible cycles and
    closed cycles the graph has; test/mir/analysis_frequency.mi has the
    values of particular shapes."""
    rng = random.Random(seed)  # noqa: S311
    count = rng.randint(1, 12)
    # The entry has no predecessors, as that of a function.
    graph: dict[int, tuple[int, ...]] = {
        node: tuple(rng.randrange(1, count) for _ in range(rng.randint(0, 3)))
        if count > 1
        else ()
        for node in range(count)
    }
    info = _analyze(graph, 0)
    incoming = dict.fromkeys(info.frequencies, 0.0)
    incoming[0] += 1.0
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
