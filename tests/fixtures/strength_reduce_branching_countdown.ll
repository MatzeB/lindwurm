declare void @g(i64)
define void @f(i1 %skip, i64 %n) {
entry:
  br i1 %skip, label %done, label %loop
done:
  ret void
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %d = sub i64 %n, %i
  call void @g(i64 %d)
  %next = add i64 %i, 1
  %stop = icmp eq i64 %next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
