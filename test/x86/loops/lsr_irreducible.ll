; Strength reduction, LoopSimplify and LCSSA work on natural loops only,
; those whose header dominates all their blocks, as LLVM's LoopInfo knows
; them (llvm_analysis/loops.py).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; The cycle of %left and %right is entered at both from %entry, and both
; leave it for %exit: it is no loop, so nothing gives it a preheader, a
; merged latch, dedicated exits or LCSSA phis, and its counters stay.
define i64 @cycle(ptr %p, i64 %n, i1 %c) {
entry:
  br i1 %c, label %left, label %right

left:
  %i = phi i64 [ 0, %entry ], [ %j.next, %right ]
  %left.address = getelementptr inbounds i32, ptr %p, i64 %i
  store i32 1, ptr %left.address, align 4
  %i.next = add nuw nsw i64 %i, 1
  %left.done = icmp eq i64 %i.next, %n
  br i1 %left.done, label %exit, label %right

right:
  %j = phi i64 [ 0, %entry ], [ %i.next, %left ]
  %right.address = getelementptr inbounds i32, ptr %p, i64 %j
  store i32 2, ptr %right.address, align 4
  %j.next = add nuw nsw i64 %j, 1
  %right.done = icmp eq i64 %j.next, %n
  br i1 %right.done, label %exit, label %left

exit:
  %r = phi i64 [ %i.next, %left ], [ %j.next, %right ]
  ret i64 %r
}

; A natural loop inside an irreducible cycle: %inner is a loop of its own,
; reduced as any; the cycle of %outer, %inner and %back around it, entered
; at %outer and at %back, is none.
define void @nested(ptr %p, i64 %n, i1 %c, ptr %more) {
entry:
  br i1 %c, label %outer, label %back

outer:
  br label %inner

inner:
  %i = phi i64 [ 0, %outer ], [ %i.next, %inner ]
  %offset = add nuw nsw i64 %i, 16
  %address = getelementptr inbounds i32, ptr %p, i64 %offset
  store i32 0, ptr %address, align 4
  %i.next = add nuw nsw i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %back, label %inner

back:
  %again = load volatile i1, ptr %more, align 1
  br i1 %again, label %outer, label %exit

exit:
  ret void
}

; %head and %body are a natural loop, its back edge from %body, inside an
; irreducible cycle that a depth-first walk enters at %head too: %head
; leaves for %side, which %entry also enters, and %side returns to %head.
; LLVM's loop is %head and %body only, and that is reduced.
define void @shared_header(ptr %p, i64 %n, i1 %c, ptr %more) {
entry:
  br i1 %c, label %head, label %side

head:
  %i = phi i64 [ 0, %entry ], [ %i.next, %body ], [ 0, %side ]
  %continue = icmp ult i64 %i, %n
  br i1 %continue, label %body, label %side

body:
  %offset = add nuw nsw i64 %i, 16
  %address = getelementptr inbounds i32, ptr %p, i64 %offset
  store i32 0, ptr %address, align 4
  %i.next = add nuw nsw i64 %i, 1
  br label %head

side:
  %again = load volatile i1, ptr %more, align 1
  br i1 %again, label %head, label %exit

exit:
  ret void
}
