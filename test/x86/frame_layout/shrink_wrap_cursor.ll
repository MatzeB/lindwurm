; Reduced from SQLite: the fast path needs neither a saved register nor a frame.

target triple = "x86_64-unknown-linux-gnu"

define i32 @sqlite3VdbeCursorMoveto(ptr noundef captures(none) %0) {
  %2 = alloca i32, align 4
  %3 = getelementptr inbounds nuw i8, ptr %0, i64 39
  %4 = load i8, ptr %3, align 1
  %5 = icmp eq i8 %4, 0
  br i1 %5, label %30, label %6

6:
  call void @llvm.lifetime.start.p0(i64 4, ptr nonnull %2)
  %7 = load ptr, ptr %0, align 8
  %8 = getelementptr inbounds nuw i8, ptr %0, i64 48
  %9 = load i64, ptr %8, align 8
  %10 = call fastcc i32 @sqlite3BtreeMoveto(ptr noundef %7, ptr noundef null, i64 noundef %9, i32 noundef 0, ptr noundef nonnull %2)
  %11 = icmp eq i32 %10, 0
  br i1 %11, label %12, label %28

12:
  %13 = getelementptr inbounds nuw i8, ptr %0, i64 88
  %14 = load ptr, ptr %13, align 8
  store i8 0, ptr %14, align 1
  %15 = load i64, ptr %8, align 8
  %16 = getelementptr inbounds nuw i8, ptr %0, i64 16
  store i64 %15, ptr %16, align 8
  %17 = load i32, ptr %2, align 4
  %18 = icmp eq i32 %17, 0
  %19 = zext i1 %18 to i8
  %20 = getelementptr inbounds nuw i8, ptr %0, i64 33
  store i8 %19, ptr %20, align 1
  %21 = icmp slt i32 %17, 0
  br i1 %21, label %22, label %26

22:
  %23 = load ptr, ptr %0, align 8
  %24 = call fastcc i32 @sqlite3BtreeNext(ptr noundef %23, ptr noundef %2)
  %25 = icmp eq i32 %24, 0
  br i1 %25, label %26, label %28

26:
  store i8 0, ptr %3, align 1
  %27 = getelementptr inbounds nuw i8, ptr %0, i64 136
  store i32 0, ptr %27, align 8
  br label %28

28:
  %29 = phi i32 [ 0, %26 ], [ %24, %22 ], [ %10, %6 ]
  call void @llvm.lifetime.end.p0(i64 4, ptr nonnull %2)
  br label %30

30:
  %31 = phi i32 [ 0, %1 ], [ %29, %28 ]
  ret i32 %31
}

declare fastcc i32 @sqlite3BtreeMoveto(ptr, ptr, i64, i32, ptr)
declare fastcc i32 @sqlite3BtreeNext(ptr, ptr)
declare void @llvm.lifetime.start.p0(i64, ptr)
declare void @llvm.lifetime.end.p0(i64, ptr)
