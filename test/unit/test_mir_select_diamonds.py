"""Conditional computations preserve unscheduled SSA, state, and CFG edges."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO

import pytest

from ir.ir import Operation, Value
from ir.mutate import remove_operands
from isel import generic_ops as ops
from isel.generic_ext_ops import I_JumpTable
from isel.llvm2mir import llvm2mir
from isel.lower_selects import SelectLoweringPolicy, lower_selects
from llvm_parse.parser import parse
from mir.jump_table import MIJumpTable, block_jump_table, set_block_jump_table
from mir.mifunction import MIFunction, has_no_edge_hoist
from mir.mioperation import MIOperationProperties
from mir.mistate import StateType
from mir.verify import MIVerifyContext, check_function


def _always(
    _select: Operation, _true: tuple[Operation, ...], _false: tuple[Operation, ...]
) -> bool:
    return True


POLICY = SelectLoweringPolicy(_always)


def _function(text: str) -> MIFunction:
    module = parse(StringIO(text))
    assert module is not None
    return llvm2mir(module.functions[-1])


def _check(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors


def _state_dependencies(value: Value) -> set[Value]:
    seen: set[Value] = set()
    pending = [value]
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        if isinstance(value.owner, Operation):
            pending.extend(
                o.value
                for o in value.owner.operands
                if isinstance(o.value.type, StateType)
            )
    return seen


@pytest.mark.parametrize("reverse", [False, True])
def test_split_follows_dependencies_and_preserves_parallel_loads(reverse: bool) -> None:
    function = _function("""
        define float @f(i1 %c, ptr %p, ptr %q, float %x) {
          %a = load float, ptr %p
          %b = load float, ptr %q
          %yes = fdiv float %a, %x
          %no = fadd float %b, %x
          %result = select i1 %c, float %yes, float %no
          store float %result, ptr %p
          ret float %result
        }
    """)
    entry = function.entry()
    old_edges = tuple(entry.outs)
    loads = [op for op in entry if op.name is ops.I_Load]
    store = next(op for op in entry if op.name is ops.I_Store)
    select = next(op for op in entry if op.name is ops.I_Select)
    arms = [select.operands[i].value for i in (1, 2)]
    if reverse:
        entry.operations[:-1] = reversed(entry.operations[:-1])
    _check(function)
    assert lower_selects(function, POLICY)
    _check(function)
    merge = store.block
    assert merge is not entry
    assert tuple(merge.outs) == old_edges
    assert all(edge.source is merge for edge in old_edges)
    assert all(op.block is entry for op in loads)
    assert store.operands[0].value is merge.arguments[1]
    assert store.operands[-1].value is merge.arguments[0]
    assert [edge.operands[1].value for edge in merge.ins] == arms
    assert all(has_no_edge_hoist(edge.source) for edge in merge.ins)
    condition = entry.terminator().operands[0].value
    assert (
        isinstance(condition.owner, Operation) and condition.owner.name is ops.I_Freeze
    )
    state = entry.outs[0].operands[0].value
    assert {load.results[-1] for load in loads} <= _state_dependencies(state)
    assert all(edge.operands[0].value is state for edge in entry.outs)
    assert not lower_selects(function, POLICY)


def test_shared_arm_dependency_stays_unconditional_and_budget_is_persistent() -> None:
    function = _function("""
        define float @f(i1 %c, float %x, float %y) {
          %shared = fadd float %x, %y
          %a = fdiv float %shared, %y
          %b = fmul float %shared, %x
          %result = select i1 %c, float %a, float %b
          %other = fdiv float %result, %y
          %second = select i1 %c, float %other, float %result
          ret float %second
        }
    """)
    entry = function.entry()
    shared = next(op for op in entry if op.name is ops.I_FAdd)
    policy = replace(POLICY, max_diamonds=1)
    assert lower_selects(function, policy)
    assert shared.block is entry
    assert sum(op.name is ops.I_Select for block in function for op in block) == 1
    assert not lower_selects(function, policy)
    assert lower_selects(function, POLICY)
    _check(function)


def test_repeated_backedges_and_state_are_transferred_to_merge() -> None:
    function = _function("""
        define float @f(i1 %c, i1 %next, i1 %leave, float %x, float %y) {
        entry: br label %loop
        loop:
          %acc = phi float [%x, %entry], [%result, %body], [%result, %body]
          br i1 %leave, label %done, label %body
        body:
          %add = fadd float %acc, %y
          %result = select i1 %c, float %add, float %acc
          br i1 %next, label %loop, label %loop
        done:
          ret float %acc
        }
    """)
    loop = function.blocks[1]
    body = function.blocks[2]
    edges = tuple(body.outs)
    assert lower_selects(function, POLICY)
    _check(function)
    merge = edges[0].source
    assert merge is not body
    assert tuple(merge.outs) == edges
    assert all(
        edge.dest is loop and edge.operands[1].value is merge.arguments[1]
        for edge in edges
    )


@pytest.mark.parametrize("condition", ["undef", "poison", "true"])
def test_constant_conditions_stay_branchless(condition: str) -> None:
    function = _function(f"""
        define float @f(float %x, float %y) {{
          %a = fdiv float %x, %y
          %result = select i1 {condition}, float %a, float %x
          ret float %result
        }}
    """)
    assert not lower_selects(function, POLICY)
    _check(function)


def test_split_moves_jump_table_with_its_dispatch_edges() -> None:
    function = _function("""
        define float @f(i1 %c, i64 %key, float %x, float %y) {
          %divide = fdiv float %x, %y
          %result = select i1 %c, float %divide, float %x
          switch i64 %key, label %a [i64 1, label %b]
        a: ret float %result
        b: ret float %result
        }
    """)
    entry = function.entry()
    dispatch = entry.terminator()
    dispatch.name = I_JumpTable
    dispatch.properties = MIOperationProperties()
    remove_operands(dispatch, 1, len(dispatch.operands) - 1)
    table = MIJumpTable((0, 1))
    set_block_jump_table(entry, table)
    edges = tuple(entry.outs)
    _check(function)
    assert lower_selects(function, POLICY)
    _check(function)
    assert block_jump_table(entry) is None
    assert block_jump_table(dispatch.block) is table
    assert tuple(dispatch.block.outs) == edges
