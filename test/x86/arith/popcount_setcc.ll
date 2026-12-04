; folly's isPowTwo benchmark: popcount(i) == 1 for each i. The sete goes to
; a register of its own, zeroed in front, not into the popcnt's: popcnt has
; a false dependency on its destination on some cores, and a sete merged
; into that register would chain each iteration's popcnt to the last one's
; comparison.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @is_pow_two_loop(i64 %n) #0 {
entry:
  %any = icmp ugt i64 %n, 1
  br i1 %any, label %loop, label %done

loop:
  %i = phi i64 [ %next, %loop ], [ 1, %entry ]
  %bits = call range(i64 1, 65) i64 @llvm.ctpop.i64(i64 %i)
  %single = icmp eq i64 %bits, 1
  call void asm sideeffect "", "r,~{dirflag},~{fpsr},~{flags}"(i1 %single)
  %next = add nuw i64 %i, 1
  %last = icmp eq i64 %next, %n
  br i1 %last, label %done, label %loop

done:
  ret void
}

declare i64 @llvm.ctpop.i64(i64)

attributes #0 = { "target-cpu"="x86-64" "target-features"="+popcnt" }
