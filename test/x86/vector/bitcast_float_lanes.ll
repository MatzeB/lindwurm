target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Full LTO of n-body loads twelve doubles of the bodies array as one vector,
; casts it to an integer and takes two lanes out by a shift and a
; truncation. The vector is split, so the cast is made lane by lane: each
; double through an i64, shifted to its place.
define void @lanes_5_6(ptr %bodies, ptr %out) {
  %v = load <12 x double>, ptr %bodies, align 8
  %bits = bitcast <12 x double> %v to i768
  %shifted = lshr i768 %bits, 320
  %pair = trunc i768 %shifted to i128
  %lanes = bitcast i128 %pair to <2 x double>
  store <2 x double> %lanes, ptr %out, align 8
  ret void
}

; The same with 32-bit lanes of a vector that is not a legal type.
define i64 @float_lanes(ptr %p) {
  %v = load <3 x float>, ptr %p, align 4
  %bits = bitcast <3 x float> %v to i96
  %shifted = lshr i96 %bits, 32
  %pair = trunc i96 %shifted to i64
  ret i64 %pair
}

; Integer lanes went this way before.
define i64 @int_lanes(ptr %p) {
  %v = load <3 x i32>, ptr %p, align 4
  %bits = bitcast <3 x i32> %v to i96
  %shifted = lshr i96 %bits, 32
  %pair = trunc i96 %shifted to i64
  ret i64 %pair
}
