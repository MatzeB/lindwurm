; Chains of sums and products that become trees, and those that stay
; (isel/sum_trees.py).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define float @sum4(float %a0, float %a1, float %a2, float %a3) #0 {
  %c0 = fadd reassoc nsz float %a0, %a1
  %c1 = fadd reassoc nsz float %c0, %a2
  %c2 = fadd reassoc nsz float %c1, %a3
  ret float %c2
}
define double @sum8(double %a0, double %a1, double %a2, double %a3, double %a4, double %a5, double %a6, double %a7) #0 {
  %c0 = fadd fast double %a0, %a1
  %c1 = fadd fast double %c0, %a2
  %c2 = fadd fast double %c1, %a3
  %c3 = fadd fast double %c2, %a4
  %c4 = fadd fast double %c3, %a5
  %c5 = fadd fast double %c4, %a6
  %c6 = fadd fast double %c5, %a7
  ret double %c6
}
define <4 x double> @product5(<4 x double> %a0, <4 x double> %a1, <4 x double> %a2, <4 x double> %a3, <4 x double> %a4) #0 {
  %c0 = fmul reassoc nsz <4 x double> %a0, %a1
  %c1 = fmul reassoc nsz <4 x double> %c0, %a2
  %c2 = fmul reassoc nsz <4 x double> %c1, %a3
  %c3 = fmul reassoc nsz <4 x double> %c2, %a4
  ret <4 x double> %c3
}
define float @without_nsz(float %a0, float %a1, float %a2, float %a3) #0 {
  %c0 = fadd reassoc float %a0, %a1
  %c1 = fadd reassoc float %c0, %a2
  %c2 = fadd reassoc float %c1, %a3
  ret float %c2
}
define double @late_operand(double %a0, double %a1, double %a2, double %a3) #0 {
  %d = fdiv double %a0, %a1
  %c0 = fadd reassoc nsz double %d, %a1
  %c1 = fadd reassoc nsz double %c0, %a2
  %c2 = fadd reassoc nsz double %c1, %a3
  ret double %c2
}
define double @loads(ptr %p) #0 {
  %p0 = getelementptr double, ptr %p, i64 0
  %l0 = load double, ptr %p0
  %p1 = getelementptr double, ptr %p, i64 1
  %l1 = load double, ptr %p1
  %p2 = getelementptr double, ptr %p, i64 2
  %l2 = load double, ptr %p2
  %p3 = getelementptr double, ptr %p, i64 3
  %l3 = load double, ptr %p3
  %c0 = fadd reassoc nsz double %l0, %l1
  %c1 = fadd reassoc nsz double %c0, %l2
  %c2 = fadd reassoc nsz double %c1, %l3
  ret double %c2
}
define double @carried(ptr %p, ptr %q, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %j, %loop ]
  %s = phi double [ 0.0, %entry ], [ %c2, %loop ]
  %a = getelementptr [4 x double], ptr %p, i64 %i
  %x0 = load double, ptr %a
  %y0 = fdiv double %x0, 3.0
  %y1 = fmul double %x0, %x0
  %y2 = fmul double %x0, 5.0
  %c0 = fadd reassoc nsz double %s, %y0
  %c1 = fadd reassoc nsz double %c0, %y1
  %c2 = fadd reassoc nsz double %c1, %y2
  %j = add i64 %i, 1
  %e = icmp eq i64 %j, %n
  br i1 %e, label %exit, label %loop
exit:
  ret double %c2
}
define double @shared_link(double %a0, double %a1, double %a2, double %a3, ptr %p) #0 {
  %c0 = fadd reassoc nsz double %a0, %a1
  %c1 = fadd reassoc nsz double %c0, %a2
  store double %c1, ptr %p
  %c2 = fadd reassoc nsz double %c1, %a3
  ret double %c2
}
attributes #0 = { nounwind "target-cpu"="haswell" }
