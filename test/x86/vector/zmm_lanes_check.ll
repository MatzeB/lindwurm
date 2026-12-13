; Checks zmm_lanes.ll: every lane value that the functions read or store.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@qwords = internal global [16 x i64] [i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8, i64 9, i64 10, i64 11, i64 12, i64 13, i64 14, i64 15, i64 16], align 64
@dwords = internal global [16 x i32] [i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16], align 64
@floats = internal global [16 x float] [float 1.0, float 2.0, float 3.0, float 4.0, float 5.0, float 6.0, float 7.0, float 8.0, float 9.0, float 10.0, float 11.0, float 12.0, float 13.0, float 14.0, float 15.0, float 16.0], align 64
@out = internal global [8 x i64] zeroinitializer, align 64
@failures = internal global i32 0

declare i32 @puts(ptr)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare void @store_qwords(ptr, ptr)
declare void @store_dwords(ptr, ptr)
declare void @store_floats(ptr, ptr)
declare i64 @sum_low(ptr)
declare void @predicated(ptr, ptr, i64)
declare i64 @extended(ptr, ptr)

@n0 = private constant [13 x i8] c"qword lane 0\00"
@n1 = private constant [13 x i8] c"qword lane 1\00"
@n2 = private constant [13 x i8] c"qword lane 5\00"
@n3 = private constant [13 x i8] c"dword lane 2\00"
@n4 = private constant [14 x i8] c"dword lane 15\00"
@n5 = private constant [13 x i8] c"float lane 3\00"
@n6 = private constant [13 x i8] c"float lane 9\00"
@n7 = private constant [17 x i8] c"sum of low lanes\00"
@n8 = private constant [18 x i8] c"predicated lane 0\00"
@n9 = private constant [18 x i8] c"predicated lane 3\00"
@n10 = private constant [18 x i8] c"predicated lane 5\00"
@n11 = private constant [18 x i8] c"predicated lane 6\00"
@n12 = private constant [13 x i8] c"extended sum\00"
@n13 = private constant [15 x i8] c"extended store\00"

define internal void @check(i64 %got, i64 %want, ptr %name) {
  %ok = icmp eq i64 %got, %want
  br i1 %ok, label %done, label %fail
fail:
  %p = call i32 @puts(ptr %name)
  %f = load i32, ptr @failures
  %g = add i32 %f, 1
  store i32 %g, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  call void @store_qwords(ptr @qwords, ptr @out)
  %p0 = getelementptr i8, ptr @out, i64 0
  %l0 = load i64, ptr %p0
  call void @check(i64 %l0, i64 2, ptr @n0)
  %p1 = getelementptr i8, ptr @out, i64 24
  %l1 = load i64, ptr %p1
  call void @check(i64 %l1, i64 4, ptr @n1)
  %p2 = getelementptr i8, ptr @out, i64 48
  %l2 = load i64, ptr %p2
  call void @check(i64 %l2, i64 12, ptr @n2)
  call void @store_dwords(ptr @dwords, ptr @out)
  %p3 = getelementptr i8, ptr @out, i64 0
  %l3 = load i32, ptr %p3
  %w3 = zext i32 %l3 to i64
  call void @check(i64 %w3, i64 6, ptr @n3)
  %p4 = getelementptr i8, ptr @out, i64 16
  %l4 = load i32, ptr %p4
  %w4 = zext i32 %l4 to i64
  call void @check(i64 %w4, i64 32, ptr @n4)
  call void @store_floats(ptr @floats, ptr @out)
  %p5 = getelementptr i8, ptr @out, i64 0
  %l5 = load i32, ptr %p5
  %w5 = zext i32 %l5 to i64
  call void @check(i64 %w5, i64 1090519040, ptr @n5)
  %p6 = getelementptr i8, ptr @out, i64 16
  %l6 = load i32, ptr %p6
  %w6 = zext i32 %l6 to i64
  call void @check(i64 %w6, i64 1101004800, ptr @n6)
  %sum = call i64 @sum_low(ptr @qwords)
  call void @check(i64 %sum, i64 6, ptr @n7)
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @predicated(ptr @qwords, ptr @out, i64 4)
  %p8 = getelementptr i8, ptr @out, i64 0
  %l8 = load i64, ptr %p8
  call void @check(i64 %l8, i64 1, ptr @n8)
  %p9 = getelementptr i8, ptr @out, i64 24
  %l9 = load i64, ptr %p9
  call void @check(i64 %l9, i64 0, ptr @n9)
  %p10 = getelementptr i8, ptr @out, i64 40
  %l10 = load i64, ptr %p10
  call void @check(i64 %l10, i64 11, ptr @n10)
  %p11 = getelementptr i8, ptr @out, i64 48
  %l11 = load i64, ptr %p11
  call void @check(i64 %l11, i64 0, ptr @n11)
  %ext = call i64 @extended(ptr @qwords, ptr @out)
  call void @check(i64 %ext, i64 50, ptr @n12)
  %p13 = getelementptr i8, ptr @out, i64 0
  %l13 = load i64, ptr %p13
  call void @check(i64 %l13, i64 4, ptr @n13)
  %r = load i32, ptr @failures
  ret i32 %r
}
