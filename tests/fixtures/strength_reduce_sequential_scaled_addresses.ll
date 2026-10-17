declare void @g(i64)
define void @f(ptr %p, ptr %q, i64 %n) {
entry:
  br label %first
first:
  %i1 = phi i64 [0, %entry], [%next1, %first]
  %a1 = getelementptr i32, ptr %p, i64 %i1
  store i32 0, ptr %a1
  %next1 = add nuw nsw i64 %i1, 1
  %stop1 = icmp eq i64 %next1, %n
  br i1 %stop1, label %between, label %first
between:
  call void @g(i64 %n)
  br label %second
second:
  %i2 = phi i64 [0, %between], [%next2, %second]
  %a2 = getelementptr i64, ptr %q, i64 %i2
  store i64 0, ptr %a2
  %next2 = add i64 %i2, 1
  %stop2 = icmp eq i64 %next2, %n
  br i1 %stop2, label %exit, label %second
exit:
  call void @g(i64 %n)
  ret void
}
