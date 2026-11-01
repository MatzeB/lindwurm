; The inner loop's counter starts from %start, computed in the outer loop.
; Strength reduction replaces the counter's phi; the dead phi goes, and so
; must %start, which nothing else reads, as LLVM's DeleteDeadPHIs deletes
; what fed a dead phi.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128"

define void @fill(ptr %out, i32 %n, i64 %count) {
entry:
  br label %outer
outer:
  %k = phi i64 [0, %entry], [%k.next, %store]
  %x = phi i32 [1, %entry], [%x.inner, %store]
  %start = add i32 %x, 7919
  br label %inner
inner:
  %x.inner = phi i32 [%start, %outer], [%x.next, %inner]
  %small = icmp slt i32 %x.inner, %n
  %x.next = sub i32 %x.inner, %n
  br i1 %small, label %store, label %inner
store:
  %slot = getelementptr inbounds i32, ptr %out, i64 %k
  store i32 %x.inner, ptr %slot
  %k.next = add i64 %k, 1
  %done = icmp eq i64 %k.next, %count
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
