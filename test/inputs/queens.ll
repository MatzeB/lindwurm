@.str = private unnamed_addr constant [7 x i8] c"queens\00", align 1
@.str.1 = private unnamed_addr constant [41 x i8] c"The %d-queens problem has %d solutions.\0A\00", align 1
@.str.2 = private unnamed_addr constant [11 x i8] c"usage: %s\0A\00", align 1

; Function Attrs: inaccessiblememonly mustprogress nofree nounwind willreturn allockind("alloc,uninitialized") allocsize(0)
declare noalias noundef ptr @malloc(i64 noundef) local_unnamed_addr

; Function Attrs: inaccessiblemem_or_argmemonly mustprogress nounwind willreturn allockind("free")
declare void @free(ptr allocptr nocapture noundef) local_unnamed_addr

; Function Attrs: nounwind ssp uwtable
define i32 @main(i32 noundef %0, ptr nocapture noundef readonly %1) local_unnamed_addr {
2:
  switch i32 %0, label %7 [
    i32 1, label %9
    i32 2, label %3
  ]

3:                                                ; preds = %2
  %4 = getelementptr inbounds ptr, ptr %1, i64 1
  %5 = load ptr, ptr %4, align 8
  %6 = tail call i32 @atoi(ptr nocapture noundef %5)
  br label %9

7:                                                ; preds = %2
  %8 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull dereferenceable(1) @.str.2, ptr noundef nonnull @.str)
  br label %59

9:                                                ; preds = %2, %3
  %10 = phi i32 [ %6, %3 ], [ 8, %2 ]
  %11 = sext i32 %10 to i64
  %12 = shl nsw i64 %11, 2
  %13 = tail call ptr @malloc(i64 noundef %12)
  store i32 -1, ptr %13, align 4
  %14 = add nsw i32 %10, -1
  br label %15

15:                                               ; preds = %53, %9
  %16 = phi i32 [ 0, %9 ], [ %55, %53 ]
  %17 = phi i32 [ 0, %9 ], [ %54, %53 ]
  %18 = zext i32 %16 to i64
  %19 = getelementptr inbounds i32, ptr %13, i64 %18
  %20 = load i32, ptr %19, align 4
  %21 = add nsw i32 %20, 1
  %22 = icmp slt i32 %21, %10
  br i1 %22, label %23, label %50

23:                                               ; preds = %15, %39
  %24 = phi i32 [ %40, %39 ], [ %21, %15 ]
  br label %25

25:                                               ; preds = %33, %23
  %26 = phi i64 [ %38, %33 ], [ 0, %23 ]
  %27 = trunc i64 %26 to i32
  %28 = icmp eq i64 %26, %18
  br i1 %28, label %42, label %29

29:                                               ; preds = %25
  %30 = getelementptr inbounds i32, ptr %13, i64 %26
  %31 = load i32, ptr %30, align 4
  %32 = icmp eq i32 %24, %31
  br i1 %32, label %39, label %33

33:                                               ; preds = %29
  %34 = sub nsw i32 %24, %31
  %35 = tail call i32 @llvm.abs.i32(i32 %34, i1 true)
  %36 = sub nsw i32 %16, %27
  %37 = icmp eq i32 %35, %36
  %38 = add nuw nsw i64 %26, 1
  br i1 %37, label %39, label %25

39:                                               ; preds = %33, %29
  %40 = add i32 %24, 1
  %41 = icmp eq i32 %40, %10
  br i1 %41, label %50, label %23

42:                                               ; preds = %25
  store i32 %24, ptr %19, align 4
  %43 = icmp eq i32 %16, %14
  br i1 %43, label %44, label %46

44:                                               ; preds = %42
  %45 = add nsw i32 %17, 1
  br label %53

46:                                               ; preds = %42
  %47 = add nsw i32 %16, 1
  %48 = sext i32 %47 to i64
  %49 = getelementptr inbounds i32, ptr %13, i64 %48
  store i32 -1, ptr %49, align 4
  br label %53

50:                                               ; preds = %39, %15
  %51 = phi i32 [ %21, %15 ], [ %10, %39 ]
  store i32 %51, ptr %19, align 4
  %52 = add nsw i32 %16, -1
  br label %53

53:                                               ; preds = %50, %46, %44
  %54 = phi i32 [ %17, %50 ], [ %45, %44 ], [ %17, %46 ]
  %55 = phi i32 [ %52, %50 ], [ %14, %44 ], [ %47, %46 ]
  %56 = icmp sgt i32 %55, -1
  br i1 %56, label %15, label %57

57:                                               ; preds = %53
  tail call void @free(ptr noundef nonnull %13)
  %58 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull dereferenceable(1) @.str.1, i32 noundef %10, i32 noundef %54)
  br label %59

59:                                               ; preds = %57, %7
  ret i32 0
}

; Function Attrs: mustprogress nofree nounwind readonly willreturn
declare i32 @atoi(ptr nocapture noundef)

; Function Attrs: nofree nounwind
declare noundef i32 @printf(ptr nocapture noundef readonly, ...)
