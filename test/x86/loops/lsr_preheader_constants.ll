; Two blocks enter the loop with the same constant start. Giving the loop a
; preheader moves both edges there; equal constants are one value, as
; LLVM's unique constants are, so the counter starts at 0 directly and no
; phi of two zeros is left in the preheader once strength reduction has
; replaced the counter.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128"

declare void @use(i64)

define void @two_entries(i64 %n, i1 %c) {
entry:
  br i1 %c, label %side, label %loop
side:
  call void @use(i64 -1)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [0, %side], [%next, %loop]
  call void @use(i64 %n)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
