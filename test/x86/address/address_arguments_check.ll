; LLVM IR oracle for same-base address joins, including backedges and escapes.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
@data = global [16 x i64] [i64 100, i64 101, i64 102, i64 103, i64 104, i64 105, i64 106, i64 107, i64 108, i64 109, i64 110, i64 111, i64 112, i64 113, i64 114, i64 115], align 8
@message = private constant [18 x i8] c"offset check: %d\0A\00"
declare i32 @printf(ptr, ...)
declare i64 @field_phi(ptr, i1)
declare i64 @nested_field_phi(ptr, i1)
declare i64 @loop_fields(ptr, i64)
declare ptr @escaped_field_phi(ptr, i1)
declare i64 @different_bases(ptr, ptr, i1)
declare i64 @indexed_fields(ptr, i64, i1)
declare i64 @pointer_walk(ptr, i64)
declare void @field_store(ptr, i1, i64)

define i32 @check(i1 %ok, i32 %number, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %printed = call i32 (ptr, ...) @printf(ptr @message, i32 %number)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}

define i32 @main() {
entry:
  %mid = getelementptr [16 x i64], ptr @data, i64 0, i64 8
  %one = getelementptr [16 x i64], ptr @data, i64 0, i64 1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ 1, %loop ]
  %f = phi i32 [ 0, %entry ], [ %f8, %loop ]
  %choose = icmp ne i64 %i, 0
  %actual1 = call i64 @field_phi(ptr @data, i1 %choose)
  %expected1 = select i1 %choose, i64 106, i64 109
  %c1 = icmp eq i64 %actual1, %expected1
  %f1 = call i32 @check(i1 %c1, i32 1, i32 %f)
  %actual2 = call i64 @nested_field_phi(ptr %mid, i1 %choose)
  %expected2 = select i1 %choose, i64 108, i64 110
  %c2 = icmp eq i64 %actual2, %expected2
  %f2 = call i32 @check(i1 %c2, i32 2, i32 %f1)
  %actual3 = call i64 @loop_fields(ptr @data, i64 4)
  %c3 = icmp eq i64 %actual3, 433
  %f3 = call i32 @check(i1 %c3, i32 3, i32 %f2)
  %actual4 = call i64 @loop_fields(ptr @data, i64 1)
  %c4 = icmp eq i64 %actual4, 106
  %f4 = call i32 @check(i1 %c4, i32 4, i32 %f3)
  %actual5 = call ptr @escaped_field_phi(ptr @data, i1 %choose)
  %offset5 = select i1 %choose, i64 48, i64 72
  %expected5 = getelementptr i8, ptr @data, i64 %offset5
  %c5 = icmp eq ptr %actual5, %expected5
  %f5 = call i32 @check(i1 %c5, i32 5, i32 %f4)
  %actual6 = call i64 @different_bases(ptr @data, ptr %one, i1 %choose)
  %expected6 = select i1 %choose, i64 106, i64 110
  %c6 = icmp eq i64 %actual6, %expected6
  %f6 = call i32 @check(i1 %c6, i32 6, i32 %f5)
  %actual7 = call i64 @indexed_fields(ptr %mid, i64 -3, i1 %choose)
  %expected7 = select i1 %choose, i64 111, i64 114
  %c7 = icmp eq i64 %actual7, %expected7
  %f7 = call i32 @check(i1 %c7, i32 7, i32 %f6)
  %actual8 = call i64 @pointer_walk(ptr @data, i64 4)
  %c8 = icmp eq i64 %actual8, 406
  %f8 = call i32 @check(i1 %c8, i32 8, i32 %f7)
  br i1 %choose, label %exit, label %loop
exit:
  call void @field_store(ptr @data, i1 true, i64 23456)
  call void @field_store(ptr @data, i1 false, i64 -789)
  %p48 = getelementptr i8, ptr @data, i64 48
  %p72 = getelementptr i8, ptr @data, i64 72
  %v48 = load i64, ptr %p48, align 8
  %v72 = load i64, ptr %p72, align 8
  %c48 = icmp eq i64 %v48, 23456
  %f48 = call i32 @check(i1 %c48, i32 9, i32 %f8)
  %c72 = icmp eq i64 %v72, -789
  %f72 = call i32 @check(i1 %c72, i32 10, i32 %f48)
  %p40 = getelementptr i8, ptr @data, i64 40
  %p56 = getelementptr i8, ptr @data, i64 56
  %p64 = getelementptr i8, ptr @data, i64 64
  %p80 = getelementptr i8, ptr @data, i64 80
  %v40 = load i64, ptr %p40, align 8
  %v56 = load i64, ptr %p56, align 8
  %v64 = load i64, ptr %p64, align 8
  %v80 = load i64, ptr %p80, align 8
  %c40 = icmp eq i64 %v40, 105
  %c56 = icmp eq i64 %v56, 107
  %c64 = icmp eq i64 %v64, 108
  %c80 = icmp eq i64 %v80, 110
  %c4056 = and i1 %c40, %c56
  %c6480 = and i1 %c64, %c80
  %guards = and i1 %c4056, %c6480
  %fg = call i32 @check(i1 %guards, i32 11, i32 %f72)
  ret i32 %fg
}
