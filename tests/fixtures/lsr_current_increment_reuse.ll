; The shifted current read is available as the live address counter's update.
; The earlier observation prevents replacing that address counter in reverse.
define i8 @phase(i8 %seed, i8 %bound, i8 %trips, i1 %early) {
entry:
  %start = add i8 %seed, -1
  br label %loop
loop:
  %current = phi i8 [%seed, %entry], [%current_next, %latch]
  %shifted = phi i8 [%start, %entry], [%shifted_next, %latch]
  %turn = phi i8 [0, %entry], [%turn_next, %latch]
  %seen = add i8 %current, 5
  br i1 %early, label %exit, label %latch
latch:
  %current_next = add i8 %current, -1
  %shifted_next = add i8 %shifted, -1
  %compare = icmp sgt i8 %shifted, %bound
  %turn_next = add i8 %turn, 1
  %not_done = icmp ne i8 %turn_next, %trips
  %again = and i1 %compare, %not_done
  br i1 %again, label %loop, label %exit
exit:
  ret i8 %seen
}
