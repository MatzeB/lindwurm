target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Products of doublewords whose factors fit 32 bits are SMULL or UMULL of
; their words, SMULL2 for the high halves of a Q register; factors one bit
; or one lane too wide stay lane by lane (the names starting with wide_).

define <8 x i64> @halfwords(<8 x i16> %a, <8 x i16> %b) {
  %x = sext <8 x i16> %a to <8 x i64>
  %y = sext <8 x i16> %b to <8 x i64>
  %m = mul nsw <8 x i64> %x, %y
  ret <8 x i64> %m
}
define <2 x i64> @words_unsigned(<2 x i32> %a, <2 x i32> %b) {
  %x = zext <2 x i32> %a to <2 x i64>
  %y = zext <2 x i32> %b to <2 x i64>
  %m = mul <2 x i64> %x, %y
  ret <2 x i64> %m
}
define <4 x i64> @constant_factor(<4 x i16> %a) {
  %x = sext <4 x i16> %a to <4 x i64>
  %m = mul <4 x i64> %x, <i64 3, i64 -5, i64 7, i64 100000>
  ret <4 x i64> %m
}
define <2 x i64> @known_sign_bits(<2 x i64> %a) {
  %x = ashr <2 x i64> %a, <i64 40, i64 40>
  %m = mul <2 x i64> %x, %x
  ret <2 x i64> %m
}
define <2 x i64> @wide_shift(<2 x i64> %a, <2 x i32> %b) {
  %x = ashr <2 x i64> %a, <i64 31, i64 31>
  %y = sext <2 x i32> %b to <2 x i64>
  %m = mul <2 x i64> %x, %y
  ret <2 x i64> %m
}
define <4 x i64> @shifted_splat(<4 x i16> %a, i16 %b) {
  %x = sext <4 x i16> %a to <4 x i64>
  %s = sext i16 %b to i64
  %t = shl nsw i64 %s, 33
  %i = insertelement <4 x i64> poison, i64 %t, i64 0
  %v = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %m = mul <4 x i64> %v, %x
  ret <4 x i64> %m
}
define <4 x i64> @wide_constant_lane(<4 x i16> %a) {
  %x = sext <4 x i16> %a to <4 x i64>
  %m = mul <4 x i64> %x, <i64 3, i64 2147483648, i64 7, i64 -5>
  ret <4 x i64> %m
}
define <2 x i64> @wide_lane(<2 x i16> %a, <2 x i16> %b, i64 %c) {
  %x = sext <2 x i16> %a to <2 x i64>
  %y = sext <2 x i16> %b to <2 x i64>
  %z = insertelement <2 x i64> %y, i64 %c, i64 1
  %m = mul <2 x i64> %x, %z
  ret <2 x i64> %m
}
define <2 x i64> @wide_mixed(<2 x i16> %a, <2 x i32> %b) {
  %x = sext <2 x i16> %a to <2 x i64>
  %y = zext <2 x i32> %b to <2 x i64>
  %m = mul <2 x i64> %x, %y
  ret <2 x i64> %m
}
define <2 x i64> @unsigned_halfword_signed(<2 x i16> %a, <2 x i16> %b) {
  %x = zext <2 x i16> %a to <2 x i64>
  %y = sext <2 x i16> %b to <2 x i64>
  %m = mul <2 x i64> %x, %y
  ret <2 x i64> %m
}
define <4 x i64> @splat_times_words(<4 x i32> %a, i32 %s) {
  %x = sext <4 x i32> %a to <4 x i64>
  %e = sext i32 %s to i64
  %i = insertelement <4 x i64> poison, i64 %e, i64 0
  %v = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %m = mul <4 x i64> %x, %v
  ret <4 x i64> %m
}
define <2 x i64> @poison_lane(<2 x i32> %a) {
  %x = zext <2 x i32> %a to <2 x i64>
  %m = mul <2 x i64> %x, <i64 poison, i64 4000000000>
  ret <2 x i64> %m
}

; Odd lane counts and sources that are masks or of odd widths, through
; memory: words of the doublewords' own lane count.
define void @odd_halfwords(ptr %p, ptr %o) {
  %w = load <3 x i64>, ptr %p
  %a = trunc <3 x i64> %w to <3 x i16>
  %x = zext <3 x i16> %a to <3 x i64>
  %y = sext <3 x i16> %a to <3 x i64>
  %m = mul <3 x i64> %x, %y
  store <3 x i64> %m, ptr %o
  ret void
}
define void @odd_mask(ptr %p, ptr %o) {
  %w = load <5 x i64>, ptr %p
  %a = trunc <5 x i64> %w to <5 x i16>
  %x = zext <5 x i16> %a to <5 x i64>
  %b = trunc <5 x i64> %w to <5 x i1>
  %y = sext <5 x i1> %b to <5 x i64>
  %m = mul <5 x i64> %x, %y
  store <5 x i64> %m, ptr %o
  ret void
}
define void @odd_widths(ptr %p, ptr %o) {
  %w = load <7 x i64>, ptr %p
  %a = trunc <7 x i64> %w to <7 x i7>
  %x = zext <7 x i7> %a to <7 x i64>
  %b = trunc <7 x i64> %w to <7 x i31>
  %y = sext <7 x i31> %b to <7 x i64>
  %m = mul <7 x i64> %x, %y
  store <7 x i64> %m, ptr %o
  ret void
}
define void @mask_pair(ptr %p, ptr %o) {
  %w = load <4 x i64>, ptr %p
  %a = trunc <4 x i64> %w to <4 x i1>
  %x = zext <4 x i1> %a to <4 x i64>
  %y = sext <4 x i1> %a to <4 x i64>
  %m = mul <4 x i64> %x, %y
  store <4 x i64> %m, ptr %o
  ret void
}
define void @odd_constant(ptr %p, ptr %o) {
  %w = load <5 x i64>, ptr %p
  %a = trunc <5 x i64> %w to <5 x i32>
  %x = zext <5 x i32> %a to <5 x i64>
  %m = mul <5 x i64> %x, <i64 4294967295, i64 2147483648, i64 1, i64 0, i64 3>
  store <5 x i64> %m, ptr %o
  ret void
}
define void @wide_odd_width(ptr %p, ptr %o) {
  %w = load <3 x i64>, ptr %p
  %a = trunc <3 x i64> %w to <3 x i33>
  %x = zext <3 x i33> %a to <3 x i64>
  %m = mul <3 x i64> %x, %x
  store <3 x i64> %m, ptr %o
  ret void
}
define void @wide_odd_constant(ptr %p, ptr %o) {
  %w = load <5 x i64>, ptr %p
  %a = trunc <5 x i64> %w to <5 x i32>
  %x = sext <5 x i32> %a to <5 x i64>
  %m = mul <5 x i64> %x, <i64 2147483647, i64 -2147483648, i64 2147483648, i64 0, i64 3>
  store <5 x i64> %m, ptr %o
  ret void
}

; Words built of inserted lanes stay scalar: SMULL would only gather them.
define void @inserted_lanes(ptr %p, ptr %o) {
  %a0 = load i32, ptr %p
  %p1 = getelementptr i64, ptr %p, i64 1
  %a1 = load i32, ptr %p1
  %p2 = getelementptr i64, ptr %p, i64 2
  %a2 = load i32, ptr %p2
  %p3 = getelementptr i64, ptr %p, i64 3
  %a3 = load i32, ptr %p3
  %v0 = insertelement <4 x i32> poison, i32 %a0, i64 0
  %v1 = insertelement <4 x i32> %v0, i32 %a1, i64 1
  %v2 = insertelement <4 x i32> %v1, i32 %a2, i64 2
  %v3 = insertelement <4 x i32> %v2, i32 %a3, i64 3
  %x = sext <4 x i32> %v3 to <4 x i64>
  %m = mul <4 x i64> %x, splat (i64 5793)
  store <4 x i64> %m, ptr %o
  ret void
}
