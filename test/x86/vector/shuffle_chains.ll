; Shuffle chains of constants and one scalar (isel/shuffle_chains.py),
; composed into a broadcast and one blend with a constant per piece, and
; 128-bit shuffles that keep every lane in place, which are one blend:
; vpblendd with AVX2, blendps/pblendw with SSE4.1, and, andn and or on
; SSE2. shuffle_chains_check.ll runs them (cg.shuffle_chains.t).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; ldecod's ercReset: zeros, a splat and ones interleaved into 24 lanes.
define void @interleave_24(ptr %out, i32 %x) #0 {
entry:
  %i = insertelement <8 x i32> poison, i32 %x, i64 0
  %s = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %zs = shufflevector <8 x i32> zeroinitializer, <8 x i32> %s, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %r = shufflevector <16 x i32> %zs, <16 x i32> <i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison>, <24 x i32> <i32 0, i32 8, i32 16, i32 1, i32 9, i32 17, i32 2, i32 10, i32 18, i32 3, i32 11, i32 19, i32 4, i32 12, i32 20, i32 5, i32 13, i32 21, i32 6, i32 14, i32 22, i32 7, i32 15, i32 23>
  store <24 x i32> %r, ptr %out, align 4
  ret void
}

; Its epilogue: the same with four lanes each, with AVX2 and on SSE2.
define void @interleave_12(ptr %out, i32 %x) #0 {
entry:
  %i = insertelement <4 x i32> poison, i32 %x, i64 0
  %zs = shufflevector <4 x i32> zeroinitializer, <4 x i32> %i, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %r = shufflevector <8 x i32> %zs, <8 x i32> <i32 1, i32 1, i32 1, i32 1, i32 poison, i32 poison, i32 poison, i32 poison>, <12 x i32> <i32 0, i32 4, i32 8, i32 1, i32 5, i32 9, i32 2, i32 6, i32 10, i32 3, i32 7, i32 11>
  store <12 x i32> %r, ptr %out, align 4
  ret void
}

define void @interleave_12_sse2(ptr %out, i32 %x) #1 {
entry:
  %i = insertelement <4 x i32> poison, i32 %x, i64 0
  %zs = shufflevector <4 x i32> zeroinitializer, <4 x i32> %i, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %r = shufflevector <8 x i32> %zs, <8 x i32> <i32 1, i32 1, i32 1, i32 1, i32 poison, i32 poison, i32 poison, i32 poison>, <12 x i32> <i32 0, i32 4, i32 8, i32 1, i32 5, i32 9, i32 2, i32 6, i32 10, i32 3, i32 7, i32 11>
  store <12 x i32> %r, ptr %out, align 4
  ret void
}

; A float splat between constants, in two steps: blendps with SSE4.1.
define void @float_chain(ptr %out, float %f) #2 {
entry:
  %i = insertelement <4 x float> poison, float %f, i64 0
  %a = shufflevector <4 x float> %i, <4 x float> <float 1.0, float 2.0, float 3.0, float 4.0>, <4 x i32> <i32 0, i32 5, i32 0, i32 7>
  %r = shufflevector <4 x float> %a, <4 x float> <float 5.0, float 6.0, float 7.0, float 8.0>, <4 x i32> <i32 4, i32 1, i32 2, i32 3>
  store <4 x float> %r, ptr %out, align 4
  ret void
}

; Constants alone: the constant.
define void @constant_chain(ptr %out) #0 {
entry:
  %a = shufflevector <4 x i32> <i32 1, i32 2, i32 3, i32 4>, <4 x i32> <i32 5, i32 6, i32 7, i32 8>, <4 x i32> <i32 7, i32 0, i32 5, i32 2>
  %r = shufflevector <4 x i32> %a, <4 x i32> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 3, i32 2, i32 1>
  store <8 x i32> %r, ptr %out, align 4
  ret void
}

; Two loaded vectors, every lane in place.
define void @blend_dwords(ptr %out, ptr %a, ptr %b) #0 {
entry:
  %x = load <4 x i32>, ptr %a, align 4
  %y = load <4 x i32>, ptr %b, align 4
  %r = shufflevector <4 x i32> %x, <4 x i32> %y, <4 x i32> <i32 0, i32 5, i32 6, i32 3>
  store <4 x i32> %r, ptr %out, align 4
  ret void
}

define void @blend_words_sse41(ptr %out, ptr %a, ptr %b) #2 {
entry:
  %x = load <8 x i16>, ptr %a, align 2
  %y = load <8 x i16>, ptr %b, align 2
  %r = shufflevector <8 x i16> %x, <8 x i16> %y, <8 x i32> <i32 8, i32 1, i32 2, i32 11, i32 12, i32 5, i32 poison, i32 15>
  store <8 x i16> %r, ptr %out, align 2
  ret void
}

define void @blend_bytes_sse2(ptr %out, ptr %a, ptr %b) #1 {
entry:
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = shufflevector <16 x i8> %x, <16 x i8> %y, <16 x i32> <i32 16, i32 1, i32 18, i32 3, i32 4, i32 5, i32 22, i32 23, i32 8, i32 9, i32 10, i32 27, i32 12, i32 29, i32 14, i32 15>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
attributes #1 = { nounwind }
attributes #2 = { nounwind "target-features"="+sse4.1" }
