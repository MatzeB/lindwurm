; Qword lanes multiplied by a constant in every lane, as a GEP's stride
; scales a vector index: a power of two is a shift, a constant without a
; high half needs one cross product, others both.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define <2 x i64> @by_128(<2 x i64> %x) {
  %r = mul <2 x i64> %x, splat (i64 128)
  ret <2 x i64> %r
}

define <2 x i64> @by_16000(<2 x i64> %x) {
  %r = mul <2 x i64> splat (i64 16000), %x
  ret <2 x i64> %r
}

define <2 x i64> @by_wide(<2 x i64> %x) {
  %r = mul <2 x i64> %x, splat (i64 1099511627779)
  ret <2 x i64> %r
}
