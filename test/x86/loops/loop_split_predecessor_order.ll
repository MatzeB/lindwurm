; A shared exit needs a dedicated loop exit and an LCSSA phi. Rewiring the
; header and right edges must preserve their order regardless of block hashes.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128"

define i32 @f(i1 %outside, i1 %first, i1 %second) {
entry:
  br i1 %outside, label %exit, label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %latch]
  %next = add i32 %i, 1
  br i1 %first, label %exit, label %right
right:
  br i1 %second, label %exit, label %latch
latch:
  br label %loop
exit:
  %value = phi i32 [0, %entry], [%next, %loop], [%next, %right]
  ret i32 %value
}
