; For rare_exit_join_asm.mi: a list walk whose common exit, the end of the
; list, and whose rare one, a key found and checked, meet at the insertion.
; The rare block falls into the join less often than the walk's latch
; does, so the latch keeps the fall-through (doc/block_layout.md, "Loop
; compaction").
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%node = type { i32, ptr, ptr }

declare void @abort() noreturn

define void @insert(ptr %bucket, ptr %fresh, i32 %key) !prof !0 {
entry:
  %first = load ptr, ptr %bucket, align 8
  %empty = icmp eq ptr %first, null
  br i1 %empty, label %join, label %walk, !prof !1

walk:
  %p = phi ptr [ %first, %entry ], [ %next, %step ]
  %k = load i32, ptr %p, align 8
  %hit = icmp eq i32 %k, %key
  br i1 %hit, label %found, label %step, !prof !2

step:
  %np = getelementptr inbounds %node, ptr %p, i64 0, i32 2
  %next = load ptr, ptr %np, align 8
  %more = icmp ne ptr %next, null
  br i1 %more, label %walk, label %join, !prof !3

found:
  %vp = getelementptr inbounds %node, ptr %p, i64 0, i32 1
  %v = load ptr, ptr %vp, align 8
  %taken = icmp ne ptr %v, null
  br i1 %taken, label %fail, label %join, !prof !4

fail:
  call void @abort()
  unreachable

join:
  %head = load ptr, ptr %bucket, align 8
  %fp = getelementptr inbounds %node, ptr %fresh, i64 0, i32 2
  store ptr %head, ptr %fp, align 8
  store i32 %key, ptr %fresh, align 8
  store ptr %fresh, ptr %bucket, align 8
  ret void
}

!0 = !{!"function_entry_count", i64 1000000}
!1 = !{!"branch_weights", i32 1, i32 999999}
!2 = !{!"branch_weights", i32 1000, i32 3000000}
!3 = !{!"branch_weights", i32 2300000, i32 699000}
!4 = !{!"branch_weights", i32 1, i32 1000}
