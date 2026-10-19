; Extensions whose last piece is so short that a chunk of its source would
; take fewer than 32 bits, less than any vector register: the last lane of
; a <5 x i32> extended from <5 x i16> (lencod's intrapred_luma8x8), the
; last of a <5 x i64> from <5 x i8>, the last two of a <9 x i16> from
; <9 x i8>. A load that only the extension reads loads those lanes on its
; own, one by one, never past its end (`_chunk_by_lanes()` in
; isel/vector_legalize.py); another source extends them in the register.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @zext_5xi16(ptr %out, ptr %in) {
  %v = load <5 x i16>, ptr %in, align 2
  %z = zext <5 x i16> %v to <5 x i32>
  %s = shufflevector <5 x i32> %z, <5 x i32> poison, <8 x i32> <i32 0, i32 1, i32 1, i32 2, i32 2, i32 3, i32 3, i32 4>
  store <8 x i32> %s, ptr %out, align 4
  ret void
}

define void @zext_5xi16_avx2(ptr %out, ptr %in) #0 {
  %v = load <5 x i16>, ptr %in, align 2
  %z = zext <5 x i16> %v to <5 x i32>
  %s = shufflevector <5 x i32> %z, <5 x i32> poison, <8 x i32> <i32 0, i32 1, i32 1, i32 2, i32 2, i32 3, i32 3, i32 4>
  store <8 x i32> %s, ptr %out, align 4
  ret void
}

define void @sext_5xi8(ptr %out, ptr %in) {
  %v = load <5 x i8>, ptr %in, align 1
  %z = sext <5 x i8> %v to <5 x i64>
  store <5 x i64> %z, ptr %out, align 8
  ret void
}

define void @zext_9xi8(ptr %out, ptr %in) {
  %v = load <9 x i8>, ptr %in, align 1
  %z = zext <9 x i8> %v to <9 x i16>
  store <9 x i16> %z, ptr %out, align 2
  ret void
}

; The same of computed vectors, which are in registers: each chunk the low
; lanes of a source chunk of 32 bits, extended in the register (pmovsx,
; pmovzx, punpckl; `_extend_in_register()`).
define void @sext_xor_5xi8(ptr %out, ptr %in) {
  %v = load <5 x i8>, ptr %in, align 1
  %x = xor <5 x i8> %v, splat (i8 21)
  %z = sext <5 x i8> %x to <5 x i64>
  store <5 x i64> %z, ptr %out, align 1
  ret void
}

define void @sext_xor_5xi8_sse41(ptr %out, ptr %in) #1 {
  %v = load <5 x i8>, ptr %in, align 1
  %x = xor <5 x i8> %v, splat (i8 21)
  %z = sext <5 x i8> %x to <5 x i64>
  store <5 x i64> %z, ptr %out, align 1
  ret void
}

define void @zext_xor_5xi16(ptr %out, ptr %in) {
  %v = load <5 x i16>, ptr %in, align 1
  %x = xor <5 x i16> %v, splat (i16 4660)
  %z = zext <5 x i16> %x to <5 x i32>
  store <5 x i32> %z, ptr %out, align 1
  ret void
}

define void @zext_xor_9xi8(ptr %out, ptr %in) {
  %v = load <9 x i8>, ptr %in, align 1
  %x = xor <9 x i8> %v, splat (i8 21)
  %z = zext <9 x i8> %x to <9 x i16>
  store <9 x i16> %z, ptr %out, align 1
  ret void
}

define void @sext_xor_3xi8(ptr %out, ptr %in) #1 {
  %v = load <3 x i8>, ptr %in, align 1
  %x = xor <3 x i8> %v, splat (i8 21)
  %z = sext <3 x i8> %x to <3 x i32>
  store <3 x i32> %z, ptr %out, align 1
  ret void
}

attributes #0 = { "target-cpu"="znver2" }
attributes #1 = { "target-features"="+sse4.1" }
