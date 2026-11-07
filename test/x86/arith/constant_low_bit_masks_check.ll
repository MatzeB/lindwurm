target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"
declare i32 @puts(ptr)
declare i64 @mask33(i64)
@name_mask33 = private constant [7 x i8] c"mask33\00"
declare i64 @mask51(i64)
@name_mask51 = private constant [7 x i8] c"mask51\00"
declare i64 @mask63(i64)
@name_mask63 = private constant [7 x i8] c"mask63\00"
declare i64 @mask32(i64)
@name_mask32 = private constant [7 x i8] c"mask32\00"
declare i64 @mask_gap(i64)
@name_mask_gap = private constant [9 x i8] c"mask_gap\00"
declare i64 @mask_no_bmi2(i64)
@name_mask_no_bmi2 = private constant [13 x i8] c"mask_no_bmi2\00"
declare i64 @mask51_load(ptr)
declare i64 @mask51_shared(i64, ptr)
declare i1 @mask51_zero(i64)
@values = private constant [6 x i64] [i64 0, i64 -1, i64 1, i64 -9223372036854775808, i64 81985529216486895, i64 -81985529216486896]
@extra = private constant [6 x i8] c"extra\00"

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @exercise(ptr %function, i64 %mask, ptr %name) {
entry:
  br label %loop
loop:
  %index = phi i64 [0, %entry], [%next, %loop]
  %errors = phi i32 [0, %entry], [%sum, %loop]
  %p = getelementptr [6 x i64], ptr @values, i64 0, i64 %index
  %x = load i64, ptr %p, align 8
  %expected = and i64 %x, %mask
  %actual = call i64 %function(i64 %x)
  %equal = icmp eq i64 %actual, %expected
  %error = call i32 @check(i1 %equal, ptr %name)
  %sum = add i32 %errors, %error
  %next = add i64 %index, 1
  %done = icmp eq i64 %next, 6
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %sum
}

define i32 @main() {
  %out = alloca i64, align 8
  %e0 = call i32 @exercise(ptr @mask33, i64 8589934591, ptr @name_mask33)
  %sum0 = add i32 0, %e0
  %e1 = call i32 @exercise(ptr @mask51, i64 2251799813685247, ptr @name_mask51)
  %sum1 = add i32 %sum0, %e1
  %e2 = call i32 @exercise(ptr @mask63, i64 9223372036854775807, ptr @name_mask63)
  %sum2 = add i32 %sum1, %e2
  %e3 = call i32 @exercise(ptr @mask32, i64 4294967295, ptr @name_mask32)
  %sum3 = add i32 %sum2, %e3
  %e4 = call i32 @exercise(ptr @mask_gap, i64 2251799813685245, ptr @name_mask_gap)
  %sum4 = add i32 %sum3, %e4
  %e5 = call i32 @exercise(ptr @mask_no_bmi2, i64 2251799813685247, ptr @name_mask_no_bmi2)
  %sum5 = add i32 %sum4, %e5
  store i64 -1, ptr %out, align 8
  %load = call i64 @mask51_load(ptr %out)
  %load_ok = icmp eq i64 %load, 2251799813685247
  %shared = call i64 @mask51_shared(i64 -1, ptr %out)
  %shared_ok = icmp eq i64 %shared, 2251799813685247
  %stored = load i64, ptr %out, align 8
  %store_ok = icmp eq i64 %stored, 2251799813685247
  %zero = call i1 @mask51_zero(i64 -9223372036854775808)
  %nonzero = call i1 @mask51_zero(i64 1)
  %nonzero_ok = xor i1 %nonzero, true
  %a = and i1 %load_ok, %shared_ok
  %b = and i1 %store_ok, %zero
  %c = and i1 %a, %b
  %d = and i1 %c, %nonzero_ok
  %extra_error = call i32 @check(i1 %d, ptr @extra)
  %total = add i32 %sum5, %extra_error
  ret i32 %total
}
