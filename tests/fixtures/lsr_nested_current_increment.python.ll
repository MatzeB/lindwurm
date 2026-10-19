define double @walk(ptr %0, i64 %1, i64 %2, double %3, i64 %4) {
5:
  %6 = add i64 %1, 1
  br label %7

7:
  %8 = phi i64 [%25, %21], [%6, %5]
  %9 = phi i64 [%1, %5], [%22, %21]
  %10 = phi i64 [0, %5], [%23, %21]
  br label %11

11:
  %12 = phi i64 [%19, %18], [%8, %7]
  %13 = shl i64 %12, 3
  %14 = getelementptr i8, ptr %0, i64 %13
  %15 = getelementptr i8, ptr %14, i64 -8
  %16 = load double, ptr %15, align 8
  %17 = fcmp olt double %3, %16
  br i1 %17, label %21, label %18

18:
  %19 = add i64 %12, -1
  %20 = icmp sgt i64 %19, %2
  br i1 %20, label %11, label %21

21:
  %22 = add i64 %9, -1
  %23 = add i64 %10, 1
  %24 = icmp eq i64 %23, %4
  %25 = add i64 %8, -1
  br i1 %24, label %26, label %7

26:
  ret double %16
}
