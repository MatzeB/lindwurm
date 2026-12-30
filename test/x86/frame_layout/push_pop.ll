; Callee-saved registers the allocator spills become pushes in the prologue
; and pops in every epilogue (regalloc/callee_saves.py, doc/x86_isel.md). Values
; live across a call in a loop get callee-saved registers.

declare i64 @g(i64)
declare i64 @source()

; Three values live across the call: three pushes make the whole frame, and
; rsp is 16-byte aligned at the call without a SUB.
define i64 @three(i64 %a, i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %x = call i64 @g(i64 %a)
  %i1 = add i64 %i, %x
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %exit

exit:
  ret i64 %i1
}

; Two pushes leave rsp misaligned by 8, which a push of rax makes up.
define i64 @two(i64 %a) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %x = call i64 @g(i64 %a)
  %i1 = add i64 %i, %x
  %c = icmp ult i64 %i1, 100
  br i1 %c, label %loop, label %exit

exit:
  ret i64 %i1
}

; The pops go in front of the tail call's jump.
define i64 @tail(i64 %a, i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %x = call i64 @g(i64 %a)
  %i1 = add i64 %i, %x
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %exit

exit:
  %r = tail call i64 @g(i64 %i1)
  ret i64 %r
}

; Shrink-wrapped: the pushes go where the frame is set up, after the early
; exit, and the pops on the edge back to the shared return.
define i64 @wrapped(i64 %a, i64 %n) {
entry:
  %e = icmp slt i64 %n, 2
  br i1 %e, label %done, label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %x = call i64 @g(i64 %a)
  %i1 = add i64 %i, %x
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %done

done:
  %r = phi i64 [ %a, %entry ], [ %i1, %loop ]
  ret i64 %r
}

; The call in the entry needs the frame there, but the callee-saved registers
; borrowed by the loop are only needed on a path taken a quarter of the time:
; pushing those in the entry would cost the other paths more than their spills
; save, so they stay spills. Preserving an incoming argument across the mandatory
; entry call can independently need a pushed register.
define i64 @cold(i64 %b, i64 %n) {
entry:
  %a = call i64 @source()
  %p = icmp slt i64 %a, 0
  br i1 %p, label %first, label %out

first:
  %q = icmp slt i64 %b, 0
  br i1 %q, label %loop, label %out

loop:
  %i = phi i64 [ 0, %first ], [ %i1, %loop ]
  %x = call i64 @g(i64 %a)
  %i1 = add i64 %i, %x
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %out

out:
  %r = phi i64 [ %a, %entry ], [ %b, %first ], [ %i1, %loop ]
  ret i64 %r
}

; The frame is needed at entry, but the loop is entered on only half the
; paths. Its localized callee saves must not become unconditional pushes.
define i64 @half(i64 %n) {
entry:
  %a = call i64 @source()
  %p = icmp slt i64 %a, 0
  br i1 %p, label %loop, label %out

loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %x = call i64 @g(i64 %a)
  %i1 = add i64 %i, %x
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %out

out:
  %r = phi i64 [ %a, %entry ], [ %i1, %loop ]
  ret i64 %r
}
