; Element-wise intrinsics on vectors the target scalarizes become one call of
; the scalar intrinsic per lane, which scalar lowering then selects.
; vector_lane_intrinsics_check.ll runs them.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @fmuladd_v4f64(ptr %a, ptr %b, ptr %c, ptr %out) {
  %x = load <4 x double>, ptr %a, align 8
  %y = load <4 x double>, ptr %b, align 8
  %z = load <4 x double>, ptr %c, align 8
  %r = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %x, <4 x double> %y, <4 x double> %z)
  store <4 x double> %r, ptr %out, align 8
  ret void
}

define void @fmuladd_v8f32(ptr %a, ptr %b, ptr %c, ptr %out) {
  %x = load <8 x float>, ptr %a, align 4
  %y = load <8 x float>, ptr %b, align 4
  %z = load <8 x float>, ptr %c, align 4
  %r = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %x, <8 x float> %y, <8 x float> %z)
  store <8 x float> %r, ptr %out, align 4
  ret void
}

; A 128-bit fmuladd in a function another operation scalarizes.
define void @fmuladd_v2f64_scalarized(ptr %a, ptr %b, ptr %c, ptr %out, ptr %n, ptr %d) {
  %x = load <2 x double>, ptr %a, align 8
  %y = load <2 x double>, ptr %b, align 8
  %z = load <2 x double>, ptr %c, align 8
  %r = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %x, <2 x double> %y, <2 x double> %z)
  store <2 x double> %r, ptr %out, align 8
  %u = load <2 x i64>, ptr %n, align 8
  %q = udiv <2 x i64> %u, <i64 3, i64 7>
  store <2 x i64> %q, ptr %d, align 8
  ret void
}

define void @smax_v8i32(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i32>, ptr %a, align 4
  %y = load <8 x i32>, ptr %b, align 4
  %r = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %x, <8 x i32> %y)
  store <8 x i32> %r, ptr %out, align 4
  ret void
}

define void @umax_v8i32(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i32>, ptr %a, align 4
  %y = load <8 x i32>, ptr %b, align 4
  %r = call <8 x i32> @llvm.umax.v8i32(<8 x i32> %x, <8 x i32> %y)
  store <8 x i32> %r, ptr %out, align 4
  ret void
}

define void @umin_v4i64(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i64>, ptr %a, align 8
  %y = load <4 x i64>, ptr %b, align 8
  %r = call <4 x i64> @llvm.umin.v4i64(<4 x i64> %x, <4 x i64> %y)
  store <4 x i64> %r, ptr %out, align 8
  ret void
}

; The second operand is a constant vector: each lane gets its own constant.
define void @smin_v4i32_constant(ptr %a, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 4
  %r = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %x, <4 x i32> <i32 0, i32 -5, i32 100, i32 7>)
  store <4 x i32> %r, ptr %out, align 4
  ret void
}

define void @bitreverse_v4i32(ptr %a, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 4
  %r = call <4 x i32> @llvm.bitreverse.v4i32(<4 x i32> %x)
  store <4 x i32> %r, ptr %out, align 4
  ret void
}

; A scalar operand, the i1 of abs, goes to every lane as it is.
define void @abs_v8i32(ptr %a, ptr %out) {
  %x = load <8 x i32>, ptr %a, align 4
  %r = call <8 x i32> @llvm.abs.v8i32(<8 x i32> %x, i1 false)
  store <8 x i32> %r, ptr %out, align 4
  ret void
}

define void @sqrt_v4f64(ptr %a, ptr %out) {
  %x = load <4 x double>, ptr %a, align 8
  %r = call <4 x double> @llvm.sqrt.v4f64(<4 x double> %x)
  store <4 x double> %r, ptr %out, align 8
  ret void
}

; Min/max reductions step through the scalar intrinsic.
define i32 @reduce_smax_v8i32(ptr %a) {
  %x = load <8 x i32>, ptr %a, align 4
  %r = call i32 @llvm.vector.reduce.smax.v8i32(<8 x i32> %x)
  ret i32 %r
}

define i64 @reduce_umin_v4i64(ptr %a) {
  %x = load <4 x i64>, ptr %a, align 8
  %r = call i64 @llvm.vector.reduce.umin.v4i64(<4 x i64> %x)
  ret i64 %r
}

declare i32 @llvm.vector.reduce.smax.v8i32(<8 x i32>)
declare i64 @llvm.vector.reduce.umin.v4i64(<4 x i64>)
declare <4 x double> @llvm.fmuladd.v4f64(<4 x double>, <4 x double>, <4 x double>)
declare <8 x float> @llvm.fmuladd.v8f32(<8 x float>, <8 x float>, <8 x float>)
declare <2 x double> @llvm.fmuladd.v2f64(<2 x double>, <2 x double>, <2 x double>)
declare <8 x i32> @llvm.smax.v8i32(<8 x i32>, <8 x i32>)
declare <8 x i32> @llvm.umax.v8i32(<8 x i32>, <8 x i32>)
declare <4 x i64> @llvm.umin.v4i64(<4 x i64>, <4 x i64>)
declare <4 x i32> @llvm.smin.v4i32(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.bitreverse.v4i32(<4 x i32>)
declare <8 x i32> @llvm.abs.v8i32(<8 x i32>, i1)
declare <4 x double> @llvm.sqrt.v4f64(<4 x double>)
