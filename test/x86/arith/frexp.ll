target triple = "x86_64-unknown-linux-gnu"

declare { float, i32 } @llvm.frexp.f32.i32(float)
declare { double, i32 } @llvm.frexp.f64.i32(double)
declare { x86_fp80, i32 } @llvm.frexp.f80.i32(x86_fp80)

define float @decompose_float(float %x, ptr %exponent) {
  %parts = call { float, i32 } @llvm.frexp.f32.i32(float %x)
  %fraction = extractvalue { float, i32 } %parts, 0
  %power = extractvalue { float, i32 } %parts, 1
  store i32 %power, ptr %exponent
  ret float %fraction
}

define double @decompose_double(double %x, ptr %exponent) {
  %parts = call { double, i32 } @llvm.frexp.f64.i32(double %x)
  %fraction = extractvalue { double, i32 } %parts, 0
  %power = extractvalue { double, i32 } %parts, 1
  store i32 %power, ptr %exponent
  ret double %fraction
}

define x86_fp80 @decompose_fp80(x86_fp80 %x, ptr %exponent) {
  %parts = call { x86_fp80, i32 } @llvm.frexp.f80.i32(x86_fp80 %x)
  %fraction = extractvalue { x86_fp80, i32 } %parts, 0
  %power = extractvalue { x86_fp80, i32 } %parts, 1
  store i32 %power, ptr %exponent
  ret x86_fp80 %fraction
}
