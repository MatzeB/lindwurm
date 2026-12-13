from __future__ import annotations

from io import StringIO

import pytest

from isel.preparation import lower_geps
from llvm_analysis.loops import LoopBlocks, function_loops
from llvm_analysis.recurrence import (
    Expression,
    Extended,
    Guards,
    Linear,
    LoopRecurrences,
    MinMax,
    Product,
    Rec,
    Recurrences,
    Term,
    _Extension,
    _own_range,
    format_expression,
    format_linear,
)
from llvm_ir.basic_block import BasicBlock
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.values import Value
from llvm_parse.parser import parse


def _name(value: Value) -> str:
    if isinstance(value, ConstantInt):
        return str(value.value)
    return f"%{value.name}"


def _describe(source: str, loop: set[str], header: str = "loop") -> dict[str, str]:
    """Every named instruction of `f` in the loop made of `loop`, described."""
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    lower_geps(function)
    blocks = {block for block in function if block.name in loop}
    (head,) = [block for block in blocks if block.name == header]
    recurrences = Recurrences(head, blocks)
    result: dict[str, str] = {}
    for block in function:
        for instruction in block:
            if instruction.name:
                expression = recurrences.describe(instruction)
                result[instruction.name] = (
                    "-" if expression is None else format_expression(expression, _name)
                )
    return result


def test_counter_and_addresses() -> None:
    source = """
define void @f(ptr %p, i64 %n, i64 %m) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 3, %entry ], [ %i.next, %loop ]
  %twice = shl i64 %i, 1
  %scaled = mul i64 %i, 12
  %a = getelementptr i8, ptr %p, i64 %scaled
  %b = getelementptr i8, ptr %a, i64 %m
  %c = sub i64 %n, %twice
  %d = or disjoint i64 %twice, 1
  %sq = mul i64 %i, %i
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    assert _describe(source, {"loop"}) == {
        "i": "{3,+,1}",
        "twice": "{6,+,2}",
        "scaled": "{36,+,12}",
        "a": "{%p + 36,+,12}",
        "b": "{%p + %m + 36,+,12}",
        "c": "{%n + -6,+,-2}",
        "d": "{7,+,2}",
        "sq": "-",
        "i.next": "{4,+,1}",
        "stop": "-",
    }


def test_invariant_step_and_pointer_phi() -> None:
    source = """
define void @f(ptr %p, i64 %s, ptr %q) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %ptr = phi ptr [ %p, %entry ], [ %ptr.next, %loop ]
  %ptr.next = getelementptr i8, ptr %ptr, i64 %s
  %i.next = sub i64 %i, %s
  %stop = icmp eq ptr %ptr.next, %q
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop"})
    assert result["ptr"] == "{%p,+,%s}"
    assert result["ptr.next"] == "{%p + %s,+,%s}"
    assert result["i"] == "{0,+,-1 * %s}"


def test_counter_updated_in_two_steps_on_two_back_edges() -> None:
    source = """
define void @f(i32 %n, i1 %c) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.b, %left ], [ %i.b, %right ]
  %i.a = add i32 %i, 5
  %i.b = sub i32 %i.a, 2
  br i1 %c, label %left, label %right
left:
  br label %loop
right:
  %stop = icmp eq i32 %i.b, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop", "left", "right"})
    assert result["i"] == "{0,+,3}"
    assert result["i.b"] == "{3,+,3}"


def test_not_affine() -> None:
    source = """
define void @f(i64 %n, i1 %c) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %loop ]
  %x = phi i64 [ 1, %entry ], [ %y, %loop ]
  %y = phi i64 [ 2, %entry ], [ %x, %loop ]
  %sel = phi i64 [ 0, %entry ], [ %double, %loop ]
  %sum.next = add i64 %sum, %i
  %double = add i64 %sel, %sel
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop"})
    # A sum of the counter is quadratic, swapping phis are not recurrences,
    # and doubling is geometric.
    assert result["i"] == "{0,+,1}"
    assert result["sum"] == "-"
    assert result["x"] == "-"
    assert result["y"] == "-"
    assert result["sel"] == "-"
    assert result["double"] == "-"


def test_entry_values_must_agree() -> None:
    source = """
define void @f(i64 %a, i64 %b, i1 %c, i64 %n) {
entry:
  br i1 %c, label %one, label %two
one:
  br label %loop
two:
  br label %loop
loop:
  %i = phi i64 [ %a, %one ], [ %b, %two ], [ %i.next, %loop ]
  %j = phi i64 [ %a, %one ], [ %a, %two ], [ %j.next, %loop ]
  %i.next = add i64 %i, 1
  %j.next = add i64 %j, 1
  %stop = icmp eq i64 %j.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop"})
    assert result["i"] == "-"
    assert result["j"] == "{%a,+,1}"


def test_truncation_wraps() -> None:
    source = """
define void @f(i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 300, %entry ], [ %i.next, %loop ]
  %t = trunc i64 %i to i8
  %u = add i8 %t, 200
  %v = trunc i64 %n to i8
  %i.next = add i64 %i, 129
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop"})
    assert result["t"] == "{44,+,-127}"
    assert result["u"] == "{-12,+,-127}"
    assert result["v"] == "%n"


def test_extensions_need_no_wrap_flags() -> None:
    source = """
define void @f(i32 %s, i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ -5, %entry ], [ %i.next, %loop ]
  %k = phi i32 [ 7, %entry ], [ %k.next, %loop ]
  %w = phi i32 [ 0, %entry ], [ %w.next, %loop ]
  %u = phi i32 [ 100, %entry ], [ %u.next, %loop ]
  %i.sext = sext i32 %i to i64
  %i.zext = zext i32 %i to i64
  %k.sext = sext i32 %k to i64
  %w.sext = sext i32 %w to i64
  %u.zext = zext i32 %u to i64
  %off = add nsw i32 %i, 3
  %off.sext = sext i32 %off to i64
  %mul = mul nsw i32 %i, -4
  %mul.sext = sext i32 %mul to i64
  %shl = shl nsw i32 %i, 2
  %shl.sext = sext i32 %shl to i64
  %twice = sext i32 %i.sext.32 to i64
  %i.sext.32 = trunc i64 %i.sext to i32
  %i.next = add nsw i32 %i, 1
  %k.next = add nsw i32 %k, %s
  %w.next = add i32 %w, 1
  %u.next = sub nuw i32 %u, 3
  %stop = icmp eq i32 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop"})
    assert result["i.sext"] == "{-5,+,1}"
    # The update has no nuw: zext of a value that wraps is not affine.
    assert result["i.zext"] == "-"
    assert result["k.sext"] == "{7,+,(sext %s to i64)}"
    # No nsw on the update.
    assert result["w.sext"] == "-"
    assert result["u.zext"] == "{100,+,-3}"
    assert result["off.sext"] == "{-2,+,1}"
    assert result["mul.sext"] == "{20,+,-4}"
    assert result["shl.sext"] == "{-20,+,4}"
    # The truncation has no nsw flag, so it is not seen through.
    assert result["twice"] == "-"


def test_extension_of_invariants() -> None:
    source = """
define void @f(i32 %a, i32 %n) {
entry:
  %before = add i32 %a, -1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %before.sext = sext i32 %before to i64
  %sum = add i32 %a, 1
  %sum.sext = sext i32 %sum to i64
  %flagged = add nsw i32 %a, 1
  %flagged.sext = sext i32 %flagged to i64
  %a.zext = zext i32 %a to i64
  %a.zext.sext = sext i64 %a.zext to i128
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, 10
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop"})
    # Without nsw, `a + 1` may wrap before extending.
    assert result["sum"] == "%a + 1"
    assert result["sum.sext"] == "-"
    assert result["flagged.sext"] == "(sext %a to i64) + 1"
    assert result["a.zext"] == "(zext %a to i64)"
    assert result["a.zext.sext"] == "(zext %a to i128)"
    # Before the loop, as SCEV, the extension of the sum.
    assert result["before.sext"] == "(sext (%a + -1) to i64)"


def test_outer_loop_values_are_terms() -> None:
    source = """
define void @f(i64 %n) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j.next, %outer.latch ]
  br label %inner
inner:
  %i = phi i64 [ %j, %outer ], [ %i.next, %inner ]
  %x = add i64 %i, %j
  %i.next = add i64 %i, 2
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %outer.latch, label %inner
outer.latch:
  %j.next = add i64 %j, 1
  %done = icmp eq i64 %j.next, %n
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
"""
    inner = _describe(source, {"inner"}, "inner")
    assert inner["i"] == "{%j,+,2}"
    assert inner["x"] == "{2 * %j,+,2}"
    assert inner["j"] == "%j"
    outer = _describe(source, {"outer", "inner", "outer.latch"}, "outer")
    assert outer["j"] == "{0,+,1}"
    # The inner loop's counter is not a recurrence of the outer loop.
    assert outer["i"] == "-"


def test_pointer_bases() -> None:
    source = """
define void @f(ptr %p, ptr %q, i64 %n) {
entry:
  br label %loop
loop:
  %ptr = phi ptr [ %p, %entry ], [ %ptr.next, %loop ]
  %int = ptrtoint ptr %ptr to i64
  %qint = ptrtoint ptr %q to i64
  %distance = sub i64 %qint, %int
  %narrow = ptrtoint ptr %ptr to i32
  %twice = add i64 %int, %int
  %back = inttoptr i64 %int to ptr
  %ptr.next = getelementptr i8, ptr %ptr, i64 8
  %stop = icmp eq ptr %ptr.next, %q
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop"})
    assert result["ptr"] == "{%p,+,8}"
    assert result["int"] == "{%p,+,8}"
    assert result["distance"] == "{-1 * %p + %q,+,-8}"
    assert result["narrow"] == "{%p,+,8}"
    assert result["twice"] == "{2 * %p,+,16}"
    # An integer turned into a pointer has no base: SCEV does not look
    # through inttoptr either.
    assert result["back"] == "-"


def test_enclosing_recurrences_nest() -> None:
    source = """
define void @f(ptr %p, i64 %n) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j.next, %outer.latch ]
  %row = mul i64 %j, 80
  %rowp = getelementptr i8, ptr %p, i64 %row
  br label %inner
inner:
  %i = phi i64 [ 0, %outer ], [ %i.next, %inner ]
  %a = getelementptr i32, ptr %rowp, i64 %i
  %x = add i64 %i, %j
  %y = add i64 %row, 5
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %outer.latch, label %inner
outer.latch:
  %j.next = add i64 %j, 1
  %done = icmp eq i64 %j.next, %n
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
"""
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    lower_geps(function)
    manager = LoopRecurrences(function_loops(function))
    (inner,) = [block for block in function if block.name == "inner"]
    recurrences = manager.of(inner)
    values = {inst.name: inst for block in function for inst in block}

    def show(name: str) -> str:
        described = recurrences.describe(values[name])
        assert described is not None
        return format_expression(described, _name)

    # The outer counter is a recurrence of its loop, and what the inner loop
    # adds to it folds into its start, as SCEV has it.
    assert show("j") == "{0,+,1}<%outer>"
    assert show("row") == "{0,+,80}<%outer>"
    assert show("a") == "{%p + {0,+,80}<%outer>,+,4}"
    assert show("x") == "{{0,+,1}<%outer>,+,1}"
    assert show("y") == "{5,+,80}<%outer>"


def test_trip_count_extends_counters() -> None:
    # No nsw on the shift: the loop running 64 times keeps 128 * i and
    # 8192 * j below the sign bit, so their sign extensions distribute, as
    # SCEV proves with the maximum backedge-taken count.
    source = """
define void @f(ptr %p) {
entry:
  br label %outer
outer:
  %j = phi i32 [ 0, %entry ], [ %j.next, %outer.latch ]
  %row = shl i32 %j, 13
  br label %inner
inner:
  %i = phi i32 [ 0, %outer ], [ %i.next, %inner ]
  %col = shl i32 %i, 7
  %index = add nuw nsw i32 %col, %row
  %wide = sext i32 %index to i64
  %i.next = add nuw nsw i32 %i, 1
  %stop = icmp eq i32 %i.next, 64
  br i1 %stop, label %outer.latch, label %inner
outer.latch:
  %j.next = add nuw nsw i32 %j, 1
  %done = icmp eq i32 %j.next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
"""
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    manager = LoopRecurrences(function_loops(function))
    blocks = {block.name: block for block in function}
    assert manager.max_backedge_count(blocks["inner"]) == 63
    assert manager.max_backedge_count(blocks["outer"]) == 63
    values = {inst.name: inst for block in function for inst in block}
    described = manager.of(blocks["inner"]).describe(values["wide"])
    assert described is not None
    assert format_expression(described, _name) == "{{0,+,8192}<%outer>,+,128}"


def test_loop_guards_bound_values() -> None:
    # The vectorizer's minimum iteration check: past it, %n lies in
    # [8, 2^31], so the rounded-down bound keeps the counter below the sign
    # bit and its sign extension is its zero extension.
    source = """
define void @f(ptr %p, i32 %n) {
entry:
  %biased = add i32 %n, 2147483647
  %small = icmp ult i32 %biased, -2147483641
  br i1 %small, label %exit, label %vector
vector:
  %rounded = and i32 %n, -8
  br label %loop
loop:
  %i = phi i32 [ 0, %vector ], [ %i.next, %loop ]
  %wide = sext i32 %i to i64
  %i.next = add nuw i32 %i, 8
  %stop = icmp eq i32 %i.next, %rounded
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    manager = LoopRecurrences(function_loops(function))
    blocks = {block.name: block for block in function}
    values = {inst.name: inst for block in function for inst in block}
    assert manager.guards(blocks["loop"]) == {function.arguments[1]: (8, 1 << 31)}
    described = manager.of(blocks["loop"]).describe(values["wide"])
    assert described is not None
    assert format_expression(described, _name) == "{0,+,8}"


def test_loop_guards_narrow_phis() -> None:
    # A phi's inputs may say little, a guard on the phi more.
    source = """
define void @f(i32 %a, i32 %b, i1 %c) {
entry:
  br i1 %c, label %left, label %join
left:
  br label %join
join:
  %n = phi i32 [ %a, %left ], [ 1, %entry ]
  %big = icmp sgt i32 %n, 1
  br i1 %big, label %pre, label %exit
pre:
  %wide = zext i32 %n to i64
  br label %loop
loop:
  %i = phi i64 [ 1, %pre ], [ %i.next, %loop ]
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %wide
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    manager = LoopRecurrences(function_loops(function))
    loop = next(block for block in function if block.name == "loop")
    assert manager.max_backedge_count(loop) == (1 << 31) - 3


def test_guards_do_not_hold_for_earlier_iterations() -> None:
    # The guard bounds this iteration's %w; the phi %v took the %w of the
    # iteration before, which the guard says nothing about: %v = 2^30 + 1
    # makes %w = 2^31 + 2, which fails the guard, and the next %v = 2^31 + 2
    # makes %w = 4, which passes it.
    source = """
define void @f(i32 %n) {
entry:
  br label %outer
outer:
  %v = phi i32 [ 1, %entry ], [ %w, %outer.latch ]
  %w = shl i32 %v, 1
  %ok = icmp sgt i32 %w, 1
  br i1 %ok, label %pre, label %outer.latch
pre:
  %wide = zext i32 %v to i64
  br label %inner
inner:
  %i = phi i64 [ 0, %pre ], [ %i.next, %inner ]
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %wide
  br i1 %stop, label %outer.latch, label %inner
outer.latch:
  %again = icmp ult i32 %v, %n
  br i1 %again, label %outer, label %exit
exit:
  ret void
}
"""
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    manager = LoopRecurrences(function_loops(function))
    inner = next(block for block in function if block.name == "inner")
    values = {inst.name: inst for block in function for inst in block}
    v = manager.linear(32, 0, [(values["v"], 1)])
    known = manager.value_range(v, False, inner)
    assert known is None or known[1] >= (1 << 31) + 2


def test_products_of_invariants() -> None:
    source = """
define void @f(i64 %a, i64 %b) {
entry:
  %sum = add i64 %a, 1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %ab = mul i64 %a, %b
  %ia = mul i64 %i, %a
  %sb = mul i64 %sum, %b
  %twice = mul i64 %ab, 2
  %iab = mul i64 %ia, %b
  %sq = mul i64 %i, %i
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, 10
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop"})
    # As SCEV: a recurrence takes an invariant factor into its start and
    # step, a sum stays a factor, and constants come out of the product.
    assert result["ab"] == "(%a * %b)"
    assert result["ia"] == "{0,+,%a}"
    assert result["sb"] == "((%a + 1) * %b)"
    assert result["twice"] == "2 * (%a * %b)"
    assert result["iab"] == "{0,+,(%a * %b)}"
    assert result["sq"] == "-"


def test_minimum_and_maximum() -> None:
    source = """
define void @f(i32 %a, i32 %b) {
entry:
  %a1 = add i32 %a, 1
  %max = call i32 @llvm.smax.i32(i32 %a1, i32 2)
  %cmp = icmp ult i32 %a, %b
  %min = select i1 %cmp, i32 %a, i32 %b
  %nested = call i32 @llvm.smax.i32(i32 %max, i32 5)
  %gt = icmp sgt i32 %a1, 3
  %sel_max = select i1 %gt, i32 %a1, i32 3
  %lt = icmp slt i32 %b, 7
  %sel_min = select i1 %lt, i32 7, i32 %b
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %wide = zext i32 %max to i64
  %i.next = add i32 %i, 1
  %stop = icmp eq i32 %i.next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}

declare i32 @llvm.smax.i32(i32, i32)
"""
    result = _describe(source, {"loop"})
    # As SCEV: constants first and combined, nested ones flattened; the
    # range of the maximum lets the zero extension through, into the whole.
    assert result["max"] == "(2 smax (%a + 1))"
    assert result["min"] == "(%a umin %b)"
    assert result["nested"] == "(5 smax (%a + 1))"
    assert result["wide"] == "(zext ((2 smax (%a + 1))) to i64)"
    # A select of the compared values, the constants included: the parser
    # makes a new object for each occurrence of a constant, LLVM one.
    assert result["sel_max"] == "(3 smax (%a + 1))"
    assert result["sel_min"] == "(7 smax %b)"


def test_phi_one_iteration_late() -> None:
    source = """
define void @f(i64 %s) {
entry:
  br label %loop
loop:
  %j = phi i64 [ %s, %entry ], [ %j.next, %loop ]
  %prev = phi i64 [ 0, %entry ], [ %j, %loop ]
  %wrong = phi i64 [ 1, %entry ], [ %j, %loop ]
  %j.next = add i64 %j, %s
  %stop = icmp eq i64 %j.next, 100
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop"})
    # As SCEV: a phi of the previous value of {%s,+,%s} starting at zero
    # is {0,+,%s}; with another value on entry it is none.
    assert result["j"] == "{%s,+,%s}"
    assert result["prev"] == "{0,+,%s}"
    assert result["wrong"] == "-"


def test_phi_of_equal_values() -> None:
    source = """
define void @f(i64 %a, i1 %c) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  br i1 %c, label %left, label %right
left:
  %l = add i64 %i, 1
  br label %latch
right:
  %r = add i64 %i, 1
  br label %latch
latch:
  %i.next = phi i64 [ %l, %left ], [ %r, %right ]
  %other = phi i64 [ %l, %left ], [ %a, %right ]
  %stop = icmp eq i64 %i.next, 10
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop", "left", "right", "latch"})
    # As SCEV, a phi of identical values is that value, so %i counts.
    assert result["i.next"] == "{1,+,1}"
    assert result["i"] == "{0,+,1}"
    assert result["other"] == "-"


def test_common_factors() -> None:
    source = """
define void @f(i64 %a, i64 %b, i64 %c) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %ab = mul i64 %a, %b
  %sum = add i64 %ab, %b
  %ac = mul i64 %a, %c
  %both = add i64 %ab, %ac
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, 10
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    result = _describe(source, {"loop"})
    # As SCEV's getAddExpr: x*y + y is (x + 1)*y, a*b + a*c is a*(b + c).
    assert result["sum"] == "((%a + 1) * %b)"
    assert result["both"] == "((%b + %c) * %a)"


def test_values_that_vary_in_the_loop() -> None:
    source = """
define void @f(ptr %p, ptr %q) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %x = load i64, ptr %p
  %sum = add i64 %x, %i
  %r = load ptr, ptr %q
  %a = getelementptr i32, ptr %r, i64 %i
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, 10
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    lower_geps(function)
    loops = function_loops(function)
    analysis = LoopRecurrences(loops).of(loops[0].header)
    values = {inst.name: inst for block in function for inst in block}
    # As SCEV: a sum of a recurrence and values the loop computes, which
    # stand for their value in the iteration. describe() wants no such.
    for name, expected in [
        ("x", "%x"),
        ("sum", "{%x,+,1}"),
        ("a", "{%r,+,4}"),
    ]:
        described = analysis.describe_any(values[name])
        assert described is not None
        assert format_expression(described, _name) == expected
        assert analysis.varies(described)
        assert analysis.describe(values[name]) is None
    assert analysis.describe(values["i"]) is not None


def test_range_of_a_mask_or_ed_around_a_loop_ends() -> None:
    # agrep's re1 or-s loaded bits into a mask around its loop. The range of
    # the mask asks for the range of the or, which asks for the phi's, whose
    # input is the or again: the depth limit has to hold across the calls.
    source = """
define i32 @gather(ptr %p, i32 %start, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %mask = phi i32 [ %start, %entry ], [ %mask.next, %loop ]
  %value = load i32, ptr %p, align 4
  %mask.next = or i32 %value, %mask
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %mask.next
}
"""
    module = parse(StringIO(source))
    assert module is not None
    (function,) = module.functions
    mask = next(
        instruction
        for block in function.basic_blocks
        for instruction in block.instructions
        if instruction.name == "mask.next"
    )
    # Nothing narrows a loaded value: the full range, after a bounded search.
    assert _own_range(mask, False) == (0, (1 << 32) - 1)


def test_extension_of_a_truncated_wide_value_keeps_the_truncation() -> None:
    # JM's decoder: an i64 value in an i32 form stands for its truncation;
    # extending the form again must not give back the i64 value itself.
    module = parse(
        StringIO(
            """
define i64 @f(i64 %wide) {
  ret i64 %wide
}
"""
        )
    )
    assert module is not None
    (function,) = module.functions
    (wide,) = function.arguments
    manager = LoopRecurrences([])
    narrow = manager.linear(32, 0, [(wide, 1)])
    extended = manager.extend_linear(narrow, True, 64)
    ((term, factor),) = extended.terms
    assert factor == 1
    assert isinstance(term, Extended)
    assert term.value == narrow


def test_long_update_chain_in_the_loop() -> None:
    # Describing an update chain far longer than the recursion limit works
    # from either end.
    length = 5000
    body = [f"  %iv = phi i64 [0, %entry], [%v{length - 1}, %loop]"]
    for index in range(length):
        operand = "iv" if index == 0 else f"v{index - 1}"
        body.append(f"  %v{index} = add i64 %{operand}, 1")
    source = "\n".join(
        [
            "define void @f(i1 %c) {",
            "entry:",
            "  br label %loop",
            "loop:",
            *body,
            "  br i1 %c, label %loop, label %exit",
            "exit:",
            "  ret void",
            "}",
        ]
    )
    for last_first in (False, True):
        module = parse(StringIO(source))
        assert module is not None
        (function,) = module.functions
        (loop,) = function_loops(function)
        recurrences = LoopRecurrences([loop]).of(loop.header)
        phi, *_, last, _ = loop.header.instructions
        order = [last, phi] if last_first else [phi, last]
        described = [recurrences.describe(value) for value in order]
        assert all(expression is not None for expression in described)
        texts = {
            value.name: format_expression(expression, _name)
            for value, expression in zip(order, described, strict=True)
            if expression is not None
        }
        assert texts == {"iv": "{0,+,5000}", f"v{length - 1}": "{5000,+,5000}"}


def test_non_integral_pointer_casts_stay_apart() -> None:
    # Two ptrtoints of one non-integral pointer need not agree.
    source = """
target datalayout = "e-p:64:64-p1:64:64-ni:1"
define i64 @f(ptr addrspace(1) %base, i1 %choose) {
entry:
  br label %loop
loop:
  %a = ptrtoint ptr addrspace(1) %base to i64
  %b = ptrtoint ptr addrspace(1) %base to i64
  %difference = sub i64 %a, %b
  %same = sub i64 %a, %a
  br i1 %choose, label %loop, label %exit
exit:
  ret i64 %difference
}
"""
    module = parse(StringIO(source))
    assert module is not None
    (function,) = module.functions
    (loop,) = function_loops(function)
    recurrences = LoopRecurrences([loop]).of(loop.header)
    described: dict[str, str] = {}
    for instruction in loop.header.instructions:
        expression = recurrences.describe_any(instruction)
        if instruction.name and expression is not None:
            described[instruction.name] = format_expression(expression, _name)
    assert described == {
        "a": "%a",
        "b": "%b",
        "difference": "%a + -1 * %b",
        "same": "0",
    }


def test_a_lone_product_is_not_factorized() -> None:
    # Nothing to take a common factor out with: building the product must
    # not normalize each of its subproducts on the way.
    count = 16
    parameters = ", ".join(f"i64 %a{index}" for index in range(count))
    module = parse(StringIO(f"define void @f({parameters}) {{\n  ret void\n}}\n"))
    assert module is not None
    (function,) = module.functions
    manager = LoopRecurrences([])
    product = manager.linear(64, 0, [(function.arguments[0], 1)])
    for argument in function.arguments[1:]:
        product = manager.multiply(product, manager.linear(64, 0, [(argument, 1)]))
    names = " * ".join(f"%a{index}" for index in range(count))
    assert format_linear(product, _name) == f"({names})"
    # The arguments and the products made along the way.
    assert len(manager._ranks) < 3 * count


def test_min_max_does_not_flatten_through_a_truncation() -> None:
    # umax(trunc(umax(a, b)), 7) is not umax(a, b, 7) in any width.
    source = """
declare i16 @llvm.umax.i16(i16, i16)
declare i8 @llvm.umax.i8(i8, i8)
define i8 @f(i16 %a, i16 %b, i1 %choose) {
entry:
  br label %loop
loop:
  %wide = call i16 @llvm.umax.i16(i16 %a, i16 %b)
  %narrow = trunc i16 %wide to i8
  %outer = call i8 @llvm.umax.i8(i8 %narrow, i8 7)
  br i1 %choose, label %loop, label %exit
exit:
  ret i8 %outer
}
"""
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    (loop,) = function_loops(function)
    recurrences = LoopRecurrences([loop]).of(loop.header)
    outer = loop.header.instructions[2]
    described = recurrences.describe(outer)
    assert described is not None
    ((term, factor),) = described.start.terms
    assert factor == 1
    assert isinstance(term, MinMax)
    assert term.bits == 8
    assert [operand.bits for operand in term.operands] == [8, 8]
    ((inner, _),) = term.operands[1].terms
    assert isinstance(inner, MinMax)
    assert inner.bits == 16


def _counts(source: str) -> dict[str, int | None]:
    module = parse(StringIO(source))
    assert module is not None
    counts: dict[str, int | None] = {}
    for function in module.functions:
        (loop,) = function_loops(function)
        manager = LoopRecurrences([loop])
        counts[function.name] = manager.max_backedge_count(loop.header)
    return counts


def test_a_step_past_the_bound_must_not_wrap() -> None:
    # 0, 100, 200 pass `ult 250`; the next update wraps 300 to 44, which
    # passes too. With bound 200 the counter stops at 200 unwrapped.
    source = """
define void @overshoot() {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 0, %entry ], [ %next, %latch ]
  %go = icmp ult i8 %iv, 250
  br i1 %go, label %latch, label %exit
latch:
  %next = add i8 %iv, 100
  br label %loop
exit:
  ret void
}
"""
    assert _counts(source) == {"overshoot": None}
    assert _counts(source.replace("250", "200")) == {"overshoot": 2}


def test_an_exit_test_that_iterations_bypass_bounds_nothing() -> None:
    source = """
define void @bypass(i1 %choose) {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 0, %entry ], [ %a, %fast ], [ %b, %slow ]
  br i1 %choose, label %fast, label %slow
fast:
  %a = add i8 %iv, 1
  %go = icmp ult i8 %a, 3
  br i1 %go, label %loop, label %exit
slow:
  %b = add i8 %iv, 1
  br label %loop
exit:
  ret void
}
"""
    assert _counts(source) == {"bypass": None}
    module = parse(StringIO(source))
    assert module is not None
    (function,) = module.functions
    (loop,) = function_loops(function)
    manager = LoopRecurrences([loop])
    described = manager.of(loop.header).describe(loop.header.instructions[0])
    assert described is not None
    form = manager.linear(
        8, 0, [(Rec(loop.header, described.start, described.step), 1)]
    )
    # Nothing bounds the counter: it takes on every value.
    assert manager.value_range(form, False, loop.header) in (None, (0, 255))


def test_description_that_needs_itself() -> None:
    # CPython's import_star (Python/intrinsics.c): proving the sign extension
    # of the counter non-negative reads the latch's comparison, whose operand
    # the call computes from that extension. The cycle ends as unknown.
    source = """
declare ptr @lookup(ptr, i64)
define void @f(ptr %context) {
entry:
  br label %loop
loop:
  %index = phi i32 [ 0, %entry ], [ %next, %loop ]
  %next = add i32 %index, 1
  %wide = sext i32 %index to i64
  %item = call ptr @lookup(ptr %context, i64 %wide)
  %done = icmp eq ptr %item, null
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
"""
    assert _describe(source, {"loop"}) == {
        "index": "{0,+,1}",
        "next": "{1,+,1}",
        "wide": "-",
        "item": "-",
        "done": "-",
    }


def test_shared_subterms_are_walked_once(monkeypatch: pytest.MonkeyPatch) -> None:
    # Unrolled field arithmetic makes products whose factors share
    # subterms, level upon level: a walk along every path through them
    # doubles with each level. Ranges and invariance look at each once.
    module = parse(
        StringIO(
            """
define void @f(i64 %a, i1 %c) {
entry:
  br label %loop
loop:
  br i1 %c, label %loop, label %exit
exit:
  ret void
}
"""
        )
    )
    assert module is not None
    (function,) = module.functions
    (a, _) = function.arguments
    (loop,) = function_loops(function)
    manager = LoopRecurrences([loop])
    counts = {"range": 0, "invariant": 0}
    compute_range = LoopRecurrences._compute_term_range
    compute_invariant = LoopRecurrences._invariant_in

    def counted_range(
        self: LoopRecurrences, term: Term, signed: bool, guards: Guards | None
    ) -> tuple[int, int] | None:
        counts["range"] += 1
        return compute_range(self, term, signed, guards)

    def counted_invariant(
        self: LoopRecurrences, term: Term, header: BasicBlock, blocks: LoopBlocks
    ) -> bool:
        counts["invariant"] += 1
        return compute_invariant(self, term, header, blocks)

    monkeypatch.setattr(LoopRecurrences, "_compute_term_range", counted_range)
    monkeypatch.setattr(LoopRecurrences, "_invariant_in", counted_invariant)
    levels = 64
    linear = Linear(64, 0, ((a, 1),))
    for _ in range(levels):
        # An extension keeps the walk going where the range is unknown.
        factor = Extended(linear, False, 64)
        linear = Linear(64, 1, ((Product(64, (factor, factor)), 1),))
    assert manager.value_range(linear, False, loop.header) is None
    assert manager.invariant_in(linear.terms[0][0], loop.header)
    assert counts["range"] <= 3 * levels
    assert counts["invariant"] <= 3 * levels


def test_complement_of_i1() -> None:
    # `xor i1 %c, true` is -1 - %c as `xor i64 %m, -1` is -1 - %m: `true`
    # is all ones, though a ConstantInt holds it as 1. In one bit a term
    # times 1 prints as times -1, and the flag toggled each iteration is a
    # recurrence of step 1.
    source = """
define void @f(i64 %n, i1 %c, i64 %m) {
entry:
  %not.c = xor i1 %c, true
  %not.m = xor i64 %m, -1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %b = phi i1 [ %c, %entry ], [ %b.next, %loop ]
  %b.next = xor i1 %b, true
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    described = _describe(source, {"loop"})
    assert described["not.c"] == "-1 * %c + -1"
    assert described["not.m"] == "-1 * %m + -1"
    assert described["b"] == "{-1 * %c,+,-1}"
    assert described["b.next"] == "{-1 * %c + -1,+,-1}"


def test_nested_merges_are_described_once(monkeypatch: pytest.MonkeyPatch) -> None:
    """A sum along a chain of merges, each of which reads the sum before it
    through a merge of its own first, as generated serializers add up the
    bytes of their optional fields: one description per value, not twice as
    many for every further step."""
    steps = 18
    lines = ["  br label %s0", "s0:"]
    total = "0"
    for i in range(steps):
        lines += [
            f"  %b{i} = load volatile i1, ptr %p",
            f"  br i1 %b{i}, label %t{i}, label %s{i + 1}",
            f"t{i}:",
            f"  br i1 %b{i}, label %u{i}, label %v{i}",
            f"u{i}:",
            f"  %w{i} = call i64 @put(i64 {total})",
            f"  br label %v{i}",
            f"v{i}:",
            f"  %x{i} = phi i64 [ {total}, %t{i} ], [ %w{i}, %u{i} ]",
            f"  br label %s{i + 1}",
            f"s{i + 1}:",
            f"  %y{i} = phi i64 [ %x{i}, %v{i} ], [ {total}, %s{i} ]",
        ]
        total = f"%y{i}"
    source = "\n".join(
        [
            "declare i64 @put(i64)",
            "define void @f(ptr %p, i64 %n) {",
            "entry:",
            *lines,
            "  br label %loop",
            "loop:",
            f"  %i = phi i64 [ {total}, %s{steps} ], [ %i.next, %loop ]",
            "  %i.next = add i64 %i, 1",
            "  %stop = icmp eq i64 %i.next, %n",
            "  br i1 %stop, label %exit, label %loop",
            "exit:",
            "  ret void",
            "}",
        ]
    )
    computed: list[Value] = []
    compute = Recurrences._compute

    def counted(
        self: Recurrences, value: Value, extension: _Extension | None
    ) -> Expression | None:
        computed.append(value)
        return compute(self, value, extension)

    monkeypatch.setattr(Recurrences, "_compute", counted)
    # Ask for the last sum only: from the first on, each would be in the cache.
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    (loop,) = function_loops(function)
    (counter,) = (value for value in loop.header if value.name == "i")
    described = LoopRecurrences([loop]).of(loop.header).describe(counter)
    assert described is not None
    assert format_expression(described, _name) == f"{{{total},+,1}}"
    assert len(computed) <= 6 * steps
