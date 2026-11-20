; AVX-512's ternary logic intrinsics with VL, as folly's AVX-512 CRC-32C
; (avx512_crc32c_v8s3x4) calls them: VPTERNLOGQ and VPTERNLOGD of 128 and
; 256 bits. A load only the call reads is the memory operand, the third: a
; load of the first or second operand takes that place, the truth table
; permuted, as llc does.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define <2 x i64> @q128(<2 x i64> %a, <2 x i64> %b, <2 x i64> %c) #0 {
  %r = call <2 x i64> @llvm.x86.avx512.pternlog.q.128(<2 x i64> %a, <2 x i64> %b, <2 x i64> %c, i32 150)
  ret <2 x i64> %r
}
define <2 x i64> @q128_load_c(<2 x i64> %a, <2 x i64> %b, ptr %p) #0 {
  %c = load <2 x i64>, ptr %p, align 1
  %r = call <2 x i64> @llvm.x86.avx512.pternlog.q.128(<2 x i64> %a, <2 x i64> %b, <2 x i64> %c, i32 202)
  ret <2 x i64> %r
}
define <2 x i64> @q128_load_a(ptr %p, <2 x i64> %b, <2 x i64> %c) #0 {
  %a = load <2 x i64>, ptr %p, align 1
  %r = call <2 x i64> @llvm.x86.avx512.pternlog.q.128(<2 x i64> %a, <2 x i64> %b, <2 x i64> %c, i32 202)
  ret <2 x i64> %r
}
define <4 x i32> @d128_load_b(<4 x i32> %a, ptr %p, <4 x i32> %c) #0 {
  %b = load <4 x i32>, ptr %p, align 1
  %r = call <4 x i32> @llvm.x86.avx512.pternlog.d.128(<4 x i32> %a, <4 x i32> %b, <4 x i32> %c, i32 202)
  ret <4 x i32> %r
}
define void @d256(ptr %r, ptr %p, ptr %q, ptr %s) #0 {
  %a = load <8 x i32>, ptr %p, align 1
  %b = load <8 x i32>, ptr %q, align 1
  %c = load <8 x i32>, ptr %s, align 1
  %b2 = add <8 x i32> %b, %b
  %m = call <8 x i32> @llvm.x86.avx512.pternlog.d.256(<8 x i32> %b2, <8 x i32> %a, <8 x i32> %c, i32 228)
  store <8 x i32> %m, ptr %r, align 1
  ret void
}
declare <2 x i64> @llvm.x86.avx512.pternlog.q.128(<2 x i64>, <2 x i64>, <2 x i64>, i32)
declare <4 x i32> @llvm.x86.avx512.pternlog.d.128(<4 x i32>, <4 x i32>, <4 x i32>, i32)
declare <8 x i32> @llvm.x86.avx512.pternlog.d.256(<8 x i32>, <8 x i32>, <8 x i32>, i32)
attributes #0 = { nounwind "target-features"="+avx512f,+avx512vl" }
