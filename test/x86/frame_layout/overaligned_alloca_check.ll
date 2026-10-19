; Execution checker for overaligned_alloca.ll, compiled by cg_test.py
; independently of it. @use records the address it is given. A failed check
; prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@count = internal global i64 0
@seen = internal global [4 x i64] zeroinitializer
declare i32 @puts(ptr)
declare i32 @aligned(i32)
declare i32 @aligned_array(i32, i64)
declare i64 @aligned_arguments(i64, i64, i64, i64, i64, i64, i64, i64)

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

define void @use(ptr %p) {
  %k = load i64, ptr @count
  %k1 = add i64 %k, 1
  store i64 %k1, ptr @count
  %slot = getelementptr [4 x i64], ptr @seen, i64 0, i64 %k
  %address = ptrtoint ptr %p to i64
  store i64 %address, ptr %slot
  ret void
}

; Whether the address @use saw at `index` is a multiple of `alignment`.
define internal i1 @aligned_at(i64 %index, i64 %alignment) {
  %slot = getelementptr [4 x i64], ptr @seen, i64 0, i64 %index
  %address = load i64, ptr %slot
  %mask = sub i64 %alignment, 1
  %low = and i64 %address, %mask
  %ok = icmp eq i64 %low, 0
  ret i1 %ok
}

@aligned_value = private constant [14 x i8] c"aligned value\00"
@aligned_4096 = private constant [13 x i8] c"aligned 4096\00"
@aligned_64 = private constant [11 x i8] c"aligned 64\00"
@array_value = private constant [12 x i8] c"array value\00"
@array_2048 = private constant [11 x i8] c"array 2048\00"
@array_4096 = private constant [11 x i8] c"array 4096\00"
@arguments_value = private constant [16 x i8] c"arguments value\00"
@arguments_256 = private constant [14 x i8] c"arguments 256\00"

define i32 @main() {
  store i64 0, ptr @count
  %a = call i32 @aligned(i32 21)
  %a_ok = icmp eq i32 %a, 42
  call void @check(i1 %a_ok, ptr @aligned_value)
  %a4096 = call i1 @aligned_at(i64 0, i64 4096)
  call void @check(i1 %a4096, ptr @aligned_4096)
  %a64 = call i1 @aligned_at(i64 1, i64 64)
  call void @check(i1 %a64, ptr @aligned_64)

  store i64 0, ptr @count
  %d = call i32 @aligned_array(i32 7, i64 100)
  %d_ok = icmp eq i32 %d, 7
  call void @check(i1 %d_ok, ptr @array_value)
  %d2048 = call i1 @aligned_at(i64 0, i64 2048)
  call void @check(i1 %d2048, ptr @array_2048)
  %d4096 = call i1 @aligned_at(i64 1, i64 4096)
  call void @check(i1 %d4096, ptr @array_4096)

  store i64 0, ptr @count
  %g = call i64 @aligned_arguments(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 70, i64 800)
  %g_ok = icmp eq i64 %g, 870
  call void @check(i1 %g_ok, ptr @arguments_value)
  %g256 = call i1 @aligned_at(i64 0, i64 256)
  call void @check(i1 %g256, ptr @arguments_256)

  %failed = load i32, ptr @failures
  ret i32 %failed
}
