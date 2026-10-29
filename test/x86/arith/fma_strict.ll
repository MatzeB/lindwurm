; llvm.fma rounds once, unlike llvm.fmuladd, which may round twice: with
; FMA3 one vfmadd, without it the C library's fma() or fmaf(), lane by lane
; for vectors, never a product and a sum.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare double @llvm.fma.f64(double, double, double)
declare float @llvm.fma.f32(float, float, float)
declare <2 x double> @llvm.fma.v2f64(<2 x double>, <2 x double>, <2 x double>)
declare <4 x float> @llvm.fma.v4f32(<4 x float>, <4 x float>, <4 x float>)
declare <4 x double> @llvm.fma.v4f64(<4 x double>, <4 x double>, <4 x double>)

define double @fma_f64(double %a, double %b, double %c) {
  %r = call double @llvm.fma.f64(double %a, double %b, double %c)
  ret double %r
}

define float @fma_f32(float %a, float %b, float %c) {
  %r = call float @llvm.fma.f32(float %a, float %b, float %c)
  ret float %r
}

define double @fma_f64_fma(double %a, double %b, double %c) "target-features"="+fma" {
  %r = call double @llvm.fma.f64(double %a, double %b, double %c)
  ret double %r
}

define float @fma_f32_fma(float %a, float %b, float %c) "target-features"="+fma" {
  %r = call float @llvm.fma.f32(float %a, float %b, float %c)
  ret float %r
}

; The negations of a factor and the addend go into vfnmsub.
define double @fma_negated_fma(double %a, double %b, double %c) "target-features"="+fma" {
  %na = fneg double %a
  %nc = fneg double %c
  %r = call double @llvm.fma.f64(double %na, double %b, double %nc)
  ret double %r
}

define void @fma_v2f64(ptr %out, ptr %pa, ptr %pb, ptr %pc) {
  %a = load <2 x double>, ptr %pa, align 4
  %b = load <2 x double>, ptr %pb, align 4
  %c = load <2 x double>, ptr %pc, align 4
  %r = call <2 x double> @llvm.fma.v2f64(<2 x double> %a, <2 x double> %b, <2 x double> %c)
  store <2 x double> %r, ptr %out, align 4
  ret void
}

define void @fma_v4f32(ptr %out, ptr %pa, ptr %pb, ptr %pc) {
  %a = load <4 x float>, ptr %pa, align 4
  %b = load <4 x float>, ptr %pb, align 4
  %c = load <4 x float>, ptr %pc, align 4
  %r = call <4 x float> @llvm.fma.v4f32(<4 x float> %a, <4 x float> %b, <4 x float> %c)
  store <4 x float> %r, ptr %out, align 4
  ret void
}

define void @fma_v4f64(ptr %out, ptr %pa, ptr %pb, ptr %pc) {
  %a = load <4 x double>, ptr %pa, align 4
  %b = load <4 x double>, ptr %pb, align 4
  %c = load <4 x double>, ptr %pc, align 4
  %r = call <4 x double> @llvm.fma.v4f64(<4 x double> %a, <4 x double> %b, <4 x double> %c)
  store <4 x double> %r, ptr %out, align 4
  ret void
}

define void @fma_v2f64_fma(ptr %out, ptr %pa, ptr %pb, ptr %pc) "target-features"="+fma" {
  %a = load <2 x double>, ptr %pa, align 4
  %b = load <2 x double>, ptr %pb, align 4
  %c = load <2 x double>, ptr %pc, align 4
  %r = call <2 x double> @llvm.fma.v2f64(<2 x double> %a, <2 x double> %b, <2 x double> %c)
  store <2 x double> %r, ptr %out, align 4
  ret void
}

define void @fma_v4f32_fma(ptr %out, ptr %pa, ptr %pb, ptr %pc) "target-features"="+fma" {
  %a = load <4 x float>, ptr %pa, align 4
  %b = load <4 x float>, ptr %pb, align 4
  %c = load <4 x float>, ptr %pc, align 4
  %r = call <4 x float> @llvm.fma.v4f32(<4 x float> %a, <4 x float> %b, <4 x float> %c)
  store <4 x float> %r, ptr %out, align 4
  ret void
}

define void @fma_v4f64_fma(ptr %out, ptr %pa, ptr %pb, ptr %pc) "target-features"="+fma" {
  %a = load <4 x double>, ptr %pa, align 4
  %b = load <4 x double>, ptr %pb, align 4
  %c = load <4 x double>, ptr %pc, align 4
  %r = call <4 x double> @llvm.fma.v4f64(<4 x double> %a, <4 x double> %b, <4 x double> %c)
  store <4 x double> %r, ptr %out, align 4
  ret void
}
