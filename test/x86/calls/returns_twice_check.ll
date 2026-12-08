; Checks returns_twice.ll: each function returns through a longjmp, a
; siglongjmp, a __builtin_longjmp or the exit of a vfork child. A failed
; check prints its name, and the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@name0 = private constant [21 x i8] c"longjmp across calls\00"
@name1 = private constant [26 x i8] c"values live across setjmp\00"
@name2 = private constant [27 x i8] c"slots written after setjmp\00"
@name3 = private constant [17 x i8] c"vfork child exit\00"
@name4 = private constant [14 x i8] c"nested setjmp\00"
@name5 = private constant [10 x i8] c"sigsetjmp\00"
@name6 = private constant [17 x i8] c"__builtin_setjmp\00"
@name7 = private constant [17 x i8] c"volatile counter\00"
@name8 = private constant [19 x i8] c"store after setjmp\00"
@name9 = private constant [15 x i8] c"disjoint slots\00"
@name10 = private constant [14 x i8] c"demoted value\00"
@name11 = private constant [24 x i8] c"__builtin_setjmp alloca\00"

declare i32 @across(i32, i32, i32)
declare i32 @pressure(i32)
declare i32 @slots(i32)
declare i32 @child_path(i32)
declare i32 @nested(i32)
declare i32 @sig(i32)
declare i32 @builtin(i32)
declare i32 @counted(i32)
declare i32 @local_store(i32)
declare i32 @two_slots(i32)
declare i32 @demoted(i1, i32)
declare i32 @builtin_dynamic(i32)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %v0 = call i32 @across(i32 1, i32 2, i32 3)
  %c0 = icmp eq i32 %v0, 6123
  %e0 = call i32 @check(i1 %c0, ptr @name0)
  %s0 = add i32 0, %e0
  %v1 = call i32 @pressure(i32 9)
  %c1 = icmp eq i32 %v1, 526
  %e1 = call i32 @check(i1 %c1, ptr @name1)
  %s1 = add i32 %s0, %e1
  %v2 = call i32 @slots(i32 5)
  %c2 = icmp eq i32 %v2, 560
  %e2 = call i32 @check(i1 %c2, ptr @name2)
  %s2 = add i32 %s1, %e2
  %v3 = call i32 @child_path(i32 7)
  %c3 = icmp eq i32 %v3, 7021
  %e3 = call i32 @check(i1 %c3, ptr @name3)
  %s3 = add i32 %s2, %e3
  %v4 = call i32 @nested(i32 4)
  %c4 = icmp eq i32 %v4, 208
  %e4 = call i32 @check(i1 %c4, ptr @name4)
  %s4 = add i32 %s3, %e4
  %v5 = call i32 @sig(i32 10)
  %c5 = icmp eq i32 %v5, 31
  %e5 = call i32 @check(i1 %c5, ptr @name5)
  %s5 = add i32 %s4, %e5
  %v6 = call i32 @builtin(i32 3)
  %c6 = icmp eq i32 %v6, 16
  %e6 = call i32 @check(i1 %c6, ptr @name6)
  %s6 = add i32 %s5, %e6
  %v7 = call i32 @counted(i32 10)
  %c7 = icmp eq i32 %v7, 5
  %e7 = call i32 @check(i1 %c7, ptr @name7)
  %s7 = add i32 %s6, %e7
  %v8 = call i32 @local_store(i32 42)
  %c8 = icmp eq i32 %v8, 42
  %e8 = call i32 @check(i1 %c8, ptr @name8)
  %s8 = add i32 %s7, %e8
  %v9 = call i32 @two_slots(i32 17)
  %c9 = icmp eq i32 %v9, 17
  %e9 = call i32 @check(i1 %c9, ptr @name9)
  %s9 = add i32 %s8, %e9
  %v10 = call i32 @demoted(i1 true, i32 10)
  %c10 = icmp eq i32 %v10, 12
  %e10 = call i32 @check(i1 %c10, ptr @name10)
  %s10 = add i32 %s9, %e10
  %v11 = call i32 @builtin_dynamic(i32 64)
  %c11 = icmp eq i32 %v11, 1311
  %e11 = call i32 @check(i1 %c11, ptr @name11)
  %s11 = add i32 %s10, %e11
  ret i32 %s11
}
