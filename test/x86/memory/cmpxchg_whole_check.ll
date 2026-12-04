target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@bad_join = private constant [8 x i8] c"CAS phi\00"
@bad_direct = private constant [11 x i8] c"CAS direct\00"

declare void @compare_and_copy(ptr, ptr, i128, i128, i1)
declare void @compare_direct(ptr, ptr, i128, i128)
declare i32 @puts(ptr)

define i32 @check(ptr %out, ptr %mem, i128 %old, i128 %new, i1 %success, ptr %name) {
  %flag = getelementptr { i128, i1 }, ptr %out, i32 0, i32 1
  %actual_old = load i128, ptr %out, align 16
  %actual_new = load i128, ptr %mem, align 16
  %succeeded = load i1, ptr %flag
  %a = icmp eq i128 %actual_old, %old
  %b = icmp eq i128 %actual_new, %new
  %c = icmp eq i1 %succeeded, %success
  %d = and i1 %a, %b
  %ok = and i1 %c, %d
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %mem = alloca i128, align 16
  %out = alloca { i128, i1 }, align 16
  store i128 36893488147419103233, ptr %mem, align 16
  call void @compare_and_copy(ptr %mem, ptr %out, i128 36893488147419103233, i128 55340232221128654852, i1 true)
  %a = call i32 @check(ptr %out, ptr %mem, i128 36893488147419103233, i128 55340232221128654852, i1 true, ptr @bad_join)
  call void @compare_and_copy(ptr %mem, ptr %out, i128 36893488147419103233, i128 1, i1 false)
  %b = call i32 @check(ptr %out, ptr %mem, i128 55340232221128654852, i128 55340232221128654852, i1 false, ptr @bad_join)
  call void @compare_direct(ptr %mem, ptr %out, i128 55340232221128654852, i128 36893488147419103233)
  %c = call i32 @check(ptr %out, ptr %mem, i128 55340232221128654852, i128 36893488147419103233, i1 true, ptr @bad_direct)
  %ab = add i32 %a, %b
  %abc = add i32 %ab, %c
  ret i32 %abc
}
