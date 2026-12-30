target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Each function takes two i64 and returns one, so that the checker calls
; them all alike: three-way compares and saturating left shifts.

declare i128 @llvm.sshl.sat.i128(i128, i128)
declare i128 @llvm.ushl.sat.i128(i128, i128)
declare i32 @llvm.sshl.sat.i32(i32, i32)
declare i32 @llvm.ushl.sat.i32(i32, i32)
declare i64 @llvm.sshl.sat.i64(i64, i64)
declare i64 @llvm.ushl.sat.i64(i64, i64)
declare i8 @llvm.scmp.i8.i128(i128, i128)
declare i8 @llvm.scmp.i8.i33(i33, i33)
declare i8 @llvm.scmp.i8.i64(i64, i64)
declare i8 @llvm.scmp.i8.i8(i8, i8)
declare i8 @llvm.sshl.sat.i8(i8, i8)
declare i8 @llvm.ucmp.i8.i128(i128, i128)
declare i8 @llvm.ucmp.i8.i33(i33, i33)
declare i8 @llvm.ucmp.i8.i64(i64, i64)
declare i8 @llvm.ucmp.i8.i8(i8, i8)
declare i8 @llvm.ushl.sat.i8(i8, i8)

define i64 @scmp_8(i64 %a, i64 %b) {
  %x = trunc i64 %a to i8
  %y = trunc i64 %b to i8
  %r = call i8 @llvm.scmp.i8.i8(i8 %x, i8 %y)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @scmp_33(i64 %a, i64 %b) {
  %x = trunc i64 %a to i33
  %y = trunc i64 %b to i33
  %r = call i8 @llvm.scmp.i8.i33(i33 %x, i33 %y)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @scmp_64(i64 %a, i64 %b) {
  %x = add i64 %a, 0
  %y = add i64 %b, 0
  %r = call i8 @llvm.scmp.i8.i64(i64 %x, i64 %y)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @scmp_128(i64 %a, i64 %b) {
  %x0 = sext i64 %a to i128
  %x1 = shl i128 %x0, 3
  %x = xor i128 %x1, 5
  %y0 = sext i64 %b to i128
  %y1 = shl i128 %y0, 3
  %y = xor i128 %y1, 5
  %r = call i8 @llvm.scmp.i8.i128(i128 %x, i128 %y)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @ucmp_8(i64 %a, i64 %b) {
  %x = trunc i64 %a to i8
  %y = trunc i64 %b to i8
  %r = call i8 @llvm.ucmp.i8.i8(i8 %x, i8 %y)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @ucmp_33(i64 %a, i64 %b) {
  %x = trunc i64 %a to i33
  %y = trunc i64 %b to i33
  %r = call i8 @llvm.ucmp.i8.i33(i33 %x, i33 %y)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @ucmp_64(i64 %a, i64 %b) {
  %x = add i64 %a, 0
  %y = add i64 %b, 0
  %r = call i8 @llvm.ucmp.i8.i64(i64 %x, i64 %y)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @ucmp_128(i64 %a, i64 %b) {
  %x0 = sext i64 %a to i128
  %x1 = shl i128 %x0, 3
  %x = xor i128 %x1, 5
  %y0 = sext i64 %b to i128
  %y1 = shl i128 %y0, 3
  %y = xor i128 %y1, 5
  %r = call i8 @llvm.ucmp.i8.i128(i128 %x, i128 %y)
  %e = sext i8 %r to i64
  ret i64 %e
}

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
