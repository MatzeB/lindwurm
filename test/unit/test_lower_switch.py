"""Switch plans become the real generic CFG before ABI and legalization."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO

import pytest

from ir.ir import Block
from isel import generic_ops as ops
from isel import matchers as g
from isel.llvm2mir import llvm2mir
from isel.lower_switch import lower_switches
from isel.mir_bounds import unsigned_upper_bound
from isel.rewrite import as_value
from llvm_ir.constants import ConstantInt
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.jump_table import block_jump_table
from mir.mifunction import MIFunction, get_value_name
from mir.mistate import type_state
from mir.verify import MIVerifyContext, check_function
from x86.isel.lower_switch import POLICY, lower_x86_switches
from x86.policy import x86_policy


def _verify(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors
    for block in function:
        for edge in block.outs:
            assert edge in edge.dest.ins
            assert len(edge.operands) == len(edge.dest.arguments)
            assert edge.operands[0].value.type is type_state
    assert all(op.name is not ops.I_Switch for block in function for op in block)


def _reachable(function: MIFunction) -> set[Block]:
    seen: set[Block] = set()
    pending = [function.entry()]
    while pending:
        block = pending.pop()
        if block in seen:
            continue
        seen.add(block)
        pending.extend(edge.dest for edge in block.outs)
    return seen


@pytest.mark.parametrize("shared", [False, True])
def test_computed_results_remove_only_unreachable_case_blocks(shared: bool) -> None:
    entry = "br i1 %take, label %a, label %dispatch" if shared else "br label %dispatch"
    module = parse(
        StringIO(f"""
        define i32 @f(i8 %x, i1 %take, ptr %p) {{
        entry: {entry}
        dispatch:
            store volatile i32 42, ptr %p
            switch i8 %x, label %default [
                i8 0, label %a i8 1, label %b
                i8 2, label %c i8 3, label %d
            ]
        a: br label %join
        b: br label %join
        c: br label %join
        d: br label %join
        default: br label %join
        join:
            %v = phi i32 [7, %a], [12, %b], [17, %c], [22, %d], [99, %default]
            ret i32 %v
        }}
    """)
    )
    assert module is not None
    source = module.functions[0]
    function = llvm2mir(source)
    original = tuple(tuple(block.instructions) for block in source.basic_blocks)
    dispatch = next(block for block in function if get_value_name(block) == "dispatch")
    state = dispatch.outs[0].operands[0].value
    policy = x86_policy(source)
    assert lower_x86_switches(function, module.get_data_layout(), policy)
    assert not lower_x86_switches(function, module.get_data_layout(), policy)
    _verify(function)
    assert _reachable(function) == set(function.blocks)
    blocks = {get_value_name(block): block for block in function}
    assert ("a" in blocks) is shared
    assert not {"b", "c", "d"} & blocks.keys()
    assert all(edge.operands[0].value is state for edge in dispatch.outs)
    join = blocks["join"]
    assert any(
        (get_value_name(edge.source) or "").startswith("switch") for edge in join.ins
    )
    if shared:
        assert any(edge.source is blocks["a"] for edge in join.ins)
    assert tuple(tuple(block.instructions) for block in source.basic_blocks) == original


@pytest.mark.parametrize("tables", [False, True])
def test_dispatch_operations_have_real_successors(tables: bool) -> None:
    arms = " ".join(f"i8 {i}, label %case{i % 4}" for i in range(8))
    targets = "\n".join(f"case{i}: ret i32 {i}" for i in range(4))
    module = parse(
        StringIO(f"""
        define i32 @f(i8 %x) {{
            switch i8 %x, label %default [ {arms} ]
        {targets}
        default: ret i32 99
        }}
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    policy = replace(
        POLICY,
        allow_constant_results=False,
        allow_jump_tables=tables,
        allow_bit_tests=not tables,
        max_bit_test_destinations=4,
    )
    assert lower_switches(function, module.get_data_layout(), policy)
    _verify(function)
    operations = [op for block in function for op in block]
    if tables:
        dispatches = [op for op in operations if op.name is ops.I_JumpTable]
        assert len(dispatches) == 1
        dispatch = dispatches[0].block
        table = block_jump_table(dispatch)
        assert table is not None
        assert len(table.entries) == 8
        assert len(dispatch.outs) == 4
        assert set(table.entries) == set(range(4))
        assert g.value_type(dispatches[0].operands[0].value) == IntegerType(64)
    else:
        assert any(op.name is ops.I_BitTest for op in operations)
        assert not any(op.name is ops.I_JumpTable for op in operations)


def test_multiple_switches_keep_closed_loops_and_drop_dead_cycles() -> None:
    module = parse(
        StringIO("""
        define void @f(i8 %x, ptr %p) {
        entry:
            switch i8 %x, label %loop [i8 1, label %other]
        loop:
            %y = load volatile i8, ptr %p
            switch i8 %y, label %loop [i8 0, label %other]
        other:
            store volatile i8 1, ptr %p
            br label %loop
        dead:
            br label %dead
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    assert lower_x86_switches(
        function, module.get_data_layout(), x86_policy(module.functions[0])
    )
    _verify(function)
    assert "dead" not in {get_value_name(block) for block in function}
    assert _reachable(function) == set(function.blocks) - {function.exit()}
    assert any(op.name is ops.I_Load for block in function for op in block)
    assert any(op.name is ops.I_Store for block in function for op in block)


@pytest.mark.parametrize("selector,expected", [(0, 20), (1, 30), (99, 10)])
def test_repeated_destinations_preserve_each_edges_arguments(
    selector: int, expected: int
) -> None:
    module = parse(
        StringIO("""
        define i32 @f(i32 %selector) {
        entry:
          switch i32 %selector, label %join [i32 0, label %join i32 1, label %join]
        join:
          %v = phi i32 [10, %entry], [10, %entry], [10, %entry]
          ret i32 %v
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    entry = function.entry()
    join = entry.outs[0].dest
    # Rewrites may give repeated edges different arguments even though LLVM
    # requires equal phi inputs for a repeated predecessor.
    for edge, value in zip(entry.outs, (10, 20, 30), strict=True):
        edge.operands[1].set(as_value(entry, ConstantInt(IntegerType(32), value)))
    assert unsigned_upper_bound(join.arguments[1]) == 30
    entry.terminator().operands[0].set(
        as_value(entry, ConstantInt(IntegerType(32), selector))
    )
    policy = replace(POLICY, allow_constant_results=False)
    assert lower_switches(function, module.get_data_layout(), policy)
    _verify(function)
    (edge,) = entry.outs
    assert edge.dest is join
    assert g.int_constant(edge.operands[1].value) == expected
