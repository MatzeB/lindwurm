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

; This unrolled reduction has no observations of its partial sums.
define i32 @unobserved_sum(ptr %p, i64 %count, i32 %start) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %inc, %loop ]
  %carry = phi i32 [ %start, %entry ], [ %next, %loop ]
  %addr = getelementptr [3 x i16], ptr %p, i64 %i
  %q0 = getelementptr [3 x i16], ptr %addr, i64 0, i32 0
  %q1 = getelementptr [3 x i16], ptr %addr, i64 0, i32 1
  %q2 = getelementptr [3 x i16], ptr %addr, i64 0, i32 2
  %v0 = load i16, ptr %q0, align 2
  %v1 = load i16, ptr %q1, align 2
  %v2 = load i16, ptr %q2, align 2
  %a = zext i16 %v0 to i32
  %b = zext i16 %v1 to i32
  %c = zext i16 %v2 to i32
  %partial1 = add i32 %carry, %a
  %partial2 = add i32 %partial1, %b
  %next = add i32 %partial2, %c
  %inc = add i64 %i, 1
  %done = icmp eq i64 %inc, %count
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %next
}
