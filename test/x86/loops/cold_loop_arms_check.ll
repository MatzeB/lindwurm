target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@recoveries = internal global i32 0
@hot_name = private constant [9 x i8] c"hot path\00"
@retry_name = private constant [11 x i8] c"retry path\00"
@cold_name = private constant [10 x i8] c"cold path\00"
@no_hot_name = private constant [12 x i8] c"no call hot\00"
@no_retry_name = private constant [14 x i8] c"no call retry\00"
@no_cold_name = private constant [13 x i8] c"no call cold\00"
@count_name = private constant [15 x i8] c"recovery count\00"

declare double @cold_loop_arms(double, i32)
declare double @cold_loop_no_hot_call(double, i32)
declare i32 @puts(ptr)

define double @recover(double %x) {
  %n = load volatile i32, ptr @recoveries
  %next = add i32 %n, 1
  store volatile i32 %next, ptr @recoveries
  ret double 16.0
}

define double @observe(double %x) {
  ret double %x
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
  %hot = call double @cold_loop_arms(double 2.0, i32 3)
  %hot_ok = fcmp oeq double %hot, 29.0
  %h = call i32 @check(i1 %hot_ok, ptr @hot_name)
  %retry = call double @cold_loop_arms(double 0.0, i32 3)
  %retry_ok = fcmp oeq double %retry, 12.0
  %r = call i32 @check(i1 %retry_ok, ptr @retry_name)
  %sum0 = add i32 %h, %r
  %cold = call double @cold_loop_arms(double 0x7FF0000000000001, i32 3)
  %cold_ok = fcmp oeq double %cold, 48.0
  %c = call i32 @check(i1 %cold_ok, ptr @cold_name)
  %sum1 = add i32 %sum0, %c
  %no_hot = call double @cold_loop_no_hot_call(double 2.0, i32 3)
  %no_hot_ok = fcmp oeq double %no_hot, 29.0
  %nh = call i32 @check(i1 %no_hot_ok, ptr @no_hot_name)
  %sum3 = add i32 %sum1, %nh
  %no_retry = call double @cold_loop_no_hot_call(double 0.0, i32 3)
  %no_retry_ok = fcmp oeq double %no_retry, 12.0
  %nr = call i32 @check(i1 %no_retry_ok, ptr @no_retry_name)
  %sum4 = add i32 %sum3, %nr
  %no_cold = call double @cold_loop_no_hot_call(double 0x7FF0000000000001, i32 3)
  %no_cold_ok = fcmp oeq double %no_cold, 48.0
  %nc = call i32 @check(i1 %no_cold_ok, ptr @no_cold_name)
  %sum5 = add i32 %sum4, %nc
  %count = load volatile i32, ptr @recoveries
  %count_ok = icmp eq i32 %count, 6
  %n = call i32 @check(i1 %count_ok, ptr @count_name)
  %sum2 = add i32 %sum5, %n
  ret i32 %sum2
}
