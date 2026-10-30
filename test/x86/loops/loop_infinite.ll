; Infinite loops get a way out that is never taken (LOOP_INFINITE,
; isel/infinite_loops.py, doc/infinite_loops.md) to an unreachable, which
; selection makes a trap keeping what must stay alive while they run. A loop
; of conditional branches only gets a block of its own on one of its edges.
; llvm2mir returns the normalized CFG; direct transfer tests also cover
; loops containing only conditional branches.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
declare i64 @g(i64)

define void @forever(i64 %a) {
entry:
  br label %loop
loop:
  %x = phi i64 [ %a, %entry ], [ %y, %loop ]
  %y = call i64 @g(i64 %x)
  br label %loop
}

define void @branchy(i64 %a) {
entry:
  br label %head
head:
  %x = phi i64 [ %a, %entry ], [ %y, %head ], [ %z, %other ]
  %y = call i64 @g(i64 %x)
  %c = icmp eq i64 %y, 0
  br i1 %c, label %head, label %other
other:
  %z = call i64 @g(i64 %y)
  %d = icmp eq i64 %z, 1
  br i1 %d, label %head, label %other
}
