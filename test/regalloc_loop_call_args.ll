; The loop passes its next coordinates to hypot in XMM0 and XMM1 on every
; round, which the call then clobbers. The constants %cx and %cy arrive in
; XMM0 and XMM1 and are read on every round: they keep those registers at
; the loop entry, since the call's argument registers serve the carried
; values for no longer than one round anyway.
target triple = "x86_64-unknown-linux-gnu"

declare double @hypot(double, double)

define double @loop_call_args(double %cx, double %cy, i32 %n) {
entry:
  br label %loop

loop:
  %x = phi double [ 0.0, %entry ], [ %x.next, %loop ]
  %y = phi double [ 0.0, %entry ], [ %y.next, %loop ]
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %xx = fmul double %x, %x
  %yy = fmul double %y, %y
  %xy = fmul double %x, %y
  %d = fsub double %xx, %yy
  %x.next = fadd double %d, %cx
  %xy2 = fadd double %xy, %xy
  %y.next = fadd double %xy2, %cy
  %h = call double @hypot(double %x.next, double %y.next)
  %small = fcmp olt double %h, 4.0
  %i.next = add i32 %i, 1
  %more = icmp ult i32 %i.next, %n
  %go = and i1 %small, %more
  br i1 %go, label %loop, label %exit

exit:
  ret double %h
}
