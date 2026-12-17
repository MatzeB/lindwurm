; Floating-point reductions with `reassoc`, which halve the vector, and one
; without, which keeps the order (isel/vector_intrinsics.py).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define double @add_start_v2f64(double %s, <2 x double> %v) #0 {
  %r = call reassoc double @llvm.vector.reduce.fadd.v2f64(double %s, <2 x double> %v)
  ret double %r
}
define double @mul_v4f64(<4 x double> %v) #0 {
  %r = call reassoc double @llvm.vector.reduce.fmul.v4f64(double 1.0, <4 x double> %v)
  ret double %r
}
define float @add_plus_zero_v4f32(<4 x float> %v) #0 {
  %r = call reassoc float @llvm.vector.reduce.fadd.v4f32(float 0.0, <4 x float> %v)
  ret float %r
}
define float @add_v3f32(<3 x float> %v) #0 {
  %r = call reassoc nsz float @llvm.vector.reduce.fadd.v3f32(float 0.0, <3 x float> %v)
  ret float %r
}
define float @add_v7f32(<7 x float> %v) #0 {
  %r = call reassoc nsz float @llvm.vector.reduce.fadd.v7f32(float 0.0, <7 x float> %v)
  ret float %r
}
define float @add_v12f32(<12 x float> %v) #0 {
  %r = call reassoc nsz float @llvm.vector.reduce.fadd.v12f32(float 0.0, <12 x float> %v)
  ret float %r
}
define float @add_v32f32(<32 x float> %v) #0 {
  %r = call reassoc nsz float @llvm.vector.reduce.fadd.v32f32(float 0.0, <32 x float> %v)
  ret float %r
}
define half @add_v8f16(<8 x half> %v) #0 {
  %r = call reassoc nsz half @llvm.vector.reduce.fadd.v8f16(half 0.0, <8 x half> %v)
  ret half %r
}
define x86_fp80 @add_v4f80(ptr %p) #0 {
  %v = load <4 x x86_fp80>, ptr %p
  %r = call reassoc nsz x86_fp80 @llvm.vector.reduce.fadd.v4f80(x86_fp80 0xK00000000000000000000, <4 x x86_fp80> %v)
  ret x86_fp80 %r
}
define float @add_zmm_v16f32(<16 x float> %v) #2 {
  %r = call reassoc nsz float @llvm.vector.reduce.fadd.v16f32(float 0.0, <16 x float> %v)
  ret float %r
}
define float @add_sse_v8f32(<8 x float> %v) #1 {
  %r = call reassoc nsz float @llvm.vector.reduce.fadd.v8f32(float 0.0, <8 x float> %v)
  ret float %r
}
define float @add_v1f32(<1 x float> %v) #1 {
  %r = call reassoc nsz float @llvm.vector.reduce.fadd.v1f32(float 0.0, <1 x float> %v)
  ret float %r
}
define float @strict_v4f32(float %s, <4 x float> %v) #0 {
  %r = call nnan ninf nsz contract float @llvm.vector.reduce.fadd.v4f32(float %s, <4 x float> %v)
  ret float %r
}
attributes #0 = { nounwind "target-cpu"="haswell" }
attributes #1 = { nounwind "target-cpu"="x86-64" }
attributes #2 = { nounwind "target-cpu"="znver5" "prefer-vector-width"="512" }
