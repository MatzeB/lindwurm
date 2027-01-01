target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; llvm.modf, llvm.frexp and llvm.sincos of float and double, each result
; folded into one bit pattern, against their llc copies.

define i64 @modf_d(double %x) {
  %r = call { double, double } @llvm.modf.f64(double %x)
  %f = extractvalue { double, double } %r, 0
  %i = extractvalue { double, double } %r, 1
  %fb = bitcast double %f to i64
  %ib = bitcast double %i to i64
  %s = shl i64 %ib, 1
  %x2 = xor i64 %fb, %s
  %h = lshr i64 %ib, 63
  %r2 = xor i64 %x2, %h
  ret i64 %r2
}

define i64 @modf_s(float %x, ptr %p) {
  %r = call { float, float } @llvm.modf.f32(float %x)
  %f = extractvalue { float, float } %r, 0
  %i = extractvalue { float, float } %r, 1
  store float %i, ptr %p
  %fb = bitcast float %f to i32
  %ib = bitcast float %i to i32
  %fz = zext i32 %fb to i64
  %iz = zext i32 %ib to i64
  %is = shl i64 %iz, 32
  %o = or i64 %fz, %is
  ret i64 %o
}

define i64 @frexp_d(double %x, ptr %p) {
  %r = call { double, i32 } @llvm.frexp.f64.i32(double %x)
  %m = extractvalue { double, i32 } %r, 0
  %e = extractvalue { double, i32 } %r, 1
  store i32 %e, ptr %p
  %mb = bitcast double %m to i64
  ret i64 %mb
}

define i64 @frexp_s(float %x) {
  %r = call { float, i32 } @llvm.frexp.f32.i32(float %x)
  %m = extractvalue { float, i32 } %r, 0
  %e = extractvalue { float, i32 } %r, 1
  %mb = bitcast float %m to i32
  %mz = zext i32 %mb to i64
  %ez = zext i32 %e to i64
  %es = shl i64 %ez, 32
  %o = or i64 %mz, %es
  ret i64 %o
}

define i64 @sincos_d(double %x) {
  %r = call { double, double } @llvm.sincos.f64(double %x)
  %s = extractvalue { double, double } %r, 0
  %c = extractvalue { double, double } %r, 1
  %sb = bitcast double %s to i64
  %cb = bitcast double %c to i64
  %cr = call i64 @llvm.fshl.i64(i64 %cb, i64 %cb, i64 17)
  %o = xor i64 %sb, %cr
  ret i64 %o
}

define i64 @sincos_s(float %x) {
  %r = call { float, float } @llvm.sincos.f32(float %x)
  %s = extractvalue { float, float } %r, 0
  %c = extractvalue { float, float } %r, 1
  %sb = bitcast float %s to i32
  %cb = bitcast float %c to i32
  %sz = zext i32 %sb to i64
  %cz = zext i32 %cb to i64
  %cs = shl i64 %cz, 32
  %o = or i64 %sz, %cs
  ret i64 %o
}
