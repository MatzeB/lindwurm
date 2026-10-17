define i64 @f(ptr %0, i64 %1) {
2:
  br label %3

3:
  %4 = phi i64 [5, %2], [%8, %3]
  %5 = getelementptr i64, ptr %0, i64 %4
  %6 = load i64, ptr %5
  %7 = icmp slt i64 %6, 0
  %8 = add i64 %4, 3
  br i1 %7, label %9, label %3

9:
  %10 = phi i64 [%8, %3]
  %11 = phi i64 [%6, %3]
  %12 = add i64 %10, %11
  ret i64 %12
}
