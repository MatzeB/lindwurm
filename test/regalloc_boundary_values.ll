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

; Loop cleanup drops an unused live-through register. Both successors of the
; branch after the loop need it again in the same argument register.
declare i64 @take_left(i64)
declare i64 @take_right(i64)

define i64 @sibling_restores(i64 %value, i32 %n, i1 %which) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %body]
  %again = icmp ult i32 %i, %n
  br i1 %again, label %body, label %after
body:
  call void @boundary_clobber()
  %next = add i32 %i, 1
  br label %loop
after:
  br i1 %which, label %left, label %right
left:
  %l = call i64 @take_left(i64 %value)
  ret i64 %l
right:
  %r = call i64 @take_right(i64 %value)
  ret i64 %r
}
