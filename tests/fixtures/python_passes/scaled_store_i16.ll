define void @f(ptr %0, i64 %1) {
2:
  br label %3

3:
  %4 = phi i64 [0, %2], [%7, %3]
  %5 = shl i64 %4, 1
  %6 = getelementptr i8, ptr %0, i64 %5
  store i16 0, ptr %6
  %7 = add nuw nsw i64 %4, 1
  %8 = icmp eq i64 %1, %7
  br i1 %8, label %9, label %3

9:
  ret void
}
