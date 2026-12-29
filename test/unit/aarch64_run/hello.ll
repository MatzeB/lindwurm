; printf from glibc, for the AArch64 run tests (test_aarch64_run.py).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

@format = private constant [16 x i8] c"hello, %s %d\0A\00\00\00"
@world = private constant [8 x i8] c"aarch64\00"

declare i32 @printf(ptr, ...)

define i32 @main() {
  %1 = call i32 (ptr, ...) @printf(ptr @format, ptr @world, i32 64)
  ret i32 0
}
