target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; A loop around a jump table, like folly's PartialLoadUnalignedSwitch: each
; case loads a different width and goes to the latch, which branches back
; to the table.
define i64 @partial(ptr %p, i64 %n) {
entry:
  %none = icmp eq i64 %n, 0
  br i1 %none, label %out, label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %acc = phi i64 [ 0, %entry ], [ %acc.next, %latch ]
  %k = and i64 %i, 7
  %q = getelementptr inbounds i8, ptr %p, i64 %k
  switch i64 %k, label %w0 [
    i64 1, label %w1
    i64 2, label %w2
    i64 3, label %w3
    i64 4, label %w4
    i64 5, label %w5
    i64 6, label %w6
    i64 7, label %w7
  ]

w0:
  br label %latch
w1:
  %b1 = load i8, ptr %q, align 1
  %v1 = zext i8 %b1 to i64
  br label %latch
w2:
  %b2 = load i16, ptr %q, align 1
  %v2 = zext i16 %b2 to i64
  br label %latch
w3:
  %b3 = load i16, ptr %q, align 1
  %q3 = getelementptr inbounds i8, ptr %q, i64 2
  %c3 = load i8, ptr %q3, align 1
  %x3 = zext i16 %b3 to i64
  %y3 = zext i8 %c3 to i64
  %z3 = shl i64 %y3, 16
  %v3 = or i64 %x3, %z3
  br label %latch
w4:
  %b4 = load i32, ptr %q, align 1
  %v4 = zext i32 %b4 to i64
  br label %latch
w5:
  %b5 = load i32, ptr %q, align 1
  %q5 = getelementptr inbounds i8, ptr %q, i64 4
  %c5 = load i8, ptr %q5, align 1
  %x5 = zext i32 %b5 to i64
  %y5 = zext i8 %c5 to i64
  %z5 = shl i64 %y5, 32
  %v5 = or i64 %x5, %z5
  br label %latch
w6:
  %b6 = load i32, ptr %q, align 1
  %q6 = getelementptr inbounds i8, ptr %q, i64 4
  %c6 = load i16, ptr %q6, align 1
  %x6 = zext i32 %b6 to i64
  %y6 = zext i16 %c6 to i64
  %z6 = shl i64 %y6, 32
  %v6 = or i64 %x6, %z6
  br label %latch
w7:
  %b7 = load i64, ptr %q, align 1
  %v7 = lshr i64 %b7, 8
  br label %latch

latch:
  %v = phi i64 [ 0, %w0 ], [ %v1, %w1 ], [ %v2, %w2 ], [ %v3, %w3 ], [ %v4, %w4 ], [ %v5, %w5 ], [ %v6, %w6 ], [ %v7, %w7 ]
  %acc.next = add i64 %acc, %v
  %i.next = add i64 %i, 1
  %again = icmp ult i64 %i.next, %n
  br i1 %again, label %loop, label %out

out:
  %r = phi i64 [ 0, %entry ], [ %acc.next, %latch ]
  ret i64 %r
}
