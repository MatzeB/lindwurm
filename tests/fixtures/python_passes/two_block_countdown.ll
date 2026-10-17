declare void @g(i64)
define void @f(i64 %0) {
1:
  br label %2

2:
  %3 = phi i64 [%5, %4], [%0, %1]
  call void @g(i64 %3)
  br label %4

4:
  %5 = add i64 %3, -1
  %6 = icmp eq i64 %5, 0
  br i1 %6, label %7, label %2

7:
  ret void
}
