; Operations reading one value through their tied operand and another, and
; tied results living across a call that clobbers their whole class.
; tied_repeated_operand.mi and _asm.mi are captured from this module.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare double @llvm.fmuladd.f64(double, double, double)
declare double @get()

define double @square_add(double %x, double %c) #0 {
  %r = call double @llvm.fmuladd.f64(double %x, double %x, double %c)
  ret double %r
}

define double @square_live(double %x, double %c) #0 {
  %r = call double @llvm.fmuladd.f64(double %x, double %x, double %c)
  %s = fadd double %r, %x
  ret double %s
}

define double @square_loop(ptr %p, ptr %q, double %init, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %x = phi double [ %init, %entry ], [ %y, %loop ]
  %pi = getelementptr double, ptr %p, i64 %i
  %b = load double, ptr %pi
  %y = call double @llvm.fmuladd.f64(double %x, double %x, double %b)
  %qi = getelementptr double, ptr %q, i64 %i
  store double %y, ptr %qi
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret double %y
}

define double @spilled_square(double %x) {
  %g = call double @get()
  %sq = fmul double %x, %x
  %r = fadd double %sq, %g
  ret double %r
}

define <4 x i32> @pack_self(<4 x i32> %v) {
  %w = shufflevector <4 x i32> %v, <4 x i32> %v, <4 x i32> <i32 0, i32 2, i32 0, i32 2>
  %s = add <4 x i32> %w, %w
  ret <4 x i32> %s
}

; Every XMM register is clobbered by the call the product lives across: it
; stays in its multiplicand's register, and is spilled from there.
define double @product_across_call(double %x, double %y) {
  %p = fmul double %x, %y
  %g = call double @get()
  %r = fadd double %p, %g
  ret double %r
}

attributes #0 = { "target-features"="+avx2,+fma" }
