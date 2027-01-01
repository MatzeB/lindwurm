; Pool constants that register allocation reads from memory rather than
; recreating in a register (regalloc/regalloc.py, doc/regalloc_operations.md "Reading
; a constant from memory"): a rematerialization that ends up with one
; reader becomes its memory operand (_fold_allocated_constants()), and a
; loop constant the loop has no room for is read from memory by the loop
; (carry_loop_invariants()). constant_folds_asm.mi holds the assembly,
; cg.constant_folds.t runs constant_folds_check.ll.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @tick()

; The call clobbers every XMM register: the constant is read after it in
; each round, `paddd .Lconst(%rip)`, not loaded into a register first.
define void @after_call(ptr %p, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %a = getelementptr <4 x i32>, ptr %p, i64 %i
  call void @tick()
  %v = load <4 x i32>, ptr %a
  %x = mul <4 x i32> %v, %v
  %w = add <4 x i32> %x, <i32 1, i32 2, i32 3, i32 4>
  store <4 x i32> %w, ptr %a
  %i1 = add i64 %i, 1
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %exit
exit:
  ret void
}

; The same for a scalar constant: `subsd .Lconst(%rip)` after the call.
define double @scalar_after_call(ptr %p, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %s = phi double [ 0.0, %entry ], [ %s1, %loop ]
  %a = getelementptr double, ptr %p, i64 %i
  call void @tick()
  %v = load double, ptr %a
  %m = fsub double %v, 2.5
  %s1 = fadd double %s, %m
  %i1 = add i64 %i, 1
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %exit
exit:
  ret double %s1
}

; Nine constants and the loop's own values need more than the sixteen XMM
; registers: those the loop has no room for are read from memory where
; they are used, rather than recreated on the back edge for every round.
define void @pressure(ptr %p, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %a = getelementptr [8 x <4 x float>], ptr %p, i64 %i
  %a0 = getelementptr <4 x float>, ptr %a, i64 0
  %v0 = load <4 x float>, ptr %a0
  %a1 = getelementptr <4 x float>, ptr %a, i64 1
  %v1 = load <4 x float>, ptr %a1
  %a2 = getelementptr <4 x float>, ptr %a, i64 2
  %v2 = load <4 x float>, ptr %a2
  %a3 = getelementptr <4 x float>, ptr %a, i64 3
  %v3 = load <4 x float>, ptr %a3
  %a4 = getelementptr <4 x float>, ptr %a, i64 4
  %v4 = load <4 x float>, ptr %a4
  %a5 = getelementptr <4 x float>, ptr %a, i64 5
  %v5 = load <4 x float>, ptr %a5
  %a6 = getelementptr <4 x float>, ptr %a, i64 6
  %v6 = load <4 x float>, ptr %a6
  %a7 = getelementptr <4 x float>, ptr %a, i64 7
  %v7 = load <4 x float>, ptr %a7
  %m0 = fmul <4 x float> %v0, %v1
  %m1 = fmul <4 x float> %v2, %v3
  %m2 = fmul <4 x float> %v4, %v5
  %m3 = fmul <4 x float> %v6, %v7
  %b0 = fadd <4 x float> %m0, <float 1.0, float 2.0, float 3.0, float 4.0>
  %b1 = fadd <4 x float> %m1, <float 5.0, float 6.0, float 7.0, float 8.0>
  %b2 = fadd <4 x float> %m2, <float 9.0, float 10.0, float 11.0, float 12.0>
  %b3 = fadd <4 x float> %m3, <float 13.0, float 14.0, float 15.0, float 16.0>
  %c0 = fmul <4 x float> %b0, <float 1.5, float 2.5, float 3.5, float 4.5>
  %c1 = fmul <4 x float> %b1, <float 5.5, float 6.5, float 7.5, float 8.5>
  %c2 = fmul <4 x float> %b2, <float 9.5, float 10.5, float 11.5, float 12.5>
  %c3 = fmul <4 x float> %b3, <float 13.5, float 14.5, float 15.5, float 16.5>
  %d0 = fadd <4 x float> %c0, %c1
  %d1 = fadd <4 x float> %c2, %c3
  %d2 = fadd <4 x float> %d0, %v0
  %d3 = fadd <4 x float> %d1, %v1
  %d4 = fadd <4 x float> %d2, %v2
  %d5 = fadd <4 x float> %d3, %v3
  %e0 = fmul <4 x float> %d4, <float 0.5, float 0.25, float 0.125, float 0.0625>
  %e1 = fmul <4 x float> %d5, %v4
  %e2 = fadd <4 x float> %e0, %e1
  %e3 = fadd <4 x float> %e2, %v5
  %e4 = fadd <4 x float> %e3, %v6
  %e5 = fadd <4 x float> %e4, %v7
  store <4 x float> %e5, ptr %a0
  %i1 = add i64 %i, 1
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %exit
exit:
  ret void
}

; Each arm recreates the constant after its call and reads it, and the join
; reads it again: the arms' copies stay in their register for the join
; rather than each arm reading memory and the join recreating it
; (almabench's planetpv).
define void @join(ptr %p, ptr %q, ptr %out, i1 %which) #0 {
entry:
  br i1 %which, label %left, label %right
left:
  call void @tick()
  %x = load double, ptr %p
  %l = fsub double %x, 0.75
  br label %merge
right:
  call void @tick()
  %y = load double, ptr %q
  %r = fsub double %y, 0.75
  br label %merge
merge:
  %m = phi double [ %l, %left ], [ %r, %right ]
  %t = fsub double %m, 0.75
  store double %t, ptr %out
  call void @tick()
  %u = load double, ptr %out
  %v = fmul double %u, %u
  store double %v, ptr %out
  ret void
}

attributes #0 = { "target-cpu"="x86-64" }
