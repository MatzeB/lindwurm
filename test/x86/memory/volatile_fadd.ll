target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; Fold only a sole scalar add, retaining the original read and state.

define float @volatile_add_f32(ptr %p, float %x) {
  %v = load volatile float, ptr %p
  %r = fadd float %x, %v
  ret float %r
}

define float @volatile_add_constant_f32(ptr %p) {
  %v = load volatile float, ptr %p
  %r = fadd float 1.5, %v
  ret float %r
}

define float @volatile_add_overwrite_f32(ptr %p, float %x) {
  %v = load volatile float, ptr %p
  store volatile float 99.0, ptr %p
  %r = fadd float %v, %x
  ret float %r
}

define float @volatile_add_dependent_f32(ptr %p, ptr %q) {
  %v = load volatile float, ptr %p
  store volatile float 99.0, ptr %p
  %w = load volatile float, ptr %q
  %r = fadd float %v, %w
  ret float %r
}

define float @volatile_add_shared_f32(ptr %p, float %x, ptr %out) {
  %v = load volatile float, ptr %p
  %r = fadd float %x, %v
  store volatile float %v, ptr %out
  ret float %r
}

define float @volatile_add_branch_f32(ptr %p, float %x, i1 %take) {
  %v = load volatile float, ptr %p
  br i1 %take, label %yes, label %no
yes:
  %r = fadd float %x, %v
  ret float %r
no:
  ret float %x
}

define double @volatile_add_f64(ptr %p, double %x) {
  %v = load volatile double, ptr %p
  %r = fadd double %x, %v
  ret double %r
}

define double @volatile_add_constant_f64(ptr %p) {
  %v = load volatile double, ptr %p
  %r = fadd double 1.5, %v
  ret double %r
}

define double @volatile_add_overwrite_f64(ptr %p, double %x) {
  %v = load volatile double, ptr %p
  store volatile double 99.0, ptr %p
  %r = fadd double %v, %x
  ret double %r
}

define double @volatile_add_dependent_f64(ptr %p, ptr %q) {
  %v = load volatile double, ptr %p
  store volatile double 99.0, ptr %p
  %w = load volatile double, ptr %q
  %r = fadd double %v, %w
  ret double %r
}

define double @volatile_add_shared_f64(ptr %p, double %x, ptr %out) {
  %v = load volatile double, ptr %p
  %r = fadd double %x, %v
  store volatile double %v, ptr %out
  ret double %r
}

define double @volatile_add_branch_f64(ptr %p, double %x, i1 %take) {
  %v = load volatile double, ptr %p
  br i1 %take, label %yes, label %no
yes:
  %r = fadd double %x, %v
  ret double %r
no:
  ret double %x
}

define double @atomic_bits_add(ptr %p, double %x) {
  %bits = load atomic i64, ptr %p acquire, align 8
  %v = bitcast i64 %bits to double
  %r = fadd double %x, %v
  ret double %r
}
