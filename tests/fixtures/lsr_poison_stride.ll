; The two unused counters must never replace iv's defined initial value.
define i64 @simple(i64 %step) {
entry:
  %negative = sub i64 0, %step
  %cancelled = sub i64 %step, %step
  br label %loop
loop:
  %negative.iv = phi i64 [%negative, %entry], [%negative.next, %loop]
  %cancelled.iv = phi i64 [%cancelled, %entry], [%cancelled.next, %loop]
  %iv = phi i64 [0, %entry], [%next, %loop]
  %negative.next = add i64 %negative.iv, %step
  %cancelled.next = add i64 %cancelled.iv, %step
  %next = add i64 %iv, %step
  br i1 false, label %loop, label %exit
exit:
  ret i64 %iv
}
define i64 @factored(i64 %a, i64 %b, i64 %c) {
entry:
  %start = mul i64 %a, %c
  %step = mul i64 %b, %c
  %difference = sub i64 %a, %b
  %negative = mul i64 %difference, %c
  %zero = sub i64 %b, %b
  %cancelled.term = mul i64 %zero, %c
  %cancelled = add i64 %start, %cancelled.term
  br label %loop
loop:
  %negative.iv = phi i64 [%negative, %entry], [%negative.next, %loop]
  %cancelled.iv = phi i64 [%cancelled, %entry], [%cancelled.next, %loop]
  %iv = phi i64 [%start, %entry], [%next, %loop]
  %negative.next = add i64 %negative.iv, %step
  %cancelled.next = add i64 %cancelled.iv, %step
  %next = add i64 %iv, %step
  br i1 false, label %loop, label %exit
exit:
  ret i64 %iv
}
