; SSE to AVX2 and FMA target intrinsics that Clang 23 emits for
; immintrin.h and that select one instruction each (x86/isel/simd_intrinsics.py):
; reciprocal approximations, conversions, scalar min/max, add-subtract,
; rounding, dot products, sums of absolute differences, scalar compares by
; predicate; and those rewritten into generic MIR
; (x86/isel/generic_intrinsics.py): COMISS/UCOMISS as fcmp of lane 0 and
; fmaddsub as two fma. Selection: sse_avx_intrinsics_asm.mi; the generic
; rewrites run in sse_avx_intrinsics_check.ll.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define <8 x float> @rcp256(<8 x float> %x) #0 {
  %r = call <8 x float> @llvm.x86.avx.rcp.ps.256(<8 x float> %x)
  ret <8 x float> %r
}

define <8 x float> @rsqrt256(<8 x float> %x) #0 {
  %r = call <8 x float> @llvm.x86.avx.rsqrt.ps.256(<8 x float> %x)
  ret <8 x float> %r
}

define <4 x float> @rcp128(<4 x float> %x) {
  %r = call <4 x float> @llvm.x86.sse.rcp.ps(<4 x float> %x)
  ret <4 x float> %r
}

define <4 x float> @rsqrt_ss(<4 x float> %x) {
  %r = call <4 x float> @llvm.x86.sse.rsqrt.ss(<4 x float> %x)
  ret <4 x float> %r
}

define <4 x float> @rcp_ss_avx(<4 x float> %x) #0 {
  %r = call <4 x float> @llvm.x86.sse.rcp.ss(<4 x float> %x)
  ret <4 x float> %r
}

define <4 x i32> @cvtpd2dq256(<4 x double> %x) #0 {
  %r = call <4 x i32> @llvm.x86.avx.cvt.pd2dq.256(<4 x double> %x)
  ret <4 x i32> %r
}

define <4 x float> @cvtpd2ps256(<4 x double> %x) #0 {
  %r = call <4 x float> @llvm.x86.avx.cvt.pd2.ps.256(<4 x double> %x)
  ret <4 x float> %r
}

define <4 x i32> @cvttps2dq(<4 x float> %x) {
  %r = call <4 x i32> @llvm.x86.sse2.cvttps2dq(<4 x float> %x)
  ret <4 x i32> %r
}

define i64 @cvtsd2si64(<2 x double> %x) {
  %r = call i64 @llvm.x86.sse2.cvtsd2si64(<2 x double> %x)
  ret i64 %r
}

define i32 @cvttss2si(<4 x float> %x) #0 {
  %r = call i32 @llvm.x86.sse.cvttss2si(<4 x float> %x)
  ret i32 %r
}

define <4 x float> @cvtsd2ss(<4 x float> %a, <2 x double> %b) {
  %r = call <4 x float> @llvm.x86.sse2.cvtsd2ss(<4 x float> %a, <2 x double> %b)
  ret <4 x float> %r
}

define <2 x double> @max_sd(<2 x double> %a, <2 x double> %b) {
  %r = call <2 x double> @llvm.x86.sse2.max.sd(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <8 x float> @addsub256(<8 x float> %a, <8 x float> %b) #0 {
  %r = call <8 x float> @llvm.x86.avx.addsub.ps.256(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <4 x double> @round256(<4 x double> %a) #0 {
  %r = call <4 x double> @llvm.x86.avx.round.pd.256(<4 x double> %a, i32 9)
  ret <4 x double> %r
}

define <4 x float> @round_ss(<4 x float> %a, <4 x float> %b) #1 {
  %r = call <4 x float> @llvm.x86.sse41.round.ss(<4 x float> %a, <4 x float> %b, i32 10)
  ret <4 x float> %r
}

define <8 x float> @dpps256(<8 x float> %a, <8 x float> %b) #0 {
  %r = call <8 x float> @llvm.x86.avx.dp.ps.256(<8 x float> %a, <8 x float> %b, i8 -15)
  ret <8 x float> %r
}

define <16 x i16> @mpsadbw256(<32 x i8> %a, <32 x i8> %b) #0 {
  %r = call <16 x i16> @llvm.x86.avx2.mpsadbw(<32 x i8> %a, <32 x i8> %b, i8 5)
  ret <16 x i16> %r
}

define <8 x i16> @minpos(<8 x i16> %a) #1 {
  %r = call <8 x i16> @llvm.x86.sse41.phminposuw(<8 x i16> %a)
  ret <8 x i16> %r
}

define <4 x float> @cmp_ss(<4 x float> %a, <4 x float> %b) {
  %r = call <4 x float> @llvm.x86.sse.cmp.ss(<4 x float> %a, <4 x float> %b, i8 5)
  ret <4 x float> %r
}

; A predicate above 7 needs the VEX form.
define <2 x double> @cmp_sd_avx(<2 x double> %a, <2 x double> %b) #0 {
  %r = call <2 x double> @llvm.x86.sse2.cmp.sd(<2 x double> %a, <2 x double> %b, i8 29)
  ret <2 x double> %r
}

define i32 @comieq(<4 x float> %a, <4 x float> %b) {
  %r = call i32 @llvm.x86.sse.comieq.ss(<4 x float> %a, <4 x float> %b)
  ret i32 %r
}

define i32 @comilt(<4 x float> %a, <4 x float> %b) {
  %r = call i32 @llvm.x86.sse.comilt.ss(<4 x float> %a, <4 x float> %b)
  ret i32 %r
}

define i32 @ucomineq_sd(<2 x double> %a, <2 x double> %b) {
  %r = call i32 @llvm.x86.sse2.ucomineq.sd(<2 x double> %a, <2 x double> %b)
  ret i32 %r
}

define i32 @ucomige_sd(<2 x double> %a, <2 x double> %b) {
  %r = call i32 @llvm.x86.sse2.ucomige.sd(<2 x double> %a, <2 x double> %b)
  ret i32 %r
}

define <8 x float> @fmaddsub256(<8 x float> %a, <8 x float> %b, <8 x float> %c) #0 {
  %r = call <8 x float> @llvm.x86.fma.vfmaddsub.ps.256(<8 x float> %a, <8 x float> %b, <8 x float> %c)
  ret <8 x float> %r
}

define <2 x double> @fmaddsub_pd(<2 x double> %a, <2 x double> %b, <2 x double> %c) #0 {
  %r = call <2 x double> @llvm.x86.fma.vfmaddsub.pd(<2 x double> %a, <2 x double> %b, <2 x double> %c)
  ret <2 x double> %r
}

; _mm_cmpeq_epi32() of vectors bitcast from <2 x i64>: a lane compare,
; not a test of the whole register.
define <2 x i64> @cmpeq_epi32(<2 x i64> %a, <2 x i64> %b) #1 {
  %x = bitcast <2 x i64> %a to <4 x i32>
  %y = bitcast <2 x i64> %b to <4 x i32>
  %c = icmp eq <4 x i32> %x, %y
  %s = sext <4 x i1> %c to <4 x i32>
  %r = bitcast <4 x i32> %s to <2 x i64>
  ret <2 x i64> %r
}

; A load folds into the conversion: under AVX at any alignment, the legacy
; SSE form only from 16-byte aligned memory.
define <4 x i32> @cvtps2dq_load(ptr %p) #0 {
  %x = load <4 x float>, ptr %p, align 4
  %r = call <4 x i32> @llvm.x86.sse2.cvtps2dq(<4 x float> %x)
  ret <4 x i32> %r
}

define <4 x float> @cvtph2ps_load(ptr %p) #0 {
  %x = load <8 x i16>, ptr %p, align 2
  %r = call <4 x float> @llvm.x86.vcvtph2ps.128(<8 x i16> %x)
  ret <4 x float> %r
}

define <4 x i32> @cvtpd2dq_load_aligned(ptr %p) {
  %x = load <2 x double>, ptr %p, align 16
  %r = call <4 x i32> @llvm.x86.sse2.cvtpd2dq(<2 x double> %x)
  ret <4 x i32> %r
}

define <4 x i32> @cvttps2dq_load_unaligned(ptr %p) {
  %x = load <4 x float>, ptr %p, align 4
  %r = call <4 x i32> @llvm.x86.sse2.cvttps2dq(<4 x float> %x)
  ret <4 x i32> %r
}

; The memory forms of the conversions to float use no MXCSR register, as
; their register forms do not.
define <4 x float> @cvtpd2ps_load_aligned(ptr %p) {
  %x = load <2 x double>, ptr %p, align 16
  %r = call <4 x float> @llvm.x86.sse2.cvtpd2ps(<2 x double> %x)
  ret <4 x float> %r
}

define <4 x float> @cvtpd2ps_load_avx(ptr %p) #0 {
  %x = load <2 x double>, ptr %p, align 8
  %r = call <4 x float> @llvm.x86.sse2.cvtpd2ps(<2 x double> %x)
  ret <4 x float> %r
}

define <4 x float> @cvtpd2ps256_load(ptr %p) #0 {
  %x = load <4 x double>, ptr %p, align 8
  %r = call <4 x float> @llvm.x86.avx.cvt.pd2.ps.256(<4 x double> %x)
  ret <4 x float> %r
}

declare <4 x i32> @llvm.x86.sse2.cvtps2dq(<4 x float>)
declare <4 x float> @llvm.x86.sse2.cvtpd2ps(<2 x double>)
declare <4 x float> @llvm.x86.vcvtph2ps.128(<8 x i16>)
declare <4 x i32> @llvm.x86.sse2.cvtpd2dq(<2 x double>)
declare <8 x float> @llvm.x86.avx.rcp.ps.256(<8 x float>)
declare <8 x float> @llvm.x86.avx.rsqrt.ps.256(<8 x float>)
declare <4 x float> @llvm.x86.sse.rcp.ps(<4 x float>)
declare <4 x float> @llvm.x86.sse.rsqrt.ss(<4 x float>)
declare <4 x float> @llvm.x86.sse.rcp.ss(<4 x float>)
declare <4 x i32> @llvm.x86.avx.cvt.pd2dq.256(<4 x double>)
declare <4 x float> @llvm.x86.avx.cvt.pd2.ps.256(<4 x double>)
declare <4 x i32> @llvm.x86.sse2.cvttps2dq(<4 x float>)
declare i64 @llvm.x86.sse2.cvtsd2si64(<2 x double>)
declare i32 @llvm.x86.sse.cvttss2si(<4 x float>)
declare <4 x float> @llvm.x86.sse2.cvtsd2ss(<4 x float>, <2 x double>)
declare <2 x double> @llvm.x86.sse2.max.sd(<2 x double>, <2 x double>)
declare <8 x float> @llvm.x86.avx.addsub.ps.256(<8 x float>, <8 x float>)
declare <4 x double> @llvm.x86.avx.round.pd.256(<4 x double>, i32)
declare <4 x float> @llvm.x86.sse41.round.ss(<4 x float>, <4 x float>, i32)
declare <8 x float> @llvm.x86.avx.dp.ps.256(<8 x float>, <8 x float>, i8)
declare <16 x i16> @llvm.x86.avx2.mpsadbw(<32 x i8>, <32 x i8>, i8)
declare <8 x i16> @llvm.x86.sse41.phminposuw(<8 x i16>)
declare <4 x float> @llvm.x86.sse.cmp.ss(<4 x float>, <4 x float>, i8)
declare <2 x double> @llvm.x86.sse2.cmp.sd(<2 x double>, <2 x double>, i8)
declare i32 @llvm.x86.sse.comieq.ss(<4 x float>, <4 x float>)
declare i32 @llvm.x86.sse.comilt.ss(<4 x float>, <4 x float>)
declare i32 @llvm.x86.sse2.ucomineq.sd(<2 x double>, <2 x double>)
declare i32 @llvm.x86.sse2.ucomige.sd(<2 x double>, <2 x double>)
declare <8 x float> @llvm.x86.fma.vfmaddsub.ps.256(<8 x float>, <8 x float>, <8 x float>)
declare <2 x double> @llvm.x86.fma.vfmaddsub.pd(<2 x double>, <2 x double>, <2 x double>)

attributes #0 = { "target-cpu"="haswell" "target-features"="+avx,+avx2,+f16c,+fma" }
attributes #1 = { "target-cpu"="nehalem" "target-features"="+sse4.1,+sse4.2" }
