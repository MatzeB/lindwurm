; Carry-less multiplication: llvm.x86.pclmulqdq, which clang's
; _mm_clmulepi64_si128 calls, as PCLMULQDQ for SSE and its VEX form for AVX,
; and llvm.x86.pclmulqdq.256 (_mm256_clmulepi64_epi128) as VPCLMULQDQ's YMM
; form, each with the four qword selections. A load that only the call reads
; is the memory operand, the first with the selector's halves exchanged;
; SSE folds only one aligned to 16 bytes.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define <2 x i64> @sse00(<2 x i64> %a, <2 x i64> %b) #0 {
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 0)
  ret <2 x i64> %r
}

define <2 x i64> @sse01(<2 x i64> %a, <2 x i64> %b) #0 {
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 1)
  ret <2 x i64> %r
}

define <2 x i64> @sse10(<2 x i64> %a, <2 x i64> %b) #0 {
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 16)
  ret <2 x i64> %r
}

define <2 x i64> @sse11(<2 x i64> %a, <2 x i64> %b) #0 {
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 17)
  ret <2 x i64> %r
}

define <2 x i64> @sse_load(<2 x i64> %a, ptr %p) #0 {
  %b = load <2 x i64>, ptr %p, align 16
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 1)
  ret <2 x i64> %r
}

; The load is the first operand: the selector becomes 16.
define <2 x i64> @sse_load_first(ptr %p, <2 x i64> %b) #0 {
  %a = load <2 x i64>, ptr %p, align 16
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 1)
  ret <2 x i64> %r
}

; SSE's memory operand must be aligned: this load stays apart.
define <2 x i64> @sse_unaligned(<2 x i64> %a, ptr %p) #0 {
  %b = load <2 x i64>, ptr %p, align 1
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 17)
  ret <2 x i64> %r
}

define <2 x i64> @avx00(<2 x i64> %a, <2 x i64> %b) #1 {
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 0)
  ret <2 x i64> %r
}

define <2 x i64> @avx01(<2 x i64> %a, <2 x i64> %b) #1 {
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 1)
  ret <2 x i64> %r
}

define <2 x i64> @avx10(<2 x i64> %a, <2 x i64> %b) #1 {
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 16)
  ret <2 x i64> %r
}

define <2 x i64> @avx11(<2 x i64> %a, <2 x i64> %b) #1 {
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 17)
  ret <2 x i64> %r
}

; VEX takes any alignment.
define <2 x i64> @avx_unaligned(<2 x i64> %a, ptr %p) #1 {
  %b = load <2 x i64>, ptr %p, align 1
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 16)
  ret <2 x i64> %r
}

define <2 x i64> @avx_load_first(ptr %p, <2 x i64> %b) #1 {
  %a = load <2 x i64>, ptr %p, align 1
  %r = call <2 x i64> @llvm.x86.pclmulqdq(<2 x i64> %a, <2 x i64> %b, i8 16)
  ret <2 x i64> %r
}

define void @ymm00(ptr %r, ptr %p, ptr %q) #2 {
  %a = load <4 x i64>, ptr %p, align 1
  %b = load <4 x i64>, ptr %q, align 1
  %m = call <4 x i64> @llvm.x86.pclmulqdq.256(<4 x i64> %a, <4 x i64> %b, i8 0)
  store <4 x i64> %m, ptr %r, align 1
  ret void
}

define void @ymm01(ptr %r, ptr %p, ptr %q) #2 {
  %a = load <4 x i64>, ptr %p, align 1
  %b = load <4 x i64>, ptr %q, align 1
  %m = call <4 x i64> @llvm.x86.pclmulqdq.256(<4 x i64> %a, <4 x i64> %b, i8 1)
  store <4 x i64> %m, ptr %r, align 1
  ret void
}

define void @ymm10(ptr %r, ptr %p, ptr %q) #2 {
  %a = load <4 x i64>, ptr %p, align 1
  %b = load <4 x i64>, ptr %q, align 1
  %m = call <4 x i64> @llvm.x86.pclmulqdq.256(<4 x i64> %a, <4 x i64> %b, i8 16)
  store <4 x i64> %m, ptr %r, align 1
  ret void
}

define void @ymm11(ptr %r, ptr %p, ptr %q) #2 {
  %a = load <4 x i64>, ptr %p, align 1
  %b = load <4 x i64>, ptr %q, align 1
  %m = call <4 x i64> @llvm.x86.pclmulqdq.256(<4 x i64> %a, <4 x i64> %b, i8 17)
  store <4 x i64> %m, ptr %r, align 1
  ret void
}

; The second operand is computed: the load of the first folds, selector 16.
define void @ymm_load_first(ptr %r, ptr %p, ptr %q) #2 {
  %a = load <4 x i64>, ptr %p, align 1
  %b = load <4 x i64>, ptr %q, align 1
  %twice = add <4 x i64> %b, %b
  %m = call <4 x i64> @llvm.x86.pclmulqdq.256(<4 x i64> %a, <4 x i64> %twice, i8 1)
  store <4 x i64> %m, ptr %r, align 1
  ret void
}

declare <2 x i64> @llvm.x86.pclmulqdq(<2 x i64>, <2 x i64>, i8 immarg)
declare <4 x i64> @llvm.x86.pclmulqdq.256(<4 x i64>, <4 x i64>, i8 immarg)

attributes #0 = { nounwind "target-features"="+pclmul,+sse4.2" }
attributes #1 = { nounwind "target-features"="+pclmul,+avx" }
attributes #2 = { nounwind "target-features"="+pclmul,+avx2,+vpclmulqdq" }
