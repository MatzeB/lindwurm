; A hot loop with little register demand and a rare path, four conditions
; deep, that keeps twelve values live at once. The loop's peak pressure is
; on that rare path: the callee-saved values the function has to return
; must not be stored at the loop entry and restored at its exit on every
; call, for registers the hot path never needs. The `!prof` weights say how
; rare the path is, as `__builtin_expect` would: by the static heuristics
; alone, four comparisons with arbitrary constants are 50/50 each.
target triple = "x86_64-unknown-linux-gnu"

define i64 @loop_cold_pressure(ptr %p, i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %acc = phi i64 [ 0, %entry ], [ %acc.next, %latch ]
  %q = getelementptr i64, ptr %p, i64 %i
  %v = load i64, ptr %q
  %acc.next = add i64 %acc, %v
  %rare1 = icmp eq i64 %v, 12345
  br i1 %rare1, label %check2, label %latch, !prof !0

check2:
  %w = load i64, ptr %p
  %rare2 = icmp eq i64 %w, 1
  br i1 %rare2, label %check3, label %latch, !prof !0

check3:
  %c3p = getelementptr i64, ptr %p, i64 1
  %x = load i64, ptr %c3p
  %rare3 = icmp eq i64 %x, 2
  br i1 %rare3, label %check4, label %latch, !prof !0

check4:
  %c4p = getelementptr i64, ptr %p, i64 2
  %y = load i64, ptr %c4p
  %rare4 = icmp eq i64 %y, 3
  br i1 %rare4, label %cold, label %latch, !prof !0

cold:
  %p0 = getelementptr i64, ptr %p, i64 0
  %a0 = load i64, ptr %p0
  %p1 = getelementptr i64, ptr %p, i64 1
  %a1 = load i64, ptr %p1
  %p2 = getelementptr i64, ptr %p, i64 2
  %a2 = load i64, ptr %p2
  %p3 = getelementptr i64, ptr %p, i64 3
  %a3 = load i64, ptr %p3
  %p4 = getelementptr i64, ptr %p, i64 4
  %a4 = load i64, ptr %p4
  %p5 = getelementptr i64, ptr %p, i64 5
  %a5 = load i64, ptr %p5
  %p6 = getelementptr i64, ptr %p, i64 6
  %a6 = load i64, ptr %p6
  %p7 = getelementptr i64, ptr %p, i64 7
  %a7 = load i64, ptr %p7
  %p8 = getelementptr i64, ptr %p, i64 8
  %a8 = load i64, ptr %p8
  %p9 = getelementptr i64, ptr %p, i64 9
  %a9 = load i64, ptr %p9
  %p10 = getelementptr i64, ptr %p, i64 10
  %a10 = load i64, ptr %p10
  %p11 = getelementptr i64, ptr %p, i64 11
  %a11 = load i64, ptr %p11
  %o0 = getelementptr i64, ptr %p, i64 100
  store i64 %a11, ptr %o0
  %o1 = getelementptr i64, ptr %p, i64 101
  store i64 %a10, ptr %o1
  %o2 = getelementptr i64, ptr %p, i64 102
  store i64 %a9, ptr %o2
  %o3 = getelementptr i64, ptr %p, i64 103
  store i64 %a8, ptr %o3
  %o4 = getelementptr i64, ptr %p, i64 104
  store i64 %a7, ptr %o4
  %o5 = getelementptr i64, ptr %p, i64 105
  store i64 %a6, ptr %o5
  %o6 = getelementptr i64, ptr %p, i64 106
  store i64 %a5, ptr %o6
  %o7 = getelementptr i64, ptr %p, i64 107
  store i64 %a4, ptr %o7
  %o8 = getelementptr i64, ptr %p, i64 108
  store i64 %a3, ptr %o8
  %o9 = getelementptr i64, ptr %p, i64 109
  store i64 %a2, ptr %o9
  %o10 = getelementptr i64, ptr %p, i64 110
  store i64 %a1, ptr %o10
  %o11 = getelementptr i64, ptr %p, i64 111
  store i64 %a0, ptr %o11
  br label %latch

latch:
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %acc.next
}

!0 = !{!"branch_weights", i32 1, i32 2000}
