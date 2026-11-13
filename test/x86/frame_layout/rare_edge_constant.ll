; A count that restarts at one where its argument is zero, which the
; profile says is rare, and otherwise comes from a call: the one is the
; constant of the rare edge and of the loop behind it, where allocation
; makes it again after each call. The definition left in the entry goes
; into the edge's block instead of running in front of every call.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @next(i32, i32)

define i32 @count(i32 %kind, i32 %from) {
entry:
  %rounds = add nsw i32 %kind, -1
  %first = icmp eq i32 %from, 0
  br i1 %first, label %start, label %called, !prof !0

called:
  %lower = add nsw i32 %from, -1
  %got = tail call i32 @next(i32 %kind, i32 %lower)
  br label %start

start:
  %value = phi i32 [ %got, %called ], [ 1, %entry ]
  %none = icmp eq i32 %rounds, 0
  br i1 %none, label %exit, label %loop, !prof !1

loop:
  %current = phi i32 [ %joined, %latch ], [ %value, %start ]
  %left = phi i32 [ %left.next, %latch ], [ %rounds, %start ]
  %left.next = add nsw i32 %left, -1
  %zero = icmp eq i32 %current, 0
  br i1 %zero, label %latch, label %again, !prof !0

again:
  %below = add nsw i32 %current, -1
  %more = tail call i32 @next(i32 %left, i32 %below)
  br label %latch

latch:
  %joined = phi i32 [ %more, %again ], [ 1, %loop ]
  %last = icmp eq i32 %left.next, 0
  br i1 %last, label %exit, label %loop, !prof !1

exit:
  %result = phi i32 [ %value, %start ], [ %joined, %latch ]
  %plus = add nsw i32 %result, 1
  ret i32 %plus
}

!0 = !{!"branch_weights", i32 1, i32 10000}
!1 = !{!"branch_weights", i32 10000, i32 1}
