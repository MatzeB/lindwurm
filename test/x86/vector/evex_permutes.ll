; The AVX-512 target intrinsics that permute lanes of two vectors (VPERMT2*,
; VPERMI2*) and of one, those of BF16, and VCOMPRESS and VEXPAND with masks
; that do not come from memory. evex_permutes_check.ll runs these.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Lanes of two vectors, 128 bits: of every type.
define <16 x i8> @two_i8_128(<16 x i8> %a, <16 x i8> %b, <16 x i8> %c) #0 {
  %r = call <16 x i8> @llvm.x86.avx512.vpermi2var.qi.128(<16 x i8> %a, <16 x i8> %b, <16 x i8> %c)
  ret <16 x i8> %r
}

define <8 x i16> @two_i16_128(<8 x i16> %a, <8 x i16> %b, <8 x i16> %c) #0 {
  %r = call <8 x i16> @llvm.x86.avx512.vpermi2var.hi.128(<8 x i16> %a, <8 x i16> %b, <8 x i16> %c)
  ret <8 x i16> %r
}

define <4 x i32> @two_i32_128(<4 x i32> %a, <4 x i32> %b, <4 x i32> %c) #0 {
  %r = call <4 x i32> @llvm.x86.avx512.vpermi2var.d.128(<4 x i32> %a, <4 x i32> %b, <4 x i32> %c)
  ret <4 x i32> %r
}

define <2 x i64> @two_i64_128(<2 x i64> %a, <2 x i64> %b, <2 x i64> %c) #0 {
  %r = call <2 x i64> @llvm.x86.avx512.vpermi2var.q.128(<2 x i64> %a, <2 x i64> %b, <2 x i64> %c)
  ret <2 x i64> %r
}

define <4 x float> @two_float_128(<4 x float> %a, <4 x i32> %b, <4 x float> %c) #0 {
  %r = call <4 x float> @llvm.x86.avx512.vpermi2var.ps.128(<4 x float> %a, <4 x i32> %b, <4 x float> %c)
  ret <4 x float> %r
}

define <2 x double> @two_double_128(<2 x double> %a, <2 x i64> %b, <2 x double> %c) #0 {
  %r = call <2 x double> @llvm.x86.avx512.vpermi2var.pd.128(<2 x double> %a, <2 x i64> %b, <2 x double> %c)
  ret <2 x double> %r
}

; Lanes of two vectors, 256 bits: of every type.
define <32 x i8> @two_i8_256(<32 x i8> %a, <32 x i8> %b, <32 x i8> %c) #0 {
  %r = call <32 x i8> @llvm.x86.avx512.vpermi2var.qi.256(<32 x i8> %a, <32 x i8> %b, <32 x i8> %c)
  ret <32 x i8> %r
}

define <16 x i16> @two_i16_256(<16 x i16> %a, <16 x i16> %b, <16 x i16> %c) #0 {
  %r = call <16 x i16> @llvm.x86.avx512.vpermi2var.hi.256(<16 x i16> %a, <16 x i16> %b, <16 x i16> %c)
  ret <16 x i16> %r
}

define <8 x i32> @two_i32_256(<8 x i32> %a, <8 x i32> %b, <8 x i32> %c) #0 {
  %r = call <8 x i32> @llvm.x86.avx512.vpermi2var.d.256(<8 x i32> %a, <8 x i32> %b, <8 x i32> %c)
  ret <8 x i32> %r
}

define <4 x i64> @two_i64_256(<4 x i64> %a, <4 x i64> %b, <4 x i64> %c) #0 {
  %r = call <4 x i64> @llvm.x86.avx512.vpermi2var.q.256(<4 x i64> %a, <4 x i64> %b, <4 x i64> %c)
  ret <4 x i64> %r
}

define <8 x float> @two_float_256(<8 x float> %a, <8 x i32> %b, <8 x float> %c) #0 {
  %r = call <8 x float> @llvm.x86.avx512.vpermi2var.ps.256(<8 x float> %a, <8 x i32> %b, <8 x float> %c)
  ret <8 x float> %r
}

define <4 x double> @two_double_256(<4 x double> %a, <4 x i64> %b, <4 x double> %c) #0 {
  %r = call <4 x double> @llvm.x86.avx512.vpermi2var.pd.256(<4 x double> %a, <4 x i64> %b, <4 x double> %c)
  ret <4 x double> %r
}

; Lanes of two vectors, 512 bits: of every type.
define <64 x i8> @two_i8_512(<64 x i8> %a, <64 x i8> %b, <64 x i8> %c) #0 {
  %r = call <64 x i8> @llvm.x86.avx512.vpermi2var.qi.512(<64 x i8> %a, <64 x i8> %b, <64 x i8> %c)
  ret <64 x i8> %r
}

define <32 x i16> @two_i16_512(<32 x i16> %a, <32 x i16> %b, <32 x i16> %c) #0 {
  %r = call <32 x i16> @llvm.x86.avx512.vpermi2var.hi.512(<32 x i16> %a, <32 x i16> %b, <32 x i16> %c)
  ret <32 x i16> %r
}

define <16 x i32> @two_i32_512(<16 x i32> %a, <16 x i32> %b, <16 x i32> %c) #0 {
  %r = call <16 x i32> @llvm.x86.avx512.vpermi2var.d.512(<16 x i32> %a, <16 x i32> %b, <16 x i32> %c)
  ret <16 x i32> %r
}

define <8 x i64> @two_i64_512(<8 x i64> %a, <8 x i64> %b, <8 x i64> %c) #0 {
  %r = call <8 x i64> @llvm.x86.avx512.vpermi2var.q.512(<8 x i64> %a, <8 x i64> %b, <8 x i64> %c)
  ret <8 x i64> %r
}

define <16 x float> @two_float_512(<16 x float> %a, <16 x i32> %b, <16 x float> %c) #0 {
  %r = call <16 x float> @llvm.x86.avx512.vpermi2var.ps.512(<16 x float> %a, <16 x i32> %b, <16 x float> %c)
  ret <16 x float> %r
}

define <8 x double> @two_double_512(<8 x double> %a, <8 x i64> %b, <8 x double> %c) #0 {
  %r = call <8 x double> @llvm.x86.avx512.vpermi2var.pd.512(<8 x double> %a, <8 x i64> %b, <8 x double> %c)
  ret <8 x double> %r
}

; The second table from memory; the first table used again, so that the
; indices are overwritten; merged into the first table by a mask.
define <16 x i32> @two_i32_512_load(<16 x i32> %a, <16 x i32> %b, ptr %p) #0 {
  %c = load <16 x i32>, ptr %p, align 1
  %r = call <16 x i32> @llvm.x86.avx512.vpermi2var.d.512(<16 x i32> %a, <16 x i32> %b, <16 x i32> %c)
  ret <16 x i32> %r
}

define <16 x i16> @two_i16_256_load(<16 x i16> %a, <16 x i16> %b, ptr %p) #0 {
  %c = load <16 x i16>, ptr %p, align 1
  %r = call <16 x i16> @llvm.x86.avx512.vpermi2var.hi.256(<16 x i16> %a, <16 x i16> %b, <16 x i16> %c)
  ret <16 x i16> %r
}

define <16 x i32> @two_i32_512_first_live(<16 x i32> %a, <16 x i32> %b, <16 x i32> %c) #0 {
  %r = call <16 x i32> @llvm.x86.avx512.vpermi2var.d.512(<16 x i32> %a, <16 x i32> %b, <16 x i32> %c)
  %s = add <16 x i32> %r, %a
  ret <16 x i32> %s
}

define <4 x double> @two_double_256_first_live(<4 x double> %a, <4 x i64> %b, <4 x double> %c) #0 {
  %r = call <4 x double> @llvm.x86.avx512.vpermi2var.pd.256(<4 x double> %a, <4 x i64> %b, <4 x double> %c)
  %s = fadd <4 x double> %r, %a
  ret <4 x double> %s
}

define <64 x i8> @two_i8_512_first_live_load(<64 x i8> %a, <64 x i8> %b, ptr %p) #0 {
  %c = load <64 x i8>, ptr %p, align 1
  %r = call <64 x i8> @llvm.x86.avx512.vpermi2var.qi.512(<64 x i8> %a, <64 x i8> %b, <64 x i8> %c)
  %s = add <64 x i8> %r, %a
  ret <64 x i8> %s
}

define <16 x float> @two_float_512_masked(<16 x float> %a, <16 x i32> %b, <16 x float> %c, i16 %k) #0 {
  %r = call <16 x float> @llvm.x86.avx512.vpermi2var.ps.512(<16 x float> %a, <16 x i32> %b, <16 x float> %c)
  %m = bitcast i16 %k to <16 x i1>
  %s = select <16 x i1> %m, <16 x float> %r, <16 x float> %a
  ret <16 x float> %s
}

; Lanes of one vector.
define <16 x i8> @permute_i8_128(<16 x i8> %a, <16 x i8> %b) #0 {
  %r = call <16 x i8> @llvm.x86.avx512.permvar.qi.128(<16 x i8> %a, <16 x i8> %b)
  ret <16 x i8> %r
}

define <32 x i8> @permute_i8_256(<32 x i8> %a, <32 x i8> %b) #0 {
  %r = call <32 x i8> @llvm.x86.avx512.permvar.qi.256(<32 x i8> %a, <32 x i8> %b)
  ret <32 x i8> %r
}

define <8 x i16> @permute_i16_128(<8 x i16> %a, <8 x i16> %b) #0 {
  %r = call <8 x i16> @llvm.x86.avx512.permvar.hi.128(<8 x i16> %a, <8 x i16> %b)
  ret <8 x i16> %r
}

define <16 x i16> @permute_i16_256(<16 x i16> %a, <16 x i16> %b) #0 {
  %r = call <16 x i16> @llvm.x86.avx512.permvar.hi.256(<16 x i16> %a, <16 x i16> %b)
  ret <16 x i16> %r
}

define <16 x i16> @permute_load_i16_256(<16 x i16> %b, ptr %p) #0 {
  %a = load <16 x i16>, ptr %p, align 1
  %r = call <16 x i16> @llvm.x86.avx512.permvar.hi.256(<16 x i16> %a, <16 x i16> %b)
  ret <16 x i16> %r
}

define <4 x i64> @permute_i64_256(<4 x i64> %a, <4 x i64> %b) #0 {
  %r = call <4 x i64> @llvm.x86.avx512.permvar.di.256(<4 x i64> %a, <4 x i64> %b)
  ret <4 x i64> %r
}

define <4 x double> @permute_load_double_256(<4 x i64> %b, ptr %p) #0 {
  %a = load <4 x double>, ptr %p, align 1
  %r = call <4 x double> @llvm.x86.avx512.permvar.df.256(<4 x double> %a, <4 x i64> %b)
  ret <4 x double> %r
}

; `float` to `bfloat`: one vector, one in memory, two vectors, the second to
; the low half.
define <8 x bfloat> @convert_128(<4 x float> %a) #0 {
  %r = call <8 x bfloat> @llvm.x86.vcvtneps2bf16128(<4 x float> %a)
  ret <8 x bfloat> %r
}

define <8 x bfloat> @convert_256(<8 x float> %a) #0 {
  %r = call <8 x bfloat> @llvm.x86.vcvtneps2bf16256(<8 x float> %a)
  ret <8 x bfloat> %r
}

define <16 x bfloat> @convert_512(<16 x float> %a) #0 {
  %r = call <16 x bfloat> @llvm.x86.avx512bf16.cvtneps2bf16.512(<16 x float> %a)
  ret <16 x bfloat> %r
}

define <8 x bfloat> @convert_load_256(ptr %p) #0 {
  %a = load <8 x float>, ptr %p, align 1
  %r = call <8 x bfloat> @llvm.x86.vcvtneps2bf16256(<8 x float> %a)
  ret <8 x bfloat> %r
}

define <16 x bfloat> @convert_load_512(ptr %p) #0 {
  %a = load <16 x float>, ptr %p, align 1
  %r = call <16 x bfloat> @llvm.x86.avx512bf16.cvtneps2bf16.512(<16 x float> %a)
  ret <16 x bfloat> %r
}

define <8 x bfloat> @convert_old_name_256(<8 x float> %a) #0 {
  %r = call <8 x bfloat> @llvm.x86.avx512bf16.cvtneps2bf16.256(<8 x float> %a)
  ret <8 x bfloat> %r
}

; The masked form of 128 bits; with all lanes, as `_mm_cvtneps_pbh()` calls
; it.
define <8 x bfloat> @convert_masked_128(<4 x float> %a, <8 x bfloat> %b, <4 x i1> %m) #0 {
  %r = call <8 x bfloat> @llvm.x86.avx512bf16.mask.cvtneps2bf16.128(<4 x float> %a, <8 x bfloat> %b, <4 x i1> %m)
  ret <8 x bfloat> %r
}

define <8 x bfloat> @convert_zeroed_128(<4 x float> %a, i8 %k) #0 {
  %w = bitcast i8 %k to <8 x i1>
  %m = shufflevector <8 x i1> %w, <8 x i1> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = call <8 x bfloat> @llvm.x86.avx512bf16.mask.cvtneps2bf16.128(<4 x float> %a, <8 x bfloat> zeroinitializer, <4 x i1> %m)
  ret <8 x bfloat> %r
}

define <8 x bfloat> @convert_all_128(<4 x float> %a) #0 {
  %r = call <8 x bfloat> @llvm.x86.avx512bf16.mask.cvtneps2bf16.128(<4 x float> %a, <8 x bfloat> poison, <4 x i1> splat (i1 true))
  ret <8 x bfloat> %r
}

define <8 x bfloat> @convert_two_128(<4 x float> %a, <4 x float> %b) #0 {
  %r = call <8 x bfloat> @llvm.x86.avx512bf16.cvtne2ps2bf16.128(<4 x float> %a, <4 x float> %b)
  ret <8 x bfloat> %r
}

define <16 x bfloat> @convert_two_256(<8 x float> %a, <8 x float> %b) #0 {
  %r = call <16 x bfloat> @llvm.x86.avx512bf16.cvtne2ps2bf16.256(<8 x float> %a, <8 x float> %b)
  ret <16 x bfloat> %r
}

define <32 x bfloat> @convert_two_512(<16 x float> %a, <16 x float> %b) #0 {
  %r = call <32 x bfloat> @llvm.x86.avx512bf16.cvtne2ps2bf16.512(<16 x float> %a, <16 x float> %b)
  ret <32 x bfloat> %r
}

define <32 x bfloat> @convert_two_load_512(<16 x float> %a, ptr %p) #0 {
  %b = load <16 x float>, ptr %p, align 1
  %r = call <32 x bfloat> @llvm.x86.avx512bf16.cvtne2ps2bf16.512(<16 x float> %a, <16 x float> %b)
  ret <32 x bfloat> %r
}

; Sums of products of pairs of `bfloat`.
define <4 x float> @dot_128(<4 x float> %a, <8 x bfloat> %b, <8 x bfloat> %c) #0 {
  %r = call <4 x float> @llvm.x86.avx512bf16.dpbf16ps.128(<4 x float> %a, <8 x bfloat> %b, <8 x bfloat> %c)
  ret <4 x float> %r
}

define <8 x float> @dot_256(<8 x float> %a, <16 x bfloat> %b, <16 x bfloat> %c) #0 {
  %r = call <8 x float> @llvm.x86.avx512bf16.dpbf16ps.256(<8 x float> %a, <16 x bfloat> %b, <16 x bfloat> %c)
  ret <8 x float> %r
}

define <16 x float> @dot_512(<16 x float> %a, <32 x bfloat> %b, <32 x bfloat> %c) #0 {
  %r = call <16 x float> @llvm.x86.avx512bf16.dpbf16ps.512(<16 x float> %a, <32 x bfloat> %b, <32 x bfloat> %c)
  ret <16 x float> %r
}

define <16 x float> @dot_512_load(<16 x float> %a, <32 x bfloat> %b, ptr %p) #0 {
  %c = load <32 x bfloat>, ptr %p, align 1
  %r = call <16 x float> @llvm.x86.avx512bf16.dpbf16ps.512(<16 x float> %a, <32 x bfloat> %b, <32 x bfloat> %c)
  ret <16 x float> %r
}

define <8 x float> @dot_256_first_live(<8 x float> %a, <16 x bfloat> %b, <16 x bfloat> %c) #0 {
  %r = call <8 x float> @llvm.x86.avx512bf16.dpbf16ps.256(<8 x float> %a, <16 x bfloat> %b, <16 x bfloat> %c)
  %s = fadd <8 x float> %r, %a
  ret <8 x float> %s
}

; Compression and expansion under a mask argument and under a comparison.
define <8 x double> @compressv_double_512(<8 x double> %a, <8 x double> %b, <8 x i1> %m) #0 {
  %r = call <8 x double> @llvm.x86.avx512.mask.compress.v8f64(<8 x double> %a, <8 x double> %b, <8 x i1> %m)
  ret <8 x double> %r
}

define <8 x double> @compressc_double_512(<8 x double> %a, <8 x i64> %b) #0 {
  %m = icmp sgt <8 x i64> %b, zeroinitializer
  %r = call <8 x double> @llvm.x86.avx512.mask.compress.v8f64(<8 x double> %a, <8 x double> %a, <8 x i1> %m)
  ret <8 x double> %r
}

define <16 x float> @expandv_float_512(<16 x float> %a, <16 x float> %b, <16 x i1> %m) #0 {
  %r = call <16 x float> @llvm.x86.avx512.mask.expand.v16f32(<16 x float> %a, <16 x float> %b, <16 x i1> %m)
  ret <16 x float> %r
}

define <32 x i16> @compressv_i16_512(<32 x i16> %a, <32 x i16> %b, <32 x i1> %m) #0 {
  %r = call <32 x i16> @llvm.x86.avx512.mask.compress.v32i16(<32 x i16> %a, <32 x i16> %b, <32 x i1> %m)
  ret <32 x i16> %r
}

define <8 x i64> @expandc_i64_512(<8 x i64> %a, <8 x i64> %b) #0 {
  %m = icmp sgt <8 x i64> %b, zeroinitializer
  %r = call <8 x i64> @llvm.x86.avx512.mask.expand.v8i64(<8 x i64> %a, <8 x i64> %a, <8 x i1> %m)
  ret <8 x i64> %r
}

declare <16 x bfloat> @llvm.x86.avx512bf16.cvtne2ps2bf16.256(<8 x float>, <8 x float>)
declare <16 x bfloat> @llvm.x86.avx512bf16.cvtneps2bf16.512(<16 x float>)
declare <16 x float> @llvm.x86.avx512.mask.expand.v16f32(<16 x float>, <16 x float>, <16 x i1>)
declare <16 x float> @llvm.x86.avx512.vpermi2var.ps.512(<16 x float>, <16 x i32>, <16 x float>)
declare <16 x float> @llvm.x86.avx512bf16.dpbf16ps.512(<16 x float>, <32 x bfloat>, <32 x bfloat>)
declare <16 x i16> @llvm.x86.avx512.permvar.hi.256(<16 x i16>, <16 x i16>)
declare <16 x i16> @llvm.x86.avx512.vpermi2var.hi.256(<16 x i16>, <16 x i16>, <16 x i16>)
declare <16 x i32> @llvm.x86.avx512.vpermi2var.d.512(<16 x i32>, <16 x i32>, <16 x i32>)
declare <16 x i8> @llvm.x86.avx512.permvar.qi.128(<16 x i8>, <16 x i8>)
declare <16 x i8> @llvm.x86.avx512.vpermi2var.qi.128(<16 x i8>, <16 x i8>, <16 x i8>)
declare <2 x double> @llvm.x86.avx512.vpermi2var.pd.128(<2 x double>, <2 x i64>, <2 x double>)
declare <2 x i64> @llvm.x86.avx512.vpermi2var.q.128(<2 x i64>, <2 x i64>, <2 x i64>)
declare <32 x bfloat> @llvm.x86.avx512bf16.cvtne2ps2bf16.512(<16 x float>, <16 x float>)
declare <32 x i16> @llvm.x86.avx512.mask.compress.v32i16(<32 x i16>, <32 x i16>, <32 x i1>)
declare <32 x i16> @llvm.x86.avx512.vpermi2var.hi.512(<32 x i16>, <32 x i16>, <32 x i16>)
declare <32 x i8> @llvm.x86.avx512.permvar.qi.256(<32 x i8>, <32 x i8>)
declare <32 x i8> @llvm.x86.avx512.vpermi2var.qi.256(<32 x i8>, <32 x i8>, <32 x i8>)
declare <4 x double> @llvm.x86.avx512.permvar.df.256(<4 x double>, <4 x i64>)
declare <4 x double> @llvm.x86.avx512.vpermi2var.pd.256(<4 x double>, <4 x i64>, <4 x double>)
declare <4 x float> @llvm.x86.avx512.vpermi2var.ps.128(<4 x float>, <4 x i32>, <4 x float>)
declare <4 x float> @llvm.x86.avx512bf16.dpbf16ps.128(<4 x float>, <8 x bfloat>, <8 x bfloat>)
declare <4 x i32> @llvm.x86.avx512.vpermi2var.d.128(<4 x i32>, <4 x i32>, <4 x i32>)
declare <4 x i64> @llvm.x86.avx512.permvar.di.256(<4 x i64>, <4 x i64>)
declare <4 x i64> @llvm.x86.avx512.vpermi2var.q.256(<4 x i64>, <4 x i64>, <4 x i64>)
declare <64 x i8> @llvm.x86.avx512.vpermi2var.qi.512(<64 x i8>, <64 x i8>, <64 x i8>)
declare <8 x bfloat> @llvm.x86.avx512bf16.cvtne2ps2bf16.128(<4 x float>, <4 x float>)
declare <8 x bfloat> @llvm.x86.avx512bf16.cvtneps2bf16.256(<8 x float>)
declare <8 x bfloat> @llvm.x86.avx512bf16.mask.cvtneps2bf16.128(<4 x float>, <8 x bfloat>, <4 x i1>)
declare <8 x bfloat> @llvm.x86.vcvtneps2bf16128(<4 x float>)
declare <8 x bfloat> @llvm.x86.vcvtneps2bf16256(<8 x float>)
declare <8 x double> @llvm.x86.avx512.mask.compress.v8f64(<8 x double>, <8 x double>, <8 x i1>)
declare <8 x double> @llvm.x86.avx512.vpermi2var.pd.512(<8 x double>, <8 x i64>, <8 x double>)
declare <8 x float> @llvm.x86.avx512.vpermi2var.ps.256(<8 x float>, <8 x i32>, <8 x float>)
declare <8 x float> @llvm.x86.avx512bf16.dpbf16ps.256(<8 x float>, <16 x bfloat>, <16 x bfloat>)
declare <8 x i16> @llvm.x86.avx512.permvar.hi.128(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.x86.avx512.vpermi2var.hi.128(<8 x i16>, <8 x i16>, <8 x i16>)
declare <8 x i32> @llvm.x86.avx512.vpermi2var.d.256(<8 x i32>, <8 x i32>, <8 x i32>)
declare <8 x i64> @llvm.x86.avx512.mask.expand.v8i64(<8 x i64>, <8 x i64>, <8 x i1>)
declare <8 x i64> @llvm.x86.avx512.vpermi2var.q.512(<8 x i64>, <8 x i64>, <8 x i64>)

attributes #0 = { "target-cpu"="znver4" }
