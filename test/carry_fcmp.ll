; Adding or subtracting the outcome of a floating-point comparison whose
; outcome the carry of `ucomis` alone says: `oge`/`ole` hold exactly when CF
; is clear, `ult`/`ugt` exactly when it is set, unordered included, as
; ucomis sets CF for a NaN. carry_fcmp_check.ll runs them, NaNs among the
; inputs.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Misc/pi's count of points in the circle: sbb $-1
define i64 @add_ole_f32(float %a, float %b, i64 %x) {
  %c = fcmp ole float %a, %b
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; sbb $-1
define i64 @add_oge_f64(double %a, double %b, i64 %x) {
  %c = fcmp oge double %a, %b
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; adc $0
define i64 @add_ult_f64(double %a, double %b, i64 %x) {
  %c = fcmp ult double %a, %b
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; Operands swapped: adc $0
define i32 @add_ugt_f32(float %a, float %b, i32 %x) {
  %c = fcmp ugt float %a, %b
  %e = zext i1 %c to i32
  %r = add i32 %x, %e
  ret i32 %r
}

; Taking it away: adc $-1
define i64 @sub_ole_f64(double %a, double %b, i64 %x) {
  %c = fcmp ole double %a, %b
  %e = zext i1 %c to i64
  %r = sub i64 %x, %e
  ret i64 %r
}

; Against a constant from memory, as Misc/pi compares with 1.0.
define i64 @add_ole_one(float %a, i64 %x) {
  %c = fcmp ole float %a, 1.0
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; `olt` needs ZF as well: setcc.
define i64 @add_olt_f64(double %a, double %b, i64 %x) {
  %c = fcmp olt double %a, %b
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}
