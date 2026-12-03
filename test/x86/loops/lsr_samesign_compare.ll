; Exit compares that carry `samesign` and that strength reduction rewrites
; into a count to zero (ICmpZero uses). LLVM 23's loop-reduce keeps the
; flag on the rewritten `icmp samesign eq %lsr.iv.next, 0`, and so do we.
; The Rust port refused such a use (UnsupportedComparePromise in its LSR
; application) in folly's Symbolizer.cpp.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i64 @count(i64 %start, i64 %end) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  %k = phi i64 [ 0, %entry ], [ %k.next, %loop ]
  %k.next = add i64 %k, 3
  %next = add nsw i64 %i, 2
  %done = icmp samesign eq i64 %next, %end
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %k.next
}

define void @strided(ptr %p, i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %w = zext nneg i32 %i to i64
  %q = getelementptr inbounds [4 x i32], ptr %p, i64 %w, i64 1
  store i32 1, ptr %q
  %next = add nuw nsw i32 %i, 1
  %done = icmp samesign ne i32 %next, %n
  br i1 %done, label %loop, label %exit
exit:
  ret void
}
