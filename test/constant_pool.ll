; Floating-point constants come from a constant pool of the function: loads
; that need no state, which the allocator recreates after a call instead of
; spilling what it loaded before (fp_constant_address() in x86/isel.py).
; +0.0 is a zeroing idiom. constant_pool_check.ll runs it.

declare void @clobber()

define double @series(i64 %n) {
entry:
  call void @clobber()
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %acc = phi double [ 0.0, %entry ], [ %acc.next, %loop ]
  %scaled = fmul double %acc, 0.5
  %shifted = fadd double %scaled, 1.25
  %f = sitofp i64 %i to double
  %term = fdiv double %f, 3.0
  %acc.next = fadd double %shifted, %term
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret double %acc.next
}

; Another function has constants of its own, one of them the same value.
define float @scale(float %x) {
  %r = fmul float %x, 0.5
  %s = fadd float %r, 3.0
  ret float %s
}
