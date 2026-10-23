; Signed FMA addends, both signs, folded loads and propagation guards.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare float @llvm.fmuladd.f32(float, float, float)
declare double @llvm.fmuladd.f64(double, double, double)
declare <4 x float> @llvm.fmuladd.v4f32(<4 x float>, <4 x float>, <4 x float>)
declare <2 x double> @llvm.fmuladd.v2f64(<2 x double>, <2 x double>, <2 x double>)
declare <8 x float> @llvm.fmuladd.v8f32(<8 x float>, <8 x float>, <8 x float>)
declare <4 x double> @llvm.fmuladd.v4f64(<4 x double>, <4 x double>, <4 x double>)

define float @sub_f32(float %a, float %b, float %c) #0 {
  %negative_addend = fneg float %c
  %result = call float @llvm.fmuladd.f32(float %a, float %b, float %negative_addend)
  ret float %result
}

define float @negsub_f32(float %a, float %b, float %c) #0 {
  %negative_factor = fneg float %a
  %negative_addend = fneg float %c
  %result = call float @llvm.fmuladd.f32(float %negative_factor, float %b, float %negative_addend)
  ret float %result
}

define float @memory_addend_f32(float %a, float %b, ptr %p) #0 {
  %c = load float, ptr %p, align 1
  %negative_addend = fneg float %c
  %result = call float @llvm.fmuladd.f32(float %a, float %b, float %negative_addend)
  ret float %result
}

define float @memory_factor_f32(ptr %p, float %b, float %c) #0 {
  %a = load float, ptr %p, align 1
  %negative_factor = fneg float %a
  %negative_addend = fneg float %c
  %result = call float @llvm.fmuladd.f32(float %negative_factor, float %b, float %negative_addend)
  ret float %result
}

define double @sub_f64(double %a, double %b, double %c) #0 {
  %negative_addend = fneg double %c
  %result = call double @llvm.fmuladd.f64(double %a, double %b, double %negative_addend)
  ret double %result
}

define double @negsub_f64(double %a, double %b, double %c) #0 {
  %negative_factor = fneg double %a
  %negative_addend = fneg double %c
  %result = call double @llvm.fmuladd.f64(double %negative_factor, double %b, double %negative_addend)
  ret double %result
}

define double @memory_addend_f64(double %a, double %b, ptr %p) #0 {
  %c = load double, ptr %p, align 1
  %negative_addend = fneg double %c
  %result = call double @llvm.fmuladd.f64(double %a, double %b, double %negative_addend)
  ret double %result
}

define double @memory_factor_f64(ptr %p, double %b, double %c) #0 {
  %a = load double, ptr %p, align 1
  %negative_factor = fneg double %a
  %negative_addend = fneg double %c
  %result = call double @llvm.fmuladd.f64(double %negative_factor, double %b, double %negative_addend)
  ret double %result
}

define void @sub_v4f32(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <4 x float>, ptr %pa, align 1
  %b = load <4 x float>, ptr %pb, align 1
  %c = load <4 x float>, ptr %pc, align 1
  %negative_addend = fneg <4 x float> %c
  %result = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a, <4 x float> %b, <4 x float> %negative_addend)
  store <4 x float> %a, ptr %pa, align 1
  store <4 x float> %b, ptr %pb, align 1
  store <4 x float> %c, ptr %pc, align 1
  store <4 x float> %result, ptr %out, align 1
  ret void
}

define void @negsub_v4f32(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <4 x float>, ptr %pa, align 1
  %b = load <4 x float>, ptr %pb, align 1
  %c = load <4 x float>, ptr %pc, align 1
  %negative_factor = fneg <4 x float> %a
  %negative_addend = fneg <4 x float> %c
  %result = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %negative_factor, <4 x float> %b, <4 x float> %negative_addend)
  store <4 x float> %a, ptr %pa, align 1
  store <4 x float> %b, ptr %pb, align 1
  store <4 x float> %c, ptr %pc, align 1
  store <4 x float> %result, ptr %out, align 1
  ret void
}

define void @memory_addend_v4f32(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <4 x float>, ptr %pa, align 1
  %b = load <4 x float>, ptr %pb, align 1
  %c = load <4 x float>, ptr %pc, align 1
  %negative_addend = fneg <4 x float> %c
  %result = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a, <4 x float> %b, <4 x float> %negative_addend)
  store <4 x float> %result, ptr %out, align 1
  ret void
}

define void @memory_factor_v4f32(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <4 x float>, ptr %pa, align 1
  %b = load <4 x float>, ptr %pb, align 1
  %c = load <4 x float>, ptr %pc, align 1
  %negative_factor = fneg <4 x float> %a
  %negative_addend = fneg <4 x float> %c
  %result = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %negative_factor, <4 x float> %b, <4 x float> %negative_addend)
  store <4 x float> %c, ptr %pc, align 1
  store <4 x float> %result, ptr %out, align 1
  ret void
}

define void @sub_v2f64(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <2 x double>, ptr %pa, align 1
  %b = load <2 x double>, ptr %pb, align 1
  %c = load <2 x double>, ptr %pc, align 1
  %negative_addend = fneg <2 x double> %c
  %result = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %a, <2 x double> %b, <2 x double> %negative_addend)
  store <2 x double> %a, ptr %pa, align 1
  store <2 x double> %b, ptr %pb, align 1
  store <2 x double> %c, ptr %pc, align 1
  store <2 x double> %result, ptr %out, align 1
  ret void
}

define void @negsub_v2f64(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <2 x double>, ptr %pa, align 1
  %b = load <2 x double>, ptr %pb, align 1
  %c = load <2 x double>, ptr %pc, align 1
  %negative_factor = fneg <2 x double> %a
  %negative_addend = fneg <2 x double> %c
  %result = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %negative_factor, <2 x double> %b, <2 x double> %negative_addend)
  store <2 x double> %a, ptr %pa, align 1
  store <2 x double> %b, ptr %pb, align 1
  store <2 x double> %c, ptr %pc, align 1
  store <2 x double> %result, ptr %out, align 1
  ret void
}

define void @memory_addend_v2f64(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <2 x double>, ptr %pa, align 1
  %b = load <2 x double>, ptr %pb, align 1
  %c = load <2 x double>, ptr %pc, align 1
  %negative_addend = fneg <2 x double> %c
  %result = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %a, <2 x double> %b, <2 x double> %negative_addend)
  store <2 x double> %result, ptr %out, align 1
  ret void
}

define void @memory_factor_v2f64(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <2 x double>, ptr %pa, align 1
  %b = load <2 x double>, ptr %pb, align 1
  %c = load <2 x double>, ptr %pc, align 1
  %negative_factor = fneg <2 x double> %a
  %negative_addend = fneg <2 x double> %c
  %result = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %negative_factor, <2 x double> %b, <2 x double> %negative_addend)
  store <2 x double> %c, ptr %pc, align 1
  store <2 x double> %result, ptr %out, align 1
  ret void
}

define void @sub_v8f32(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <8 x float>, ptr %pa, align 1
  %b = load <8 x float>, ptr %pb, align 1
  %c = load <8 x float>, ptr %pc, align 1
  %negative_addend = fneg <8 x float> %c
  %result = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %a, <8 x float> %b, <8 x float> %negative_addend)
  store <8 x float> %a, ptr %pa, align 1
  store <8 x float> %b, ptr %pb, align 1
  store <8 x float> %c, ptr %pc, align 1
  store <8 x float> %result, ptr %out, align 1
  ret void
}

define void @negsub_v8f32(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <8 x float>, ptr %pa, align 1
  %b = load <8 x float>, ptr %pb, align 1
  %c = load <8 x float>, ptr %pc, align 1
  %negative_factor = fneg <8 x float> %a
  %negative_addend = fneg <8 x float> %c
  %result = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %negative_factor, <8 x float> %b, <8 x float> %negative_addend)
  store <8 x float> %a, ptr %pa, align 1
  store <8 x float> %b, ptr %pb, align 1
  store <8 x float> %c, ptr %pc, align 1
  store <8 x float> %result, ptr %out, align 1
  ret void
}

define void @memory_addend_v8f32(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <8 x float>, ptr %pa, align 1
  %b = load <8 x float>, ptr %pb, align 1
  %c = load <8 x float>, ptr %pc, align 1
  %negative_addend = fneg <8 x float> %c
  %result = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %a, <8 x float> %b, <8 x float> %negative_addend)
  store <8 x float> %result, ptr %out, align 1
  ret void
}

define void @memory_factor_v8f32(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <8 x float>, ptr %pa, align 1
  %b = load <8 x float>, ptr %pb, align 1
  %c = load <8 x float>, ptr %pc, align 1
  %negative_factor = fneg <8 x float> %a
  %negative_addend = fneg <8 x float> %c
  %result = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %negative_factor, <8 x float> %b, <8 x float> %negative_addend)
  store <8 x float> %c, ptr %pc, align 1
  store <8 x float> %result, ptr %out, align 1
  ret void
}

define void @sub_v4f64(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <4 x double>, ptr %pa, align 1
  %b = load <4 x double>, ptr %pb, align 1
  %c = load <4 x double>, ptr %pc, align 1
  %negative_addend = fneg <4 x double> %c
  %result = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %a, <4 x double> %b, <4 x double> %negative_addend)
  store <4 x double> %a, ptr %pa, align 1
  store <4 x double> %b, ptr %pb, align 1
  store <4 x double> %c, ptr %pc, align 1
  store <4 x double> %result, ptr %out, align 1
  ret void
}

define void @negsub_v4f64(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <4 x double>, ptr %pa, align 1
  %b = load <4 x double>, ptr %pb, align 1
  %c = load <4 x double>, ptr %pc, align 1
  %negative_factor = fneg <4 x double> %a
  %negative_addend = fneg <4 x double> %c
  %result = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %negative_factor, <4 x double> %b, <4 x double> %negative_addend)
  store <4 x double> %a, ptr %pa, align 1
  store <4 x double> %b, ptr %pb, align 1
  store <4 x double> %c, ptr %pc, align 1
  store <4 x double> %result, ptr %out, align 1
  ret void
}

define void @memory_addend_v4f64(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <4 x double>, ptr %pa, align 1
  %b = load <4 x double>, ptr %pb, align 1
  %c = load <4 x double>, ptr %pc, align 1
  %negative_addend = fneg <4 x double> %c
  %result = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %a, <4 x double> %b, <4 x double> %negative_addend)
  store <4 x double> %result, ptr %out, align 1
  ret void
}

define void @memory_factor_v4f64(ptr %pa, ptr %pb, ptr %pc, ptr %out) #0 {
  %a = load <4 x double>, ptr %pa, align 1
  %b = load <4 x double>, ptr %pb, align 1
  %c = load <4 x double>, ptr %pc, align 1
  %negative_factor = fneg <4 x double> %a
  %negative_addend = fneg <4 x double> %c
  %result = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %negative_factor, <4 x double> %b, <4 x double> %negative_addend)
  store <4 x double> %c, ptr %pc, align 1
  store <4 x double> %result, ptr %out, align 1
  ret void
}

; The ffbench/Ooura shape: preserve the rounded multiply, move only its sign.
define double @product_addend(double %a, double %b, double %c, double %d) #0 {
  %negative = fneg double %c
  %product = fmul double %negative, %d
  %result = call double @llvm.fmuladd.f64(double %a, double %b, double %product)
  ret double %result
}

; Another use of the signed product prevents moving its sign through FMUL.
define double @shared_product(double %a, double %b, double %c, double %d, ptr %out) #0 {
  %negative = fneg double %c
  %product = fmul double %negative, %d
  store double %product, ptr %out
  %result = call double @llvm.fmuladd.f64(double %a, double %b, double %product)
  ret double %result
}

; A separately used negation remains available while its FMA use absorbs it.
define double @shared_negation(double %a, double %b, double %c, ptr %out) #0 {
  %negative = fneg double %c
  store double %negative, ptr %out
  %result = call double @llvm.fmuladd.f64(double %a, double %b, double %negative)
  ret double %result
}

; Neither propagation nor signed FMA selection applies without FMA support.
define double @without_fma(double %a, double %b, double %c, double %d) {
  %negative = fneg double %c
  %product = fmul double %negative, %d
  %result = call double @llvm.fmuladd.f64(double %a, double %b, double %product)
  ret double %result
}

define void @splat_product_addend(ptr %pa, ptr %pb, double %c, ptr %pd, ptr %out) #0 {
  %a = load <4 x double>, ptr %pa, align 1
  %b = load <4 x double>, ptr %pb, align 1
  %d = load <4 x double>, ptr %pd, align 1
  %negative = fneg nnan double %c
  %insert = insertelement <4 x double> poison, double %negative, i32 0
  %splat = shufflevector <4 x double> %insert, <4 x double> poison, <4 x i32> zeroinitializer
  %product = fmul <4 x double> %splat, %d
  %result = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %a, <4 x double> %b, <4 x double> %product)
  store <4 x double> %result, ptr %out, align 1
  ret void
}

attributes #0 = { "target-features"="+avx2,+fma" }

; The selected FMA, not just the absorbed negation, must pass load folding's
; dependency check. Its other factor reads after a store aliasing the addend.
define double @load_barrier(double %b, ptr %p) #0 {
  %c = load double, ptr %p
  %n = fneg double %c
  store double 42.0, ptr %p
  %a = load double, ptr %p
  %r = call double @llvm.fmuladd.f64(double %a, double %b, double %n)
  ret double %r
}

define void @vector_load_barrier(ptr %p, ptr %q, ptr %out) #0 {
  %c = load <2 x double>, ptr %p, align 16
  %n = fneg <2 x double> %c
  store <2 x double> <double 42.0, double 7.0>, ptr %p, align 16
  %a = load <2 x double>, ptr %p, align 16
  %b = load <2 x double>, ptr %q, align 16
  %r = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %a, <2 x double> %b, <2 x double> %n)
  store <2 x double> %r, ptr %out, align 16
  ret void
}

; The sign also has an observable use outside the FMA.
define double @shared_load(double %a, double %b, ptr %p, ptr %out) #0 {
  %c = load double, ptr %p
  %n = fneg double %c
  %r = call double @llvm.fmuladd.f64(double %a, double %b, double %n)
  store double 42.0, ptr %p
  store double %n, ptr %out
  ret double %r
}
