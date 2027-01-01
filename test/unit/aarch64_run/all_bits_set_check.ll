target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of all_bits_set.ll and its llc copy (`ref_`) on
; every pair of edge values and reports those that differ.

declare i32 @puts(ptr)
declare i64 @eq_i32(i64, i64)
declare i64 @ref_eq_i32(i64, i64)
@name_eq_i32 = private constant [7 x i8] c"eq_i32\00"
declare i64 @ne_swapped_i32(i64, i64)
declare i64 @ref_ne_swapped_i32(i64, i64)
@name_ne_swapped_i32 = private constant [15 x i8] c"ne_swapped_i32\00"
declare i64 @shifted_i32(i64, i64)
declare i64 @ref_shifted_i32(i64, i64)
@name_shifted_i32 = private constant [12 x i8] c"shifted_i32\00"
declare i64 @eq_i64(i64, i64)
declare i64 @ref_eq_i64(i64, i64)
@name_eq_i64 = private constant [7 x i8] c"eq_i64\00"
declare i64 @ne_swapped_i64(i64, i64)
declare i64 @ref_ne_swapped_i64(i64, i64)
@name_ne_swapped_i64 = private constant [15 x i8] c"ne_swapped_i64\00"
declare i64 @shifted_i64(i64, i64)
declare i64 @ref_shifted_i64(i64, i64)
@name_shifted_i64 = private constant [12 x i8] c"shifted_i64\00"
declare i64 @branch_bit(i64, i64)
declare i64 @ref_branch_bit(i64, i64)
@name_branch_bit = private constant [11 x i8] c"branch_bit\00"
declare i64 @narrow_i16(i64, i64)
declare i64 @ref_narrow_i16(i64, i64)
@name_narrow_i16 = private constant [11 x i8] c"narrow_i16\00"
declare i64 @shared_and(i64, i64)
declare i64 @ref_shared_and(i64, i64)
@name_shared_and = private constant [11 x i8] c"shared_and\00"
@values = private constant [10 x i64] [i64 0, i64 1, i64 -1, i64 6, i64 7, i64 56, i64 63, i64 4294967295, i64 -4294967296, i64 -9223372036854775808]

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
  %eq_i32 = call i64 @eq_i32(i64 %a, i64 %b)
  %ref_eq_i32 = call i64 @ref_eq_i32(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_eq_i32, i64 %eq_i32, i64 %ref_eq_i32)
  %ne_swapped_i32 = call i64 @ne_swapped_i32(i64 %a, i64 %b)
  %ref_ne_swapped_i32 = call i64 @ref_ne_swapped_i32(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_ne_swapped_i32, i64 %ne_swapped_i32, i64 %ref_ne_swapped_i32)
  %shifted_i32 = call i64 @shifted_i32(i64 %a, i64 %b)
  %ref_shifted_i32 = call i64 @ref_shifted_i32(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_shifted_i32, i64 %shifted_i32, i64 %ref_shifted_i32)
  %eq_i64 = call i64 @eq_i64(i64 %a, i64 %b)
  %ref_eq_i64 = call i64 @ref_eq_i64(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_eq_i64, i64 %eq_i64, i64 %ref_eq_i64)
  %ne_swapped_i64 = call i64 @ne_swapped_i64(i64 %a, i64 %b)
  %ref_ne_swapped_i64 = call i64 @ref_ne_swapped_i64(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_ne_swapped_i64, i64 %ne_swapped_i64, i64 %ref_ne_swapped_i64)
  %shifted_i64 = call i64 @shifted_i64(i64 %a, i64 %b)
  %ref_shifted_i64 = call i64 @ref_shifted_i64(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_shifted_i64, i64 %shifted_i64, i64 %ref_shifted_i64)
  %branch_bit = call i64 @branch_bit(i64 %a, i64 %b)
  %ref_branch_bit = call i64 @ref_branch_bit(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_branch_bit, i64 %branch_bit, i64 %ref_branch_bit)
  %narrow_i16 = call i64 @narrow_i16(i64 %a, i64 %b)
  %ref_narrow_i16 = call i64 @ref_narrow_i16(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_narrow_i16, i64 %narrow_i16, i64 %ref_narrow_i16)
  %shared_and = call i64 @shared_and(i64 %a, i64 %b)
  %ref_shared_and = call i64 @ref_shared_and(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_shared_and, i64 %shared_and, i64 %ref_shared_and)
  ret void
}

define i32 @main() {
entry:
  %failures = alloca i32
  store i32 0, ptr %failures
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i1, %outer_next ]
  %pa = getelementptr [10 x i64], ptr @values, i64 0, i64 %i
  %a = load i64, ptr %pa
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j1, %inner ]
  %pb = getelementptr [10 x i64], ptr @values, i64 0, i64 %j
  %b = load i64, ptr %pb
  call void @pair(ptr %failures, i64 %a, i64 %b)
  %j1 = add i64 %j, 1
  %inner_done = icmp eq i64 %j1, 10
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %i1 = add i64 %i, 1
  %outer_done = icmp eq i64 %i1, 10
  br i1 %outer_done, label %exit, label %outer
exit:
  %r = load i32, ptr %failures
  ret i32 %r
}
