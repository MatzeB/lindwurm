; Vector llvm.fmuladd by target features. With FMA, a packed 128-bit one is
; vfmadd213pd, a wider one, which the SSE2 policy scalarizes, one
; vfmadd213sd/ss per lane; without FMA, mulpd/addpd, or mulsd/addsd per lane.
; A 128-bit one in a graph the policy scalarizes for another operation goes
; lane by lane too. llvm.fmuladd permits the two roundings; llvm.fma would
; not, and is rejected rather than expanded (cg.vector_fmuladd_features.t).
; vector_fmuladd_features_check.ll runs them where the CPU has FMA.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @v2f64_fma(ptr %a, ptr %b, ptr %c, ptr %o) #0 {
  %x = load <2 x double>, ptr %a, align 8
  %y = load <2 x double>, ptr %b, align 8
  %z = load <2 x double>, ptr %c, align 8
  %r = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %x, <2 x double> %y, <2 x double> %z)
  store <2 x double> %r, ptr %o, align 8
  ret void
}
define void @v4f64_fma(ptr %a, ptr %b, ptr %c, ptr %o) #0 {
  %x = load <4 x double>, ptr %a, align 8
  %y = load <4 x double>, ptr %b, align 8
  %z = load <4 x double>, ptr %c, align 8
  %r = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %x, <4 x double> %y, <4 x double> %z)
  store <4 x double> %r, ptr %o, align 8
  ret void
}
define void @v8f32_fma(ptr %a, ptr %b, ptr %c, ptr %o) #0 {
  %x = load <8 x float>, ptr %a, align 4
  %y = load <8 x float>, ptr %b, align 4
  %z = load <8 x float>, ptr %c, align 4
  %r = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %x, <8 x float> %y, <8 x float> %z)
  store <8 x float> %r, ptr %o, align 4
  ret void
}
define void @v2f64_nofma(ptr %a, ptr %b, ptr %c, ptr %o) #1 {
  %x = load <2 x double>, ptr %a, align 8
  %y = load <2 x double>, ptr %b, align 8
  %z = load <2 x double>, ptr %c, align 8
  %r = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %x, <2 x double> %y, <2 x double> %z)
  store <2 x double> %r, ptr %o, align 8
  ret void
}
define void @v4f64_nofma(ptr %a, ptr %b, ptr %c, ptr %o) #1 {
  %x = load <4 x double>, ptr %a, align 8
  %y = load <4 x double>, ptr %b, align 8
  %z = load <4 x double>, ptr %c, align 8
  %r = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %x, <4 x double> %y, <4 x double> %z)
  store <4 x double> %r, ptr %o, align 8
  ret void
}
define void @v8f32_nofma(ptr %a, ptr %b, ptr %c, ptr %o) #1 {
  %x = load <8 x float>, ptr %a, align 4
  %y = load <8 x float>, ptr %b, align 4
  %z = load <8 x float>, ptr %c, align 4
  %r = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %x, <8 x float> %y, <8 x float> %z)
  store <8 x float> %r, ptr %o, align 4
  ret void
}

; The division scalarizes the graph, the fmuladd with it.
define void @v2f64_scalarized_fma(ptr %a, ptr %b, ptr %c, ptr %o, ptr %n, ptr %d) #0 {
  %x = load <2 x double>, ptr %a, align 8
  %y = load <2 x double>, ptr %b, align 8
  %z = load <2 x double>, ptr %c, align 8
  %r = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %x, <2 x double> %y, <2 x double> %z)
  store <2 x double> %r, ptr %o, align 8
  %u = load <2 x i64>, ptr %n, align 8
  %q = udiv <2 x i64> %u, <i64 3, i64 7>
  store <2 x i64> %q, ptr %d, align 8
  ret void
}

declare <2 x double> @llvm.fmuladd.v2f64(<2 x double>, <2 x double>, <2 x double>)
declare <4 x double> @llvm.fmuladd.v4f64(<4 x double>, <4 x double>, <4 x double>)
declare <8 x float> @llvm.fmuladd.v8f32(<8 x float>, <8 x float>, <8 x float>)
attributes #0 = { "target-cpu"="x86-64" "target-features"="+avx,+avx2,+fma,+sse2" }
attributes #1 = { "target-cpu"="x86-64" "target-features"="+sse2" }
