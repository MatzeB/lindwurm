; The loop runs to `zext (max (%n + 1, 3))`, written as a `select` with an
; `add nuw`. The analysis takes the select for a maximum though its two
; constants are different objects, and the exit test keeps reading the
; bound the preheader computes, as LLVM's expander finds it by its SCEV:
; an expansion would lack the `nuw` and duplicate the add, compare, select
; and extension.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i32 @count_up(ptr %table, i32 %n) {
entry:
  %small = icmp slt i32 %n, 2
  br i1 %small, label %exit, label %preheader

preheader:
  %n1 = add nuw i32 %n, 1
  %above = icmp sgt i32 %n1, 3
  %max = select i1 %above, i32 %n1, i32 3
  %bound = zext i32 %max to i64
  br label %loop

loop:
  %i = phi i64 [ 2, %preheader ], [ %i.next, %loop ]
  %sum = phi i32 [ 0, %preheader ], [ %sum.next, %loop ]
  %slot = getelementptr inbounds i32, ptr %table, i64 %i
  %x = load i32, ptr %slot, align 4
  %sum.next = add i32 %sum, %x
  %i.next = add nuw nsw i64 %i, 1
  %done = icmp eq i64 %i.next, %bound
  br i1 %done, label %exit, label %loop

exit:
  %result = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  ret i32 %result
}
