; For zero_back_edge_asm.mi: a scalar loop behind a runtime check, as the
; loop vectorizer leaves it. The profile gives its back edge a weight of zero
; (!3), though where the check fails, the loop runs every iteration.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @rows(ptr %d, ptr %r, i64 %n, i1 %fast) !prof !0 {
entry:
  br label %row

row:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %line = getelementptr inbounds i32, ptr %d, i64 %i
  %k = load i32, ptr %r, align 4
  br i1 %fast, label %wide, label %scalar, !prof !1

wide:
  store i32 %k, ptr %line, align 4
  br label %latch

scalar:
  %j = phi i64 [ 0, %row ], [ %j.next, %scalar ]
  %p = getelementptr inbounds i32, ptr %line, i64 %j
  %v = load i32, ptr %p, align 4
  %q = getelementptr inbounds i32, ptr %r, i64 %j
  %w = load i32, ptr %q, align 4
  %s = add nsw i32 %w, %k
  %m = call i32 @llvm.smin.i32(i32 %v, i32 %s)
  store i32 %m, ptr %p, align 4
  %j.next = add nuw nsw i64 %j, 1
  %done = icmp eq i64 %j.next, %n
  br i1 %done, label %latch, label %scalar, !prof !3

latch:
  %i.next = add nuw nsw i64 %i, 1
  %end = icmp eq i64 %i.next, %n
  br i1 %end, label %exit, label %row, !prof !2

exit:
  ret void
}

declare i32 @llvm.smin.i32(i32, i32)

!0 = !{!"function_entry_count", i64 1}
!1 = !{!"branch_weights", i32 2800, i32 1}
!2 = !{!"branch_weights", i32 1, i32 2800}
!3 = !{!"branch_weights", i32 1, i32 0}
