target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; ORD/UNO need only the variable when the other input cannot be NaN.

define i1 @uno_zero_f32(float %x) {
  %r = fcmp uno float %x, 0.0
  ret i1 %r
}

define i1 @ord_negzero_f32(float %x) {
  %r = fcmp ord float -0.0, %x
  ret i1 %r
}

define i1 @uno_finite_f32(float %x) {
  %r = fcmp uno float 1.5, %x
  ret i1 %r
}

define i1 @ord_inf_f32(float %x) {
  %r = fcmp ord float %x, 0x7FF0000000000000
  ret i1 %r
}

define i1 @uno_neginf_f32(float %x) {
  %r = fcmp uno float %x, 0xFFF0000000000000
  ret i1 %r
}

define i1 @ord_qnan_f32(float %x) {
  %r = fcmp ord float %x, 0x7FF8000000000042
  ret i1 %r
}

define i1 @uno_snan_f32(float %x) {
  %r = fcmp uno float 0x7FF0000020000000, %x
  ret i1 %r
}

define i1 @two_inputs_f32(float %x, float %y) {
  %r = fcmp uno float %x, %y
  ret i1 %r
}

define i1 @volatile_nan_f32(ptr %p) {
  %x = load volatile float, ptr %p
  store volatile float 1.0, ptr %p
  %r = fcmp uno float %x, 0.0
  ret i1 %r
}

define i1 @uno_zero_f64(double %x) {
  %r = fcmp uno double %x, 0.0
  ret i1 %r
}

define i1 @ord_negzero_f64(double %x) {
  %r = fcmp ord double -0.0, %x
  ret i1 %r
}

define i1 @uno_finite_f64(double %x) {
  %r = fcmp uno double 1.5, %x
  ret i1 %r
}

define i1 @ord_inf_f64(double %x) {
  %r = fcmp ord double %x, 0x7FF0000000000000
  ret i1 %r
}

define i1 @uno_neginf_f64(double %x) {
  %r = fcmp uno double %x, 0xFFF0000000000000
  ret i1 %r
}

define i1 @ord_qnan_f64(double %x) {
  %r = fcmp ord double %x, 0x7FF8000000000042
  ret i1 %r
}

define i1 @uno_snan_f64(double %x) {
  %r = fcmp uno double 0x7FF0000000000001, %x
  ret i1 %r
}

define i1 @two_inputs_f64(double %x, double %y) {
  %r = fcmp uno double %x, %y
  ret i1 %r
}

define i1 @volatile_nan_f64(ptr %p) {
  %x = load volatile double, ptr %p
  store volatile double 1.0, ptr %p
  %r = fcmp uno double %x, 0.0
  ret i1 %r
}
