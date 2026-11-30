; For exit_copies_join_asm.mi: an inner loop whose second test leaves often
; for a join that wants another value than the first test's exit, so that
; exit's edge block holds a copy; the latch exit is rare. The copy block
; falls into the join, the latch exit jumps (doc/block_layout.md, "Loop
; compaction").
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i64 @walk(ptr %a, i64 %n) !prof !0 {
entry:
  br label %outer

outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %join ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %join ]
  %p = getelementptr inbounds i64, ptr %a, i64 %i
  %v = load i64, ptr %p, align 8
  br label %step

step:
  %x = phi i64 [ %v, %outer ], [ %x2, %latch ]
  %k = phi i64 [ 0, %outer ], [ %k.next, %latch ]
  %x1 = mul i64 %x, 3
  %c1 = icmp ugt i64 %x1, 1000
  br i1 %c1, label %step2, label %join, !prof !1

step2:
  %x2 = lshr i64 %x1, 1
  %c2 = icmp ugt i64 %x2, 7
  br i1 %c2, label %latch, label %join, !prof !2

latch:
  %k.next = add i64 %k, 1
  %more = icmp ult i64 %k.next, 64
  br i1 %more, label %step, label %join, !prof !3

join:
  %r = phi i64 [ %x1, %step ], [ %k, %step2 ], [ %x2, %latch ]
  %sum.next = add i64 %sum, %r
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %outer, !prof !4

exit:
  ret i64 %sum.next
}

!0 = !{!"function_entry_count", i64 1}
!1 = !{!"branch_weights", i32 990000000, i32 10000000}
!2 = !{!"branch_weights", i32 800000000, i32 200000000}
!3 = !{!"branch_weights", i32 1000000000, i32 1}
!4 = !{!"branch_weights", i32 1, i32 1000000000}
