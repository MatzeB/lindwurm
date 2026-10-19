; Execution checker for rounding_mode.ll, compiled by cg_test.py
; independently of it. A failed check prints its name; main returns the
; number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)
declare i32 @get()
declare void @set(i32)
declare void @set_upward()
declare void @set_nearest()
declare double @add(double, double)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

; Sets `mode` and checks that it reads back and how 1 + 2^-60 and
; -1 - 2^-60 round: up to the next double above 1, down to the one below
; -1, or to 1 and -1.
define internal void @check_mode(i32 %mode, double %positive, double %negative, ptr %name) {
  call void @set(i32 %mode)
  %read = call i32 @get()
  %same = icmp eq i32 %read, %mode
  %p = call double @add(double 1.0, double 0x3C30000000000000)
  %n = call double @add(double -1.0, double 0xBC30000000000000)
  %p_ok = fcmp oeq double %p, %positive
  %n_ok = fcmp oeq double %n, %negative
  %sums = and i1 %p_ok, %n_ok
  %ok = and i1 %same, %sums
  call void @check(i1 %ok, ptr %name)
  ret void
}

@zero = private constant [12 x i8] c"toward zero\00"
@nearest = private constant [8 x i8] c"nearest\00"
@upward = private constant [7 x i8] c"upward\00"
@downward = private constant [9 x i8] c"downward\00"
@upward_constant = private constant [16 x i8] c"upward constant\00"
@nearest_constant = private constant [17 x i8] c"nearest constant\00"

define i32 @main() {
  %start = call i32 @get()
  %default = icmp eq i32 %start, 1
  call void @check(i1 %default, ptr @nearest)
  call void @check_mode(i32 0, double 1.0, double -1.0, ptr @zero)
  call void @check_mode(i32 2, double 0x3FF0000000000001, double -1.0, ptr @upward)
  call void @check_mode(i32 3, double 1.0, double 0xBFF0000000000001, ptr @downward)
  call void @check_mode(i32 1, double 1.0, double -1.0, ptr @nearest)
  call void @set_upward()
  %up = call i32 @get()
  %up_sum = call double @add(double 1.0, double 0x3C30000000000000)
  %up_mode = icmp eq i32 %up, 2
  %up_rounded = fcmp oeq double %up_sum, 0x3FF0000000000001
  %up_ok = and i1 %up_mode, %up_rounded
  call void @check(i1 %up_ok, ptr @upward_constant)
  call void @set_nearest()
  %near = call i32 @get()
  %near_sum = call double @add(double 1.0, double 0x3C30000000000000)
  %near_mode = icmp eq i32 %near, 1
  %near_rounded = fcmp oeq double %near_sum, 1.0
  %near_ok = and i1 %near_mode, %near_rounded
  call void @check(i1 %near_ok, ptr @nearest_constant)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
