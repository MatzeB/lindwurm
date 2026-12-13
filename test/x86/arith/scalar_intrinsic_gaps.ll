target triple = "x86_64-unknown-linux-gnu"

declare i64 @llvm.fptosi.sat.i64.f32(float)
declare i64 @llvm.fptoui.sat.i64.f64(double)
declare i8 @llvm.fptosi.sat.i8.f64(double)
declare i16 @llvm.fptoui.sat.i16.f16(half)
declare i64 @llvm.lrint.i64.f32(float)
declare i64 @llvm.llrint.i64.f64(double)
declare i64 @llvm.lround.i64.f64(double)
declare i64 @llvm.llround.i64.f80(x86_fp80)

define i64 @sat_signed(float %x) {
  %r = call i64 @llvm.fptosi.sat.i64.f32(float %x)
  ret i64 %r
}

define i64 @sat_unsigned(double %x) {
  %r = call i64 @llvm.fptoui.sat.i64.f64(double %x)
  ret i64 %r
}

define i8 @sat_byte(double %x) {
  %r = call i8 @llvm.fptosi.sat.i8.f64(double %x)
  ret i8 %r
}

define i16 @sat_half(float %x) {
  %h = fptrunc float %x to half
  %r = call i16 @llvm.fptoui.sat.i16.f16(half %h)
  ret i16 %r
}

define i64 @round_mode(float %x) {
  %r = call i64 @llvm.lrint.i64.f32(float %x)
  ret i64 %r
}

define i64 @round_mode_avx(double %x) #0 {
  %r = call i64 @llvm.llrint.i64.f64(double %x)
  ret i64 %r
}

define i64 @round_away(double %x) {
  %r = call i64 @llvm.lround.i64.f64(double %x)
  ret i64 %r
}

define i64 @round_extended(double %x) {
  %extended = fpext double %x to x86_fp80
  %r = call i64 @llvm.llround.i64.f80(x86_fp80 %extended)
  ret i64 %r
}

attributes #0 = { "target-features"="+avx" }
