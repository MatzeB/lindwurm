; With FMA, negations move out into multiply-add factors (isel/negation.py),
; which vfnmadd absorbs: n-body's force loop scales by the negated mass.

declare double @llvm.fmuladd.f64(double, double, double)
declare <2 x double> @llvm.fmuladd.v2f64(<2 x double>, <2 x double>, <2 x double>)

; -x * y + z is vfnmadd, and so is the negation inside a product.
define double @negated_factor(double %x, double %y, double %z, double %w) #0 {
  %n = fneg double %x
  %p = fmul double %w, %n
  %r = call double @llvm.fmuladd.f64(double %p, double %y, double %z)
  ret double %r
}

; The splat of a negation becomes the negation of the splat, and the product
; with it a negated product: both vfnmadd, the scalar use too.
define void @negated_splat(ptr %v, ptr %d, double %m, double %s, ptr %out) #0 {
  %x = load <2 x double>, ptr %v, align 8
  %dt = load <2 x double>, ptr %d, align 8
  %n = fneg double %m
  %i = insertelement <2 x double> poison, double %n, i64 0
  %splat = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %p = fmul <2 x double> %x, %splat
  %r = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %p, <2 x double> %dt, <2 x double> %x)
  store <2 x double> %r, ptr %out, align 8
  %q = fmul double %s, %n
  %t = call double @llvm.fmuladd.f64(double %q, double %s, double %m)
  %slot = getelementptr i8, ptr %out, i64 16
  store double %t, ptr %slot, align 8
  ret void
}

; A negation that also goes elsewhere stays for that use; the product still
; takes its own, which vfnmadd absorbs.
define double @other_use(double %x, double %y, double %z, ptr %out) #0 {
  %n = fneg double %x
  store double %n, ptr %out, align 8
  %p = fmul double %n, %y
  %r = call double @llvm.fmuladd.f64(double %p, double %y, double %z)
  ret double %r
}

; Without FMA nothing absorbs it: the negation stays a sign flip.
define double @no_fma(double %x, double %y, double %z) {
  %n = fneg double %x
  %p = fmul double %n, %y
  %r = call double @llvm.fmuladd.f64(double %p, double %y, double %z)
  ret double %r
}

attributes #0 = { "target-features"="+avx,+fma" }
