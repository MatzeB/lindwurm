declare void @g(i64)
define void @f(i64 %n) {
entry:
  br label %header
header:
  %i = phi i64 [0, %entry], [%i.next, %latch]
  %d = sub i64 %n, %i
  call void @g(i64 %d)
  br label %latch
latch:
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %header
exit:
  ret void
}
