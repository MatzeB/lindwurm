; A 128-bit lane of a YMM vector, as libaegis's aegis128x2 for AVX2 takes the
; high half of its state: the bitcast to <2 x i128> is no YMM operation
; (i128_lane_avx2_asm.mi).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @high_half(ptr %out, <4 x i64> %a, <4 x i64> %b) #0 {
  %x = xor <4 x i64> %a, %b
  %w = bitcast <4 x i64> %x to <2 x i128>
  %h = extractelement <2 x i128> %w, i64 1
  %v = bitcast i128 %h to <2 x i64>
  %y = shufflevector <2 x i64> %v, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 poison, i32 poison>
  %z = shufflevector <4 x i64> %y, <4 x i64> <i64 poison, i64 poison, i64 0, i64 0>, <4 x i32> <i32 0, i32 1, i32 6, i32 7>
  store <4 x i64> %z, ptr %out, align 16
  ret void
}

attributes #0 = { "target-cpu"="haswell" "target-features"="+avx,+avx2,+sse4.2" }
