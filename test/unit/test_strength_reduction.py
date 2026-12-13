"""Strength reduction decisions. The expected formulas are what LLVM's
loop-reduce chooses for the same loop (`opt -mcpu=generic`), as the
transformed IR shows."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

from isel.preparation import lower_geps
from llvm_analysis.loops import function_loops
from llvm_analysis.recurrence import (
    Expression,
    Extended,
    LoopRecurrences,
    Recurrences,
    format_expression,
)
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.instructions import Add, Invoke, Phi, Store
from llvm_ir.names import Namer
from llvm_ir.types import IntegerType
from llvm_ir.values import Value
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from llvm_transform.lsr_expand import Expander
from llvm_transform.lsr_formula import Formula, Registers, UseKind, legal_use
from llvm_transform.strength_reduction import (
    Fixup,
    FunctionCFG,
    LSRUse,
    _Instance,
    _prepare,
    collect_uses,
    plan_loop,
    strength_reduce,
)
from x86.gen.features import CPUS
from x86.policy import X86Policy
from x86.strength_reduction import X86StrengthReductionPolicy


def _name(value: Value) -> str:
    if isinstance(value, ConstantInt):
        return str(value.value)
    return f"%{value.name}"


def _function(source: str) -> Function:
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    lower_geps(function)
    return function


def _uses(source: str) -> list[str]:
    """The counter uses of `f`'s only innermost loop, one line each."""
    function = _function(source)
    (loop,) = [loop for loop in function_loops(function) if loop.innermost]
    recurrences = Recurrences(loop.header, loop.blocks)
    return [
        f"{use.user.name or type(use.user).__name__} %{use.operand.name}:"
        f" {format_expression(use.expression, _name)}"
        for use in collect_uses(recurrences, FunctionCFG(function).positions())
    ]


def _plan(source: str) -> list[str]:
    function = _function(source)
    (loop,) = [loop for loop in function_loops(function) if loop.innermost]
    isa, tune = CPUS["generic"]
    policy = X86StrengthReductionPolicy(X86Policy(features=isa | tune))
    plan = plan_loop(function, loop, policy, Namer(function))
    assert plan is not None
    return plan.format().splitlines()[1:]


def test_iv_users() -> None:
    source = """
declare void @g(i64)

define i64 @f(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %a = getelementptr i32, ptr %p, i64 %i
  %x = load i32, ptr %a
  %sq = mul i64 %i, %i
  call void @g(i64 %sq)
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %after = add i64 %i.next, 5
  ret i64 %after
}
"""
    # Depth first from the header phi, newest use first as in LLVM's use
    # lists, which for parsed IR is the last in the function; arithmetic
    # after the loop is followed to its users.
    assert _uses(source) == [
        "Return %after: {6,+,1}",
        "stop %i.next: {1,+,1}",
        "sq %i: {0,+,1}",
        "x %a: {%p,+,4}",
    ]


def test_address_scaled_by_counter() -> None:
    source = """
define void @f(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %a = getelementptr i32, ptr %p, i64 %i
  store i32 0, ptr %a
  %i.next = add nuw nsw i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    assert sorted(_plan(source)) == [
        "address (Store): reg(%p) + 4*reg({0,+,1})",
        "icmp_zero (stop.post): reg(%n) + -1*reg({0,+,1})",
    ]


def test_count_down() -> None:
    source = """
declare void @g(i64)
define void @f(i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %d = sub i64 %n, %i
  call void @g(i64 %d)
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    assert _plan(source) == [
        "icmp_zero (stop.post): reg({%n,+,-1})",
        "basic (Call): reg({%n,+,-1})",
    ]


def test_pointer_counter() -> None:
    source = """
define i64 @f(ptr %p, ptr %end) {
entry:
  br label %loop
loop:
  %a = phi ptr [ %p, %entry ], [ %a.next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %s.next, %loop ]
  %x = load i64, ptr %a
  %s.next = add i64 %s, %x
  %a.next = getelementptr i8, ptr %a, i64 8
  %stop = icmp eq ptr %a.next, %end
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %s.next
}
"""
    assert sorted(_plan(source)) == [
        "address (x): reg({%p,+,8})",
        "basic (stop.post): reg({%p,+,8})",
    ]


def test_unrolled_offsets_share_a_use() -> None:
    source = """
define void @f(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %a0 = getelementptr i32, ptr %p, i64 %i
  store i32 0, ptr %a0
  %i1 = or disjoint i64 %i, 1
  %a1 = getelementptr i32, ptr %p, i64 %i1
  store i32 1, ptr %a1
  %i2 = or disjoint i64 %i, 2
  %a2 = getelementptr i32, ptr %p, i64 %i2
  store i32 2, ptr %a2
  %i.next = add nuw nsw i64 %i, 4
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    # LLVM: %p + 8 in the preheader, stores at -8, -4 and 0 from it plus
    # 4 * %i, and %n == %i.next.
    plan = _plan(source)
    assert "icmp_zero (stop.post): reg(%n) + -1*reg({0,+,4})" in plan
    assert (
        "address [0, 8] (Store+8, Store+4, Store): -8 + reg(%p + 8) + 4*reg({0,+,4})"
        in plan
    )


def test_exit_value_reads_the_incremented_counter() -> None:
    source = """
define i64 @f(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 5, %entry ], [ %i.next, %loop ]
  %a = getelementptr i64, ptr %p, i64 %i
  %x = load i64, ptr %a
  %c = icmp slt i64 %x, 0
  %i.next = add i64 %i, 3
  br i1 %c, label %exit, label %loop
exit:
  %r = mul i64 %i.next, 7
  ret i64 %r
}
"""
    # The use after the loop reads an LCSSA phi, as in LLVM.
    assert sorted(_plan(source)) == [
        "address [40, 40] (x+40): -40 + reg(%p) + 8*reg({5,+,3})",
        "basic (i.next.lcssa.post): reg({5,+,3})",
    ]


def test_narrow_compare_uses_the_wide_counter() -> None:
    source = """
define i32 @f(ptr %p, ptr %q, i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi i32 [ 0, %entry ], [ %s.next, %loop ]
  %w = sext i32 %i to i64
  %a = getelementptr i32, ptr %p, i64 %w
  %x = load i32, ptr %a
  %b = getelementptr i64, ptr %q, i64 %w
  %y = load i64, ptr %b
  %y32 = trunc i64 %y to i32
  %t = add i32 %x, %y32
  %s.next = add i32 %s, %t
  %i.next = add nsw i32 %i, 1
  %stop = icmp eq i32 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret i32 %s.next
}
"""
    # LLVM counts in 64 bits and compares truncated.
    assert sorted(_plan(source)) == [
        "address (x): reg(%p) + 4*reg({0,+,1})",
        "address (y): reg(%q) + 8*reg({0,+,1})",
        "icmp_zero (stop.post): reg((zext %n to i64)) + -1*reg({0,+,1})",
    ]


def test_any_extend() -> None:
    source = """
define void @f(i32 %n, i64 %x) {
entry:
  %a = and i64 %x, 1023
  %m = or i64 %a, 1
  %t = trunc i64 %m to i32
  %u = add i32 %t, 1
  %v = add i32 %n, 1
  br label %loop
loop:
  %d = phi i32 [ %n, %entry ], [ %d.next, %loop ]
  %d.next = add i32 %d, -2
  %stop = icmp eq i32 %d.next, 0
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    function = _function(source)
    (loop,) = function_loops(function)
    recurrences = Recurrences(loop.header, loop.blocks)
    registers = Registers(recurrences)
    values = {v.name: v for b in function.basic_blocks for v in b.instructions}

    def extended(name: str) -> str:
        described = recurrences.describe(values[name])
        assert described is not None
        result = registers.any_extend(described, 64)
        assert result is not None
        return format_expression(result, _name)

    # As SCEV's getAnyExtendExpr: a negative step sign-extends, a sum that
    # its range keeps from wrapping extends term by term, where a truncated
    # value is the value itself, and any other sum as a whole.
    assert extended("d") == "{(zext %n to i64),+,-2}"
    assert extended("u") == "%m + 1"
    assert extended("v") == "(zext (%n + 1) to i64)"


def test_loop_without_preheader() -> None:
    # fib2's loop, entered from the block that also skips it: LoopSimplify
    # gives it a preheader first, as llc does.
    source = """
declare i64 @g(i64)

define i64 @f(i64 %n) {
entry:
  %small = icmp ult i64 %n, 2
  br i1 %small, label %done, label %loop

loop:
  %i = phi i64 [ %n, %entry ], [ %i.next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %loop ]
  %arg = add i64 %i, -2
  %r = call i64 @g(i64 %arg)
  %i.next = add i64 %i, -1
  %sum.next = add i64 %r, %sum
  %last = icmp ult i64 %i, 3
  br i1 %last, label %exit, label %loop

exit:
  %result = add i64 %sum.next, 1
  br label %done

done:
  %value = phi i64 [ 1, %entry ], [ %result, %exit ]
  ret i64 %value
}
"""
    assert sorted(_plan(source)) == [
        "basic (last.post): reg({%n + 1,+,-1})",
        "basic (r): reg({%n + 1,+,-1}) + imm(-3)",
    ]


def test_shadow_counter() -> None:
    source = """
declare void @g(double)

define void @f() {
entry:
  br label %loop
loop:
  %i = phi i32 [ 1, %entry ], [ %i.next, %loop ]
  %d = uitofp nneg i32 %i to double
  call void @g(double %d)
  %i.next = add nuw nsw i32 %i, 1
  %stop = icmp eq i32 %i.next, 100
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    function = _function(source)
    (loop,) = function_loops(function)
    isa, tune = CPUS["generic"]
    policy = X86StrengthReductionPolicy(X86Policy(features=isa | tune))
    plan = plan_loop(function, loop, policy, Namer(function))
    assert plan is not None
    # The conversion became a double counter: 1.0, 2.0, ...
    phis = [inst for inst in loop.header if inst.name == "IV.S."]
    assert len(phis) == 1
    assert not any(inst.name == "d" for inst in loop.header)
    assert plan.format().splitlines()[1:] == [
        "icmp_zero (stop.post): reg({99,+,-1})",
    ]


def _reduced(source: str) -> str:
    function = _function(source)
    isa, tune = CPUS["generic"]
    policy = X86StrengthReductionPolicy(X86Policy(features=isa | tune))
    strength_reduce(function, policy)
    stream = StringIO()
    print_module(print_context(stream, function.parent), function.parent)
    return stream.getvalue()


def test_rewrite_counts_down() -> None:
    source = """
declare void @g(i64)
define void @f(i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %d = sub i64 %n, %i
  call void @g(i64 %d)
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    # As LLVM: one counter from %n down, compared with zero after its
    # decrement; %i and %d are gone.
    text = _reduced(source)
    body = text[text.index("loop:") : text.index("exit:")]
    assert body.split("\n")[1:-1] == [
        "  %lsr.iv = phi i64 [%lsr.iv.next, %loop], [%n, %entry]",
        "  call void @g(i64 %lsr.iv)",
        "  %lsr.iv.next = add i64 %lsr.iv, -1",
        "  %stop = icmp eq i64 %lsr.iv.next, 0",
        "  br i1 %stop, label %exit, label %loop",
        "",
    ]


def test_congruent_phis_of_an_outer_loop_become_one() -> None:
    source = """
declare void @use(i64, i64)
define void @f(ptr %p, i64 %n, i64 %m) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.latch ]
  %k = phi i64 [ 0, %entry ], [ %k.next, %outer.latch ]
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j.next, %inner ]
  %q = getelementptr inbounds i64, ptr %p, i64 %j
  store i64 %i, ptr %q
  %j.next = add nuw nsw i64 %j, 1
  %e = icmp eq i64 %j.next, %m
  br i1 %e, label %outer.latch, label %inner
outer.latch:
  call void @use(i64 %i, i64 %k)
  %i.next = add nuw nsw i64 %i, 1
  %k.next = add nuw nsw i64 %k, 1
  %d = icmp eq i64 %i.next, %n
  br i1 %d, label %exit, label %outer
exit:
  ret void
}
"""
    # As LLVM's ReduceLoopStrength(), which runs replaceCongruentIVs() for
    # the outer loop too: %k and its increment go.
    text = _reduced(source)
    outer = text[text.index("outer:") : text.index("inner:")]
    assert outer.split("\n")[1:-2] == [
        "  %i = phi i64 [0, %entry], [%i.next, %outer.latch]",
        "  br label %inner",
    ]
    latch = text[text.index("outer.latch:") : text.index("exit:")]
    assert latch.split("\n")[1:-2] == [
        "  call void @use(i64 %i, i64 %i)",
        "  %i.next = add nuw nsw i64 %i, 1",
        "  %d = icmp eq i64 %i.next, %n",
        "  br i1 %d, label %exit, label %outer",
    ]


def test_pointer_advanced_in_either_branch_is_kept() -> None:
    # gcc's htab_traverse: each branch advances the pointer by its own GEP
    # and tests it, and the latch joins the two. SCEV takes no phi of GEPs
    # for a recurrence, so LLVM keeps the loop. Ours does; reusing %p, with
    # the join for its increment, and the branches' GEPs for the tests it
    # keeps the loop as LLVM does, not as a new phi incremented once more
    # in the latch. The tests' new GEPs give way to the branches' own.
    source = """
declare i32 @g(ptr)
define void @f(ptr %a, ptr %end) {
entry:
  br label %loop
loop:
  %p = phi ptr [ %a, %entry ], [ %p.next, %latch ]
  %v = load ptr, ptr %p
  %empty = icmp ult ptr %v, inttoptr (i64 2 to ptr)
  br i1 %empty, label %skip, label %visit
visit:
  %r = call i32 @g(ptr %p)
  %go = icmp ne i32 %r, 0
  %q = getelementptr inbounds i8, ptr %p, i64 8
  %q.more = icmp ult ptr %q, %end
  %more = select i1 %go, i1 %q.more, i1 false
  br i1 %more, label %latch, label %exit
skip:
  %s = getelementptr inbounds i8, ptr %p, i64 8
  %s.more = icmp ult ptr %s, %end
  br i1 %s.more, label %latch, label %exit
latch:
  %p.next = phi ptr [ %s, %skip ], [ %q, %visit ]
  br label %loop
exit:
  ret void
}
"""
    text = _reduced(source)
    body = text[text.index("loop:") : text.index("exit:")]
    assert "lsr.iv" not in body
    assert "  %p = phi ptr [%a, %entry], [%p.next, %latch]" in body
    assert "  %p.next = phi ptr [%s, %skip], [%q, %visit]" in body


def test_counter_advanced_in_either_branch_only_for_the_join() -> None:
    # Both branches add 1 to %i for the join alone; their tests read %i
    # (in SIBsim4's exon_cores the rewrite turned tests of the sums into
    # such). One sum at the join replaces the branches' sums, rather than
    # an increment in each branch and a copy at the join.
    source = """
declare i32 @g(i64)
define void @f(ptr %a, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %p = getelementptr inbounds i64, ptr %a, i64 %i
  %v = load i64, ptr %p
  %empty = icmp eq i64 %v, 0
  br i1 %empty, label %skip, label %visit
visit:
  %r = call i32 @g(i64 %i)
  %go = icmp ne i32 %r, 0
  %j = add nuw i64 %i, 1
  %i.more = icmp ne i64 %i, %n
  %more = select i1 %go, i1 %i.more, i1 false
  br i1 %more, label %latch, label %exit
skip:
  %k = add nuw i64 %i, 1
  %k.more = icmp ne i64 %i, %n
  br i1 %k.more, label %latch, label %exit
latch:
  %i.next = phi i64 [ %k, %skip ], [ %j, %visit ]
  br label %loop
exit:
  ret void
}
"""
    text = _reduced(source)
    body = text[text.index("loop:") : text.index("exit:")]
    assert "lsr.iv" not in body
    assert "  %i = phi i64 [0, %entry], [%k, %latch]" in body
    assert body.count(" = add ") == 1
    assert "latch:\n  %k = add i64 %i, 1\n  br label %loop" in body


def test_shared_bound_expanded_once() -> None:
    # Both inner loops end at %m = %nk & -4, which strength reduction
    # expands as 4 * (%nk /u 4) in front of the middle loop, once per loop
    # (CrystalMk's Crystal_Cholesky). The second expansion reuses the first,
    # its constants compared by value and its casts too, rather than a
    # shared `lshr` that keeps the shift, mask and shift of each.
    source = """
define void @f(ptr %a, ptr %b, i64 %n) {
entry:
  br label %outer
outer:
  %k = phi i64 [ 0, %entry ], [ %k.next, %latch ]
  %nk = add i64 %n, %k
  %m = and i64 %nk, -4
  br label %middle
middle:
  %l = phi i64 [ 0, %outer ], [ %l.next, %step ]
  br label %first
first:
  %i = phi i64 [ 0, %middle ], [ %i.next, %first ]
  %p = getelementptr inbounds double, ptr %a, i64 %i
  store double 0.0, ptr %p, align 8
  %i.next = add nuw i64 %i, 4
  %stop = icmp eq i64 %i.next, %m
  br i1 %stop, label %second, label %first
second:
  %j = phi i64 [ 0, %first ], [ %j.next, %second ]
  %q = getelementptr inbounds double, ptr %b, i64 %j
  store double 1.0, ptr %q, align 8
  %j.next = add nuw i64 %j, 4
  %done = icmp eq i64 %j.next, %m
  br i1 %done, label %step, label %second
step:
  %l.next = add i64 %l, 1
  %more = icmp ult i64 %l.next, %k
  br i1 %more, label %middle, label %latch
latch:
  %k.next = add i64 %k, 1
  %again = icmp ult i64 %k.next, 100
  br i1 %again, label %outer, label %exit
exit:
  ret void
}
"""
    text = _reduced(source)
    outer = text[text.index("outer:") : text.index("middle:")]
    assert outer.count(" = lshr ") == 1
    assert outer.count(" = trunc ") == 1
    assert outer.count(" = zext ") == 1
    assert outer.count(" = shl ") == 1
    assert "%stop = icmp eq i64 %lsr.shl, %i.next" in text
    assert "%done = icmp eq i64 %lsr.shl, %j.next" in text


def test_rewrite_exit_value_after_increment() -> None:
    # The exit value is the counter after its update: a post-increment use
    # expanded where the loop's other use of the counter expands the value
    # before it must not share that expansion.
    source = """
define i64 @f(i64 %n) {
entry:
  br label %header
header:
  %i = phi i64 [ %n, %entry ], [ %next, %header ]
  %next = sub i64 %i, 1
  switch i64 %i, label %header [ i64 0, label %done ]
done:
  ret i64 %next
}
"""
    text = _reduced(source)
    assert "ret i64 %next" in text


def test_exit_value_from_trip_count() -> None:
    # %j lives only for its value after the loop: that becomes 3 * n + 7,
    # computed before the loop, and %j goes away, as LLVM does.
    source = """
define i64 @f(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %j = phi i64 [ 7, %entry ], [ %j.next, %loop ]
  %a = getelementptr i64, ptr %p, i64 %i
  store i64 %i, ptr %a
  %j.next = add i64 %j, 3
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %j.next
}
"""
    text = _reduced(source)
    assert "%j" not in text
    entry = text[text.index("entry:") : text.index("loop:")]
    assert "mul i64 %n, 3" in entry and "add i64 %lsr.mul, 7" in entry


def test_exit_value_keeps_live_recurrence() -> None:
    fixture = Path(__file__).parents[1] / "x86/loops/lsr_live_exit.ll"
    with fixture.open() as stream:
        module = parse(stream)
    assert module is not None
    isa, tune = CPUS["generic"]
    policy = X86StrengthReductionPolicy(X86Policy(features=isa | tune))
    for name in ("live_phi", "live_update"):
        function = module.symbols[name]
        assert isinstance(function, Function)
        lower_geps(function)
        strength_reduce(function, policy)
        exit_block = function.basic_blocks[-1]
        returned = exit_block.terminator().operands[0]
        assert isinstance(returned, Instruction)
        assert returned.parent.name == "loop"


def test_exit_test_without_maximum() -> None:
    # OptimizeMax: `i == smax(n, 1)` for a counter from 1 becomes `i >= n`,
    # and the maximum goes away, as in LLVM.
    source = """
define i64 @f(i64 %n) {
entry:
  %c = icmp sgt i64 %n, 1
  %max = select i1 %c, i64 %n, i64 1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %s.next, %loop ]
  %s.next = add i64 %s, %i
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %s.next
}
"""
    text = _reduced(source)
    assert "select" not in text
    assert "%scmp = icmp sge i64 %i.next, %n" in text


def test_subexpressions_keep_nested_recurrences() -> None:
    source = """
define void @f(i64 %a, i64 %b, i64 %c) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.latch ]
  br label %middle
middle:
  %j = phi i64 [ 0, %outer ], [ %j.next, %middle.latch ]
  br label %inner
inner:
  %k = phi i64 [ 0, %middle ], [ %k.next, %inner ]
  %ib = mul i64 %i, %b
  %jc = mul i64 %j, %c
  %sum = add i64 %ib, %jc
  %sum2 = add i64 %sum, %k
  %value = add i64 %sum2, %a
  %k.next = add i64 %k, 1
  %k.stop = icmp eq i64 %k.next, 10
  br i1 %k.stop, label %middle.latch, label %inner
middle.latch:
  %j.next = add i64 %j, 1
  %j.stop = icmp eq i64 %j.next, 10
  br i1 %j.stop, label %outer.latch, label %middle
outer.latch:
  %i.next = add i64 %i, 1
  %i.stop = icmp eq i64 %i.next, 10
  br i1 %i.stop, label %exit, label %outer
exit:
  ret void
}
"""
    function = _function(source)
    loops = function_loops(function)
    (loop,) = [loop for loop in loops if loop.innermost]
    recurrences = LoopRecurrences(loops).of(loop.header)
    registers = Registers(recurrences)
    value = next(
        v for b in function.basic_blocks for v in b.instructions if v.name == "value"
    )
    described = recurrences.describe(value)
    assert described is not None
    # As CollectSubexprs: the start of the outermost recurrence comes out,
    # the middle loop's recurrence keeps what remains of the outer one.
    assert [
        format_expression(part, _name) for part in registers.subexpressions(described)
    ] == ["%a", "{{0,+,%b}<%outer>,+,%c}<%middle>", "{0,+,1}"]


def test_sums_with_values_of_the_loop() -> None:
    source = """
define void @f(ptr %p, ptr %q, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %r = load ptr, ptr %q
  %a = getelementptr i32, ptr %r, i64 %i
  store i32 0, ptr %a
  %x = load i64, ptr %p
  %sum = add i64 %x, %i
  store i64 %sum, ptr %p
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    # As IVUsers: a sum with a value the loop computes is a use of the
    # counter, and the initial formula keeps that value in a register of
    # its own, as LLVM's DoInitialMatch does.
    assert _uses(source) == [
        "stop %i.next: {1,+,1}",
        "Store %sum: {%x,+,1}",
        "Store %a: {%r,+,4}",
    ]
    assert sorted(_plan(source)) == [
        "address (Store): reg(%r) + 4*reg({0,+,1})",
        "basic (Store): reg(%x) + 1*reg({0,+,1})",
        "icmp_zero (stop.post): reg(%n) + -1*reg({0,+,1})",
    ]


def test_base_varying_in_outer_loop() -> None:
    source = """
define void @f(ptr %a, ptr %q, i64 %n) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %slot = getelementptr ptr, ptr %a, i64 %i
  %r = load ptr, ptr %slot
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j.next, %inner ]
  %k = add i64 %i, %j
  %x = getelementptr double, ptr %r, i64 %k
  %y = getelementptr double, ptr %q, i64 %k
  %v = load double, ptr %x
  store double %v, ptr %y
  %j.next = add i64 %j, 1
  %done = icmp eq i64 %j.next, %n
  br i1 %done, label %latch, label %inner
latch:
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %outer
exit:
  ret void
}
"""
    # %r + {0,+,8}<%outer> is no recurrence of the outer loop, since %r is
    # loaded anew in every iteration: as in SCEV, the base stays out of the
    # recurrence's start, which would otherwise read %r in the entry block.
    text = _reduced(source)
    body = text[text.index("outer:") : text.index("inner:")]
    assert body.split("\n")[1:-2] == [
        "  %lsr.iv1 = phi i64 [%lsr.iv.next, %latch], [0, %entry]",
        "  %lsr.iv = phi ptr [%scevgep, %latch], [%q, %entry]",
        "  %i = phi i64 [0, %entry], [%i.next, %latch]",
        "  %gep.prep.0 = mul i64 %i, 8",
        "  %slot = getelementptr i8, ptr %a, i64 %gep.prep.0",
        "  %r = load ptr, ptr %slot",
        "  %scevgep2 = getelementptr i8, ptr %r, i64 %lsr.iv1",
        "  br label %inner",
    ]


def test_chain_head_also_rewritten_as_an_ordinary_fixup() -> None:
    source = """
%struct.DLL = type { i32, ptr, ptr }

define ptr @f() {
  %1 = tail call noalias ptr @malloc(i64 noundef 2424)
  br label %3

3:
  %4 = phi i64 [ 0, %0 ], [ %39, %3 ]
  %6 = trunc i64 %4 to i32
  %7 = add nuw nsw i64 %4, 1
  %8 = getelementptr inbounds nuw %struct.DLL, ptr %1, i64 %7
  %9 = getelementptr inbounds nuw %struct.DLL, ptr %1, i64 %4
  %10 = getelementptr inbounds nuw i8, ptr %9, i64 8
  store ptr %8, ptr %10, align 8
  store i32 %6, ptr %9, align 8
  %14 = trunc i64 %7 to i32
  %15 = add nuw nsw i64 %4, 2
  %16 = getelementptr inbounds nuw %struct.DLL, ptr %1, i64 %15
  %17 = getelementptr inbounds nuw %struct.DLL, ptr %1, i64 %7
  %18 = getelementptr inbounds nuw i8, ptr %17, i64 8
  store ptr %16, ptr %18, align 8
  store i32 %14, ptr %17, align 8
  %22 = trunc i64 %15 to i32
  %23 = add nuw nsw i64 %4, 3
  %24 = getelementptr inbounds nuw %struct.DLL, ptr %1, i64 %23
  %25 = getelementptr inbounds nuw %struct.DLL, ptr %1, i64 %15
  %26 = getelementptr inbounds nuw i8, ptr %25, i64 8
  store ptr %24, ptr %26, align 8
  store i32 %22, ptr %25, align 8
  %39 = add nuw nsw i64 %4, 5
  %46 = icmp eq i64 %39, 100
  br i1 %46, label %47, label %3

47:
  ret ptr %1
}

declare noalias ptr @malloc(i64 noundef)
"""
    # %6 = trunc(%4) is both the chain's head (its later links, %14 and %22,
    # trunc a constant offset of the same %4-derived value) and the sole
    # ordinary fixup of a ``basic`` use that wants its own register for the
    # same recurrence. Two things used to go wrong here:
    #
    # - rewriting that fixup first used to replace %6 in %6's own store
    #   before the chain looked at it to find its source, so
    #   _generate_chain() found none and left %14/%22's whole %4-based
    #   computation -- a second, redundant counter -- untouched;
    # - once the chain generated correctly, the fixup's own register was
    #   still rated as if it needed its own setup, when generating the
    #   chain gets it for free: it ended up as a *third* counter (a fresh
    #   i32 phi) stepping in lockstep with the chain's own i64 one.
    #
    # Fixed, there are only two phis (the pointer and the chain's own i64
    # counter), and the head's store truncates the counter directly rather
    # than a dedicated register.
    text = _reduced(source)
    blocks = text.split("\n\n")
    (body,) = [block for block in blocks if "%lsr.iv = phi" in block]
    lines = body.split("\n")[1:]
    assert not any("lsr.iv1" in line for line in lines)
    casts = [line.strip() for line in lines if "trunc" in line]
    assert casts == [
        "%lsr.cast = trunc i64 %3 to i32",
        "%lsr.cast1 = trunc i64 %lsr.add to i32",
        "%lsr.cast2 = trunc i64 %lsr.add1 to i32",
    ]
    adds = [line.strip() for line in lines if line.strip().startswith("%lsr.add")]
    assert adds[0] == "%lsr.add = add i64 %3, 1"
    assert adds[1] == "%lsr.add1 = add i64 %lsr.add, 1"


def test_chain_links_follow_the_rewritten_head() -> None:
    # gcc's sbitmap_union_of_diff, unrolled by two: each source's first
    # word is a fixup that the solution rewrites to the shared index, and
    # its second word is the next link of a chain from that load. The links
    # go from the head's address as rewriting left it, as LLVM's
    # GenerateIVChain finds it, so the pointer phis die; from the original
    # operand they kept a counter per array beside the index.
    source = """
define void @f(ptr %d, ptr %a, ptr %b, ptr %c, i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %second ]
  %pa = phi ptr [ %a, %entry ], [ %pa.next, %second ]
  %pb = phi ptr [ %b, %entry ], [ %pb.next, %second ]
  %pc = phi ptr [ %c, %entry ], [ %pc.next, %second ]
  %pd = phi ptr [ %d, %entry ], [ %pd.next, %second ]
  %pa1 = getelementptr inbounds nuw i8, ptr %pa, i64 8
  %pb1 = getelementptr inbounds nuw i8, ptr %pb, i64 8
  %pc1 = getelementptr inbounds nuw i8, ptr %pc, i64 8
  %x0 = load i64, ptr %pa, align 8
  %y0 = load i64, ptr %pb, align 8
  %w0 = load i64, ptr %pc, align 8
  %v0 = or i64 %x0, %y0
  %z0 = or i64 %v0, %w0
  %o0 = load i64, ptr %pd, align 8
  %same0 = icmp eq i64 %o0, %z0
  br i1 %same0, label %first, label %store0
store0:
  store i64 %z0, ptr %pd, align 8
  br label %first
first:
  %pd1 = getelementptr inbounds nuw i8, ptr %pd, i64 8
  %pa.next = getelementptr inbounds nuw i8, ptr %pa, i64 16
  %pb.next = getelementptr inbounds nuw i8, ptr %pb, i64 16
  %pc.next = getelementptr inbounds nuw i8, ptr %pc, i64 16
  %x1 = load i64, ptr %pa1, align 8
  %y1 = load i64, ptr %pb1, align 8
  %w1 = load i64, ptr %pc1, align 8
  %v1 = or i64 %x1, %y1
  %z1 = or i64 %v1, %w1
  %o1 = load i64, ptr %pd1, align 8
  %same1 = icmp eq i64 %o1, %z1
  br i1 %same1, label %second, label %store1
store1:
  store i64 %z1, ptr %pd1, align 8
  br label %second
second:
  %pd.next = getelementptr inbounds nuw i8, ptr %pd, i64 16
  %i.next = add i32 %i, 2
  %stop = icmp eq i32 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
"""
    text = _reduced(source)
    body = text[text.index("loop:") : text.index("exit:")]
    lines = body.split("\n")
    phis = [line.strip() for line in lines if " = phi " in line]
    assert phis == ["%lsr.iv = phi i64 [%lsr.iv.next, %second], [0, %entry]"]
    for name, base in (("%x1", "%scevgep"), ("%y1", "%scevgep1"), ("%w1", "%scevgep2")):
        (line,) = [line for line in lines if f"  {name} = load" in line]
        address = line.split("ptr ")[1].split(",")[0]
        assert f"{address} = getelementptr i8, ptr {base}, i64 8" in body


def test_chain_from_a_compare_head_keeps_its_counter() -> None:
    # zstd's ZSTD_countSeqStoreLiteralsBytes, unrolled by two: the chain's
    # head is a comparison against zero, whose rewriting splits the formula
    # over both sides and puts the invariant %pos where the counter was.
    # The links still go from the counter, not from %pos.
    source = """
define i64 @f(ptr %seq, i64 %n, i32 %pos32) {
entry:
  %pos = zext i32 %pos32 to i64
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %join1 ]
  %s = phi i64 [ 0, %entry ], [ %s.next, %join1 ]
  %p0 = getelementptr inbounds i64, ptr %seq, i64 %i
  %x0 = load i64, ptr %p0, align 8
  %s0 = add i64 %s, %x0
  %at0 = icmp eq i64 %i, %pos
  br i1 %at0, label %long0, label %join0
long0:
  %s0.long = add i64 %s0, 65536
  br label %join0
join0:
  %t0 = phi i64 [ %s0, %loop ], [ %s0.long, %long0 ]
  %i1 = or disjoint i64 %i, 1
  %p1 = getelementptr inbounds i64, ptr %seq, i64 %i1
  %x1 = load i64, ptr %p1, align 8
  %s1 = add i64 %t0, %x1
  %at1 = icmp eq i64 %i1, %pos
  br i1 %at1, label %long1, label %join1
long1:
  %s1.long = add i64 %s1, 65536
  br label %join1
join1:
  %s.next = phi i64 [ %s1, %join0 ], [ %s1.long, %long1 ]
  %i.next = add nuw i64 %i, 2
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %s.next
}
"""
    text = _reduced(source)
    body = text[text.index("loop:") : text.index("exit:")]
    assert "%at0 = icmp eq i64 %pos, %i" in body
    assert "%lsr.add = add i64 %i, 1" in body
    assert "%at1 = icmp eq i64 %lsr.add, %pos" in body
    assert "%lsr.add1 = add i64 %lsr.add, 1" in body


def test_long_chain_of_users() -> None:
    # Far deeper than the recursion limit: the call is the only use.
    length = 5000
    lines = [
        "declare void @use(i64)",
        "define void @f(i64 %n) {",
        "entry:",
        "  br label %loop",
        "loop:",
        "  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]",
    ]
    previous = "i"
    for index in range(length):
        lines.append(f"  %s{index} = add i64 %{previous}, 1")
        previous = f"s{index}"
    lines += [
        f"  call void @use(i64 %{previous})",
        "  %i.next = add i64 %i, 1",
        "  %stop = icmp eq i64 %i.next, %n",
        "  br i1 %stop, label %exit, label %loop",
        "exit:",
        "  ret void",
        "}",
    ]
    assert _uses("\n".join(lines)) == [
        "stop %i.next: {1,+,1}",
        f"Call %{previous}: {{{length},+,1}}",
    ]


def test_uses_in_unreachable_blocks_read_poison() -> None:
    # Nothing dominates an unreachable block or the end of one; such uses
    # are left out of the plan and must not keep the old counter alive.
    source = """
declare void @g(i64)
define i64 @f(i1 %again, i1 %c) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ 0, %entry ], [ %next, %loop ]
  %next = add i64 %iv, 1
  br i1 %again, label %loop, label %exit
exit:
  br i1 %c, label %join, label %other
other:
  br label %join
dead:
  %late = add i64 %iv, 3
  call void @g(i64 %late)
  br label %join
join:
  %r = phi i64 [ %iv, %exit ], [ %iv, %dead ], [ 5, %other ]
  ret i64 %r
}
"""
    text = _reduced(source)
    assert "%iv" not in text
    assert "call void @g(i64 poison)" in text
    assert "[poison, %dead]" in text


def test_extract_immediate_keeps_wide_constants() -> None:
    # As LLVM's ExtractImmediate: a constant takes part only where it fits
    # 64 bits; an i128 2^80 + 7 is no 7 plus a remainder of zero.
    source = """
define void @f(i1 %again) {
entry:
  br label %loop
loop:
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
"""
    function = _function(source)
    (loop,) = function_loops(function)
    recurrences = Recurrences(loop.header, loop.blocks)
    registers = Registers(recurrences)
    for constant, expected in [(7, 7), ((1 << 80) + 7, 0), (-(1 << 63), -(1 << 63))]:
        register = Expression(
            IntegerType(128), recurrences.linear(128, constant), recurrences.linear(128)
        )
        immediate, rest = registers.extract_immediate(register)
        assert immediate == expected
        assert rest.start.constant + immediate == constant


def test_negated_scale_compare_with_both_offsets() -> None:
    # The formula -%iv - 5 + 5 with the fixup's offset 42 is 42 - %iv: the
    # compare tests %iv == 42. With %iv on the left, the unfolded offset
    # changes sign: %iv - 5 == 37.
    function = _function("""
define i1 @f(i8 %start) {
entry:
  br label %loop
loop:
  %iv = phi i8 [ %start, %entry ], [ %next, %loop ]
  %test = icmp eq i8 %iv, 42
  %next = add i8 %iv, 1
  br i1 false, label %loop, label %exit
exit:
  ret i1 %test
}
""")
    (loop,) = function_loops(function)
    isa, tune = CPUS["generic"]
    policy = X86StrengthReductionPolicy(X86Policy(features=isa | tune))
    instance = _prepare(FunctionCFG(function), loop, policy, Namer(function))
    assert instance is not None
    iv, test = loop.header.instructions[:2]
    register = instance.recurrences.describe(iv)
    assert register is not None
    formula = Formula(base_offset=-5, scale=-1, scaled_reg=register, unfolded_offset=5)
    use = LSRUse(UseKind.ICMP_ZERO, None)
    fixup = Fixup(test, iv, False, 42)
    use.push_fixup(fixup)
    assert legal_use(policy, use.min_offset, use.max_offset, use.kind, None, formula)
    instance.expander = Expander(
        instance.recurrences.manager, instance.dominators, Namer(function)
    )
    instance._rewrite(use, fixup, formula, [])
    left, right = test.operands
    assert isinstance(right, ConstantInt) and right.value == 37
    assert isinstance(left, Add) and left.operands[0] is iv
    constant = left.operands[1]
    assert isinstance(constant, ConstantInt) and constant.value == -5


def _instance(source: str) -> _Instance:
    function = _function(source)
    (loop,) = function_loops(function)
    isa, tune = CPUS["generic"]
    policy = X86StrengthReductionPolicy(X86Policy(features=isa | tune))
    instance = _prepare(FunctionCFG(function), loop, policy, Namer(function))
    assert instance is not None
    return instance


def test_compare_scales_need_the_exact_product_to_fit() -> None:
    # {0,+,64} times 4 is {0,+,0} in i8; the counter is not zero at
    # iterations 1, 2 and 3, the product always.
    instance = _instance("""
define i1 @f(i8 %n) {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 0, %entry ], [ %next, %loop ]
  %count = phi i8 [ 0, %entry ], [ %count.next, %loop ]
  %test = icmp eq i8 %iv, 0
  %next = add i8 %iv, 64
  %count.next = add i8 %count, 1
  %again = icmp ult i8 %count.next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret i1 %test
}
""")
    iv = instance.loop.header.instructions[0]
    register = instance.recurrences.describe(iv)
    assert register is not None
    assert instance._scalable_compare(register, 4) is None


def test_compare_scales_need_the_scaled_sum_to_fit() -> None:
    # %iv runs from -32 to 0 and each of its parts fits when scaled by 4,
    # but %iv - 32 reaches -64, and 4 * -64 is zero in i8.
    instance = _instance("""
define i8 @f() {
entry:
  br label %loop
loop:
  %iv = phi i8 [ -32, %entry ], [ %next, %loop ]
  %next = add i8 %iv, 1
  %again = icmp slt i8 %next, 0
  br i1 %again, label %loop, label %exit
exit:
  ret i8 %iv
}
""")
    iv = instance.loop.header.instructions[0]
    register = instance.recurrences.describe(iv)
    assert register is not None
    assert instance._scalable_compare(register, 4) is not None
    formula = Formula(has_base_reg=True, base_regs=[register])
    assert instance._scaled_sum_fits(formula, -32, 2)
    assert not instance._scaled_sum_fits(formula, -32, 4)


def test_rewrite_behind_an_invoke_whose_result_it_reads() -> None:
    # The phi's operand goes at the end of the incoming block, in front of
    # the invoke; a formula reading the invoke's result (here zext of it,
    # truncated back) goes on the split normal edge instead.
    path = Path(__file__).parents[1] / "x86/loops/lsr_invoke_phi.ll"
    instance = _instance(path.read_text())
    function = instance.loop.header.parent
    value = next(
        i for b in function.basic_blocks for i in b.instructions if i.name == "value"
    )
    phi = next(
        i for b in function.basic_blocks for i in b.instructions if i.name == "result"
    )
    assert isinstance(value, Invoke) and isinstance(phi, Phi)
    recurrences = instance.recurrences
    instance.expander = Expander(
        recurrences.manager, instance.dominators, instance.fresh_name
    )
    wide = Expression(
        IntegerType(64),
        recurrences.linear(64, 0, [(Extended(value, False, 64), 1)]),
        recurrences.linear(64),
    )
    instance._rewrite_phi(
        LSRUse(UseKind.BASIC, None),
        Fixup(phi, value, False),
        Formula(base_regs=[wide], has_base_reg=True),
    )
    operand, block = phi.operands
    assert isinstance(block, BasicBlock) and block is not value.parent
    assert block.predecessors() == [value.parent]
    assert isinstance(operand, Instruction) and operand.parent is block


def test_chain_from_a_flagged_head_keeps_its_links() -> None:
    # The chain's head %head = mul nsw i32 %i, 2 is poison where it wraps;
    # without an expansion of its operand, the links keep reading %j.
    path = Path(__file__).parents[1] / "x86/loops/lsr_chain_poison.ll"
    instance = _instance(path.read_text())
    processed: set[Instruction] = set()
    collect_uses(instance.recurrences, instance.cfg.positions(), processed)
    instance._collect_chains(processed)
    assert instance.chains
    instance.expander = Expander(
        instance.recurrences.manager, instance.dominators, instance.fresh_name
    )
    for chain in instance.chains:
        instance._generate_chain(chain, [])
    function = instance.loop.header.parent
    stored = [
        i.operands[0]
        for b in function.basic_blocks
        for i in b.instructions
        if isinstance(i, Store) and i.operands[1].name in ("one", "two")
    ]
    assert [_name(value) for value in stored] == ["%b", "%c"]


def test_chain_whose_links_read_its_source_is_generated() -> None:
    # The source %i may be poison where its nsw increment wraps, but the
    # values the links replace, %i + 1 and %i + 2 with nsw, are poison
    # there too, so the links are computed from %i.
    path = Path(__file__).parents[1] / "x86/loops/lsr_chain_poison_kept.ll"
    instance = _instance(path.read_text())
    processed: set[Instruction] = set()
    collect_uses(instance.recurrences, instance.cfg.positions(), processed)
    instance._collect_chains(processed)
    assert instance.chains
    instance.expander = Expander(
        instance.recurrences.manager, instance.dominators, instance.fresh_name
    )
    for chain in instance.chains:
        instance._generate_chain(chain, [])
    function = instance.loop.header.parent
    stored = [
        i.operands[0]
        for b in function.basic_blocks
        for i in b.instructions
        if isinstance(i, Store) and i.operands[1].name in ("one", "two")
    ]
    assert [_name(value) for value in stored] == ["%lsr.add", "%lsr.add1"]
