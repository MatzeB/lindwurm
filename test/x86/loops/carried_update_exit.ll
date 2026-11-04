; A materialized update feeds the backedge and a calculation used at exit.
; Rebuilding that calculation from the old value overlaps both lifetimes.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @post_increment_exit(ptr %data, i64 %limit) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %p = getelementptr i64, ptr %data, i64 %i
  store volatile i64 %i, ptr %p, align 8
  %next = add i64 %i, 4
  %exit_value = add i64 %next, 1
  %done = icmp eq i64 %next, %limit
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %exit_value
}

; Scalar register-width arithmetic, without assumptions that suppress wrapping.
define i32 @post_increment_exit32(ptr %out, i32 %limit) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  store volatile i32 %i, ptr %out, align 4
  %next = add i32 %i, 4
  %exit_value = add i32 %next, 1
  %done = icmp eq i32 %next, %limit
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %exit_value
}

define i64 @descending_exit(ptr %out, i64 %start, i64 %limit) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  store volatile i64 %i, ptr %out, align 8
  %next = add i64 %i, -4
  %exit_value = add i64 %next, -3
  %done = icmp eq i64 %next, %limit
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %exit_value
}

define i8 @wrapping_exit(ptr %out, i8 %start, i8 %limit) {
entry:
  br label %loop
loop:
  %i = phi i8 [ %start, %entry ], [ %next, %loop ]
  store volatile i8 %i, ptr %out, align 1
  %next = add i8 %i, 4
  %exit_value = add i8 %next, 1
  %done = icmp eq i8 %next, %limit
  br i1 %done, label %exit, label %loop
exit:
  ret i8 %exit_value
}

; This exit really needs the old value. The live-range overlap must remain.
define i64 @old_value_exit(ptr %out, i64 %limit) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  store volatile i64 %i, ptr %out, align 8
  %next = add i64 %i, 4
  %done = icmp eq i64 %next, %limit
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %i
}

; No recurrence: combining constants still serves ordinary shared arithmetic.
define i64 @ordinary_nested(ptr %out, i64 %value) {
  %inner = add i64 %value, 4
  store i64 %inner, ptr %out, align 8
  %outer = add i64 %inner, 1
  ret i64 %outer
}

; The inner result feeds a different argument than the one it increments.
define i64 @different_carried_argument(ptr %out, i64 %limit) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next_i, %loop ]
  %j = phi i64 [ 0, %entry ], [ %next_j, %loop ]
  store volatile i64 %j, ptr %out, align 8
  %next_i = add i64 %i, 8
  %next_j = add i64 %i, 4
  %exit_value = add i64 %next_j, 1
  %done = icmp eq i64 %next_i, %limit
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %exit_value
}

; Complete cancellation still exposes the old value rather than adding work.
define i64 @cancelled_exit(ptr %out, i64 %limit) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  store volatile i64 %i, ptr %out, align 8
  %next = add i64 %i, 4
  %exit_value = add i64 %next, -4
  %done = icmp eq i64 %next, %limit
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %exit_value
}

; The branch does not need next. Keep the option to compute it on the backedge.
define i64 @untested_exit(ptr %out, i1 %again) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  store volatile i64 %i, ptr %out, align 8
  %next = add i64 %i, 4
  %exit_value = add i64 %next, 1
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %exit_value
}
