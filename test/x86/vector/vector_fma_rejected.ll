; llvm.fma needs a single rounding: unlike llvm.fmuladd it must not become a
; multiply and an add. Scalar llvm.fma has no lowering yet, so a vector one
; the policy scalarizes is rejected at selection.

define void @fma_v2f64(ptr %a, ptr %o) {
  %x = load <2 x double>, ptr %a, align 8
  %r = call <2 x double> @llvm.fma.v2f64(<2 x double> %x, <2 x double> %x, <2 x double> %x)
  store <2 x double> %r, ptr %o, align 8
  ret void
}

declare <2 x double> @llvm.fma.v2f64(<2 x double>, <2 x double>, <2 x double>)
