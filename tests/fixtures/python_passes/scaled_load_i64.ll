define void @f(ptr %0, i64 %1) {
2:
  br label %3

3:
  %4 = phi i64 [0, %2], [%8, %3]
  %5 = shl i64 %4, 3
  %6 = getelementptr i8, ptr %0, i64 %5
  %7 = load i64, ptr %6
  %8 = add nuw nsw i64 %4, 1
  %9 = icmp eq i64 %1, %8
  br i1 %9, label %10, label %3

10:
  ret void
}
