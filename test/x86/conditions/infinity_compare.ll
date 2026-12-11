; Comparisons of a magnitude with infinity, as C's isinf() and isfinite()
; give them, become integer tests of the bits without the sign, as LLVM's
; SimplifySetCC() makes them IS_FPCLASS tests (isel/expand.py,
; expand_infinity_compare()). An `and` of a floating-point comparison with
; another part splits into two branches: a floating-point comparison costs
; more than the branch around it (x86/isel/branch_conditions.py).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare double @llvm.fabs.f64(double)
declare float @llvm.fabs.f32(float)
declare void @fail()

define i32 @isinf_f64(double %x) {
  %a = call double @llvm.fabs.f64(double %x)
  %c = fcmp oeq double %a, 0x7FF0000000000000
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @not_isinf_f32(float %x) {
  %a = call float @llvm.fabs.f32(float %x)
  %c = fcmp une float %a, 0x7FF0000000000000
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @isfinite_f64(double %x) {
  %a = call double @llvm.fabs.f64(double %x)
  %c = fcmp one double %a, 0x7FF0000000000000
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @inf_or_nan_f32(float %x) {
  %a = call float @llvm.fabs.f32(float %x)
  %c = fcmp ueq float %a, 0x7FF0000000000000
  %r = zext i1 %c to i32
  ret i32 %r
}

; Not a magnitude: stays a floating-point comparison.
define i32 @plus_inf_f64(double %x) {
  %c = fcmp oeq double %x, 0x7FF0000000000000
  %r = zext i1 %c to i32
  ret i32 %r
}

; folly::tryTo<float>(double): !isinf(x) && fabs(x) > FLT_MAX, two branches.
define float @narrow(double %x) {
  %a = call double @llvm.fabs.f64(double %x)
  %finite = fcmp une double %a, 0x7FF0000000000000
  %big = fcmp ogt double %a, 0x47EFFFFFE0000000
  %both = and i1 %finite, %big
  br i1 %both, label %overflow, label %done

overflow:
  call void @fail()
  br label %done

done:
  %f = fptrunc double %x to float
  ret float %f
}
