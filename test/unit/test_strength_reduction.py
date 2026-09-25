from __future__ import annotations

from io import StringIO

from isel.preparation import lower_geps
from isel.strength_reduction import collect_uses
from llvm_analysis.loops import function_loops
from llvm_analysis.recurrence import Recurrences, format_expression
from llvm_ir.constants import ConstantInt
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.types import IntegerType
from llvm_ir.values import Value
from llvm_parse.parser import parse


def _name(value: Value) -> str:
    if isinstance(value, ConstantInt):
        return str(value.value)
    return f"%{value.name}"


def _uses(source: str) -> list[str]:
    """The counter uses of `f`'s only innermost loop, one line each."""
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    lower_geps(function, DataLayout())
    (loop,) = [loop for loop in function_loops(function) if loop.innermost]
    recurrences = Recurrences(loop.header, loop.blocks)
    lines = []
    for use in collect_uses(recurrences):
        user = use.user.name or type(use.user).__name__
        text = (
            f"{use.kind.name} {user}{list(use.indices)} %{use.operand.name}"
            f" in {use.block.name}: {format_expression(use.expression, _name)}"
        )
        if use.access_type is not None:
            assert isinstance(use.access_type, IntegerType)
            text += f" access i{use.access_type.bits}"
        lines.append(text)
    return lines


def test_kinds() -> None:
    source = """
declare void @g(i64)

define i64 @f(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %a = getelementptr i32, ptr %p, i64 %i
  %x = load i32, ptr %a
  %b = getelementptr i64, ptr %p, i64 %i
  store i64 %i, ptr %b
  %sq = mul i64 %i, %i
  call void @g(i64 %sq)
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %i.next
}
"""
    assert _uses(source) == [
        "BASIC Store[0] %i in loop: {0,+,1}",
        "BASIC sq[0, 1] %i in loop: {0,+,1}",
        "ICMP_ZERO stop[0] %i.next in loop: {%n + -1,+,-1}",
        "BASIC Return[0] %i.next in exit: {1,+,1}",
        "ADDRESS x[0] %a in loop: {%p,+,4} access i32",
        "ADDRESS Store[1] %b in loop: {%p,+,8} access i64",
    ]


def test_phis_and_compares() -> None:
    source = """
define i64 @f(i64 %n, i64 %m) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %j = phi i64 [ 5, %entry ], [ %j.next, %latch ]
  %prev = phi i64 [ 0, %entry ], [ %i, %latch ]
  %lt = icmp ult i64 %i, %n
  br i1 %lt, label %then, label %latch
then:
  br label %latch
latch:
  %v = phi i64 [ %i, %then ], [ %m, %loop ]
  %both = icmp eq i64 %i, %j
  %i.next = add i64 %i, 1
  %j.next = add i64 %j, 2
  br i1 %both, label %exit, label %loop
exit:
  %r = add i64 %v, %prev
  ret i64 %r
}
"""
    assert _uses(source) == [
        "BASIC prev[2] %i in latch: {0,+,1}",
        "BASIC lt[0] %i in loop: {0,+,1}",
        "BASIC v[0] %i in then: {0,+,1}",
        "BASIC both[0] %i in latch: {0,+,1}",
        "BASIC both[1] %j in latch: {5,+,2}",
    ]


def test_pointer_compares() -> None:
    source = """
define void @f(ptr %p, ptr %q, ptr %end) {
entry:
  br label %loop
loop:
  %a = phi ptr [ %p, %entry ], [ %a.next, %loop ]
  %b = phi ptr [ %q, %entry ], [ %b.next, %loop ]
  %a.next = getelementptr i8, ptr %a, i64 4
  %b.next = getelementptr i8, ptr %b, i64 4
  %same = icmp eq ptr %a.next, %end
  %other = icmp ne ptr %b, %q
  %both = and i1 %same, %other
  br i1 %both, label %exit, label %loop
exit:
  ret void
}
"""
    assert _uses(source) == [
        # %b and %q have the same base %q ...
        "ICMP_ZERO other[0] %b in loop: {0,+,-4}",
        # ... %a.next and %end do not.
        "BASIC same[0] %a.next in loop: {%p + 4,+,4}",
    ]
