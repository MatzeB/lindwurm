define i64 @f(ptr %0, i64 %1) {
2:
  br label %3

3:
  %4 = phi i64 [5, %2], [%9, %3]
  %5 = shl i64 %4, 3
  %6 = getelementptr i8, ptr %0, i64 %5
  %7 = load i64, ptr %6
  %8 = icmp slt i64 %7, 0
  %9 = add i64 %4, 3
  br i1 %8, label %10, label %3

10:
  %11 = mul i64 %9, 7
  ret i64 %11
}
