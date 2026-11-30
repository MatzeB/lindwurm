from __future__ import annotations

import random
from math import inf

import pytest

from analysis import block_frequency
from analysis.block_frequency import (
    BlockFrequencyInfo,
    BranchProbabilityInfo,
    compute_block_frequencies,
    compute_branch_probabilities,
)
from graph.loops import Loop, compute_loopinfo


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


def test_layout_weights_keep_ratios() -> None:
    # Above the maximum, layout weights scale finite frequencies down together
    # rather than clamping them, so that a hot loop's blocks keep their
    # ratios; bounded weights clamp.
    info = _analyze({"entry": ("a",), "a": ("a", "b"), "b": ()}, "entry")
    assert info.frequency("a") == pytest.approx(11)
    assert info.bounded_weight("a", 5) == pytest.approx(5)
    assert info.bounded_weight("b", 5) == pytest.approx(1)
    assert info.layout_weight("a", 5) == pytest.approx(5)
    assert info.layout_weight("b", 5) == pytest.approx(5 / 11)
    assert info.layout_weight("b", 100) == pytest.approx(1)
    assert info.layout_edge_weight("a", 0, 5) == pytest.approx(
        5 * info.branches.probabilities["a"][0]
    )


@pytest.mark.parametrize("weight", [0.0, -1.0, inf, float("nan")])
def test_invalid_exit_weight(weight: float) -> None:
    graph = {"entry": ()}
    loops = compute_loopinfo("entry", lambda _: (), graph.__getitem__)
    with pytest.raises(ValueError, match="loop exit weight"):
        compute_branch_probabilities(loops, graph.__getitem__, loop_exit_weight=weight)


def _evenly[NodeT](
    graph: dict[NodeT, tuple[NodeT, ...]],
    entry: NodeT,
    header_weights: dict[NodeT, int] | None = None,
) -> BlockFrequencyInfo[NodeT]:
    """Frequencies with each block's successors equally likely, unlike
    compute_branch_probabilities(), whose loop exits depend on the headers
    the loop tree picks in an irreducible region."""
    predecessors: dict[NodeT, list[NodeT]] = {node: [] for node in graph}
    for node, targets in graph.items():
        for target in targets:
            predecessors[target].append(node)
    loops = compute_loopinfo(entry, predecessors.__getitem__, graph.__getitem__)
    branches = BranchProbabilityInfo(
        {node: graph[node] for node in loops.node2loop},
        {
            node: tuple(1 / len(graph[node]) for _ in graph[node])
            for node in loops.node2loop
        },
        header_weights or {},
    )
    return compute_block_frequencies(loops, branches)


def _approximated[NodeT](
    graph: dict[NodeT, tuple[NodeT, ...]],
    entry: NodeT,
    monkeypatch: pytest.MonkeyPatch,
    header_weights: dict[NodeT, int] | None = None,
) -> BlockFrequencyInfo[NodeT]:
    monkeypatch.setattr(block_frequency, "EXACT_IRREDUCIBLE_LIMIT", 0)
    return _evenly(graph, entry, header_weights)


def test_approximation_of_a_symmetric_irreducible_loop(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Entered at both of its blocks, the loop splits its visits evenly by
    symmetry, 4 in all with an exit probability of a quarter, as the exact
    solution does."""
    graph = {
        "entry": ("a", "b"),
        "a": ("b", "b", "b", "x"),
        "b": ("a", "a", "a", "x"),
        "x": (),
    }
    info = _approximated(graph, "entry", monkeypatch)
    assert info.frequency("a") == pytest.approx(2)
    assert info.frequency("b") == pytest.approx(2)
    assert info.frequency("x") == pytest.approx(1)
    assert _evenly(graph, "entry").frequencies == pytest.approx(info.frequencies)


_SYMMETRIC = {
    "entry": ("a", "b"),
    "a": ("b", "b", "b", "x"),
    "b": ("a", "a", "a", "x"),
    "x": (),
}


def test_header_weights_fix_their_members(monkeypatch: pytest.MonkeyPatch) -> None:
    """With a profile's `!irr_loop` counts for both entries the visits
    divide as the counts do, whatever the chain would settle on, as in
    LLVM's solveIrreducibleMass(); the exact solve below the limit does
    not read them."""
    weights = {"a": 100, "b": 300}
    info = _approximated(_SYMMETRIC, "entry", monkeypatch, weights)
    assert info.frequency("a") == pytest.approx(1)
    assert info.frequency("b") == pytest.approx(3)
    assert info.frequency("x") == pytest.approx(1)
    monkeypatch.undo()
    assert _evenly(_SYMMETRIC, "entry", weights).frequency("a") == pytest.approx(2)


def test_unweighted_members_settle_around_weighted_ones(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Only `a` has a count: `b` receives what `a` sends it, three quarters
    of `a`'s visits, and gives `a` nothing beyond its count."""
    info = _approximated(_SYMMETRIC, "entry", monkeypatch, {"a": 100})
    assert info.frequency("b") == pytest.approx(0.75 * info.frequency("a"))
    assert info.frequency("x") == pytest.approx(1)


def test_zero_header_weights_keep_the_uniform_start(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Counts that are all zero fix no scale, as in LLVM."""
    info = _approximated(_SYMMETRIC, "entry", monkeypatch, {"a": 0, "b": 0})
    assert info.frequency("a") == pytest.approx(2)
    assert info.frequency("b") == pytest.approx(2)


def test_approximation_flattens_nested_irreducible_loops(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """The loop tree nests the dispatch below one handler's header, but the
    SCC is one irreducible region, as LLVM sees it: every handler gets the
    same visits, though one leaves through an inner natural loop, which
    stays packaged, and the whole flow leaves the region."""
    handlers = tuple(range(3, 9))
    graph: dict[int, tuple[int, ...]] = {0: (1, 2), 1: handlers, 2: handlers}
    for node in handlers:
        graph[node] = (1, 2, -1)
    graph[8] = (10,)
    graph[10] = (10, 11)
    graph[11] = (1, 2, -1)
    graph[-1] = ()
    info = _approximated(graph, 0, monkeypatch)
    visits = [info.frequency(node) for node in handlers]
    assert visits == pytest.approx([visits[0]] * len(handlers))
    assert info.frequency(-1) == pytest.approx(1)


@pytest.mark.parametrize("seed", range(200))
def test_approximation_conserves_flow_outside_irreducible_loops(
    seed: int, monkeypatch: pytest.MonkeyPatch
) -> None:
    """Approximated, flow is conserved at every block outside the loops
    entered at more than one block, so it leaves those loops whole."""
    rng = random.Random(seed)  # noqa: S311
    count = rng.randint(1, 12)
    graph: dict[int, tuple[int, ...]] = {
        node: tuple(rng.randrange(1, count) for _ in range(rng.randint(0, 3)))
        if count > 1
        else ()
        for node in range(count)
    }
    info = _approximated(graph, 0, monkeypatch)
    predecessors: dict[int, list[int]] = {node: [] for node in graph}
    for node, targets in graph.items():
        for target in targets:
            predecessors[target].append(node)
    loops = compute_loopinfo(0, predecessors.__getitem__, graph.__getitem__)
    inside: set[int] = set()
    for node, innermost in loops.node2loop.items():
        loop = innermost
        while loop.parent is not None:
            scope = {n for n, owner in loops.node2loop.items() if _within(owner, loop)}
            if any(
                pred not in scope
                for member in scope
                if member != loop.members[0]
                for pred in predecessors[member]
            ):
                inside.add(node)
                break
            loop = loop.parent
    incoming = dict.fromkeys(info.frequencies, 0.0)
    incoming[0] += 1.0
    for node in info.frequencies:
        for index, target in enumerate(graph[node]):
            incoming[target] += info.edge_frequency(node, index)
    outside = [node for node in info.frequencies if node not in inside]
    assert [incoming[node] for node in outside] == pytest.approx(
        [info.frequency(node) for node in outside]
    )


def _within(loop: Loop[int], outer: Loop[int]) -> bool:
    current: Loop[int] | None = loop
    while current is not None:
        if current is outer:
            return True
        current = current.parent
    return False


def test_large_irreducible_loop() -> None:
    """Two dispatch blocks, entered from outside at both, jump to every
    handler, and each handler back to either, as an interpreter's computed
    gotos do: beyond `EXACT_IRREDUCIBLE_LIMIT` the solve takes time linear
    in the edges, and the handlers share the visits evenly."""
    count = 3000
    assert count > block_frequency.EXACT_IRREDUCIBLE_LIMIT
    handlers = tuple(range(3, count + 3))
    graph: dict[int, tuple[int, ...]] = {0: (1, 2), 1: handlers, 2: handlers, -1: ()}
    for node in handlers:
        graph[node] = (1, 2, -1)
    info = _evenly(graph, 0)
    assert info.frequency(-1) == pytest.approx(1)
    visits = [info.frequency(node) for node in handlers]
    assert visits == pytest.approx([visits[0]] * count)
