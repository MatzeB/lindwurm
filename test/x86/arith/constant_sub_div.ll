target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; Move the sign of a sole subtracted quotient into its constant divisor.
; No fast-math flags: preserve every non-NaN bit, including signed zero.

define double @sub_div64(double %x) #0 {
  %q = fdiv double %x, 5000.0
  %r = fsub double -2.0, %q
  ret double %r
}

define float @sub_div32(float %x) #0 {
  %q = fdiv float %x, 5000.0
  %r = fsub float -2.0, %q
  ret float %r
}

define double @sub_div_negative(double %x) #0 {
  %q = fdiv double %x, -3.0
  %r = fsub double 2.0, %q
  ret double %r
}

define double @sub_div_zero(double %x) #0 {
  %q = fdiv double %x, 8.0
  %r = fsub double 0x8000000000000000, %q
  ret double %r
}

define double @sub_div_sse(double %x) #1 {
  %q = fdiv double %x, 5000.0
  %r = fsub double -2.0, %q
  ret double %r
}

define double @sub_div_zero_divisor(double %x) #0 {
  %q = fdiv double %x, 0.0
  %r = fsub double -2.0, %q
  ret double %r
}

define double @sub_div_inf(double %x) #0 {
  %q = fdiv double %x, 8.0
  %r = fsub double 0x7FF0000000000000, %q
  ret double %r
}

; Other readers must keep the original quotient.
define double @sub_div_shared(double %x, ptr %out) #0 {
  %q = fdiv double %x, 5000.0
  store volatile double %q, ptr %out
  %r = fsub double -2.0, %q
  ret double %r
}

; Variables and vectors stay unchanged.
define double @sub_div_variable(double %x, double %k, double %c) #0 {
  %q = fdiv double %x, %k
  %r = fsub double %c, %q
  ret double %r
}

define <2 x double> @sub_div_vector(<2 x double> %x) #0 {
  %q = fdiv <2 x double> %x, <double 5000.0, double 5000.0>
  %r = fsub <2 x double> <double -2.0, double -2.0>, %q
  ret <2 x double> %r
}

; Finite numerators can overflow the quotient after changing its sign.
define double @sub_div_overflow64(double %x) #0 {
  %q = fdiv double %x, 0.125
  %r = fsub double -2.0, %q
  ret double %r
}

define float @sub_div_overflow32(float %x) #0 {
  %q = fdiv float %x, 0.125
  %r = fsub float -2.0, %q
  ret float %r
}

attributes #0 = { "target-features"="+avx" }
attributes #1 = { "target-features"="-avx" }
