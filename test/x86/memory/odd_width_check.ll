target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@cell = internal global i64 -1, align 8
@name24 = private constant [8 x i8] c"store24\00"
@name40 = private constant [8 x i8] c"store40\00"
@name36 = private constant [8 x i8] c"store36\00"

declare i32 @puts(ptr)
declare void @store24(ptr, i32)
declare void @store40(ptr, i64)
declare void @store36(ptr, i64)

define internal void @check(i64 %expected, ptr %name) {
entry:
  %actual = load i64, ptr @cell, align 8
  %ok = icmp eq i64 %actual, %expected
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

define i32 @main() {
entry:
  ; Store the low part of 0xfedcba9876543210 into an all-ones cell each time.
  call void @store24(ptr @cell, i32 1985229328)
  call void @check(i64 -11259376, ptr @name24)
  store i64 -1, ptr @cell, align 8
  call void @store40(ptr @cell, i64 -81985529216486896)
  call void @check(i64 -444691369456, ptr @name40)
  store i64 -1, ptr @cell, align 8
  call void @store36(ptr @cell, i64 -81985529216486896)
  call void @check(i64 -1063166660080, ptr @name36)
  %result = load i32, ptr @failures
  ret i32 %result
}
