; SSE3's and AVX's lddqu intrinsics, as clang's _mm_lddqu_si128 and
; _mm256_lddqu_si256 (snappy's 32-byte copies) call them: unaligned loads,
; which vector legalization splits like any other where a graph keeps no
; YMM pieces, and which stay before a later store to their bytes.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @copy32(ptr %d, ptr %s) #0 {
  %v = call <32 x i8> @llvm.x86.avx.ldu.dq.256(ptr %s)
  store <32 x i8> %v, ptr %d, align 1
  ret void
}
define <16 x i8> @ldu128(ptr %s) #1 {
  %v = call <16 x i8> @llvm.x86.sse3.ldu.dq(ptr %s)
  ret <16 x i8> %v
}
define <16 x i8> @ldu128_add(ptr %s, <16 x i8> %x) #1 {
  %v = call <16 x i8> @llvm.x86.sse3.ldu.dq(ptr %s)
  %r = add <16 x i8> %v, %x
  ret <16 x i8> %r
}
; AVX without AVX2 has no YMM pieces: two 16-byte loads.
define void @ldu256_avx1(ptr %d, ptr %s) #2 {
  %v = call <32 x i8> @llvm.x86.avx.ldu.dq.256(ptr %s)
  %w = add <32 x i8> %v, %v
  store <32 x i8> %w, ptr %d, align 1
  ret void
}
; The load reads before the store to the same bytes.
define void @store_between(ptr %d, ptr %s) #0 {
  %v = call <32 x i8> @llvm.x86.avx.ldu.dq.256(ptr %s)
  store <32 x i8> zeroinitializer, ptr %s, align 1
  store <32 x i8> %v, ptr %d, align 1
  ret void
}
declare <32 x i8> @llvm.x86.avx.ldu.dq.256(ptr)
declare <16 x i8> @llvm.x86.sse3.ldu.dq(ptr)
attributes #0 = { nounwind "target-features"="+avx2" }
attributes #1 = { nounwind "target-features"="+sse3" }
attributes #2 = { nounwind "target-features"="+avx" }
