target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Each function takes two i64 and returns one, so that the checker calls
; them all alike: signed saturating sums and differences of every width,
; narrow ones promoted to 32 bits, a difference from zero, and an operand
; that a load sign-extends.

define i64 @sadd8(i64 %a, i64 %b) {
  %x = trunc i64 %a to i8
  %y = trunc i64 %b to i8
  %r = call i8 @llvm.sadd.sat.i8(i8 %x, i8 %y)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @sadd16(i64 %a, i64 %b) {
  %x = trunc i64 %a to i16
  %y = trunc i64 %b to i16
  %r = call i16 @llvm.sadd.sat.i16(i16 %x, i16 %y)
  %e = sext i16 %r to i64
  ret i64 %e
}

define i64 @sadd32(i64 %a, i64 %b) {
  %x = trunc i64 %a to i32
  %y = trunc i64 %b to i32
  %r = call i32 @llvm.sadd.sat.i32(i32 %x, i32 %y)
  %e = sext i32 %r to i64
  ret i64 %e
}

define i64 @sadd64(i64 %a, i64 %b) {
  %r = call i64 @llvm.sadd.sat.i64(i64 %a, i64 %b)
  ret i64 %r
}

define i64 @ssub8(i64 %a, i64 %b) {
  %x = trunc i64 %a to i8
  %y = trunc i64 %b to i8
  %r = call i8 @llvm.ssub.sat.i8(i8 %x, i8 %y)
  %e = sext i8 %r to i64
  ret i64 %e
}

define i64 @ssub16(i64 %a, i64 %b) {
  %x = trunc i64 %a to i16
  %y = trunc i64 %b to i16
  %r = call i16 @llvm.ssub.sat.i16(i16 %x, i16 %y)
  %e = sext i16 %r to i64
  ret i64 %e
}

define i64 @ssub32(i64 %a, i64 %b) {
  %x = trunc i64 %a to i32
  %y = trunc i64 %b to i32
  %r = call i32 @llvm.ssub.sat.i32(i32 %x, i32 %y)
  %e = sext i32 %r to i64
  ret i64 %e
}

define i64 @ssub64(i64 %a, i64 %b) {
  %r = call i64 @llvm.ssub.sat.i64(i64 %a, i64 %b)
  ret i64 %r
}

define i64 @negate16(i64 %a, i64 %b) {
  %y = trunc i64 %b to i16
  %r = call i16 @llvm.ssub.sat.i16(i16 0, i16 %y)
  %e = sext i16 %r to i64
  ret i64 %e
}

define i64 @loaded16(i64 %a, i64 %b) {
  %slot = alloca i16
  %x = trunc i64 %a to i16
  store volatile i16 %x, ptr %slot
  %l = load volatile i16, ptr %slot
  %y = trunc i64 %b to i16
  %r = call i16 @llvm.sadd.sat.i16(i16 %l, i16 %y)
  %e = zext i16 %r to i64
  ret i64 %e
}
declare i8 @llvm.sadd.sat.i8(i8, i8)
declare i16 @llvm.sadd.sat.i16(i16, i16)
declare i32 @llvm.sadd.sat.i32(i32, i32)
declare i64 @llvm.sadd.sat.i64(i64, i64)
declare i8 @llvm.ssub.sat.i8(i8, i8)
declare i16 @llvm.ssub.sat.i16(i16, i16)
declare i32 @llvm.ssub.sat.i32(i32, i32)
declare i64 @llvm.ssub.sat.i64(i64, i64)
