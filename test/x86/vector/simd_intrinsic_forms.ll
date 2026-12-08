; The instruction forms of the SSE and AVX target intrinsics of
; x86/isel/simd_intrinsics.py and the AVX2 gathers: a folded load of the
; second operand, legacy and VEX forms, the indices first for vpermd,
; shift counts in XMM registers or immediates, the blend mask in XMM0
; without AVX, PTEST flags read by a select and a branch, and gathers of
; fewer lanes than their index or source has. simd_intrinsics.ll runs
; every one of them (cg.simd_intrinsics.t).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define <16 x i8> @packuswb_sse(<8 x i16> %a, ptr %p) #0 {
  %b = load <8 x i16>, ptr %p, align 16
  %r = call <16 x i8> @llvm.x86.sse2.packuswb.128(<8 x i16> %a, <8 x i16> %b)
  ret <16 x i8> %r
}

define <32 x i8> @packuswb_avx2(<16 x i16> %a, ptr %p) #1 {
  %b = load <16 x i16>, ptr %p, align 1
  %r = call <32 x i8> @llvm.x86.avx2.packuswb(<16 x i16> %a, <16 x i16> %b)
  ret <32 x i8> %r
}

define <4 x i64> @psad_avx2(<32 x i8> %a, <32 x i8> %b) #1 {
  %r = call <4 x i64> @llvm.x86.avx2.psad.bw(<32 x i8> %a, <32 x i8> %b)
  ret <4 x i64> %r
}

define <4 x double> @hadd_pd(<4 x double> %a, <4 x double> %b) #1 {
  %r = call <4 x double> @llvm.x86.avx.hadd.pd.256(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <8 x i16> @pmulhrsw_vex(<8 x i16> %a, <8 x i16> %b) #1 {
  %r = call <8 x i16> @llvm.x86.ssse3.pmul.hr.sw.128(<8 x i16> %a, <8 x i16> %b)
  ret <8 x i16> %r
}

define <8 x i32> @permd(<8 x i32> %a, <8 x i32> %i) #1 {
  %r = call <8 x i32> @llvm.x86.avx2.permd(<8 x i32> %a, <8 x i32> %i)
  ret <8 x i32> %r
}

define <8 x float> @permps(<8 x float> %a, <8 x i32> %i) #1 {
  %r = call <8 x float> @llvm.x86.avx2.permps(<8 x float> %a, <8 x i32> %i)
  ret <8 x float> %r
}

define <8 x i32> @psrl_d(<8 x i32> %a, <4 x i32> %n) #1 {
  %r = call <8 x i32> @llvm.x86.avx2.psrl.d(<8 x i32> %a, <4 x i32> %n)
  ret <8 x i32> %r
}

define <8 x i16> @psra_w_sse(<8 x i16> %a, <8 x i16> %n) #0 {
  %r = call <8 x i16> @llvm.x86.sse2.psra.w(<8 x i16> %a, <8 x i16> %n)
  ret <8 x i16> %r
}

define <8 x i32> @psrli_variable(<8 x i32> %a, i32 %n) #1 {
  %r = call <8 x i32> @llvm.x86.avx2.psrli.d(<8 x i32> %a, i32 %n)
  ret <8 x i32> %r
}

define <2 x i64> @pslli_constant(<2 x i64> %a) #0 {
  %r = call <2 x i64> @llvm.x86.sse2.pslli.q(<2 x i64> %a, i32 7)
  ret <2 x i64> %r
}

define <8 x i16> @psrai_out_of_range(<8 x i16> %a) #0 {
  %r = call <8 x i16> @llvm.x86.sse2.psrai.w(<8 x i16> %a, i32 4096)
  ret <8 x i16> %r
}

define <4 x i32> @psllv_d(<4 x i32> %a, <4 x i32> %n) #1 {
  %r = call <4 x i32> @llvm.x86.avx2.psllv.d(<4 x i32> %a, <4 x i32> %n)
  ret <4 x i32> %r
}

define <4 x float> @blendvps_sse(<4 x float> %a, <4 x float> %b, <4 x float> %m) #0 {
  %r = call <4 x float> @llvm.x86.sse41.blendvps(<4 x float> %a, <4 x float> %b, <4 x float> %m)
  ret <4 x float> %r
}

define <8 x float> @blendvps_256(<8 x float> %a, <8 x float> %b, <8 x float> %m) #1 {
  %r = call <8 x float> @llvm.x86.avx.blendv.ps.256(<8 x float> %a, <8 x float> %b, <8 x float> %m)
  ret <8 x float> %r
}

define i32 @ptestz_select(<4 x i64> %a, <4 x i64> %b, i32 %x, i32 %y) #1 {
  %t = call i32 @llvm.x86.avx.ptestz.256(<4 x i64> %a, <4 x i64> %b)
  %c = icmp eq i32 %t, 0
  %s = select i1 %c, i32 %x, i32 %y
  ret i32 %s
}

define i32 @ptestc_branch(<2 x i64> %a, <2 x i64> %b, ptr %p) #0 {
  %t = call i32 @llvm.x86.sse41.ptestc(<2 x i64> %a, <2 x i64> %b)
  %c = icmp ne i32 %t, 0
  br i1 %c, label %yes, label %no
yes:
  store i32 1, ptr %p, align 4
  ret i32 3
no:
  ret i32 4
}

define i32 @vtestnzc(<8 x float> %a, <8 x float> %b) #1 {
  %t = call i32 @llvm.x86.avx.vtestnzc.ps.256(<8 x float> %a, <8 x float> %b)
  ret i32 %t
}

define <8 x i32> @gather_all(ptr %p, <8 x i32> %i) #1 {
  %r = call <8 x i32> @llvm.x86.avx2.gather.d.d.256(<8 x i32> zeroinitializer, ptr %p, <8 x i32> %i, <8 x i32> splat (i32 -1), i8 4)
  ret <8 x i32> %r
}

define <4 x double> @gather_masked(<4 x double> %s, ptr %p, <4 x i32> %i, <4 x double> %m) #1 {
  %r = call <4 x double> @llvm.x86.avx2.gather.d.pd.256(<4 x double> %s, ptr %p, <4 x i32> %i, <4 x double> %m, i8 8)
  ret <4 x double> %r
}

define <4 x i32> @gather_two_dwords(<4 x i32> %s, ptr %p, <2 x i64> %i, <4 x i32> %m) #1 {
  %r = call <4 x i32> @llvm.x86.avx2.gather.q.d(<4 x i32> %s, ptr %p, <2 x i64> %i, <4 x i32> %m, i8 4)
  ret <4 x i32> %r
}

define <2 x i64> @gather_two_qwords(<2 x i64> %s, ptr %p, <4 x i32> %i, <2 x i64> %m) #1 {
  %r = call <2 x i64> @llvm.x86.avx2.gather.d.q(<2 x i64> %s, ptr %p, <4 x i32> %i, <2 x i64> %m, i8 8)
  ret <2 x i64> %r
}

declare <16 x i8> @llvm.x86.sse2.packuswb.128(<8 x i16>, <8 x i16>)
declare <32 x i8> @llvm.x86.avx2.packuswb(<16 x i16>, <16 x i16>)
declare <4 x i64> @llvm.x86.avx2.psad.bw(<32 x i8>, <32 x i8>)
declare <4 x double> @llvm.x86.avx.hadd.pd.256(<4 x double>, <4 x double>)
declare <8 x i16> @llvm.x86.ssse3.pmul.hr.sw.128(<8 x i16>, <8 x i16>)
declare <8 x i32> @llvm.x86.avx2.permd(<8 x i32>, <8 x i32>)
declare <8 x float> @llvm.x86.avx2.permps(<8 x float>, <8 x i32>)
declare <8 x i32> @llvm.x86.avx2.psrl.d(<8 x i32>, <4 x i32>)
declare <8 x i16> @llvm.x86.sse2.psra.w(<8 x i16>, <8 x i16>)
declare <8 x i32> @llvm.x86.avx2.psrli.d(<8 x i32>, i32)
declare <2 x i64> @llvm.x86.sse2.pslli.q(<2 x i64>, i32)
declare <8 x i16> @llvm.x86.sse2.psrai.w(<8 x i16>, i32)
declare <4 x i32> @llvm.x86.avx2.psllv.d(<4 x i32>, <4 x i32>)
declare <4 x float> @llvm.x86.sse41.blendvps(<4 x float>, <4 x float>, <4 x float>)
declare <8 x float> @llvm.x86.avx.blendv.ps.256(<8 x float>, <8 x float>, <8 x float>)
declare i32 @llvm.x86.avx.ptestz.256(<4 x i64>, <4 x i64>)
declare i32 @llvm.x86.sse41.ptestc(<2 x i64>, <2 x i64>)
declare i32 @llvm.x86.avx.vtestnzc.ps.256(<8 x float>, <8 x float>)
declare <8 x i32> @llvm.x86.avx2.gather.d.d.256(<8 x i32>, ptr, <8 x i32>, <8 x i32>, i8)
declare <4 x double> @llvm.x86.avx2.gather.d.pd.256(<4 x double>, ptr, <4 x i32>, <4 x double>, i8)
declare <4 x i32> @llvm.x86.avx2.gather.q.d(<4 x i32>, ptr, <2 x i64>, <4 x i32>, i8)
declare <2 x i64> @llvm.x86.avx2.gather.d.q(<2 x i64>, ptr, <4 x i32>, <2 x i64>, i8)

attributes #0 = { nounwind "target-features"="+sse4.1" }
attributes #1 = { nounwind "target-features"="+avx2" }
