; Division of dword lanes of 512-bit vectors by constants and a lane
; reversal, as folly's literal_tput_div_u32 benchmark has them: on Zen 4,
; ZMM registers, the multiply-high halves put together by one `vpermt2d`
; (ZMM registers have no `vpblendw`), the saturating increment as
; `vpminud` and an add (a ZMM compare makes a mask register), and the
; reversal one `vpermd`.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @kernel(ptr %in, ptr %out) #0 {
  %v = load <16 x i32>, ptr %in, align 4
  %r = shufflevector <16 x i32> %v, <16 x i32> poison, <16 x i32> <i32 15, i32 14, i32 13, i32 12, i32 11, i32 10, i32 9, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  %q = udiv <16 x i32> %r, splat (i32 7)
  %s = sdiv <16 x i32> %r, splat (i32 -10)
  %m = urem <16 x i32> %r, splat (i32 3)
  %u = udiv <16 x i32> %r, splat (i32 4294967295)
  %w = udiv <16 x i32> %r, splat (i32 641)
  %x = add <16 x i32> %q, %s
  %y = add <16 x i32> %x, %m
  %z = add <16 x i32> %y, %u
  %t = add <16 x i32> %z, %w
  store <16 x i32> %t, ptr %out, align 4
  ret void
}

attributes #0 = { nounwind "target-cpu"="znver4" }
