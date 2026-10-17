declare void @g(i64)
define void @f(i1 %0, i64 %1) {
2:
  br i1 %0, label %3, label %4

3:
  ret void

4:
  br label %5

5:
  %6 = phi i64 [%7, %5], [%1, %4]
  call void @g(i64 %6)
  %7 = add i64 %6, -1
  %8 = icmp eq i64 %7, 0
  br i1 %8, label %9, label %5

9:
  ret void
}
