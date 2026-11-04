; Direct SSA queries, before any strength reduction or simplification.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i32 @commuted_step(i32 %start, i32 %limit) {
entry:
  br label %loop
loop:
  %i = phi i32 [ %start, %entry ], [ %next, %loop ]
  %next = add i32 4, %i
  %done = icmp eq i32 %next, %limit
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %next
}

define i64 @zero_step(i64 %start, i64 %limit) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add i64 %i, 0
  %done = icmp eq i64 %next, %limit
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %next
}

define i64 @variable_step(i64 %start, i64 %step, i64 %limit) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add i64 %i, %step
  %done = icmp eq i64 %next, %limit
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %next
}

define <2 x i32> @vector_step(<2 x i32> %start, i1 %again) {
entry:
  br label %loop
loop:
  %i = phi <2 x i32> [ %start, %entry ], [ %next, %loop ]
  %next = add <2 x i32> %i, <i32 4, i32 4>
  br i1 %again, label %loop, label %exit
exit:
  ret <2 x i32> %next
}

; A carried update alone need not execute on an exit with an independent test.
define i64 @untested_step(i64 %start, i1 %again) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add i64 %i, 4
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %next
}
