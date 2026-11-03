; Runs constant_folds.ll (cg.constant_folds.t): each function's results
; against values worked out by hand, and the number of calls of @tick. The
; exit status is the number of failed checks.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@ticks = global i32 0

@after_call_name = private constant [11 x i8] c"after_call\00"
@scalar_name = private constant [18 x i8] c"scalar_after_call\00"
@pressure_name = private constant [9 x i8] c"pressure\00"
@join_left_name = private constant [10 x i8] c"join left\00"
@join_right_name = private constant [11 x i8] c"join right\00"
@ticks_name = private constant [6 x i8] c"ticks\00"

@after_call_expect = private constant [2 x <4 x i32>] [<4 x i32> <i32 2, i32 6, i32 12, i32 20>, <4 x i32> <i32 26, i32 38, i32 52, i32 68>]
@pressure_expect = private constant <4 x float> <float 308.0, float 351.75, float 400.5, float 454.3125>

declare void @after_call(ptr, i64)
declare double @scalar_after_call(ptr, i64)
declare void @pressure(ptr, i64)
declare void @join(ptr, ptr, ptr, i1)
declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)

define void @tick() {
  %t = load i32, ptr @ticks
  %t1 = add i32 %t, 1
  store i32 %t1, ptr @ticks
  ret void
}

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %v = alloca [2 x <4 x i32>], align 16
  store <4 x i32> <i32 1, i32 2, i32 3, i32 4>, ptr %v
  %v1 = getelementptr <4 x i32>, ptr %v, i64 1
  store <4 x i32> <i32 5, i32 6, i32 7, i32 8>, ptr %v1
  call void @after_call(ptr %v, i64 2)
  %c0 = call i32 @memcmp(ptr %v, ptr @after_call_expect, i64 32)
  %ok0 = icmp eq i32 %c0, 0
  %f0 = call i32 @check(i1 %ok0, ptr @after_call_name)

  %d = alloca [3 x double], align 8
  store double 1.0, ptr %d
  %d1 = getelementptr double, ptr %d, i64 1
  store double 2.0, ptr %d1
  %d2 = getelementptr double, ptr %d, i64 2
  store double 4.0, ptr %d2
  %s = call double @scalar_after_call(ptr %d, i64 3)
  %ok1 = fcmp oeq double %s, -0.5
  %f1 = call i32 @check(i1 %ok1, ptr @scalar_name)

  %w = alloca [8 x <4 x float>], align 16
  br label %fill
fill:
  %k = phi i64 [ 0, %0 ], [ %k1, %fill ]
  %wk = getelementptr <4 x float>, ptr %w, i64 %k
  store <4 x float> <float 1.0, float 1.0, float 1.0, float 1.0>, ptr %wk
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, 8
  br i1 %more, label %fill, label %filled
filled:
  call void @pressure(ptr %w, i64 1)
  %c2 = call i32 @memcmp(ptr %w, ptr @pressure_expect, i64 16)
  %ok2 = icmp eq i32 %c2, 0
  %f2 = call i32 @check(i1 %ok2, ptr @pressure_name)

  %p = alloca double, align 8
  %q = alloca double, align 8
  %out = alloca double, align 8
  store double 3.0, ptr %p
  store double 5.0, ptr %q
  call void @join(ptr %p, ptr %q, ptr %out, i1 true)
  %l = load double, ptr %out
  %ok3 = fcmp oeq double %l, 2.25
  %f3 = call i32 @check(i1 %ok3, ptr @join_left_name)
  call void @join(ptr %p, ptr %q, ptr %out, i1 false)
  %r = load double, ptr %out
  %ok4 = fcmp oeq double %r, 12.25
  %f4 = call i32 @check(i1 %ok4, ptr @join_right_name)

  %t = load i32, ptr @ticks
  %ok5 = icmp eq i32 %t, 9
  %f5 = call i32 @check(i1 %ok5, ptr @ticks_name)

  %s1 = add i32 %f0, %f1
  %s2 = add i32 %s1, %f2
  %s3 = add i32 %s2, %f3
  %s4 = add i32 %s3, %f4
  %s5 = add i32 %s4, %f5
  ret i32 %s5
}
