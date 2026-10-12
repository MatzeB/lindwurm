; The scalar addend load precedes a packed update. Selection must move the
; scalar FMA up to the read, preserving its ordering even when p and q alias.
declare double @llvm.fmuladd.f64(double, double, double)
declare <2 x double> @llvm.fmuladd.v2f64(<2 x double>, <2 x double>, <2 x double>)

define void @pair(ptr %p, ptr %q, double %a, double %b) "target-features"="+avx,+fma" {
  %old = load double, ptr %p, align 1
  %pair = load <2 x double>, ptr %q, align 1
  %va = insertelement <2 x double> poison, double %a, i32 0
  %aa = shufflevector <2 x double> %va, <2 x double> poison, <2 x i32> zeroinitializer
  %vb = insertelement <2 x double> poison, double %b, i32 0
  %bb = shufflevector <2 x double> %vb, <2 x double> poison, <2 x i32> zeroinitializer
  %packed = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %aa, <2 x double> %bb, <2 x double> %pair)
  store <2 x double> %packed, ptr %q, align 1
  %na = fneg double %a
  %scalar = call double @llvm.fmuladd.f64(double %na, double %b, double %old)
  store double %scalar, ptr %p, align 1
  ret void
}
