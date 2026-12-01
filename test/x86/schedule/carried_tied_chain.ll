; A CRC loop unrolled four times: the accumulator passes through a chain of
; `shl` and `xor` that overwrite it in place, and each step also reads it
; for the table index with `shr`. With the `shr` read first at every step,
; the accumulator keeps one register and the back edge needs no copy.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @crc(ptr %p, i64 %n, ptr %table, i64 %init) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %crc = phi i64 [ %init, %entry ], [ %c3, %loop ]
  %q = getelementptr i8, ptr %p, i64 %i
  %bp0 = getelementptr i8, ptr %q, i64 0
  %b0 = load i8, ptr %bp0
  %hi0 = lshr i64 %crc, 24
  %h80 = trunc i64 %hi0 to i8
  %x0 = xor i8 %h80, %b0
  %idx0 = zext i8 %x0 to i64
  %tp0 = getelementptr i64, ptr %table, i64 %idx0
  %t0 = load i64, ptr %tp0
  %sh0 = shl i64 %crc, 8
  %c0 = xor i64 %sh0, %t0
  %bp1 = getelementptr i8, ptr %q, i64 1
  %b1 = load i8, ptr %bp1
  %hi1 = lshr i64 %c0, 24
  %h81 = trunc i64 %hi1 to i8
  %x1 = xor i8 %h81, %b1
  %idx1 = zext i8 %x1 to i64
  %tp1 = getelementptr i64, ptr %table, i64 %idx1
  %t1 = load i64, ptr %tp1
  %sh1 = shl i64 %c0, 8
  %c1 = xor i64 %sh1, %t1
  %bp2 = getelementptr i8, ptr %q, i64 2
  %b2 = load i8, ptr %bp2
  %hi2 = lshr i64 %c1, 24
  %h82 = trunc i64 %hi2 to i8
  %x2 = xor i8 %h82, %b2
  %idx2 = zext i8 %x2 to i64
  %tp2 = getelementptr i64, ptr %table, i64 %idx2
  %t2 = load i64, ptr %tp2
  %sh2 = shl i64 %c1, 8
  %c2 = xor i64 %sh2, %t2
  %bp3 = getelementptr i8, ptr %q, i64 3
  %b3 = load i8, ptr %bp3
  %hi3 = lshr i64 %c2, 24
  %h83 = trunc i64 %hi3 to i8
  %x3 = xor i8 %h83, %b3
  %idx3 = zext i8 %x3 to i64
  %tp3 = getelementptr i64, ptr %table, i64 %idx3
  %t3 = load i64, ptr %tp3
  %sh3 = shl i64 %c2, 8
  %c3 = xor i64 %sh3, %t3
  %i.next = add i64 %i, 4
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %c3
}
