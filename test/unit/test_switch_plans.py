"""Compare plans with LLVM switch semantics, independently of plan selection."""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import replace
from io import StringIO
from random import Random

import pytest

from isel.switch import (
    AffineResult,
    BitTests,
    ComputeValues,
    ConstantResult,
    Equal,
    If,
    InRange,
    JumpTable,
    LessThan,
    PackedLookup,
    RangeCheck,
    SelectResult,
    Strategy,
    SwitchFacts,
    SwitchLoweringPolicy,
    SwitchPlan,
    TableLookup,
    Transfer,
    Unreachable,
    _Domain,
    format_switch_plan,
    plan_switch,
)
from llvm_ir.basic_block import BasicBlock
from llvm_ir.constants import ConstantFP, ConstantInt, PoisonValue
from llvm_ir.instructions import Br, Phi, Switch
from llvm_ir.instructions import Unreachable as LLVMUnreachable
from llvm_ir.transform import set_operand
from llvm_ir.types import IntegerType, typ_double
from llvm_ir.values import Value
from llvm_parse.parser import parse

POLICY = SwitchLoweringPolicy()
COMPARISONS = replace(
    POLICY,
    allow_jump_tables=False,
    allow_bit_tests=False,
    allow_constant_results=False,
)


def _parse(source: str) -> Switch:
    module = parse(StringIO(source))
    assert module is not None
    return next(
        inst
        for fn in module.functions
        for bb in fn
        for inst in bb
        if isinstance(inst, Switch)
    )


def _dispatch(
    cases: list[tuple[int, str]], *, bits: int = 8, unreachable: bool = False
) -> Switch:
    arms = " ".join(f"i{bits} {value}, label %{name}" for value, name in cases)
    blocks = "\n".join(
        f"{name}:\n ret i32 0" for name in dict.fromkeys(name for _, name in cases)
    )
    default = "unreachable" if unreachable else "ret i32 1"
    return _parse(f"""
        define i32 @test(i{bits} %x) {{
        entry:
          switch i{bits} %x, label %default [ {arms} ]
        {blocks}
        default:
          {default}
        }}
    """)


def _results(
    values: Mapping[int, tuple[int, ...] | None],
    *,
    result_bits: int = 32,
    default: tuple[int, ...] | None = None,
    direct: int | None = None,
    unreachable: bool = False,
    undefined: frozenset[int] = frozenset(),
) -> Switch:
    columns = len(next(row for row in values.values() if row is not None))
    arms, blocks = [], []
    incoming: list[list[str]] = [[] for _ in range(columns)]
    for i, (value, row) in enumerate(values.items()):
        name = f"case{i}"
        arms.append(f"i8 {value}, label %{'join' if value == direct else name}")
        if value in undefined:
            assert value != direct
            blocks.append(f"{name}:\n unreachable")
            continue
        if value != direct:
            instructions = "call void @side()\n" if row is None else ""
            blocks.append(f"{name}:\n {instructions}br label %join")
        for column in range(columns):
            constant = row[column] if row is not None else 77
            incoming[column].append(
                f"[ {constant}, %{'entry' if value == direct else name} ]"
            )
    if default is not None:
        blocks.append("default:\n br label %join")
        for column in range(columns):
            incoming[column].append(f"[ {default[column]}, %default ]")
    else:
        blocks.append(
            "default:\n " + ("unreachable" if unreachable else f"ret i{result_bits} 0")
        )
    phis = "\n".join(
        f"%p{i} = phi i{result_bits} {', '.join(row)}" for i, row in enumerate(incoming)
    )
    # Keep every phi live, without changing what the planner must supply.
    calls = "\n".join(f"call void @use(i{result_bits} %p{i})" for i in range(columns))
    return _parse(f"""
        declare void @side()
        declare void @use(i{result_bits})
        define i{result_bits} @test(i8 %x) {{
        entry:
          switch i8 %x, label %default [ {" ".join(arms)} ]
        {"\n".join(blocks)}
        join:
          {phis}
          {calls}
          ret i{result_bits} %p0
        }}
    """)


type Outcome = tuple[BasicBlock, tuple[int | Value, ...]] | None


def _destination(block: BasicBlock, predecessor: BasicBlock) -> Outcome:
    if len(block.instructions) == 1 and isinstance(block.instructions[0], Br):
        branch = block.instructions[0]
        if len(branch.operands) == 1:
            target = branch.operands[0]
            assert isinstance(target, BasicBlock)
            predecessor, block = block, target
    values: list[int | Value] = []
    for inst in block:
        if isinstance(inst, LLVMUnreachable):
            return None
        if not isinstance(inst, Phi):
            break
        value = inst.get_operand_for(predecessor)
        if isinstance(value, ConstantInt):
            assert isinstance(value.type, IntegerType)
            values.append(value.value % (1 << value.type.bits))
        elif isinstance(value, ConstantFP):
            values.append(value.bits)
        else:
            values.append(value)
    return block, tuple(values)


def _reference(switch: Switch, value: int) -> Outcome:
    typ = switch.operands[0].type
    assert isinstance(typ, IntegerType)
    value %= 1 << typ.bits
    destination = switch.operands[1]
    for i in range(2, len(switch.operands), 2):
        constant = switch.operands[i]
        assert isinstance(constant, ConstantInt)
        if constant.value % (1 << typ.bits) == value:
            destination = switch.operands[i + 1]
            break
    assert isinstance(destination, BasicBlock)
    return _destination(destination, switch.parent)


def _evaluate(plan: SwitchPlan, value: int) -> Outcome:
    value %= 1 << plan.bits
    signed = value if value < 1 << (plan.bits - 1) else value - (1 << plan.bits)
    node = plan.root
    while True:
        if isinstance(node, Transfer):
            assert isinstance(node.destination, BasicBlock)
            assert isinstance(node.predecessor, BasicBlock)
            return _destination(node.destination, node.predecessor)
        if isinstance(node, Unreachable):
            return None
        if isinstance(node, If):
            test = node.test
            if isinstance(test, Equal):
                condition = signed == test.value
            elif isinstance(test, LessThan):
                condition = signed < test.value
            else:
                condition = (value - test.index.base) % (
                    1 << plan.bits
                ) < test.index.size
            node = node.yes if condition else node.no
            continue
        index = (value - node.index.base) % (1 << plan.bits)
        if node.requires_range_check and index >= node.index.size:
            node = node.miss
            continue
        # Check safety even when the planner claims no guard is needed.
        assert index < node.index.size
        if isinstance(node, JumpTable):
            node = node.entries[index]
            continue
        if isinstance(node, BitTests):
            tested = node.masks[:-1] if node.exhaustive else node.masks
            node = next(
                (action for mask, action in tested if mask & (1 << index)),
                node.masks[-1][1] if node.exhaustive else node.miss,
            )
            continue
        assert isinstance(node, ComputeValues)
        if node.valid_mask is not None and not (node.valid_mask & (1 << index)):
            node = node.miss
            continue
        values = []
        for expr in node.expressions:
            if isinstance(expr, ConstantResult):
                result = expr.value
            elif isinstance(expr, AffineResult):
                result = expr.multiplier * index + expr.offset
            elif isinstance(expr, PackedLookup):
                shift = index * expr.element_bits
                assert shift < expr.word_bits
                result = (expr.data >> shift) & ((1 << expr.element_bits) - 1)
            elif isinstance(expr, SelectResult):
                assert index < expr.word_bits
                result = expr.if_set if expr.mask & (1 << index) else expr.if_clear
            else:
                result = expr.entries[index]
            if isinstance(expr, (ConstantResult, TableLookup)):
                if isinstance(expr.result_type, IntegerType):
                    result %= 1 << expr.result_type.bits
            else:
                result %= 1 << expr.bits
            values.append(result)
        assert isinstance(node.destination, BasicBlock)
        return node.destination, tuple(values)


def _nodes(node: Strategy) -> list[Strategy]:
    pending, result = [node], []
    while pending:
        node = pending.pop()
        result.append(node)
        if isinstance(node, If):
            pending.extend((node.yes, node.no))
        elif isinstance(node, (BitTests, JumpTable, ComputeValues)):
            pending.append(node.miss)
    return result


def _check(
    switch: Switch,
    policy: SwitchLoweringPolicy = POLICY,
    facts: SwitchFacts | None = None,
) -> SwitchPlan:
    plan = plan_switch(switch, policy, facts=facts)
    for value in range(-(1 << (plan.bits - 1)), 1 << (plan.bits - 1)):
        if facts and (
            (facts.lower_bound is not None and value < facts.lower_bound)
            or (facts.upper_bound is not None and value > facts.upper_bound)
        ):
            continue
        expected = _reference(switch, value)
        if expected is not None:  # No behavioral obligation for undefined inputs.
            assert _evaluate(plan, value) == expected, (value, format_switch_plan(plan))
    return plan


@pytest.mark.parametrize("bits", [1, 3, 8])
@pytest.mark.parametrize(
    "policy", [POLICY, COMPARISONS, replace(POLICY, max_search_states=0)]
)
def test_integer_domains_and_fallback(bits: int, policy: SwitchLoweringPolicy) -> None:
    values = sorted({0, (1 << (bits - 1)) - 1, 1 << (bits - 1), (1 << bits) - 1})
    switch = _dispatch([(n, f"dest{i}") for i, n in enumerate(values)], bits=bits)
    _check(switch, policy)


def test_coalesce_range_and_keep_phi_provenance() -> None:
    switch = _dispatch([(i, "shared") for i in range(-7, 9)])
    plan = _check(switch, COMPARISONS)
    assert isinstance(plan.root, If) and isinstance(plan.root.test, InRange)
    assert isinstance(plan.root.yes, Transfer)
    assert plan.root.yes.predecessor is switch.parent


def test_jump_tables_and_local_unreachable_proofs() -> None:
    cases = [(i, f"dest{i}") for i in [*range(8), *range(80, 88)]]
    # At the 10% default one table would span both clusters (16 of 88).
    policy = replace(
        POLICY, allow_bit_tests=False, jump_table_cost=0.1, min_table_density=0.4
    )
    for unreachable in (False, True):
        plan = _check(_dispatch(cases, unreachable=unreachable), policy)
        tables = [n for n in _nodes(plan.root) if isinstance(n, JumpTable)]
        assert len(tables) == 2
        assert isinstance(plan.root, If)
        assert all(t.requires_range_check != unreachable for t in tables)
        if unreachable:
            assert all(t.range_check is RangeCheck.UNREACHABLE_MISS for t in tables)


def test_range_facts_and_forced_checks() -> None:
    switch = _dispatch([(i, f"dest{i}") for i in range(8)])
    policy = replace(POLICY, allow_bit_tests=False, jump_table_cost=0.0)
    plan = _check(switch, policy, SwitchFacts(lower_bound=0, upper_bound=7))
    assert isinstance(plan.root, JumpTable)
    assert plan.root.range_check is RangeCheck.PATH_BOUNDS
    forced = _check(
        switch,
        replace(policy, keep_range_checks=True),
        SwitchFacts(lower_bound=0, upper_bound=7),
    )
    assert isinstance(forced.root, JumpTable) and forced.root.requires_range_check
    full = _check(_dispatch([(i, f"dest{i}") for i in range(8)], bits=3), policy)
    assert isinstance(full.root, JumpTable)
    assert full.root.range_check is RangeCheck.FULL_DOMAIN


def test_bit_tests_with_holes_and_multiple_destinations() -> None:
    cases = [(i, "odd" if i % 2 else "even") for i in [0, 2, 3, 5, 8, 9, 11, 15]]
    plan = _check(
        _dispatch(cases), replace(POLICY, allow_jump_tables=False, bit_test_cost=0.0)
    )
    assert any(isinstance(n, BitTests) for n in _nodes(plan.root))


@pytest.mark.parametrize(
    "kind,values,policy",
    [
        (ConstantResult, [7] * 8, POLICY),
        (AffineResult, [3 + i * 5 for i in range(8)], POLICY),
        (
            PackedLookup,
            [1, 0, 0, 1, 0, 1, 1, 0],
            replace(POLICY, allow_affine_values=False),
        ),
        (TableLookup, [100001, 3456, 78565, 456765, 34, 76323, 652634, 879456], POLICY),
        (SelectResult, [100001, 0, 0, 100001, 0, 100001, 100001, 0], POLICY),
    ],
)
def test_constant_result_encodings(
    kind: type, values: list[int], policy: SwitchLoweringPolicy
) -> None:
    switch = _results({i: (value,) for i, value in enumerate(values)}, direct=0)
    plan = _check(switch, policy)
    computed = [n for n in _nodes(plan.root) if isinstance(n, ComputeValues)]
    assert computed and any(
        isinstance(expr, kind) for n in computed for expr in n.expressions
    )


def test_modular_affine_results_and_multiple_phis() -> None:
    switch = _results(
        {i: ((250 + 5 * i) % 256, i % 3) for i in range(12)}, result_bits=8
    )
    plan = _check(switch)
    computed = [n for n in _nodes(plan.root) if isinstance(n, ComputeValues)]
    assert computed and all(len(n.phis) == len(n.expressions) == 2 for n in computed)
    assert any(
        isinstance(expr, AffineResult) for n in computed for expr in n.expressions
    )


def test_affine_recognition_ignores_excluded_holes() -> None:
    switch = _results({i: None if i in (3, 11) else (5 * i + 7,) for i in range(16)})
    # A jump table would take all 16 cases, as in LLVM, where the calls in
    # cases 3 and 11 keep SimplifyCFG from computing the results.
    policy = replace(POLICY, max_split_candidates=1, allow_jump_tables=False)
    plan = _check(switch, policy)
    node = plan.root
    for _ in range(2):
        assert isinstance(node, If) and isinstance(node.test, Equal)
        node = node.no
    assert isinstance(node, ComputeValues)
    assert isinstance(node.expressions[0], AffineResult)
    assert node.valid_mask is None


@pytest.mark.parametrize(
    "values",
    [
        {0: (0,), 2: (0,), 3: (128,)},
        # No odd index difference: the smallest gcd still finds the pattern.
        {0: (0,), 4: (0,), 6: (128,)},
    ],
)
def test_affine_recognition_with_ambiguous_first_pair(
    values: dict[int, tuple[int, ...]],
) -> None:
    policy = replace(
        POLICY,
        allow_jump_tables=False,
        allow_value_tables=False,
        allow_packed_values=False,
        affine_cost=0.0,
        max_search_states=1,
    )
    plan = _check(_results(values, result_bits=8, unreachable=True), policy)
    assert isinstance(plan.root, ComputeValues)
    expression = plan.root.expressions[0]
    assert isinstance(expression, AffineResult)
    for index, (expected,) in values.items():
        assert (expression.multiplier * index + expression.offset) % 256 == expected


def test_domain_cache_keys_ignore_exclusions_outside_bounds() -> None:
    domain = _Domain(0, 7, frozenset((-1, 3, 8)))
    equivalent = _Domain(0, 7, frozenset((3,)))
    cache = {domain: "cached plan"}
    assert cache[equivalent] == "cached plan"
    assert domain.size() == 7


def test_unreachable_cases_become_undefined_lookup_holes() -> None:
    values = {i: (i * i * 912 + 1,) for i in range(16)}
    undefined = frozenset((3, 6, 11))
    switch = _results(values, undefined=undefined)
    plan = _check(
        switch,
        replace(
            POLICY,
            max_peel_cases=0,
            lookup_cost=0.0,
            size_weight=0.0,
            max_search_states=1,
        ),
    )
    assert isinstance(plan.root, ComputeValues)
    assert plan.root.valid_mask is None
    assert plan.root.requires_range_check  # Reachable default outside the table.
    set_operand(switch, 0, ConstantInt(type=IntegerType(8), value=3))
    assert isinstance(plan_switch(switch, POLICY).root, Unreachable)


@pytest.mark.parametrize("hole", [False, True])
@pytest.mark.parametrize("unreachable", [False, True])
def test_bit_tests_drop_last_test_only_for_exhaustive_masks(
    hole: bool,
    unreachable: bool,
) -> None:
    cases = [(i, "odd" if i % 2 else "even") for i in range(16) if i != 3 or not hole]
    policy = replace(POLICY, allow_jump_tables=False, max_search_states=1)
    plan = _check(_dispatch(cases, unreachable=unreachable), policy)
    assert isinstance(plan.root, BitTests)
    assert plan.root.exhaustive == (not hole or unreachable)
    assert plan.root.requires_range_check != unreachable


def test_integer_table_storage_type_and_abi_stride() -> None:
    switch = _results(
        {i: (value,) for i, value in enumerate([3, 0, 19, 1, 0, 7, 32, 2])}
    )
    switch.parent.parent.parent.data_layout = b"e-i16:32"
    policy = replace(
        POLICY,
        storage_types=(IntegerType(16),),
        allow_affine_values=False,
        allow_packed_values=False,
        lookup_cost=0.0,
        size_weight=0.0,
    )
    plan = _check(switch, policy)
    assert isinstance(plan.root, ComputeValues)
    table = plan.root.expressions[0]
    assert isinstance(table, TableLookup)
    assert table.result_type == IntegerType(32)
    assert table.storage_type == IntegerType(16)
    assert table.stride == table.alignment == 4
    # The limit counts array stride, including ABI padding.
    limited = _check(switch, replace(policy, max_table_bytes=8))
    for node in _nodes(limited.root):
        if isinstance(node, ComputeValues):
            assert all(
                not isinstance(expr, TableLookup)
                or len(expr.entries) * expr.stride <= 8
                for expr in node.expressions
            )


def test_floating_point_table_preserves_encodings_and_other_phis() -> None:
    # Include signed zeros, infinity, a subnormal and distinct NaN payloads.
    encodings = [
        0,
        1 << 63,
        0x7FF0000000000000,
        1,
        0x7FF8000000000001,
        0x7FF8000000000002,
        0x3FF0000000000000,
        0xBFF0000000000000,
    ]
    arms = " ".join(f"i8 {i}, label %case{i}" for i in range(8))
    blocks = "\n".join(f"case{i}: br label %join" for i in range(8))
    fp_inputs = ", ".join(
        f"[ 0x{value:016X}, %case{i} ]" for i, value in enumerate(encodings)
    )
    int_inputs = ", ".join(f"[ {i * 7}, %case{i} ]" for i in range(8))
    switch = _parse(f"""
        declare void @use(i32)
        define double @test(i8 %x) {{
        entry: switch i8 %x, label %default [ {arms} ]
        {blocks}
        default: ret double 0.0
        join:
          %fp = phi double {fp_inputs}
          %int = phi i32 {int_inputs}
          call void @use(i32 %int)
          ret double %fp
        }}
    """)
    policy = replace(POLICY, lookup_cost=0.0, affine_cost=0.0, size_weight=0.0)
    plan = _check(switch, policy)
    assert isinstance(plan.root, ComputeValues)
    table, affine = plan.root.expressions
    assert isinstance(table, TableLookup)
    assert table.result_type is table.storage_type is typ_double
    assert table.entries == tuple(encodings)
    assert table.stride == table.alignment == 8
    assert isinstance(affine, AffineResult)
    unsupported = _check(switch, replace(policy, storage_types=(IntegerType(64),)))
    assert not any(isinstance(n, ComputeValues) for n in _nodes(unsupported.root))
    # Distinct constant objects with the same encoding compare structurally.
    phi = plan.root.phis[0]
    assert isinstance(phi, Phi)
    for i in range(0, len(phi.operands), 2):
        set_operand(phi, i, ConstantFP(type=typ_double, bits=encodings[4]))
    constant_plan = _check(switch, policy)
    assert isinstance(constant_plan.root, ComputeValues)
    expr = constant_plan.root.expressions[0]
    assert isinstance(expr, ConstantResult)
    assert expr.result_type is typ_double and expr.value == encodings[4]


@pytest.mark.parametrize("default", [None, (99,)])
def test_result_table_holes(default: tuple[int, ...] | None) -> None:
    switch = _results(
        {i: (i * i * 999,) for i in [0, 1, 3, 4, 6, 7, 9, 10]}, default=default
    )
    policy = replace(POLICY, allow_jump_tables=False, lookup_cost=0.0, size_weight=0.0)
    plan = _check(switch, policy)
    computed = [n for n in _nodes(plan.root) if isinstance(n, ComputeValues)]
    assert computed
    assert any(n.valid_mask is not None for n in computed) == (default is None)


@pytest.mark.parametrize("exceptions", [(3,), (3, 11)])
def test_peel_side_effecting_exceptions_before_constant_lookup(
    exceptions: tuple[int, ...],
) -> None:
    values = {
        i: (i * i * 12345 + 83,) if i not in exceptions else None for i in range(16)
    }
    policy = replace(POLICY, lookup_cost=0.1, size_weight=0.0, max_split_candidates=1)
    plan = _check(_results(values), policy)
    node = plan.root
    peeled = []
    while isinstance(node, If) and isinstance(node.test, Equal):
        peeled.append(node.test.value)
        node = node.no
    assert set(peeled) == set(exceptions)
    assert isinstance(node, ComputeValues)
    assert node.valid_mask is None


def test_do_not_fold_arbitrary_instructions_or_direct_returns() -> None:
    switch = _dispatch([(i, f"dest{i}") for i in range(8)])
    assert not any(isinstance(n, ComputeValues) for n in _nodes(_check(switch).root))
    switch = _results({i: None if i == 3 else (i,) for i in range(8)})
    _check(switch)


def test_unreachable_after_call_is_not_an_unreachable_default() -> None:
    switch = _parse("""
        declare void @side()
        define void @test(i3 %x) {
        entry: switch i3 %x, label %default [ i3 0, label %a i3 1, label %b ]
        a: ret void
        b: ret void
        default: call void @side()
          unreachable
        }
    """)
    plan = _check(switch)
    assert _evaluate(plan, 7) == (switch.operands[1], ())


def test_empty_switch_and_constant_selector() -> None:
    assert isinstance(_check(_dispatch([])).root, Transfer)
    switch = _dispatch([(0, "a"), (3, "b")])
    set_operand(switch, 0, ConstantInt(type=IntegerType(8), value=3))
    plan = plan_switch(switch, POLICY)
    assert isinstance(plan.root, Transfer) and plan.root.destination.name == "b"


def test_wide_sparse_switch_has_bounded_tables_and_search() -> None:
    values = [-(1 << 127), -1, 0, 1, 1 << 100, (1 << 127) - 1]
    switch = _dispatch([(n, f"dest{i}") for i, n in enumerate(values)], bits=128)
    plan = plan_switch(
        switch, replace(POLICY, max_table_entries=8, max_search_states=3)
    )
    for value in [*values, 42, -(1 << 100)]:
        assert _evaluate(plan, value) == _reference(switch, value)
    assert all(
        not isinstance(n, JumpTable) or len(n.entries) <= 8 for n in _nodes(plan.root)
    )


def test_pure_deterministic_planning_and_short_reprs() -> None:
    switch = _results({i: (i * i,) for i in range(16)})
    blocks = switch.parent.parent.basic_blocks
    instructions = [inst for bb in blocks for inst in bb]
    snapshot = [
        (inst, inst.parent, tuple(inst.operands), tuple(inst.uses))
        for inst in instructions
    ]
    one, two = plan_switch(switch, POLICY), plan_switch(switch, POLICY)
    assert one == two
    assert format_switch_plan(one) == format_switch_plan(two)
    assert snapshot == [
        (inst, inst.parent, tuple(inst.operands), tuple(inst.uses))
        for inst in instructions
    ]
    assert all(len(repr(node)) < 1000 for node in _nodes(one.root))


def test_profile_peeling_and_default_probability() -> None:
    switch = _dispatch([(i * 10, f"dest{i}") for i in range(10)])
    policy = replace(COMPARISONS, max_split_candidates=1)
    plan = _check(switch, policy, SwitchFacts(case_weights={70: 1000.0}))
    assert isinstance(plan.root, If) and plan.root.test == Equal(70)


def test_random_small_switches_exhaustively() -> None:
    rng = Random(173)  # noqa: S311 -- deterministic semantic test inputs.
    policies = [POLICY, COMPARISONS, replace(POLICY, allow_jump_tables=False)]
    for _ in range(30):
        values = rng.sample(range(32), rng.randrange(1, 25))
        cases = [(value, f"dest{rng.randrange(5)}") for value in values]
        for policy in policies:
            _check(_dispatch(cases, bits=5), policy)


def test_random_result_patterns_and_guarded_holes() -> None:
    rng = Random(271)  # noqa: S311 -- deterministic semantic test inputs.
    for bits in (3, 8, 32):
        for mode in range(12):
            cases = rng.sample(range(-12, 13), rng.randrange(5, 20))
            values = {
                value: (rng.randrange(1 << bits), (7 * value) % (1 << bits))
                for value in cases
            }
            _check(
                _results(
                    values,
                    result_bits=bits,
                    default=(0, 0) if mode % 3 == 0 else None,
                    unreachable=mode % 3 == 1,
                )
            )


def test_unhandled_phi_input_retains_its_original_edge() -> None:
    switch = _results({i: (i * i, i * 7) for i in range(8)})
    phi = next(
        inst
        for block in switch.parent.parent
        for inst in block
        if isinstance(inst, Phi) and inst.name == "p1"
    )
    set_operand(phi, 0, PoisonValue(type=phi.type))
    _check(switch)


def test_malformed_cases_facts_and_policy() -> None:
    switch = _dispatch([(0, "a"), (1, "b")])
    set_operand(switch, 4, ConstantInt(type=IntegerType(8), value=256))
    with pytest.raises(ValueError, match="Duplicate"):
        plan_switch(switch, POLICY)
    with pytest.raises(ValueError, match="range"):
        plan_switch(
            _dispatch([]), POLICY, facts=SwitchFacts(lower_bound=3, upper_bound=2)
        )
    with pytest.raises(ValueError, match="weight"):
        plan_switch(
            _dispatch([]), POLICY, facts=SwitchFacts(default_weight=float("nan"))
        )
    with pytest.raises(ValueError, match="positive"):
        replace(POLICY, max_table_entries=0)


@pytest.mark.parametrize("key", [-129, 256, 512])
def test_reject_out_of_range_weight_keys(key: int) -> None:
    with pytest.raises(ValueError, match="weight key"):
        plan_switch(
            _dispatch([(key % 256, "case")]),
            POLICY,
            facts=SwitchFacts(case_weights={key: 1.0}),
        )


def test_signed_and_unsigned_weight_spellings_agree() -> None:
    switch = _dispatch([(-1, "case")])
    assert plan_switch(switch, POLICY, facts=SwitchFacts(case_weights={-1: 2.0})) == (
        plan_switch(switch, POLICY, facts=SwitchFacts(case_weights={255: 2.0}))
    )
