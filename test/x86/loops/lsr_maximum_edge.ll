; OptimizeMax rewrites the exit test `i + 1 == smax(n, 1)` of a rotated
; loop into `i + 1 >= n` (with ne: `<`), dropping the maximum. That holds
; only where the equality leaves the loop: in @wrong_edge `eq` continues,
; and `i + 1 >= n` on that edge would keep the loop running until the
; counter wraps (n = 1: the program returns 1, the rewrite -64). LLVM
; declines as the maximum is not its trip count; so do we.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i8 @exit_on_eq(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @stay_on_ne(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @wrong_edge(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}
