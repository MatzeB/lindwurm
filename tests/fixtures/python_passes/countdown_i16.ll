declare void @g(i16)
define void @f(i16 %0) {
1:
  br label %2

2:
  %3 = phi i16 [%4, %2], [%0, %1]
  call void @g(i16 %3)
  %4 = add i16 %3, -1
  %5 = icmp eq i16 %4, 0
  br i1 %5, label %6, label %2

6:
  ret void
}
