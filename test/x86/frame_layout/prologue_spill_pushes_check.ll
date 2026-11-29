; Runs the functions of prologue_spill_pushes.ll, whose spills the frame
; setup pushes. g records what it is passed and how many frames unwinding
; finds above it: through a pushed frame as many as through one that only
; calls (@through_call). Silent success; failures print their names.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @computed(i64, i64, i64)
declare i64 @wrapped(i64, i64, i64)
declare i64 @framed(i64, i64)
declare i64 @late(i64)
declare i32 @_Unwind_Backtrace(ptr, ptr)
declare i32 @puts(ptr)

@sum = global i64 0, align 8
@depth = global i64 0, align 8

@computed_value = private constant [15 x i8] c"computed value\00"
@computed_args = private constant [14 x i8] c"computed args\00"
@computed_depth = private constant [15 x i8] c"computed depth\00"
@wrapped_fast = private constant [13 x i8] c"wrapped fast\00"
@wrapped_value = private constant [14 x i8] c"wrapped value\00"
@wrapped_args = private constant [13 x i8] c"wrapped args\00"
@wrapped_depth = private constant [14 x i8] c"wrapped depth\00"
@framed_value = private constant [13 x i8] c"framed value\00"
@framed_args = private constant [12 x i8] c"framed args\00"
@framed_depth = private constant [13 x i8] c"framed depth\00"
@late_value = private constant [11 x i8] c"late value\00"
@late_args = private constant [10 x i8] c"late args\00"
@late_depth = private constant [11 x i8] c"late depth\00"

; The backtrace callback deliberately returns zero to continue unwinding.
define i32 @count_frame(ptr %context, ptr %count) uwtable {
  %old = load i64, ptr %count, align 8
  %new = add i64 %old, 1
  store i64 %new, ptr %count, align 8
  ret i32 0
}

define void @g(i64 %value) uwtable {
  %count = alloca i64, align 8
  store i64 0, ptr %count, align 8
  %reason = notail call i32 @_Unwind_Backtrace(ptr @count_frame, ptr %count)
  %frames = load i64, ptr %count, align 8
  store i64 %frames, ptr @depth, align 8
  %old = load i64, ptr @sum, align 8
  %new = add i64 %old, %value
  store i64 %new, ptr @sum, align 8
  ret void
}

define i64 @h() uwtable {
  ret i64 40
}

; A frame between main and g that only calls: the depth to expect.
define void @through_call(i64 %value) uwtable {
  notail call void @g(i64 %value)
  ret void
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

; The value, the sum of g's arguments and g's depth after one call.
define i32 @check_call(ptr %value_name, i64 %value, i64 %expected, ptr %args_name, i64 %args, ptr %depth_name, i64 %depth) {
  %f0 = call i32 @check(ptr %value_name, i64 %value, i64 %expected)
  %sum = load i64, ptr @sum, align 8
  %f1 = call i32 @check(ptr %args_name, i64 %sum, i64 %args)
  %frames = load i64, ptr @depth, align 8
  %f2 = call i32 @check(ptr %depth_name, i64 %frames, i64 %depth)
  store i64 0, ptr @sum, align 8
  store i64 0, ptr @depth, align 8
  %a = add i32 %f0, %f1
  %b = add i32 %a, %f2
  ret i32 %b
}

define i32 @main() uwtable {
  call void @through_call(i64 0)
  %expected = load i64, ptr @depth, align 8
  store i64 0, ptr @sum, align 8
  %c = call i64 @computed(i64 1, i64 2, i64 3)
  %f0 = call i32 @check_call(ptr @computed_value, i64 %c, i64 6, ptr @computed_args, i64 3, ptr @computed_depth, i64 %expected)
  %fast = call i64 @wrapped(i64 7, i64 8, i64 0)
  %f1 = call i32 @check(ptr @wrapped_fast, i64 %fast, i64 7)
  %w = call i64 @wrapped(i64 7, i64 8, i64 9)
  %f2 = call i32 @check_call(ptr @wrapped_value, i64 %w, i64 15, ptr @wrapped_args, i64 16, ptr @wrapped_depth, i64 %expected)
  %r = call i64 @framed(i64 10, i64 20)
  %f3 = call i32 @check_call(ptr @framed_value, i64 %r, i64 30, ptr @framed_args, i64 30, ptr @framed_depth, i64 %expected)
  %l = call i64 @late(i64 2)
  %f4 = call i32 @check_call(ptr @late_value, i64 %l, i64 42, ptr @late_args, i64 42, ptr @late_depth, i64 %expected)
  %s0 = add i32 %f0, %f1
  %s1 = add i32 %s0, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  ret i32 %s3
}
