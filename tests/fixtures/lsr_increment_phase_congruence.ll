; The shifted plain PHI is the value of the original flagged increment.
; The original counter remains live only through that increment.
define i8 @phase(i8 %seed, i8 %trips) {
entry:
  %start = add i8 %seed, 1
  br label %loop
loop:
  %original = phi i8 [%seed, %entry], [%old_next, %loop]
  %shifted = phi i8 [%start, %entry], [%new_next, %loop]
  %i = phi i8 [0, %entry], [%i_next, %loop]
  %old_next = add nsw i8 %original, 1
  %seen = add i8 %old_next, %shifted
  %new_next = add i8 %shifted, 1
  %i_next = add i8 %i, 1
  %done = icmp eq i8 %i_next, %trips
  br i1 %done, label %exit, label %loop
exit:
  ret i8 %seen
}
