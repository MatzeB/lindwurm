"""LLVM transfer gives endless loops never-taken exits before returning MIR."""

from __future__ import annotations

from io import StringIO

import pytest

from graph.dfs import postorder
from ir.ir import Block, predecessor_blocks, successor_blocks
from isel import generic_ops as ops
from isel.llvm2mir import llvm2mir
from llvm_parse.parser import parse
from mir.infinite_loops import LOOP_INFINITE, NEVER_PROBABILITY
from mir.mifunction import MIFunction, get_value_name, successor_probabilities
from mir.mistate import type_state
from mir.verify import MIVerifyContext, check_function


def _transfer(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    (source_function,) = (
        function for function in module.functions if function.basic_blocks
    )
    function = llvm2mir(source_function)
    # Normalization is part of transfer even without a driver or MIR module.
    assert function.module is None
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
    _check_reachable_blocks_reach_an_end(function)
    return function


def _check_reachable_blocks_reach_an_end(function: MIFunction) -> None:
    pending = [block for block in function if not block.outs]
    ending = set(pending)
    while pending:
        for predecessor in predecessor_blocks(pending.pop()):
            if predecessor not in ending:
                ending.add(predecessor)
                pending.append(predecessor)
    assert all(
        block in ending for block in postorder((function.entry(),), successor_blocks)
    )


def _loop_blocks(function: MIFunction) -> list[Block]:
    return [
        block
        for block in function
        if block.operations and block.terminator().name is LOOP_INFINITE
    ]


def test_transfer_preserves_loop_values_and_state_on_the_synthetic_exit() -> None:
    function = _transfer("""
        declare i64 @step(i64)
        define void @forever(i64 %a) {
        entry:
          br label %loop
        loop:
          %x = phi i64 [ %a, %entry ], [ %y, %loop ]
          %y = call i64 @step(i64 %x)
          br label %loop
        }
    """)
    (loop,) = _loop_blocks(function)
    assert get_value_name(loop) == "loop"
    call = next(operation for operation in loop if operation.name is ops.I_Call)
    taken, never = loop.outs
    assert taken.dest is loop
    assert taken.operands[0].value is call.results[-1]
    assert taken.operands[1].value is call.results[0]
    assert never.operands[0].value is call.results[-1]
    assert len(never.dest.arguments) == 1
    assert never.dest.arguments[0].type is type_state
    (unreachable,) = never.dest.operations
    assert unreachable.name is ops.I_Unreachable
    assert unreachable.operands[0].value is never.dest.arguments[0]
    assert successor_probabilities(loop) == (
        (1 << 31) - NEVER_PROBABILITY,
        NEVER_PROBABILITY,
    )


def test_transfer_splits_an_edge_of_a_conditional_only_loop() -> None:
    function = _transfer("""
        declare i64 @step(i64)
        define void @conditional_only(i64 %a) {
        entry:
          br label %head
        head:
          %x = phi i64 [ %a, %entry ], [ %y, %head ], [ %z, %other ]
          %y = call i64 @step(i64 %x)
          %c = icmp eq i64 %y, 0
          br i1 %c, label %head, label %other
        other:
          %v = phi i64 [ %y, %head ], [ %z, %other ]
          %z = call i64 @step(i64 %v)
          %d = icmp eq i64 %z, 1
          br i1 %d, label %head, label %other
        }
    """)
    (split,) = _loop_blocks(function)
    assert get_value_name(split) not in {"entry", "head", "other", "exit"}
    assert len(function.blocks) == 6
    for block in function:
        if get_value_name(block) in {"head", "other"}:
            assert block.terminator().name is ops.I_Br
            assert len(block.outs) == 2
    assert split.outs[1].dest.terminator().name is ops.I_Unreachable


def test_transfer_normalizes_each_of_two_endless_regions() -> None:
    function = _transfer("""
        define void @two_loops(i1 %choose) {
        entry:
          br i1 %choose, label %left, label %right
        left:
          br label %left
        right:
          br label %right
        }
    """)
    loops = _loop_blocks(function)
    assert {get_value_name(block) for block in loops} == {"left", "right"}
    assert loops[0].outs[1].dest is not loops[1].outs[1].dest


@pytest.mark.parametrize("ending", ["ret void", "unreachable"])
def test_transfer_keeps_loops_with_an_existing_way_out(ending: str) -> None:
    function = _transfer(f"""
        define void @escapable(i1 %leave) {{
        entry:
          br label %loop
        loop:
          br i1 %leave, label %done, label %loop
        done:
          {ending}
        }}
    """)
    assert not _loop_blocks(function)
    assert len(function.blocks) == 4
