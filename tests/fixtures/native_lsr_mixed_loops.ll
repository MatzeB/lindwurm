declare void @g(i64)
define void @f(ptr %p, i64 %n) {
entry:
  br label %counter
counter:
  %i1 = phi i64 [0, %entry], [%next1, %counter]
  %distance = sub i64 %n, %i1
  call void @g(i64 %distance)
  %next1 = add i64 %i1, 1
  %stop1 = icmp eq i64 %next1, %n
  br i1 %stop1, label %between, label %counter
between:
  call void @g(i64 %n)
  br label %address
address:
  %i2 = phi i64 [0, %between], [%next2, %address]
  %a = getelementptr i32, ptr %p, i64 %i2
  store i32 0, ptr %a
  %next2 = add nuw nsw i64 %i2, 1
  %stop2 = icmp eq i64 %next2, %n
  br i1 %stop2, label %exit, label %address
exit:
  ret void
}
