; Runs the functions of read_modify_write_flags.ll: a failed check prints its
; number, and the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@calls = global i32 0
@format = private constant [11 x i8] c"failed %d\0A\00"

declare i32 @printf(ptr, ...)
declare i32 @decrement_is_zero(ptr)
declare i32 @subtract_is_negative(ptr, i32)
declare i32 @mask_is_nonzero(ptr)
declare i32 @increment_is_positive(ptr)
declare i32 @decrement_then_call(ptr)
declare i32 @compared_later(ptr, i1)

define void @clobber() {
  %c = load i32, ptr @calls
  %n = add i32 %c, 1
  store i32 %n, ptr @calls
  ret void
}

define i32 @check(i32 %number, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %f = add i32 %failures, 1
  ret i32 %f
pass:
  ret i32 %failures
}

define i32 @main() {
  %m = alloca i64
  %w = alloca i32

  store i64 2, ptr %m
  %a1 = call i32 @decrement_is_zero(ptr %m)
  %a2 = call i32 @decrement_is_zero(ptr %m)
  %a3 = load i64, ptr %m
  %c1 = icmp eq i32 %a1, 0
  %c2 = icmp eq i32 %a2, 1
  %c3 = icmp eq i64 %a3, 0
  %c12 = and i1 %c1, %c2
  %ca = and i1 %c12, %c3
  %f1 = call i32 @check(i32 1, i1 %ca, i32 0)

  store i32 5, ptr %w
  %b1 = call i32 @subtract_is_negative(ptr %w, i32 3)
  %b2 = call i32 @subtract_is_negative(ptr %w, i32 3)
  %b3 = load i32, ptr %w
  %d1 = icmp eq i32 %b1, 0
  %d2 = icmp eq i32 %b2, 1
  %d3 = icmp eq i32 %b3, -1
  %d12 = and i1 %d1, %d2
  %cb = and i1 %d12, %d3
  %f2 = call i32 @check(i32 2, i1 %cb, i32 %f1)

  store i32 6, ptr %w
  %e1 = call i32 @mask_is_nonzero(ptr %w)
  store i32 3, ptr %w
  %e2 = call i32 @mask_is_nonzero(ptr %w)
  %g1 = icmp eq i32 %e1, 7
  %g2 = icmp eq i32 %e2, 9
  %cc = and i1 %g1, %g2
  %f3 = call i32 @check(i32 3, i1 %cc, i32 %f2)

  store i32 -1, ptr %w
  %h1 = call i32 @increment_is_positive(ptr %w)
  %h2 = call i32 @increment_is_positive(ptr %w)
  %i1 = icmp eq i32 %h1, 0
  %i2 = icmp eq i32 %h2, 1
  %cd = and i1 %i1, %i2
  %f4 = call i32 @check(i32 4, i1 %cd, i32 %f3)

  store i64 2, ptr %m
  %j1 = call i32 @decrement_then_call(ptr %m)
  %j2 = call i32 @decrement_then_call(ptr %m)
  %calls = load i32, ptr @calls
  %k1 = icmp eq i32 %j1, 0
  %k2 = icmp eq i32 %j2, 1
  %k3 = icmp eq i32 %calls, 2
  %k12 = and i1 %k1, %k2
  %ce = and i1 %k12, %k3
  %f5 = call i32 @check(i32 5, i1 %ce, i32 %f4)

  store i64 1, ptr %m
  %l1 = call i32 @compared_later(ptr %m, i1 true)
  %l2 = call i32 @compared_later(ptr %m, i1 false)
  %l3 = load i64, ptr %m
  %n1 = icmp eq i32 %l1, 1
  %n2 = icmp eq i32 %l2, 2
  %n3 = icmp eq i64 %l3, -1
  %n12 = and i1 %n1, %n2
  %cf = and i1 %n12, %n3
  %f6 = call i32 @check(i32 6, i1 %cf, i32 %f5)
  ret i32 %f6
}
