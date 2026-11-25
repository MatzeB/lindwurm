; The counter steps by `sext i1 true`, which is -1. A ConstantInt holds
; i1 true as 1, and the analysis extended that value: it described the
; counter as {%n,+,1}, and strength reduction moved the address up by 4
; per iteration where the program stores downwards. Signed reads of a
; constant take the signed value of its width.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @down(ptr %p, i32 %n) {
entry:
  %minus = sext i1 true to i32
  br label %loop
loop:
  %i = phi i32 [%n, %entry], [%i.next, %loop]
  %wide = sext i32 %i to i64
  %slot = getelementptr inbounds i32, ptr %p, i64 %wide
  store i32 %i, ptr %slot
  %i.next = add nsw i32 %i, %minus
  %again = icmp sgt i32 %i.next, 0
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
