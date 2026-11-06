; Remainders read only in their low bits through flagged truncations, as
; clang writes `x % 255` stored to a byte: before selection they become
; `x - (x / c) * c`, the product narrows to the demanded bits (`x + q`),
; and the truncations' flags go (combine.rem.demanded-low-bits).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @store_remainders(ptr %p, i64 %n) {
entry:
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %done, label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %x = trunc nuw nsw i64 %i to i32
  %r = urem i32 %x, 255
  %b = trunc nuw i32 %r to i8
  %q = getelementptr inbounds nuw i8, ptr %p, i64 %i
  store i8 %b, ptr %q, align 1
  %next = add nuw nsw i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done

done:
  ret void
}

define i8 @remainder_byte(i32 %x) {
  %r = urem i32 %x, 255
  %b = trunc nuw i32 %r to i8
  ret i8 %b
}

; The extension reads the truncation's 8 bits; with its nuw it could take
; the remainder's register as it is, which `x + q` is not.
define i32 @remainder_byte_extended(i32 %x) {
  %r = urem i32 %x, 255
  %b = trunc nuw i32 %r to i8
  %e = zext i8 %b to i32
  ret i32 %e
}

define i16 @remainder_half(i32 %x) {
  %r = urem i32 %x, 65535
  %h = trunc nuw i32 %r to i16
  ret i16 %h
}

define i8 @remainder_byte64(i64 %x) {
  %r = urem i64 %x, 255
  %b = trunc nuw i64 %r to i8
  ret i8 %b
}
