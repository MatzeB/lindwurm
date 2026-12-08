; SSE and AVX target intrinsics that are one instruction
; (x86/isel/simd_intrinsics.py) and the AVX2 gathers
; (x86/isel/gather_intrinsics.py), on loaded operands, the result stored;
; simd_intrinsics_check.ll holds their expected results. Functions
; suffixed _avx are the 128-bit SSE ones in their VEX forms; those
; suffixed with a number shift by that constant.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @sse2_packsswb_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <16 x i8> @llvm.x86.sse2.packsswb.128(<8 x i16> %x0, <8 x i16> %x1)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}

define void @sse2_packsswb_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <16 x i8> @llvm.x86.sse2.packsswb.128(<8 x i16> %x0, <8 x i16> %x1)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}

define void @avx2_packsswb(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <16 x i16>, ptr %b, align 1
  %v = call <32 x i8> @llvm.x86.avx2.packsswb(<16 x i16> %x0, <16 x i16> %x1)
  store <32 x i8> %v, ptr %r, align 1
  ret void
}

define void @sse2_packssdw_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.packssdw.128(<4 x i32> %x0, <4 x i32> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_packssdw_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.packssdw.128(<4 x i32> %x0, <4 x i32> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_packssdw(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.packssdw(<8 x i32> %x0, <8 x i32> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_packuswb_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <16 x i8> @llvm.x86.sse2.packuswb.128(<8 x i16> %x0, <8 x i16> %x1)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}

define void @sse2_packuswb_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <16 x i8> @llvm.x86.sse2.packuswb.128(<8 x i16> %x0, <8 x i16> %x1)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}

define void @avx2_packuswb(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <16 x i16>, ptr %b, align 1
  %v = call <32 x i8> @llvm.x86.avx2.packuswb(<16 x i16> %x0, <16 x i16> %x1)
  store <32 x i8> %v, ptr %r, align 1
  ret void
}

define void @sse41_packusdw(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #3 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse41.packusdw(<4 x i32> %x0, <4 x i32> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse41_packusdw_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse41.packusdw(<4 x i32> %x0, <4 x i32> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_packusdw(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.packusdw(<8 x i32> %x0, <8 x i32> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psad_bw(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <16 x i8>, ptr %a, align 1
  %x1 = load <16 x i8>, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.sse2.psad.bw(<16 x i8> %x0, <16 x i8> %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_psad_bw_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i8>, ptr %a, align 1
  %x1 = load <16 x i8>, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.sse2.psad.bw(<16 x i8> %x0, <16 x i8> %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_psad_bw(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <32 x i8>, ptr %a, align 1
  %x1 = load <32 x i8>, ptr %b, align 1
  %v = call <4 x i64> @llvm.x86.avx2.psad.bw(<32 x i8> %x0, <32 x i8> %x1)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @ssse3_pmul_hr_sw_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #2 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.pmul.hr.sw.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_pmul_hr_sw_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.pmul.hr.sw.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_pmul_hr_sw(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <16 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.pmul.hr.sw(<16 x i16> %x0, <16 x i16> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_pavg_b(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <16 x i8>, ptr %a, align 1
  %x1 = load <16 x i8>, ptr %b, align 1
  %v = call <16 x i8> @llvm.x86.sse2.pavg.b(<16 x i8> %x0, <16 x i8> %x1)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}

define void @sse2_pavg_b_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i8>, ptr %a, align 1
  %x1 = load <16 x i8>, ptr %b, align 1
  %v = call <16 x i8> @llvm.x86.sse2.pavg.b(<16 x i8> %x0, <16 x i8> %x1)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}

define void @avx2_pavg_b(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <32 x i8>, ptr %a, align 1
  %x1 = load <32 x i8>, ptr %b, align 1
  %v = call <32 x i8> @llvm.x86.avx2.pavg.b(<32 x i8> %x0, <32 x i8> %x1)
  store <32 x i8> %v, ptr %r, align 1
  ret void
}

define void @ssse3_psign_b_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #2 {
  %x0 = load <16 x i8>, ptr %a, align 1
  %x1 = load <16 x i8>, ptr %b, align 1
  %v = call <16 x i8> @llvm.x86.ssse3.psign.b.128(<16 x i8> %x0, <16 x i8> %x1)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}

define void @ssse3_psign_b_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i8>, ptr %a, align 1
  %x1 = load <16 x i8>, ptr %b, align 1
  %v = call <16 x i8> @llvm.x86.ssse3.psign.b.128(<16 x i8> %x0, <16 x i8> %x1)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}

define void @avx2_psign_b(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <32 x i8>, ptr %a, align 1
  %x1 = load <32 x i8>, ptr %b, align 1
  %v = call <32 x i8> @llvm.x86.avx2.psign.b(<32 x i8> %x0, <32 x i8> %x1)
  store <32 x i8> %v, ptr %r, align 1
  ret void
}

define void @sse2_pavg_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.pavg.w(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_pavg_w_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.pavg.w(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_pavg_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <16 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.pavg.w(<16 x i16> %x0, <16 x i16> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_psign_w_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #2 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.psign.w.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_psign_w_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.psign.w.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_psign_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <16 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.psign.w(<16 x i16> %x0, <16 x i16> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_psign_d_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #2 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.ssse3.psign.d.128(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @ssse3_psign_d_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.ssse3.psign.d.128(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psign_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psign.d(<8 x i32> %x0, <8 x i32> %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phadd_w_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #2 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.phadd.w.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phadd_w_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.phadd.w.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_phadd_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <16 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.phadd.w(<16 x i16> %x0, <16 x i16> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phadd_d_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #2 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.ssse3.phadd.d.128(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phadd_d_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.ssse3.phadd.d.128(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_phadd_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.phadd.d(<8 x i32> %x0, <8 x i32> %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phadd_sw_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #2 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.phadd.sw.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phadd_sw_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.phadd.sw.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_phadd_sw(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <16 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.phadd.sw(<16 x i16> %x0, <16 x i16> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phsub_w_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #2 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.phsub.w.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phsub_w_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.phsub.w.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_phsub_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <16 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.phsub.w(<16 x i16> %x0, <16 x i16> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phsub_d_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #2 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.ssse3.phsub.d.128(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phsub_d_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.ssse3.phsub.d.128(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_phsub_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.phsub.d(<8 x i32> %x0, <8 x i32> %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phsub_sw_128(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #2 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.phsub.sw.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @ssse3_phsub_sw_128_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.ssse3.phsub.sw.128(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_phsub_sw(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <16 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.phsub.sw(<16 x i16> %x0, <16 x i16> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse3_hadd_ps(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #1 {
  %x0 = load <4 x float>, ptr %a, align 1
  %x1 = load <4 x float>, ptr %b, align 1
  %v = call <4 x float> @llvm.x86.sse3.hadd.ps(<4 x float> %x0, <4 x float> %x1)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @sse3_hadd_ps_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x float>, ptr %a, align 1
  %x1 = load <4 x float>, ptr %b, align 1
  %v = call <4 x float> @llvm.x86.sse3.hadd.ps(<4 x float> %x0, <4 x float> %x1)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @avx_hadd_ps_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x float>, ptr %a, align 1
  %x1 = load <8 x float>, ptr %b, align 1
  %v = call <8 x float> @llvm.x86.avx.hadd.ps.256(<8 x float> %x0, <8 x float> %x1)
  store <8 x float> %v, ptr %r, align 1
  ret void
}

define void @sse3_hadd_pd(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #1 {
  %x0 = load <2 x double>, ptr %a, align 1
  %x1 = load <2 x double>, ptr %b, align 1
  %v = call <2 x double> @llvm.x86.sse3.hadd.pd(<2 x double> %x0, <2 x double> %x1)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @sse3_hadd_pd_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x double>, ptr %a, align 1
  %x1 = load <2 x double>, ptr %b, align 1
  %v = call <2 x double> @llvm.x86.sse3.hadd.pd(<2 x double> %x0, <2 x double> %x1)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @avx_hadd_pd_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x double>, ptr %a, align 1
  %x1 = load <4 x double>, ptr %b, align 1
  %v = call <4 x double> @llvm.x86.avx.hadd.pd.256(<4 x double> %x0, <4 x double> %x1)
  store <4 x double> %v, ptr %r, align 1
  ret void
}

define void @sse3_hsub_ps(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #1 {
  %x0 = load <4 x float>, ptr %a, align 1
  %x1 = load <4 x float>, ptr %b, align 1
  %v = call <4 x float> @llvm.x86.sse3.hsub.ps(<4 x float> %x0, <4 x float> %x1)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @sse3_hsub_ps_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x float>, ptr %a, align 1
  %x1 = load <4 x float>, ptr %b, align 1
  %v = call <4 x float> @llvm.x86.sse3.hsub.ps(<4 x float> %x0, <4 x float> %x1)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @avx_hsub_ps_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x float>, ptr %a, align 1
  %x1 = load <8 x float>, ptr %b, align 1
  %v = call <8 x float> @llvm.x86.avx.hsub.ps.256(<8 x float> %x0, <8 x float> %x1)
  store <8 x float> %v, ptr %r, align 1
  ret void
}

define void @sse3_hsub_pd(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #1 {
  %x0 = load <2 x double>, ptr %a, align 1
  %x1 = load <2 x double>, ptr %b, align 1
  %v = call <2 x double> @llvm.x86.sse3.hsub.pd(<2 x double> %x0, <2 x double> %x1)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @sse3_hsub_pd_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x double>, ptr %a, align 1
  %x1 = load <2 x double>, ptr %b, align 1
  %v = call <2 x double> @llvm.x86.sse3.hsub.pd(<2 x double> %x0, <2 x double> %x1)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @avx_hsub_pd_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x double>, ptr %a, align 1
  %x1 = load <4 x double>, ptr %b, align 1
  %v = call <4 x double> @llvm.x86.avx.hsub.pd.256(<4 x double> %x0, <4 x double> %x1)
  store <4 x double> %v, ptr %r, align 1
  ret void
}

define void @avx2_psllv_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.avx2.psllv.d(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psllv_d_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psllv.d.256(<8 x i32> %x0, <8 x i32> %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psllv_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.avx2.psllv.q(<2 x i64> %x0, <2 x i64> %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_psllv_q_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %x1 = load <4 x i64>, ptr %b, align 1
  %v = call <4 x i64> @llvm.x86.avx2.psllv.q.256(<4 x i64> %x0, <4 x i64> %x1)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrlv_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.avx2.psrlv.d(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrlv_d_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psrlv.d.256(<8 x i32> %x0, <8 x i32> %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrlv_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.avx2.psrlv.q(<2 x i64> %x0, <2 x i64> %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrlv_q_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %x1 = load <4 x i64>, ptr %b, align 1
  %v = call <4 x i64> @llvm.x86.avx2.psrlv.q.256(<4 x i64> %x0, <4 x i64> %x1)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrav_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.avx2.psrav.d(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrav_d_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psrav.d.256(<8 x i32> %x0, <8 x i32> %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx_vpermilvar_ps(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #4 {
  %x0 = load <4 x float>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x float> @llvm.x86.avx.vpermilvar.ps(<4 x float> %x0, <4 x i32> %x1)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @avx_vpermilvar_ps_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x float>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <8 x float> @llvm.x86.avx.vpermilvar.ps.256(<8 x float> %x0, <8 x i32> %x1)
  store <8 x float> %v, ptr %r, align 1
  ret void
}

define void @avx_vpermilvar_pd(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #4 {
  %x0 = load <2 x double>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call <2 x double> @llvm.x86.avx.vpermilvar.pd(<2 x double> %x0, <2 x i64> %x1)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @avx_vpermilvar_pd_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x double>, ptr %a, align 1
  %x1 = load <4 x i64>, ptr %b, align 1
  %v = call <4 x double> @llvm.x86.avx.vpermilvar.pd.256(<4 x double> %x0, <4 x i64> %x1)
  store <4 x double> %v, ptr %r, align 1
  ret void
}

define void @avx2_permd(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.permd(<8 x i32> %x0, <8 x i32> %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_permps(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x float>, ptr %a, align 1
  %x1 = load <8 x i32>, ptr %b, align 1
  %v = call <8 x float> @llvm.x86.avx2.permps(<8 x float> %x0, <8 x i32> %x1)
  store <8 x float> %v, ptr %r, align 1
  ret void
}

define void @sse2_psll_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psll.w(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psll_w_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psll.w(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.pslli.w(<8 x i16> %x0, i32 %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_w_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.pslli.w(<8 x i16> %x0, i32 %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_w_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %v = call <8 x i16> @llvm.x86.sse2.pslli.w(<8 x i16> %x0, i32 3)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_w_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %v = call <8 x i16> @llvm.x86.sse2.pslli.w(<8 x i16> %x0, i32 1000)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_psll_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.psll.w(<16 x i16> %x0, <8 x i16> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_pslli_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.pslli.w(<16 x i16> %x0, i32 %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_pslli_w_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %v = call <16 x i16> @llvm.x86.avx2.pslli.w(<16 x i16> %x0, i32 3)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_pslli_w_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %v = call <16 x i16> @llvm.x86.avx2.pslli.w(<16 x i16> %x0, i32 1000)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psll_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psll.d(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psll_d_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psll.d(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.pslli.d(<4 x i32> %x0, i32 %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_d_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.pslli.d(<4 x i32> %x0, i32 %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_d_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %v = call <4 x i32> @llvm.x86.sse2.pslli.d(<4 x i32> %x0, i32 3)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_d_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %v = call <4 x i32> @llvm.x86.sse2.pslli.d(<4 x i32> %x0, i32 1000)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psll_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psll.d(<8 x i32> %x0, <4 x i32> %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_pslli_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.pslli.d(<8 x i32> %x0, i32 %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_pslli_d_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %v = call <8 x i32> @llvm.x86.avx2.pslli.d(<8 x i32> %x0, i32 3)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_pslli_d_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %v = call <8 x i32> @llvm.x86.avx2.pslli.d(<8 x i32> %x0, i32 1000)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psll_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.sse2.psll.q(<2 x i64> %x0, <2 x i64> %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_psll_q_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.sse2.psll.q(<2 x i64> %x0, <2 x i64> %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.sse2.pslli.q(<2 x i64> %x0, i32 %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_q_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.sse2.pslli.q(<2 x i64> %x0, i32 %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_q_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %v = call <2 x i64> @llvm.x86.sse2.pslli.q(<2 x i64> %x0, i32 3)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_pslli_q_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %v = call <2 x i64> @llvm.x86.sse2.pslli.q(<2 x i64> %x0, i32 1000)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_psll_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call <4 x i64> @llvm.x86.avx2.psll.q(<4 x i64> %x0, <2 x i64> %x1)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_pslli_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <4 x i64> @llvm.x86.avx2.pslli.q(<4 x i64> %x0, i32 %x1)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_pslli_q_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %v = call <4 x i64> @llvm.x86.avx2.pslli.q(<4 x i64> %x0, i32 3)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_pslli_q_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %v = call <4 x i64> @llvm.x86.avx2.pslli.q(<4 x i64> %x0, i32 1000)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrl_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psrl.w(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrl_w_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psrl.w(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psrli.w(<8 x i16> %x0, i32 %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_w_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psrli.w(<8 x i16> %x0, i32 %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_w_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psrli.w(<8 x i16> %x0, i32 3)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_w_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psrli.w(<8 x i16> %x0, i32 1000)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrl_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.psrl.w(<16 x i16> %x0, <8 x i16> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrli_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.psrli.w(<16 x i16> %x0, i32 %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrli_w_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %v = call <16 x i16> @llvm.x86.avx2.psrli.w(<16 x i16> %x0, i32 3)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrli_w_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %v = call <16 x i16> @llvm.x86.avx2.psrli.w(<16 x i16> %x0, i32 1000)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrl_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psrl.d(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrl_d_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psrl.d(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psrli.d(<4 x i32> %x0, i32 %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_d_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psrli.d(<4 x i32> %x0, i32 %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_d_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psrli.d(<4 x i32> %x0, i32 3)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_d_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psrli.d(<4 x i32> %x0, i32 1000)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrl_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psrl.d(<8 x i32> %x0, <4 x i32> %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrli_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psrli.d(<8 x i32> %x0, i32 %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrli_d_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psrli.d(<8 x i32> %x0, i32 3)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrli_d_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psrli.d(<8 x i32> %x0, i32 1000)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrl_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.sse2.psrl.q(<2 x i64> %x0, <2 x i64> %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrl_q_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.sse2.psrl.q(<2 x i64> %x0, <2 x i64> %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.sse2.psrli.q(<2 x i64> %x0, i32 %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_q_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.sse2.psrli.q(<2 x i64> %x0, i32 %x1)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_q_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %v = call <2 x i64> @llvm.x86.sse2.psrli.q(<2 x i64> %x0, i32 3)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrli_q_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %v = call <2 x i64> @llvm.x86.sse2.psrli.q(<2 x i64> %x0, i32 1000)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrl_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call <4 x i64> @llvm.x86.avx2.psrl.q(<4 x i64> %x0, <2 x i64> %x1)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrli_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <4 x i64> @llvm.x86.avx2.psrli.q(<4 x i64> %x0, i32 %x1)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrli_q_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %v = call <4 x i64> @llvm.x86.avx2.psrli.q(<4 x i64> %x0, i32 3)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrli_q_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %v = call <4 x i64> @llvm.x86.avx2.psrli.q(<4 x i64> %x0, i32 1000)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @sse2_psra_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psra.w(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psra_w_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psra.w(<8 x i16> %x0, <8 x i16> %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrai_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psrai.w(<8 x i16> %x0, i32 %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrai_w_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psrai.w(<8 x i16> %x0, i32 %x1)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrai_w_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psrai.w(<8 x i16> %x0, i32 3)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrai_w_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <8 x i16>, ptr %a, align 1
  %v = call <8 x i16> @llvm.x86.sse2.psrai.w(<8 x i16> %x0, i32 1000)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_psra_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load <8 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.psra.w(<16 x i16> %x0, <8 x i16> %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrai_w(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.psrai.w(<16 x i16> %x0, i32 %x1)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrai_w_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %v = call <16 x i16> @llvm.x86.avx2.psrai.w(<16 x i16> %x0, i32 3)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrai_w_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <16 x i16>, ptr %a, align 1
  %v = call <16 x i16> @llvm.x86.avx2.psrai.w(<16 x i16> %x0, i32 1000)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}

define void @sse2_psra_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psra.d(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psra_d_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psra.d(<4 x i32> %x0, <4 x i32> %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrai_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psrai.d(<4 x i32> %x0, i32 %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrai_d_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psrai.d(<4 x i32> %x0, i32 %x1)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrai_d_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psrai.d(<4 x i32> %x0, i32 3)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse2_psrai_d_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #0 {
  %x0 = load <4 x i32>, ptr %a, align 1
  %v = call <4 x i32> @llvm.x86.sse2.psrai.d(<4 x i32> %x0, i32 1000)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psra_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load <4 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psra.d(<8 x i32> %x0, <4 x i32> %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrai_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %x1 = load i32, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psrai.d(<8 x i32> %x0, i32 %x1)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrai_d_3(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psrai.d(<8 x i32> %x0, i32 3)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_psrai_d_1000(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x i32>, ptr %a, align 1
  %v = call <8 x i32> @llvm.x86.avx2.psrai.d(<8 x i32> %x0, i32 1000)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @sse41_blendvps(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #3 {
  %x0 = load <4 x float>, ptr %a, align 1
  %x1 = load <4 x float>, ptr %b, align 1
  %x2 = load <4 x float>, ptr %c, align 1
  %v = call <4 x float> @llvm.x86.sse41.blendvps(<4 x float> %x0, <4 x float> %x1, <4 x float> %x2)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @sse41_blendvps_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x float>, ptr %a, align 1
  %x1 = load <4 x float>, ptr %b, align 1
  %x2 = load <4 x float>, ptr %c, align 1
  %v = call <4 x float> @llvm.x86.sse41.blendvps(<4 x float> %x0, <4 x float> %x1, <4 x float> %x2)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @avx_blendv_ps_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x float>, ptr %a, align 1
  %x1 = load <8 x float>, ptr %b, align 1
  %x2 = load <8 x float>, ptr %c, align 1
  %v = call <8 x float> @llvm.x86.avx.blendv.ps.256(<8 x float> %x0, <8 x float> %x1, <8 x float> %x2)
  store <8 x float> %v, ptr %r, align 1
  ret void
}

define void @sse41_blendvpd(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #3 {
  %x0 = load <2 x double>, ptr %a, align 1
  %x1 = load <2 x double>, ptr %b, align 1
  %x2 = load <2 x double>, ptr %c, align 1
  %v = call <2 x double> @llvm.x86.sse41.blendvpd(<2 x double> %x0, <2 x double> %x1, <2 x double> %x2)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @sse41_blendvpd_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x double>, ptr %a, align 1
  %x1 = load <2 x double>, ptr %b, align 1
  %x2 = load <2 x double>, ptr %c, align 1
  %v = call <2 x double> @llvm.x86.sse41.blendvpd(<2 x double> %x0, <2 x double> %x1, <2 x double> %x2)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @avx_blendv_pd_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x double>, ptr %a, align 1
  %x1 = load <4 x double>, ptr %b, align 1
  %x2 = load <4 x double>, ptr %c, align 1
  %v = call <4 x double> @llvm.x86.avx.blendv.pd.256(<4 x double> %x0, <4 x double> %x1, <4 x double> %x2)
  store <4 x double> %v, ptr %r, align 1
  ret void
}

define void @sse41_ptestz(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #3 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call i32 @llvm.x86.sse41.ptestz(<2 x i64> %x0, <2 x i64> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @sse41_ptestz_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call i32 @llvm.x86.sse41.ptestz(<2 x i64> %x0, <2 x i64> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_ptestz_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %x1 = load <4 x i64>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.ptestz.256(<4 x i64> %x0, <4 x i64> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestz_ps(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #4 {
  %x0 = load <4 x float>, ptr %a, align 1
  %x1 = load <4 x float>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestz.ps(<4 x float> %x0, <4 x float> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestz_ps_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x float>, ptr %a, align 1
  %x1 = load <8 x float>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestz.ps.256(<8 x float> %x0, <8 x float> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestz_pd(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #4 {
  %x0 = load <2 x double>, ptr %a, align 1
  %x1 = load <2 x double>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestz.pd(<2 x double> %x0, <2 x double> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestz_pd_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x double>, ptr %a, align 1
  %x1 = load <4 x double>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestz.pd.256(<4 x double> %x0, <4 x double> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @sse41_ptestc(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #3 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call i32 @llvm.x86.sse41.ptestc(<2 x i64> %x0, <2 x i64> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @sse41_ptestc_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call i32 @llvm.x86.sse41.ptestc(<2 x i64> %x0, <2 x i64> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_ptestc_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %x1 = load <4 x i64>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.ptestc.256(<4 x i64> %x0, <4 x i64> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestc_ps(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #4 {
  %x0 = load <4 x float>, ptr %a, align 1
  %x1 = load <4 x float>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestc.ps(<4 x float> %x0, <4 x float> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestc_ps_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x float>, ptr %a, align 1
  %x1 = load <8 x float>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestc.ps.256(<8 x float> %x0, <8 x float> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestc_pd(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #4 {
  %x0 = load <2 x double>, ptr %a, align 1
  %x1 = load <2 x double>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestc.pd(<2 x double> %x0, <2 x double> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestc_pd_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x double>, ptr %a, align 1
  %x1 = load <4 x double>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestc.pd.256(<4 x double> %x0, <4 x double> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @sse41_ptestnzc(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #3 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call i32 @llvm.x86.sse41.ptestnzc(<2 x i64> %x0, <2 x i64> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @sse41_ptestnzc_avx(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <2 x i64>, ptr %a, align 1
  %x1 = load <2 x i64>, ptr %b, align 1
  %v = call i32 @llvm.x86.sse41.ptestnzc(<2 x i64> %x0, <2 x i64> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_ptestnzc_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x i64>, ptr %a, align 1
  %x1 = load <4 x i64>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.ptestnzc.256(<4 x i64> %x0, <4 x i64> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestnzc_ps(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #4 {
  %x0 = load <4 x float>, ptr %a, align 1
  %x1 = load <4 x float>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestnzc.ps(<4 x float> %x0, <4 x float> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestnzc_ps_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <8 x float>, ptr %a, align 1
  %x1 = load <8 x float>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestnzc.ps.256(<8 x float> %x0, <8 x float> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestnzc_pd(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #4 {
  %x0 = load <2 x double>, ptr %a, align 1
  %x1 = load <2 x double>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestnzc.pd(<2 x double> %x0, <2 x double> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx_vtestnzc_pd_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %x0 = load <4 x double>, ptr %a, align 1
  %x1 = load <4 x double>, ptr %b, align 1
  %v = call i32 @llvm.x86.avx.vtestnzc.pd.256(<4 x double> %x0, <4 x double> %x1)
  store i32 %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x i32>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %m = load <4 x i32>, ptr %c, align 1
  %v = call <4 x i32> @llvm.x86.avx2.gather.d.d(<4 x i32> %s, ptr %t, <4 x i32> %i, <4 x i32> %m, i8 4)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_d_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x i32>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.avx2.gather.d.d(<4 x i32> %s, ptr %t, <4 x i32> %i, <4 x i32> <i32 -1, i32 -1, i32 -1, i32 -1>, i8 4)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_d_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <8 x i32>, ptr %a, align 1
  %i = load <8 x i32>, ptr %b, align 1
  %m = load <8 x i32>, ptr %c, align 1
  %v = call <8 x i32> @llvm.x86.avx2.gather.d.d.256(<8 x i32> %s, ptr %t, <8 x i32> %i, <8 x i32> %m, i8 4)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_d_256_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <8 x i32>, ptr %a, align 1
  %i = load <8 x i32>, ptr %b, align 1
  %v = call <8 x i32> @llvm.x86.avx2.gather.d.d.256(<8 x i32> %s, ptr %t, <8 x i32> %i, <8 x i32> <i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1>, i8 4)
  store <8 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <2 x i64>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %m = load <2 x i64>, ptr %c, align 1
  %v = call <2 x i64> @llvm.x86.avx2.gather.d.q(<2 x i64> %s, ptr %t, <4 x i32> %i, <2 x i64> %m, i8 8)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_q_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <2 x i64>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.avx2.gather.d.q(<2 x i64> %s, ptr %t, <4 x i32> %i, <2 x i64> <i64 -1, i64 -1>, i8 8)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_q_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x i64>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %m = load <4 x i64>, ptr %c, align 1
  %v = call <4 x i64> @llvm.x86.avx2.gather.d.q.256(<4 x i64> %s, ptr %t, <4 x i32> %i, <4 x i64> %m, i8 8)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_q_256_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x i64>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %v = call <4 x i64> @llvm.x86.avx2.gather.d.q.256(<4 x i64> %s, ptr %t, <4 x i32> %i, <4 x i64> <i64 -1, i64 -1, i64 -1, i64 -1>, i8 8)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_ps(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x float>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %m = load <4 x float>, ptr %c, align 1
  %v = call <4 x float> @llvm.x86.avx2.gather.d.ps(<4 x float> %s, ptr %t, <4 x i32> %i, <4 x float> %m, i8 4)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_ps_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x float>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %v = call <4 x float> @llvm.x86.avx2.gather.d.ps(<4 x float> %s, ptr %t, <4 x i32> %i, <4 x float> <float -0.0, float -0.0, float -0.0, float -0.0>, i8 4)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_ps_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <8 x float>, ptr %a, align 1
  %i = load <8 x i32>, ptr %b, align 1
  %m = load <8 x float>, ptr %c, align 1
  %v = call <8 x float> @llvm.x86.avx2.gather.d.ps.256(<8 x float> %s, ptr %t, <8 x i32> %i, <8 x float> %m, i8 4)
  store <8 x float> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_ps_256_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <8 x float>, ptr %a, align 1
  %i = load <8 x i32>, ptr %b, align 1
  %v = call <8 x float> @llvm.x86.avx2.gather.d.ps.256(<8 x float> %s, ptr %t, <8 x i32> %i, <8 x float> <float -0.0, float -0.0, float -0.0, float -0.0, float -0.0, float -0.0, float -0.0, float -0.0>, i8 4)
  store <8 x float> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_pd(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <2 x double>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %m = load <2 x double>, ptr %c, align 1
  %v = call <2 x double> @llvm.x86.avx2.gather.d.pd(<2 x double> %s, ptr %t, <4 x i32> %i, <2 x double> %m, i8 8)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_pd_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <2 x double>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %v = call <2 x double> @llvm.x86.avx2.gather.d.pd(<2 x double> %s, ptr %t, <4 x i32> %i, <2 x double> <double -0.0, double -0.0>, i8 8)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_pd_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x double>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %m = load <4 x double>, ptr %c, align 1
  %v = call <4 x double> @llvm.x86.avx2.gather.d.pd.256(<4 x double> %s, ptr %t, <4 x i32> %i, <4 x double> %m, i8 8)
  store <4 x double> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_d_pd_256_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x double>, ptr %a, align 1
  %i = load <4 x i32>, ptr %b, align 1
  %v = call <4 x double> @llvm.x86.avx2.gather.d.pd.256(<4 x double> %s, ptr %t, <4 x i32> %i, <4 x double> <double -0.0, double -0.0, double -0.0, double -0.0>, i8 8)
  store <4 x double> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_d(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x i32>, ptr %a, align 1
  %i = load <2 x i64>, ptr %b, align 1
  %m = load <4 x i32>, ptr %c, align 1
  %v = call <4 x i32> @llvm.x86.avx2.gather.q.d(<4 x i32> %s, ptr %t, <2 x i64> %i, <4 x i32> %m, i8 4)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_d_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x i32>, ptr %a, align 1
  %i = load <2 x i64>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.avx2.gather.q.d(<4 x i32> %s, ptr %t, <2 x i64> %i, <4 x i32> <i32 -1, i32 -1, i32 -1, i32 -1>, i8 4)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_d_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x i32>, ptr %a, align 1
  %i = load <4 x i64>, ptr %b, align 1
  %m = load <4 x i32>, ptr %c, align 1
  %v = call <4 x i32> @llvm.x86.avx2.gather.q.d.256(<4 x i32> %s, ptr %t, <4 x i64> %i, <4 x i32> %m, i8 4)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_d_256_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x i32>, ptr %a, align 1
  %i = load <4 x i64>, ptr %b, align 1
  %v = call <4 x i32> @llvm.x86.avx2.gather.q.d.256(<4 x i32> %s, ptr %t, <4 x i64> %i, <4 x i32> <i32 -1, i32 -1, i32 -1, i32 -1>, i8 4)
  store <4 x i32> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_q(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <2 x i64>, ptr %a, align 1
  %i = load <2 x i64>, ptr %b, align 1
  %m = load <2 x i64>, ptr %c, align 1
  %v = call <2 x i64> @llvm.x86.avx2.gather.q.q(<2 x i64> %s, ptr %t, <2 x i64> %i, <2 x i64> %m, i8 8)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_q_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <2 x i64>, ptr %a, align 1
  %i = load <2 x i64>, ptr %b, align 1
  %v = call <2 x i64> @llvm.x86.avx2.gather.q.q(<2 x i64> %s, ptr %t, <2 x i64> %i, <2 x i64> <i64 -1, i64 -1>, i8 8)
  store <2 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_q_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x i64>, ptr %a, align 1
  %i = load <4 x i64>, ptr %b, align 1
  %m = load <4 x i64>, ptr %c, align 1
  %v = call <4 x i64> @llvm.x86.avx2.gather.q.q.256(<4 x i64> %s, ptr %t, <4 x i64> %i, <4 x i64> %m, i8 8)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_q_256_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x i64>, ptr %a, align 1
  %i = load <4 x i64>, ptr %b, align 1
  %v = call <4 x i64> @llvm.x86.avx2.gather.q.q.256(<4 x i64> %s, ptr %t, <4 x i64> %i, <4 x i64> <i64 -1, i64 -1, i64 -1, i64 -1>, i8 8)
  store <4 x i64> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_ps(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x float>, ptr %a, align 1
  %i = load <2 x i64>, ptr %b, align 1
  %m = load <4 x float>, ptr %c, align 1
  %v = call <4 x float> @llvm.x86.avx2.gather.q.ps(<4 x float> %s, ptr %t, <2 x i64> %i, <4 x float> %m, i8 4)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_ps_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x float>, ptr %a, align 1
  %i = load <2 x i64>, ptr %b, align 1
  %v = call <4 x float> @llvm.x86.avx2.gather.q.ps(<4 x float> %s, ptr %t, <2 x i64> %i, <4 x float> <float -0.0, float -0.0, float -0.0, float -0.0>, i8 4)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_ps_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x float>, ptr %a, align 1
  %i = load <4 x i64>, ptr %b, align 1
  %m = load <4 x float>, ptr %c, align 1
  %v = call <4 x float> @llvm.x86.avx2.gather.q.ps.256(<4 x float> %s, ptr %t, <4 x i64> %i, <4 x float> %m, i8 4)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_ps_256_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x float>, ptr %a, align 1
  %i = load <4 x i64>, ptr %b, align 1
  %v = call <4 x float> @llvm.x86.avx2.gather.q.ps.256(<4 x float> %s, ptr %t, <4 x i64> %i, <4 x float> <float -0.0, float -0.0, float -0.0, float -0.0>, i8 4)
  store <4 x float> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_pd(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <2 x double>, ptr %a, align 1
  %i = load <2 x i64>, ptr %b, align 1
  %m = load <2 x double>, ptr %c, align 1
  %v = call <2 x double> @llvm.x86.avx2.gather.q.pd(<2 x double> %s, ptr %t, <2 x i64> %i, <2 x double> %m, i8 8)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_pd_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <2 x double>, ptr %a, align 1
  %i = load <2 x i64>, ptr %b, align 1
  %v = call <2 x double> @llvm.x86.avx2.gather.q.pd(<2 x double> %s, ptr %t, <2 x i64> %i, <2 x double> <double -0.0, double -0.0>, i8 8)
  store <2 x double> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_pd_256(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x double>, ptr %a, align 1
  %i = load <4 x i64>, ptr %b, align 1
  %m = load <4 x double>, ptr %c, align 1
  %v = call <4 x double> @llvm.x86.avx2.gather.q.pd.256(<4 x double> %s, ptr %t, <4 x i64> %i, <4 x double> %m, i8 8)
  store <4 x double> %v, ptr %r, align 1
  ret void
}

define void @avx2_gather_q_pd_256_all(ptr %r, ptr %a, ptr %b, ptr %c, ptr %t) #5 {
  %s = load <4 x double>, ptr %a, align 1
  %i = load <4 x i64>, ptr %b, align 1
  %v = call <4 x double> @llvm.x86.avx2.gather.q.pd.256(<4 x double> %s, ptr %t, <4 x i64> %i, <4 x double> <double -0.0, double -0.0, double -0.0, double -0.0>, i8 8)
  store <4 x double> %v, ptr %r, align 1
  ret void
}

declare <16 x i8> @llvm.x86.sse2.packsswb.128(<8 x i16>, <8 x i16>)
declare <32 x i8> @llvm.x86.avx2.packsswb(<16 x i16>, <16 x i16>)
declare <8 x i16> @llvm.x86.sse2.packssdw.128(<4 x i32>, <4 x i32>)
declare <16 x i16> @llvm.x86.avx2.packssdw(<8 x i32>, <8 x i32>)
declare <16 x i8> @llvm.x86.sse2.packuswb.128(<8 x i16>, <8 x i16>)
declare <32 x i8> @llvm.x86.avx2.packuswb(<16 x i16>, <16 x i16>)
declare <8 x i16> @llvm.x86.sse41.packusdw(<4 x i32>, <4 x i32>)
declare <16 x i16> @llvm.x86.avx2.packusdw(<8 x i32>, <8 x i32>)
declare <2 x i64> @llvm.x86.sse2.psad.bw(<16 x i8>, <16 x i8>)
declare <4 x i64> @llvm.x86.avx2.psad.bw(<32 x i8>, <32 x i8>)
declare <8 x i16> @llvm.x86.ssse3.pmul.hr.sw.128(<8 x i16>, <8 x i16>)
declare <16 x i16> @llvm.x86.avx2.pmul.hr.sw(<16 x i16>, <16 x i16>)
declare <16 x i8> @llvm.x86.sse2.pavg.b(<16 x i8>, <16 x i8>)
declare <32 x i8> @llvm.x86.avx2.pavg.b(<32 x i8>, <32 x i8>)
declare <16 x i8> @llvm.x86.ssse3.psign.b.128(<16 x i8>, <16 x i8>)
declare <32 x i8> @llvm.x86.avx2.psign.b(<32 x i8>, <32 x i8>)
declare <8 x i16> @llvm.x86.sse2.pavg.w(<8 x i16>, <8 x i16>)
declare <16 x i16> @llvm.x86.avx2.pavg.w(<16 x i16>, <16 x i16>)
declare <8 x i16> @llvm.x86.ssse3.psign.w.128(<8 x i16>, <8 x i16>)
declare <16 x i16> @llvm.x86.avx2.psign.w(<16 x i16>, <16 x i16>)
declare <4 x i32> @llvm.x86.ssse3.psign.d.128(<4 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx2.psign.d(<8 x i32>, <8 x i32>)
declare <8 x i16> @llvm.x86.ssse3.phadd.w.128(<8 x i16>, <8 x i16>)
declare <16 x i16> @llvm.x86.avx2.phadd.w(<16 x i16>, <16 x i16>)
declare <4 x i32> @llvm.x86.ssse3.phadd.d.128(<4 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx2.phadd.d(<8 x i32>, <8 x i32>)
declare <8 x i16> @llvm.x86.ssse3.phadd.sw.128(<8 x i16>, <8 x i16>)
declare <16 x i16> @llvm.x86.avx2.phadd.sw(<16 x i16>, <16 x i16>)
declare <8 x i16> @llvm.x86.ssse3.phsub.w.128(<8 x i16>, <8 x i16>)
declare <16 x i16> @llvm.x86.avx2.phsub.w(<16 x i16>, <16 x i16>)
declare <4 x i32> @llvm.x86.ssse3.phsub.d.128(<4 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx2.phsub.d(<8 x i32>, <8 x i32>)
declare <8 x i16> @llvm.x86.ssse3.phsub.sw.128(<8 x i16>, <8 x i16>)
declare <16 x i16> @llvm.x86.avx2.phsub.sw(<16 x i16>, <16 x i16>)
declare <4 x float> @llvm.x86.sse3.hadd.ps(<4 x float>, <4 x float>)
declare <8 x float> @llvm.x86.avx.hadd.ps.256(<8 x float>, <8 x float>)
declare <2 x double> @llvm.x86.sse3.hadd.pd(<2 x double>, <2 x double>)
declare <4 x double> @llvm.x86.avx.hadd.pd.256(<4 x double>, <4 x double>)
declare <4 x float> @llvm.x86.sse3.hsub.ps(<4 x float>, <4 x float>)
declare <8 x float> @llvm.x86.avx.hsub.ps.256(<8 x float>, <8 x float>)
declare <2 x double> @llvm.x86.sse3.hsub.pd(<2 x double>, <2 x double>)
declare <4 x double> @llvm.x86.avx.hsub.pd.256(<4 x double>, <4 x double>)
declare <4 x i32> @llvm.x86.avx2.psllv.d(<4 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx2.psllv.d.256(<8 x i32>, <8 x i32>)
declare <2 x i64> @llvm.x86.avx2.psllv.q(<2 x i64>, <2 x i64>)
declare <4 x i64> @llvm.x86.avx2.psllv.q.256(<4 x i64>, <4 x i64>)
declare <4 x i32> @llvm.x86.avx2.psrlv.d(<4 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx2.psrlv.d.256(<8 x i32>, <8 x i32>)
declare <2 x i64> @llvm.x86.avx2.psrlv.q(<2 x i64>, <2 x i64>)
declare <4 x i64> @llvm.x86.avx2.psrlv.q.256(<4 x i64>, <4 x i64>)
declare <4 x i32> @llvm.x86.avx2.psrav.d(<4 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx2.psrav.d.256(<8 x i32>, <8 x i32>)
declare <4 x float> @llvm.x86.avx.vpermilvar.ps(<4 x float>, <4 x i32>)
declare <8 x float> @llvm.x86.avx.vpermilvar.ps.256(<8 x float>, <8 x i32>)
declare <2 x double> @llvm.x86.avx.vpermilvar.pd(<2 x double>, <2 x i64>)
declare <4 x double> @llvm.x86.avx.vpermilvar.pd.256(<4 x double>, <4 x i64>)
declare <8 x i32> @llvm.x86.avx2.permd(<8 x i32>, <8 x i32>)
declare <8 x float> @llvm.x86.avx2.permps(<8 x float>, <8 x i32>)
declare <8 x i16> @llvm.x86.sse2.psll.w(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.x86.sse2.pslli.w(<8 x i16>, i32)
declare <16 x i16> @llvm.x86.avx2.psll.w(<16 x i16>, <8 x i16>)
declare <16 x i16> @llvm.x86.avx2.pslli.w(<16 x i16>, i32)
declare <4 x i32> @llvm.x86.sse2.psll.d(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.x86.sse2.pslli.d(<4 x i32>, i32)
declare <8 x i32> @llvm.x86.avx2.psll.d(<8 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx2.pslli.d(<8 x i32>, i32)
declare <2 x i64> @llvm.x86.sse2.psll.q(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.x86.sse2.pslli.q(<2 x i64>, i32)
declare <4 x i64> @llvm.x86.avx2.psll.q(<4 x i64>, <2 x i64>)
declare <4 x i64> @llvm.x86.avx2.pslli.q(<4 x i64>, i32)
declare <8 x i16> @llvm.x86.sse2.psrl.w(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.x86.sse2.psrli.w(<8 x i16>, i32)
declare <16 x i16> @llvm.x86.avx2.psrl.w(<16 x i16>, <8 x i16>)
declare <16 x i16> @llvm.x86.avx2.psrli.w(<16 x i16>, i32)
declare <4 x i32> @llvm.x86.sse2.psrl.d(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.x86.sse2.psrli.d(<4 x i32>, i32)
declare <8 x i32> @llvm.x86.avx2.psrl.d(<8 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx2.psrli.d(<8 x i32>, i32)
declare <2 x i64> @llvm.x86.sse2.psrl.q(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.x86.sse2.psrli.q(<2 x i64>, i32)
declare <4 x i64> @llvm.x86.avx2.psrl.q(<4 x i64>, <2 x i64>)
declare <4 x i64> @llvm.x86.avx2.psrli.q(<4 x i64>, i32)
declare <8 x i16> @llvm.x86.sse2.psra.w(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.x86.sse2.psrai.w(<8 x i16>, i32)
declare <16 x i16> @llvm.x86.avx2.psra.w(<16 x i16>, <8 x i16>)
declare <16 x i16> @llvm.x86.avx2.psrai.w(<16 x i16>, i32)
declare <4 x i32> @llvm.x86.sse2.psra.d(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.x86.sse2.psrai.d(<4 x i32>, i32)
declare <8 x i32> @llvm.x86.avx2.psra.d(<8 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx2.psrai.d(<8 x i32>, i32)
declare <4 x float> @llvm.x86.sse41.blendvps(<4 x float>, <4 x float>, <4 x float>)
declare <8 x float> @llvm.x86.avx.blendv.ps.256(<8 x float>, <8 x float>, <8 x float>)
declare <2 x double> @llvm.x86.sse41.blendvpd(<2 x double>, <2 x double>, <2 x double>)
declare <4 x double> @llvm.x86.avx.blendv.pd.256(<4 x double>, <4 x double>, <4 x double>)
declare i32 @llvm.x86.sse41.ptestz(<2 x i64>, <2 x i64>)
declare i32 @llvm.x86.avx.ptestz.256(<4 x i64>, <4 x i64>)
declare i32 @llvm.x86.avx.vtestz.ps(<4 x float>, <4 x float>)
declare i32 @llvm.x86.avx.vtestz.ps.256(<8 x float>, <8 x float>)
declare i32 @llvm.x86.avx.vtestz.pd(<2 x double>, <2 x double>)
declare i32 @llvm.x86.avx.vtestz.pd.256(<4 x double>, <4 x double>)
declare i32 @llvm.x86.sse41.ptestc(<2 x i64>, <2 x i64>)
declare i32 @llvm.x86.avx.ptestc.256(<4 x i64>, <4 x i64>)
declare i32 @llvm.x86.avx.vtestc.ps(<4 x float>, <4 x float>)
declare i32 @llvm.x86.avx.vtestc.ps.256(<8 x float>, <8 x float>)
declare i32 @llvm.x86.avx.vtestc.pd(<2 x double>, <2 x double>)
declare i32 @llvm.x86.avx.vtestc.pd.256(<4 x double>, <4 x double>)
declare i32 @llvm.x86.sse41.ptestnzc(<2 x i64>, <2 x i64>)
declare i32 @llvm.x86.avx.ptestnzc.256(<4 x i64>, <4 x i64>)
declare i32 @llvm.x86.avx.vtestnzc.ps(<4 x float>, <4 x float>)
declare i32 @llvm.x86.avx.vtestnzc.ps.256(<8 x float>, <8 x float>)
declare i32 @llvm.x86.avx.vtestnzc.pd(<2 x double>, <2 x double>)
declare i32 @llvm.x86.avx.vtestnzc.pd.256(<4 x double>, <4 x double>)
declare <4 x i32> @llvm.x86.avx2.gather.d.d(<4 x i32>, ptr, <4 x i32>, <4 x i32>, i8)
declare <8 x i32> @llvm.x86.avx2.gather.d.d.256(<8 x i32>, ptr, <8 x i32>, <8 x i32>, i8)
declare <2 x i64> @llvm.x86.avx2.gather.d.q(<2 x i64>, ptr, <4 x i32>, <2 x i64>, i8)
declare <4 x i64> @llvm.x86.avx2.gather.d.q.256(<4 x i64>, ptr, <4 x i32>, <4 x i64>, i8)
declare <4 x float> @llvm.x86.avx2.gather.d.ps(<4 x float>, ptr, <4 x i32>, <4 x float>, i8)
declare <8 x float> @llvm.x86.avx2.gather.d.ps.256(<8 x float>, ptr, <8 x i32>, <8 x float>, i8)
declare <2 x double> @llvm.x86.avx2.gather.d.pd(<2 x double>, ptr, <4 x i32>, <2 x double>, i8)
declare <4 x double> @llvm.x86.avx2.gather.d.pd.256(<4 x double>, ptr, <4 x i32>, <4 x double>, i8)
declare <4 x i32> @llvm.x86.avx2.gather.q.d(<4 x i32>, ptr, <2 x i64>, <4 x i32>, i8)
declare <4 x i32> @llvm.x86.avx2.gather.q.d.256(<4 x i32>, ptr, <4 x i64>, <4 x i32>, i8)
declare <2 x i64> @llvm.x86.avx2.gather.q.q(<2 x i64>, ptr, <2 x i64>, <2 x i64>, i8)
declare <4 x i64> @llvm.x86.avx2.gather.q.q.256(<4 x i64>, ptr, <4 x i64>, <4 x i64>, i8)
declare <4 x float> @llvm.x86.avx2.gather.q.ps(<4 x float>, ptr, <2 x i64>, <4 x float>, i8)
declare <4 x float> @llvm.x86.avx2.gather.q.ps.256(<4 x float>, ptr, <4 x i64>, <4 x float>, i8)
declare <2 x double> @llvm.x86.avx2.gather.q.pd(<2 x double>, ptr, <2 x i64>, <2 x double>, i8)
declare <4 x double> @llvm.x86.avx2.gather.q.pd.256(<4 x double>, ptr, <4 x i64>, <4 x double>, i8)

attributes #0 = { nounwind "target-features"="+sse2" }
attributes #1 = { nounwind "target-features"="+sse3" }
attributes #2 = { nounwind "target-features"="+ssse3" }
attributes #3 = { nounwind "target-features"="+sse4.1" }
attributes #4 = { nounwind "target-features"="+avx" }
attributes #5 = { nounwind "target-features"="+avx2" }
