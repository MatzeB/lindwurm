; The whole compress and expand family: each element type at 128, 256 and 512
; bits, between registers with a pass-through (merge) and zeros (zero), and to
; and from memory (store, load). Every function takes the output, the data, the
; pass-through and the mask's bits. Masks of fewer than eight lanes come as
; clang makes them, the low lanes of a byte's. The functions at the end make
; the mask in other ways, or put a call into a graph with other widths.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @compress_v16i8_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i8>, ptr %a, align 1
  %through = load <16 x i8>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i8> @llvm.x86.avx512.mask.compress.v16i8(<16 x i8> %data, <16 x i8> %through, <16 x i1> %mask)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_v16i8_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i8>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i8> @llvm.x86.avx512.mask.compress.v16i8(<16 x i8> %data, <16 x i8> zeroinitializer, <16 x i1> %mask)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @expand_v16i8_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i8>, ptr %a, align 1
  %through = load <16 x i8>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i8> @llvm.x86.avx512.mask.expand.v16i8(<16 x i8> %data, <16 x i8> %through, <16 x i1> %mask)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @expand_v16i8_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i8>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i8> @llvm.x86.avx512.mask.expand.v16i8(<16 x i8> %data, <16 x i8> zeroinitializer, <16 x i1> %mask)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_v16i8_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i8>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  call void @llvm.masked.compressstore.v16i8(<16 x i8> %data, ptr %out, <16 x i1> %mask)
  ret void
}

define void @expand_v16i8_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <16 x i8>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i8> @llvm.masked.expandload.v16i8(ptr %a, <16 x i1> %mask, <16 x i8> %through)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_v32i8_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <32 x i8>, ptr %a, align 1
  %through = load <32 x i8>, ptr %pass, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  %r = call <32 x i8> @llvm.x86.avx512.mask.compress.v32i8(<32 x i8> %data, <32 x i8> %through, <32 x i1> %mask)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_v32i8_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <32 x i8>, ptr %a, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  %r = call <32 x i8> @llvm.x86.avx512.mask.compress.v32i8(<32 x i8> %data, <32 x i8> zeroinitializer, <32 x i1> %mask)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @expand_v32i8_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <32 x i8>, ptr %a, align 1
  %through = load <32 x i8>, ptr %pass, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  %r = call <32 x i8> @llvm.x86.avx512.mask.expand.v32i8(<32 x i8> %data, <32 x i8> %through, <32 x i1> %mask)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @expand_v32i8_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <32 x i8>, ptr %a, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  %r = call <32 x i8> @llvm.x86.avx512.mask.expand.v32i8(<32 x i8> %data, <32 x i8> zeroinitializer, <32 x i1> %mask)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_v32i8_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <32 x i8>, ptr %a, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  call void @llvm.masked.compressstore.v32i8(<32 x i8> %data, ptr %out, <32 x i1> %mask)
  ret void
}

define void @expand_v32i8_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <32 x i8>, ptr %pass, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  %r = call <32 x i8> @llvm.masked.expandload.v32i8(ptr %a, <32 x i1> %mask, <32 x i8> %through)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_v64i8_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %through = load <64 x i8>, ptr %pass, align 1
  %mask = bitcast i64 %k to <64 x i1>
  %r = call <64 x i8> @llvm.x86.avx512.mask.compress.v64i8(<64 x i8> %data, <64 x i8> %through, <64 x i1> %mask)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_v64i8_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %mask = bitcast i64 %k to <64 x i1>
  %r = call <64 x i8> @llvm.x86.avx512.mask.compress.v64i8(<64 x i8> %data, <64 x i8> zeroinitializer, <64 x i1> %mask)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @expand_v64i8_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %through = load <64 x i8>, ptr %pass, align 1
  %mask = bitcast i64 %k to <64 x i1>
  %r = call <64 x i8> @llvm.x86.avx512.mask.expand.v64i8(<64 x i8> %data, <64 x i8> %through, <64 x i1> %mask)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @expand_v64i8_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %mask = bitcast i64 %k to <64 x i1>
  %r = call <64 x i8> @llvm.x86.avx512.mask.expand.v64i8(<64 x i8> %data, <64 x i8> zeroinitializer, <64 x i1> %mask)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_v64i8_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %mask = bitcast i64 %k to <64 x i1>
  call void @llvm.masked.compressstore.v64i8(<64 x i8> %data, ptr %out, <64 x i1> %mask)
  ret void
}

define void @expand_v64i8_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <64 x i8>, ptr %pass, align 1
  %mask = bitcast i64 %k to <64 x i1>
  %r = call <64 x i8> @llvm.masked.expandload.v64i8(ptr %a, <64 x i1> %mask, <64 x i8> %through)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_v8i16_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i16>, ptr %a, align 1
  %through = load <8 x i16>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i16> @llvm.x86.avx512.mask.compress.v8i16(<8 x i16> %data, <8 x i16> %through, <8 x i1> %mask)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @compress_v8i16_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i16>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i16> @llvm.x86.avx512.mask.compress.v8i16(<8 x i16> %data, <8 x i16> zeroinitializer, <8 x i1> %mask)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @expand_v8i16_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i16>, ptr %a, align 1
  %through = load <8 x i16>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i16> @llvm.x86.avx512.mask.expand.v8i16(<8 x i16> %data, <8 x i16> %through, <8 x i1> %mask)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @expand_v8i16_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i16>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i16> @llvm.x86.avx512.mask.expand.v8i16(<8 x i16> %data, <8 x i16> zeroinitializer, <8 x i1> %mask)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @compress_v8i16_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i16>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  call void @llvm.masked.compressstore.v8i16(<8 x i16> %data, ptr %out, <8 x i1> %mask)
  ret void
}

define void @expand_v8i16_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <8 x i16>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i16> @llvm.masked.expandload.v8i16(ptr %a, <8 x i1> %mask, <8 x i16> %through)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @compress_v16i16_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i16>, ptr %a, align 1
  %through = load <16 x i16>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i16> @llvm.x86.avx512.mask.compress.v16i16(<16 x i16> %data, <16 x i16> %through, <16 x i1> %mask)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @compress_v16i16_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i16>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i16> @llvm.x86.avx512.mask.compress.v16i16(<16 x i16> %data, <16 x i16> zeroinitializer, <16 x i1> %mask)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @expand_v16i16_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i16>, ptr %a, align 1
  %through = load <16 x i16>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i16> @llvm.x86.avx512.mask.expand.v16i16(<16 x i16> %data, <16 x i16> %through, <16 x i1> %mask)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @expand_v16i16_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i16>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i16> @llvm.x86.avx512.mask.expand.v16i16(<16 x i16> %data, <16 x i16> zeroinitializer, <16 x i1> %mask)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @compress_v16i16_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i16>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  call void @llvm.masked.compressstore.v16i16(<16 x i16> %data, ptr %out, <16 x i1> %mask)
  ret void
}

define void @expand_v16i16_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <16 x i16>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i16> @llvm.masked.expandload.v16i16(ptr %a, <16 x i1> %mask, <16 x i16> %through)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @compress_v32i16_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <32 x i16>, ptr %a, align 1
  %through = load <32 x i16>, ptr %pass, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  %r = call <32 x i16> @llvm.x86.avx512.mask.compress.v32i16(<32 x i16> %data, <32 x i16> %through, <32 x i1> %mask)
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

define void @compress_v32i16_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <32 x i16>, ptr %a, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  %r = call <32 x i16> @llvm.x86.avx512.mask.compress.v32i16(<32 x i16> %data, <32 x i16> zeroinitializer, <32 x i1> %mask)
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

define void @expand_v32i16_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <32 x i16>, ptr %a, align 1
  %through = load <32 x i16>, ptr %pass, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  %r = call <32 x i16> @llvm.x86.avx512.mask.expand.v32i16(<32 x i16> %data, <32 x i16> %through, <32 x i1> %mask)
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

define void @expand_v32i16_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <32 x i16>, ptr %a, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  %r = call <32 x i16> @llvm.x86.avx512.mask.expand.v32i16(<32 x i16> %data, <32 x i16> zeroinitializer, <32 x i1> %mask)
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

define void @compress_v32i16_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <32 x i16>, ptr %a, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  call void @llvm.masked.compressstore.v32i16(<32 x i16> %data, ptr %out, <32 x i1> %mask)
  ret void
}

define void @expand_v32i16_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <32 x i16>, ptr %pass, align 1
  %bits = trunc i64 %k to i32
  %mask = bitcast i32 %bits to <32 x i1>
  %r = call <32 x i16> @llvm.masked.expandload.v32i16(ptr %a, <32 x i1> %mask, <32 x i16> %through)
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

define void @compress_v4i32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i32>, ptr %a, align 1
  %through = load <4 x i32>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i32> @llvm.x86.avx512.mask.compress.v4i32(<4 x i32> %data, <4 x i32> %through, <4 x i1> %mask)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @compress_v4i32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i32> @llvm.x86.avx512.mask.compress.v4i32(<4 x i32> %data, <4 x i32> zeroinitializer, <4 x i1> %mask)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @expand_v4i32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i32>, ptr %a, align 1
  %through = load <4 x i32>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i32> @llvm.x86.avx512.mask.expand.v4i32(<4 x i32> %data, <4 x i32> %through, <4 x i1> %mask)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @expand_v4i32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i32> @llvm.x86.avx512.mask.expand.v4i32(<4 x i32> %data, <4 x i32> zeroinitializer, <4 x i1> %mask)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @compress_v4i32_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  call void @llvm.masked.compressstore.v4i32(<4 x i32> %data, ptr %out, <4 x i1> %mask)
  ret void
}

define void @expand_v4i32_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <4 x i32>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i32> @llvm.masked.expandload.v4i32(ptr %a, <4 x i1> %mask, <4 x i32> %through)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @compress_v8i32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i32>, ptr %a, align 1
  %through = load <8 x i32>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i32> @llvm.x86.avx512.mask.compress.v8i32(<8 x i32> %data, <8 x i32> %through, <8 x i1> %mask)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @compress_v8i32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i32> @llvm.x86.avx512.mask.compress.v8i32(<8 x i32> %data, <8 x i32> zeroinitializer, <8 x i1> %mask)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @expand_v8i32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i32>, ptr %a, align 1
  %through = load <8 x i32>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i32> @llvm.x86.avx512.mask.expand.v8i32(<8 x i32> %data, <8 x i32> %through, <8 x i1> %mask)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @expand_v8i32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i32> @llvm.x86.avx512.mask.expand.v8i32(<8 x i32> %data, <8 x i32> zeroinitializer, <8 x i1> %mask)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @compress_v8i32_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  call void @llvm.masked.compressstore.v8i32(<8 x i32> %data, ptr %out, <8 x i1> %mask)
  ret void
}

define void @expand_v8i32_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <8 x i32>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i32> @llvm.masked.expandload.v8i32(ptr %a, <8 x i1> %mask, <8 x i32> %through)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @compress_v16i32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i32>, ptr %a, align 1
  %through = load <16 x i32>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i32> @llvm.x86.avx512.mask.compress.v16i32(<16 x i32> %data, <16 x i32> %through, <16 x i1> %mask)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @compress_v16i32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i32> @llvm.x86.avx512.mask.compress.v16i32(<16 x i32> %data, <16 x i32> zeroinitializer, <16 x i1> %mask)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @expand_v16i32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i32>, ptr %a, align 1
  %through = load <16 x i32>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i32> @llvm.x86.avx512.mask.expand.v16i32(<16 x i32> %data, <16 x i32> %through, <16 x i1> %mask)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @expand_v16i32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i32> @llvm.x86.avx512.mask.expand.v16i32(<16 x i32> %data, <16 x i32> zeroinitializer, <16 x i1> %mask)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @compress_v16i32_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  call void @llvm.masked.compressstore.v16i32(<16 x i32> %data, ptr %out, <16 x i1> %mask)
  ret void
}

define void @expand_v16i32_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <16 x i32>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x i32> @llvm.masked.expandload.v16i32(ptr %a, <16 x i1> %mask, <16 x i32> %through)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @compress_v2i64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x i64>, ptr %a, align 1
  %through = load <2 x i64>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  %r = call <2 x i64> @llvm.x86.avx512.mask.compress.v2i64(<2 x i64> %data, <2 x i64> %through, <2 x i1> %mask)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @compress_v2i64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x i64>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  %r = call <2 x i64> @llvm.x86.avx512.mask.compress.v2i64(<2 x i64> %data, <2 x i64> zeroinitializer, <2 x i1> %mask)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @expand_v2i64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x i64>, ptr %a, align 1
  %through = load <2 x i64>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  %r = call <2 x i64> @llvm.x86.avx512.mask.expand.v2i64(<2 x i64> %data, <2 x i64> %through, <2 x i1> %mask)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @expand_v2i64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x i64>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  %r = call <2 x i64> @llvm.x86.avx512.mask.expand.v2i64(<2 x i64> %data, <2 x i64> zeroinitializer, <2 x i1> %mask)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @compress_v2i64_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x i64>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  call void @llvm.masked.compressstore.v2i64(<2 x i64> %data, ptr %out, <2 x i1> %mask)
  ret void
}

define void @expand_v2i64_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <2 x i64>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  %r = call <2 x i64> @llvm.masked.expandload.v2i64(ptr %a, <2 x i1> %mask, <2 x i64> %through)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @compress_v4i64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i64>, ptr %a, align 1
  %through = load <4 x i64>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i64> @llvm.x86.avx512.mask.compress.v4i64(<4 x i64> %data, <4 x i64> %through, <4 x i1> %mask)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @compress_v4i64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i64>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i64> @llvm.x86.avx512.mask.compress.v4i64(<4 x i64> %data, <4 x i64> zeroinitializer, <4 x i1> %mask)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @expand_v4i64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i64>, ptr %a, align 1
  %through = load <4 x i64>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i64> @llvm.x86.avx512.mask.expand.v4i64(<4 x i64> %data, <4 x i64> %through, <4 x i1> %mask)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @expand_v4i64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i64>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i64> @llvm.x86.avx512.mask.expand.v4i64(<4 x i64> %data, <4 x i64> zeroinitializer, <4 x i1> %mask)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @compress_v4i64_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i64>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  call void @llvm.masked.compressstore.v4i64(<4 x i64> %data, ptr %out, <4 x i1> %mask)
  ret void
}

define void @expand_v4i64_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <4 x i64>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x i64> @llvm.masked.expandload.v4i64(ptr %a, <4 x i1> %mask, <4 x i64> %through)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @compress_v8i64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i64>, ptr %a, align 1
  %through = load <8 x i64>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i64> @llvm.x86.avx512.mask.compress.v8i64(<8 x i64> %data, <8 x i64> %through, <8 x i1> %mask)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @compress_v8i64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i64>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i64> @llvm.x86.avx512.mask.compress.v8i64(<8 x i64> %data, <8 x i64> zeroinitializer, <8 x i1> %mask)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @expand_v8i64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i64>, ptr %a, align 1
  %through = load <8 x i64>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i64> @llvm.x86.avx512.mask.expand.v8i64(<8 x i64> %data, <8 x i64> %through, <8 x i1> %mask)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @expand_v8i64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i64>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i64> @llvm.x86.avx512.mask.expand.v8i64(<8 x i64> %data, <8 x i64> zeroinitializer, <8 x i1> %mask)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @compress_v8i64_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i64>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  call void @llvm.masked.compressstore.v8i64(<8 x i64> %data, ptr %out, <8 x i1> %mask)
  ret void
}

define void @expand_v8i64_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <8 x i64>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x i64> @llvm.masked.expandload.v8i64(ptr %a, <8 x i1> %mask, <8 x i64> %through)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @compress_v4f32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x float>, ptr %a, align 1
  %through = load <4 x float>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x float> @llvm.x86.avx512.mask.compress.v4f32(<4 x float> %data, <4 x float> %through, <4 x i1> %mask)
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @compress_v4f32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x float>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x float> @llvm.x86.avx512.mask.compress.v4f32(<4 x float> %data, <4 x float> zeroinitializer, <4 x i1> %mask)
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @expand_v4f32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x float>, ptr %a, align 1
  %through = load <4 x float>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x float> @llvm.x86.avx512.mask.expand.v4f32(<4 x float> %data, <4 x float> %through, <4 x i1> %mask)
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @expand_v4f32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x float>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x float> @llvm.x86.avx512.mask.expand.v4f32(<4 x float> %data, <4 x float> zeroinitializer, <4 x i1> %mask)
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @compress_v4f32_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x float>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  call void @llvm.masked.compressstore.v4f32(<4 x float> %data, ptr %out, <4 x i1> %mask)
  ret void
}

define void @expand_v4f32_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <4 x float>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x float> @llvm.masked.expandload.v4f32(ptr %a, <4 x i1> %mask, <4 x float> %through)
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @compress_v8f32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x float>, ptr %a, align 1
  %through = load <8 x float>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x float> @llvm.x86.avx512.mask.compress.v8f32(<8 x float> %data, <8 x float> %through, <8 x i1> %mask)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @compress_v8f32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x float>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x float> @llvm.x86.avx512.mask.compress.v8f32(<8 x float> %data, <8 x float> zeroinitializer, <8 x i1> %mask)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @expand_v8f32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x float>, ptr %a, align 1
  %through = load <8 x float>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x float> @llvm.x86.avx512.mask.expand.v8f32(<8 x float> %data, <8 x float> %through, <8 x i1> %mask)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @expand_v8f32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x float>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x float> @llvm.x86.avx512.mask.expand.v8f32(<8 x float> %data, <8 x float> zeroinitializer, <8 x i1> %mask)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @compress_v8f32_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x float>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  call void @llvm.masked.compressstore.v8f32(<8 x float> %data, ptr %out, <8 x i1> %mask)
  ret void
}

define void @expand_v8f32_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <8 x float>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x float> @llvm.masked.expandload.v8f32(ptr %a, <8 x i1> %mask, <8 x float> %through)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @compress_v16f32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x float>, ptr %a, align 1
  %through = load <16 x float>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x float> @llvm.x86.avx512.mask.compress.v16f32(<16 x float> %data, <16 x float> %through, <16 x i1> %mask)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @compress_v16f32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x float>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x float> @llvm.x86.avx512.mask.compress.v16f32(<16 x float> %data, <16 x float> zeroinitializer, <16 x i1> %mask)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @expand_v16f32_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x float>, ptr %a, align 1
  %through = load <16 x float>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x float> @llvm.x86.avx512.mask.expand.v16f32(<16 x float> %data, <16 x float> %through, <16 x i1> %mask)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @expand_v16f32_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x float>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x float> @llvm.x86.avx512.mask.expand.v16f32(<16 x float> %data, <16 x float> zeroinitializer, <16 x i1> %mask)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @compress_v16f32_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <16 x float>, ptr %a, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  call void @llvm.masked.compressstore.v16f32(<16 x float> %data, ptr %out, <16 x i1> %mask)
  ret void
}

define void @expand_v16f32_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <16 x float>, ptr %pass, align 1
  %bits = trunc i64 %k to i16
  %mask = bitcast i16 %bits to <16 x i1>
  %r = call <16 x float> @llvm.masked.expandload.v16f32(ptr %a, <16 x i1> %mask, <16 x float> %through)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @compress_v2f64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x double>, ptr %a, align 1
  %through = load <2 x double>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  %r = call <2 x double> @llvm.x86.avx512.mask.compress.v2f64(<2 x double> %data, <2 x double> %through, <2 x i1> %mask)
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @compress_v2f64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x double>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  %r = call <2 x double> @llvm.x86.avx512.mask.compress.v2f64(<2 x double> %data, <2 x double> zeroinitializer, <2 x i1> %mask)
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @expand_v2f64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x double>, ptr %a, align 1
  %through = load <2 x double>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  %r = call <2 x double> @llvm.x86.avx512.mask.expand.v2f64(<2 x double> %data, <2 x double> %through, <2 x i1> %mask)
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @expand_v2f64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x double>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  %r = call <2 x double> @llvm.x86.avx512.mask.expand.v2f64(<2 x double> %data, <2 x double> zeroinitializer, <2 x i1> %mask)
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @compress_v2f64_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x double>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  call void @llvm.masked.compressstore.v2f64(<2 x double> %data, ptr %out, <2 x i1> %mask)
  ret void
}

define void @expand_v2f64_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <2 x double>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <2 x i32> <i32 0, i32 1>
  %r = call <2 x double> @llvm.masked.expandload.v2f64(ptr %a, <2 x i1> %mask, <2 x double> %through)
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @compress_v4f64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x double>, ptr %a, align 1
  %through = load <4 x double>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x double> @llvm.x86.avx512.mask.compress.v4f64(<4 x double> %data, <4 x double> %through, <4 x i1> %mask)
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @compress_v4f64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x double>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x double> @llvm.x86.avx512.mask.compress.v4f64(<4 x double> %data, <4 x double> zeroinitializer, <4 x i1> %mask)
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @expand_v4f64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x double>, ptr %a, align 1
  %through = load <4 x double>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x double> @llvm.x86.avx512.mask.expand.v4f64(<4 x double> %data, <4 x double> %through, <4 x i1> %mask)
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @expand_v4f64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x double>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x double> @llvm.x86.avx512.mask.expand.v4f64(<4 x double> %data, <4 x double> zeroinitializer, <4 x i1> %mask)
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @compress_v4f64_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x double>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  call void @llvm.masked.compressstore.v4f64(<4 x double> %data, ptr %out, <4 x i1> %mask)
  ret void
}

define void @expand_v4f64_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <4 x double>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %byte = bitcast i8 %bits to <8 x i1>
  %mask = shufflevector <8 x i1> %byte, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <4 x double> @llvm.masked.expandload.v4f64(ptr %a, <4 x i1> %mask, <4 x double> %through)
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @compress_v8f64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x double>, ptr %a, align 1
  %through = load <8 x double>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x double> @llvm.x86.avx512.mask.compress.v8f64(<8 x double> %data, <8 x double> %through, <8 x i1> %mask)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @compress_v8f64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x double>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x double> @llvm.x86.avx512.mask.compress.v8f64(<8 x double> %data, <8 x double> zeroinitializer, <8 x i1> %mask)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @expand_v8f64_merge(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x double>, ptr %a, align 1
  %through = load <8 x double>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x double> @llvm.x86.avx512.mask.expand.v8f64(<8 x double> %data, <8 x double> %through, <8 x i1> %mask)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @expand_v8f64_zero(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x double>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x double> @llvm.x86.avx512.mask.expand.v8f64(<8 x double> %data, <8 x double> zeroinitializer, <8 x i1> %mask)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @compress_v8f64_store(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x double>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  call void @llvm.masked.compressstore.v8f64(<8 x double> %data, ptr %out, <8 x i1> %mask)
  ret void
}

define void @expand_v8f64_load(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %through = load <8 x double>, ptr %pass, align 1
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %r = call <8 x double> @llvm.masked.expandload.v8f64(ptr %a, <8 x i1> %mask, <8 x double> %through)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

; The four and two bits of an i4 and an i2.

define void @bits_i4(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <4 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i4
  %mask = bitcast i4 %bits to <4 x i1>
  %r = call <4 x i32> @llvm.x86.avx512.mask.compress.v4i32(<4 x i32> %data, <4 x i32> zeroinitializer, <4 x i1> %mask)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @bits_i2(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <2 x i64>, ptr %a, align 1
  %bits = trunc i64 %k to i2
  %mask = bitcast i2 %bits to <2 x i1>
  %r = call <2 x i64> @llvm.x86.avx512.mask.compress.v2i64(<2 x i64> %data, <2 x i64> zeroinitializer, <2 x i1> %mask)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

; A mask that is the argument or the result of a function, or comes from memory.

define internal <8 x i1> @mask_of(i64 %k) noinline #0 {
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  ret <8 x i1> %mask
}

define internal <8 x i32> @compress_under(<8 x i32> %data, <8 x i1> %mask) noinline #0 {
  %r = call <8 x i32> @llvm.x86.avx512.mask.compress.v8i32(<8 x i32> %data, <8 x i32> zeroinitializer, <8 x i1> %mask)
  ret <8 x i32> %r
}

define void @mask_passed(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i32>, ptr %a, align 1
  %mask = call <8 x i1> @mask_of(i64 %k)
  %r = call <8 x i32> @compress_under(<8 x i32> %data, <8 x i1> %mask)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @mask_loaded(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i32>, ptr %a, align 1
  %slot = alloca i8, align 1
  %bits = trunc i64 %k to i8
  store volatile i8 %bits, ptr %slot, align 1
  %mask = load <8 x i1>, ptr %slot, align 1
  %r = call <8 x i32> @llvm.x86.avx512.mask.compress.v8i32(<8 x i32> %data, <8 x i32> zeroinitializer, <8 x i1> %mask)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

; A mask from lanes inserted at a variable index: lane 0 of the bits, put back.

define void @mask_inserted(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <8 x i32>, ptr %a, align 1
  %bits = trunc i64 %k to i8
  %whole = bitcast i8 %bits to <8 x i1>
  %high = lshr i64 %k, 61
  %index = trunc i64 %high to i32
  %bit = extractelement <8 x i1> %whole, i32 %index
  %mask = insertelement <8 x i1> %whole, i1 %bit, i32 %index
  %r = call <8 x i32> @llvm.x86.avx512.mask.compress.v8i32(<8 x i32> %data, <8 x i32> zeroinitializer, <8 x i1> %mask)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

; One mask for lanes of 64 and of 32 bits, through a block argument: both
; outputs are packed by the same bits.

define void @two_widths(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
entry:
  %bits = trunc i64 %k to i8
  %first = bitcast i8 %bits to <8 x i1>
  %upper = icmp slt i64 %k, 0
  br i1 %upper, label %invert, label %join
invert:
  %other = xor i8 %bits, -1
  %inverted = bitcast i8 %other to <8 x i1>
  %again = xor <8 x i1> %inverted, splat (i1 true)
  br label %join
join:
  %mask = phi <8 x i1> [ %first, %entry ], [ %again, %invert ]
  %qwords = load <8 x double>, ptr %a, align 1
  %next = getelementptr i8, ptr %a, i64 64
  %dwords = load <8 x float>, ptr %next, align 1
  %q = call <8 x double> @llvm.x86.avx512.mask.compress.v8f64(<8 x double> %qwords, <8 x double> zeroinitializer, <8 x i1> %mask)
  %d = call <8 x float> @llvm.x86.avx512.mask.compress.v8f32(<8 x float> %dwords, <8 x float> zeroinitializer, <8 x i1> %mask)
  store <8 x double> %q, ptr %out, align 1
  %second = getelementptr i8, ptr %out, i64 64
  store <8 x float> %d, ptr %second, align 1
  ret void
}

; fbgemm's compressed_indices_remap: qwords index a table of dwords, the
; loaded dwords, extended, are the data of the 512-bit compress. `pass` is the
; table, and the low bits of `a`'s qwords are indices; the stack slot keeps
; their range from narrowing them to dwords.

define void @remap(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %raw = call <8 x i64> @llvm.masked.load.v8i64.p0(ptr align 1 %a, <8 x i1> %mask, <8 x i64> zeroinitializer)
  %slot = alloca <8 x i64>, align 64
  %low = and <8 x i64> %raw, splat (i64 15)
  store volatile <8 x i64> %low, ptr %slot, align 64
  %index = load volatile <8 x i64>, ptr %slot, align 64
  %dwords = call <8 x i32> @llvm.x86.avx512.mask.gather.qpi.512(<8 x i32> zeroinitializer, ptr %pass, <8 x i64> %index, <8 x i1> %mask, i32 4)
  %wide = sext <8 x i32> %dwords to <8 x i64>
  %kept = select <8 x i1> %mask, <8 x i64> %wide, <8 x i64> splat (i64 -1)
  %found = icmp sgt <8 x i64> %kept, splat (i64 -1)
  %lanes = bitcast <8 x i64> %kept to <8 x double>
  %packed = call <8 x double> @llvm.x86.avx512.mask.compress.v8f64(<8 x double> %lanes, <8 x double> zeroinitializer, <8 x i1> %found)
  store <8 x double> %packed, ptr %out, align 1
  ret void
}

; The floating-point form of that gather, its pass-through kept. A compress
; under a mask of every lane changes nothing but needs a ZMM register.
define void @gather_qps(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %raw = load <8 x i64>, ptr %a, align 1
  %slot = alloca <8 x i64>, align 64
  %low = and <8 x i64> %raw, splat (i64 15)
  store volatile <8 x i64> %low, ptr %slot, align 64
  %kept = load volatile <8 x i64>, ptr %slot, align 64
  %index = call <8 x i64> @llvm.x86.avx512.mask.compress.v8i64(<8 x i64> %kept, <8 x i64> zeroinitializer, <8 x i1> splat (i1 true))
  %through = load <8 x float>, ptr %a, align 1
  %r = call <8 x float> @llvm.x86.avx512.mask.gather.qps.512(<8 x float> %through, ptr %pass, <8 x i64> %index, <8 x i1> %mask, i32 4)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

; The same in a graph that does without ZMM registers: two gathers.
define void @gather_halves(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %bits = trunc i64 %k to i8
  %mask = bitcast i8 %bits to <8 x i1>
  %slot = alloca <4 x i64>, align 32
  %low.raw = load <4 x i64>, ptr %a, align 1
  %upper = getelementptr i8, ptr %a, i64 32
  %high.raw = load <4 x i64>, ptr %upper, align 1
  %low.index = and <4 x i64> %low.raw, splat (i64 15)
  %high.index = and <4 x i64> %high.raw, splat (i64 15)
  store volatile <4 x i64> %low.index, ptr %slot, align 32
  %low = load volatile <4 x i64>, ptr %slot, align 32
  store volatile <4 x i64> %high.index, ptr %slot, align 32
  %high = load volatile <4 x i64>, ptr %slot, align 32
  %index = shufflevector <4 x i64> %low, <4 x i64> %high, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %through = load <8 x float>, ptr %a, align 1
  %r = call <8 x float> @llvm.x86.avx512.mask.gather.qps.512(<8 x float> %through, ptr %pass, <8 x i64> %index, <8 x i1> %mask, i32 4)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

declare <16 x float> @llvm.masked.expandload.v16f32(ptr, <16 x i1>, <16 x float>)
declare <16 x float> @llvm.x86.avx512.mask.compress.v16f32(<16 x float>, <16 x float>, <16 x i1>)
declare <16 x float> @llvm.x86.avx512.mask.expand.v16f32(<16 x float>, <16 x float>, <16 x i1>)
declare <16 x i16> @llvm.masked.expandload.v16i16(ptr, <16 x i1>, <16 x i16>)
declare <16 x i16> @llvm.x86.avx512.mask.compress.v16i16(<16 x i16>, <16 x i16>, <16 x i1>)
declare <16 x i16> @llvm.x86.avx512.mask.expand.v16i16(<16 x i16>, <16 x i16>, <16 x i1>)
declare <16 x i32> @llvm.masked.expandload.v16i32(ptr, <16 x i1>, <16 x i32>)
declare <16 x i32> @llvm.x86.avx512.mask.compress.v16i32(<16 x i32>, <16 x i32>, <16 x i1>)
declare <16 x i32> @llvm.x86.avx512.mask.expand.v16i32(<16 x i32>, <16 x i32>, <16 x i1>)
declare <16 x i8> @llvm.masked.expandload.v16i8(ptr, <16 x i1>, <16 x i8>)
declare <16 x i8> @llvm.x86.avx512.mask.compress.v16i8(<16 x i8>, <16 x i8>, <16 x i1>)
declare <16 x i8> @llvm.x86.avx512.mask.expand.v16i8(<16 x i8>, <16 x i8>, <16 x i1>)
declare <2 x double> @llvm.masked.expandload.v2f64(ptr, <2 x i1>, <2 x double>)
declare <2 x double> @llvm.x86.avx512.mask.compress.v2f64(<2 x double>, <2 x double>, <2 x i1>)
declare <2 x double> @llvm.x86.avx512.mask.expand.v2f64(<2 x double>, <2 x double>, <2 x i1>)
declare <2 x i64> @llvm.masked.expandload.v2i64(ptr, <2 x i1>, <2 x i64>)
declare <2 x i64> @llvm.x86.avx512.mask.compress.v2i64(<2 x i64>, <2 x i64>, <2 x i1>)
declare <2 x i64> @llvm.x86.avx512.mask.expand.v2i64(<2 x i64>, <2 x i64>, <2 x i1>)
declare <32 x i16> @llvm.masked.expandload.v32i16(ptr, <32 x i1>, <32 x i16>)
declare <32 x i16> @llvm.x86.avx512.mask.compress.v32i16(<32 x i16>, <32 x i16>, <32 x i1>)
declare <32 x i16> @llvm.x86.avx512.mask.expand.v32i16(<32 x i16>, <32 x i16>, <32 x i1>)
declare <32 x i8> @llvm.masked.expandload.v32i8(ptr, <32 x i1>, <32 x i8>)
declare <32 x i8> @llvm.x86.avx512.mask.compress.v32i8(<32 x i8>, <32 x i8>, <32 x i1>)
declare <32 x i8> @llvm.x86.avx512.mask.expand.v32i8(<32 x i8>, <32 x i8>, <32 x i1>)
declare <4 x double> @llvm.masked.expandload.v4f64(ptr, <4 x i1>, <4 x double>)
declare <4 x double> @llvm.x86.avx512.mask.compress.v4f64(<4 x double>, <4 x double>, <4 x i1>)
declare <4 x double> @llvm.x86.avx512.mask.expand.v4f64(<4 x double>, <4 x double>, <4 x i1>)
declare <4 x float> @llvm.masked.expandload.v4f32(ptr, <4 x i1>, <4 x float>)
declare <4 x float> @llvm.x86.avx512.mask.compress.v4f32(<4 x float>, <4 x float>, <4 x i1>)
declare <4 x float> @llvm.x86.avx512.mask.expand.v4f32(<4 x float>, <4 x float>, <4 x i1>)
declare <4 x i32> @llvm.masked.expandload.v4i32(ptr, <4 x i1>, <4 x i32>)
declare <4 x i32> @llvm.x86.avx512.mask.compress.v4i32(<4 x i32>, <4 x i32>, <4 x i1>)
declare <4 x i32> @llvm.x86.avx512.mask.expand.v4i32(<4 x i32>, <4 x i32>, <4 x i1>)
declare <4 x i64> @llvm.masked.expandload.v4i64(ptr, <4 x i1>, <4 x i64>)
declare <4 x i64> @llvm.x86.avx512.mask.compress.v4i64(<4 x i64>, <4 x i64>, <4 x i1>)
declare <4 x i64> @llvm.x86.avx512.mask.expand.v4i64(<4 x i64>, <4 x i64>, <4 x i1>)
declare <64 x i8> @llvm.masked.expandload.v64i8(ptr, <64 x i1>, <64 x i8>)
declare <64 x i8> @llvm.x86.avx512.mask.compress.v64i8(<64 x i8>, <64 x i8>, <64 x i1>)
declare <64 x i8> @llvm.x86.avx512.mask.expand.v64i8(<64 x i8>, <64 x i8>, <64 x i1>)
declare <8 x double> @llvm.masked.expandload.v8f64(ptr, <8 x i1>, <8 x double>)
declare <8 x double> @llvm.x86.avx512.mask.compress.v8f64(<8 x double>, <8 x double>, <8 x i1>)
declare <8 x double> @llvm.x86.avx512.mask.expand.v8f64(<8 x double>, <8 x double>, <8 x i1>)
declare <8 x float> @llvm.masked.expandload.v8f32(ptr, <8 x i1>, <8 x float>)
declare <8 x float> @llvm.x86.avx512.mask.compress.v8f32(<8 x float>, <8 x float>, <8 x i1>)
declare <8 x float> @llvm.x86.avx512.mask.expand.v8f32(<8 x float>, <8 x float>, <8 x i1>)
declare <8 x float> @llvm.x86.avx512.mask.gather.qps.512(<8 x float>, ptr, <8 x i64>, <8 x i1>, i32)
declare <8 x i16> @llvm.masked.expandload.v8i16(ptr, <8 x i1>, <8 x i16>)
declare <8 x i16> @llvm.x86.avx512.mask.compress.v8i16(<8 x i16>, <8 x i16>, <8 x i1>)
declare <8 x i16> @llvm.x86.avx512.mask.expand.v8i16(<8 x i16>, <8 x i16>, <8 x i1>)
declare <8 x i32> @llvm.masked.expandload.v8i32(ptr, <8 x i1>, <8 x i32>)
declare <8 x i32> @llvm.x86.avx512.mask.compress.v8i32(<8 x i32>, <8 x i32>, <8 x i1>)
declare <8 x i32> @llvm.x86.avx512.mask.expand.v8i32(<8 x i32>, <8 x i32>, <8 x i1>)
declare <8 x i32> @llvm.x86.avx512.mask.gather.qpi.512(<8 x i32>, ptr, <8 x i64>, <8 x i1>, i32)
declare <8 x i64> @llvm.masked.expandload.v8i64(ptr, <8 x i1>, <8 x i64>)
declare <8 x i64> @llvm.masked.load.v8i64.p0(ptr, <8 x i1>, <8 x i64>)
declare <8 x i64> @llvm.x86.avx512.mask.compress.v8i64(<8 x i64>, <8 x i64>, <8 x i1>)
declare <8 x i64> @llvm.x86.avx512.mask.expand.v8i64(<8 x i64>, <8 x i64>, <8 x i1>)
declare void @llvm.masked.compressstore.v16f32(<16 x float>, ptr, <16 x i1>)
declare void @llvm.masked.compressstore.v16i16(<16 x i16>, ptr, <16 x i1>)
declare void @llvm.masked.compressstore.v16i32(<16 x i32>, ptr, <16 x i1>)
declare void @llvm.masked.compressstore.v16i8(<16 x i8>, ptr, <16 x i1>)
declare void @llvm.masked.compressstore.v2f64(<2 x double>, ptr, <2 x i1>)
declare void @llvm.masked.compressstore.v2i64(<2 x i64>, ptr, <2 x i1>)
declare void @llvm.masked.compressstore.v32i16(<32 x i16>, ptr, <32 x i1>)
declare void @llvm.masked.compressstore.v32i8(<32 x i8>, ptr, <32 x i1>)
declare void @llvm.masked.compressstore.v4f32(<4 x float>, ptr, <4 x i1>)
declare void @llvm.masked.compressstore.v4f64(<4 x double>, ptr, <4 x i1>)
declare void @llvm.masked.compressstore.v4i32(<4 x i32>, ptr, <4 x i1>)
declare void @llvm.masked.compressstore.v4i64(<4 x i64>, ptr, <4 x i1>)
declare void @llvm.masked.compressstore.v64i8(<64 x i8>, ptr, <64 x i1>)
declare void @llvm.masked.compressstore.v8f32(<8 x float>, ptr, <8 x i1>)
declare void @llvm.masked.compressstore.v8f64(<8 x double>, ptr, <8 x i1>)
declare void @llvm.masked.compressstore.v8i16(<8 x i16>, ptr, <8 x i1>)
declare void @llvm.masked.compressstore.v8i32(<8 x i32>, ptr, <8 x i1>)
declare void @llvm.masked.compressstore.v8i64(<8 x i64>, ptr, <8 x i1>)

attributes #0 = { nounwind "min-legal-vector-width"="512" "target-cpu"="haswell" "target-features"="+avx512bw,+avx512dq,+avx512f,+avx512vbmi2,+avx512vl" }
