; Branches and selects on an and/or (isel/branch_conditions.py). @keep: a
; cheap right-hand comparison outside a loop stays combined, as LLVM's x86
; lowering keeps it. @loop: a loop condition branches on each part. @chain:
; a select on an or becomes two conditional moves. @phi_part: a part that is
; a phi stays in its block when the branch splits, and the split block is
; unnamed.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @f()

define void @keep(i32 %x, i32 %y) {
  %c1 = icmp ne i32 %x, 0
  %c2 = icmp ne i32 %x, %y
  %c = select i1 %c1, i1 %c2, i1 false
  br i1 %c, label %t, label %e
t:
  call void @f()
  ret void
e:
  ret void
}

define ptr @loop(ptr %p, i32 %x) {
entry:
  br label %loop
loop:
  %q = phi ptr [ %p, %entry ], [ %q1, %loop ]
  %v = load i8, ptr %q
  %q1 = getelementptr i8, ptr %q, i64 1
  %vz = zext i8 %v to i32
  %c1 = icmp ne i32 %vz, 0
  %c2 = icmp ne i32 %vz, %x
  %c = select i1 %c1, i1 %c2, i1 false
  br i1 %c, label %loop, label %e
e:
  ret ptr %q
}

define i32 @chain(i32 %x) {
  %c1 = icmp slt i32 %x, 128
  %m = and i32 %x, -2048
  %c2 = icmp eq i32 %m, 55296
  %c = or i1 %c1, %c2
  %r = select i1 %c, i32 65533, i32 %x
  ret i32 %r
}

define i32 @phi_part(ptr %p, i32 %n) {
0:
  br label %1
1:
  %i = phi i32 [ 0, %0 ], [ %i1, %1 ]
  %seen = phi i1 [ false, %0 ], [ %hit, %1 ]
  %a = getelementptr i32, ptr %p, i32 %i
  %v = load i32, ptr %a
  %hit = icmp eq i32 %v, 7
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %n
  %c = select i1 %more, i1 true, i1 %seen
  br i1 %c, label %1, label %2
2:
  %r = phi i32 [ %i1, %1 ]
  ret i32 %r
}
