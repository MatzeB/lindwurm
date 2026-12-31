target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Truncations of vectors to lanes of odd widths and to i1, read by
; extensions, stores, bitcasts and selects. Each function takes two i64
; and returns one, so that the checker can compare it with llc's copy.

define internal <2 x i64> @pair(i64 %a, i64 %b) {
  %v0 = insertelement <2 x i64> poison, i64 %a, i64 0
  %v1 = insertelement <2 x i64> %v0, i64 %b, i64 1
  ret <2 x i64> %v1
}

define internal i64 @fold(<2 x i64> %v) {
  %x = extractelement <2 x i64> %v, i64 0
  %y = extractelement <2 x i64> %v, i64 1
  %m = mul i64 %y, 1000003
  %r = xor i64 %x, %m
  ret i64 %r
}

define i64 @store2i5(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %w = bitcast <2 x i64> %p to <4 x i32>
  %h = shufflevector <4 x i32> %w, <4 x i32> poison, <2 x i32> <i32 0, i32 3>
  %t = trunc <2 x i32> %h to <2 x i5>
  %m = alloca i64
  store i64 -1, ptr %m
  store <2 x i5> %t, ptr %m
  %r = load i64, ptr %m
  ret i64 %r
}

define i64 @store2i31(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %t = trunc <2 x i64> %p to <2 x i31>
  %m = alloca <2 x i64>
  store <2 x i64> splat (i64 -1), ptr %m
  store <2 x i31> %t, ptr %m
  %v = load <2 x i64>, ptr %m
  %r = call i64 @fold(<2 x i64> %v)
  ret i64 %r
}

define i64 @store2i33(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %t = trunc <2 x i64> %p to <2 x i33>
  %m = alloca <2 x i64>
  store <2 x i64> splat (i64 -1), ptr %m
  store <2 x i33> %t, ptr %m
  %v = load <2 x i64>, ptr %m
  %r = call i64 @fold(<2 x i64> %v)
  ret i64 %r
}

define i64 @store4i19(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %w = bitcast <2 x i64> %p to <4 x i32>
  %t = trunc <4 x i32> %w to <4 x i19>
  %m = alloca <2 x i64>
  store <2 x i64> splat (i64 -1), ptr %m
  store <4 x i19> %t, ptr %m
  %v = load <2 x i64>, ptr %m
  %r = call i64 @fold(<2 x i64> %v)
  ret i64 %r
}

define i64 @zext4i19(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %w = bitcast <2 x i64> %p to <4 x i32>
  %t = trunc <4 x i32> %w to <4 x i19>
  %z = zext <4 x i19> %t to <4 x i32>
  %v = bitcast <4 x i32> %z to <2 x i64>
  %r = call i64 @fold(<2 x i64> %v)
  ret i64 %r
}

define i64 @sext2i33(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %t = trunc <2 x i64> %p to <2 x i33>
  %s = sext <2 x i33> %t to <2 x i64>
  %r = call i64 @fold(<2 x i64> %s)
  ret i64 %r
}

define i64 @add2i5(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %q = call <2 x i64> @pair(i64 %b, i64 %a)
  %t = trunc <2 x i64> %p to <2 x i5>
  %u = trunc <2 x i64> %q to <2 x i5>
  %s = add <2 x i5> %t, %u
  %c = icmp ult <2 x i5> %s, splat (i5 9)
  %z = zext <2 x i5> %s to <2 x i64>
  %y = select <2 x i1> %c, <2 x i64> %z, <2 x i64> %p
  %r = call i64 @fold(<2 x i64> %y)
  ret i64 %r
}

define i64 @store4i1(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %w = bitcast <2 x i64> %p to <4 x i32>
  %t = trunc <4 x i32> %w to <4 x i1>
  %m = alloca i64
  store i64 -1, ptr %m
  store <4 x i1> %t, ptr %m
  %r = load i64, ptr %m
  ret i64 %r
}

define i64 @bits4i1(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %w = bitcast <2 x i64> %p to <4 x i32>
  %t = trunc <4 x i32> %w to <4 x i1>
  %c = bitcast <4 x i1> %t to i4
  %z = zext i4 %c to i64
  ret i64 %z
}

define i64 @select4i1(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %q = call <2 x i64> @pair(i64 %b, i64 %a)
  %w = bitcast <2 x i64> %p to <4 x i32>
  %x = bitcast <2 x i64> %q to <4 x i32>
  %t = trunc <4 x i32> %w to <4 x i1>
  %s = select <4 x i1> %t, <4 x i32> %w, <4 x i32> %x
  %v = bitcast <4 x i32> %s to <2 x i64>
  %r = call i64 @fold(<2 x i64> %v)
  ret i64 %r
}

; Stores of odd lanes whose packed integer no access has: i56, i40, i48,
; i18 and i48 are split into pieces as a scalar store of them is.
define i64 @store8i7(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <8 x i8>
  %t = trunc <8 x i8> %v to <8 x i7>
  %m = alloca i64
  store i64 %b, ptr %m
  store <8 x i7> %t, ptr %m
  %r = load i64, ptr %m
  ret i64 %r
}

define i64 @copy4i10(i64 %a, i64 %b) {
  %m = alloca i64
  %n = alloca i64
  store i64 %a, ptr %m
  store i64 %b, ptr %n
  %v = load <4 x i10>, ptr %m
  store <4 x i10> %v, ptr %n
  %r = load i64, ptr %n
  ret i64 %r
}

define i64 @store2i24(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %t = trunc <2 x i64> %p to <2 x i24>
  %m = alloca i64
  store i64 -1, ptr %m
  store <2 x i24> %t, ptr %m
  %r = load i64, ptr %m
  ret i64 %r
}

define i64 @store2i9(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %t = trunc <2 x i64> %p to <2 x i9>
  %m = alloca i64
  store i64 %a, ptr %m
  store <2 x i9> %t, ptr %m
  %r = load i64, ptr %m
  ret i64 %r
}

define i64 @copy16i3(i64 %a, i64 %b) {
  %m = alloca i64
  %n = alloca i64
  store i64 %a, ptr %m
  store i64 %b, ptr %n
  %v = load <16 x i3>, ptr %m
  store <16 x i3> %v, ptr %n
  %r = load i64, ptr %n
  ret i64 %r
}
