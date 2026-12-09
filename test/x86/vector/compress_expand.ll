; AVX-512 compress and expand under masks from integers, compares and
; constants, between registers and to and from memory, on ZMM and, with VL,
; YMM registers. Functions turn AVX-512 on per function in a Haswell
; module, as simdjson and openzl do.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @compress_b(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %through = load <64 x i8>, ptr %pass, align 1
  %mask = bitcast i64 %k to <64 x i1>
  %r = call <64 x i8> @llvm.x86.avx512.mask.compress.v64i8(<64 x i8> %data, <64 x i8> %through, <64 x i1> %mask)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_b_zero(ptr %out, ptr %a, i64 %k) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %mask = bitcast i64 %k to <64 x i1>
  %r = call <64 x i8> @llvm.x86.avx512.mask.compress.v64i8(<64 x i8> %data, <64 x i8> zeroinitializer, <64 x i1> %mask)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

; The mask of a compare: active lanes are those below the pass-through's.
define void @compress_b_below(ptr %out, ptr %a, ptr %pass) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %through = load <64 x i8>, ptr %pass, align 1
  %mask = icmp ult <64 x i8> %data, %through
  %r = call <64 x i8> @llvm.x86.avx512.mask.compress.v64i8(<64 x i8> %data, <64 x i8> %through, <64 x i1> %mask)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @compress_b_none(ptr %out, ptr %a, ptr %pass) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %through = load <64 x i8>, ptr %pass, align 1
  %r = call <64 x i8> @llvm.x86.avx512.mask.compress.v64i8(<64 x i8> %data, <64 x i8> %through, <64 x i1> zeroinitializer)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @expand_b(ptr %out, ptr %a, ptr %pass, i64 %k) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %through = load <64 x i8>, ptr %pass, align 1
  %mask = bitcast i64 %k to <64 x i1>
  %r = call <64 x i8> @llvm.x86.avx512.mask.expand.v64i8(<64 x i8> %data, <64 x i8> %through, <64 x i1> %mask)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @expandload_b(ptr %out, ptr %src, i64 %k) #0 {
  %mask = bitcast i64 %k to <64 x i1>
  %r = call <64 x i8> @llvm.masked.expandload.v64i8(ptr %src, <64 x i1> %mask, <64 x i8> zeroinitializer)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @compressstore_b(ptr %dst, ptr %a, i64 %k) #0 {
  %data = load <64 x i8>, ptr %a, align 1
  %mask = bitcast i64 %k to <64 x i1>
  call void @llvm.masked.compressstore.v64i8(<64 x i8> %data, ptr %dst, <64 x i1> %mask)
  ret void
}

; Word lanes in a YMM register, with VL.
define void @expand_w(ptr %out, ptr %a, ptr %pass, i16 %k) #0 {
  %data = load <16 x i16>, ptr %a, align 1
  %through = load <16 x i16>, ptr %pass, align 1
  %mask = bitcast i16 %k to <16 x i1>
  %r = call <16 x i16> @llvm.x86.avx512.mask.expand.v16i16(<16 x i16> %data, <16 x i16> %through, <16 x i1> %mask)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @expandload_q(ptr %out, ptr %src, i8 %k) #0 {
  %mask = bitcast i8 %k to <8 x i1>
  %r = call <8 x i64> @llvm.masked.expandload.v8i64(ptr %src, <8 x i1> %mask, <8 x i64> zeroinitializer)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @compressstore_ps(ptr %dst, ptr %a, i16 %k) #0 {
  %data = load <16 x float>, ptr %a, align 1
  %mask = bitcast i16 %k to <16 x i1>
  call void @llvm.masked.compressstore.v16f32(<16 x float> %data, ptr %dst, <16 x i1> %mask)
  ret void
}

; A masked load under an integer's bits: `kmovq` and one masked move.
define void @masked_load_b(ptr %out, ptr %src, i64 %k) #0 {
  %mask = bitcast i64 %k to <64 x i1>
  %r = call <64 x i8> @llvm.masked.load.v64i8.p0(ptr %src, i32 1, <64 x i1> %mask, <64 x i8> zeroinitializer)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

; A mask of an integer's bits whose lanes are only extracted stays a bit
; test of the integer.
define i32 @mask_bit_lane(i64 %k) #0 {
  %mask = bitcast i64 %k to <64 x i1>
  %lane = extractelement <64 x i1> %mask, i64 37
  %r = zext i1 %lane to i32
  ret i32 %r
}

declare <64 x i8> @llvm.x86.avx512.mask.compress.v64i8(<64 x i8>, <64 x i8>, <64 x i1>)
declare <64 x i8> @llvm.x86.avx512.mask.expand.v64i8(<64 x i8>, <64 x i8>, <64 x i1>)
declare <16 x i16> @llvm.x86.avx512.mask.expand.v16i16(<16 x i16>, <16 x i16>, <16 x i1>)
declare <64 x i8> @llvm.masked.expandload.v64i8(ptr, <64 x i1>, <64 x i8>)
declare <8 x i64> @llvm.masked.expandload.v8i64(ptr, <8 x i1>, <8 x i64>)
declare void @llvm.masked.compressstore.v64i8(<64 x i8>, ptr, <64 x i1>)
declare void @llvm.masked.compressstore.v16f32(<16 x float>, ptr, <16 x i1>)
declare <64 x i8> @llvm.masked.load.v64i8.p0(ptr, i32, <64 x i1>, <64 x i8>)

attributes #0 = { nounwind "min-legal-vector-width"="512" "target-cpu"="haswell" "target-features"="+avx,+avx2,+avx512bw,+avx512dq,+avx512f,+avx512vbmi2,+avx512vl,+bmi,+bmi2,+evex512" }
