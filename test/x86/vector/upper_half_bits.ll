; Upper halves of float vectors: read by float operations they come down with
; unpckhpd, read as integers with a shift, each in the domain of the reader.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define i64 @lane_bits(<2 x double> %x, <2 x double> %y) #0 {
  %s = fadd <2 x double> %x, %y
  %e = extractelement <2 x double> %s, i32 1
  %b = bitcast double %e to i64
  ret i64 %b
}
define <4 x i32> @upper_bits(<4 x float> %x, <4 x i32> %y) #0 {
  %s = shufflevector <4 x float> %x, <4 x float> poison, <2 x i32> <i32 2, i32 3>
  %b = bitcast <2 x float> %s to <2 x i32>
  %w = shufflevector <2 x i32> %b, <2 x i32> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %a = add <4 x i32> %w, %y
  ret <4 x i32> %a
}
define <2 x i32> @upper_bits_narrow(<4 x float> %x, <2 x i32> %y) #0 {
  %s = shufflevector <4 x float> %x, <4 x float> poison, <2 x i32> <i32 2, i32 3>
  %b = bitcast <2 x float> %s to <2 x i32>
  %a = add <2 x i32> %b, %y
  ret <2 x i32> %a
}
define double @lane_value(<2 x double> %x, <2 x double> %y) #0 {
  %s = fadd <2 x double> %x, %y
  %e = extractelement <2 x double> %s, i32 1
  %r = fmul double %e, 3.0
  ret double %r
}
attributes #0 = { "target-cpu"="haswell" "tune-cpu"="znver4" }
