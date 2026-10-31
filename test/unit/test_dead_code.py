"""mir/dead_code.py removes what nothing with an effect needs, cycles included."""

from __future__ import annotations

from io import StringIO

from isel import generic_ops as ops
from isel.llvm2mir import llvm2mir
from isel.unread_loads import unordered_load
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


def test_unread_unordered_loads_go_and_hand_on_their_state() -> None:
    function = _function("""
        define i32 @f(ptr %p, ptr %q) {
          %a = load i32, ptr %p
          store i32 1, ptr %q
          %b = load i32, ptr %p
          %c = load i32, ptr %q
          %v = load volatile i32, ptr %p
          %w = load atomic i32, ptr %p seq_cst, align 4
          store i32 2, ptr %q
          ret i32 %c
        }
    """)
    assert _count(function, ops.I_Load) == 5
    assert remove_dead_code(function, unordered=unordered_load)
    # %a and %b go; what read the state they made reads theirs instead.
    # %c is read, the volatile and the atomic load order memory.
    loads = [op for block in function for op in block if op.name is ops.I_Load]
    assert [unordered_load(load) for load in loads] == [True, False, False]
    assert loads[1].props(ops.MemoryAccessProperties).volatile
    assert loads[2].props(ops.MemoryAccessProperties).ordering is not None
    first_store = next(op for op in function.entry() if op.name is ops.I_Store)
    assert first_store.operands[-1].value is function.entry().arguments[0]
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
    assert not remove_dead_code(function, unordered=unordered_load)
