; A phi reads the counter on two critical edges. Strength reduction splits
; both and rewrites both incoming values, so that the old counter dies.
; Splitting the first edge must leave the phi's entries in their order:
; the second edge's entry was skipped when the split one moved to the end.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128"

declare void @use(i32)

define void @join(i1 %first, i1 %second, i1 %third, i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %latch]
  %next = add i32 %i, 1
  br i1 %first, label %join, label %mid
mid:
  br i1 %second, label %join, label %other
other:
  br i1 %third, label %join, label %latch
join:
  %v = phi i32 [%next, %loop], [%next, %mid], [7, %other]
  call void @use(i32 %v)
  br label %latch
latch:
  %done = icmp eq i32 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @exits(i1 %outside, i1 %first, i1 %second) {
entry:
  br i1 %outside, label %exit, label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %latch]
  %next = add i32 %i, 1
  br i1 %first, label %exit, label %right
right:
  br i1 %second, label %exit, label %latch
latch:
  br label %loop
exit:
  %value = phi i32 [0, %entry], [%next, %loop], [%next, %right]
  ret i32 %value
}
