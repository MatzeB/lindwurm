; Chains of byte moves and byte masks on 128-bit vectors, which selection
; turns into one vpshufb with SSSE3 (x86/isel/byte_shuffles.py), and chains
; it leaves alone: one operation, a nibble shift, no SSSE3.
; byte_shuffles_check.ll runs them (cg.byte_shuffles.t).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @aes_index(ptr %out, ptr %in) #0 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = lshr <4 x i32> %v0, splat (i32 16)
  %v2 = and <4 x i32> %v1, splat (i32 255)
  %v3 = shufflevector <4 x i32> %v2, <4 x i32> poison, <4 x i32> <i32 2, i32 3, i32 0, i32 1>
  store <4 x i32> %v3, ptr %out, align 16
  ret void
}

define void @top_byte_rotated(ptr %out, ptr %in) #0 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = lshr <4 x i32> %v0, splat (i32 24)
  %v2 = shufflevector <4 x i32> %v1, <4 x i32> poison, <4 x i32> <i32 3, i32 0, i32 1, i32 2>
  store <4 x i32> %v2, ptr %out, align 16
  ret void
}

define void @low_byte_rotated(ptr %out, ptr %in) #0 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = and <4 x i32> %v0, splat (i32 255)
  %v2 = shufflevector <4 x i32> %v1, <4 x i32> poison, <4 x i32> <i32 1, i32 2, i32 3, i32 0>
  store <4 x i32> %v2, ptr %out, align 16
  ret void
}

define void @second_byte(ptr %out, ptr %in) #0 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = lshr <4 x i32> %v0, splat (i32 8)
  %v2 = and <4 x i32> %v1, splat (i32 255)
  store <4 x i32> %v2, ptr %out, align 16
  ret void
}

define void @shifted_up(ptr %out, ptr %in) #0 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = shl <4 x i32> %v0, splat (i32 8)
  %v2 = shufflevector <4 x i32> %v1, <4 x i32> poison, <4 x i32> <i32 1, i32 0, i32 3, i32 2>
  store <4 x i32> %v2, ptr %out, align 16
  ret void
}

define void @rotated_first(ptr %out, ptr %in) #0 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = shufflevector <4 x i32> %v0, <4 x i32> poison, <4 x i32> <i32 1, i32 2, i32 3, i32 0>
  %v2 = lshr <4 x i32> %v1, splat (i32 16)
  %v3 = and <4 x i32> %v2, splat (i32 255)
  store <4 x i32> %v3, ptr %out, align 16
  ret void
}

define void @word_high_reversed(ptr %out, ptr %in) #0 {
  %v0 = load <8 x i16>, ptr %in, align 16
  %v1 = lshr <8 x i16> %v0, splat (i16 8)
  %v2 = shufflevector <8 x i16> %v1, <8 x i16> poison, <8 x i32> <i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  store <8 x i16> %v2, ptr %out, align 16
  ret void
}

define void @qword_mixed(ptr %out, ptr %in) #0 {
  %v0 = load <2 x i64>, ptr %in, align 16
  %v1 = lshr <2 x i64> %v0, <i64 40, i64 8>
  %v2 = and <2 x i64> %v1, <i64 16711935, i64 -1>
  store <2 x i64> %v2, ptr %out, align 16
  ret void
}

define void @zero_lanes(ptr %out, ptr %in) #0 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = lshr <4 x i32> %v0, splat (i32 8)
  %v2 = shufflevector <4 x i32> %v1, <4 x i32> zeroinitializer, <4 x i32> <i32 0, i32 4, i32 2, i32 4>
  store <4 x i32> %v2, ptr %out, align 16
  ret void
}

define void @byte_mask_mixed(ptr %out, ptr %in) #0 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = and <4 x i32> %v0, <i32 4278255360, i32 0, i32 -1, i32 255>
  %v2 = shufflevector <4 x i32> %v1, <4 x i32> poison, <4 x i32> <i32 3, i32 2, i32 1, i32 0>
  store <4 x i32> %v2, ptr %out, align 16
  ret void
}

define void @one_shift(ptr %out, ptr %in) #0 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = lshr <4 x i32> %v0, splat (i32 8)
  store <4 x i32> %v1, ptr %out, align 16
  ret void
}

define void @nibble(ptr %out, ptr %in) #0 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = lshr <4 x i32> %v0, splat (i32 4)
  %v2 = and <4 x i32> %v1, splat (i32 15)
  store <4 x i32> %v2, ptr %out, align 16
  ret void
}

define void @aes_index_sse2(ptr %out, ptr %in) #1 {
  %v0 = load <4 x i32>, ptr %in, align 16
  %v1 = lshr <4 x i32> %v0, splat (i32 16)
  %v2 = and <4 x i32> %v1, splat (i32 255)
  %v3 = shufflevector <4 x i32> %v2, <4 x i32> poison, <4 x i32> <i32 2, i32 3, i32 0, i32 1>
  store <4 x i32> %v3, ptr %out, align 16
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
attributes #1 = { nounwind }
