target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; AVX-512 operations with a rounding of their own, as matrix kernels with
; functions for single targets use them: 8 nearest, 9 down, 10 up, 11 to zero.

define void @add_ps(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <16 x float>, ptr %p0, align 1
  %a1 = load <16 x float>, ptr %p1, align 1
  %r = call <16 x float> @llvm.x86.avx512.add.ps.512(<16 x float> %a0, <16 x float> %a1, i32 9)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @add_pd(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <8 x double>, ptr %p0, align 1
  %a1 = load <8 x double>, ptr %p1, align 1
  %r = call <8 x double> @llvm.x86.avx512.add.pd.512(<8 x double> %a0, <8 x double> %a1, i32 9)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @sub_ps(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <16 x float>, ptr %p0, align 1
  %a1 = load <16 x float>, ptr %p1, align 1
  %r = call <16 x float> @llvm.x86.avx512.sub.ps.512(<16 x float> %a0, <16 x float> %a1, i32 10)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @sub_pd(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <8 x double>, ptr %p0, align 1
  %a1 = load <8 x double>, ptr %p1, align 1
  %r = call <8 x double> @llvm.x86.avx512.sub.pd.512(<8 x double> %a0, <8 x double> %a1, i32 10)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @mul_ps(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <16 x float>, ptr %p0, align 1
  %a1 = load <16 x float>, ptr %p1, align 1
  %r = call <16 x float> @llvm.x86.avx512.mul.ps.512(<16 x float> %a0, <16 x float> %a1, i32 11)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @mul_pd(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <8 x double>, ptr %p0, align 1
  %a1 = load <8 x double>, ptr %p1, align 1
  %r = call <8 x double> @llvm.x86.avx512.mul.pd.512(<8 x double> %a0, <8 x double> %a1, i32 11)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @div_ps(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <16 x float>, ptr %p0, align 1
  %a1 = load <16 x float>, ptr %p1, align 1
  %r = call <16 x float> @llvm.x86.avx512.div.ps.512(<16 x float> %a0, <16 x float> %a1, i32 8)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @div_pd(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <8 x double>, ptr %p0, align 1
  %a1 = load <8 x double>, ptr %p1, align 1
  %r = call <8 x double> @llvm.x86.avx512.div.pd.512(<8 x double> %a0, <8 x double> %a1, i32 8)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @mul_current(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <16 x float>, ptr %p0, align 1
  %a1 = load <16 x float>, ptr %p1, align 1
  %r = call <16 x float> @llvm.x86.avx512.mul.ps.512(<16 x float> %a0, <16 x float> %a1, i32 4)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @sqrt_ps(ptr %out, ptr %p0) #0 {
  %a0 = load <16 x float>, ptr %p0, align 1
  %r = call <16 x float> @llvm.x86.avx512.sqrt.ps.512(<16 x float> %a0, i32 10)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @sqrt_pd(ptr %out, ptr %p0) #0 {
  %a0 = load <8 x double>, ptr %p0, align 1
  %r = call <8 x double> @llvm.x86.avx512.sqrt.pd.512(<8 x double> %a0, i32 9)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fma_ps(ptr %out, ptr %p0, ptr %p1, ptr %p2) #0 {
  %a0 = load <16 x float>, ptr %p0, align 1
  %a1 = load <16 x float>, ptr %p1, align 1
  %a2 = load <16 x float>, ptr %p2, align 1
  %r = call <16 x float> @llvm.x86.avx512.vfmadd.ps.512(<16 x float> %a0, <16 x float> %a1, <16 x float> %a2, i32 9)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @fma_pd(ptr %out, ptr %p0, ptr %p1, ptr %p2) #0 {
  %a0 = load <8 x double>, ptr %p0, align 1
  %a1 = load <8 x double>, ptr %p1, align 1
  %a2 = load <8 x double>, ptr %p2, align 1
  %r = call <8 x double> @llvm.x86.avx512.vfmadd.pd.512(<8 x double> %a0, <8 x double> %a1, <8 x double> %a2, i32 10)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @sitofp_v16i32_v16f32(ptr %out, ptr %p0) #0 {
  %a0 = load <16 x i32>, ptr %p0, align 1
  %r = call <16 x float> @llvm.x86.avx512.sitofp.round.v16f32.v16i32(<16 x i32> %a0, i32 10)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @sitofp_v8i64_v8f32(ptr %out, ptr %p0) #0 {
  %a0 = load <8 x i64>, ptr %p0, align 1
  %r = call <8 x float> @llvm.x86.avx512.sitofp.round.v8f32.v8i64(<8 x i64> %a0, i32 10)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @sitofp_v8i64_v8f64(ptr %out, ptr %p0) #0 {
  %a0 = load <8 x i64>, ptr %p0, align 1
  %r = call <8 x double> @llvm.x86.avx512.sitofp.round.v8f64.v8i64(<8 x i64> %a0, i32 10)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @uitofp_v16i32_v16f32(ptr %out, ptr %p0) #0 {
  %a0 = load <16 x i32>, ptr %p0, align 1
  %r = call <16 x float> @llvm.x86.avx512.uitofp.round.v16f32.v16i32(<16 x i32> %a0, i32 10)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @uitofp_v8i64_v8f32(ptr %out, ptr %p0) #0 {
  %a0 = load <8 x i64>, ptr %p0, align 1
  %r = call <8 x float> @llvm.x86.avx512.uitofp.round.v8f32.v8i64(<8 x i64> %a0, i32 10)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @uitofp_v8i64_v8f64(ptr %out, ptr %p0) #0 {
  %a0 = load <8 x i64>, ptr %p0, align 1
  %r = call <8 x double> @llvm.x86.avx512.uitofp.round.v8f64.v8i64(<8 x i64> %a0, i32 10)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @multishift_128(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <16 x i8>, ptr %p0, align 1
  %a1 = load <16 x i8>, ptr %p1, align 1
  %r = call <16 x i8> @llvm.x86.avx512.pmultishift.qb.128(<16 x i8> %a0, <16 x i8> %a1)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @madd52l_128(ptr %out, ptr %p0, ptr %p1, ptr %p2) #0 {
  %a0 = load <2 x i64>, ptr %p0, align 1
  %a1 = load <2 x i64>, ptr %p1, align 1
  %a2 = load <2 x i64>, ptr %p2, align 1
  %r = call <2 x i64> @llvm.x86.avx512.vpmadd52l.uq.128(<2 x i64> %a0, <2 x i64> %a1, <2 x i64> %a2)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @madd52h_128(ptr %out, ptr %p0, ptr %p1, ptr %p2) #0 {
  %a0 = load <2 x i64>, ptr %p0, align 1
  %a1 = load <2 x i64>, ptr %p1, align 1
  %a2 = load <2 x i64>, ptr %p2, align 1
  %r = call <2 x i64> @llvm.x86.avx512.vpmadd52h.uq.128(<2 x i64> %a0, <2 x i64> %a1, <2 x i64> %a2)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @conflict_d_128(ptr %out, ptr %p0) #0 {
  %a0 = load <4 x i32>, ptr %p0, align 1
  %r = call <4 x i32> @llvm.x86.avx512.conflict.d.128(<4 x i32> %a0)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @conflict_q_128(ptr %out, ptr %p0) #0 {
  %a0 = load <2 x i64>, ptr %p0, align 1
  %r = call <2 x i64> @llvm.x86.avx512.conflict.q.128(<2 x i64> %a0)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @multishift_256(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <32 x i8>, ptr %p0, align 1
  %a1 = load <32 x i8>, ptr %p1, align 1
  %r = call <32 x i8> @llvm.x86.avx512.pmultishift.qb.256(<32 x i8> %a0, <32 x i8> %a1)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @madd52l_256(ptr %out, ptr %p0, ptr %p1, ptr %p2) #0 {
  %a0 = load <4 x i64>, ptr %p0, align 1
  %a1 = load <4 x i64>, ptr %p1, align 1
  %a2 = load <4 x i64>, ptr %p2, align 1
  %r = call <4 x i64> @llvm.x86.avx512.vpmadd52l.uq.256(<4 x i64> %a0, <4 x i64> %a1, <4 x i64> %a2)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @madd52h_256(ptr %out, ptr %p0, ptr %p1, ptr %p2) #0 {
  %a0 = load <4 x i64>, ptr %p0, align 1
  %a1 = load <4 x i64>, ptr %p1, align 1
  %a2 = load <4 x i64>, ptr %p2, align 1
  %r = call <4 x i64> @llvm.x86.avx512.vpmadd52h.uq.256(<4 x i64> %a0, <4 x i64> %a1, <4 x i64> %a2)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @conflict_d_256(ptr %out, ptr %p0) #0 {
  %a0 = load <8 x i32>, ptr %p0, align 1
  %r = call <8 x i32> @llvm.x86.avx512.conflict.d.256(<8 x i32> %a0)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @conflict_q_256(ptr %out, ptr %p0) #0 {
  %a0 = load <4 x i64>, ptr %p0, align 1
  %r = call <4 x i64> @llvm.x86.avx512.conflict.q.256(<4 x i64> %a0)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @multishift_512(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <64 x i8>, ptr %p0, align 1
  %a1 = load <64 x i8>, ptr %p1, align 1
  %r = call <64 x i8> @llvm.x86.avx512.pmultishift.qb.512(<64 x i8> %a0, <64 x i8> %a1)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @madd52l_512(ptr %out, ptr %p0, ptr %p1, ptr %p2) #0 {
  %a0 = load <8 x i64>, ptr %p0, align 1
  %a1 = load <8 x i64>, ptr %p1, align 1
  %a2 = load <8 x i64>, ptr %p2, align 1
  %r = call <8 x i64> @llvm.x86.avx512.vpmadd52l.uq.512(<8 x i64> %a0, <8 x i64> %a1, <8 x i64> %a2)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @madd52h_512(ptr %out, ptr %p0, ptr %p1, ptr %p2) #0 {
  %a0 = load <8 x i64>, ptr %p0, align 1
  %a1 = load <8 x i64>, ptr %p1, align 1
  %a2 = load <8 x i64>, ptr %p2, align 1
  %r = call <8 x i64> @llvm.x86.avx512.vpmadd52h.uq.512(<8 x i64> %a0, <8 x i64> %a1, <8 x i64> %a2)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @conflict_d_512(ptr %out, ptr %p0) #0 {
  %a0 = load <16 x i32>, ptr %p0, align 1
  %r = call <16 x i32> @llvm.x86.avx512.conflict.d.512(<16 x i32> %a0)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @conflict_q_512(ptr %out, ptr %p0) #0 {
  %a0 = load <8 x i64>, ptr %p0, align 1
  %r = call <8 x i64> @llvm.x86.avx512.conflict.q.512(<8 x i64> %a0)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

; Sources in registers, where the others load them.
define <16 x i32> @conflict_register(<16 x i32> %a) #0 {
  %r = call <16 x i32> @llvm.x86.avx512.conflict.d.512(<16 x i32> %a)
  ret <16 x i32> %r
}

define <8 x double> @sqrt_register(<8 x double> %a) #0 {
  %r = call <8 x double> @llvm.x86.avx512.sqrt.pd.512(<8 x double> %a, i32 11)
  ret <8 x double> %r
}

; The mask of a masked intrinsic is a select around the call.
define void @mul_masked(ptr %out, ptr %p0, ptr %p1) #0 {
  %a0 = load <16 x float>, ptr %p0, align 1
  %a1 = load <16 x float>, ptr %p1, align 1
  %r = call <16 x float> @llvm.x86.avx512.mul.ps.512(<16 x float> %a0, <16 x float> %a1, i32 9)
  %m = bitcast i16 21845 to <16 x i1>
  %s = select <16 x i1> %m, <16 x float> %r, <16 x float> %a0
  store <16 x float> %s, ptr %out, align 1
  ret void
}

define <32 x half> @add_ph(<32 x half> %a0, <32 x half> %a1) #1 {
  %r = call <32 x half> @llvm.x86.avx512fp16.add.ph.512(<32 x half> %a0, <32 x half> %a1, i32 11)
  ret <32 x half> %r
}

define <32 x half> @sqrt_ph(<32 x half> %a0) #1 {
  %r = call <32 x half> @llvm.x86.avx512fp16.sqrt.ph.512(<32 x half> %a0, i32 11)
  ret <32 x half> %r
}

define <32 x half> @vfmadd_ph(<32 x half> %a0, <32 x half> %a1, <32 x half> %a2) #1 {
  %r = call <32 x half> @llvm.x86.avx512fp16.vfmadd.ph.512(<32 x half> %a0, <32 x half> %a1, <32 x half> %a2, i32 11)
  ret <32 x half> %r
}

define <32 x half> @uitofp_ph(<32 x i16> %a0) #1 {
  %r = call <32 x half> @llvm.x86.avx512.uitofp.round.v32f16.v32i16(<32 x i16> %a0, i32 8)
  ret <32 x half> %r
}

declare <16 x float> @llvm.x86.avx512.add.ps.512(<16 x float>, <16 x float>, i32 immarg)
declare <8 x double> @llvm.x86.avx512.add.pd.512(<8 x double>, <8 x double>, i32 immarg)
declare <16 x float> @llvm.x86.avx512.sub.ps.512(<16 x float>, <16 x float>, i32 immarg)
declare <8 x double> @llvm.x86.avx512.sub.pd.512(<8 x double>, <8 x double>, i32 immarg)
declare <16 x float> @llvm.x86.avx512.mul.ps.512(<16 x float>, <16 x float>, i32 immarg)
declare <8 x double> @llvm.x86.avx512.mul.pd.512(<8 x double>, <8 x double>, i32 immarg)
declare <16 x float> @llvm.x86.avx512.div.ps.512(<16 x float>, <16 x float>, i32 immarg)
declare <8 x double> @llvm.x86.avx512.div.pd.512(<8 x double>, <8 x double>, i32 immarg)
declare <16 x float> @llvm.x86.avx512.sqrt.ps.512(<16 x float>, i32 immarg)
declare <8 x double> @llvm.x86.avx512.sqrt.pd.512(<8 x double>, i32 immarg)
declare <16 x float> @llvm.x86.avx512.vfmadd.ps.512(<16 x float>, <16 x float>, <16 x float>, i32 immarg)
declare <8 x double> @llvm.x86.avx512.vfmadd.pd.512(<8 x double>, <8 x double>, <8 x double>, i32 immarg)
declare <16 x float> @llvm.x86.avx512.sitofp.round.v16f32.v16i32(<16 x i32>, i32 immarg)
declare <8 x float> @llvm.x86.avx512.sitofp.round.v8f32.v8i64(<8 x i64>, i32 immarg)
declare <8 x double> @llvm.x86.avx512.sitofp.round.v8f64.v8i64(<8 x i64>, i32 immarg)
declare <16 x float> @llvm.x86.avx512.uitofp.round.v16f32.v16i32(<16 x i32>, i32 immarg)
declare <8 x float> @llvm.x86.avx512.uitofp.round.v8f32.v8i64(<8 x i64>, i32 immarg)
declare <8 x double> @llvm.x86.avx512.uitofp.round.v8f64.v8i64(<8 x i64>, i32 immarg)
declare <16 x i8> @llvm.x86.avx512.pmultishift.qb.128(<16 x i8>, <16 x i8>)
declare <2 x i64> @llvm.x86.avx512.vpmadd52l.uq.128(<2 x i64>, <2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.x86.avx512.vpmadd52h.uq.128(<2 x i64>, <2 x i64>, <2 x i64>)
declare <4 x i32> @llvm.x86.avx512.conflict.d.128(<4 x i32>)
declare <2 x i64> @llvm.x86.avx512.conflict.q.128(<2 x i64>)
declare <32 x i8> @llvm.x86.avx512.pmultishift.qb.256(<32 x i8>, <32 x i8>)
declare <4 x i64> @llvm.x86.avx512.vpmadd52l.uq.256(<4 x i64>, <4 x i64>, <4 x i64>)
declare <4 x i64> @llvm.x86.avx512.vpmadd52h.uq.256(<4 x i64>, <4 x i64>, <4 x i64>)
declare <8 x i32> @llvm.x86.avx512.conflict.d.256(<8 x i32>)
declare <4 x i64> @llvm.x86.avx512.conflict.q.256(<4 x i64>)
declare <64 x i8> @llvm.x86.avx512.pmultishift.qb.512(<64 x i8>, <64 x i8>)
declare <8 x i64> @llvm.x86.avx512.vpmadd52l.uq.512(<8 x i64>, <8 x i64>, <8 x i64>)
declare <8 x i64> @llvm.x86.avx512.vpmadd52h.uq.512(<8 x i64>, <8 x i64>, <8 x i64>)
declare <16 x i32> @llvm.x86.avx512.conflict.d.512(<16 x i32>)
declare <8 x i64> @llvm.x86.avx512.conflict.q.512(<8 x i64>)
declare <32 x half> @llvm.x86.avx512fp16.add.ph.512(<32 x half>, <32 x half>, i32 immarg)
declare <32 x half> @llvm.x86.avx512fp16.sqrt.ph.512(<32 x half>, i32 immarg)
declare <32 x half> @llvm.x86.avx512fp16.vfmadd.ph.512(<32 x half>, <32 x half>, <32 x half>, i32 immarg)
declare <32 x half> @llvm.x86.avx512.uitofp.round.v32f16.v32i16(<32 x i16>, i32 immarg)

attributes #0 = { "target-cpu"="znver4" }
attributes #1 = { "target-cpu"="sapphirerapids" }
