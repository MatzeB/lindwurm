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

define <3 x i32> @through_a_call(<3 x i32> %a, <6 x i8> %b) {
  %r = call <3 x i32> @callee(<6 x i8> %b, <3 x i32> %a)
  ret <3 x i32> %r
}

declare <3 x i32> @callee(<6 x i8>, <3 x i32>)
