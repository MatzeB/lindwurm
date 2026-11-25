; Subtractions from all ones are complements (R_COMPLEMENT_SUBTRACTION of
; isel/generic_rewrite.py): `-1 - x` becomes `x ^ -1`, which selection
; takes as `not`, and the folds of a NOT, such as BMI's `andn`, see it.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i32 @ones_minus_i32(i32 %x) {
  %r = sub i32 -1, %x
  ret i32 %r
}

define i64 @ones_minus_i64_nsw(i64 %x) {
  %r = sub nsw i64 -1, %x
  ret i64 %r
}

define i8 @ones_minus_i8(i8 %x) {
  %r = sub i8 -1, %x
  ret i8 %r
}

define i1 @true_minus_i1(i1 %x) {
  %r = sub i1 true, %x
  ret i1 %r
}

define <4 x i32> @ones_minus_vector(<4 x i32> %x) {
  %r = sub <4 x i32> splat (i32 -1), %x
  ret <4 x i32> %r
}

; The complement of a sum's operand: `not` and `lea`.
define i32 @ones_minus_plus(i32 %x, i32 %y) {
  %n = sub i32 -1, %x
  %r = add i32 %n, %y
  ret i32 %r
}

; With BMI the complement folds into `andn`.
define i64 @ones_minus_masked(i64 %x, i64 %y) #0 {
  %n = sub i64 -1, %x
  %r = and i64 %n, %y
  ret i64 %r
}

; Not all ones: an ordinary subtraction.
define i32 @minus_two_minus(i32 %x) {
  %r = sub i32 -2, %x
  ret i32 %r
}

; 255 is all ones in i8 only.
define i16 @low_ones_minus_i16(i16 %x) {
  %r = sub i16 255, %x
  ret i16 %r
}

attributes #0 = { "target-features"="+bmi" }
