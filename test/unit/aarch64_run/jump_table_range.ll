target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Function Attrs: mustprogress nofree noinline norecurse nosync nounwind willreturn memory(none) uwtable
define i32 @g(i32 %0) {
  %2 = mul i32 %0, 5
  %3 = add i32 %2, 1
  ret i32 %3
}

; Function Attrs: nofree noinline norecurse nosync nounwind memory(none) uwtable
; A switch in a loop on a value the loop does not change, called with a
; value far beyond the table: the entry must be loaded only below the check.
define i32 @f(i32 %0, i32 %1) {
  %3 = icmp sgt i32 %1, 0
  br i1 %3, label %6, label %4

4:                                                ; preds = %49, %2
  %5 = phi i32 [ 0, %2 ], [ %50, %49 ]
  ret i32 %5

6:                                                ; preds = %2, %49
  %7 = phi i32 [ %51, %49 ], [ 0, %2 ]
  %8 = phi i32 [ %50, %49 ], [ 0, %2 ]
  %9 = tail call i32 @g(i32 %7)
  %10 = add i32 %9, %8
  switch i32 %0, label %49 [
    i32 0, label %11
    i32 1, label %15
    i32 2, label %18
    i32 3, label %21
    i32 4, label %23
    i32 5, label %25
    i32 6, label %27
    i32 7, label %30
    i32 8, label %32
    i32 9, label %36
    i32 10, label %38
    i32 11, label %41
    i32 12, label %43
    i32 13, label %46
  ]

11:                                               ; preds = %6
  %12 = xor i32 %10, 1
  %13 = tail call i32 @g(i32 %12)
  %14 = add i32 %13, %10
  br label %49

15:                                               ; preds = %6
  %16 = mul i32 %10, 3
  %17 = add i32 %16, 4
  br label %49

18:                                               ; preds = %6
  %19 = tail call i32 @g(i32 7)
  %20 = xor i32 %19, %10
  br label %49

21:                                               ; preds = %6
  %22 = add i32 %10, 11
  br label %49

23:                                               ; preds = %6
  %24 = tail call i32 @g(i32 %10)
  br label %49

25:                                               ; preds = %6
  %26 = mul i32 %10, 9
  br label %49

27:                                               ; preds = %6
  %28 = tail call i32 @g(i32 3)
  %29 = sub i32 %10, %28
  br label %49

30:                                               ; preds = %6
  %31 = xor i32 %10, 77
  br label %49

32:                                               ; preds = %6
  %33 = shl i32 %10, 1
  %34 = tail call i32 @g(i32 %33)
  %35 = add i32 %34, %10
  br label %49

36:                                               ; preds = %6
  %37 = mul i32 %10, 5
  br label %49

38:                                               ; preds = %6
  %39 = tail call i32 @g(i32 12)
  %40 = add i32 %39, %10
  br label %49

41:                                               ; preds = %6
  %42 = add i32 %10, -5
  br label %49

43:                                               ; preds = %6
  %44 = add i32 %10, 1
  %45 = tail call i32 @g(i32 %44)
  br label %49

46:                                               ; preds = %6
  %47 = lshr i32 %10, 3
  %48 = xor i32 %47, %10
  br label %49

49:                                               ; preds = %11, %15, %18, %21, %23, %25, %27, %30, %32, %36, %38, %41, %43, %46, %6
  %50 = phi i32 [ %10, %6 ], [ %14, %11 ], [ %17, %15 ], [ %20, %18 ], [ %22, %21 ], [ %24, %23 ], [ %26, %25 ], [ %29, %27 ], [ %31, %30 ], [ %35, %32 ], [ %37, %36 ], [ %40, %38 ], [ %42, %41 ], [ %45, %43 ], [ %48, %46 ]
  %51 = add nuw nsw i32 %7, 1
  %52 = icmp eq i32 %51, %1
  br i1 %52, label %4, label %6
}
