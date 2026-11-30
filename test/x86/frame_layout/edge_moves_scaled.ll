; For edge_moves_scaled_asm.mi: a square root unrolled three times, each
; step's test leaving for a join that wants the step's value, inside a loop
; the profile runs a billion times per entry, far above the frequency clamp.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare double @llvm.fabs.f64(double)

define double @roots(ptr %a, i64 %n) !prof !0 {
entry:
  br label %outer

outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %join ]
  %sum = phi double [ 0.0, %entry ], [ %sum.next, %join ]
  %p = getelementptr inbounds double, ptr %a, i64 %i
  %v = load double, ptr %p, align 8
  br label %step

step:
  %x = phi double [ %v, %outer ], [ %x3, %again ]
  %k = phi i32 [ 0, %outer ], [ %k.next, %again ]
  %d1 = fdiv double %v, %x
  %s1 = fadd double %d1, %x
  %x1 = fmul double %s1, 5.000000e-01
  %e1 = fsub double %x1, %x
  %a1 = call double @llvm.fabs.f64(double %e1)
  %c1 = fcmp ogt double %a1, 1.000000e-12
  br i1 %c1, label %step2, label %join, !prof !1

step2:
  %d2 = fdiv double %v, %x1
  %s2 = fadd double %d2, %x1
  %x2 = fmul double %s2, 5.000000e-01
  %e2 = fsub double %x2, %x1
  %a2 = call double @llvm.fabs.f64(double %e2)
  %c2 = fcmp ogt double %a2, 1.000000e-12
  br i1 %c2, label %step3, label %join, !prof !1

step3:
  %d3 = fdiv double %v, %x2
  %s3 = fadd double %d3, %x2
  %x3 = fmul double %s3, 5.000000e-01
  %e3 = fsub double %x3, %x2
  %a3 = call double @llvm.fabs.f64(double %e3)
  %c3 = fcmp ogt double %a3, 1.000000e-12
  br i1 %c3, label %again, label %join, !prof !1

again:
  %k.next = add i32 %k, 1
  %more = icmp slt i32 %k.next, 100
  br i1 %more, label %step, label %join, !prof !2

join:
  %r = phi double [ %x1, %step ], [ %x2, %step2 ], [ %x3, %step3 ], [ %x3, %again ]
  %sum.next = fadd double %sum, %r
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %outer, !prof !3

exit:
  ret double %sum.next
}

!0 = !{!"function_entry_count", i64 1}
!1 = !{!"branch_weights", i32 850000000, i32 150000000}
!2 = !{!"branch_weights", i32 1, i32 1000}
!3 = !{!"branch_weights", i32 1, i32 1000000000}
