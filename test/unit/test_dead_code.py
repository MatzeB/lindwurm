"""mir/dead_code.py removes what nothing with an effect needs, cycles included."""

from __future__ import annotations

from io import StringIO

from isel import generic_ops as ops
from isel.llvm2mir import llvm2mir
from llvm_parse.parser import parse
from mir.dead_code import remove_dead_code
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function


def _function(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    return llvm2mir(module.functions[-1])


def _count(function: MIFunction, name: object) -> int:
    return sum(1 for block in function for op in block if op.name is name)


def test_dead_loop_cycle_goes_and_loads_stay() -> None:
    function = _function("""
        define i32 @f(ptr %p, i32 %n) {
        entry:
          br label %loop
        loop:
          %i = phi i32 [ 0, %entry ], [ %i1, %loop ]
          %dead = phi i32 [ 7, %entry ], [ %dead1, %loop ]
          %dead1 = add i32 %dead, 3
          %v = load volatile i32, ptr %p
          %unused = load i32, ptr %p
          %i1 = add i32 %i, 1
          %c = icmp slt i32 %i1, %n
          br i1 %c, label %loop, label %exit
        exit:
          ret i32 %i1
        }
    """)
    loop = function.blocks[1]
    arguments = len(loop.arguments)
    assert _count(function, ops.I_Add) == 2
    assert remove_dead_code(function)
    # The phi that only feeds itself goes with its update; the counter stays.
    assert len(loop.arguments) == arguments - 1
    assert _count(function, ops.I_Add) == 1
    # Loads order against memory, whether or not their value is read.
    assert _count(function, ops.I_Load) == 2
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
    assert not remove_dead_code(function)
