; llvm.is.fpclass as clang makes it: isinf or zero (miniGMG), not a positive
; normal or subnormal (tramp3d), +0.0 (gs), and a NaN of one kind.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i1 @inf_or_zero(double %x) {
  %r = call i1 @llvm.is.fpclass.f64(double %x, i32 612)
  ret i1 %r
}

define i1 @not_positive(double %x) {
  %r = call i1 @llvm.is.fpclass.f64(double %x, i32 639)
  ret i1 %r
}

define i1 @positive_zero(float %x) {
  %r = call i1 @llvm.is.fpclass.f32(float %x, i32 64)
  ret i1 %r
}

define i1 @signaling_nan(float %x) {
  %r = call i1 @llvm.is.fpclass.f32(float %x, i32 1)
  ret i1 %r
}

declare i1 @llvm.is.fpclass.f64(double, i32)
declare i1 @llvm.is.fpclass.f32(float, i32)
