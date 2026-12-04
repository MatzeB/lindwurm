; Count frames while unwinding through fixed and dynamic frame records. Values
; retained across each call check the pushed callee saves and their pops too.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

declare void @record_only()
declare i64 @record_call(ptr)
declare i64 @record_saved(i64, i64, ptr)
declare i64 @record_three(i64, i64, i64, ptr)
declare i64 @record_loop_two(i64)
declare i64 @record_loop_three(i64, i64)
declare i64 @record_dynamic(i64, i64, i64, ptr)
declare i64 @record_tail(ptr)
declare i64 @record_cold(i1, ptr)
declare i64 @record_saved_tail(i64, ptr)
declare i64 @record_dynamic_tail(i64, i64, ptr)
declare i64 @record_wrapped(i1, ptr)
declare i64 @record_cold_join(i1, i64, ptr)
declare i32 @_Unwind_Backtrace(ptr, ptr)
declare i32 @puts(ptr)

@call_name = private constant [12 x i8] c"record_call\00"
@saved_name = private constant [13 x i8] c"record_saved\00"
@three_name = private constant [13 x i8] c"record_three\00"
@dynamic_name = private constant [15 x i8] c"record_dynamic\00"
@tail_name = private constant [12 x i8] c"record_tail\00"
@cold_name = private constant [12 x i8] c"record_cold\00"
@saved_tail_name = private constant [18 x i8] c"record_saved_tail\00"
@dynamic_tail_name = private constant [20 x i8] c"record_dynamic_tail\00"
@wrapped_name = private constant [15 x i8] c"record_wrapped\00"
@fast_name = private constant [12 x i8] c"record_fast\00"
@join_name = private constant [17 x i8] c"record_cold_join\00"
@join_fast_name = private constant [17 x i8] c"record_join_fast\00"

@seen_depth = global i64 0, align 8
@loop_two_name = private constant [16 x i8] c"record_loop_two\00"
@loop_three_name = private constant [18 x i8] c"record_loop_three\00"
@loop_unwind_name = private constant [12 x i8] c"loop_unwind\00"

; The backtrace callback deliberately returns zero to continue unwinding.
define i32 @count_frame(ptr %context, ptr %count) uwtable {
  %old = load i64, ptr %count, align 8
  %new = add i64 %old, 1
  store i64 %new, ptr %count, align 8
  ret i32 0
}

define i64 @depth() uwtable {
  %count = alloca i64, align 8
  store i64 0, ptr %count, align 8
  %reason = notail call i32 @_Unwind_Backtrace(ptr @count_frame, ptr %count)
  %result = load i64, ptr %count, align 8
  ret i64 %result
}

define i32 @check(ptr %name, i64 %actual, i64 %expected) {
  %ok = icmp eq i64 %actual, %expected
  br i1 %ok, label %pass, label %fail
fail:
  %unused = call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i64 @record_sum(i64 %a, i64 %b) {
  %s = add i64 %a, %b
  ret i64 %s
}

define i64 @record_step(i64 %value) uwtable {
  %d = notail call i64 @depth()
  store volatile i64 %d, ptr @seen_depth, align 8
  ret i64 %value
}

define i32 @main() "frame-pointer"="all" uwtable {
  call void @record_only()
  %direct = notail call i64 @depth()
  %through = add i64 %direct, 1
  %with_one = add i64 %through, 1
  %call = call i64 @record_call(ptr @depth)
  %f0 = call i32 @check(ptr @call_name, i64 %call, i64 %with_one)
  %saved_expected = add i64 %through, 33
  %saved = call i64 @record_saved(i64 11, i64 22, ptr @depth)
  %f1 = call i32 @check(ptr @saved_name, i64 %saved, i64 %saved_expected)
  %three_expected = add i64 %through, 66
  %three = call i64 @record_three(i64 11, i64 22, i64 33, ptr @depth)
  %f2 = call i32 @check(ptr @three_name, i64 %three, i64 %three_expected)
  %dynamic_expected = add i64 %through, 80
  %dynamic = call i64 @record_dynamic(i64 29, i64 11, i64 22, ptr @depth)
  %f3 = call i32 @check(ptr @dynamic_name, i64 %dynamic, i64 %dynamic_expected)
  %tail = call i64 @record_tail(ptr @depth)
  %f4 = call i32 @check(ptr @tail_name, i64 %tail, i64 %direct)
  %slow = call i64 @record_cold(i1 true, ptr @depth)
  %f5 = call i32 @check(ptr @cold_name, i64 %slow, i64 %with_one)
  %fast = call i64 @record_cold(i1 false, ptr @depth)
  %f6 = call i32 @check(ptr @fast_name, i64 %fast, i64 7)
  %tail_expected = add i64 %through, 16
  %saved_tail = call i64 @record_saved_tail(i64 11, ptr @depth)
  %f7 = call i32 @check(ptr @saved_tail_name, i64 %saved_tail, i64 %tail_expected)
  %dynamic_tail = call i64 @record_dynamic_tail(i64 29, i64 11, ptr @depth)
  %f8 = call i32 @check(ptr @dynamic_tail_name, i64 %dynamic_tail, i64 %tail_expected)
  %wrapped = call i64 @record_wrapped(i1 true, ptr @depth)
  %f9 = call i32 @check(ptr @wrapped_name, i64 %wrapped, i64 %with_one)
  %two = call i64 @record_loop_two(i64 1)
  %f10 = call i32 @check(ptr @loop_two_name, i64 %two, i64 3)
  %two_depth = load volatile i64, ptr @seen_depth, align 8
  %loop_expected = add i64 %direct, 2
  %f11 = call i32 @check(ptr @loop_unwind_name, i64 %two_depth, i64 %loop_expected)
  %three_loop = call i64 @record_loop_three(i64 1, i64 3)
  %f12 = call i32 @check(ptr @loop_three_name, i64 %three_loop, i64 3)
  %three_depth = load volatile i64, ptr @seen_depth, align 8
  %f13 = call i32 @check(ptr @loop_unwind_name, i64 %three_depth, i64 %loop_expected)
  %s0 = add i32 %f0, %f1
  %s1 = add i32 %s0, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  %s4 = add i32 %s3, %f5
  %s5 = add i32 %s4, %f6
  %s6 = add i32 %s5, %f7
  %s7 = add i32 %s6, %f8
  %s8 = add i32 %s7, %f9
  %s9 = add i32 %s8, %f10
  %s10 = add i32 %s9, %f11
  %s11 = add i32 %s10, %f12
  %s12 = add i32 %s11, %f13
  %join = call i64 @record_cold_join(i1 true, i64 5, ptr @depth)
  %join_sum = add i64 %through, 5
  %join_expected = mul i64 %join_sum, 3
  %f14 = call i32 @check(ptr @join_name, i64 %join, i64 %join_expected)
  %join_fast = call i64 @record_cold_join(i1 false, i64 5, ptr @depth)
  %f15 = call i32 @check(ptr @join_fast_name, i64 %join_fast, i64 15)
  %s13 = add i32 %s12, %f14
  %s14 = add i32 %s13, %f15
  ret i32 %s14
}
