; A use of the counter after the loop reads it after the increment, from a
; register that starts one step lower: {0,+,%step} becomes
; {0 - %step,+,%step}. Its first value is then poison where %step is,
; where the program passed 0 to a noundef argument. LLVM 23's LSR rebases
; @poison_step too; we keep its counter. A noundef step cannot be poison,
; so @defined_step is rebased, and neither can one the program branched on
; before (@guarded_step).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i1 @choose(i64 noundef)

define i64 @poison_step(i64 %step) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %loop]
  %test = call i1 @choose(i64 noundef %iv)
  %next = add i64 %iv, %step
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @defined_step(i64 noundef %step) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %loop]
  %test = call i1 @choose(i64 noundef %iv)
  %next = add i64 %iv, %step
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @guarded_step(i64 %step) {
entry:
  %positive = icmp sgt i64 %step, 0
  br i1 %positive, label %loop, label %exit
loop:
  %iv = phi i64 [0, %entry], [%next, %loop]
  %test = call i1 @choose(i64 noundef %iv)
  %next = add i64 %iv, %step
  br i1 %test, label %loop, label %exit
exit:
  %result = phi i64 [0, %entry], [%iv, %loop]
  ret i64 %result
}
