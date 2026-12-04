; Checks guarded_stack_load.ll: sunk reads see the stores before them and
; none after them.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare void @assignment_fill(i64)
declare i64 @stack_sunk(i64, i1)
declare i64 @stack_store_after(i64, i8, i1)

@grown = global i64 0
@name_fill = private constant [5 x i8] c"fill\00"
@name_sunk = private constant [5 x i8] c"sunk\00"
@name_sunk_no = private constant [8 x i8] c"sunk_no\00"
@name_after = private constant [6 x i8] c"after\00"
@name_after_no = private constant [9 x i8] c"after_no\00"

; Counts its calls; the string's own buffer always fits one character.
define void @grow(ptr %s) {
  %n = load i64, ptr @grown
  %m = add i64 %n, 1
  store i64 %m, ptr @grown
  ret void
}

define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  store i64 0, ptr @grown
  call void @assignment_fill(i64 100)
  %g = load i64, ptr @grown
  %ok0 = icmp eq i64 %g, 0
  %f0 = call i32 @check(i1 %ok0, ptr @name_fill)
  %a = call i64 @stack_sunk(i64 81985529216486895, i1 true)
  %ok1 = icmp eq i64 %a, 81985529216486895
  %f1 = call i32 @check(i1 %ok1, ptr @name_sunk)
  %b = call i64 @stack_sunk(i64 81985529216486895, i1 false)
  %ok2 = icmp eq i64 %b, 0
  %f2 = call i32 @check(i1 %ok2, ptr @name_sunk_no)
  %c = call i64 @stack_store_after(i64 81985529216486895, i8 -1, i1 true)
  %ok3 = icmp eq i64 %c, 81985529216486895
  %f3 = call i32 @check(i1 %ok3, ptr @name_after)
  %d = call i64 @stack_store_after(i64 81985529216486895, i8 -1, i1 false)
  %ok4 = icmp eq i64 %d, 81985529216486911
  %f4 = call i32 @check(i1 %ok4, ptr @name_after_no)
  %s1 = add i32 %f0, %f1
  %s2 = add i32 %s1, %f2
  %s3 = add i32 %s2, %f3
  %s4 = add i32 %s3, %f4
  ret i32 %s4
}
