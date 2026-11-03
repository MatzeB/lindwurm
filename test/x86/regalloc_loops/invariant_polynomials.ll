; Pressure from two interleaved polynomials spills a carried scale and factors.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare double @llvm.fmuladd.f64(double, double, double)
define double @polynomials(ptr %coefficients, double %numerator, double %denominator, i64 %count) #0 {
entry:
  %scale = fdiv double %numerator, %denominator
  %one.ptr = getelementptr double, ptr %coefficients, i64 0
  %one = load double, ptr %one.ptr, align 8
  %a1.ptr = getelementptr double, ptr %coefficients, i64 1
  %a1 = load double, ptr %a1.ptr, align 8
  %a2.ptr = getelementptr double, ptr %coefficients, i64 2
  %a2 = load double, ptr %a2.ptr, align 8
  %a3.ptr = getelementptr double, ptr %coefficients, i64 3
  %a3 = load double, ptr %a3.ptr, align 8
  %a4.ptr = getelementptr double, ptr %coefficients, i64 4
  %a4 = load double, ptr %a4.ptr, align 8
  %a5.ptr = getelementptr double, ptr %coefficients, i64 5
  %a5 = load double, ptr %a5.ptr, align 8
  %a6.ptr = getelementptr double, ptr %coefficients, i64 6
  %a6 = load double, ptr %a6.ptr, align 8
  %b1.ptr = getelementptr double, ptr %coefficients, i64 7
  %b1 = load double, ptr %b1.ptr, align 8
  %b2.ptr = getelementptr double, ptr %coefficients, i64 8
  %b2 = load double, ptr %b2.ptr, align 8
  %b3.ptr = getelementptr double, ptr %coefficients, i64 9
  %b3 = load double, ptr %b3.ptr, align 8
  %b4.ptr = getelementptr double, ptr %coefficients, i64 10
  %b4 = load double, ptr %b4.ptr, align 8
  %b5.ptr = getelementptr double, ptr %coefficients, i64 11
  %b5 = load double, ptr %b5.ptr, align 8
  %b6.ptr = getelementptr double, ptr %coefficients, i64 12
  %b6 = load double, ptr %b6.ptr, align 8
  br label %loop
loop:
  %i = phi i64 [ 1, %entry ], [ %next, %loop ]
  %sum = phi double [ 0.0, %entry ], [ %sum.2, %loop ]
  %float.0 = sitofp i64 %i to double
  %x.0 = fmul double %float.0, %scale
  %square.0 = fmul double %x.0, %x.0
  %a.0.5 = call double @llvm.fmuladd.f64(double %a6, double %square.0, double %a5)
  %a.0.4 = call double @llvm.fmuladd.f64(double %a.0.5, double %square.0, double %a4)
  %a.0.3 = call double @llvm.fmuladd.f64(double %a.0.4, double %square.0, double %a3)
  %a.0.2 = call double @llvm.fmuladd.f64(double %a.0.3, double %square.0, double %a2)
  %a.0.1 = call double @llvm.fmuladd.f64(double %a.0.2, double %square.0, double %a1)
  %a.0.0 = call double @llvm.fmuladd.f64(double %a.0.1, double %square.0, double %one)
  %ax.0 = fmul double %x.0, %a.0.0
  %b.0.5 = call double @llvm.fmuladd.f64(double %b6, double %square.0, double %b5)
  %b.0.4 = call double @llvm.fmuladd.f64(double %b.0.5, double %square.0, double %b4)
  %b.0.3 = call double @llvm.fmuladd.f64(double %b.0.4, double %square.0, double %b3)
  %b.0.2 = call double @llvm.fmuladd.f64(double %b.0.3, double %square.0, double %b2)
  %b.0.1 = call double @llvm.fmuladd.f64(double %b.0.2, double %square.0, double %b1)
  %b.0.0 = call double @llvm.fmuladd.f64(double %b.0.1, double %square.0, double %one)
  %term.0 = fmul double %ax.0, %b.0.0
  %sum.0 = fadd double %sum, %term.0
  %i.1 = add i64 %i, 1
  %float.1 = sitofp i64 %i.1 to double
  %x.1 = fmul double %float.1, %scale
  %square.1 = fmul double %x.1, %x.1
  %a.1.5 = call double @llvm.fmuladd.f64(double %a6, double %square.1, double %a5)
  %a.1.4 = call double @llvm.fmuladd.f64(double %a.1.5, double %square.1, double %a4)
  %a.1.3 = call double @llvm.fmuladd.f64(double %a.1.4, double %square.1, double %a3)
  %a.1.2 = call double @llvm.fmuladd.f64(double %a.1.3, double %square.1, double %a2)
  %a.1.1 = call double @llvm.fmuladd.f64(double %a.1.2, double %square.1, double %a1)
  %a.1.0 = call double @llvm.fmuladd.f64(double %a.1.1, double %square.1, double %one)
  %ax.1 = fmul double %x.1, %a.1.0
  %b.1.5 = call double @llvm.fmuladd.f64(double %b6, double %square.1, double %b5)
  %b.1.4 = call double @llvm.fmuladd.f64(double %b.1.5, double %square.1, double %b4)
  %b.1.3 = call double @llvm.fmuladd.f64(double %b.1.4, double %square.1, double %b3)
  %b.1.2 = call double @llvm.fmuladd.f64(double %b.1.3, double %square.1, double %b2)
  %b.1.1 = call double @llvm.fmuladd.f64(double %b.1.2, double %square.1, double %b1)
  %b.1.0 = call double @llvm.fmuladd.f64(double %b.1.1, double %square.1, double %one)
  %term.1 = fmul double %ax.1, %b.1.0
  %sum.1 = fadd double %sum.0, %term.1
  %i.2 = add i64 %i, 2
  %float.2 = sitofp i64 %i.2 to double
  %x.2 = fmul double %float.2, %scale
  %square.2 = fmul double %x.2, %x.2
  %a.2.5 = call double @llvm.fmuladd.f64(double %a6, double %square.2, double %a5)
  %a.2.4 = call double @llvm.fmuladd.f64(double %a.2.5, double %square.2, double %a4)
  %a.2.3 = call double @llvm.fmuladd.f64(double %a.2.4, double %square.2, double %a3)
  %a.2.2 = call double @llvm.fmuladd.f64(double %a.2.3, double %square.2, double %a2)
  %a.2.1 = call double @llvm.fmuladd.f64(double %a.2.2, double %square.2, double %a1)
  %a.2.0 = call double @llvm.fmuladd.f64(double %a.2.1, double %square.2, double %one)
  %ax.2 = fmul double %x.2, %a.2.0
  %b.2.5 = call double @llvm.fmuladd.f64(double %b6, double %square.2, double %b5)
  %b.2.4 = call double @llvm.fmuladd.f64(double %b.2.5, double %square.2, double %b4)
  %b.2.3 = call double @llvm.fmuladd.f64(double %b.2.4, double %square.2, double %b3)
  %b.2.2 = call double @llvm.fmuladd.f64(double %b.2.3, double %square.2, double %b2)
  %b.2.1 = call double @llvm.fmuladd.f64(double %b.2.2, double %square.2, double %b1)
  %b.2.0 = call double @llvm.fmuladd.f64(double %b.2.1, double %square.2, double %one)
  %term.2 = fmul double %ax.2, %b.2.0
  %sum.2 = fadd double %sum.1, %term.2
  %next = add i64 %i, 3
  %more = icmp ult i64 %next, %count
  br i1 %more, label %loop, label %exit
exit:
  ret double %sum.2
}
attributes #0 = { "target-cpu"="haswell" }
