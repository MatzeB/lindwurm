; A loop invariant arriving in memory may be restored at loop entry when
; pressure leaves room after the PHIs. The inner loop reads %end on every
; iteration; @clock and the rare @report in the outer loop end its register
; lifetime, but do not prevent a new register assignment for the inner loop.
;
; Carrying loop invariants (regalloc/loop_invariants.py), on by default, adds
; explicit arguments for profitable outer-loop invariants. These receive the
; same PHI-first, body-preferred assignment as the loop's original arguments.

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
