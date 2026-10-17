declare void @g(i64)
define void @f(i64 %0) {
1:
  br label %2

2:
  %3 = phi i64 [%4, %2], [%0, %1]
  call void @g(i64 %3)
  call void @g(i64 %3)
  %4 = add i64 %3, -1
  %5 = icmp eq i64 %4, 0
  br i1 %5, label %6, label %2

6:
  ret void
}
