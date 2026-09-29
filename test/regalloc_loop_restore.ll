; A loop invariant that lives across calls is restored once in front of the
; loop that reads it, not in every iteration. The inner loop reads %end, which
; arrives in a caller-saved register and lives across @clock and the rarely
; executed @report of the outer loop. Only a clobber inside the loop rules
; the restore out (_restore_loop_live_ins() in regalloc/regalloc.py): the
; inner loop has `cmpq %rsi, ...` with no reload of %end.
;
; Carrying loop invariants (regalloc/loop_invariants.py), on by default, goes
; further: the outer loop has room for %begin, %end and %iterations, so they
; travel through it in callee-saved registers, the inner loop keeps them
; there, and only %init, a double no register keeps across a call, is
; reloaded for each round of the outer loop.

declare i64 @clock()
declare void @report(double)

define double @sum(ptr %begin, ptr %end, double %init, i32 %iterations) {
entry:
  %start = call i64 @clock()
  br label %outer

outer:
  %i = phi i32 [ 0, %entry ], [ %i.next, %check ]
  br label %inner

inner:
  %p = phi ptr [ %begin, %outer ], [ %p.next, %inner ]
  %acc = phi double [ %init, %outer ], [ %acc.next, %inner ]
  %x = load double, ptr %p
  %acc.next = fadd double %acc, %x
  %p.next = getelementptr inbounds i8, ptr %p, i64 8
  %done = icmp eq ptr %p.next, %end
  br i1 %done, label %after, label %inner

after:
  %bad = fcmp une double %acc.next, 6.0e3
  br i1 %bad, label %fail, label %check

fail:
  call void @report(double %acc.next)
  br label %check

check:
  %i.next = add i32 %i, 1
  %more = icmp slt i32 %i.next, %iterations
  br i1 %more, label %outer, label %exit

exit:
  %stop = call i64 @clock()
  ret double %acc.next
}
