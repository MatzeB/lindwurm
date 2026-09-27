; Conversions between floating point and integers narrower than 32 bits go
; through a 32-bit register, as in LLVM: every narrow value, unsigned too,
; is an i32, extended first on the way in.

define i8 @fptosi_i8(double %x) {
  %r = fptosi double %x to i8
  ret i8 %r
}
define i16 @fptoui_i16(float %x) {
  %r = fptoui float %x to i16
  ret i16 %r
}
define double @sitofp_i8(i8 %x) {
  %r = sitofp i8 %x to double
  ret double %r
}
define float @uitofp_i16(i16 %x) {
  %r = uitofp i16 %x to float
  ret float %r
}
define double @uitofp_i1(i1 %x) {
  %r = uitofp i1 %x to double
  ret double %r
}
define double @sitofp_i1(i1 %x) {
  %r = sitofp i1 %x to double
  ret double %r
}
