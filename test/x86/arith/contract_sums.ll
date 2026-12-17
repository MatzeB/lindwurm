; Products and sums that `contract` lets become fused multiply-adds, and those
; that stay apart (isel/contraction.py).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define float @sum(float %a, float %b, float %c) #0 {
  %m = fmul contract float %a, %b
  %r = fadd contract float %m, %c
  ret float %r
}
define float @minus_addend(float %a, float %b, float %c) #0 {
  %m = fmul contract float %a, %b
  %r = fsub contract float %m, %c
  ret float %r
}
define <4 x double> @minus_product_v4f64(<4 x double> %a, <4 x double> %b, <4 x double> %c) #0 {
  %m = fmul contract <4 x double> %a, %b
  %r = fsub contract <4 x double> %c, %m
  ret <4 x double> %r
}
define double @minus_both(double %a, double %b, double %c) #0 {
  %m = fmul contract double %a, %b
  %n = fneg double %m
  %r = fsub contract double %n, %c
  ret double %r
}
define double @negated(double %a, double %b, double %c) #0 {
  %m = fmul contract double %a, %b
  %r = fadd contract nsz double %m, %c
  %n = fneg nsz double %r
  ret double %n
}
define double @negated_signed_zero(double %a, double %b, double %c) #0 {
  %m = fmul contract double %a, %b
  %r = fadd contract double %m, %c
  %n = fneg double %r
  ret double %n
}
define double @product_without_contract(double %a, double %b, double %c) #0 {
  %m = fmul double %a, %b
  %r = fadd contract double %m, %c
  ret double %r
}
define { double, double } @shared_by_sums(double %a, double %b, double %c, double %d) #0 {
  %m = fmul contract double %a, %b
  %r = fadd contract double %m, %c
  %s = fsub contract double %d, %m
  %x = insertvalue { double, double } poison, double %r, 0
  %y = insertvalue { double, double } %x, double %s, 1
  ret { double, double } %y
}
define { double, double } @shared_with_result(double %a, double %b, double %c) #0 {
  %m = fmul contract double %a, %b
  %r = fadd contract double %m, %c
  %x = insertvalue { double, double } poison, double %r, 0
  %y = insertvalue { double, double } %x, double %m, 1
  ret { double, double } %y
}
define double @chain(double %a, double %b, double %c, double %d, double %e) #0 {
  %m = fmul fast double %a, %b
  %n = fmul fast double %c, %d
  %s = fadd fast double %m, %n
  %r = fadd fast double %s, %e
  ret double %r
}
define double @chain_subtracted(double %a, double %b, double %c, double %d, double %e) #0 {
  %m = fmul fast double %a, %b
  %n = fmul fast double %c, %d
  %s = fsub fast double %m, %n
  %r = fsub fast double %e, %s
  ret double %r
}
define <2 x float> @sum_v2f32(<2 x float> %a, <2 x float> %b, <2 x float> %c) #0 {
  %m = fmul contract <2 x float> %a, %b
  %r = fadd contract <2 x float> %m, %c
  ret <2 x float> %r
}
define <16 x float> @sum_v16f32(<16 x float> %a, <16 x float> %b, <16 x float> %c) #0 {
  %m = fmul contract <16 x float> %a, %b
  %r = fadd contract <16 x float> %m, %c
  ret <16 x float> %r
}
define float @memory(ptr %a, float %b, ptr %c) #0 {
  %x = load float, ptr %a
  %z = load float, ptr %c
  %m = fmul contract float %x, %b
  %r = fadd contract float %m, %z
  ret float %r
}
define half @sum_half(half %a, half %b, half %c) #0 {
  %m = fmul contract half %a, %b
  %r = fadd contract half %m, %c
  ret half %r
}
define x86_fp80 @sum_fp80(x86_fp80 %a, x86_fp80 %b, x86_fp80 %c) #0 {
  %m = fmul contract x86_fp80 %a, %b
  %r = fadd contract x86_fp80 %m, %c
  ret x86_fp80 %r
}
define double @without_fma(double %a, double %b, double %c) #1 {
  %m = fmul contract double %a, %b
  %r = fadd contract double %m, %c
  ret double %r
}
define double @sum_without_contract(double %a, double %b, double %c) #0 {
  %m = fmul contract double %a, %b
  %r = fadd reassoc nnan ninf nsz arcp afn double %m, %c
  ret double %r
}
define double @chain_signed_zero(double %a, double %b, double %c, double %d, double %e) #0 {
  %m = fmul reassoc contract double %a, %b
  %n = fmul reassoc contract double %c, %d
  %s = fadd reassoc contract double %m, %n
  %r = fsub reassoc contract double %e, %s
  ret double %r
}
define double @doubled(double %a, double %b) #0 {
  %m = fmul contract double %a, %b
  %r = fadd contract double %m, %m
  ret double %r
}
attributes #0 = { nounwind "target-cpu"="haswell" }
attributes #1 = { nounwind "target-cpu"="x86-64" }
