; An inner scan loop passes i + 1 back for i, and its outer loop, entered
; again after a marked byte, restarts it at i + 1 as well, as lemon's
; SetUnion after inlining: i is read again on the path to the outer back
; edge. Placement's CSE must not merge the two increments into the
; header above those reads: the merged i + 1 would live beside i, and the
; back edge would copy it into i's register on every iteration.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@size = global i32 0

define i1 @union_scan(ptr %set, ptr %into, i32 %size0) {
entry:
  br label %outer

outer:
  %size = phi i32 [ %size0, %entry ], [ %loaded, %marked ]
  %start = phi i64 [ 0, %entry ], [ %next2, %marked ]
  %first = phi i1 [ true, %entry ], [ false, %marked ]
  %bound = sext i32 %size to i64
  br label %scan

scan:
  %i = phi i64 [ %start, %outer ], [ %next, %latch ]
  %set.addr = getelementptr inbounds nuw i8, ptr %set, i64 %i
  %set.byte = load i8, ptr %set.addr, align 1
  %set.zero = icmp eq i8 %set.byte, 0
  br i1 %set.zero, label %latch, label %test, !prof !0

test:
  %into.addr = getelementptr inbounds nuw i8, ptr %into, i64 %i
  %into.byte = load i8, ptr %into.addr, align 1
  %into.zero = icmp eq i8 %into.byte, 0
  br i1 %into.zero, label %marked, label %latch, !prof !1

latch:
  %next = add nuw nsw i64 %i, 1
  %more = icmp slt i64 %next, %bound
  br i1 %more, label %scan, label %done, !prof !2

marked:
  store i8 1, ptr %into.addr, align 1
  %loaded = load i32, ptr @size, align 4
  %next2 = add nuw nsw i64 %i, 1
  %reloaded.wide = sext i32 %loaded to i64
  %more2 = icmp slt i64 %next2, %reloaded.wide
  br i1 %more2, label %outer, label %done, !prof !2

done:
  %progress = phi i1 [ %first, %latch ], [ false, %marked ]
  ret i1 %progress
}

!0 = !{!"branch_weights", i32 970, i32 30}
!1 = !{!"branch_weights", i32 1, i32 1000}
!2 = !{!"branch_weights", i32 1000, i32 1}
