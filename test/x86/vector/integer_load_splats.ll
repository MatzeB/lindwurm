; Integer reads repeated in every lane of a vector: one broadcast from
; memory with AVX2 (`vpbroadcastb` to `vpbroadcastq`), and `vmovddup`,
; `vbroadcastss` and `vbroadcastsd` with AVX alone; SSE keeps its load
; and shuffle. A read that something else needs too, a volatile one and
; one a store follows keep theirs.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @xmm_i8(ptr %p, ptr %out) #0 {
  %v = load i8, ptr %p, align 1
  %i = insertelement <16 x i8> poison, i8 %v, i64 0
  %s = shufflevector <16 x i8> %i, <16 x i8> poison, <16 x i32> zeroinitializer
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @ymm_i8(ptr %p, ptr %out) #0 {
  %v = load i8, ptr %p, align 1
  %i = insertelement <32 x i8> poison, i8 %v, i64 0
  %s = shufflevector <32 x i8> %i, <32 x i8> poison, <32 x i32> zeroinitializer
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @xmm_i16(ptr %p, ptr %out) #0 {
  %v = load i16, ptr %p, align 1
  %i = insertelement <8 x i16> poison, i16 %v, i64 0
  %s = shufflevector <8 x i16> %i, <8 x i16> poison, <8 x i32> zeroinitializer
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @ymm_i16(ptr %p, ptr %out) #0 {
  %v = load i16, ptr %p, align 1
  %i = insertelement <16 x i16> poison, i16 %v, i64 0
  %s = shufflevector <16 x i16> %i, <16 x i16> poison, <16 x i32> zeroinitializer
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @xmm_i32(ptr %p, ptr %out) #0 {
  %v = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %v, i64 0
  %s = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @ymm_i32(ptr %p, ptr %out) #0 {
  %v = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %v, i64 0
  %s = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @xmm_i64(ptr %p, ptr %out) #0 {
  %v = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %v, i64 0
  %s = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @ymm_i64(ptr %p, ptr %out) #0 {
  %v = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %v, i64 0
  %s = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @avx_xmm_i32(ptr %p, ptr %out) #1 {
  %v = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %v, i64 0
  %s = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @avx_ymm_i32(ptr %p, ptr %out) #1 {
  %v = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %v, i64 0
  %s = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @avx_xmm_i64(ptr %p, ptr %out) #1 {
  %v = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %v, i64 0
  %s = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @avx_ymm_i64(ptr %p, ptr %out) #1 {
  %v = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %v, i64 0
  %s = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @avx_xmm_i8(ptr %p, ptr %out) #1 {
  %v = load i8, ptr %p, align 1
  %i = insertelement <16 x i8> poison, i8 %v, i64 0
  %s = shufflevector <16 x i8> %i, <16 x i8> poison, <16 x i32> zeroinitializer
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @avx_xmm_i16(ptr %p, ptr %out) #1 {
  %v = load i16, ptr %p, align 1
  %i = insertelement <8 x i16> poison, i16 %v, i64 0
  %s = shufflevector <8 x i16> %i, <8 x i16> poison, <8 x i32> zeroinitializer
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @short_i32(ptr %p, ptr %out) #0 {
  %v = load i32, ptr %p, align 1
  %i = insertelement <2 x i32> poison, i32 %v, i64 0
  %s = shufflevector <2 x i32> %i, <2 x i32> poison, <2 x i32> zeroinitializer
  store <2 x i32> %s, ptr %out, align 1
  ret void
}

define void @sse_i64(ptr %p, ptr %out) #2 {
  %v = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %v, i64 0
  %s = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @sse_i32(ptr %p, ptr %out) #2 {
  %v = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %v, i64 0
  %s = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @evex_i64(ptr %p, ptr %out) #3 {
  %v = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %v, i64 0
  %s = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @evex_ymm_i32(ptr %p, ptr %out) #3 {
  %v = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %v, i64 0
  %s = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

; The scalar is read too: it stays in a general register.
define i32 @scalar_too(ptr %p, ptr %out) #0 {
  %v = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %v, i64 0
  %s = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  store <4 x i32> %s, ptr %out, align 1
  ret i32 %v
}

define void @volatile_i64(ptr %p, ptr %out) #0 {
  %v = load volatile i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %v, i64 0
  %s = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

; The broadcast reads where the scalar load did, before the store.
define void @alias_i64(ptr %p, ptr %out, ptr %alias) #0 {
  %v = load i64, ptr %p, align 1
  store i64 0, ptr %alias, align 1
  %i = insertelement <2 x i64> poison, i64 %v, i64 0
  %s = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

; Two widths in one block: one YMM broadcast, its low half for the other.
define void @both_widths(ptr %p, ptr %narrow, ptr %wide) #0 {
  %v = load i16, ptr %p, align 1
  %i = insertelement <8 x i16> poison, i16 %v, i64 0
  %s = shufflevector <8 x i16> %i, <8 x i16> poison, <8 x i32> zeroinitializer
  store <8 x i16> %s, ptr %narrow, align 1
  %j = insertelement <16 x i16> poison, i16 %v, i64 0
  %t = shufflevector <16 x i16> %j, <16 x i16> poison, <16 x i32> zeroinitializer
  store <16 x i16> %t, ptr %wide, align 1
  ret void
}

attributes #0 = { "target-cpu"="haswell" "tune-cpu"="znver4" }
attributes #1 = { "target-cpu"="x86-64" "target-features"="+avx,-avx2" }
attributes #2 = { "target-cpu"="x86-64-v2" }
attributes #3 = { "target-cpu"="znver4" }
