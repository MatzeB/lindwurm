; Scalar copysign is three SSE bit operations, as llc selects it: the
; magnitude's sign bit cleared, the other operand's sign bit alone, both
; or'ed together (oggenc).

declare float @llvm.copysign.f32(float, float)
declare double @llvm.copysign.f64(double, double)

define float @copysign_float(float %x, float %y) {
  %r = call float @llvm.copysign.f32(float %x, float %y)
  ret float %r
}

define double @copysign_double(double %x, double %y) {
  %r = call double @llvm.copysign.f64(double %x, double %y)
  ret double %r
}
