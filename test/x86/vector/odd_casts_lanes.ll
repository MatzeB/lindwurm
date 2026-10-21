; Truncations and extensions of vectors of odd lane counts, whose pieces
; split with a short last one or widen, for odd_casts_check.ll to run.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @trunc_3xi32_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <3 x i32>, ptr %p, align 1
  %r = trunc <3 x i32> %x to <3 x i16>
  store <3 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_5xi32_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <5 x i32>, ptr %p, align 1
  %r = trunc <5 x i32> %x to <5 x i16>
  store <5 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_6xi32_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <6 x i32>, ptr %p, align 1
  %r = trunc <6 x i32> %x to <6 x i16>
  store <6 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi32_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <7 x i32>, ptr %p, align 1
  %r = trunc <7 x i32> %x to <7 x i16>
  store <7 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi32_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <9 x i32>, ptr %p, align 1
  %r = trunc <9 x i32> %x to <9 x i16>
  store <9 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_11xi32_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <11 x i32>, ptr %p, align 1
  %r = trunc <11 x i32> %x to <11 x i16>
  store <11 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_13xi32_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <13 x i32>, ptr %p, align 1
  %r = trunc <13 x i32> %x to <13 x i16>
  store <13 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_15xi32_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <15 x i32>, ptr %p, align 1
  %r = trunc <15 x i32> %x to <15 x i16>
  store <15 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_3xi32_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <3 x i32>, ptr %p, align 1
  %r = trunc <3 x i32> %x to <3 x i8>
  store <3 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_5xi32_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <5 x i32>, ptr %p, align 1
  %r = trunc <5 x i32> %x to <5 x i8>
  store <5 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_6xi32_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <6 x i32>, ptr %p, align 1
  %r = trunc <6 x i32> %x to <6 x i8>
  store <6 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi32_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <7 x i32>, ptr %p, align 1
  %r = trunc <7 x i32> %x to <7 x i8>
  store <7 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi32_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <9 x i32>, ptr %p, align 1
  %r = trunc <9 x i32> %x to <9 x i8>
  store <9 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_11xi32_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <11 x i32>, ptr %p, align 1
  %r = trunc <11 x i32> %x to <11 x i8>
  store <11 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_13xi32_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <13 x i32>, ptr %p, align 1
  %r = trunc <13 x i32> %x to <13 x i8>
  store <13 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_15xi32_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <15 x i32>, ptr %p, align 1
  %r = trunc <15 x i32> %x to <15 x i8>
  store <15 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_3xi16_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <3 x i16>, ptr %p, align 1
  %r = trunc <3 x i16> %x to <3 x i8>
  store <3 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_5xi16_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <5 x i16>, ptr %p, align 1
  %r = trunc <5 x i16> %x to <5 x i8>
  store <5 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_6xi16_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <6 x i16>, ptr %p, align 1
  %r = trunc <6 x i16> %x to <6 x i8>
  store <6 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi16_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <7 x i16>, ptr %p, align 1
  %r = trunc <7 x i16> %x to <7 x i8>
  store <7 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi16_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <9 x i16>, ptr %p, align 1
  %r = trunc <9 x i16> %x to <9 x i8>
  store <9 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_11xi16_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <11 x i16>, ptr %p, align 1
  %r = trunc <11 x i16> %x to <11 x i8>
  store <11 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_13xi16_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <13 x i16>, ptr %p, align 1
  %r = trunc <13 x i16> %x to <13 x i8>
  store <13 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_15xi16_i8_sse2(ptr %p, ptr %o) #0 {
  %x = load <15 x i16>, ptr %p, align 1
  %r = trunc <15 x i16> %x to <15 x i8>
  store <15 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_3xi64_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <3 x i64>, ptr %p, align 1
  %r = trunc <3 x i64> %x to <3 x i32>
  store <3 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_5xi64_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <5 x i64>, ptr %p, align 1
  %r = trunc <5 x i64> %x to <5 x i32>
  store <5 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_6xi64_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <6 x i64>, ptr %p, align 1
  %r = trunc <6 x i64> %x to <6 x i32>
  store <6 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi64_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <7 x i64>, ptr %p, align 1
  %r = trunc <7 x i64> %x to <7 x i32>
  store <7 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi64_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <9 x i64>, ptr %p, align 1
  %r = trunc <9 x i64> %x to <9 x i32>
  store <9 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_11xi64_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <11 x i64>, ptr %p, align 1
  %r = trunc <11 x i64> %x to <11 x i32>
  store <11 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_13xi64_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <13 x i64>, ptr %p, align 1
  %r = trunc <13 x i64> %x to <13 x i32>
  store <13 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_15xi64_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <15 x i64>, ptr %p, align 1
  %r = trunc <15 x i64> %x to <15 x i32>
  store <15 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_3xi64_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <3 x i64>, ptr %p, align 1
  %r = trunc <3 x i64> %x to <3 x i16>
  store <3 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_5xi64_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <5 x i64>, ptr %p, align 1
  %r = trunc <5 x i64> %x to <5 x i16>
  store <5 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_6xi64_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <6 x i64>, ptr %p, align 1
  %r = trunc <6 x i64> %x to <6 x i16>
  store <6 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi64_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <7 x i64>, ptr %p, align 1
  %r = trunc <7 x i64> %x to <7 x i16>
  store <7 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi64_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <9 x i64>, ptr %p, align 1
  %r = trunc <9 x i64> %x to <9 x i16>
  store <9 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_11xi64_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <11 x i64>, ptr %p, align 1
  %r = trunc <11 x i64> %x to <11 x i16>
  store <11 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_13xi64_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <13 x i64>, ptr %p, align 1
  %r = trunc <13 x i64> %x to <13 x i16>
  store <13 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_15xi64_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <15 x i64>, ptr %p, align 1
  %r = trunc <15 x i64> %x to <15 x i16>
  store <15 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_3xi8_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <3 x i8>, ptr %p, align 1
  %r = sext <3 x i8> %x to <3 x i32>
  store <3 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_5xi8_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <5 x i8>, ptr %p, align 1
  %r = sext <5 x i8> %x to <5 x i32>
  store <5 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_6xi8_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <6 x i8>, ptr %p, align 1
  %r = sext <6 x i8> %x to <6 x i32>
  store <6 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_7xi8_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <7 x i8>, ptr %p, align 1
  %r = sext <7 x i8> %x to <7 x i32>
  store <7 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_9xi8_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <9 x i8>, ptr %p, align 1
  %r = sext <9 x i8> %x to <9 x i32>
  store <9 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_11xi8_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <11 x i8>, ptr %p, align 1
  %r = sext <11 x i8> %x to <11 x i32>
  store <11 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_13xi8_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <13 x i8>, ptr %p, align 1
  %r = sext <13 x i8> %x to <13 x i32>
  store <13 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_15xi8_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <15 x i8>, ptr %p, align 1
  %r = sext <15 x i8> %x to <15 x i32>
  store <15 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_3xi16_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <3 x i16>, ptr %p, align 1
  %r = zext <3 x i16> %x to <3 x i32>
  store <3 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_5xi16_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <5 x i16>, ptr %p, align 1
  %r = zext <5 x i16> %x to <5 x i32>
  store <5 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_6xi16_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <6 x i16>, ptr %p, align 1
  %r = zext <6 x i16> %x to <6 x i32>
  store <6 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_7xi16_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <7 x i16>, ptr %p, align 1
  %r = zext <7 x i16> %x to <7 x i32>
  store <7 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_9xi16_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <9 x i16>, ptr %p, align 1
  %r = zext <9 x i16> %x to <9 x i32>
  store <9 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_11xi16_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <11 x i16>, ptr %p, align 1
  %r = zext <11 x i16> %x to <11 x i32>
  store <11 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_13xi16_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <13 x i16>, ptr %p, align 1
  %r = zext <13 x i16> %x to <13 x i32>
  store <13 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_15xi16_i32_sse2(ptr %p, ptr %o) #0 {
  %x = load <15 x i16>, ptr %p, align 1
  %r = zext <15 x i16> %x to <15 x i32>
  store <15 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_3xi8_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <3 x i8>, ptr %p, align 1
  %r = sext <3 x i8> %x to <3 x i16>
  store <3 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_5xi8_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <5 x i8>, ptr %p, align 1
  %r = sext <5 x i8> %x to <5 x i16>
  store <5 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_6xi8_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <6 x i8>, ptr %p, align 1
  %r = sext <6 x i8> %x to <6 x i16>
  store <6 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_7xi8_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <7 x i8>, ptr %p, align 1
  %r = sext <7 x i8> %x to <7 x i16>
  store <7 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_9xi8_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <9 x i8>, ptr %p, align 1
  %r = sext <9 x i8> %x to <9 x i16>
  store <9 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_11xi8_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <11 x i8>, ptr %p, align 1
  %r = sext <11 x i8> %x to <11 x i16>
  store <11 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_13xi8_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <13 x i8>, ptr %p, align 1
  %r = sext <13 x i8> %x to <13 x i16>
  store <13 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_15xi8_i16_sse2(ptr %p, ptr %o) #0 {
  %x = load <15 x i8>, ptr %p, align 1
  %r = sext <15 x i8> %x to <15 x i16>
  store <15 x i16> %r, ptr %o, align 1
  ret void
}

define void @zext_3xi8_i64_sse2(ptr %p, ptr %o) #0 {
  %x = load <3 x i8>, ptr %p, align 1
  %r = zext <3 x i8> %x to <3 x i64>
  store <3 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_5xi8_i64_sse2(ptr %p, ptr %o) #0 {
  %x = load <5 x i8>, ptr %p, align 1
  %r = zext <5 x i8> %x to <5 x i64>
  store <5 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_6xi8_i64_sse2(ptr %p, ptr %o) #0 {
  %x = load <6 x i8>, ptr %p, align 1
  %r = zext <6 x i8> %x to <6 x i64>
  store <6 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_7xi8_i64_sse2(ptr %p, ptr %o) #0 {
  %x = load <7 x i8>, ptr %p, align 1
  %r = zext <7 x i8> %x to <7 x i64>
  store <7 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_9xi8_i64_sse2(ptr %p, ptr %o) #0 {
  %x = load <9 x i8>, ptr %p, align 1
  %r = zext <9 x i8> %x to <9 x i64>
  store <9 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_11xi8_i64_sse2(ptr %p, ptr %o) #0 {
  %x = load <11 x i8>, ptr %p, align 1
  %r = zext <11 x i8> %x to <11 x i64>
  store <11 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_13xi8_i64_sse2(ptr %p, ptr %o) #0 {
  %x = load <13 x i8>, ptr %p, align 1
  %r = zext <13 x i8> %x to <13 x i64>
  store <13 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_15xi8_i64_sse2(ptr %p, ptr %o) #0 {
  %x = load <15 x i8>, ptr %p, align 1
  %r = zext <15 x i8> %x to <15 x i64>
  store <15 x i64> %r, ptr %o, align 1
  ret void
}

define void @trunc_3xi32_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <3 x i32>, ptr %p, align 1
  %r = trunc <3 x i32> %x to <3 x i16>
  store <3 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_5xi32_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <5 x i32>, ptr %p, align 1
  %r = trunc <5 x i32> %x to <5 x i16>
  store <5 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_6xi32_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <6 x i32>, ptr %p, align 1
  %r = trunc <6 x i32> %x to <6 x i16>
  store <6 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi32_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <7 x i32>, ptr %p, align 1
  %r = trunc <7 x i32> %x to <7 x i16>
  store <7 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi32_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <9 x i32>, ptr %p, align 1
  %r = trunc <9 x i32> %x to <9 x i16>
  store <9 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_11xi32_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <11 x i32>, ptr %p, align 1
  %r = trunc <11 x i32> %x to <11 x i16>
  store <11 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_13xi32_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <13 x i32>, ptr %p, align 1
  %r = trunc <13 x i32> %x to <13 x i16>
  store <13 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_15xi32_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <15 x i32>, ptr %p, align 1
  %r = trunc <15 x i32> %x to <15 x i16>
  store <15 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_3xi32_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <3 x i32>, ptr %p, align 1
  %r = trunc <3 x i32> %x to <3 x i8>
  store <3 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_5xi32_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <5 x i32>, ptr %p, align 1
  %r = trunc <5 x i32> %x to <5 x i8>
  store <5 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_6xi32_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <6 x i32>, ptr %p, align 1
  %r = trunc <6 x i32> %x to <6 x i8>
  store <6 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi32_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <7 x i32>, ptr %p, align 1
  %r = trunc <7 x i32> %x to <7 x i8>
  store <7 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi32_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <9 x i32>, ptr %p, align 1
  %r = trunc <9 x i32> %x to <9 x i8>
  store <9 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_11xi32_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <11 x i32>, ptr %p, align 1
  %r = trunc <11 x i32> %x to <11 x i8>
  store <11 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_13xi32_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <13 x i32>, ptr %p, align 1
  %r = trunc <13 x i32> %x to <13 x i8>
  store <13 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_15xi32_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <15 x i32>, ptr %p, align 1
  %r = trunc <15 x i32> %x to <15 x i8>
  store <15 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_3xi16_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <3 x i16>, ptr %p, align 1
  %r = trunc <3 x i16> %x to <3 x i8>
  store <3 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_5xi16_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <5 x i16>, ptr %p, align 1
  %r = trunc <5 x i16> %x to <5 x i8>
  store <5 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_6xi16_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <6 x i16>, ptr %p, align 1
  %r = trunc <6 x i16> %x to <6 x i8>
  store <6 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi16_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <7 x i16>, ptr %p, align 1
  %r = trunc <7 x i16> %x to <7 x i8>
  store <7 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi16_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <9 x i16>, ptr %p, align 1
  %r = trunc <9 x i16> %x to <9 x i8>
  store <9 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_11xi16_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <11 x i16>, ptr %p, align 1
  %r = trunc <11 x i16> %x to <11 x i8>
  store <11 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_13xi16_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <13 x i16>, ptr %p, align 1
  %r = trunc <13 x i16> %x to <13 x i8>
  store <13 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_15xi16_i8_avx2(ptr %p, ptr %o) #1 {
  %x = load <15 x i16>, ptr %p, align 1
  %r = trunc <15 x i16> %x to <15 x i8>
  store <15 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_3xi64_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <3 x i64>, ptr %p, align 1
  %r = trunc <3 x i64> %x to <3 x i32>
  store <3 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_5xi64_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <5 x i64>, ptr %p, align 1
  %r = trunc <5 x i64> %x to <5 x i32>
  store <5 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_6xi64_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <6 x i64>, ptr %p, align 1
  %r = trunc <6 x i64> %x to <6 x i32>
  store <6 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi64_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <7 x i64>, ptr %p, align 1
  %r = trunc <7 x i64> %x to <7 x i32>
  store <7 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi64_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <9 x i64>, ptr %p, align 1
  %r = trunc <9 x i64> %x to <9 x i32>
  store <9 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_11xi64_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <11 x i64>, ptr %p, align 1
  %r = trunc <11 x i64> %x to <11 x i32>
  store <11 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_13xi64_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <13 x i64>, ptr %p, align 1
  %r = trunc <13 x i64> %x to <13 x i32>
  store <13 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_15xi64_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <15 x i64>, ptr %p, align 1
  %r = trunc <15 x i64> %x to <15 x i32>
  store <15 x i32> %r, ptr %o, align 1
  ret void
}

define void @trunc_3xi64_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <3 x i64>, ptr %p, align 1
  %r = trunc <3 x i64> %x to <3 x i16>
  store <3 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_5xi64_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <5 x i64>, ptr %p, align 1
  %r = trunc <5 x i64> %x to <5 x i16>
  store <5 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_6xi64_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <6 x i64>, ptr %p, align 1
  %r = trunc <6 x i64> %x to <6 x i16>
  store <6 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi64_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <7 x i64>, ptr %p, align 1
  %r = trunc <7 x i64> %x to <7 x i16>
  store <7 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi64_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <9 x i64>, ptr %p, align 1
  %r = trunc <9 x i64> %x to <9 x i16>
  store <9 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_11xi64_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <11 x i64>, ptr %p, align 1
  %r = trunc <11 x i64> %x to <11 x i16>
  store <11 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_13xi64_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <13 x i64>, ptr %p, align 1
  %r = trunc <13 x i64> %x to <13 x i16>
  store <13 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_15xi64_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <15 x i64>, ptr %p, align 1
  %r = trunc <15 x i64> %x to <15 x i16>
  store <15 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_3xi8_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <3 x i8>, ptr %p, align 1
  %r = sext <3 x i8> %x to <3 x i32>
  store <3 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_5xi8_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <5 x i8>, ptr %p, align 1
  %r = sext <5 x i8> %x to <5 x i32>
  store <5 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_6xi8_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <6 x i8>, ptr %p, align 1
  %r = sext <6 x i8> %x to <6 x i32>
  store <6 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_7xi8_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <7 x i8>, ptr %p, align 1
  %r = sext <7 x i8> %x to <7 x i32>
  store <7 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_9xi8_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <9 x i8>, ptr %p, align 1
  %r = sext <9 x i8> %x to <9 x i32>
  store <9 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_11xi8_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <11 x i8>, ptr %p, align 1
  %r = sext <11 x i8> %x to <11 x i32>
  store <11 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_13xi8_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <13 x i8>, ptr %p, align 1
  %r = sext <13 x i8> %x to <13 x i32>
  store <13 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_15xi8_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <15 x i8>, ptr %p, align 1
  %r = sext <15 x i8> %x to <15 x i32>
  store <15 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_3xi16_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <3 x i16>, ptr %p, align 1
  %r = zext <3 x i16> %x to <3 x i32>
  store <3 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_5xi16_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <5 x i16>, ptr %p, align 1
  %r = zext <5 x i16> %x to <5 x i32>
  store <5 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_6xi16_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <6 x i16>, ptr %p, align 1
  %r = zext <6 x i16> %x to <6 x i32>
  store <6 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_7xi16_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <7 x i16>, ptr %p, align 1
  %r = zext <7 x i16> %x to <7 x i32>
  store <7 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_9xi16_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <9 x i16>, ptr %p, align 1
  %r = zext <9 x i16> %x to <9 x i32>
  store <9 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_11xi16_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <11 x i16>, ptr %p, align 1
  %r = zext <11 x i16> %x to <11 x i32>
  store <11 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_13xi16_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <13 x i16>, ptr %p, align 1
  %r = zext <13 x i16> %x to <13 x i32>
  store <13 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_15xi16_i32_avx2(ptr %p, ptr %o) #1 {
  %x = load <15 x i16>, ptr %p, align 1
  %r = zext <15 x i16> %x to <15 x i32>
  store <15 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_3xi8_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <3 x i8>, ptr %p, align 1
  %r = sext <3 x i8> %x to <3 x i16>
  store <3 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_5xi8_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <5 x i8>, ptr %p, align 1
  %r = sext <5 x i8> %x to <5 x i16>
  store <5 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_6xi8_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <6 x i8>, ptr %p, align 1
  %r = sext <6 x i8> %x to <6 x i16>
  store <6 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_7xi8_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <7 x i8>, ptr %p, align 1
  %r = sext <7 x i8> %x to <7 x i16>
  store <7 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_9xi8_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <9 x i8>, ptr %p, align 1
  %r = sext <9 x i8> %x to <9 x i16>
  store <9 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_11xi8_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <11 x i8>, ptr %p, align 1
  %r = sext <11 x i8> %x to <11 x i16>
  store <11 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_13xi8_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <13 x i8>, ptr %p, align 1
  %r = sext <13 x i8> %x to <13 x i16>
  store <13 x i16> %r, ptr %o, align 1
  ret void
}

define void @sext_15xi8_i16_avx2(ptr %p, ptr %o) #1 {
  %x = load <15 x i8>, ptr %p, align 1
  %r = sext <15 x i8> %x to <15 x i16>
  store <15 x i16> %r, ptr %o, align 1
  ret void
}

define void @zext_3xi8_i64_avx2(ptr %p, ptr %o) #1 {
  %x = load <3 x i8>, ptr %p, align 1
  %r = zext <3 x i8> %x to <3 x i64>
  store <3 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_5xi8_i64_avx2(ptr %p, ptr %o) #1 {
  %x = load <5 x i8>, ptr %p, align 1
  %r = zext <5 x i8> %x to <5 x i64>
  store <5 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_6xi8_i64_avx2(ptr %p, ptr %o) #1 {
  %x = load <6 x i8>, ptr %p, align 1
  %r = zext <6 x i8> %x to <6 x i64>
  store <6 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_7xi8_i64_avx2(ptr %p, ptr %o) #1 {
  %x = load <7 x i8>, ptr %p, align 1
  %r = zext <7 x i8> %x to <7 x i64>
  store <7 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_9xi8_i64_avx2(ptr %p, ptr %o) #1 {
  %x = load <9 x i8>, ptr %p, align 1
  %r = zext <9 x i8> %x to <9 x i64>
  store <9 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_11xi8_i64_avx2(ptr %p, ptr %o) #1 {
  %x = load <11 x i8>, ptr %p, align 1
  %r = zext <11 x i8> %x to <11 x i64>
  store <11 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_13xi8_i64_avx2(ptr %p, ptr %o) #1 {
  %x = load <13 x i8>, ptr %p, align 1
  %r = zext <13 x i8> %x to <13 x i64>
  store <13 x i64> %r, ptr %o, align 1
  ret void
}

define void @zext_15xi8_i64_avx2(ptr %p, ptr %o) #1 {
  %x = load <15 x i8>, ptr %p, align 1
  %r = zext <15 x i8> %x to <15 x i64>
  store <15 x i64> %r, ptr %o, align 1
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64" }
attributes #1 = { nounwind "target-cpu"="x86-64-v3" }
