; Floating-point constants come from a constant pool of the function
; (fp_constant_address() in x86/isel/__init__.py). Where an instruction takes a
; memory operand the constant is folded into it; the bound of the `olt`,
; which has to be the first operand of `ucomisd`, is a load that needs no
; state, which the allocator recreates after the call instead of spilling
; it. +0.0 is a zeroing idiom. constant_pool_check.ll runs it.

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
  %more = icmp ne i64 %i.next, %n
  %small = fcmp olt double %acc.next, 1.0e6
  %continue = and i1 %more, %small
  br i1 %continue, label %loop, label %exit

exit:
  ret double %acc.next
}

; Another function has constants of its own, one of them the same value.
define float @scale(float %x) {
  %r = fmul float %x, 0.5
  %s = fadd float %r, 3.0
  ret float %s
}
