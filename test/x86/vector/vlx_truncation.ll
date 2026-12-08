; Truncations and word products of AVX-512VL and VNNI targets: one vpmov*
; per XMM or YMM truncation, the even dwords of a ZMM register as vpmovqd,
; dword products of signed words as vpmaddwd, added into vpdpwssd.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define <8 x i8> @dwords_to_bytes(<8 x i32> %x) #0 {
  %s = lshr <8 x i32> %x, splat (i32 4)
  %t = trunc nuw <8 x i32> %s to <8 x i8>
  ret <8 x i8> %t
}

define <4 x i8> @xmm_dwords_to_bytes(<4 x i32> %x) #0 {
  %t = trunc <4 x i32> %x to <4 x i8>
  ret <4 x i8> %t
}

define <8 x i16> @dwords_to_words(<8 x i32> %x) #0 {
  %t = trunc <8 x i32> %x to <8 x i16>
  ret <8 x i16> %t
}

define <4 x i32> @qwords_to_dwords(<4 x i64> %x) #0 {
  %t = trunc <4 x i64> %x to <4 x i32>
  ret <4 x i32> %t
}

define <2 x i32> @xmm_qwords_to_dwords(<2 x i64> %x) #0 {
  %t = trunc <2 x i64> %x to <2 x i32>
  ret <2 x i32> %t
}

define <4 x i16> @qwords_to_words(<4 x i64> %x) #0 {
  %t = trunc <4 x i64> %x to <4 x i16>
  ret <4 x i16> %t
}

define void @zmm_qwords_to_dwords(ptr %p, ptr %q) #0 {
  %x = load <8 x i64>, ptr %p, align 64
  %y = mul <8 x i64> %x, %x
  %t = trunc <8 x i64> %y to <8 x i32>
  store <8 x i32> %t, ptr %q, align 32
  ret void
}

; Each lane of a truncated <8 x i64> stored at the address its untruncated
; lane gives: ZMM pieces would take every quarter out (vextracti32x4), so
; the graph keeps smaller pieces.
define void @lane_stores(ptr %p, ptr %q) #0 {
  %i = load <8 x i64>, ptr %q, align 64
  %j = or disjoint <8 x i64> %i, splat (i64 1)
  %t = trunc nuw <8 x i64> %j to <8 x i32>
  %i0 = extractelement <8 x i64> %j, i64 0
  %i1 = extractelement <8 x i64> %j, i64 1
  %i2 = extractelement <8 x i64> %j, i64 2
  %i3 = extractelement <8 x i64> %j, i64 3
  %i4 = extractelement <8 x i64> %j, i64 4
  %i5 = extractelement <8 x i64> %j, i64 5
  %i6 = extractelement <8 x i64> %j, i64 6
  %i7 = extractelement <8 x i64> %j, i64 7
  %v0 = extractelement <8 x i32> %t, i64 0
  %v1 = extractelement <8 x i32> %t, i64 1
  %v2 = extractelement <8 x i32> %t, i64 2
  %v3 = extractelement <8 x i32> %t, i64 3
  %v4 = extractelement <8 x i32> %t, i64 4
  %v5 = extractelement <8 x i32> %t, i64 5
  %v6 = extractelement <8 x i32> %t, i64 6
  %v7 = extractelement <8 x i32> %t, i64 7
  %a0 = getelementptr inbounds i32, ptr %p, i64 %i0
  %a1 = getelementptr inbounds i32, ptr %p, i64 %i1
  %a2 = getelementptr inbounds i32, ptr %p, i64 %i2
  %a3 = getelementptr inbounds i32, ptr %p, i64 %i3
  %a4 = getelementptr inbounds i32, ptr %p, i64 %i4
  %a5 = getelementptr inbounds i32, ptr %p, i64 %i5
  %a6 = getelementptr inbounds i32, ptr %p, i64 %i6
  %a7 = getelementptr inbounds i32, ptr %p, i64 %i7
  store i32 %v0, ptr %a0, align 4
  store i32 %v1, ptr %a1, align 4
  store i32 %v2, ptr %a2, align 4
  store i32 %v3, ptr %a3, align 4
  store i32 %v4, ptr %a4, align 4
  store i32 %v5, ptr %a5, align 4
  store i32 %v6, ptr %a6, align 4
  store i32 %v7, ptr %a7, align 4
  ret void
}

define <8 x i32> @word_product(<8 x i8> %x) #0 {
  %a = zext <8 x i8> %x to <8 x i32>
  %m = mul nuw nsw <8 x i32> %a, splat (i32 3)
  ret <8 x i32> %m
}

define <8 x i32> @word_product_sum(<8 x i8> %x, <8 x i8> %y) #0 {
  %a = zext <8 x i8> %x to <8 x i32>
  %b = zext <8 x i8> %y to <8 x i32>
  %m = mul nuw nsw <8 x i32> %a, splat (i32 3)
  %r = add nuw nsw <8 x i32> %m, %b
  ret <8 x i32> %r
}

define <8 x i32> @dword_product(<8 x i32> %x) #0 {
  %m = mul <8 x i32> %x, splat (i32 3)
  ret <8 x i32> %m
}

define <8 x i32> @word_product_sum_slow(<8 x i8> %x, <8 x i8> %y) #1 {
  %a = zext <8 x i8> %x to <8 x i32>
  %b = zext <8 x i8> %y to <8 x i32>
  %m = mul nuw nsw <8 x i32> %a, splat (i32 3)
  %r = add nuw nsw <8 x i32> %m, %b
  ret <8 x i32> %r
}

attributes #0 = { "target-cpu"="znver5" }
attributes #1 = { "target-cpu"="icelake-server" }
