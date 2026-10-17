declare void @g(i64)
define void @f(i64 %n) {
entry:
  br label %first
first:
  %i1 = phi i64 [0, %entry], [%next1, %first]
  %distance1 = sub i64 %n, %i1
  call void @g(i64 %distance1)
  %next1 = add i64 %i1, 1
  %stop1 = icmp eq i64 %next1, %n
  br i1 %stop1, label %between, label %first
between:
  %marker = add i64 %n, 7
  call void @g(i64 %marker)
  br label %second
second:
  %i2 = phi i64 [0, %between], [%next2, %second]
  %distance2 = sub i64 %n, %i2
  call void @g(i64 %distance2)
  %next2 = add i64 %i2, 1
  %stop2 = icmp eq i64 %next2, %n
  br i1 %stop2, label %exit, label %second
exit:
  call void @g(i64 %n)
  ret void
}
