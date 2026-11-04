; Exact oracle for carried updates, wrapping, exits and memory effects.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
@data = global [32 x i64] zeroinitializer, align 8
@out = global i64 0, align 8
@value_name = private constant [21 x i8] c"post-increment value\00"
@memory_name = private constant [22 x i8] c"post-increment stores\00"
@word_name = private constant [12 x i8] c"word update\00"
@descending_name = private constant [18 x i8] c"descending update\00"
@wrapping_name = private constant [16 x i8] c"wrapping update\00"
@old_name = private constant [15 x i8] c"live old value\00"
@ordinary_name = private constant [23 x i8] c"ordinary reassociation\00"
@different_name = private constant [27 x i8] c"different carried argument\00"
@cancelled_name = private constant [17 x i8] c"cancelled update\00"
@untested_name = private constant [19 x i8] c"independent branch\00"
declare i32 @puts(ptr)
declare i64 @post_increment_exit(ptr, i64)
declare i32 @post_increment_exit32(ptr, i32)
declare i64 @descending_exit(ptr, i64, i64)
declare i8 @wrapping_exit(ptr, i8, i8)
declare i64 @old_value_exit(ptr, i64)
declare i64 @ordinary_nested(ptr, i64)
declare i64 @different_carried_argument(ptr, i64)
declare i64 @cancelled_exit(ptr, i64)
declare i64 @untested_exit(ptr, i1)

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
  br label %case
case:
  %number = phi i64 [ 1, %entry ], [ %next_case, %advance ]
  %failures = phi i32 [ 0, %entry ], [ %f3, %advance ]
  %limit = mul i64 %number, 4
  br label %reset
reset:
  %i = phi i64 [ 0, %case ], [ %next_i, %reset ]
  %p = getelementptr [32 x i64], ptr @data, i64 0, i64 %i
  store i64 -1, ptr %p, align 8
  %next_i = add i64 %i, 1
  %reset_done = icmp eq i64 %next_i, 32
  br i1 %reset_done, label %run, label %reset
run:
  %actual = call i64 @post_increment_exit(ptr @data, i64 %limit)
  %expected = add i64 %limit, 1
  %ok = icmp eq i64 %actual, %expected
  %f1 = call i32 @check(i1 %ok, ptr @value_name, i32 %failures)
  br label %memory
memory:
  %j = phi i64 [ 0, %run ], [ %next_j, %memory ]
  %f = phi i32 [ %f1, %run ], [ %fm, %memory ]
  %q = getelementptr [32 x i64], ptr @data, i64 0, i64 %j
  %actual_memory = load i64, ptr %q, align 8
  %low = and i64 %j, 3
  %multiple = icmp eq i64 %low, 0
  %below = icmp ult i64 %j, %limit
  %written = and i1 %multiple, %below
  %expected_memory = select i1 %written, i64 %j, i64 -1
  %ok_memory = icmp eq i64 %actual_memory, %expected_memory
  %fm = call i32 @check(i1 %ok_memory, ptr @memory_name, i32 %f)
  %next_j = add i64 %j, 1
  %memory_done = icmp eq i64 %next_j, 32
  br i1 %memory_done, label %word, label %memory
word:
  %limit32 = trunc i64 %limit to i32
  %actual32 = call i32 @post_increment_exit32(ptr @out, i32 %limit32)
  %last32 = load i32, ptr @out, align 4
  %expected32 = add i32 %limit32, 1
  %expected_last32 = sub i32 %limit32, 4
  %ok32 = icmp eq i32 %actual32, %expected32
  %ok_last32 = icmp eq i32 %last32, %expected_last32
  %ok_word = and i1 %ok32, %ok_last32
  %f2 = call i32 @check(i1 %ok_word, ptr @word_name, i32 %fm)
  %old = call i64 @old_value_exit(ptr @out, i64 %limit)
  %last = load i64, ptr @out, align 8
  %expected_old = sub i64 %limit, 4
  %ok_old = icmp eq i64 %old, %expected_old
  %ok_last = icmp eq i64 %last, %expected_old
  %old_ok = and i1 %ok_old, %ok_last
  %f3 = call i32 @check(i1 %old_ok, ptr @old_name, i32 %f2)
  br label %advance
advance:
  %next_case = add i64 %number, 1
  %more = icmp ult i64 %next_case, 5
  br i1 %more, label %case, label %other
other:
  %down = call i64 @descending_exit(ptr @out, i64 40, i64 0)
  %down_last = load i64, ptr @out, align 8
  %down_ok1 = icmp eq i64 %down, -3
  %down_ok2 = icmp eq i64 %down_last, 4
  %down_ok = and i1 %down_ok1, %down_ok2
  %f4 = call i32 @check(i1 %down_ok, ptr @descending_name, i32 %f3)
  %wrap = call i8 @wrapping_exit(ptr @out, i8 -6, i8 10)
  %wrap_last = load i8, ptr @out, align 1
  %wrap_ok1 = icmp eq i8 %wrap, 11
  %wrap_ok2 = icmp eq i8 %wrap_last, 6
  %wrap_ok = and i1 %wrap_ok1, %wrap_ok2
  %f5 = call i32 @check(i1 %wrap_ok, ptr @wrapping_name, i32 %f4)
  %ordinary = call i64 @ordinary_nested(ptr @out, i64 9223372036854775805)
  %ordinary_last = load i64, ptr @out, align 8
  %ordinary_ok1 = icmp eq i64 %ordinary, -9223372036854775806
  %ordinary_ok2 = icmp eq i64 %ordinary_last, -9223372036854775807
  %ordinary_ok = and i1 %ordinary_ok1, %ordinary_ok2
  %f6 = call i32 @check(i1 %ordinary_ok, ptr @ordinary_name, i32 %f5)
  %different = call i64 @different_carried_argument(ptr @out, i64 24)
  %different_last = load i64, ptr @out, align 8
  %different_ok1 = icmp eq i64 %different, 21
  %different_ok2 = icmp eq i64 %different_last, 12
  %different_ok = and i1 %different_ok1, %different_ok2
  %f7 = call i32 @check(i1 %different_ok, ptr @different_name, i32 %f6)
  %cancelled = call i64 @cancelled_exit(ptr @out, i64 16)
  %cancelled_ok = icmp eq i64 %cancelled, 12
  %f8 = call i32 @check(i1 %cancelled_ok, ptr @cancelled_name, i32 %f7)
  %untested = call i64 @untested_exit(ptr @out, i1 false)
  %untested_last = load i64, ptr @out, align 8
  %untested_ok1 = icmp eq i64 %untested, 5
  %untested_ok2 = icmp eq i64 %untested_last, 0
  %untested_ok = and i1 %untested_ok1, %untested_ok2
  %f9 = call i32 @check(i1 %untested_ok, ptr @untested_name, i32 %f8)
  ret i32 %f9
}
