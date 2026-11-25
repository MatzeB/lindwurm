; Strength reduction describes the operands of each exit test of a loop,
; and describing a value first ranks its terms (LoopRecurrences.rank()).
; This loop exits from the header and from the latch: visiting the loop's
; blocks as a set let addresses choose which test came first, and with it
; the order of %m and %n in the sums of the plan.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @two_exits(i32 %n, ptr %p) {
entry:
  %m = load i32, ptr %p, align 4
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %latch ]
  %empty = icmp eq i32 %m, 0
  br i1 %empty, label %latch, label %done

done:
  ret void

latch:
  %i.next = add i32 %i, 1
  %rest = sub i32 %n, %m
  %all = add i32 %n, 0
  %bound = call i32 @llvm.umin.i32(i32 %rest, i32 %all)
  %last = icmp eq i32 %i, %bound
  br i1 false, label %out, label %loop

out:
  ret void
}

declare i32 @llvm.umin.i32(i32, i32)
