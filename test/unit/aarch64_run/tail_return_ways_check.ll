target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Defines the callees of tail_return_ways.ll and compares each function's
; results and effects with its llc copy (`ref_`).

declare i32 @puts(ptr)
declare i64 @lifetime_end(i1, i64)
declare i64 @ref_lifetime_end(i1, i64)
declare void @unused_result(i1, i64)
declare void @ref_unused_result(i1, i64)
declare i64 @nested_join(i32, i64, ptr)
declare i64 @ref_nested_join(i32, i64, ptr)
declare i64 @stack_arguments(i1, i64)
declare i64 @ref_stack_arguments(i1, i64)
declare i64 @lifetime_stack_arguments(i1, i64)
declare i64 @ref_lifetime_stack_arguments(i1, i64)

@calls = global i64 0
@lifetime.name = private constant [13 x i8] c"lifetime_end\00"
@unused.name = private constant [14 x i8] c"unused_result\00"
@nested.name = private constant [12 x i8] c"nested_join\00"
@stack.name = private constant [16 x i8] c"stack_arguments\00"
@lstack.name = private constant [25 x i8] c"lifetime_stack_arguments\00"

define i64 @f(i64 %x) {
  %n = load i64, ptr @calls, align 8
  %n1 = add i64 %n, 1
  store i64 %n1, ptr @calls, align 8
  %r = mul i64 %x, 3
  ret i64 %r
}

define void @use(ptr %p) {
  store i64 5, ptr %p, align 8
  ret void
}

define i64 @many(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h, i64 %i, i64 %j) {
  %s1 = add i64 %a, %b
  %s2 = add i64 %s1, %i
  %s3 = mul i64 %s2, %j
  ret i64 %s3
}

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  call i32 @puts(ptr %name)
  ret i32 1
}


define i32 @main() {
  %q = alloca i64, align 8
  store i64 41, ptr %q, align 8
  %l0 = call i64 @lifetime_end(i1 true, i64 4)
  %l1 = call i64 @ref_lifetime_end(i1 true, i64 4)
  %l2 = call i64 @lifetime_end(i1 false, i64 4)
  %l3 = call i64 @ref_lifetime_end(i1 false, i64 4)
  %le0 = icmp eq i64 %l0, %l1
  %le1 = icmp eq i64 %l2, %l3
  %le = and i1 %le0, %le1
  %r0 = call i32 @check(i1 %le, ptr @lifetime.name)
  %c0 = load i64, ptr @calls, align 8
  call void @unused_result(i1 true, i64 1)
  %c1 = load i64, ptr @calls, align 8
  call void @ref_unused_result(i1 true, i64 1)
  %c2 = load i64, ptr @calls, align 8
  call void @unused_result(i1 false, i64 1)
  %c3 = load i64, ptr @calls, align 8
  %d0 = sub i64 %c1, %c0
  %d1 = sub i64 %c2, %c1
  %ue0 = icmp eq i64 %d0, %d1
  %ue1 = icmp eq i64 %c3, %c2
  %ue = and i1 %ue0, %ue1
  %r1 = call i32 @check(i1 %ue, ptr @unused.name)
  %n0 = call i64 @nested_join(i32 0, i64 6, ptr %q)
  %n1 = call i64 @ref_nested_join(i32 0, i64 6, ptr %q)
  %n2 = call i64 @nested_join(i32 1, i64 6, ptr %q)
  %n3 = call i64 @ref_nested_join(i32 1, i64 6, ptr %q)
  %n4 = call i64 @nested_join(i32 2, i64 6, ptr %q)
  %n5 = call i64 @ref_nested_join(i32 2, i64 6, ptr %q)
  %ne0 = icmp eq i64 %n0, %n1
  %ne1 = icmp eq i64 %n2, %n3
  %ne2 = icmp eq i64 %n4, %n5
  %ne3 = and i1 %ne0, %ne1
  %ne = and i1 %ne3, %ne2
  %r2 = call i32 @check(i1 %ne, ptr @nested.name)
  %s0 = call i64 @stack_arguments(i1 true, i64 3)
  %s1 = call i64 @ref_stack_arguments(i1 true, i64 3)
  %s2 = call i64 @stack_arguments(i1 false, i64 3)
  %s3 = call i64 @ref_stack_arguments(i1 false, i64 3)
  %se0 = icmp eq i64 %s0, %s1
  %se1 = icmp eq i64 %s2, %s3
  %se = and i1 %se0, %se1
  %r3 = call i32 @check(i1 %se, ptr @stack.name)
  %ls0 = call i64 @lifetime_stack_arguments(i1 true, i64 3)
  %ls1 = call i64 @ref_lifetime_stack_arguments(i1 true, i64 3)
  %ls2 = call i64 @lifetime_stack_arguments(i1 false, i64 3)
  %ls3 = call i64 @ref_lifetime_stack_arguments(i1 false, i64 3)
  %lse0 = icmp eq i64 %ls0, %ls1
  %lse1 = icmp eq i64 %ls2, %ls3
  %lse = and i1 %lse0, %lse1
  %r4 = call i32 @check(i1 %lse, ptr @lstack.name)
  %t0 = add i32 %r0, %r1
  %t1 = add i32 %t0, %r2
  %t2 = add i32 %t1, %r3
  %t = add i32 %t2, %r4
  ret i32 %t
}
