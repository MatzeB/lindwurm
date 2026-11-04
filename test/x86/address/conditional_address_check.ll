; Exact oracle: both branch outcomes and positive/negative indexed offsets.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
@data = global [8 x {i32, i32}] [{i32, i32} {i32 17, i32 100}, {i32, i32} {i32 18, i32 101}, {i32, i32} {i32 19, i32 102}, {i32, i32} {i32 20, i32 103}, {i32, i32} {i32 21, i32 104}, {i32, i32} {i32 22, i32 105}, {i32, i32} {i32 23, i32 106}, {i32, i32} {i32 24, i32 107}], align 8
@out = global i32 0
@field_name = private constant [20 x i8] c"conditional indexed\00"
@byte_name = private constant [17 x i8] c"conditional byte\00"
@covered_name = private constant [24 x i8] c"covered materialization\00"
@escape_name = private constant [16 x i8] c"escaping offset\00"
@out_name = private constant [15 x i8] c"escaping value\00"
@cross_name = private constant [20 x i8] c"cross-block address\00"
declare i32 @puts(ptr)
declare i32 @indexed_conditional_call(ptr, i64, i32)
declare i32 @byte_conditional_call(ptr, i64, i32)
declare i32 @indexed_covered_call(ptr, i64, i32)
declare ptr @indexed_escape(ptr, i64, ptr, i1)
declare i32 @cross_block_address(ptr, i64, i32)

define i32 @read_field(ptr %p) {
  %field = getelementptr i8, ptr %p, i64 4
  %value = load i32, ptr %field, align 1
  %result = add i32 %value, 1000
  ret i32 %result
}
define i32 @read_byte(ptr %p) {
  %value = load i8, ptr %p, align 1
  %wide = zext i8 %value to i32
  %result = add i32 %wide, 2000
  ret i32 %result
}
define i32 @check(i1 %ok, ptr %name, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %printed = call i32 @puts(ptr %name)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}
define i32 @main() {
entry:
  %center = getelementptr i8, ptr @data, i64 32
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %advance ]
  %failures = phi i32 [ 0, %entry ], [ %f6, %advance ]
  %index = sub i64 %i, 4
  %small = trunc i64 %i to i32
  %high = add i32 %small, 100
  %low = add i32 %small, 17
  %offset = mul i64 %index, 8
  %p = getelementptr i8, ptr %center, i64 %offset
  br label %case
case:
  %choose = phi i1 [ false, %loop ], [ true, %case ]
  %f = phi i32 [ %failures, %loop ], [ %f6, %case ]
  %tag = select i1 %choose, i32 %high, i32 -1
  %actual1 = call i32 @indexed_conditional_call(ptr %center, i64 %index, i32 %tag)
  %called1 = add i32 %high, 1000
  %expected1 = select i1 %choose, i32 %called1, i32 %high
  %ok1 = icmp eq i32 %actual1, %expected1
  %f1 = call i32 @check(i1 %ok1, ptr @field_name, i32 %f)
  %byte_tag = select i1 %choose, i32 %low, i32 -1
  %actual2 = call i32 @byte_conditional_call(ptr %center, i64 %offset, i32 %byte_tag)
  %called2 = add i32 %low, 2000
  %expected2 = select i1 %choose, i32 %called2, i32 %low
  %ok2 = icmp eq i32 %actual2, %expected2
  %f2 = call i32 @check(i1 %ok2, ptr @byte_name, i32 %f1)
  %actual3 = call i32 @indexed_covered_call(ptr %center, i64 %index, i32 %tag)
  %expected3 = select i1 %choose, i32 %called1, i32 %called2
  %ok3 = icmp eq i32 %actual3, %expected3
  %f3 = call i32 @check(i1 %ok3, ptr @covered_name, i32 %f2)
  %actual4 = call ptr @indexed_escape(ptr %center, i64 %index, ptr @out, i1 %choose)
  %expected4 = select i1 %choose, ptr %p, ptr %center
  %ok4 = icmp eq ptr %actual4, %expected4
  %f4 = call i32 @check(i1 %ok4, ptr @escape_name, i32 %f3)
  %written = load i32, ptr @out, align 4
  %ok5 = icmp eq i32 %written, %high
  %f5 = call i32 @check(i1 %ok5, ptr @out_name, i32 %f4)
  %actual6 = call i32 @cross_block_address(ptr %center, i64 %index, i32 %tag)
  %expected6 = select i1 %choose, i32 %called1, i32 %low
  %ok6 = icmp eq i32 %actual6, %expected6
  %f6 = call i32 @check(i1 %ok6, ptr @cross_name, i32 %f5)
  br i1 %choose, label %advance, label %case
advance:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 8
  br i1 %more, label %loop, label %exit
exit:
  ret i32 %f6
}
