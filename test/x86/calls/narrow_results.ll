; Narrow `signext` and `zeroext` results of functions with vector, stack,
; memory, variadic and i128 arguments: each has other bits above its value,
; which narrow_results_check.ll, compiled by llc, must not see.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define zeroext i1 @bool_vector(<4 x float> %v, i32 %x) {
  %t = trunc i32 %x to i1
  ret i1 %t
}

define zeroext i1 @bool_stack(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i32 %x) {
  %t = trunc i32 %x to i1
  ret i1 %t
}

define zeroext i1 @bool_byval(ptr byval({ i64, i64 }) %m, i32 %x) {
  %t = trunc i32 %x to i1
  ret i1 %t
}

define zeroext i1 @bool_variadic(i32 %x, ...) {
  %t = trunc i32 %x to i1
  ret i1 %t
}

define signext i7 @signed_wide(i128 %w, i32 %x) {
  %t = trunc i32 %x to i7
  ret i7 %t
}

define signext i17 @signed_constant(i32 %x) {
  ret i17 -5
}
