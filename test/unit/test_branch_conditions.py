"""Branch splitting can consume shared comparisons from dominating blocks."""

from __future__ import annotations

from io import StringIO

import pytest

from isel import generic_ops as ops
from isel.branch_conditions import BranchSplitPolicy, split_branch_conditions
from isel.llvm2mir import llvm2mir
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from x86.isel.branch_conditions import BRANCH_SPLIT_POLICY, latency


def _function(condition: str, extra_use: str = "") -> MIFunction:
    module = parse(
        StringIO(f"""
        define i32 @f(i32 %x, i32 %y, ptr %p, i1 %gate) {{
        entry:
          %first = icmp ne i32 %x, 0
          br i1 %gate, label %test, label %out
        test:
          %loaded = load i32, ptr %p
          %second = icmp ne i32 %loaded, %y
          {condition}
          {extra_use}
          br i1 %condition, label %yes, label %no
        yes:
          ret i32 1
        no:
          ret i32 0
        out:
          %result = zext i1 %first to i32
          ret i32 %result
        }}
    """)
    )
    assert module is not None
    return llvm2mir(module.functions[0])


def _verify(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors


@pytest.mark.parametrize(
    "condition",
    [
        "%condition = or i1 %first, %second",
        "%condition = and i1 %first, %second",
        "%condition = select i1 %first, i1 true, i1 %second",
        "%condition = select i1 %first, i1 %second, i1 false",
    ],
)
def test_external_shared_comparison_and_load_cost(condition: str) -> None:
    function = _function(condition)
    before = len(function.blocks)
    assert split_branch_conditions(function, BRANCH_SPLIT_POLICY)
    assert len(function.blocks) == before + 1
    # A state edge is not an independent data user of the RHS load; its
    # latency exceeds the budget even though the comparisons themselves fit.
    assert sum(op.name is ops.I_Load for block in function for op in block) == 1
    _verify(function)


def test_independently_used_load_does_not_charge_its_latency() -> None:
    function = _function(
        "%condition = or i1 %first, %second",
        "store i32 %loaded, ptr %p",
    )
    assert not split_branch_conditions(function, BRANCH_SPLIT_POLICY)
    _verify(function)


def test_shared_root_keeps_materialized_boolean() -> None:
    function = _function(
        "%condition = or i1 %first, %second",
        "%extended = zext i1 %condition to i32\nstore i32 %extended, ptr %p",
    )
    assert not split_branch_conditions(function, BRANCH_SPLIT_POLICY)
    _verify(function)


def test_three_leaves_preserve_shared_subtree() -> None:
    function = _function("""
        %third = icmp eq i32 %x, %y
        %pair = or i1 %first, %second
        %condition = or i1 %pair, %third
    """)
    before = len(function.blocks)
    assert split_branch_conditions(function, BranchSplitPolicy(latency, base_cost=-1))
    assert len(function.blocks) == before + 2
    _verify(function)

    shared = _function("""
        %third = icmp eq i32 %x, %y
        %pair = or i1 %first, %second
        %extended = zext i1 %pair to i32
        store i32 %extended, ptr %p
        %condition = or i1 %pair, %third
    """)
    before = len(shared.blocks)
    assert split_branch_conditions(shared, BranchSplitPolicy(latency, base_cost=-1))
    assert len(shared.blocks) == before + 1
    assert any(op.name is ops.I_Or for block in shared for op in block)
    _verify(shared)


def test_function_argument_is_available_in_a_later_block() -> None:
    function = _function("%condition = or i1 %gate, %second")
    assert split_branch_conditions(function, BRANCH_SPLIT_POLICY)
    _verify(function)
