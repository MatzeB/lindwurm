declare void @g(i64)
define void @f(i1 %skip, i64 %n) {
entry:
  br i1 %skip, label %done, label %header
done:
  ret void
header:
  %i = phi i64 [0, %entry], [%next, %latch]
  %d = sub i64 %n, %i
  call void @g(i64 %d)
  br label %latch
latch:
  %next = add i64 %i, 1
  %stop = icmp eq i64 %next, %n
  br i1 %stop, label %exit, label %header
exit:
  ret void
}
