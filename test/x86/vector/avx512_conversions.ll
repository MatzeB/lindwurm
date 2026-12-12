; Masked AVX-512 lane conversions and approximate reciprocals
; (x86/isel/masked_conversions.py, x86/isel/simd_intrinsics.py): i8 masks
; of two and four lanes, rounding down and toward zero before converting,
; the unmasked forms as one instruction, and a compress of four lanes. Assembly:
; avx512_conversions_asm.mi; avx512_conversions_check.ll runs them.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define <2 x i64> @cvtpd2qq128(<2 x double> %a, <2 x i64> %s, i8 %k) #0 {
  %r = call <2 x i64> @llvm.x86.avx512.mask.cvtpd2qq.128(<2 x double> %a, <2 x i64> %s, i8 %k)
  ret <2 x i64> %r
}

define <4 x i64> @cvttps2uqq256(<4 x float> %a, <4 x i64> %s, i8 %k) #0 {
  %r = call <4 x i64> @llvm.x86.avx512.mask.cvttps2uqq.256(<4 x float> %a, <4 x i64> %s, i8 %k)
  ret <4 x i64> %r
}

define void @cvtpd2qq512_down(ptr %d, ptr %p) #0 {
  %a = load <8 x double>, ptr %p
  %r = call <8 x i64> @llvm.x86.avx512.mask.cvtpd2qq.512(<8 x double> %a, <8 x i64> poison, i8 -1, i32 9)
  store <8 x i64> %r, ptr %d
  ret void
}

define void @cvtpd2udq512(ptr %d, ptr %p, ptr %s, i8 %k) #0 {
  %a = load <8 x double>, ptr %p
  %src = load <8 x i32>, ptr %s
  %r = call <8 x i32> @llvm.x86.avx512.mask.cvttpd2udq.512(<8 x double> %a, <8 x i32> %src, i8 %k, i32 4)
  store <8 x i32> %r, ptr %d
  ret void
}

define void @cvtps2pd512(ptr %d, ptr %p) #0 {
  %a = load <8 x float>, ptr %p
  %r = call <8 x double> @llvm.x86.avx512.mask.cvtps2pd.512(<8 x float> %a, <8 x double> poison, i8 -1, i32 4)
  store <8 x double> %r, ptr %d
  ret void
}

define <4 x float> @rcp14(<4 x float> %a, <4 x float> %s, i8 %k) #0 {
  %r = call <4 x float> @llvm.x86.avx512.rcp14.ps.128(<4 x float> %a, <4 x float> %s, i8 %k)
  ret <4 x float> %r
}

define void @rsqrt14_512(ptr %d, ptr %p) #0 {
  %a = load <8 x double>, ptr %p
  %r = call <8 x double> @llvm.x86.avx512.rsqrt14.pd.512(<8 x double> %a, <8 x double> poison, i8 -1)
  store <8 x double> %r, ptr %d
  ret void
}

; A four-lane compress, whose mask comes from a <4 x i1>.
define <4 x i64> @compress256(<4 x i64> %a, <4 x i64> %s, i8 %k) #0 {
  %bits = bitcast i8 %k to <8 x i1>
  %m = shufflevector <8 x i1> %bits, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i64> @llvm.x86.avx512.mask.compress.v4i64(<4 x i64> %a, <4 x i64> %s, <4 x i1> %m)
  ret <4 x i64> %r
}

; The EVEX conversion reads its source from memory.
define <4 x i64> @cvtpd2uqq256_load(ptr %p) #0 {
  %a = load <4 x double>, ptr %p, align 8
  %r = call <4 x i64> @llvm.x86.avx512.mask.cvtpd2uqq.256(<4 x double> %a, <4 x i64> poison, i8 -1)
  ret <4 x i64> %r
}

; The conversion to float reads its source from memory.
define void @cvtpd2ps512_load(ptr %d, ptr %p) #0 {
  %a = load <8 x double>, ptr %p, align 8
  %r = call <8 x float> @llvm.x86.avx512.mask.cvtpd2ps.512(<8 x double> %a, <8 x float> poison, i8 -1, i32 4)
  store <8 x float> %r, ptr %d
  ret void
}

declare <8 x float> @llvm.x86.avx512.mask.cvtpd2ps.512(<8 x double>, <8 x float>, i8, i32)
declare <4 x i64> @llvm.x86.avx512.mask.cvtpd2uqq.256(<4 x double>, <4 x i64>, i8)
declare <4 x i64> @llvm.x86.avx512.mask.compress.v4i64(<4 x i64>, <4 x i64>, <4 x i1>)
declare <2 x i64> @llvm.x86.avx512.mask.cvtpd2qq.128(<2 x double>, <2 x i64>, i8)
declare <4 x i64> @llvm.x86.avx512.mask.cvttps2uqq.256(<4 x float>, <4 x i64>, i8)
declare <8 x i64> @llvm.x86.avx512.mask.cvtpd2qq.512(<8 x double>, <8 x i64>, i8, i32)
declare <8 x i32> @llvm.x86.avx512.mask.cvttpd2udq.512(<8 x double>, <8 x i32>, i8, i32)
declare <8 x double> @llvm.x86.avx512.mask.cvtps2pd.512(<8 x float>, <8 x double>, i8, i32)
declare <4 x float> @llvm.x86.avx512.rcp14.ps.128(<4 x float>, <4 x float>, i8)
declare <8 x double> @llvm.x86.avx512.rsqrt14.pd.512(<8 x double>, <8 x double>, i8)

attributes #0 = { "target-cpu"="znver4" "min-legal-vector-width"="512" "target-features"="+avx,+avx2,+f16c,+avx512f,+avx512vl,+avx512bw,+avx512dq,+evex512" }
