target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i32 @sum(ptr %p, i64 %count, i16 %d, i32 %start) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %inc, %loop ]
  %carry = phi i32 [ %start, %entry ], [ %next, %loop ]
  %input = phi i16 [ %d, %entry ], [ %opaque, %loop ]
  %opaque = call i16 asm sideeffect "", "=r,0,~{dirflag},~{fpsr},~{flags}"(i16 %input)
  %addr = getelementptr i16, ptr %p, i64 %i
  %read = load i16, ptr %addr, align 2
  %a = zext i16 %opaque to i32
  %b = zext i16 %read to i32
  %partial = add i32 %carry, %a
  %next = add i32 %partial, %b
  call void asm sideeffect "", "r,~{dirflag},~{fpsr},~{flags}"(i32 %next)
  %inc = add i64 %i, 1
  %done = icmp eq i64 %inc, %count
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %next
}
