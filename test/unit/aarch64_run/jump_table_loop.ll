target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Function Attrs: noinline nounwind uwtable
; Two switches on x, which the loop does not change, merged into one: the
; address of its jump table leaves the loop, away from the BR that owns it.
define i32 @switch_in_loop(i32 %0, i32 %1) {
  %3 = icmp ugt i32 %0, 9
  br i1 %3, label %112, label %4

4:                                                ; preds = %2
  %5 = icmp sgt i32 %1, 0
  br i1 %5, label %6, label %112

6:                                                ; preds = %4
  %7 = shl i32 %1, 3
  %8 = mul i32 %1, 5
  %9 = shl nuw i32 %1, 1
  %10 = mul i32 %1, 6
  %11 = mul i32 %1, 3
  %12 = mul i32 %1, 7
  %13 = shl i32 %1, 2
  br label %14

14:                                               ; preds = %6, %108
  %15 = phi i32 [ 0, %6 ], [ %110, %108 ]
  %16 = phi i32 [ 0, %6 ], [ %109, %108 ]
  %17 = tail call i32 @g(i32 noundef %15)
  %18 = add i32 %17, %16
  switch i32 %0, label %19 [
    i32 0, label %20
    i32 1, label %27
    i32 2, label %36
    i32 3, label %45
    i32 4, label %54
    i32 5, label %63
    i32 6, label %72
    i32 7, label %81
    i32 8, label %90
    i32 9, label %99
  ]

19:                                               ; preds = %14
  unreachable

20:                                               ; preds = %14
  %21 = tail call i32 @g(i32 noundef %9)
  %22 = add i32 %21, %18
  %23 = tail call i32 @g(i32 noundef %22)
  %24 = add i32 %22, %23
  %25 = mul i32 %24, 3
  %26 = tail call i32 @g(i32 noundef %25)
  br label %108

27:                                               ; preds = %14
  %28 = tail call i32 @g(i32 noundef %8)
  %29 = xor i32 %28, 11
  %30 = add i32 %29, %18
  %31 = tail call i32 @g(i32 noundef %30)
  %32 = add i32 %30, %31
  %33 = shl i32 %32, 3
  %34 = tail call i32 @g(i32 noundef %33)
  %35 = add i32 %34, -13
  br label %108

36:                                               ; preds = %14
  %37 = tail call i32 @g(i32 noundef %7)
  %38 = xor i32 %37, 22
  %39 = add i32 %38, %18
  %40 = tail call i32 @g(i32 noundef %39)
  %41 = add i32 %39, %40
  %42 = shl i32 %41, 2
  %43 = tail call i32 @g(i32 noundef %42)
  %44 = add i32 %43, -26
  br label %108

45:                                               ; preds = %14
  %46 = tail call i32 @g(i32 noundef %13)
  %47 = xor i32 %46, 33
  %48 = add i32 %47, %18
  %49 = tail call i32 @g(i32 noundef %48)
  %50 = add i32 %48, %49
  %51 = mul i32 %50, 9
  %52 = tail call i32 @g(i32 noundef %51)
  %53 = add i32 %52, -39
  br label %108

54:                                               ; preds = %14
  %55 = tail call i32 @g(i32 noundef %12)
  %56 = xor i32 %55, 44
  %57 = add i32 %56, %18
  %58 = tail call i32 @g(i32 noundef %57)
  %59 = add i32 %57, %58
  %60 = mul i32 %59, 5
  %61 = tail call i32 @g(i32 noundef %60)
  %62 = add i32 %61, -52
  br label %108

63:                                               ; preds = %14
  %64 = tail call i32 @g(i32 noundef %11)
  %65 = xor i32 %64, 55
  %66 = add i32 %65, %18
  %67 = tail call i32 @g(i32 noundef %66)
  %68 = add i32 %66, %67
  %69 = mul i32 %68, 10
  %70 = tail call i32 @g(i32 noundef %69)
  %71 = add i32 %70, -65
  br label %108

72:                                               ; preds = %14
  %73 = tail call i32 @g(i32 noundef %10)
  %74 = xor i32 %73, 66
  %75 = add i32 %74, %18
  %76 = tail call i32 @g(i32 noundef %75)
  %77 = add i32 %75, %76
  %78 = mul i32 %77, 6
  %79 = tail call i32 @g(i32 noundef %78)
  %80 = add i32 %79, -78
  br label %108

81:                                               ; preds = %14
  %82 = tail call i32 @g(i32 noundef %9)
  %83 = xor i32 %82, 77
  %84 = add i32 %83, %18
  %85 = tail call i32 @g(i32 noundef %84)
  %86 = add i32 %84, %85
  %87 = mul i32 %86, 11
  %88 = tail call i32 @g(i32 noundef %87)
  %89 = add i32 %88, -91
  br label %108

90:                                               ; preds = %14
  %91 = tail call i32 @g(i32 noundef %8)
  %92 = xor i32 %91, 88
  %93 = add i32 %92, %18
  %94 = tail call i32 @g(i32 noundef %93)
  %95 = add i32 %93, %94
  %96 = mul i32 %95, 7
  %97 = tail call i32 @g(i32 noundef %96)
  %98 = add i32 %97, -104
  br label %108

99:                                               ; preds = %14
  %100 = tail call i32 @g(i32 noundef %7)
  %101 = xor i32 %100, 99
  %102 = add i32 %101, %18
  %103 = tail call i32 @g(i32 noundef %102)
  %104 = add i32 %102, %103
  %105 = mul i32 %104, 3
  %106 = tail call i32 @g(i32 noundef %105)
  %107 = add i32 %106, -117
  br label %108

108:                                              ; preds = %20, %27, %36, %45, %54, %63, %72, %81, %90, %99
  %109 = phi i32 [ %107, %99 ], [ %26, %20 ], [ %35, %27 ], [ %44, %36 ], [ %53, %45 ], [ %62, %54 ], [ %71, %63 ], [ %80, %72 ], [ %89, %81 ], [ %98, %90 ]
  %110 = add nuw nsw i32 %15, 1
  %111 = icmp eq i32 %110, %1
  br i1 %111, label %112, label %14

112:                                              ; preds = %108, %4, %2
  %113 = phi i32 [ -1, %2 ], [ 0, %4 ], [ %109, %108 ]
  ret i32 %113
}

declare i32 @g(i32)
