; The slow predecessor reloads x for a local use. That definition must also
; reach the join, independently of the original phi selecting y.
@observed = global double 0.0

declare void @boundary_clobber()

define double @boundary_join(double %x, i1 %slow) {
entry:
  br i1 %slow, label %call, label %fast
call:
  call void @boundary_clobber()
  store volatile double %x, ptr @observed
  br label %join
fast:
  br label %join
join:
  %y = phi double [5.0, %call], [2.0, %fast]
  %result = fadd double %x, %y
  ret double %result
}
