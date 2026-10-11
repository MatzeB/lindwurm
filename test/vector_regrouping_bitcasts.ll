; Bitcasts that change the lane count in a function the target scalarizes
; (each divides, which the scalar fallback takes for qword lanes and for
; different divisors per lane): every result lane is put
; together from the bits of the source lanes it covers, little endian.
; MiBench/security-blowfish stores the bytes of its <2 x i64> block this way.
; vector_regrouping_bitcasts_check.ll runs them.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Wider lanes to narrower ones: shifted down and truncated.
define void @split_v2i64(ptr %a, ptr %out) {
  %x = load <2 x i64>, ptr %a, align 8
  %d = udiv <2 x i64> %x, <i64 1, i64 1>
  %b = bitcast <2 x i64> %d to <16 x i8>
  store <16 x i8> %b, ptr %out, align 1
  ret void
}

; Narrower lanes to wider ones: extended, shifted up and or-ed.
define void @join_v16i8(ptr %a, ptr %out) {
  %x = load <16 x i8>, ptr %a, align 1
  %d = udiv <16 x i8> %x, splat (i8 1)
  %b = bitcast <16 x i8> %d to <2 x i64>
  store <2 x i64> %b, ptr %out, align 8
  ret void
}

; A scalar source is one lane.
define void @split_i64(i64 %x, ptr %out) {
  %b = bitcast i64 %x to <4 x i16>
  %d = udiv <4 x i16> %b, <i16 1, i16 1, i16 1, i16 3>
  store <4 x i16> %d, ptr %out, align 2
  ret void
}

; Floating-point lanes go through integers of their width.
define void @join_v4f32(ptr %a, ptr %out) {
  %x = load <4 x float>, ptr %a, align 4
  %b = bitcast <4 x float> %x to <2 x i64>
  %d = udiv <2 x i64> %b, <i64 1, i64 1>
  store <2 x i64> %d, ptr %out, align 8
  ret void
}

define void @split_v2f64(ptr %a, ptr %out) {
  %x = load <2 x double>, ptr %a, align 8
  %b = bitcast <2 x double> %x to <4 x i32>
  %d = udiv <4 x i32> %b, <i32 1, i32 1, i32 1, i32 3>
  store <4 x i32> %d, ptr %out, align 4
  ret void
}
