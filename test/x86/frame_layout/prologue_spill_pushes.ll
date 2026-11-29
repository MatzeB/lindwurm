; Stores that come before anything else uses the frame in the block setting
; it up become pushes there, and the frame's SUB moves below them
; (`setup_stores()` in x86/frame.py, doc/x86_isel.md, "Pushing stores at the
; frame setup"). The callers of g and h are in prologue_spill_pushes_check.ll.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @g(i64)
declare i64 @h()

; The sum is computed before the frame is needed, then pushed together with
; %b; what is left of the frame is one slot, which late combining pushes.
define i64 @computed(i64 %a, i64 %b, i64 %c) uwtable {
  call void @g(i64 %a)
  call void @g(i64 %b)
  %s = add i64 %a, %b
  %t = add i64 %s, %c
  ret i64 %t
}

; Shrink-wrapped: the frame is set up on the slow path, which pushes there.
; A folded reload reads one of the pushed slots.
define i64 @wrapped(i64 %a, i64 %b, i64 %n) uwtable {
entry:
  %z = icmp eq i64 %n, 0
  br i1 %z, label %fast, label %slow, !prof !0
fast:
  ret i64 %a
slow:
  call void @g(i64 %n)
  call void @g(i64 %a)
  %s = add i64 %a, %b
  ret i64 %s
}

; With a frame pointer the pushes follow the frame record, and the slots
; are addressed from RBP.
define i64 @framed(i64 %a, i64 %b) uwtable "frame-pointer"="all" {
  call void @g(i64 %a)
  call void @g(i64 %b)
  %s = add i64 %a, %b
  ret i64 %s
}

; %a is stored before the call to h, which needs the frame, and is pushed;
; the store of %x after the call stays a store.
define i64 @late(i64 %a) uwtable {
  %x = call i64 @h()
  call void @g(i64 %a)
  call void @g(i64 %x)
  %s = add i64 %a, %x
  ret i64 %s
}

!0 = !{!"branch_weights", i32 100, i32 1}
