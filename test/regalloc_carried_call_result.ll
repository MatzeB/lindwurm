; Shootout/ackermann's Ack: the inner loop carries the result of the
; recursive call as its next y. The loop header's argument takes the call's
; result register RAX, which the back edge votes for as often as it runs,
; rather than RSI, where the entry edge has the parameter: no copy on the
; back edge, and `y - 1` for the call is a LEA into RSI. RAX stays live in
; the header, so the rare edge's `mov $1, %eax` keeps its block instead of
; running every round in front of the branch. The early return and the
; loop both want the parameter in RAX: one copy, hoisted out of the return's
; edge, serves both. regalloc_carried_call_result_check.ll runs it.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @Ack(i32 %m, i32 %n) {
entry:
  %m.zero = icmp eq i32 %m, 0
  br i1 %m.zero, label %done, label %loop

done:
  %y.done = phi i32 [ %n, %entry ], [ %y.next, %latch ]
  %r = add nsw i32 %y.done, 1
  ret i32 %r

loop:
  %y = phi i32 [ %y.next, %latch ], [ %n, %entry ]
  %x = phi i32 [ %x.next, %latch ], [ %m, %entry ]
  %y.zero = icmp eq i32 %y, 0
  br i1 %y.zero, label %latch, label %recurse

latch:
  %y.next = phi i32 [ %call, %recurse ], [ 1, %loop ]
  %x.next = add nsw i32 %x, -1
  %x.zero = icmp eq i32 %x.next, 0
  br i1 %x.zero, label %done, label %loop

recurse:
  %y.dec = add nsw i32 %y, -1
  %call = tail call i32 @Ack(i32 %x, i32 %y.dec)
  br label %latch
}
