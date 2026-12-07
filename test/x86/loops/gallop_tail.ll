target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; folly's gallop lower bound, summed over a stride sweep: an exponential
; then a binary search narrow the range unless it is short, and a linear
; scan loop ends both paths.
define i64 @sweep(ptr %base, i64 %n, i32 %iters) {
entry:
  %end = getelementptr inbounds i32, ptr %base, i64 %n
  %endint = ptrtoint ptr %end to i64
  %baseint = ptrtoint ptr %base to i64
  %limit = shl i64 %n, 2
  %short = add i64 %limit, -4
  br label %round

round:
  %pos = phi i64 [ 0, %entry ], [ %next, %scanned ]
  %acc = phi i64 [ 0, %entry ], [ %acc.next, %scanned ]
  %i = phi i32 [ 0, %entry ], [ %i.next, %scanned ]
  %want = add i64 %pos, 1
  %inside = icmp ult i64 %want, %n
  %next = select i1 %inside, i64 %want, i64 1
  %tptr = getelementptr inbounds i32, ptr %base, i64 %next
  %t = load i32, ptr %tptr, align 4
  %offset = shl nuw nsw i64 %pos, 2
  %start.off = select i1 %inside, i64 %offset, i64 0
  %start = getelementptr inbounds i8, ptr %base, i64 %start.off
  %far = icmp ult i64 %start.off, %short
  br i1 %far, label %gallop, label %scan.entry

gallop:
  %g.first = phi ptr [ %g.next, %grow ], [ %start, %round ]
  %step = phi i64 [ %step2, %grow ], [ 1, %round ]
  %probe = getelementptr inbounds i32, ptr %g.first, i64 %step
  %pv = load i32, ptr %probe, align 4
  %plt = icmp ult i32 %pv, %t
  br i1 %plt, label %grow, label %narrowed

grow:
  %g.next = getelementptr inbounds i8, ptr %probe, i64 4
  %step2 = shl nsw i64 %step, 1
  %gint = ptrtoint ptr %g.next to i64
  %left.b = sub i64 %endint, %gint
  %left = ashr exact i64 %left.b, 2
  %more = icmp slt i64 %step2, %left
  br i1 %more, label %gallop, label %narrowed

narrowed:
  %len = phi i64 [ %step, %gallop ], [ %left, %grow ]
  %lo = phi ptr [ %g.first, %gallop ], [ %g.next, %grow ]
  %hi = phi ptr [ %probe, %gallop ], [ %end, %grow ]
  %wide = icmp sgt i64 %len, 32
  br i1 %wide, label %bisect, label %scan.entry

bisect:
  %b.len = phi i64 [ %b.len2, %bisect ], [ %len, %narrowed ]
  %b.lo = phi ptr [ %b.lo2, %bisect ], [ %lo, %narrowed ]
  %b.hi = phi ptr [ %b.hi2, %bisect ], [ %hi, %narrowed ]
  %half = lshr i64 %b.len, 1
  %mid = getelementptr inbounds i32, ptr %b.lo, i64 %half
  %mv = load i32, ptr %mid, align 4
  %mlt = icmp ult i32 %mv, %t
  %mid1 = getelementptr inbounds i8, ptr %mid, i64 4
  %b.hi2 = select i1 %mlt, ptr %b.hi, ptr %mid
  %b.lo2 = select i1 %mlt, ptr %mid1, ptr %b.lo
  %hint = ptrtoint ptr %b.hi2 to i64
  %loint = ptrtoint ptr %b.lo2 to i64
  %span = sub i64 %hint, %loint
  %b.len2 = ashr exact i64 %span, 2
  %still = icmp sgt i64 %b.len2, 32
  br i1 %still, label %bisect, label %scan.entry

scan.entry:
  %s.hi = phi ptr [ %hi, %narrowed ], [ %end, %round ], [ %b.hi2, %bisect ]
  %s.lo = phi ptr [ %lo, %narrowed ], [ %start, %round ], [ %b.lo2, %bisect ]
  %empty = icmp eq ptr %s.lo, %s.hi
  br i1 %empty, label %scanned, label %scan

scan:
  %s = phi ptr [ %s.inc, %scan.next ], [ %s.lo, %scan.entry ]
  %sv = load i32, ptr %s, align 4
  %slt = icmp ult i32 %sv, %t
  br i1 %slt, label %scan.next, label %scanned

scan.next:
  %s.inc = getelementptr inbounds i8, ptr %s, i64 4
  %done = icmp eq ptr %s.inc, %s.hi
  br i1 %done, label %scanned, label %scan

scanned:
  %found = phi ptr [ %s.hi, %scan.entry ], [ %s.hi, %scan.next ], [ %s, %scan ]
  %fint = ptrtoint ptr %found to i64
  %fo = sub i64 %fint, %baseint
  %fi = ashr exact i64 %fo, 2
  %acc.next = add i64 %acc, %fi
  %i.next = add i32 %i, 1
  %again = icmp ult i32 %i.next, %iters
  br i1 %again, label %round, label %out

out:
  ret i64 %acc.next
}
