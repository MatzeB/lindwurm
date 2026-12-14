; Every heuristic of LLVM's BranchProbabilityInfo, one branch each, for
; test/unit/test_branch_probability.py, which holds what
; `opt -passes='print<branch-prob>'` prints for them.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @work()
declare void @report() cold
declare void @fail() noreturn nounwind
declare i32 @strcmp(ptr, ptr)
declare i32 @__gxx_personality_v0(...)

define void @pointers(ptr %p, ptr %q) {
entry:
  %null = icmp eq ptr %p, null
  br i1 %null, label %a, label %b
a:
  call void @work()
  br label %b
b:
  %same = icmp ne ptr %p, %q
  br i1 %same, label %c, label %d
c:
  call void @work()
  br label %d
d:
  ret void
}

define void @zero(i32 %x) {
entry:
  %eq = icmp eq i32 %x, 0
  br i1 %eq, label %b1, label %b1
b1:
  %ne = icmp ne i32 %x, 0
  br i1 %ne, label %b2, label %s1
s1:
  call void @work()
  br label %b2
b2:
  %slt = icmp slt i32 %x, 0
  br i1 %slt, label %s2, label %b3
s2:
  call void @work()
  br label %b3
b3:
  %sgt = icmp sgt i32 %x, 0
  br i1 %sgt, label %s3, label %b4
s3:
  call void @work()
  br label %b4
b4:
  %lt1 = icmp slt i32 %x, 1
  br i1 %lt1, label %s4, label %b5
s4:
  call void @work()
  br label %b5
b5:
  %m1 = icmp eq i32 %x, -1
  br i1 %m1, label %s5, label %b6
s5:
  call void @work()
  br label %b6
b6:
  %nonneg = icmp sgt i32 %x, -1
  br i1 %nonneg, label %s6, label %b7
s6:
  call void @work()
  br label %b7
b7:
  %bit = and i32 %x, 8
  %clear = icmp eq i32 %bit, 0
  br i1 %clear, label %s7, label %b8
s7:
  call void @work()
  br label %b8
b8:
  %ult = icmp ult i32 %x, 0
  br i1 %ult, label %s8, label %done
s8:
  call void @work()
  br label %done
done:
  ret void
}

; `true` is 1 to LLVM, which it asks for before -1: an i1 compared with it for
; equality gets no heuristic.
define void @zero_bool(i1 %x) {
entry:
  %true = icmp eq i1 %x, true
  br i1 %true, label %a, label %b1
b1:
  %below = icmp slt i1 %x, true
  br i1 %below, label %a, label %b2
b2:
  %false = icmp eq i1 %x, false
  br i1 %false, label %a, label %b
a:
  call void @work()
  br label %b
b:
  ret void
}

define void @strings(ptr %a, ptr %b) {
entry:
  %r = call i32 @strcmp(ptr %a, ptr %b)
  %equal = icmp eq i32 %r, 7
  br i1 %equal, label %same, label %done
same:
  call void @work()
  br label %done
done:
  ret void
}

define void @floats(double %x, double %y) {
entry:
  %oeq = fcmp oeq double %x, %y
  br i1 %oeq, label %s1, label %b1
s1:
  call void @work()
  br label %b1
b1:
  %ueq = fcmp ueq double %x, %y
  br i1 %ueq, label %s2, label %b2
s2:
  call void @work()
  br label %b2
b2:
  %une = fcmp une double %x, %y
  br i1 %une, label %s3, label %b3
s3:
  call void @work()
  br label %b3
b3:
  %ord = fcmp ord double %x, %y
  br i1 %ord, label %s4, label %b4
s4:
  call void @work()
  br label %b4
b4:
  %uno = fcmp uno double %x, %y
  br i1 %uno, label %s5, label %b5
s5:
  call void @work()
  br label %b5
b5:
  %olt = fcmp olt double %x, %y
  br i1 %olt, label %s6, label %done
s6:
  call void @work()
  br label %done
done:
  ret void
}

define void @loops(i64 %n, ptr %p) {
entry:
  br label %header
header:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %element = getelementptr i64, ptr %p, i64 %i
  %value = load i64, ptr %element
  %found = icmp eq i64 %value, 42
  br i1 %found, label %done, label %latch
latch:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %header, label %done
done:
  ret void
}

define void @dead_ends(i32 %x, i32 %y, i32 %z, i32 %w) {
entry:
  %bad = icmp ugt i32 %x, 10
  br i1 %bad, label %trap, label %b1
trap:
  unreachable
b1:
  %fails = icmp ugt i32 %y, 10
  br i1 %fails, label %abort, label %b2
abort:
  call void @fail()
  unreachable
b2:
  %rare = icmp ugt i32 %z, 10
  br i1 %rare, label %cold, label %b3
cold:
  call void @report()
  br label %b3
b3:
  %far = icmp ugt i32 %w, 10
  br i1 %far, label %chain, label %done
chain:
  call void @work()
  br label %chain2
chain2:
  call void @fail()
  unreachable
done:
  ret void
}

define void @dead_loop(i32 %x, i32 %n) {
entry:
  %enter = icmp ugt i32 %x, 10
  br i1 %enter, label %loop, label %done
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  call void @work()
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, %n
  br i1 %more, label %loop, label %abort
abort:
  call void @fail()
  unreachable
done:
  ret void
}

define void @weights(i32 %x, i32 %y, i32 %z) {
entry:
  %likely = icmp ugt i32 %x, 10
  br i1 %likely, label %b1, label %s1, !prof !0
s1:
  call void @work()
  br label %b1
b1:
  %expected = icmp ugt i32 %y, 10
  br i1 %expected, label %s2, label %b2, !prof !1
s2:
  call void @work()
  br label %b2
b2:
  %capped = icmp ugt i32 %z, 10
  br i1 %capped, label %trap, label %b3, !prof !2
trap:
  unreachable
b3:
  switch i32 %x, label %d [
    i32 1, label %c1
    i32 2, label %c2
  ], !prof !3
c1:
  call void @work()
  br label %d
c2:
  call void @work()
  br label %d
d:
  ret void
}

define void @switches(i32 %x) {
entry:
  switch i32 %x, label %unreachable [
    i32 1, label %c1
    i32 2, label %c2
    i32 3, label %c2
  ]
c1:
  call void @work()
  br label %done
c2:
  call void @work()
  br label %done
unreachable:
  unreachable
done:
  ret void
}

define void @invokes() personality ptr @__gxx_personality_v0 {
entry:
  invoke void @work() to label %done unwind label %pad
pad:
  %landing = landingpad { ptr, i32 } cleanup
  resume { ptr, i32 } %landing
done:
  ret void
}

define void @counter(i32 %n) {
entry:
  br label %loop
loop:
  %count = phi i32 [ 0, %entry ], [ 0, %wrap ], [ %bumped, %loop ]
  %i = phi i32 [ 0, %entry ], [ %inext, %wrap ], [ %inext, %loop ]
  %bumped = add i32 %count, 1
  %inext = add i32 %i, 1
  %full = icmp sge i32 %bumped, 16
  br i1 %full, label %wrap, label %loop
wrap:
  %more = icmp ult i32 %inext, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

!0 = !{!"branch_weights", i32 2000, i32 1}
!1 = !{!"branch_weights", !"expected", i32 1, i32 2000}
!2 = !{!"branch_weights", i32 1000, i32 1}
!3 = !{!"branch_weights", i32 10, i32 30, i32 60}

; `strcmp` and the like as `calcZeroHeuristics()` finds them: a call whose
; type is its callee's (`getCalledFunction()`), by the callee's name alone.
; It ignores whether `getLibFunc()` accepts the prototype, so a variadic
; declaration, a wider result, a 32-bit size and an internal definition
; count too; a call of another type does not.
declare i32 @strncmp(...)
declare i64 @bcmp(ptr, ptr, i64)
declare i32 @memcmp(ptr, ptr, i32)

define internal i32 @strcasecmp(ptr %a, ptr %b) {
  ret i32 0
}

define void @library_calls(ptr %a, ptr %b) {
entry:
  %r1 = call i32 (ptr, ptr, ...) @strcmp(ptr %a, ptr %b)
  %c1 = icmp eq i32 %r1, 5
  br i1 %c1, label %b1, label %b2
b1:
  call void @work()
  br label %b2
b2:
  %r2 = call i32 (...) @strncmp(ptr %a, ptr %b, i64 4)
  %c2 = icmp eq i32 %r2, 5
  br i1 %c2, label %b3, label %b4
b3:
  call void @work()
  br label %b4
b4:
  %r3 = call i64 @bcmp(ptr %a, ptr %b, i64 4)
  %c3 = icmp ne i64 %r3, 5
  br i1 %c3, label %b5, label %b6
b5:
  call void @work()
  br label %b6
b6:
  %r4 = call i32 @memcmp(ptr %a, ptr %b, i32 4)
  %c4 = icmp eq i32 %r4, 5
  br i1 %c4, label %b7, label %b8
b7:
  call void @work()
  br label %b8
b8:
  %r5 = call i32 @strcasecmp(ptr %a, ptr %b)
  %c5 = icmp eq i32 %r5, 5
  br i1 %c5, label %b9, label %b10
b9:
  call void @work()
  br label %b10
b10:
  ret void
}

; `hasFnAttr()` reads the callee's attributes whatever the call's type:
; `dyn_cast<Function>(getCalledOperand())`, not `getCalledFunction()`.
declare i32 @fatalf(ptr, ptr) noreturn

define i32 @noreturn_call_type(i1 %c) {
entry:
  br i1 %c, label %fail, label %ok
fail:
  %r = call i32 (ptr, i32, ...) @fatalf(ptr null, i32 1)
  unreachable
ok:
  ret i32 0
}
