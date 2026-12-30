target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

declare i32 @puts(ptr)
declare [9 x i64] @nine(i64)
declare [9 x i64] @choose(i1, i64)
declare i64 @sum_nine(ptr, i64)
declare i128 @sum_wide(i128)
declare i64 @sum_mixed(ptr)

@n_nine = private constant [5 x i8] c"nine\00"
@n_choose_yes = private constant [11 x i8] c"choose yes\00"
@n_choose_no = private constant [10 x i8] c"choose no\00"
@n_sum_nine = private constant [9 x i8] c"sum_nine\00"
@n_sum_wide = private constant [9 x i8] c"sum_wide\00"
@n_sum_mixed = private constant [10 x i8] c"sum_mixed\00"

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %r = call [9 x i64] @nine(i64 10)
  %r0 = extractvalue [9 x i64] %r, 0
  %r2 = extractvalue [9 x i64] %r, 2
  %r7 = extractvalue [9 x i64] %r, 7
  %r8 = extractvalue [9 x i64] %r, 8
  %k0 = icmp eq i64 %r0, 10
  %k2 = icmp eq i64 %r2, 30
  %k7 = icmp eq i64 %r7, 8
  %k8 = icmp eq i64 %r8, -11
  %k02 = and i1 %k0, %k2
  %k78 = and i1 %k7, %k8
  %k = and i1 %k02, %k78
  %f1 = call i32 @check(i1 %k, ptr @n_nine)

  %y = call [9 x i64] @choose(i1 true, i64 5)
  %y1 = extractvalue [9 x i64] %y, 1
  %y8 = extractvalue [9 x i64] %y, 8
  %ky1 = icmp eq i64 %y1, 6
  %ky8 = icmp eq i64 %y8, -6
  %ky = and i1 %ky1, %ky8
  %f2 = call i32 @check(i1 %ky, ptr @n_choose_yes)

  %n = call [9 x i64] @choose(i1 false, i64 5)
  %n0 = extractvalue [9 x i64] %n, 0
  %n8 = extractvalue [9 x i64] %n, 8
  %kn0 = icmp eq i64 %n0, 0
  %kn8 = icmp eq i64 %n8, 5
  %kn = and i1 %kn0, %kn8
  %f3 = call i32 @check(i1 %kn, ptr @n_choose_no)

  ; 2 + 3 + 6 + (-3)
  %s = call i64 @sum_nine(ptr @nine, i64 2)
  %ks = icmp eq i64 %s, 8
  %f4 = call i32 @check(i1 %ks, ptr @n_sum_nine)

  ; x = 2^64 + 3: y = 3 << 64, z = x + y; (y + z) ^ 12345
  %x = add i128 18446744073709551616, 3
  %w = call i128 @sum_wide(i128 %x)
  %want = xor i128 129127208515966861315, 12345
  %kw = icmp eq i128 %w, %want
  %f5 = call i32 @check(i1 %kw, ptr @n_sum_wide)

  ; -1 - 2 - 3 + 251 - 7 + 65528 + 100 + 1000
  %m = call i64 @sum_mixed(ptr @n_nine)
  %km = icmp eq i64 %m, 66866
  %f6 = call i32 @check(i1 %km, ptr @n_sum_mixed)

  %t1 = add i32 %f1, %f2
  %t2 = add i32 %t1, %f3
  %t3 = add i32 %t2, %f4
  %t4 = add i32 %t3, %f5
  %t5 = add i32 %t4, %f6
  ret i32 %t5
}
