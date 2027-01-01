target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of tested_zeros.ll and its llc copy (`ref_`) on
; every pair of edge values and reports those that differ.

declare i32 @puts(ptr)
@cell = private global [4 x i64] [i64 5, i64 6, i64 7, i64 8]
declare i64 @load_or_zero(i64, i64)
declare i64 @ref_load_or_zero(i64, i64)
@name_load_or_zero = private constant [13 x i8] c"load_or_zero\00"
declare i64 @pointer_or_null(i64, i64)
declare i64 @ref_pointer_or_null(i64, i64)
@name_pointer_or_null = private constant [16 x i8] c"pointer_or_null\00"
declare i64 @word_or_zero(i64, i64)
declare i64 @ref_word_or_zero(i64, i64)
@name_word_or_zero = private constant [13 x i8] c"word_or_zero\00"
declare i64 @narrow_test_wide_join(i64, i64)
declare i64 @ref_narrow_test_wide_join(i64, i64)
@name_narrow_test_wide_join = private constant [22 x i8] c"narrow_test_wide_join\00"
declare i64 @byte_or_zero(i64, i64)
declare i64 @ref_byte_or_zero(i64, i64)
@name_byte_or_zero = private constant [13 x i8] c"byte_or_zero\00"
declare i64 @loop_count(i64, i64)
declare i64 @ref_loop_count(i64, i64)
@name_loop_count = private constant [11 x i8] c"loop_count\00"
@values = private constant [7 x i64] [i64 0, i64 1, i64 256, i64 4294967296, i64 -4294967296, i64 -1, i64 9]

define void @compare(ptr %failures, ptr %name, i64 %ours, i64 %ref) {
  %same = icmp eq i64 %ours, %ref
  br i1 %same, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %f = load i32, ptr %failures
  %g = add i32 %f, 1
  store i32 %g, ptr %failures
  br label %done
done:
  ret void
}

define void @pair(ptr %failures, i64 %a, i64 %b) {
  %cell = ptrtoint ptr @cell to i64
  %isz = icmp eq i64 %a, 0
  %pa = select i1 %isz, i64 0, i64 %cell
  %load_or_zero = call i64 @load_or_zero(i64 %pa, i64 %b)
  %ref_load_or_zero = call i64 @ref_load_or_zero(i64 %pa, i64 %b)
  call void @compare(ptr %failures, ptr @name_load_or_zero, i64 %load_or_zero, i64 %ref_load_or_zero)
  %pointer_or_null = call i64 @pointer_or_null(i64 %a, i64 %b)
  %ref_pointer_or_null = call i64 @ref_pointer_or_null(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_pointer_or_null, i64 %pointer_or_null, i64 %ref_pointer_or_null)
  %word_or_zero = call i64 @word_or_zero(i64 %a, i64 %b)
  %ref_word_or_zero = call i64 @ref_word_or_zero(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_word_or_zero, i64 %word_or_zero, i64 %ref_word_or_zero)
  %narrow_test_wide_join = call i64 @narrow_test_wide_join(i64 %a, i64 %b)
  %ref_narrow_test_wide_join = call i64 @ref_narrow_test_wide_join(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_narrow_test_wide_join, i64 %narrow_test_wide_join, i64 %ref_narrow_test_wide_join)
  %byte_or_zero = call i64 @byte_or_zero(i64 %a, i64 %b)
  %ref_byte_or_zero = call i64 @ref_byte_or_zero(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_byte_or_zero, i64 %byte_or_zero, i64 %ref_byte_or_zero)
  %loop_count = call i64 @loop_count(i64 %a, i64 %b)
  %ref_loop_count = call i64 @ref_loop_count(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_loop_count, i64 %loop_count, i64 %ref_loop_count)
  ret void
}

define i32 @main() {
entry:
  %failures = alloca i32
  store i32 0, ptr %failures
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i1, %outer_next ]
  %pa = getelementptr [7 x i64], ptr @values, i64 0, i64 %i
  %a = load i64, ptr %pa
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j1, %inner ]
  %pb = getelementptr [7 x i64], ptr @values, i64 0, i64 %j
  %b = load i64, ptr %pb
  call void @pair(ptr %failures, i64 %a, i64 %b)
  %j1 = add i64 %j, 1
  %inner_done = icmp eq i64 %j1, 7
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %i1 = add i64 %i, 1
  %outer_done = icmp eq i64 %i1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  %r = load i32, ptr %failures
  ret i32 %r
}
