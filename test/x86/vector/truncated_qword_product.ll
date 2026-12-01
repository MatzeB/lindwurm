; A qword product of which only the low dword is kept, as Polybench's array
; setup `(double)(i * j % n) / n` multiplies an induction vector by a splat:
; without AVX-512DQ the factors are truncated first and multiplied with one
; vpmulld instead of the three-vpmuludq qword product.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define <4 x i32> @low_product(<4 x i64> %iv, i64 %j) #0 {
  %ins = insertelement <4 x i64> poison, i64 %j, i64 0
  %splat = shufflevector <4 x i64> %ins, <4 x i64> poison, <4 x i32> zeroinitializer
  %p = mul nuw nsw <4 x i64> %iv, %splat
  %t = trunc nuw nsw <4 x i64> %p to <4 x i32>
  ret <4 x i32> %t
}

attributes #0 = { "target-cpu"="raptorlake" "target-features"="+avx2,+avx,+sse4.1" }
