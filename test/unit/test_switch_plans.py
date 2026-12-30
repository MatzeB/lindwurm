"""Compare plans with LLVM switch semantics, independently of plan selection."""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import replace
from io import StringIO
from random import Random

import pytest

from ir.ir import Block, Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.cse import cse_constants
from isel.generic_build import build_constant, build_iconst, build_poison, function_of
from isel.llvm2mir import llvm2mir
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
from llvm_ir.constants import (
    Constant,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, typ_double
from llvm_parse.parser import parse
from mir.arbitrary import ARBITRARY
from mir.mifunction import MIFunction, get_value_name

POLICY = SwitchLoweringPolicy()
COMPARISONS = replace(
    POLICY,
    allow_jump_tables=False,
    allow_bit_tests=False,
    allow_constant_results=False,
)


def _parse(source: str) -> Operation:
    module = parse(StringIO(source))
    assert module is not None
    for function in module.functions:
        if function.basic_blocks:
            mir = llvm2mir(function)
            for block in mir:
                for operation in block:
                    if operation.name is ops.I_Switch:
                        return operation
    raise AssertionError("No switch")


def _function(switch: Operation) -> MIFunction:
    function = switch.block.parent
    assert isinstance(function, MIFunction)
    return function


def _set_operand(operation: Operation, index: int, constant: Constant) -> None:
    operation.operands[index].set(build_constant(function_of(operation), constant))


def _dispatch(
    cases: list[tuple[int, str]], *, bits: int = 8, unreachable: bool = False
) -> Operation:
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
) -> Operation:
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


type Outcome = tuple[Block, tuple[int | Value, ...]] | None


def _destination(block: Block, incoming: tuple[Value, ...]) -> Outcome:
    instructions = [
        operation
        for operation in block
        if operation.name
        not in (
            ops.I_Constant,
            ops.I_IConst,
            ops.I_FConst,
            ops.I_Global,
            ops.I_UndefValue,
            ops.I_PoisonValue,
            ARBITRARY,
        )
    ]
    if (
        len(instructions) == 1
        and instructions[0].name is ops.I_Br
        and len(block.outs) == 1
    ):
        edge = block.outs[0]
        incoming = tuple(operand.value for operand in edge.operands[1:])
        block = edge.dest
        instructions = [
            operation
            for operation in block
            if operation.name
            not in (
                ops.I_Constant,
                ops.I_IConst,
                ops.I_FConst,
                ops.I_Global,
                ops.I_UndefValue,
                ops.I_PoisonValue,
                ARBITRARY,
            )
        ]
    if instructions and instructions[0].name is ops.I_Unreachable:
        return None
    values: list[int | Value] = []
    for value in incoming:
        typ = g.value_type(value)
        integer = g.int_constant(value)
        floating = g.float_constant_bits(value)
        if integer is not None:
            assert isinstance(typ, IntegerType)
            values.append(integer % (1 << typ.bits))
        elif floating is not None:
            values.append(floating)
        elif isinstance(g.payload(value), ConstantPointerNull):
            values.append(0)
        else:
            values.append(value)
    return block, tuple(values)


def _reference(switch: Operation, value: int) -> Outcome:
    typ = g.value_type(switch.operands[0].value)
    assert isinstance(typ, IntegerType)
    value %= 1 << typ.bits
    edge = switch.block.outs[0]
    for operand, case_edge in zip(
        switch.operands[1:], switch.block.outs[1:], strict=True
    ):
        constant = g.int_constant(operand.value)
        assert constant is not None
        if constant % (1 << typ.bits) == value:
            edge = case_edge
            break
    return _destination(
        edge.dest, tuple(operand.value for operand in edge.operands[1:])
    )


def _evaluate(plan: SwitchPlan, value: int) -> Outcome:
    value %= 1 << plan.bits
    signed = value if value < 1 << (plan.bits - 1) else value - (1 << plan.bits)
    node = plan.root
    while True:
        if isinstance(node, Transfer):
            assert isinstance(node.destination, Block)
            assert isinstance(node.predecessor, Block)
            return _destination(
                node.destination, tuple(value for _, value in node.incoming)
            )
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
        assert isinstance(node.destination, Block)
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
    switch: Operation,
    policy: SwitchLoweringPolicy = POLICY,
    facts: SwitchFacts | None = None,
    *,
    layout: DataLayout | None = None,
) -> SwitchPlan:
    plan = plan_switch(switch, policy, facts=facts, layout=layout or DataLayout())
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
    assert plan.root.yes.predecessor is switch.block


@pytest.mark.parametrize(
    "typ,constant", [("ptr", "null"), ("i32", "17"), ("double", "-0.0")]
)
def test_shared_destination_with_equal_constant_bindings(
    typ: str, constant: str
) -> None:
    switch = _parse(f"""
        define i32 @test(i8 %x, ptr %out) {{
        entry:
          switch i8 %x, label %default [
            i8 0, label %a i8 1, label %a i8 2, label %c i8 3, label %b
            i8 4, label %c i8 5, label %c i8 6, label %c i8 7, label %c
          ]
        a:
          %v = phi {typ} [{constant}, %entry], [{constant}, %entry]
          store {typ} %v, ptr %out
          ret i32 11
        b: ret i32 22
        c: ret i32 33
        default: ret i32 44
        }}
    """)
    # Deliberately create separate MIR definitions; parsed scalar literals
    # already share their definitions through LLVM constant uniquing.
    first = switch.block.outs[1].operands[1].value
    if typ == "i32":
        duplicate = ConstantInt(IntegerType(32), 17)
    elif typ == "double":
        duplicate = ConstantFP(typ_double, 1 << 63)
    else:
        duplicate = ConstantPointerNull(g.value_type(first))
    switch.block.outs[2].operands[1].set(build_constant(function_of(switch), duplicate))
    second = switch.block.outs[2].operands[1].value
    assert first is not second
    cse_constants(_function(switch))
    assert (
        switch.block.outs[1].operands[1].value is switch.block.outs[2].operands[1].value
    )
    policy = replace(POLICY, bit_test_cost=0.0, allow_constant_results=False)
    plan = _check(switch, policy)
    assert isinstance(plan.root, BitTests)
    assert [mask for mask, _ in plan.root.masks] == [244, 3, 8]
    assert plan.root.exhaustive and plan.root.requires_range_check

    # MIR permits edges to the same block with different bindings. They must
    # remain separate even though the destination is identical.
    switch.block.outs[2].operands[1].set(
        build_poison(function_of(switch), g.value_type(first))
    )
    distinct = _check(switch, policy)
    assert not isinstance(distinct.root, BitTests)


def test_equivalent_default_binding_is_redundant() -> None:
    switch = _parse("""
        define i32 @test(i8 %x) {
        entry:
          switch i8 %x, label %join [i8 1, label %join]
        join:
          %v = phi i32 [42, %entry], [42, %entry]
          ret i32 %v
        }
    """)
    cse_constants(_function(switch))
    plan = _check(switch, COMPARISONS)
    assert isinstance(plan.root, Transfer)
    switch.block.outs[1].operands[1].set(
        build_iconst(function_of(switch), IntegerType(32), 43)
    )
    assert isinstance(_check(switch, COMPARISONS).root, If)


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
    _set_operand(switch, 0, ConstantInt(type=IntegerType(8), value=3))
    assert isinstance(
        plan_switch(switch, POLICY, layout=DataLayout()).root, Unreachable
    )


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
    layout = DataLayout("e-i16:32")
    policy = replace(
        POLICY,
        storage_types=(IntegerType(16),),
        allow_affine_values=False,
        allow_packed_values=False,
        lookup_cost=0.0,
        size_weight=0.0,
    )
    plan = _check(switch, policy, layout=layout)
    assert isinstance(plan.root, ComputeValues)
    table = plan.root.expressions[0]
    assert isinstance(table, TableLookup)
    assert table.result_type == IntegerType(32)
    assert table.storage_type == IntegerType(16)
    assert table.stride == table.alignment == 4
    # The limit counts array stride, including ABI padding.
    limited = _check(switch, replace(policy, max_table_bytes=8), layout=layout)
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
    assert isinstance(phi.owner, Block)
    for edge in phi.owner.ins:
        edge.operands[phi.number].set(
            build_constant(
                function_of(edge.source), ConstantFP(type=typ_double, bits=encodings[4])
            )
        )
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
    assert _evaluate(plan, 7) == (switch.block.outs[0].dest, ())


def test_empty_switch_and_constant_selector() -> None:
    assert isinstance(_check(_dispatch([])).root, Transfer)
    switch = _dispatch([(0, "a"), (3, "b")])
    _set_operand(switch, 0, ConstantInt(type=IntegerType(8), value=3))
    plan = plan_switch(switch, POLICY, layout=DataLayout())
    assert (
        isinstance(plan.root, Transfer) and get_value_name(plan.root.destination) == "b"
    )


def test_wide_sparse_switch_has_bounded_tables_and_search() -> None:
    values = [-(1 << 127), -1, 0, 1, 1 << 100, (1 << 127) - 1]
    switch = _dispatch([(n, f"dest{i}") for i, n in enumerate(values)], bits=128)
    plan = plan_switch(
        switch,
        replace(POLICY, max_table_entries=8, max_search_states=3),
        layout=DataLayout(),
    )
    for value in [*values, 42, -(1 << 100)]:
        assert _evaluate(plan, value) == _reference(switch, value)
    assert all(
        not isinstance(n, JumpTable) or len(n.entries) <= 8 for n in _nodes(plan.root)
    )


def test_search_that_ends_early_still_finds_the_tables() -> None:
    # Eight islands of six cases, too far apart for one table.
    values = [island * 100_000 + 2 * case for island in range(8) for case in range(6)]
    switch = _dispatch([(n, f"dest{i}") for i, n in enumerate(values)], bits=32)
    limited = replace(POLICY, max_search_states=3)
    plan = plan_switch(switch, limited, layout=DataLayout())
    tables = [node for node in _nodes(plan.root) if isinstance(node, JumpTable)]
    assert len(tables) == 8 and all(len(node.entries) == 11 for node in tables)
    for value in [*values, -1, 1, 11, 99_999, 700_011, 1 << 30]:
        assert _evaluate(plan, value) == _reference(switch, value)
    # Islands of three cases are below a table's size and are compared.
    values = [island * 100_000 + 2 * case for island in range(8) for case in range(3)]
    switch = _dispatch([(n, f"dest{i}") for i, n in enumerate(values)], bits=32)
    plan = plan_switch(switch, limited, layout=DataLayout())
    assert not any(isinstance(node, JumpTable) for node in _nodes(plan.root))
    for value in [*values, -1, 1, 5, 99_999, 700_005]:
        assert _evaluate(plan, value) == _reference(switch, value)


def test_pure_deterministic_planning_and_short_reprs() -> None:
    switch = _results({i: (i * i,) for i in range(16)})
    blocks = _function(switch).blocks
    instructions = [inst for bb in blocks for inst in bb]
    snapshot = [
        (
            inst,
            inst.block,
            tuple(operand.value for operand in inst.operands),
            tuple(tuple(result.uses) for result in inst.results),
        )
        for inst in instructions
    ]
    one, two = (
        plan_switch(switch, POLICY, layout=DataLayout()),
        plan_switch(switch, POLICY, layout=DataLayout()),
    )
    assert one == two
    assert format_switch_plan(one) == format_switch_plan(two)
    assert snapshot == [
        (
            inst,
            inst.block,
            tuple(operand.value for operand in inst.operands),
            tuple(tuple(result.uses) for result in inst.results),
        )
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
        argument
        for block in _function(switch)
        for argument in block.arguments
        if _function(switch).value_names.get(argument) == "p1"
    )
    assert isinstance(phi.owner, Block)
    edge = phi.owner.ins[0]
    edge.operands[phi.number].set(
        build_poison(function_of(edge.source), g.value_type(phi))
    )
    _check(switch)


def test_malformed_cases_facts_and_policy() -> None:
    switch = _dispatch([(0, "a"), (1, "b")])
    _set_operand(switch, 2, ConstantInt(type=IntegerType(8), value=256))
    with pytest.raises(ValueError, match="Duplicate"):
        plan_switch(switch, POLICY, layout=DataLayout())
    with pytest.raises(ValueError, match="range"):
        plan_switch(
            _dispatch([]),
            POLICY,
            facts=SwitchFacts(lower_bound=3, upper_bound=2),
            layout=DataLayout(),
        )
    with pytest.raises(ValueError, match="weight"):
        plan_switch(
            _dispatch([]),
            POLICY,
            facts=SwitchFacts(default_weight=float("nan")),
            layout=DataLayout(),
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
            layout=DataLayout(),
        )


def test_signed_and_unsigned_weight_spellings_agree() -> None:
    switch = _dispatch([(-1, "case")])
    assert plan_switch(
        switch, POLICY, facts=SwitchFacts(case_weights={-1: 2.0}), layout=DataLayout()
    ) == (
        plan_switch(
            switch,
            POLICY,
            facts=SwitchFacts(case_weights={255: 2.0}),
            layout=DataLayout(),
        )
    )


@pytest.mark.parametrize(
    ("cases", "chained"),
    [
        # Two clusters, as siod's tag switches: no ordered comparison.
        ("i16 3, label %a i16 1, label %b", True),
        # A run and two values: three clusters.
        (
            "i16 3, label %a i16 4, label %a i16 5, label %a i16 9, label %b "
            "i16 21, label %b",
            True,
        ),
        # Four clusters may split.
        ("i16 1, label %a i16 3, label %b i16 5, label %a i16 7, label %b", False),
    ],
)
def test_up_to_three_clusters_are_compared_in_turn(cases: str, chained: bool) -> None:
    switch = _parse(f"""
        define i32 @test(i16 %x) {{
        entry:
          switch i16 %x, label %default [ {cases} ]
        a: ret i32 1
        b: ret i32 2
        default: ret i32 3
        }}
    """)
    plan = _check(switch, replace(POLICY, allow_bit_tests=False))
    ordered = [
        node
        for node in _nodes(plan.root)
        if isinstance(node, If) and isinstance(node.test, LessThan)
    ]
    assert not ordered if chained else True
