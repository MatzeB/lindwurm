; Mask PHIs of an any-of reduction (FreeBench neural): mask lowering adds
; the PHIs of the new masks before it feeds their edges, and the `or` it
; builds meanwhile is asked of the simplifier, which must not thread over
; such a PHI (phi_block() in isel/simplify/context.py;
; mask_phi_reduction_asm.mi).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i1 @any_nonzero(ptr %p, ptr %q, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %m0 = phi <8 x i1> [zeroinitializer, %entry], [%m0.next, %loop]
  %m1 = phi <8 x i1> [zeroinitializer, %entry], [%m1.next, %loop]
  %a = getelementptr float, ptr %p, i64 %i
  %b = getelementptr float, ptr %q, i64 %i
  %va = load <8 x float>, ptr %a
  %vb = load <8 x float>, ptr %b
  %c0 = fcmp une <8 x float> %va, zeroinitializer
  %c1 = fcmp une <8 x float> %vb, zeroinitializer
  %m0.next = or <8 x i1> %m0, %c0
  %m1.next = or <8 x i1> %m1, %c1
  %next = add i64 %i, 8
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  %any = or <8 x i1> %m1.next, %m0.next
  %bits = bitcast <8 x i1> %any to i8
  %r = icmp ne i8 %bits, 0
  ret i1 %r
}
