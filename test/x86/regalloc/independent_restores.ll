; A later read cannot share a restore across a second call's vector clobbers.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare double @perturb(ptr, double)
define double @independent_restores(ptr %source, double %argument) {
entry:
  %original = load double, ptr %source, align 8
  %first = call double @perturb(ptr %source, double %argument)
  %sum = fadd double %first, %original
  %second = call double @perturb(ptr %source, double %sum)
  %result = fadd double %second, %original
  ret double %result
}
