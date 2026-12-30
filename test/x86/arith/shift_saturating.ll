target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Saturating left shifts of i8, i32, i64 and i128, each taking two i64 and
; returning one for the checker.

declare i8 @llvm.ushl.sat.i8(i8, i8)
declare i32 @llvm.ushl.sat.i32(i32, i32)
declare i64 @llvm.ushl.sat.i64(i64, i64)
declare i128 @llvm.ushl.sat.i128(i128, i128)
declare i8 @llvm.sshl.sat.i8(i8, i8)
declare i32 @llvm.sshl.sat.i32(i32, i32)
declare i64 @llvm.sshl.sat.i64(i64, i64)
declare i128 @llvm.sshl.sat.i128(i128, i128)

define i64 @ushl_sat_8(i64 %a, i64 %b) {
  %x = trunc i64 %a to i8
  %m = and i64 %b, 7
  %s = trunc i64 %m to i8
  %r = call i8 @llvm.ushl.sat.i8(i8 %x, i8 %s)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @ushl_sat_32(i64 %a, i64 %b) {
  %x = trunc i64 %a to i32
  %m = and i64 %b, 31
  %s = trunc i64 %m to i32
  %r = call i32 @llvm.ushl.sat.i32(i32 %x, i32 %s)
  %e = sext i32 %r to i64
  ret i64 %e
}

define i64 @ushl_sat_64(i64 %a, i64 %b) {
  %x = add i64 %a, 0
  %m = and i64 %b, 63
  %s = add i64 %m, 0
  %r = call i64 @llvm.ushl.sat.i64(i64 %x, i64 %s)
  ret i64 %r
}

define i64 @ushl_sat_128(i64 %a, i64 %b) {
  %x0 = sext i64 %a to i128
  %x1 = shl i128 %x0, 3
  %x = xor i128 %x1, 5
  %m = and i64 %b, 127
  %s = zext i64 %m to i128
  %r = call i128 @llvm.ushl.sat.i128(i128 %x, i128 %s)
  %h = lshr i128 %r, 64
  %hh = trunc i128 %h to i64
  %l = trunc i128 %r to i64
  %t = mul i64 %hh, 3
  %e = add i64 %t, %l
  ret i64 %e
}

define i64 @sshl_sat_8(i64 %a, i64 %b) {
  %x = trunc i64 %a to i8
  %m = and i64 %b, 7
  %s = trunc i64 %m to i8
  %r = call i8 @llvm.sshl.sat.i8(i8 %x, i8 %s)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @sshl_sat_32(i64 %a, i64 %b) {
  %x = trunc i64 %a to i32
  %m = and i64 %b, 31
  %s = trunc i64 %m to i32
  %r = call i32 @llvm.sshl.sat.i32(i32 %x, i32 %s)
  %e = sext i32 %r to i64
  ret i64 %e
}

define i64 @sshl_sat_64(i64 %a, i64 %b) {
  %x = add i64 %a, 0
  %m = and i64 %b, 63
  %s = add i64 %m, 0
  %r = call i64 @llvm.sshl.sat.i64(i64 %x, i64 %s)
  ret i64 %r
}

define i64 @sshl_sat_128(i64 %a, i64 %b) {
  %x0 = sext i64 %a to i128
  %x1 = shl i128 %x0, 3
  %x = xor i128 %x1, 5
  %m = and i64 %b, 127
  %s = zext i64 %m to i128
  %r = call i128 @llvm.sshl.sat.i128(i128 %x, i128 %s)
  %h = lshr i128 %r, 64
  %hh = trunc i128 %h to i64
  %l = trunc i128 %r to i64
  %t = mul i64 %hh, 3
  %e = add i64 %t, %l
  ret i64 %e
}
