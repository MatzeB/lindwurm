; Two loops leave for one block and both pass it the pointer %p, which the
; first one reads through. Strength reduction of the first loop rewrites the
; phi's uses of %p and splits the critical edges that pass it, the second
; loop's too unless that loop has an exit block of its own by then.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define ptr @shared_exit(ptr %p, ptr %q, i64 %n, i64 %m) {
entry:
  %none = icmp eq i64 %n, 0
  br i1 %none, label %out, label %first.preheader

first.preheader:
  br label %first

first:
  %i = phi i64 [ 0, %first.preheader ], [ %i.next, %first.latch ]
  %p.i = getelementptr inbounds i64, ptr %p, i64 %i
  %a = load i64, ptr %p.i, align 8
  %a.zero = icmp eq i64 %a, 0
  br i1 %a.zero, label %out, label %first.latch

first.latch:
  %i.next = add nuw nsw i64 %i, 1
  %first.done = icmp eq i64 %i.next, %n
  br i1 %first.done, label %between, label %first

between:
  br label %second

second:
  %j = phi i64 [ 0, %between ], [ %j.next, %second.latch ]
  %q.j = getelementptr inbounds i64, ptr %q, i64 %j
  %b = load i64, ptr %q.j, align 8
  %b.zero = icmp eq i64 %b, 0
  br i1 %b.zero, label %out, label %second.more

second.more:
  %b.large = icmp sgt i64 %b, 1000
  br i1 %b.large, label %out, label %second.latch

second.latch:
  %j.next = add nuw nsw i64 %j, 1
  %second.done = icmp eq i64 %j.next, %m
  br i1 %second.done, label %done, label %second

out:
  %buffer = phi ptr [ null, %entry ], [ %p, %first ], [ %p, %second ], [ %p, %second.more ]
  %why = phi i64 [ 0, %entry ], [ 1, %first ], [ 2, %second ], [ 3, %second.more ]
  %result = getelementptr i8, ptr %buffer, i64 %why
  ret ptr %result

done:
  ret ptr null
}
