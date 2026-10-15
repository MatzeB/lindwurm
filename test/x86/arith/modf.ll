; llvm.modf returns the fractional and the integral part (lua, gs).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define double @fraction_plus_twice_integral(double %x) {
  %parts = call { double, double } @llvm.modf.f64(double %x)
  %fraction = extractvalue { double, double } %parts, 0
  %integral = extractvalue { double, double } %parts, 1
  %twice = fmul double %integral, 2.0
  %sum = fadd double %fraction, %twice
  ret double %sum
}
define float @integral_f32(float %x) {
  %parts = call { float, float } @llvm.modf.f32(float %x)
  %integral = extractvalue { float, float } %parts, 1
  ret float %integral
}
declare { double, double } @llvm.modf.f64(double)
declare { float, float } @llvm.modf.f32(float)
