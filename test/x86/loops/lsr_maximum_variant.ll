; OptimizeMax drops the maximum of an exit test `i + 1 == smax(n, 1)` only
; where the maximum is the loop's trip count, which is invariant. Here the
; select is computed in the loop: of the counter itself (@variant_bound)
; or of another value the loop changes (@changing_bound). Both keep their
; select, as with LLVM; the rewrite used to erase the compare and then
; crash on it.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
define i8 @variant_bound(i8 %n) {
entry:
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %cmp = icmp sgt i8 %iv, 1
  %max = select i1 %cmp, i8 %iv, i8 1
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @changing_bound(i8 %n) {
entry:
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %latch]
  %sum = phi i8 [0, %entry], [%sum.next, %latch]
  %vary = sub i8 2, %iv
  %cmp = icmp sgt i8 %vary, 1
  %max = select i1 %cmp, i8 %vary, i8 1
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %latch
latch:
  %guard = icmp ult i8 %next, 6
  br i1 %guard, label %loop, label %exit
exit:
  ret i8 %sum.next
}
