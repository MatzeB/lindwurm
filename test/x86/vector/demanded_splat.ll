target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; The mask observes only the low 24 bits, where 16777215 and -1 agree.
; The wrap flags spoke about the entire sum and must go.
define void @demanded_add_zmm(ptr %a, ptr %b, ptr %out) #0 {
  %raw = load <16 x i32>, ptr %a, align 1
  %in = and <16 x i32> %raw, splat (i32 65535)
  %sum = add nuw nsw <16 x i32> %in, splat (i32 16777215)
  %bits = load <16 x i32>, ptr %b, align 1
  %low = and <16 x i32> %bits, splat (i32 8388607)
  %mask = or <16 x i32> %low, splat (i32 8388608)
  %result = and <16 x i32> %sum, %mask
  store <16 x i32> %result, ptr %out, align 1
  ret void
}

; Bit zero of the literal affects a carry into the shifted result even
; though the shift itself never reads bit zero of the sum.
define void @keep_carry_ymm(ptr %a, ptr %out) #1 {
  %in = load <8 x i32>, ptr %a, align 1
  %sum = add <8 x i32> %in, splat (i32 16777214)
  %shifted = lshr <8 x i32> %sum, splat (i32 1)
  %result = and <8 x i32> %shifted, splat (i32 8388607)
  store <8 x i32> %result, ptr %out, align 1
  ret void
}

; The second reader cannot narrow the demand from the first.
define void @keep_full_xmm(ptr %a, ptr %out, ptr %second) #1 {
  %in = load <4 x i32>, ptr %a, align 1
  %sum = add <4 x i32> %in, splat (i32 16777215)
  store <4 x i32> %sum, ptr %out, align 1
  %result = and <4 x i32> %sum, splat (i32 16777215)
  store <4 x i32> %result, ptr %second, align 1
  ret void
}

; The AND is an identity for all bits read by the truncation.
define void @demanded_and_xmm(ptr %a, ptr %out) #1 {
  %in = load <4 x i32>, ptr %a, align 1
  %masked = and <4 x i32> %in, splat (i32 65535)
  %result = trunc <4 x i32> %masked to <4 x i16>
  store <4 x i16> %result, ptr %out, align 1
  ret void
}

attributes #0 = { "target-cpu"="skylake-avx512" "min-legal-vector-width"="512" }
attributes #1 = { "target-cpu"="haswell" }
