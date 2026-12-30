target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Products wider than a register: UMULH or SMULH for the high half of a
; 64-bit product, MADD for the cross products, as llc.

define i128 @mul_i128(i128 %a, i128 %b) {
  %r = mul i128 %a, %b
  ret i128 %r
}

define i128 @mul_i128_constant(i128 %a) {
  %r = mul i128 %a, 1000000007
  ret i128 %r
}

define void @mul_i256(ptr %out, ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %r = mul i256 %a, %b
  store i256 %r, ptr %out
  ret void
}

define i64 @umulh(i64 %a, i64 %b) {
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %m = mul i128 %x, %y
  %h = lshr i128 %m, 64
  %t = trunc i128 %h to i64
  ret i64 %t
}

define i64 @smulh(i64 %a, i64 %b) {
  %x = sext i64 %a to i128
  %y = sext i64 %b to i128
  %m = mul i128 %x, %y
  %h = ashr i128 %m, 64
  %t = trunc i128 %h to i64
  ret i64 %t
}

; One factor signed, the other not: no SMULH.
define i64 @mixed_high(i64 %a, i64 %b) {
  %x = sext i64 %a to i128
  %y = zext i64 %b to i128
  %m = mul i128 %x, %y
  %h = lshr i128 %m, 64
  %t = trunc i128 %h to i64
  ret i64 %t
}

; The whole signed product of two 64-bit values.
define i128 @smul_wide(i64 %a, i64 %b) {
  %x = sext i64 %a to i128
  %y = sext i64 %b to i128
  %m = mul i128 %x, %y
  ret i128 %m
}

define i128 @umul_wide(i64 %a, i64 %b) {
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %m = mul i128 %x, %y
  ret i128 %m
}

define void @mul_i96(ptr %out, ptr %pa, ptr %pb) {
  %a = load i96, ptr %pa
  %b = load i96, ptr %pb
  %r = mul i96 %a, %b
  store i96 %r, ptr %out
  ret void
}
