; Runs the calls of call_target_reload.ll through their slots: a failed
; check prints its name, and the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @folded(ptr, i64)
declare i64 @read_after(ptr, i64)
declare i64 @stack_arguments(ptr, i64)
declare i64 @dynamic(ptr, i64, i64)
declare i64 @variadic(ptr, i64)
declare i64 @pair(ptr, i64)
declare i32 @puts(ptr)

@keep = external global ptr
@calls = global i64 0
@failures = internal global i32 0
@name0 = private constant [7 x i8] c"folded\00"
@name1 = private constant [11 x i8] c"read_after\00"
@name2 = private constant [5 x i8] c"keep\00"
@name3 = private constant [16 x i8] c"stack_arguments\00"
@name4 = private constant [8 x i8] c"dynamic\00"
@name5 = private constant [9 x i8] c"variadic\00"
@name6 = private constant [5 x i8] c"pair\00"
@name7 = private constant [6 x i8] c"calls\00"

; Counts the calls and clobbers what a call may.
define void @g() {
  %n = load i64, ptr @calls
  %m = add i64 %n, 1
  store i64 %m, ptr @calls
  ret void
}

define i64 @triple(i64 %x) {
  %r = mul i64 %x, 3
  ret i64 %r
}

define i64 @weighted(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) {
  %bc = add i64 %b, %c
  %de = add i64 %d, %e
  %fg = add i64 %f, %g
  %h10 = mul i64 %h, 10
  %s1 = add i64 %bc, %de
  %s2 = add i64 %fg, %h10
  %s3 = add i64 %s1, %s2
  %a100 = mul i64 %a, 100
  %r = add i64 %s3, %a100
  ret i64 %r
}

define i64 @first_byte(ptr %a) {
  %b = load i8, ptr %a
  %r = zext i8 %b to i64
  ret i64 %r
}

define i64 @with_double(i64 %x, double %d) {
  %i = fptosi double %d to i64
  %r = mul i64 %x, %i
  ret i64 %r
}

define { i64, i64 } @two(i64 %x) {
  %a = add i64 %x, 1
  %b = add i64 %x, 2
  %r0 = insertvalue { i64, i64 } poison, i64 %a, 0
  %r1 = insertvalue { i64, i64 } %r0, i64 %b, 1
  ret { i64, i64 } %r1
}

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  %puts = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

define i32 @main() {
entry:
  ; 5 * 3 + 5
  %v0 = call i64 @folded(ptr @triple, i64 5)
  %ok0 = icmp eq i64 %v0, 20
  call void @check(i1 %ok0, ptr @name0)
  %v1 = call i64 @read_after(ptr @triple, i64 4)
  %ok1 = icmp eq i64 %v1, 16
  call void @check(i1 %ok1, ptr @name1)
  %k = load ptr, ptr @keep
  %ok2 = icmp eq ptr %k, @triple
  call void @check(i1 %ok2, ptr @name2)
  ; 9 * 100 + 1 + ... + 6 + 7 * 10, plus 9
  %v3 = call i64 @stack_arguments(ptr @weighted, i64 9)
  %ok3 = icmp eq i64 %v3, 1000
  call void @check(i1 %ok3, ptr @name3)
  %v4 = call i64 @dynamic(ptr @first_byte, i64 10, i64 24)
  %ok4 = icmp eq i64 %v4, 17
  call void @check(i1 %ok4, ptr @name4)
  %v5 = call i64 @variadic(ptr @with_double, i64 6)
  %ok5 = icmp eq i64 %v5, 18
  call void @check(i1 %ok5, ptr @name5)
  ; (3 + 1) * (3 + 2) + 3
  %v6 = call i64 @pair(ptr @two, i64 3)
  %ok6 = icmp eq i64 %v6, 23
  call void @check(i1 %ok6, ptr @name6)
  %n = load i64, ptr @calls
  %ok7 = icmp eq i64 %n, 12
  call void @check(i1 %ok7, ptr @name7)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
