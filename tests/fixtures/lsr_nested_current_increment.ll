; Reduced from dbisect: a nested current compare and shifted address phase.
; Retiring old source uses allows the compare to share the address update.
define double @walk(ptr %base, i64 %start, i64 %bound, double %threshold, i64 %trips) {
entry:
  br label %outer
outer:
  %initial = phi i64 [%start, %entry], [%outer_next, %outer_latch]
  %turn = phi i64 [0, %entry], [%turn_next, %outer_latch]
  br label %loop
loop:
  %index = phi i64 [%initial, %outer], [%next, %latch]
  %q = getelementptr inbounds double, ptr %base, i64 %index
  %v = load double, ptr %q, align 8
  %stop = fcmp olt double %threshold, %v
  br i1 %stop, label %outer_latch, label %latch
latch:
  %next = add nsw i64 %index, -1
  %again = icmp sgt i64 %index, %bound
  br i1 %again, label %loop, label %outer_latch
outer_latch:
  %outer_next = add i64 %initial, -1
  %turn_next = add i64 %turn, 1
  %done = icmp eq i64 %turn_next, %trips
  br i1 %done, label %exit, label %outer
exit:
  ret double %v
}
