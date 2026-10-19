; A bounded execution version of recurrence_shifted.ll's scalar delayed PHI.
define i32 @delayed(i32 %start, i32 %stride, i8 %trips) {
entry:
  %future = add i32 %start, %stride
  br label %loop
loop:
  %late = phi i32 [%start, %entry], [%current, %loop]
  %current = phi i32 [%future, %entry], [%next, %loop]
  %index = phi i8 [0, %entry], [%index.next, %loop]
  %next = add i32 %current, %stride
  %index.next = add i8 %index, 1
  %again = icmp ult i8 %index.next, %trips
  br i1 %again, label %loop, label %exit
exit:
  ret i32 %late
}
