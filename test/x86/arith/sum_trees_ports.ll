; A loop whose carried chain of sums is as long as the additions of its block
; take on the pipes of the tuning CPU (isel/sum_trees.py). Haswell adds on one
; pipe: nine additions take nine cycles, as long as the chain, and it stays.
; Tuned for Zen 4, which adds on two, it becomes a tree.
define void @one_pipe(ptr %p, ptr %q, ptr %r, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %j, %loop ]
  %s = phi double [ 0.0, %entry ], [ %c2, %loop ]
  %a = getelementptr [3 x double], ptr %p, i64 %i
  %a1 = getelementptr double, ptr %a, i64 1
  %a2 = getelementptr double, ptr %a, i64 2
  %x0 = load double, ptr %a
  %x1 = load double, ptr %a1
  %x2 = load double, ptr %a2
  %y0 = fmul double %x0, %x0
  %y1 = fmul double %x1, %x1
  %y2 = fmul double %x2, %x2
  %c0 = fadd reassoc nsz double %s, %y0
  %c1 = fadd reassoc nsz double %c0, %y1
  %c2 = fadd reassoc nsz double %c1, %y2
  %u0 = fadd double %x0, %x1
  %u1 = fadd double %u0, %x2
  %u2 = fadd double %u1, %y0
  %u3 = fadd double %u2, %y1
  %u4 = fadd double %u3, %y2
  %u5 = fadd double %u4, %x0
  %b = getelementptr double, ptr %q, i64 %i
  store double %u5, ptr %b
  %j = add i64 %i, 1
  %e = icmp eq i64 %j, %n
  br i1 %e, label %exit, label %loop
exit:
  store double %c2, ptr %r
  ret void
}
define void @two_pipes(ptr %p, ptr %q, ptr %r, i64 %n) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %j, %loop ]
  %s = phi double [ 0.0, %entry ], [ %c2, %loop ]
  %a = getelementptr [3 x double], ptr %p, i64 %i
  %a1 = getelementptr double, ptr %a, i64 1
  %a2 = getelementptr double, ptr %a, i64 2
  %x0 = load double, ptr %a
  %x1 = load double, ptr %a1
  %x2 = load double, ptr %a2
  %y0 = fmul double %x0, %x0
  %y1 = fmul double %x1, %x1
  %y2 = fmul double %x2, %x2
  %c0 = fadd reassoc nsz double %s, %y0
  %c1 = fadd reassoc nsz double %c0, %y1
  %c2 = fadd reassoc nsz double %c1, %y2
  %u0 = fadd double %x0, %x1
  %u1 = fadd double %u0, %x2
  %u2 = fadd double %u1, %y0
  %u3 = fadd double %u2, %y1
  %u4 = fadd double %u3, %y2
  %u5 = fadd double %u4, %x0
  %b = getelementptr double, ptr %q, i64 %i
  store double %u5, ptr %b
  %j = add i64 %i, 1
  %e = icmp eq i64 %j, %n
  br i1 %e, label %exit, label %loop
exit:
  store double %c2, ptr %r
  ret void
}
attributes #0 = { nounwind "target-cpu"="haswell" }
attributes #1 = { nounwind "target-cpu"="haswell" "tune-cpu"="znver4" }
