; Integer min/max wider than a register: llvm.smin/smax/umin/umax expand to
; a comparison and a select, which wide integer legalization splits into
; halves. Folly's ExceptionWrapperTest, File and FmtUtilityTest reach them
; at i128. minmax_wide_check.ll calls these with values whose order the
; high or only the low half decides.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i128 @smin128(i128 %a, i128 %b) {
  %r = call i128 @llvm.smin.i128(i128 %a, i128 %b)
  ret i128 %r
}

define i128 @smax128(i128 %a, i128 %b) {
  %r = call i128 @llvm.smax.i128(i128 %a, i128 %b)
  ret i128 %r
}

define i128 @umin128(i128 %a, i128 %b) {
  %r = call i128 @llvm.umin.i128(i128 %a, i128 %b)
  ret i128 %r
}

define i128 @umax128(i128 %a, i128 %b) {
  %r = call i128 @llvm.umax.i128(i128 %a, i128 %b)
  ret i128 %r
}

; A constant operand stays visible as an immediate in each half.
define i128 @umin128_limit(i128 %a) {
  %r = call i128 @llvm.umin.i128(i128 %a, i128 18446744073709551616)
  ret i128 %r
}

define i128 @smax128_zero(i128 %a) {
  %r = call i128 @llvm.smax.i128(i128 %a, i128 0)
  ret i128 %r
}

define void @umax128_memory(ptr %p, ptr %q) {
  %a = load i128, ptr %p, align 16
  %b = load i128, ptr %q, align 16
  %r = call i128 @llvm.umax.i128(i128 %a, i128 %b)
  store i128 %r, ptr %p, align 16
  ret void
}

define i65 @smin65(i65 %a, i65 %b) {
  %r = call i65 @llvm.smin.i65(i65 %a, i65 %b)
  ret i65 %r
}

define i256 @umax256(i256 %a, i256 %b) {
  %r = call i256 @llvm.umax.i256(i256 %a, i256 %b)
  ret i256 %r
}

declare i128 @llvm.smin.i128(i128, i128)
declare i128 @llvm.smax.i128(i128, i128)
declare i128 @llvm.umin.i128(i128, i128)
declare i128 @llvm.umax.i128(i128, i128)
declare i65 @llvm.smin.i65(i65, i65)
declare i256 @llvm.umax.i256(i256, i256)
