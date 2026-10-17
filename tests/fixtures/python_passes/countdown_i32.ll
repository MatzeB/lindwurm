declare void @g(i32)
define void @f(i32 %0) {
1:
  br label %2

2:
  %3 = phi i32 [%4, %2], [%0, %1]
  call void @g(i32 %3)
  %4 = add i32 %3, -1
  %5 = icmp eq i32 %4, 0
  br i1 %5, label %6, label %2

6:
  ret void
}
