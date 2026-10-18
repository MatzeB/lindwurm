; Equal modular starts do not imply equal poison dependencies.
define i64 @poison_lag(i64 %x) {
entry:
  %zero = sub i64 %x, %x
  %minus = sub i64 %zero, 1
  br label %loop
loop:
  %a = phi i64 [%minus, %entry], [%a.next, %loop]
  %b = phi i64 [-1, %entry], [%b.next, %loop]
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %a.next = add i64 %a, 1
  %b.next = add i64 %b, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, 2
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %b
}
