; A loop inside an irreducible cycle: the cycle {outer, loop, back} is
; entered at outer, through pre, and at back, straight from the entry. The
; loop analysis calls the cycle a loop with header outer and preheader pre,
; but pre does not dominate the loop: strength reduction must not hoist the
; loop's invariant base + 64 there (SPASS's main).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @fill(ptr %base, i64 %n, i1 %c, ptr %more) {
entry:
  br i1 %c, label %pre, label %back

pre:
  br label %outer

outer:
  br label %loop

loop:
  %i = phi i64 [ 0, %outer ], [ %i.next, %loop ]
  %offset = add nuw nsw i64 %i, 16
  %address = getelementptr inbounds i32, ptr %base, i64 %offset
  store i32 0, ptr %address, align 4
  %i.next = add nuw nsw i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %back, label %loop

back:
  %again = load volatile i1, ptr %more, align 1
  br i1 %again, label %outer, label %exit

exit:
  ret void
}
