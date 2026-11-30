from __future__ import annotations

from collections.abc import Callable, Collection, Mapping, Sequence
from pathlib import Path

import pytest

from analysis.branch_probability import (
    DENOMINATOR,
    FPH_ORD_WEIGHT,
    FPH_UNO_WEIGHT,
    LBH_NONTAKEN_WEIGHT,
    LBH_TAKEN_WEIGHT,
    PH_NONTAKEN_WEIGHT,
    PH_TAKEN_WEIGHT,
    WEIGHT_COLD,
    WEIGHT_UNREACHABLE,
    BranchFacts,
    compute_successor_probabilities,
    probabilities_from_weights,
    probability,
    taken_probabilities,
    uniform_probabilities,
)
from llvm_analysis.branch_probability import llvm_branch_probabilities
from llvm_parse.parser import parse

INPUT = Path(__file__).resolve().parent.parent / "inputs" / "branch_probability.ll"

# What `opt -passes='print<branch-prob>'` (LLVM 23.1) prints for
# test/inputs/branch_probability.ll: per successor in order, the sum over
# the slots that go there.
LLVM_EDGES = {
    ("pointers", "entry"): (0x30000000, 0x50000000),
    ("pointers", "b"): (0x50000000, 0x30000000),
    ("zero", "entry"): (0x80000000, 0x80000000),
    ("zero", "b1"): (0x50000000, 0x30000000),
    ("zero", "b2"): (0x30000000, 0x50000000),
    ("zero", "b3"): (0x50000000, 0x30000000),
    ("zero", "b4"): (0x30000000, 0x50000000),
    ("zero", "b5"): (0x30000000, 0x50000000),
    ("zero", "b6"): (0x50000000, 0x30000000),
    ("zero", "b7"): (0x40000000, 0x40000000),
    ("zero", "b8"): (0x40000000, 0x40000000),
    ("strings", "entry"): (0x30000000, 0x50000000),
    ("floats", "entry"): (0x50000000, 0x30000000),
    ("floats", "b1"): (0x30000000, 0x50000000),
    ("floats", "b2"): (0x50000000, 0x30000000),
    ("floats", "b3"): (0x7FFFF800, 0x00000800),
    ("floats", "b4"): (0x00000800, 0x7FFFF800),
    ("floats", "b5"): (0x40000000, 0x40000000),
    ("loops", "header"): (0x04000000, 0x7C000000),
    ("loops", "latch"): (0x7C000000, 0x04000000),
    ("dead_ends", "entry"): (0x00000000, 0x80000000),
    ("dead_ends", "b1"): (0x00000800, 0x7FFFF800),
    ("dead_ends", "b2"): (0x078780E3, 0x78787F1D),
    ("dead_ends", "b3"): (0x00000800, 0x7FFFF800),
    ("dead_loop", "entry"): (0x00000800, 0x7FFFF800),
    ("dead_loop", "loop"): (0x7FFFF800, 0x00000800),
    ("weights", "entry"): (0x7FEF9FCB, 0x00106035),
    ("weights", "b1"): (0x00106035, 0x7FEF9FCB),
    ("weights", "b2"): (0x00000001, 0x7FFFFFFF),
    ("weights", "b3"): (0x0CCCCCCD, 0x26666666, 0x4CCCCCCD),
    ("switches", "entry"): (0x00000000, 0x2AAAAAAB, 0x55555556, 0x55555556),
    ("invokes", "entry"): (0x7FFFF800, 0x00000800),
    ("counter", "loop"): (0x2AAAA8E4, 0x5555571C),
    ("counter", "wrap"): (0x7C000000, 0x04000000),
    ("library_calls", "entry"): (0x40000000, 0x40000000),
    ("library_calls", "b2"): (0x30000000, 0x50000000),
    ("library_calls", "b4"): (0x50000000, 0x30000000),
    ("library_calls", "b6"): (0x30000000, 0x50000000),
    ("library_calls", "b8"): (0x30000000, 0x50000000),
    ("noreturn_call_type", "entry"): (0x00000800, 0x7FFFF800),
}


def test_constants_are_llvms() -> None:
    # The loop branch heuristic: 124:4, a trip count of 31.
    assert taken_probabilities(LBH_TAKEN_WEIGHT, LBH_NONTAKEN_WEIGHT) == (
        0x7C000000,
        0x04000000,
    )
    # Pointer, zero and floating point: 20:12 = 62.5%.
    assert taken_probabilities(PH_TAKEN_WEIGHT, PH_NONTAKEN_WEIGHT) == (
        0x50000000,
        0x30000000,
    )
    # Ordered against unordered: 2^20 - 1 : 1.
    assert taken_probabilities(FPH_ORD_WEIGHT, FPH_UNO_WEIGHT) == (
        0x7FFFF800,
        0x00000800,
    )
    assert uniform_probabilities(3) == (0x2AAAAAAB,) * 3
    assert probability(1, 2) == DENOMINATOR // 2


def test_weights_scale_down_to_32_bits() -> None:
    assert probabilities_from_weights([0, 0]) == (0x40000000, 0x40000000)
    assert probabilities_from_weights([3 << 31, 1 << 31]) == (0x60000000, 0x20000000)


def _llvm_style(successors: list[str], slots: tuple[int, ...]) -> tuple[int, ...]:
    return tuple(
        sum(
            share
            for other, share in zip(successors, slots, strict=True)
            if other == successor
        )
        for successor in successors
    )


def test_matches_llvm() -> None:
    with INPUT.open(encoding="utf-8") as file:
        module = parse(file)
    assert module is not None
    seen = set()
    for function in module.functions:
        if not function.basic_blocks:
            continue
        for block, slots in llvm_branch_probabilities(function).items():
            successors = [str(successor.name) for successor in block.successors()]
            key = (function.name, str(block.name))
            assert _llvm_style(successors, slots) == LLVM_EDGES[key], key
            seen.add(key)
    assert seen == LLVM_EDGES.keys()


class _Facts(BranchFacts[str]):
    def __init__(
        self,
        weights: dict[str, int] | None = None,
        metadata: dict[str, Sequence[int]] | None = None,
        conditions: dict[str, tuple[int, ...]] | None = None,
    ) -> None:
        self.weights = weights or {}
        self.metadata = metadata or {}
        self.conditions = conditions or {}

    def block_weight(self, node: str) -> int | None:
        return self.weights.get(node)

    def metadata_weights(self, node: str) -> Sequence[int] | None:
        return self.metadata.get(node)

    def condition_probabilities(self, node: str) -> tuple[int, ...] | None:
        return self.conditions.get(node)

    def unlikely_successors(
        self, node: str, in_loop: Callable[[str], bool]
    ) -> Collection[str]:
        return ()


def _run(
    graph: Mapping[str, Sequence[str]], facts: _Facts
) -> dict[str, tuple[int, ...]]:
    predecessors: dict[str, list[str]] = {node: [] for node in graph}
    for node, targets in graph.items():
        for target in targets:
            predecessors[target].append(node)
    return compute_successor_probabilities(
        "entry", predecessors.__getitem__, graph.__getitem__, facts
    )


def test_first_heuristic_wins() -> None:
    graph = {"entry": ("a", "b"), "a": (), "b": ()}
    # Metadata beats a cold block, which beats the condition.
    both = _Facts(
        weights={"a": WEIGHT_COLD},
        metadata={"entry": (1, 3)},
        conditions={"entry": (0x50000000, 0x30000000)},
    )
    assert _run(graph, both)["entry"] == (0x20000000, 0x60000000)
    estimated = _Facts(
        weights={"a": WEIGHT_COLD}, conditions={"entry": (0x50000000, 0x30000000)}
    )
    assert _run(graph, estimated)["entry"] == probabilities_from_weights(
        (0xFFFF, 0xFFFFF)
    )
    condition = _Facts(conditions={"entry": (0x50000000, 0x30000000)})
    assert _run(graph, condition)["entry"] == (0x50000000, 0x30000000)
    assert _run(graph, _Facts())["entry"] == (0x40000000, 0x40000000)


def test_metadata_into_unreachable_is_capped() -> None:
    graph = {"entry": ("a", "b", "c"), "a": (), "b": (), "c": ()}
    facts = _Facts(weights={"a": WEIGHT_UNREACHABLE}, metadata={"entry": (2, 1, 1)})
    # a would get a half; it gets the smallest probability, b and c share
    # the rest in their proportion.
    assert _run(graph, facts)["entry"] == (1, 0x40000000, 0x40000000)


def test_zero_back_edge_weight_keeps_the_estimate() -> None:
    # The vectorizer's scalar loop: !{i32 1, i32 0} on its latch, back edge
    # second. That zero says nothing of how often the loop runs, so the
    # latch keeps the estimate, which favors the back edge; a zero weight
    # elsewhere, or no zero, keeps the profile.
    graph = {"entry": ("loop",), "loop": ("exit", "loop"), "exit": ()}
    weighted: set[str] = set()
    predecessors = {"entry": [], "loop": ["entry", "loop"], "exit": ["loop"]}
    zero = compute_successor_probabilities(
        "entry",
        predecessors.__getitem__,
        graph.__getitem__,
        _Facts(metadata={"loop": (1, 0)}),
        weighted=weighted,
    )
    assert zero["loop"] == _run(graph, _Facts())["loop"]
    assert zero["loop"][1] > zero["loop"][0]
    assert "loop" not in weighted
    assert _run(graph, _Facts(metadata={"loop": (1, 3)}))["loop"] == (
        0x20000000,
        0x60000000,
    )
    forward = {"entry": ("a", "b"), "a": (), "b": ()}
    assert _run(forward, _Facts(metadata={"entry": (1, 0)}))["entry"][1] == 0


def test_weight_propagates_to_post_dominated_dominators() -> None:
    # `cold` runs exactly when `middle` does, so the branch at the entry
    # sees the cold weight on that side; `join` with two predecessors does
    # not pass it on.
    graph = {
        "entry": ("middle", "other"),
        "middle": ("cold",),
        "cold": ("done",),
        "other": ("done",),
        "done": (),
    }
    facts = _Facts(weights={"cold": WEIGHT_COLD})
    assert _run(graph, facts)["entry"] == probabilities_from_weights((0xFFFF, 0xFFFFF))


def test_loop_exit_and_loop_weight() -> None:
    # The loop's only exit leads to `unreachable`: the loop gets the lowest
    # weight for the edge entering it, and its exit stays at zero.
    graph = {
        "entry": ("loop", "done"),
        "loop": ("loop", "dead"),
        "dead": (),
        "done": (),
    }
    result = _run(graph, _Facts(weights={"dead": WEIGHT_UNREACHABLE}))
    assert result["loop"] == (DENOMINATOR, 0)
    assert result["entry"] == probabilities_from_weights((1, 0xFFFFF))
    # Without weights the exit has 1/31 of the weight of the back edge.
    plain = _run({"entry": ("loop",), "loop": ("loop", "done"), "done": ()}, _Facts())
    assert plain["loop"] == probabilities_from_weights((0xFFFFF, 0xFFFFF // 31))


@pytest.mark.parametrize("count", [2, 3, 5])
def test_uniform_sums_to_one(count: int) -> None:
    assert abs(sum(uniform_probabilities(count)) - DENOMINATOR) <= count
