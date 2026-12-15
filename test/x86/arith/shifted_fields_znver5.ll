; Scaled fields on a CPU that tunes for fast scalar shift masks (Zen 5):
; with the mask between the shifts the pair still becomes one shift and the
; scaled mask, as llc -mcpu=znver5 emits it (R_SHIFT_SCALED_FIELD_MASK;
; shifted_fields.ll has the generic tuning). @leaf is jemalloc's radix tree
; leaf lookup, @narrowed the same after narrowing to 32 bits, @byte an
; interpreter's operand decoding.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define ptr @leaf(ptr %leaf, i64 %key) #0 {
  %s = lshr i64 %key, 12
  %i = and i64 %s, 262143
  %p = getelementptr inbounds nuw [16 x i8], ptr %leaf, i64 %i
  ret ptr %p
}

define i64 @narrowed(i64 %key) #0 {
  %t = trunc i64 %key to i32
  %r = lshr i32 %t, 12
  %f = and i32 %r, 262143
  %e = zext nneg i32 %f to i64
  %v = mul nuw nsw i64 %e, 16
  ret i64 %v
}

define ptr @byte(ptr %base, i32 %insn) #0 {
  %s = lshr i32 %insn, 14
  %i = and i32 %s, 255
  %z = zext i32 %i to i64
  %p = getelementptr inbounds nuw [16 x i8], ptr %base, i64 %z
  ret ptr %p
}

attributes #0 = { "target-cpu"="znver5" }
