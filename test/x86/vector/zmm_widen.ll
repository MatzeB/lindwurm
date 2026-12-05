; Extensions of an XMM register's lanes to four or eight times their width
; in a ZMM register: on Zen 5 in two steps through a YMM register
; (`widen_through_ymm` in x86/policy.py: `vpmovzxbw` and `vpmovzxwd` for
; `vpmovzxbd`, `vpmovsxwd` and `vpmovsxdq` for `vpmovsxwq`, and after the
; `vpmovzxbw` that legalization puts in front of an `<8 x i8>` extension,
; `vpmovzxwd` and `vpmovzxdq` for `vpmovzxwq`), on Zen 4 in one; an
; extension to twice the width is one instruction on both. The sources are
; sums, which keeps the extensions from reading memory.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @bytes_to_dwords(<16 x i8> %a, <16 x i8> %b, ptr %p) #0 {
  %s = add <16 x i8> %a, %b
  %r = zext <16 x i8> %s to <16 x i32>
  store <16 x i32> %r, ptr %p, align 64
  ret void
}

define void @words_to_qwords(<8 x i16> %a, <8 x i16> %b, ptr %p) #0 {
  %s = add <8 x i16> %a, %b
  %r = sext <8 x i16> %s to <8 x i64>
  store <8 x i64> %r, ptr %p, align 64
  ret void
}

define void @bytes_to_qwords(<16 x i8> %a, <16 x i8> %b, ptr %p) #0 {
  %s = add <16 x i8> %a, %b
  %l = shufflevector <16 x i8> %s, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %r = zext <8 x i8> %l to <8 x i64>
  store <8 x i64> %r, ptr %p, align 64
  ret void
}

define void @words_to_dwords(<16 x i16> %a, <16 x i16> %b, ptr %p) #0 {
  %s = add <16 x i16> %a, %b
  %r = zext <16 x i16> %s to <16 x i32>
  store <16 x i32> %r, ptr %p, align 64
  ret void
}

define void @bytes_to_dwords_zen4(<16 x i8> %a, <16 x i8> %b, ptr %p) #1 {
  %s = add <16 x i8> %a, %b
  %r = zext <16 x i8> %s to <16 x i32>
  store <16 x i32> %r, ptr %p, align 64
  ret void
}

attributes #0 = { nounwind "target-cpu"="znver5" "min-legal-vector-width"="512" }
attributes #1 = { nounwind "target-cpu"="znver4" "min-legal-vector-width"="512" }
