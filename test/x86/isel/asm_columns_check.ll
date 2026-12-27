target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @columns(i64, i64)
declare i64 @choices(i64, double)
declare i64 @jump(i64)
declare i32 @puts(ptr)
@cols = constant [8 x i8] c"columns\00"
@regs = constant [8 x i8] c"choices\00"
@edge = constant [5 x i8] c"jump\00"

define i32 @check(i64 %actual, i64 %expected, ptr %message) {
  %ok = icmp eq i64 %actual, %expected
  br i1 %ok, label %good, label %bad
bad:
  call i32 @puts(ptr %message)
  ret i32 1
good:
  ret i32 0
}

define i32 @main() {
  %a = call i64 @columns(i64 44, i64 15)
  %b = call i64 @choices(i64 17, double 1.0)
  %c = call i64 @jump(i64 0)
  %e = call i32 @check(i64 %a, i64 67, ptr @cols)
  %f = call i32 @check(i64 %b, i64 22, ptr @regs)
  %g = call i32 @check(i64 %c, i64 2, ptr @edge)
  %h = add i32 %e, %f
  %i = add i32 %h, %g
  ret i32 %i
}
