; Execution checker compiled by cg_test.py, independently of the tested module.
; A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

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

@latch = private constant [24 x i8] c"multi-exit latch result\00"
@input = internal global [1024 x i8] zeroinitializer
declare i64 @multi_exit(ptr, i64)
define i32 @main() {
entry:
  br label %pattern_loop
pattern_loop:
  %pattern = phi i32 [0, %entry], [%next_pattern, %tested]
  %seed = phi i32 [12345, %entry], [%new_seed, %tested]
  br label %fill
fill:
  %i = phi i64 [0, %pattern_loop], [%next_i, %fill]
  %old_seed = phi i32 [%seed, %pattern_loop], [%new_seed, %fill]
  %mul = mul i32 %old_seed, 1664525
  %new_seed = add i32 %mul, 1013904223
  %random = urem i32 %new_seed, 3
  %homogeneous = icmp ult i32 %pattern, 3
  %v32 = select i1 %homogeneous, i32 %pattern, i32 %random
  %v = trunc i32 %v32 to i8
  %p = getelementptr i8, ptr @input, i64 %i
  store i8 %v, ptr %p
  %next_i = add i64 %i, 1
  %filled = icmp eq i64 %next_i, 1024
  br i1 %filled, label %length, label %fill
length:
  %n = phi i64 [1, %fill], [%next_n, %length]
  %last = sub i64 %n, 1
  %last_p = getelementptr i8, ptr @input, i64 %last
  %last_v = load i8, ptr %last_p
  %last_wide = zext i8 %last_v to i64
  %want = add i64 %last_wide, 1
  %actual = call i64 @multi_exit(ptr @input, i64 %n)
  %ok = icmp eq i64 %actual, %want
  call void @check(i1 %ok, ptr @latch)
  %next_n = add i64 %n, 1
  %done = icmp eq i64 %next_n, 1025
  br i1 %done, label %tested, label %length
tested:
  %next_pattern = add i32 %pattern, 1
  %all = icmp eq i32 %next_pattern, 4
  br i1 %all, label %exit, label %pattern_loop
exit:
  %nfail = load i32, ptr @failures
  ret i32 %nfail
}
