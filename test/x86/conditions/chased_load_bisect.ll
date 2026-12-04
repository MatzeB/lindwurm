; folly's gallop_scan_binary: each probe's address comes from the previous
; probe's comparison. As CMOVs, every load waits for the one before; a
; branch lets the next probes start on the prediction, as llc makes it.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define ptr @gallop_bisect(ptr %first, ptr %last, i32 %key) {
entry:
  %end = ptrtoint ptr %last to i64
  %start = ptrtoint ptr %first to i64
  %bytes = sub i64 %end, %start
  %count = ashr exact i64 %bytes, 2
  %wide = icmp sgt i64 %count, 16
  br i1 %wide, label %loop, label %done

loop:
  %n = phi i64 [ %n.next, %loop ], [ %count, %entry ]
  %lo = phi ptr [ %lo.next, %loop ], [ %first, %entry ]
  %hi = phi ptr [ %hi.next, %loop ], [ %last, %entry ]
  %half = lshr i64 %n, 1
  %mid = getelementptr inbounds nuw [4 x i8], ptr %lo, i64 %half
  %probe = load i32, ptr %mid, align 4
  %less = icmp ult i32 %probe, %key
  %after = getelementptr inbounds nuw i8, ptr %mid, i64 4
  %hi.next = select i1 %less, ptr %hi, ptr %mid
  %lo.next = select i1 %less, ptr %after, ptr %lo
  %hi.int = ptrtoint ptr %hi.next to i64
  %lo.int = ptrtoint ptr %lo.next to i64
  %span = sub i64 %hi.int, %lo.int
  %n.next = ashr exact i64 %span, 2
  %again = icmp sgt i64 %n.next, 16
  br i1 %again, label %loop, label %done

done:
  %found = phi ptr [ %first, %entry ], [ %lo.next, %loop ]
  ret ptr %found
}
