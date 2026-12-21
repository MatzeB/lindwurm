from __future__ import annotations

from dataclasses import dataclass, field
from io import StringIO
from itertools import pairwise
from random import Random

import pytest

from analysis.block_frequency import (
    BlockFrequencyInfo,
    BranchProbabilityInfo,
    compute_block_frequencies,
    compute_branch_probabilities,
)
from graph.dominance import compute_dominator_tree
from graph.loops import compute_loopinfo
from ir.ir import Block, Operation, predecessor_blocks, successor_blocks
from ir_transform.cse import cse_function
from ir_transform.placement import (
    _SITE_TOLERANCE,
    _DominatorPathMinimum,
    _hoist,
    _PlacementCSE,
    place_operations,
)
from llvm_parse.parser import parse
from mir.mifunction import MIFunction, get_value_name
from mir.mioperation import RegisterClassResult
from mir.verify import MIVerifyContext, check_function
from x86.cse import X86CSE
from x86.gen.instructions import CMP8riProperties, I_CMP8ri, I_SETCCr, SETCCrProperties
from x86.gen.registers import CLS_GR8
from x86.isel.lowering import lower_to_x86
from x86.operands import CCODE, add_reg_op, add_reg_res
from x86.passes import x86_schedule, x86_split_critical_edges
from x86.policy import x86_policy
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers

# Each computation is demanded on a quarter of the paths. Their common
# dominator executes on every path. XOR users are movable too, so pricing the
# multiply from those users' hoisted blocks would wrongly accept the merge.
COLD = """
define i32 @cold(i32 %a, i1 %side, i1 %needed) {
entry:
  br i1 %side, label %left, label %right
left:
  br i1 %needed, label %first, label %clean
right:
  br i1 %needed, label %second, label %clean
first:
  %x = mul i32 %a, 7
  %u = xor i32 %x, 11
  br label %join
second:
  %y = mul i32 %a, 7
  %v = xor i32 %y, 13
  br label %join
join:
  %result = phi i32 [ %u, %first ], [ %v, %second ]
  ret i32 %result
clean:
  ret i32 %a
}
"""


def test_dominator_path_minimum_keeps_the_nearest_tie() -> None:
    blocks = [Block() for _ in range(100)]
    for source, target in pairwise(blocks):
        source.add_successor(target)
    tree = compute_dominator_tree(blocks[0], predecessor_blocks, successor_blocks)
    weights = dict.fromkeys(blocks, 1.0)
    for index in (0, 15, 67):
        weights[blocks[index]] = 0.5
    frequencies = BlockFrequencyInfo(BranchProbabilityInfo({}, {}), weights)
    minimum = _DominatorPathMinimum(tree, frequencies)
    # Both a walk and the cache must find the latest tie. Shorter ranges
    # exclude both a preceding minimum and a following one.
    assert minimum.sink_below(blocks[0], blocks[99], False) is blocks[67]
    assert minimum.sink_below(blocks[0], blocks[99], False) is blocks[67]
    assert minimum.levels
    assert minimum.sink_below(blocks[0], blocks[66], False) is blocks[15]
    assert minimum.sink_below(blocks[16], blocks[66], False) is blocks[66]
    assert minimum.sink_below(blocks[0], blocks[99], True) is blocks[99]


def test_climb_ends_where_a_walk_over_every_block_does() -> None:
    blocks = [Block() for _ in range(120)]
    for source, target in pairwise(blocks):
        source.add_successor(target)
    tree = compute_dominator_tree(blocks[0], predecessor_blocks, successor_blocks)
    # Levels that repeat, and differences within and just above the tolerance,
    # several of which add up to more than it.
    weights = {
        block: (1 + index * 7 % 5) * (1.0 + (index * 11 % 13) * 4e-10)
        for index, block in enumerate(blocks)
    }
    frequencies = BlockFrequencyInfo(BranchProbabilityInfo({}, {}), weights)
    minimum = _DominatorPathMinimum(tree, frequencies)
    for first in range(0, 120, 7):
        for last in range(first, 120):
            site = last
            for index in range(last - 1, first, -1):
                limit = weights[blocks[site]] * (1.0 - _SITE_TOLERANCE)
                if weights[blocks[index]] < limit:
                    site = index
            climbed, cost = minimum.climb(
                blocks[last], blocks[first], weights[blocks[last]]
            )
            assert (climbed or blocks[last]) is blocks[site]
            assert cost == weights[blocks[site]]


def _function(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    llvm_function = module.functions[0]
    function = lower_to_x86(llvm_function, x86_policy(llvm_function))
    x86_split_critical_edges(function)
    return function


def _verify(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert context.errors == []


def _place(function: MIFunction, factor: float = 1.0) -> None:
    place_operations(
        function,
        UNSPILLABLE_REGISTERS,
        X86CSE(),
        cse_frequency_factor=factor,
    )
    _verify(function)


def _multiplications(function: MIFunction) -> list[Operation]:
    return [
        op
        for block in function.blocks
        for op in block.operations
        if op.name.name.startswith("IMUL")
    ]


@pytest.mark.parametrize("factor, count", [(1.0, 2), (1.5, 2), (2.0, 1)])
def test_cold_chains_merge_only_with_sufficient_size_allowance(
    factor: float, count: int
) -> None:
    function = _function(COLD)
    _place(function, factor)
    multiplies = _multiplications(function)
    assert len(multiplies) == count
    assert {get_value_name(op.block) for op in multiplies} == (
        {"first", "second"} if count == 2 else {"entry"}
    )
    x86_schedule(function)
    _verify(function)
    x86_allocate_registers(function)
    _verify(function)


def test_equal_frequency_merges() -> None:
    source = COLD.replace(
        "br i1 %needed, label %first, label %clean", "br label %first"
    ).replace("br i1 %needed, label %second, label %clean", "br label %second")
    function = _function(source)
    _place(function)
    assert len(_multiplications(function)) == 1
    assert get_value_name(_multiplications(function)[0].block) == "entry"


def test_rejected_candidate_does_not_prevent_local_cse() -> None:
    source = COLD.replace(
        "%u = xor i32 %x, 11",
        "%extra = mul i32 %a, 7\n  %u = xor i32 %x, %extra",
    )
    function = _function(source)
    _place(function)
    assert len(_multiplications(function)) == 2
    assert {get_value_name(op.block) for op in _multiplications(function)} == {
        "first",
        "second",
    }


def test_cascading_merge_updates_definition_placement() -> None:
    # Merging the two identical XOR users moves the surviving multiply's
    # demand from first to entry. A stale prediction would still claim first.
    function = _function(COLD.replace("xor i32 %y, 13", "xor i32 %y, 11"))
    _place(function, 2.0)
    assert len(_multiplications(function)) == 1
    assert get_value_name(_multiplications(function)[0].block) == "entry"
    assert (
        sum(
            op.name.name.startswith("XOR")
            for block in function.blocks
            for op in block.operations
        )
        == 1
    )


@pytest.mark.parametrize("factor", [0.0, 0.99, float("inf"), float("nan")])
def test_invalid_factor_is_rejected_before_mutation(factor: float) -> None:
    function = _function(COLD)
    operations = {block: list(block.operations) for block in function.blocks}
    with pytest.raises(ValueError, match="cse_frequency_factor"):
        _place(function, factor)
    assert operations == {block: list(block.operations) for block in function.blocks}


def test_successive_merges_include_the_survivors_accumulated_demands() -> None:
    # Visit first/second before third: merging them costs 0.5, and merging
    # their survivor with third costs 1.0 == 0.5 + 0.5. Reusing the survivor's
    # original 0.25 estimate would incorrectly decline the second merge.

    source = (
        COLD.replace(
            "br i1 %side, label %left, label %right",
            "br i1 %side, label %left, label %third",
        )
        .replace(
            "br i1 %needed, label %first, label %clean",
            "br i1 %needed, label %first, label %second",
        )
        .replace(
            "right:\n  br i1 %needed, label %second, label %clean",
            "third:\n  %z = mul i32 %a, 7\n  ret i32 %z",
        )
    )
    function = _function(source)
    multiplies = {get_value_name(op.block): op for op in _multiplications(function)}
    tree = compute_dominator_tree(
        function.entry(), predecessor_blocks, successor_blocks
    )
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    frequencies = compute_block_frequencies(
        loops, compute_branch_probabilities(loops, successor_blocks)
    )
    _hoist(function, tree, UNSPILLABLE_REGISTERS)
    policy = _PlacementCSE(
        X86CSE(),
        tree,
        frequencies,
        UNSPILLABLE_REGISTERS,
        1.0,
        _DominatorPathMinimum(tree, frequencies),
    )
    survivor = policy.merge(multiplies["first"], multiplies["second"])
    assert survivor is not None
    assert policy.merge(survivor, multiplies["third"]) is not None


def test_loop_demands_are_priced_at_the_preheader() -> None:
    # Both bodies execute often, but each invariant needs only one execution
    # at its cold preheader. Merging at entry doubles the estimated work.
    source = (
        COLD.replace("i1 %needed)", "i1 %needed, ptr %p)")
        .replace("first:\n  %x", "first:\n  br label %loop1\nloop1:\n  %x")
        .replace(
            "%u = xor i32 %x, 11\n  br label %join",
            """%u = xor i32 %x, 11
  store volatile i32 %x, ptr %p
  br i1 %needed, label %loop1, label %join""",
        )
        .replace("second:\n  %y", "second:\n  br label %loop2\nloop2:\n  %y")
        .replace(
            "%v = xor i32 %y, 13\n  br label %join",
            """%v = xor i32 %y, 13
  store volatile i32 %y, ptr %p
  br i1 %needed, label %loop2, label %join""",
        )
        .replace("[ %u, %first ], [ %v, %second ]", "[ %u, %loop1 ], [ %v, %loop2 ]")
    )
    function = _function(source)
    _place(function)
    assert {get_value_name(op.block) for op in _multiplications(function)} == {
        "first",
        "second",
    }


def test_dead_computation_chain_does_not_hold_a_candidate_at_entry() -> None:
    source = COLD.replace(
        "entry:\n",
        "entry:\n  %dead = mul i32 %a, 7\n  %dead.user = xor i32 %dead, 19\n",
    )
    function = _function(source)
    _place(function)
    assert {get_value_name(op.block) for op in _multiplications(function)} == {
        "first",
        "second",
    }


@dataclass(slots=True)
class _TracingCSE(_PlacementCSE):
    accepted: list[tuple[Operation, Operation, Operation]] = field(default_factory=list)
    attempts: int = 0
    invalidated: bool = False

    def merge(self, existing: Operation, new: Operation) -> Operation | None:
        self.attempts += 1
        tracked = self.siblings is not None
        survivor = _PlacementCSE.merge(self, existing, new)
        if survivor is not None:
            self.accepted.append((existing, new, survivor))
            if tracked and existing.name is I_SETCCr:
                self.invalidated = self.siblings is None
        return survivor


def _sibling_trace(
    arms: list[int], duplicate: int | None, filtered: bool
) -> tuple[list[tuple[int, int, int]], int, bool]:
    """Equal comparisons in the entry, demanded by pinned SETCC users
    in the switch arms. Arm zero is a use in the entry itself."""
    function = MIFunction(None)
    blocks = [Block(parent=function) for _ in range(max(arms) + 1)]
    function.blocks.extend(blocks)
    entry = blocks[0]
    for block in blocks[1:]:
        entry.add_successor(block)
    arg = entry.add_argument(RegisterClassResult(CLS_GR8))
    # Independent roots are visited in reverse list order by block_rpo.
    for arm in reversed(arms):
        compare = Operation(I_CMP8ri, entry, CMP8riProperties(src2=10))
        entry.operations.append(compare)
        add_reg_op(compare, I_CMP8ri.OP_src1, arg)
        flags = add_reg_res(compare, I_CMP8ri.RES_EFLAGS)
        for _ in range(2 if arm == duplicate else 1):
            use = Operation(I_SETCCr, blocks[arm], SETCCrProperties(cond=CCODE.EQUAL))
            blocks[arm].operations.append(use)
            add_reg_op(use, I_SETCCr.OP_EFLAGS, flags)
            add_reg_res(use, I_SETCCr.RES_dst)
    numbers = {op: i for i, op in enumerate(op for b in blocks for op in b.operations)}
    tree = compute_dominator_tree(entry, predecessor_blocks, successor_blocks)
    weights = dict.fromkeys(blocks, 1.0 / (len(blocks) - 1))
    weights[entry] = 1.0
    frequencies = BlockFrequencyInfo(BranchProbabilityInfo({}, {}), weights)
    policy = _TracingCSE(
        X86CSE(),
        tree,
        frequencies,
        UNSPILLABLE_REGISTERS,
        1.0,
        _DominatorPathMinimum(tree, frequencies),
        reconsider=lambda _: True,
    )
    cse_function(
        function, policy, tree, policy.moved, policy.decline_all if filtered else None
    )
    trace = [(numbers[a], numbers[b], numbers[c]) for a, b, c in policy.accepted]
    return trace, policy.attempts, policy.invalidated


def test_sibling_demands_invalidation_and_order() -> None:
    rng = Random(461)  # noqa: S311 -- reproducible demand orders
    for _ in range(25):
        arms = list(range(1, rng.randrange(36, 70)))
        rng.shuffle(arms)
        # Merging the two SETCC users invalidates the comparison that
        # feeds them, even though it belongs to another class.
        duplicate = rng.choice(arms)
        expected, attempts, _ = _sibling_trace(arms, duplicate, False)
        actual, filtered, invalidated = _sibling_trace(arms, duplicate, True)
        assert invalidated and filtered < attempts
        assert actual == expected
        # Repeated demands must find their original representatives.
        arms.extend(rng.choices(arms, k=8))
        assert (
            _sibling_trace(arms, None, True)[0] == _sibling_trace(arms, None, False)[0]
        )


def test_late_entry_demand_reoffers_the_moved_survivor() -> None:
    arms = [*range(1, 41), 0]
    expected, attempts, _ = _sibling_trace(arms, None, False)
    actual, filtered, _ = _sibling_trace(arms, None, True)
    assert filtered < attempts
    assert actual == expected
    # The 40 comparison merges expose 40 more merges with the entry SETCC.
    assert len(actual) == 80
