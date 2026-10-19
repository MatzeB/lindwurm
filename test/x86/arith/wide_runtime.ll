target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i128 @wide_udiv(i128 %a, i128 %b) {
  %r = udiv i128 %a, %b
  ret i128 %r
}

define i128 @wide_urem(i128 %a, i128 %b) {
  %r = urem i128 %a, %b
  ret i128 %r
}

define i128 @wide_sdiv(i128 %a, i128 %b) {
  %r = sdiv i128 %a, %b
  ret i128 %r
}

define i128 @wide_srem(i128 %a, i128 %b) {
  %r = srem i128 %a, %b
  ret i128 %r
}

define float @wide_sitofp32(i128 %a) {
  %r = sitofp i128 %a to float
  ret float %r
}

define double @wide_sitofp64(i128 %a) {
  %r = sitofp i128 %a to double
  ret double %r
}

define float @wide_uitofp32(i128 %a) {
  %r = uitofp i128 %a to float
  ret float %r
}

define double @wide_uitofp64(i128 %a) {
  %r = uitofp i128 %a to double
  ret double %r
}

define i128 @wide_fptosi32(float %a) {
  %r = fptosi float %a to i128
  ret i128 %r
}

define i128 @wide_fptosi64(double %a) {
  %r = fptosi double %a to i128
  ret i128 %r
}

define i128 @wide_fptoui32(float %a) {
  %r = fptoui float %a to i128
  ret i128 %r
}

define i128 @wide_fptoui64(double %a) {
  %r = fptoui double %a to i128
  ret i128 %r
}

define i128 @wide_div_effects(i128 %a, ptr %p) {
  %b = load i128, ptr %p, align 16
  %q = sdiv i128 %a, %b
  store i128 %q, ptr %p, align 16
  %r = srem i128 %a, %b
  %v = add i128 %q, %r
  ret i128 %v
}

define void @wide_unused_div(i128 %a, i128 %b, ptr %p) {
  store i64 1, ptr %p
  %ignored = udiv i128 %a, %b
  store i64 2, ptr %p
  ret void
}
