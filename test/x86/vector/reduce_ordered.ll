; Floating-point reductions with a start value (HACCKernels).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define float @sum8(ptr %p, float %start) {
  %v = load <8 x float>, ptr %p, align 4
  %r = call float @llvm.vector.reduce.fadd.v8f32(float %start, <8 x float> %v)
  ret float %r
}
define double @product2(ptr %p) {
  %v = load <2 x double>, ptr %p, align 8
  %r = call reassoc double @llvm.vector.reduce.fmul.v2f64(double 1.0, <2 x double> %v)
  ret double %r
}
declare float @llvm.vector.reduce.fadd.v8f32(float, <8 x float>)
declare double @llvm.vector.reduce.fmul.v2f64(double, <2 x double>)
