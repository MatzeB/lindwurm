; llvm.get.rounding reads the x87 control word, llvm.set.rounding writes it
; and MXCSR, each through a stack slot and in the state chain
; (doc/x86_isel.md, "Floating-point environment").
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @llvm.get.rounding()
declare void @llvm.set.rounding(i32)

define i32 @get() {
  %mode = call i32 @llvm.get.rounding()
  ret i32 %mode
}

; A mode known only at run time.
define void @set(i32 %mode) strictfp {
  call void @llvm.set.rounding(i32 %mode) strictfp
  ret void
}

define void @set_upward() strictfp {
  call void @llvm.set.rounding(i32 2) strictfp
  ret void
}

; Round to nearest clears the rounding control.
define void @set_nearest() strictfp {
  call void @llvm.set.rounding(i32 1) strictfp
  ret void
}

; Ordinary arithmetic, in a function without strictfp, rounds as the
; environment says when it runs.
define double @add(double %a, double %b) noinline {
  %sum = fadd double %a, %b
  ret double %sum
}
