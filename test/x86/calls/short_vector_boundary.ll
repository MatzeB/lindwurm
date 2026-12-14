target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define <2 x i8> @mask_bytes(<16 x i8> %a) {
  %c = icmp eq <16 x i8> %a, zeroinitializer
  %r = bitcast <16 x i1> %c to <2 x i8>
  ret <2 x i8> %r
}

define <3 x float> @three_floats(<3 x float> %a, <3 x float> %b) {
  %r = fadd <3 x float> %a, %b
  ret <3 x float> %r
}

define <3 x i32> @through_a_call(<3 x i32> %a, <12 x i8> %b) {
  %r = call <3 x i32> @callee(<12 x i8> %b, <3 x i32> %a)
  ret <3 x i32> %r
}

declare <3 x i32> @callee(<12 x i8>, <3 x i32>)

; The last argument is in the 8-byte slot after the one of %a.
define double @one_lane_on_the_stack(<8 x i8> %0, double %1, double %2, double %3, double %4, double %5, double %6, double %7, <1 x float> %a, <1 x double> %b) {
  %r = extractelement <1 x double> %b, i32 0
  ret double %r
}

define double @one_lane_passed(<1 x float> %a, <1 x double> %b) {
  %r = call double @one_lane_on_the_stack(<8 x i8> zeroinitializer, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0, <1 x float> %a, <1 x double> %b)
  ret double %r
}
