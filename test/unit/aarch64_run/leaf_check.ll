; Calls leaf.ll's @add_shifted and returns the number of failed checks.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

@small = private constant [6 x i8] c"small\00"
@negative = private constant [9 x i8] c"negative\00"
@failed = private constant [8 x i8] c"FAILED:\00"

declare i64 @add_shifted(i64, i64)
declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail

pass:
  ret i32 0

fail:
  %1 = call i32 @puts(ptr @failed)
  %2 = call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %a = call i64 @add_shifted(i64 2, i64 5)
  %a.ok = icmp eq i64 %a, 42
  %f1 = call i32 @check(i1 %a.ok, ptr @small)
  %b = call i64 @add_shifted(i64 -100, i64 -1)
  %b.ok = icmp eq i64 %b, -108
  %f2 = call i32 @check(i1 %b.ok, ptr @negative)
  %failures = add i32 %f1, %f2
  ret i32 %failures
}
