; Steps added one at a time, as an unrolled loop leaves them once its
; other readers took their multiples of the step elsewhere: one addition
; of a multiple instead of the chain.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; x + 8 * step is one LEA.
define i32 @eight(i32 %x, i32 %step) {
  %a = add i32 %x, %step
  %b = add i32 %a, %step
  %c = add i32 %b, %step
  %d = add i32 %c, %step
  %e = add i32 %d, %step
  %f = add i32 %e, %step
  %g = add i32 %f, %step
  %h = add i32 %g, %step
  ret i32 %h
}

; The step on either side, and a multiple already there: x + 7 * step.
define i64 @seven(i64 %x, i64 %step) {
  %twice = shl i64 %step, 1
  %a = add i64 %twice, %x
  %b = add i64 %step, %a
  %triple = mul i64 %step, 3
  %c = add i64 %b, %triple
  %d = add i64 %c, %step
  ret i64 %d
}

; x - 3 * step.
define i64 @down(i64 %x, i64 %step) {
  %a = sub i64 %x, %step
  %b = sub i64 %a, %step
  %c = sub i64 %b, %step
  ret i64 %c
}

; A sum something else reads stays, and the chain starts behind it.
define i64 @read(i64 %x, i64 %step, ptr %out) {
  %a = add i64 %x, %step
  store i64 %a, ptr %out, align 8
  %b = add i64 %a, %step
  %c = add i64 %b, %step
  ret i64 %c
}

; The table walk of an unrolled loop: every lookup has its own multiple of
; the step, and the position of the next round is one addition.
define i32 @walk(ptr %table, i32 %start, i32 %step, i32 %rounds) {
entry:
  br label %loop

loop:
  %x = phi i32 [ %start, %entry ], [ %x4, %loop ]
  %left = phi i32 [ %rounds, %entry ], [ %left.next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum4, %loop ]
  %i0 = lshr i32 %x, 16
  %z0 = zext i32 %i0 to i64
  %p0 = getelementptr inbounds i8, ptr %table, i64 %z0
  %b0 = load i8, ptr %p0, align 1
  %e0 = zext i8 %b0 to i32
  %sum1 = add i32 %sum, %e0
  %x1 = add i32 %x, %step
  %i1 = lshr i32 %x1, 16
  %z1 = zext i32 %i1 to i64
  %p1 = getelementptr inbounds i8, ptr %table, i64 %z1
  %b1 = load i8, ptr %p1, align 1
  %e1 = zext i8 %b1 to i32
  %sum2 = add i32 %sum1, %e1
  %x2 = add i32 %x1, %step
  %i2 = lshr i32 %x2, 16
  %z2 = zext i32 %i2 to i64
  %p2 = getelementptr inbounds i8, ptr %table, i64 %z2
  %b2 = load i8, ptr %p2, align 1
  %e2 = zext i8 %b2 to i32
  %sum3 = add i32 %sum2, %e2
  %x3 = add i32 %x2, %step
  %i3 = lshr i32 %x3, 16
  %z3 = zext i32 %i3 to i64
  %p3 = getelementptr inbounds i8, ptr %table, i64 %z3
  %b3 = load i8, ptr %p3, align 1
  %e3 = zext i8 %b3 to i32
  %sum4 = add i32 %sum3, %e3
  %x4 = add i32 %x3, %step
  %left.next = add i32 %left, -1
  %done = icmp eq i32 %left.next, 0
  br i1 %done, label %exit, label %loop

exit:
  ret i32 %sum4
}
