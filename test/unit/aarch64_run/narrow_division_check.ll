target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of narrow_division.ll and its llc copy (`ref_`) on
; every pair of edge values and reports those that differ.

declare i32 @puts(ptr)
declare i64 @divide_chain_i16(i64, i64)
declare i64 @ref_divide_chain_i16(i64, i64)
@name_divide_chain_i16 = private constant [17 x i8] c"divide_chain_i16\00"
declare i64 @bound_at_limit_i16(i64, i64)
declare i64 @ref_bound_at_limit_i16(i64, i64)
@name_bound_at_limit_i16 = private constant [19 x i8] c"bound_at_limit_i16\00"
declare i64 @wrapping_i16(i64, i64)
declare i64 @ref_wrapping_i16(i64, i64)
@name_wrapping_i16 = private constant [13 x i8] c"wrapping_i16\00"
declare i64 @signed_readers_i16(i64, i64)
declare i64 @ref_signed_readers_i16(i64, i64)
@name_signed_readers_i16 = private constant [19 x i8] c"signed_readers_i16\00"
declare i64 @loop_quotient_i16(i64, i64)
declare i64 @ref_loop_quotient_i16(i64, i64)
@name_loop_quotient_i16 = private constant [18 x i8] c"loop_quotient_i16\00"
declare i64 @divide_chain_i8(i64, i64)
declare i64 @ref_divide_chain_i8(i64, i64)
@name_divide_chain_i8 = private constant [16 x i8] c"divide_chain_i8\00"
declare i64 @bound_at_limit_i8(i64, i64)
declare i64 @ref_bound_at_limit_i8(i64, i64)
@name_bound_at_limit_i8 = private constant [18 x i8] c"bound_at_limit_i8\00"
declare i64 @wrapping_i8(i64, i64)
declare i64 @ref_wrapping_i8(i64, i64)
@name_wrapping_i8 = private constant [12 x i8] c"wrapping_i8\00"
declare i64 @signed_readers_i8(i64, i64)
declare i64 @ref_signed_readers_i8(i64, i64)
@name_signed_readers_i8 = private constant [18 x i8] c"signed_readers_i8\00"
declare i64 @loop_quotient_i8(i64, i64)
declare i64 @ref_loop_quotient_i8(i64, i64)
@name_loop_quotient_i8 = private constant [17 x i8] c"loop_quotient_i8\00"
@values = private constant [9 x i64] [i64 0, i64 1, i64 2, i64 7, i64 15, i64 127, i64 128, i64 255, i64 -1]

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
  %divide_chain_i16 = call i64 @divide_chain_i16(i64 %a, i64 %b)
  %ref_divide_chain_i16 = call i64 @ref_divide_chain_i16(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_divide_chain_i16, i64 %divide_chain_i16, i64 %ref_divide_chain_i16)
  %bound_at_limit_i16 = call i64 @bound_at_limit_i16(i64 %a, i64 %b)
  %ref_bound_at_limit_i16 = call i64 @ref_bound_at_limit_i16(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_bound_at_limit_i16, i64 %bound_at_limit_i16, i64 %ref_bound_at_limit_i16)
  %wrapping_i16 = call i64 @wrapping_i16(i64 %a, i64 %b)
  %ref_wrapping_i16 = call i64 @ref_wrapping_i16(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_wrapping_i16, i64 %wrapping_i16, i64 %ref_wrapping_i16)
  %signed_readers_i16 = call i64 @signed_readers_i16(i64 %a, i64 %b)
  %ref_signed_readers_i16 = call i64 @ref_signed_readers_i16(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_signed_readers_i16, i64 %signed_readers_i16, i64 %ref_signed_readers_i16)
  %loop_quotient_i16 = call i64 @loop_quotient_i16(i64 %a, i64 %b)
  %ref_loop_quotient_i16 = call i64 @ref_loop_quotient_i16(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_loop_quotient_i16, i64 %loop_quotient_i16, i64 %ref_loop_quotient_i16)
  %divide_chain_i8 = call i64 @divide_chain_i8(i64 %a, i64 %b)
  %ref_divide_chain_i8 = call i64 @ref_divide_chain_i8(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_divide_chain_i8, i64 %divide_chain_i8, i64 %ref_divide_chain_i8)
  %bound_at_limit_i8 = call i64 @bound_at_limit_i8(i64 %a, i64 %b)
  %ref_bound_at_limit_i8 = call i64 @ref_bound_at_limit_i8(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_bound_at_limit_i8, i64 %bound_at_limit_i8, i64 %ref_bound_at_limit_i8)
  %wrapping_i8 = call i64 @wrapping_i8(i64 %a, i64 %b)
  %ref_wrapping_i8 = call i64 @ref_wrapping_i8(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_wrapping_i8, i64 %wrapping_i8, i64 %ref_wrapping_i8)
  %signed_readers_i8 = call i64 @signed_readers_i8(i64 %a, i64 %b)
  %ref_signed_readers_i8 = call i64 @ref_signed_readers_i8(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_signed_readers_i8, i64 %signed_readers_i8, i64 %ref_signed_readers_i8)
  %loop_quotient_i8 = call i64 @loop_quotient_i8(i64 %a, i64 %b)
  %ref_loop_quotient_i8 = call i64 @ref_loop_quotient_i8(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_loop_quotient_i8, i64 %loop_quotient_i8, i64 %ref_loop_quotient_i8)
  ret void
}

define i32 @main() {
entry:
  %failures = alloca i32
  store i32 0, ptr %failures
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i1, %outer_next ]
  %pa = getelementptr [9 x i64], ptr @values, i64 0, i64 %i
  %a = load i64, ptr %pa
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j1, %inner ]
  %pb = getelementptr [9 x i64], ptr @values, i64 0, i64 %j
  %b = load i64, ptr %pb
  call void @pair(ptr %failures, i64 %a, i64 %b)
  %j1 = add i64 %j, 1
  %inner_done = icmp eq i64 %j1, 9
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %i1 = add i64 %i, 1
  %outer_done = icmp eq i64 %i1, 9
  br i1 %outer_done, label %exit, label %outer
exit:
  %r = load i32, ptr %failures
  ret i32 %r
}
