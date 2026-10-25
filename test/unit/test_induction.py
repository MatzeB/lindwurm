from __future__ import annotations

from io import StringIO

from llvm_ir.function import Function
from llvm_ir.module import Module
from llvm_ir.values import User, Value
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from llvm_transform.induction import count_down_to_exits, rotate_induction_updates


def _module(source: str) -> Module:
    module = parse(StringIO(source))
    assert module is not None
    return module


def _function(module: Module) -> Function:
    function = module.symbols["f"]
    assert isinstance(function, Function)
    return function


def _print(module: Module) -> str:
    stream = StringIO()
    print_module(print_context(stream, module), module)
    return stream.getvalue()


def _check_uses(function: Function) -> None:
    for block in function:
        for instruction in block:
            assert isinstance(instruction, User)
            for index, operand in enumerate(instruction.operands):
                assert isinstance(operand, Value)
                matches = [
                    use
                    for use in operand.uses
                    if use.user is instruction and use.index == index
                ]
                assert len(matches) == 1
            for use in instruction.uses:
                assert use.user.operands[use.index] is instruction


# The loop of fib2's fib(): the exit test reads the counter before the update.
FIB = """
declare i64 @g(i64)

define i64 @f(i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ %n, %entry ], [ %i.next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %loop ]
  %arg = add i64 %i, -2
  %r = call i64 @g(i64 %arg)
  %i.next = add i64 %i, -1
  %sum.next = add i64 %r, %sum
  %done = icmp ult i64 %i, 3
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %sum.next
}
"""


def test_update_moves_to_the_top_of_the_loop() -> None:
    module = _module(FIB)
    function = _function(module)
    assert rotate_induction_updates(function)
    _check_uses(function)
    text = _print(module)
    # The phi carries i + 1 now; the recomputed counter feeds every former
    # user of %i and the back edge, and the old update is gone.
    assert "%iv.prep.1 = add i64 %n, 1" in text
    assert "%i = phi i64 [%iv.prep.1, %entry], [%iv.prep.0, %loop]" in text
    assert "%iv.prep.0 = add i64 %i, -1" in text
    assert "%arg = add i64 %iv.prep.0, -2" in text
    assert "%done = icmp ult i64 %iv.prep.0, 3" in text
    assert "%i.next" not in text
    loop = function.basic_blocks[1]
    names = [instruction.name for instruction in loop]
    assert names[:3] == ["i", "sum", "iv.prep.0"]


def test_rotation_is_idempotent() -> None:
    module = _module(FIB)
    function = _function(module)
    assert rotate_induction_updates(function)
    text = _print(module)
    assert not rotate_induction_updates(function)
    assert _print(module) == text


def test_constant_start_folds() -> None:
    module = _module("""
declare void @g(i32)

define void @f() {
entry:
  br label %loop

loop:
  %i = phi i32 [ 10, %entry ], [ %i.next, %loop ]
  call void @g(i32 %i)
  %i.next = sub i32 %i, 3
  %done = icmp slt i32 %i, 1
  br i1 %done, label %exit, label %loop

exit:
  ret void
}
""")
    function = _function(module)
    assert rotate_induction_updates(function)
    _check_uses(function)
    text = _print(module)
    assert "%i = phi i32 [13, %entry], [%iv.prep.0, %loop]" in text
    assert "%iv.prep.0 = add i32 %i, -3" in text
    assert "call void @g(i32 %iv.prep.0)" in text


def test_constant_start_wraps_at_the_counter_width() -> None:
    module = _module("""
define i8 @f(i8 %n) {
entry:
  br label %loop

loop:
  %i = phi i8 [ -128, %entry ], [ %i.next, %loop ]
  %i.next = add i8 %i, 1
  %done = icmp eq i8 %i, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i8 %i
}
""")
    function = _function(module)
    assert rotate_induction_updates(function)
    text = _print(module)
    # -128 - 1 wraps to 127 in i8; the counter used after the loop is the
    # recomputed one, which dominates the exit.
    assert "%i = phi i8 [127, %entry], [%iv.prep.0, %loop]" in text
    assert "ret i8 %iv.prep.0" in text


def test_test_of_the_updated_counter_is_left_alone() -> None:
    source = """
declare void @g(i64)

define void @f(i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  call void @g(i64 %i)
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}
"""
    module = _module(source)
    before = _print(module)
    assert not rotate_induction_updates(_function(module))
    assert _print(module) == before


def test_counter_not_read_at_the_exit_is_left_alone() -> None:
    module = _module("""
declare void @g(i64)

define void @f(i64 %n, i1 %c) {
entry:
  br label %loop

loop:
  %i = phi i64 [ %n, %entry ], [ %i.next, %loop ]
  call void @g(i64 %i)
  %i.next = add i64 %i, 1
  br i1 %c, label %exit, label %loop

exit:
  ret void
}
""")
    before = _print(module)
    assert not rotate_induction_updates(_function(module))
    assert _print(module) == before


def test_start_value_of_each_entering_block() -> None:
    module = _module("""
declare void @g(i64)

define void @f(i64 %a, i64 %b, i1 %c) {
entry:
  br i1 %c, label %left, label %right

left:
  br label %loop

right:
  br label %loop

loop:
  %i = phi i64 [ %a, %left ], [ %b, %right ], [ %i.next, %loop ]
  call void @g(i64 %i)
  %i.next = add i64 %i, 2
  %done = icmp ugt i64 %i, 100
  br i1 %done, label %exit, label %loop

exit:
  ret void
}
""")
    function = _function(module)
    assert rotate_induction_updates(function)
    _check_uses(function)
    text = _print(module)
    assert "%iv.prep.1 = add i64 %a, -2" in text
    assert "%iv.prep.2 = add i64 %b, -2" in text
    assert (
        "%i = phi i64 [%iv.prep.1, %left], [%iv.prep.2, %right], "
        "[%iv.prep.0, %loop]" in text
    )


# queens' inner loop, reduced: the exit test is `i == n`, and the loop also
# computes n - i, at 32 bits from the value n extends.
COUNT = """
declare void @g(i64, i32)

define void @f(i32 %n32) {
entry:
  %n = zext i32 %n32 to i64
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %done = icmp eq i64 %i, %n
  %i32 = trunc i64 %i to i32
  %left = sub nsw i32 %n32, %i32
  call void @g(i64 %i, i32 %left)
  %i.next = add nuw nsw i64 %i, 1
  br i1 %done, label %exit, label %loop

exit:
  ret void
}
"""


def test_exit_test_counts_down_to_zero() -> None:
    module = _module(COUNT)
    function = _function(module)
    assert count_down_to_exits(function)
    _check_uses(function)
    text = _print(module)
    # A counter from n + 1 down: at the top it is n - i, which the exit test
    # compares with zero and the loop uses instead of its own n - i.
    assert "%iv.prep.2 = add i64 %n, 1" in text
    assert "%iv.prep.0 = phi i64 [%iv.prep.2, %entry], [%iv.prep.1, %loop]" in text
    assert "%iv.prep.1 = add i64 %iv.prep.0, -1" in text
    assert "%done = icmp eq i64 %iv.prep.1, 0" in text
    assert "%iv.prep.3 = trunc i64 %iv.prep.1 to i32" in text
    assert "call void @g(i64 %i, i32 %iv.prep.3)" in text
    assert "%left" not in text and "%i32" not in text
    assert not count_down_to_exits(function)


def test_count_down_needs_a_difference_to_replace() -> None:
    module = _module(
        COUNT.replace("  %left = sub nsw i32 %n32, %i32\n", "").replace(
            "i32 %left)", "i32 %n32)"
        )
    )
    before = _print(module)
    assert not count_down_to_exits(_function(module))
    assert _print(module) == before


def test_count_down_from_a_variable_start() -> None:
    module = _module(
        COUNT.replace(
            "define void @f(i32 %n32)", "define void @f(i32 %n32, i64 %s)"
        ).replace("[ 0, %entry ]", "[ %s, %entry ]")
    )
    function = _function(module)
    assert count_down_to_exits(function)
    _check_uses(function)
    text = _print(module)
    assert "%iv.prep.2 = sub i64 %n, %s" in text
    assert "%iv.prep.3 = add i64 %iv.prep.2, 1" in text
