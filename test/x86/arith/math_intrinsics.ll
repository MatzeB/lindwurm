target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare half @llvm.atan.f16(half)
declare float @llvm.atan.f32(float)
declare x86_fp80 @llvm.atan.f80(x86_fp80)
declare fp128 @llvm.atan.f128(fp128)
declare <3 x half> @llvm.atan.v3f16(<3 x half>)
declare <4 x double> @llvm.atan.v4f64(<4 x double>)
declare half @llvm.asin.f16(half)
declare float @llvm.asin.f32(float)
declare x86_fp80 @llvm.asin.f80(x86_fp80)
declare fp128 @llvm.asin.f128(fp128)
declare <3 x half> @llvm.asin.v3f16(<3 x half>)
declare <4 x double> @llvm.asin.v4f64(<4 x double>)
declare half @llvm.acos.f16(half)
declare float @llvm.acos.f32(float)
declare x86_fp80 @llvm.acos.f80(x86_fp80)
declare fp128 @llvm.acos.f128(fp128)
declare <3 x half> @llvm.acos.v3f16(<3 x half>)
declare <4 x double> @llvm.acos.v4f64(<4 x double>)
declare half @llvm.sinh.f16(half)
declare float @llvm.sinh.f32(float)
declare x86_fp80 @llvm.sinh.f80(x86_fp80)
declare fp128 @llvm.sinh.f128(fp128)
declare <3 x half> @llvm.sinh.v3f16(<3 x half>)
declare <4 x double> @llvm.sinh.v4f64(<4 x double>)
declare half @llvm.cosh.f16(half)
declare float @llvm.cosh.f32(float)
declare x86_fp80 @llvm.cosh.f80(x86_fp80)
declare fp128 @llvm.cosh.f128(fp128)
declare <3 x half> @llvm.cosh.v3f16(<3 x half>)
declare <4 x double> @llvm.cosh.v4f64(<4 x double>)
declare half @llvm.tanh.f16(half)
declare float @llvm.tanh.f32(float)
declare x86_fp80 @llvm.tanh.f80(x86_fp80)
declare fp128 @llvm.tanh.f128(fp128)
declare <3 x half> @llvm.tanh.v3f16(<3 x half>)
declare <4 x double> @llvm.tanh.v4f64(<4 x double>)
declare half @llvm.exp10.f16(half)
declare float @llvm.exp10.f32(float)
declare x86_fp80 @llvm.exp10.f80(x86_fp80)
declare fp128 @llvm.exp10.f128(fp128)
declare <3 x half> @llvm.exp10.v3f16(<3 x half>)
declare <4 x double> @llvm.exp10.v4f64(<4 x double>)
declare half @llvm.atan2.f16(half, half)
declare float @llvm.atan2.f32(float, float)
declare x86_fp80 @llvm.atan2.f80(x86_fp80, x86_fp80)
declare fp128 @llvm.atan2.f128(fp128, fp128)
declare <3 x half> @llvm.atan2.v3f16(<3 x half>, <3 x half>)
declare <4 x double> @llvm.atan2.v4f64(<4 x double>, <4 x double>)
declare half @llvm.powi.f16.i32(half, i32)
declare float @llvm.powi.f32.i32(float, i32)
declare x86_fp80 @llvm.powi.f80.i32(x86_fp80, i32)
declare fp128 @llvm.powi.f128.i32(fp128, i32)
declare <3 x half> @llvm.powi.v3f16.i32(<3 x half>, i32)
declare <4 x double> @llvm.powi.v4f64.i32(<4 x double>, i32)
declare double @llvm.powi.f64.i32(double, i32)
declare <4 x float> @llvm.powi.v4f32.i32(<4 x float>, i32)
declare half @llvm.ldexp.f16.i32(half, i32)
declare { half, i32 } @llvm.frexp.f16.i32(half)
declare { half, half } @llvm.modf.f16(half)
declare { half, half } @llvm.sincos.f16(half)
declare half @llvm.canonicalize.f16(half)
declare half @llvm.arithmetic.fence.f16(half)
declare i1 @llvm.is.fpclass.f16(half, i32 immarg)
declare float @llvm.ldexp.f32.i32(float, i32)
declare { float, i32 } @llvm.frexp.f32.i32(float)
declare { float, float } @llvm.modf.f32(float)
declare { float, float } @llvm.sincos.f32(float)
declare float @llvm.canonicalize.f32(float)
declare float @llvm.arithmetic.fence.f32(float)
declare i1 @llvm.is.fpclass.f32(float, i32 immarg)
declare x86_fp80 @llvm.ldexp.f80.i32(x86_fp80, i32)
declare { x86_fp80, i32 } @llvm.frexp.f80.i32(x86_fp80)
declare { x86_fp80, x86_fp80 } @llvm.modf.f80(x86_fp80)
declare { x86_fp80, x86_fp80 } @llvm.sincos.f80(x86_fp80)
declare x86_fp80 @llvm.canonicalize.f80(x86_fp80)
declare x86_fp80 @llvm.arithmetic.fence.f80(x86_fp80)
declare i1 @llvm.is.fpclass.f80(x86_fp80, i32 immarg)
declare fp128 @llvm.ldexp.f128.i32(fp128, i32)
declare { fp128, i32 } @llvm.frexp.f128.i32(fp128)
declare { fp128, fp128 } @llvm.modf.f128(fp128)
declare { fp128, fp128 } @llvm.sincos.f128(fp128)
declare fp128 @llvm.canonicalize.f128(fp128)
declare fp128 @llvm.arithmetic.fence.f128(fp128)
declare i1 @llvm.is.fpclass.f128(fp128, i32 immarg)
declare <3 x half> @llvm.ldexp.v3f16.v3i32(<3 x half>, <3 x i32>)
declare { <3 x half>, <3 x i32> } @llvm.frexp.v3f16.v3i32(<3 x half>)
declare { <3 x half>, <3 x half> } @llvm.modf.v3f16(<3 x half>)
declare { <3 x half>, <3 x half> } @llvm.sincos.v3f16(<3 x half>)
declare <3 x half> @llvm.arithmetic.fence.v3f16(<3 x half>)
declare <3 x i1> @llvm.is.fpclass.v3f16(<3 x half>, i32 immarg)
declare <4 x double> @llvm.ldexp.v4f64.v4i32(<4 x double>, <4 x i32>)
declare { <4 x double>, <4 x i32> } @llvm.frexp.v4f64.v4i32(<4 x double>)
declare { <4 x double>, <4 x double> } @llvm.modf.v4f64(<4 x double>)
declare { <4 x double>, <4 x double> } @llvm.sincos.v4f64(<4 x double>)
declare <4 x double> @llvm.canonicalize.v4f64(<4 x double>)
declare <4 x double> @llvm.arithmetic.fence.v4f64(<4 x double>)
declare <4 x i1> @llvm.is.fpclass.v4f64(<4 x double>, i32 immarg)
declare bfloat @llvm.maximum.bf16(bfloat, bfloat)
declare x86_fp80 @llvm.maximum.f80(x86_fp80, x86_fp80)
declare fp128 @llvm.maximum.f128(fp128, fp128)
declare bfloat @llvm.minimum.bf16(bfloat, bfloat)
declare x86_fp80 @llvm.minimum.f80(x86_fp80, x86_fp80)
declare fp128 @llvm.minimum.f128(fp128, fp128)
declare bfloat @llvm.maximumnum.bf16(bfloat, bfloat)
declare x86_fp80 @llvm.maximumnum.f80(x86_fp80, x86_fp80)
declare fp128 @llvm.maximumnum.f128(fp128, fp128)
declare bfloat @llvm.minimumnum.bf16(bfloat, bfloat)
declare x86_fp80 @llvm.minimumnum.f80(x86_fp80, x86_fp80)
declare fp128 @llvm.minimumnum.f128(fp128, fp128)
declare bfloat @llvm.maxnum.bf16(bfloat, bfloat)
declare x86_fp80 @llvm.maxnum.f80(x86_fp80, x86_fp80)
declare fp128 @llvm.maxnum.f128(fp128, fp128)
declare bfloat @llvm.minnum.bf16(bfloat, bfloat)
declare x86_fp80 @llvm.minnum.f80(x86_fp80, x86_fp80)
declare fp128 @llvm.minnum.f128(fp128, fp128)
declare i32 @llvm.fptosi.sat.i32.f128(fp128)
declare i128 @llvm.fptosi.sat.i128.f64(double)
declare i128 @llvm.fptosi.sat.i128.f128(fp128)
declare <4 x i32> @llvm.fptosi.sat.v4i32.v4f16(<4 x half>)
declare i32 @llvm.fptoui.sat.i32.f128(fp128)
declare i128 @llvm.fptoui.sat.i128.f64(double)
declare i128 @llvm.fptoui.sat.i128.f128(fp128)
declare <4 x i32> @llvm.fptoui.sat.v4i32.v4f16(<4 x half>)
declare i32 @llvm.lrint.i32.f128(fp128)
declare i32 @llvm.lrint.i32.f80(x86_fp80)
declare <4 x i32> @llvm.lrint.v4i32.v4f16(<4 x half>)
declare <2 x i32> @llvm.lrint.v2i32.v2bf16(<2 x bfloat>)
declare i64 @llvm.lrint.i64.f128(fp128)
declare i64 @llvm.lrint.i64.f80(x86_fp80)
declare <4 x i64> @llvm.lrint.v4i64.v4f16(<4 x half>)
declare <2 x i64> @llvm.lrint.v2i64.v2bf16(<2 x bfloat>)
declare i64 @llvm.llrint.i64.f128(fp128)
declare i64 @llvm.llrint.i64.f80(x86_fp80)
declare <4 x i64> @llvm.llrint.v4i64.v4f16(<4 x half>)
declare <2 x i64> @llvm.llrint.v2i64.v2bf16(<2 x bfloat>)
declare i32 @llvm.lround.i32.f128(fp128)
declare i32 @llvm.lround.i32.f80(x86_fp80)
declare <4 x i32> @llvm.lround.v4i32.v4f16(<4 x half>)
declare <2 x i32> @llvm.lround.v2i32.v2bf16(<2 x bfloat>)
declare i64 @llvm.lround.i64.f128(fp128)
declare i64 @llvm.lround.i64.f80(x86_fp80)
declare <4 x i64> @llvm.lround.v4i64.v4f16(<4 x half>)
declare <2 x i64> @llvm.lround.v2i64.v2bf16(<2 x bfloat>)
declare i64 @llvm.llround.i64.f128(fp128)
declare i64 @llvm.llround.i64.f80(x86_fp80)
declare <4 x i64> @llvm.llround.v4i64.v4f16(<4 x half>)
declare <2 x i64> @llvm.llround.v2i64.v2bf16(<2 x bfloat>)
declare bfloat @llvm.vector.reduce.fmin.v3bf16(<3 x bfloat>)
declare float @llvm.vector.reduce.fmin.v8f32(<8 x float>)
declare bfloat @llvm.vector.reduce.fmax.v3bf16(<3 x bfloat>)
declare float @llvm.vector.reduce.fmax.v8f32(<8 x float>)
declare bfloat @llvm.vector.reduce.fminimum.v3bf16(<3 x bfloat>)
declare float @llvm.vector.reduce.fminimum.v8f32(<8 x float>)
declare bfloat @llvm.vector.reduce.fmaximum.v3bf16(<3 x bfloat>)
declare float @llvm.vector.reduce.fmaximum.v8f32(<8 x float>)
declare bfloat @llvm.vector.reduce.fadd.v3bf16(bfloat, <3 x bfloat>)
declare float @llvm.vector.reduce.fadd.v8f32(float, <8 x float>)
declare bfloat @llvm.vector.reduce.fmul.v3bf16(bfloat, <3 x bfloat>)
declare float @llvm.vector.reduce.fmul.v8f32(float, <8 x float>)

define void @atan_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.atan.f16(half %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @atan_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.atan.f32(float %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @atan_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.atan.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @atan_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.atan.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @atan_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.atan.v3f16(<3 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @atan_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.atan.v4f64(<4 x double> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @asin_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.asin.f16(half %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @asin_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.asin.f32(float %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @asin_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.asin.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @asin_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.asin.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @asin_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.asin.v3f16(<3 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @asin_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.asin.v4f64(<4 x double> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @acos_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.acos.f16(half %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @acos_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.acos.f32(float %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @acos_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.acos.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @acos_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.acos.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @acos_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.acos.v3f16(<3 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @acos_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.acos.v4f64(<4 x double> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @sinh_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.sinh.f16(half %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @sinh_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.sinh.f32(float %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @sinh_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.sinh.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @sinh_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.sinh.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @sinh_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.sinh.v3f16(<3 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @sinh_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.sinh.v4f64(<4 x double> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @cosh_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.cosh.f16(half %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @cosh_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.cosh.f32(float %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @cosh_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.cosh.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @cosh_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.cosh.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @cosh_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.cosh.v3f16(<3 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @cosh_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.cosh.v4f64(<4 x double> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @tanh_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.tanh.f16(half %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @tanh_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.tanh.f32(float %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @tanh_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.tanh.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @tanh_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.tanh.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @tanh_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.tanh.v3f16(<3 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @tanh_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.tanh.v4f64(<4 x double> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @exp10_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.exp10.f16(half %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @exp10_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.exp10.f32(float %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @exp10_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.exp10.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @exp10_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.exp10.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @exp10_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.exp10.v3f16(<3 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @exp10_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.exp10.v4f64(<4 x double> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @atan2_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load half, ptr %p1, align 1
  %r0 = call half @llvm.atan2.f16(half %a0, half %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @atan2_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load float, ptr %p1, align 1
  %r0 = call float @llvm.atan2.f32(float %a0, float %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @atan2_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.atan2.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @atan2_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.atan2.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @atan2_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load <3 x half>, ptr %p1, align 1
  %r0 = call <3 x half> @llvm.atan2.v3f16(<3 x half> %a0, <3 x half> %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @atan2_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load <4 x double>, ptr %p1, align 1
  %r0 = call <4 x double> @llvm.atan2.v4f64(<4 x double> %a0, <4 x double> %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @powi_f16_variable(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load i32, ptr %p1, align 1
  %r0 = call half @llvm.powi.f16.i32(half %a0, i32 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @powi_f16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.powi.f16.i32(half %a0, i32 0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @powi_f16_m3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.powi.f16.i32(half %a0, i32 -3)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @powi_f16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.powi.f16.i32(half %a0, i32 5)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @powi_f32_variable(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load i32, ptr %p1, align 1
  %r0 = call float @llvm.powi.f32.i32(float %a0, i32 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @powi_f32_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.powi.f32.i32(float %a0, i32 0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @powi_f32_m3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.powi.f32.i32(float %a0, i32 -3)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @powi_f32_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.powi.f32.i32(float %a0, i32 5)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @powi_f80_variable(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load i32, ptr %p1, align 1
  %r0 = call x86_fp80 @llvm.powi.f80.i32(x86_fp80 %a0, i32 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @powi_f80_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.powi.f80.i32(x86_fp80 %a0, i32 0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @powi_f80_m3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.powi.f80.i32(x86_fp80 %a0, i32 -3)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @powi_f80_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.powi.f80.i32(x86_fp80 %a0, i32 5)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @powi_f128_variable(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load i32, ptr %p1, align 1
  %r0 = call fp128 @llvm.powi.f128.i32(fp128 %a0, i32 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @powi_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.powi.f128.i32(fp128 %a0, i32 0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @powi_f128_m3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.powi.f128.i32(fp128 %a0, i32 -3)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @powi_f128_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.powi.f128.i32(fp128 %a0, i32 5)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @powi_v3f16_variable(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load i32, ptr %p1, align 1
  %r0 = call <3 x half> @llvm.powi.v3f16.i32(<3 x half> %a0, i32 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @powi_v3f16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.powi.v3f16.i32(<3 x half> %a0, i32 0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @powi_v3f16_m3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.powi.v3f16.i32(<3 x half> %a0, i32 -3)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @powi_v3f16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.powi.v3f16.i32(<3 x half> %a0, i32 5)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @powi_v4f64_variable(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load i32, ptr %p1, align 1
  %r0 = call <4 x double> @llvm.powi.v4f64.i32(<4 x double> %a0, i32 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @powi_v4f64_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.powi.v4f64.i32(<4 x double> %a0, i32 0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @powi_v4f64_m3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.powi.v4f64.i32(<4 x double> %a0, i32 -3)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @powi_v4f64_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.powi.v4f64.i32(<4 x double> %a0, i32 5)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @powi_v4f64_23(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.powi.v4f64.i32(<4 x double> %a0, i32 23)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @powi_f64_m2147483648(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call double @llvm.powi.f64.i32(double %a0, i32 -2147483648)
  %q0 = getelementptr i8, ptr %out, i64 0
  store double %r0, ptr %q0, align 1
  ret void
}

define void @powi_v4f32_m6(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x float>, ptr %p0, align 1
  %r0 = call <4 x float> @llvm.powi.v4f32.i32(<4 x float> %a0, i32 -6)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r0, ptr %q0, align 1
  ret void
}

define void @ldexp_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load i32, ptr %p1, align 1
  %r0 = call half @llvm.ldexp.f16.i32(half %a0, i32 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @frexp_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %s = call { half, i32 } @llvm.frexp.f16.i32(half %a0)
  %r0 = extractvalue { half, i32 } %s, 0
  %r1 = extractvalue { half, i32 } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store i32 %r1, ptr %q1, align 1
  ret void
}

define void @modf_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %s = call { half, half } @llvm.modf.f16(half %a0)
  %r0 = extractvalue { half, half } %s, 0
  %r1 = extractvalue { half, half } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store half %r1, ptr %q1, align 1
  ret void
}

define void @sincos_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %s = call { half, half } @llvm.sincos.f16(half %a0)
  %r0 = extractvalue { half, half } %s, 0
  %r1 = extractvalue { half, half } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store half %r1, ptr %q1, align 1
  ret void
}

define void @canonicalize_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.canonicalize.f16(half %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @arithmetic_fence_f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %r0 = call half @llvm.arithmetic.fence.f16(half %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store half %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f16_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f16_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f16_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load half, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f16(half %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @ldexp_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load i32, ptr %p1, align 1
  %r0 = call float @llvm.ldexp.f32.i32(float %a0, i32 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @frexp_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %s = call { float, i32 } @llvm.frexp.f32.i32(float %a0)
  %r0 = extractvalue { float, i32 } %s, 0
  %r1 = extractvalue { float, i32 } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store i32 %r1, ptr %q1, align 1
  ret void
}

define void @modf_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %s = call { float, float } @llvm.modf.f32(float %a0)
  %r0 = extractvalue { float, float } %s, 0
  %r1 = extractvalue { float, float } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store float %r1, ptr %q1, align 1
  ret void
}

define void @sincos_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %s = call { float, float } @llvm.sincos.f32(float %a0)
  %r0 = extractvalue { float, float } %s, 0
  %r1 = extractvalue { float, float } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store float %r1, ptr %q1, align 1
  ret void
}

define void @canonicalize_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.canonicalize.f32(float %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @arithmetic_fence_f32(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %r0 = call float @llvm.arithmetic.fence.f32(float %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f32_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f32_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f32_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f32_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f32_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f32_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f32_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f32_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f32_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f32_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f32_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f32_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load float, ptr %p0, align 1
  %c = call i1 @llvm.is.fpclass.f32(float %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @ldexp_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load i32, ptr %p1, align 1
  %r0 = call x86_fp80 @llvm.ldexp.f80.i32(x86_fp80 %a0, i32 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @frexp_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %s = call { x86_fp80, i32 } @llvm.frexp.f80.i32(x86_fp80 %a0)
  %r0 = extractvalue { x86_fp80, i32 } %s, 0
  %r1 = extractvalue { x86_fp80, i32 } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store i32 %r1, ptr %q1, align 1
  ret void
}

define void @modf_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %s = call { x86_fp80, x86_fp80 } @llvm.modf.f80(x86_fp80 %a0)
  %r0 = extractvalue { x86_fp80, x86_fp80 } %s, 0
  %r1 = extractvalue { x86_fp80, x86_fp80 } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store x86_fp80 %r1, ptr %q1, align 1
  ret void
}

define void @sincos_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %s = call { x86_fp80, x86_fp80 } @llvm.sincos.f80(x86_fp80 %a0)
  %r0 = extractvalue { x86_fp80, x86_fp80 } %s, 0
  %r1 = extractvalue { x86_fp80, x86_fp80 } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store x86_fp80 %r1, ptr %q1, align 1
  ret void
}

define void @canonicalize_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.canonicalize.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @arithmetic_fence_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call x86_fp80 @llvm.arithmetic.fence.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f80_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f80_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f80_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f80_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f80_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f80_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f80_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f80_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f80_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f80_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f80_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f80_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f80(x86_fp80 %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @ldexp_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load i32, ptr %p1, align 1
  %r0 = call fp128 @llvm.ldexp.f128.i32(fp128 %a0, i32 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @frexp_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %s = call { fp128, i32 } @llvm.frexp.f128.i32(fp128 %a0)
  %r0 = extractvalue { fp128, i32 } %s, 0
  %r1 = extractvalue { fp128, i32 } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store i32 %r1, ptr %q1, align 1
  ret void
}

define void @modf_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %s = call { fp128, fp128 } @llvm.modf.f128(fp128 %a0)
  %r0 = extractvalue { fp128, fp128 } %s, 0
  %r1 = extractvalue { fp128, fp128 } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store fp128 %r1, ptr %q1, align 1
  ret void
}

define void @sincos_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %s = call { fp128, fp128 } @llvm.sincos.f128(fp128 %a0)
  %r0 = extractvalue { fp128, fp128 } %s, 0
  %r1 = extractvalue { fp128, fp128 } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store fp128 %r1, ptr %q1, align 1
  ret void
}

define void @canonicalize_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.canonicalize.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @arithmetic_fence_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call fp128 @llvm.arithmetic.fence.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f128_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_f128_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 1)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f128_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_f128_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 60)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f128_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_f128_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %c = call i1 @llvm.is.fpclass.f128(fp128 %a0, i32 337)
  %r0 = zext i1 %c to i8
  %q0 = getelementptr i8, ptr %out, i64 0
  store i8 %r0, ptr %q0, align 1
  ret void
}

define void @ldexp_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load <3 x i32>, ptr %p1, align 1
  %r0 = call <3 x half> @llvm.ldexp.v3f16.v3i32(<3 x half> %a0, <3 x i32> %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @frexp_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %s = call { <3 x half>, <3 x i32> } @llvm.frexp.v3f16.v3i32(<3 x half> %a0)
  %r0 = extractvalue { <3 x half>, <3 x i32> } %s, 0
  %r1 = extractvalue { <3 x half>, <3 x i32> } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store <3 x i32> %r1, ptr %q1, align 1
  ret void
}

define void @modf_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %s = call { <3 x half>, <3 x half> } @llvm.modf.v3f16(<3 x half> %a0)
  %r0 = extractvalue { <3 x half>, <3 x half> } %s, 0
  %r1 = extractvalue { <3 x half>, <3 x half> } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store <3 x half> %r1, ptr %q1, align 1
  ret void
}

define void @sincos_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %s = call { <3 x half>, <3 x half> } @llvm.sincos.v3f16(<3 x half> %a0)
  %r0 = extractvalue { <3 x half>, <3 x half> } %s, 0
  %r1 = extractvalue { <3 x half>, <3 x half> } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store <3 x half> %r1, ptr %q1, align 1
  ret void
}

define void @arithmetic_fence_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %r0 = call <3 x half> @llvm.arithmetic.fence.v3f16(<3 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x half> %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %c = call <3 x i1> @llvm.is.fpclass.v3f16(<3 x half> %a0, i32 1)
  %r0 = zext <3 x i1> %c to <3 x i8>
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x i8> %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %c = call <3 x i1> @llvm.is.fpclass.v3f16(<3 x half> %a0, i32 60)
  %r0 = zext <3 x i1> %c to <3 x i8>
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x i8> %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_v3f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x half>, ptr %p0, align 1
  %c = call <3 x i1> @llvm.is.fpclass.v3f16(<3 x half> %a0, i32 337)
  %r0 = zext <3 x i1> %c to <3 x i8>
  %q0 = getelementptr i8, ptr %out, i64 0
  store <3 x i8> %r0, ptr %q0, align 1
  ret void
}

define void @ldexp_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load <4 x i32>, ptr %p1, align 1
  %r0 = call <4 x double> @llvm.ldexp.v4f64.v4i32(<4 x double> %a0, <4 x i32> %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @frexp_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %s = call { <4 x double>, <4 x i32> } @llvm.frexp.v4f64.v4i32(<4 x double> %a0)
  %r0 = extractvalue { <4 x double>, <4 x i32> } %s, 0
  %r1 = extractvalue { <4 x double>, <4 x i32> } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store <4 x i32> %r1, ptr %q1, align 1
  ret void
}

define void @modf_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %s = call { <4 x double>, <4 x double> } @llvm.modf.v4f64(<4 x double> %a0)
  %r0 = extractvalue { <4 x double>, <4 x double> } %s, 0
  %r1 = extractvalue { <4 x double>, <4 x double> } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r1, ptr %q1, align 1
  ret void
}

define void @sincos_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %s = call { <4 x double>, <4 x double> } @llvm.sincos.v4f64(<4 x double> %a0)
  %r0 = extractvalue { <4 x double>, <4 x double> } %s, 0
  %r1 = extractvalue { <4 x double>, <4 x double> } %s, 1
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  %q1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r1, ptr %q1, align 1
  ret void
}

define void @canonicalize_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.canonicalize.v4f64(<4 x double> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @arithmetic_fence_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %r0 = call <4 x double> @llvm.arithmetic.fence.v4f64(<4 x double> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_snan_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %c = call <4 x i1> @llvm.is.fpclass.v4f64(<4 x double> %a0, i32 1)
  %r0 = zext <4 x i1> %c to <4 x i8>
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i8> %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_neg_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %c = call <4 x i1> @llvm.is.fpclass.v4f64(<4 x double> %a0, i32 60)
  %r0 = zext <4 x i1> %c to <4 x i8>
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i8> %r0, ptr %q0, align 1
  ret void
}

define void @is_fpclass_mixed_v4f64(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %p0, align 1
  %c = call <4 x i1> @llvm.is.fpclass.v4f64(<4 x double> %a0, i32 337)
  %r0 = zext <4 x i1> %c to <4 x i8>
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i8> %r0, ptr %q0, align 1
  ret void
}

define void @maximum_bf16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.maximum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @maximum_bf16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.maximum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @maximum_bf16_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.maximum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @maximum_bf16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.maximum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @maximum_f80_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.maximum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @maximum_f80_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.maximum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @maximum_f80_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.maximum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @maximum_f80_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.maximum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @maximum_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.maximum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @maximum_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.maximum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @maximum_f128_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.maximum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @maximum_f128_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.maximum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @minimum_bf16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.minimum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @minimum_bf16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.minimum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @minimum_bf16_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.minimum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @minimum_bf16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.minimum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @minimum_f80_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.minimum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @minimum_f80_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.minimum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @minimum_f80_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.minimum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @minimum_f80_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.minimum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @minimum_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.minimum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @minimum_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.minimum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @minimum_f128_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.minimum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @minimum_f128_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.minimum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_bf16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.maximumnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_bf16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.maximumnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_bf16_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.maximumnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_bf16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.maximumnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_f80_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.maximumnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_f80_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.maximumnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_f80_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.maximumnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_f80_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.maximumnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.maximumnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.maximumnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_f128_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.maximumnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @maximumnum_f128_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.maximumnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_bf16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.minimumnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_bf16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.minimumnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_bf16_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.minimumnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_bf16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.minimumnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_f80_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.minimumnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_f80_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.minimumnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_f80_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.minimumnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_f80_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.minimumnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.minimumnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.minimumnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_f128_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.minimumnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @minimumnum_f128_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.minimumnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @maxnum_bf16_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.maxnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @maxnum_bf16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.maxnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @maxnum_f80_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.maxnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @maxnum_f80_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.maxnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @maxnum_f128_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.maxnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @maxnum_f128_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.maxnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @minnum_bf16_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.minnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @minnum_bf16_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load bfloat, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.minnum.bf16(bfloat %a0, bfloat %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @minnum_f80_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.minnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @minnum_f80_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load x86_fp80, ptr %p1, align 16
  %r0 = call x86_fp80 @llvm.minnum.f80(x86_fp80 %a0, x86_fp80 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store x86_fp80 %r0, ptr %q0, align 1
  ret void
}

define void @minnum_f128_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.minnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @minnum_f128_5(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load fp128, ptr %p1, align 16
  %r0 = call fp128 @llvm.minnum.f128(fp128 %a0, fp128 %a1)
  %q0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i32_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.fptosi.sat.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i32_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.fptosi.sat.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i32_f128_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.fptosi.sat.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i32_f128_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.fptosi.sat.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i32_f128_4(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.fptosi.sat.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i128_f64_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call i128 @llvm.fptosi.sat.i128.f64(double %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i128_f64_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call i128 @llvm.fptosi.sat.i128.f64(double %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i128_f64_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call i128 @llvm.fptosi.sat.i128.f64(double %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i128_f64_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call i128 @llvm.fptosi.sat.i128.f64(double %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i128_f64_4(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call i128 @llvm.fptosi.sat.i128.f64(double %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i128_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i128 @llvm.fptosi.sat.i128.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i128_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i128 @llvm.fptosi.sat.i128.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i128_f128_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i128 @llvm.fptosi.sat.i128.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i128_f128_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i128 @llvm.fptosi.sat.i128.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_i128_f128_4(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i128 @llvm.fptosi.sat.i128.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptosi_sat_v4i32_v4f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x half>, ptr %p0, align 1
  %r0 = call <4 x i32> @llvm.fptosi.sat.v4i32.v4f16(<4 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i32> %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i32_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.fptoui.sat.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i32_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.fptoui.sat.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i32_f128_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.fptoui.sat.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i32_f128_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.fptoui.sat.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i32_f128_4(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.fptoui.sat.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i128_f64_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call i128 @llvm.fptoui.sat.i128.f64(double %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i128_f64_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call i128 @llvm.fptoui.sat.i128.f64(double %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i128_f64_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call i128 @llvm.fptoui.sat.i128.f64(double %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i128_f64_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call i128 @llvm.fptoui.sat.i128.f64(double %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i128_f64_4(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load double, ptr %p0, align 1
  %r0 = call i128 @llvm.fptoui.sat.i128.f64(double %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i128_f128_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i128 @llvm.fptoui.sat.i128.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i128_f128_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i128 @llvm.fptoui.sat.i128.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i128_f128_2(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i128 @llvm.fptoui.sat.i128.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i128_f128_3(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i128 @llvm.fptoui.sat.i128.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_i128_f128_4(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i128 @llvm.fptoui.sat.i128.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i128 %r0, ptr %q0, align 1
  ret void
}

define void @fptoui_sat_v4i32_v4f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x half>, ptr %p0, align 1
  %r0 = call <4 x i32> @llvm.fptoui.sat.v4i32.v4f16(<4 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i32> %r0, ptr %q0, align 1
  ret void
}

define void @lrint_i32_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.lrint.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @lrint_i32_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call i32 @llvm.lrint.i32.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @lrint_i32_v4f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x half>, ptr %p0, align 1
  %r0 = call <4 x i32> @llvm.lrint.v4i32.v4f16(<4 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i32> %r0, ptr %q0, align 1
  ret void
}

define void @lrint_i32_v2bf16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <2 x bfloat>, ptr %p0, align 1
  %r0 = call <2 x i32> @llvm.lrint.v2i32.v2bf16(<2 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <2 x i32> %r0, ptr %q0, align 1
  ret void
}

define void @lrint_i64_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i64 @llvm.lrint.i64.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i64 %r0, ptr %q0, align 1
  ret void
}

define void @lrint_i64_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call i64 @llvm.lrint.i64.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i64 %r0, ptr %q0, align 1
  ret void
}

define void @lrint_i64_v4f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x half>, ptr %p0, align 1
  %r0 = call <4 x i64> @llvm.lrint.v4i64.v4f16(<4 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i64> %r0, ptr %q0, align 1
  ret void
}

define void @lrint_i64_v2bf16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <2 x bfloat>, ptr %p0, align 1
  %r0 = call <2 x i64> @llvm.lrint.v2i64.v2bf16(<2 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <2 x i64> %r0, ptr %q0, align 1
  ret void
}

define void @llrint_i64_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i64 @llvm.llrint.i64.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i64 %r0, ptr %q0, align 1
  ret void
}

define void @llrint_i64_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call i64 @llvm.llrint.i64.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i64 %r0, ptr %q0, align 1
  ret void
}

define void @llrint_i64_v4f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x half>, ptr %p0, align 1
  %r0 = call <4 x i64> @llvm.llrint.v4i64.v4f16(<4 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i64> %r0, ptr %q0, align 1
  ret void
}

define void @llrint_i64_v2bf16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <2 x bfloat>, ptr %p0, align 1
  %r0 = call <2 x i64> @llvm.llrint.v2i64.v2bf16(<2 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <2 x i64> %r0, ptr %q0, align 1
  ret void
}

define void @lround_i32_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i32 @llvm.lround.i32.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @lround_i32_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call i32 @llvm.lround.i32.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i32 %r0, ptr %q0, align 1
  ret void
}

define void @lround_i32_v4f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x half>, ptr %p0, align 1
  %r0 = call <4 x i32> @llvm.lround.v4i32.v4f16(<4 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i32> %r0, ptr %q0, align 1
  ret void
}

define void @lround_i32_v2bf16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <2 x bfloat>, ptr %p0, align 1
  %r0 = call <2 x i32> @llvm.lround.v2i32.v2bf16(<2 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <2 x i32> %r0, ptr %q0, align 1
  ret void
}

define void @lround_i64_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i64 @llvm.lround.i64.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i64 %r0, ptr %q0, align 1
  ret void
}

define void @lround_i64_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call i64 @llvm.lround.i64.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i64 %r0, ptr %q0, align 1
  ret void
}

define void @lround_i64_v4f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x half>, ptr %p0, align 1
  %r0 = call <4 x i64> @llvm.lround.v4i64.v4f16(<4 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i64> %r0, ptr %q0, align 1
  ret void
}

define void @lround_i64_v2bf16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <2 x bfloat>, ptr %p0, align 1
  %r0 = call <2 x i64> @llvm.lround.v2i64.v2bf16(<2 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <2 x i64> %r0, ptr %q0, align 1
  ret void
}

define void @llround_i64_f128(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load fp128, ptr %p0, align 16
  %r0 = call i64 @llvm.llround.i64.f128(fp128 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i64 %r0, ptr %q0, align 1
  ret void
}

define void @llround_i64_f80(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load x86_fp80, ptr %p0, align 16
  %r0 = call i64 @llvm.llround.i64.f80(x86_fp80 %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store i64 %r0, ptr %q0, align 1
  ret void
}

define void @llround_i64_v4f16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x half>, ptr %p0, align 1
  %r0 = call <4 x i64> @llvm.llround.v4i64.v4f16(<4 x half> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <4 x i64> %r0, ptr %q0, align 1
  ret void
}

define void @llround_i64_v2bf16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <2 x bfloat>, ptr %p0, align 1
  %r0 = call <2 x i64> @llvm.llround.v2i64.v2bf16(<2 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store <2 x i64> %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmin_v3bf16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x bfloat>, ptr %p0, align 1
  %r0 = call bfloat @llvm.vector.reduce.fmin.v3bf16(<3 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmin_v3bf16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x bfloat>, ptr %p0, align 1
  %r0 = call bfloat @llvm.vector.reduce.fmin.v3bf16(<3 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmin_v8f32_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 1
  %r0 = call float @llvm.vector.reduce.fmin.v8f32(<8 x float> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmin_v8f32_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 1
  %r0 = call float @llvm.vector.reduce.fmin.v8f32(<8 x float> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmax_v3bf16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x bfloat>, ptr %p0, align 1
  %r0 = call bfloat @llvm.vector.reduce.fmax.v3bf16(<3 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmax_v3bf16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x bfloat>, ptr %p0, align 1
  %r0 = call bfloat @llvm.vector.reduce.fmax.v3bf16(<3 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmax_v8f32_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 1
  %r0 = call float @llvm.vector.reduce.fmax.v8f32(<8 x float> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmax_v8f32_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 1
  %r0 = call float @llvm.vector.reduce.fmax.v8f32(<8 x float> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fminimum_v3bf16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x bfloat>, ptr %p0, align 1
  %r0 = call bfloat @llvm.vector.reduce.fminimum.v3bf16(<3 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fminimum_v3bf16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x bfloat>, ptr %p0, align 1
  %r0 = call bfloat @llvm.vector.reduce.fminimum.v3bf16(<3 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fminimum_v8f32_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 1
  %r0 = call float @llvm.vector.reduce.fminimum.v8f32(<8 x float> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fminimum_v8f32_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 1
  %r0 = call float @llvm.vector.reduce.fminimum.v8f32(<8 x float> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmaximum_v3bf16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x bfloat>, ptr %p0, align 1
  %r0 = call bfloat @llvm.vector.reduce.fmaximum.v3bf16(<3 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmaximum_v3bf16_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x bfloat>, ptr %p0, align 1
  %r0 = call bfloat @llvm.vector.reduce.fmaximum.v3bf16(<3 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmaximum_v8f32_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 1
  %r0 = call float @llvm.vector.reduce.fmaximum.v8f32(<8 x float> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmaximum_v8f32_1(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 1
  %r0 = call float @llvm.vector.reduce.fmaximum.v8f32(<8 x float> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fadd_v3bf16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x bfloat>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.vector.reduce.fadd.v3bf16(bfloat %a1, <3 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fadd_v8f32_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load float, ptr %p1, align 1
  %r0 = call float @llvm.vector.reduce.fadd.v8f32(float %a1, <8 x float> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmul_v3bf16_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <3 x bfloat>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load bfloat, ptr %p1, align 1
  %r0 = call bfloat @llvm.vector.reduce.fmul.v3bf16(bfloat %a1, <3 x bfloat> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store bfloat %r0, ptr %q0, align 1
  ret void
}

define void @reduce_fmul_v8f32_0(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 64
  %a1 = load float, ptr %p1, align 1
  %r0 = call float @llvm.vector.reduce.fmul.v8f32(float %a1, <8 x float> %a0)
  %q0 = getelementptr i8, ptr %out, i64 0
  store float %r0, ptr %q0, align 1
  ret void
}

attributes #0 = { nounwind }
