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
@name12 = private constant [21 x i8] c"invoke across a jump\00"
@name13 = private constant [17 x i8] c"invoke returning\00"
@name14 = private constant [15 x i8] c"invoked setjmp\00"
@name15 = private constant [17 x i8] c"result in memory\00"
@name16 = private constant [27 x i8] c"jump past result in memory\00"
@name17 = private constant [22 x i8] c"second return in xmm0\00"
@name18 = private constant [22 x i8] c"second return of i128\00"
@name20 = private constant [26 x i8] c"value between two setjmps\00"
@name19 = private constant [24 x i8] c"second return of a pair\00"
@name21 = private constant [16 x i8] c"stack arguments\00"
@name22 = private constant [10 x i8] c"no jumper\00"
@name23 = private constant [17 x i8] c"local nocallback\00"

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
declare i32 @invoked(i32)
declare i32 @invoked_setjmp(i32)
declare i32 @big_jump(i32)
declare i32 @twice_double(i32)
declare i32 @twice_i128(i32)
declare i32 @twice_pair(i32)
declare i32 @between(i32)
declare i32 @stack_arguments(i32)
declare i32 @no_jumper()
declare i32 @local_nocallback()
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
  %v12 = call i32 @invoked(i32 5)
  %c12 = icmp eq i32 %v12, 55
  %e12 = call i32 @check(i1 %c12, ptr @name12)
  %s12 = add i32 %s11, %e12
  %v13 = call i32 @invoked(i32 0)
  %c13 = icmp eq i32 %v13, 77
  %e13 = call i32 @check(i1 %c13, ptr @name13)
  %s13 = add i32 %s12, %e13
  %v14 = call i32 @invoked_setjmp(i32 9)
  %c14 = icmp eq i32 %v14, 9
  %e14 = call i32 @check(i1 %c14, ptr @name14)
  %s14 = add i32 %s13, %e14
  %v15 = call i32 @big_jump(i32 0)
  %c15 = icmp eq i32 %v15, 10
  %e15 = call i32 @check(i1 %c15, ptr @name15)
  %s15 = add i32 %s14, %e15
  %v16 = call i32 @big_jump(i32 4)
  %c16 = icmp eq i32 %v16, 104
  %e16 = call i32 @check(i1 %c16, ptr @name16)
  %s16 = add i32 %s15, %e16
  %v17 = call i32 @twice_double(i32 3)
  %c17 = icmp eq i32 %v17, 7
  %e17 = call i32 @check(i1 %c17, ptr @name17)
  %s17 = add i32 %s16, %e17
  %v18 = call i32 @twice_i128(i32 6)
  %c18 = icmp eq i32 %v18, 7006
  %e18 = call i32 @check(i1 %c18, ptr @name18)
  %s18 = add i32 %s17, %e18
  %v19 = call i32 @twice_pair(i32 5)
  %c19 = icmp eq i32 %v19, 7005
  %e19 = call i32 @check(i1 %c19, ptr @name19)
  %s19 = add i32 %s18, %e19
  %v20 = call i32 @between(i32 6)
  %c20 = icmp eq i32 %v20, 42
  %e20 = call i32 @check(i1 %c20, ptr @name20)
  %s20 = add i32 %s19, %e20
  %v21 = call i32 @stack_arguments(i32 2)
  %c21 = icmp eq i32 %v21, 7
  %e21 = call i32 @check(i1 %c21, ptr @name21)
  %s21 = add i32 %s20, %e21
  %v22 = call i32 @no_jumper()
  %c22 = icmp eq i32 %v22, 0
  %e22 = call i32 @check(i1 %c22, ptr @name22)
  %s22 = add i32 %s21, %e22
  %v23 = call i32 @local_nocallback()
  %c23 = icmp eq i32 %v23, 2
  %e23 = call i32 @check(i1 %c23, ptr @name23)
  %s23 = add i32 %s22, %e23
  ret i32 %s23
}
