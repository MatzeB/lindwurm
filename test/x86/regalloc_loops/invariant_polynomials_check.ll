; Exact dyadic inputs expose corruption of a carried scale or spilled factors.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@source = private global double 1.0
@restores.message = private constant [25 x i8] c"independent call reloads\00"
@coefficients = global [13 x double] [double 1.0, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0, double 0.0]
@message = private constant [29 x i8] c"carried polynomial invariant\00"
declare double @polynomials(ptr, double, double, i64)
declare double @independent_restores(ptr, double)
declare i32 @puts(ptr)
define double @perturb(ptr %source, double %argument) {
entry:
  store double 42.0, ptr %source
  %twice = fmul double %argument, 2.0
  %result = fadd double %twice, 1.0
  ret double %result
}
define i32 @check(i1 %correct, ptr %name) {
entry:
  br i1 %correct, label %good, label %bad
bad:
  %ignored = call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}
define i32 @main() {
entry:
  %first = call double @polynomials(ptr @coefficients, double 1.0, double 4.0, i64 10)
  %first.ok = fcmp oeq double %first, 11.25
  %first.failed = call i32 @check(i1 %first.ok, ptr @message)
  ; Make the first polynomial 1 + x^2, and change the scale on reentry.
  %a1 = getelementptr [13 x double], ptr @coefficients, i64 0, i64 1
  store double 1.0, ptr %a1
  %second = call double @polynomials(ptr @coefficients, double 1.0, double 2.0, i64 7)
  ; Sum (i/2) * (1 + i*i/4) for i = 1..6 = 65.625.
  %second.ok = fcmp oeq double %second, 65.625
  %second.failed = call i32 @check(i1 %second.ok, ptr @message)
  %failed = add i32 %first.failed, %second.failed
  %restored = call double @independent_restores(ptr @source, double 2.0)
  %restored.ok = fcmp oeq double %restored, 14.0
  %restored.failed = call i32 @check(i1 %restored.ok, ptr @restores.message)
  %all.failed = add i32 %failed, %restored.failed
  ret i32 %all.failed
}
