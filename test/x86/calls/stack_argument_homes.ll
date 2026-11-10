; Functions with arguments on the stack, for --x86-stack-argument-homes: an
; argument is loaded from its incoming slot where it is needed, recreated
; from there after a call and read by an instruction straight from the slot,
; never stored into a slot of the function's own. stack_argument_homes_check.ll
; calls them.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @clobber()

; Each stack argument is read once: by the instruction, from its slot.
define i64 @once(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) {
  %s = add i64 %a, %g
  %t = sub i64 %s, %h
  ret i64 %t
}

; Read after calls that clobber every register they could be in.
define i64 @across(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) {
  call void @clobber()
  %s = add i64 %g, %h
  call void @clobber()
  %t = mul i64 %s, %g
  %u = add i64 %t, %h
  ret i64 %u
}

; Needed on one path only: the other loads nothing.
define i64 @rare(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) {
  %zero = icmp eq i64 %a, 0
  br i1 %zero, label %cold, label %hot, !prof !0
hot:
  ret i64 %b
cold:
  %s = mul i64 %g, %h
  ret i64 %s
}

; A 32-bit read of the slot of an i32 argument, whose upper half the caller
; leaves undefined.
define i32 @narrow(i32 %a, i32 %b, i32 %c, i32 %d, i32 %e, i32 %f, i32 %g, i32 %h) {
  %s = add i32 %a, %g
  %t = xor i32 %s, %h
  ret i32 %t
}

; Doubles beyond the eight in registers.
define double @floating(double %x0, double %x1, double %x2, double %x3, double %x4, double %x5, double %x6, double %x7, double %x8, double %x9) {
  call void @clobber()
  %s = fadd double %x8, %x9
  %t = fmul double %s, %x8
  ret double %t
}

; Read on every round of a loop with a call in it.
define i64 @rounds(i64 %n, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %add, %loop ]
  call void @clobber()
  %scaled = mul i64 %i, %g
  %term = add i64 %scaled, %h
  %add = add i64 %sum, %term
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %add
}

!0 = !{!"branch_weights", i32 1, i32 1000}
