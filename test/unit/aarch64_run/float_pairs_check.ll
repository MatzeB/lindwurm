target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of float_pairs.ll and its llc copy (`ref_`) on edge
; values, infinities, NaN, signed zeros and subnormals included, and reports
; each function whose results or stored values differ.

declare i32 @puts(ptr)
declare i64 @modf_d(double)
declare i64 @ref_modf_d(double)
declare i64 @modf_s(float, ptr)
declare i64 @ref_modf_s(float, ptr)
declare i64 @frexp_d(double, ptr)
declare i64 @ref_frexp_d(double, ptr)
declare i64 @frexp_s(float)
declare i64 @ref_frexp_s(float)
declare i64 @sincos_d(double)
declare i64 @ref_sincos_d(double)
declare i64 @sincos_s(float)
declare i64 @ref_sincos_s(float)

@values = private constant [10 x double] [double 0.0, double -0.0, double 2.5, double -2.75, double 1.0e300, double 0x7FF0000000000000, double 0xFFF0000000000000, double 0x7FF8000000000000, double 4.9e-324, double 3.0e9]
@n_modf_d = private constant [7 x i8] c"modf_d\00"
@n_modf_s = private constant [7 x i8] c"modf_s\00"
@n_frexp_d = private constant [8 x i8] c"frexp_d\00"
@n_frexp_s = private constant [8 x i8] c"frexp_s\00"
@n_sincos_d = private constant [9 x i8] c"sincos_d\00"
@n_sincos_s = private constant [9 x i8] c"sincos_s\00"

define internal i32 @check(i1 %same, ptr %name) {
  br i1 %same, label %ok, label %bad
ok:
  ret i32 0
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
entry:
  %a = alloca i64, align 8
  %b = alloca i64, align 8
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %fails = phi i32 [ 0, %entry ], [ %f6, %loop ]
  %px = getelementptr [10 x double], ptr @values, i64 0, i64 %i
  %x = load double, ptr %px
  %xs = fptrunc double %x to float
  %r1 = call i64 @modf_d(double %x)
  %e1 = call i64 @ref_modf_d(double %x)
  %s1 = icmp eq i64 %r1, %e1
  %c1 = call i32 @check(i1 %s1, ptr @n_modf_d)
  store i64 0, ptr %a
  store i64 0, ptr %b
  %r2 = call i64 @modf_s(float %xs, ptr %a)
  %e2 = call i64 @ref_modf_s(float %xs, ptr %b)
  %m2a = load i64, ptr %a
  %m2b = load i64, ptr %b
  %s2r = icmp eq i64 %r2, %e2
  %s2m = icmp eq i64 %m2a, %m2b
  %s2 = and i1 %s2r, %s2m
  %c2 = call i32 @check(i1 %s2, ptr @n_modf_s)
  store i64 0, ptr %a
  store i64 0, ptr %b
  %r3 = call i64 @frexp_d(double %x, ptr %a)
  %e3 = call i64 @ref_frexp_d(double %x, ptr %b)
  %m3a = load i64, ptr %a
  %m3b = load i64, ptr %b
  %s3r = icmp eq i64 %r3, %e3
  %s3m = icmp eq i64 %m3a, %m3b
  %s3 = and i1 %s3r, %s3m
  %c3 = call i32 @check(i1 %s3, ptr @n_frexp_d)
  %r4 = call i64 @frexp_s(float %xs)
  %e4 = call i64 @ref_frexp_s(float %xs)
  %s4 = icmp eq i64 %r4, %e4
  %c4 = call i32 @check(i1 %s4, ptr @n_frexp_s)
  %r5 = call i64 @sincos_d(double %x)
  %e5 = call i64 @ref_sincos_d(double %x)
  %s5 = icmp eq i64 %r5, %e5
  %c5 = call i32 @check(i1 %s5, ptr @n_sincos_d)
  %r6 = call i64 @sincos_s(float %xs)
  %e6 = call i64 @ref_sincos_s(float %xs)
  %s6 = icmp eq i64 %r6, %e6
  %c6 = call i32 @check(i1 %s6, ptr @n_sincos_s)
  %f1 = add i32 %fails, %c1
  %f2 = add i32 %f1, %c2
  %f3 = add i32 %f2, %c3
  %f4 = add i32 %f3, %c4
  %f5 = add i32 %f4, %c5
  %f6 = add i32 %f5, %c6
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, 10
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f6
}
