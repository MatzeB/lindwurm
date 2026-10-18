; Runs the functions of sqrt_errno.ll. A square root that sqrtsd/sqrtss
; computes must not touch errno; a negative argument must give NaN and set
; errno to EDOM through the library call. A failed check prints its number,
; and the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"
@values = global [4 x double] [double 16.0, double 81.0, double 256.0, double 625.0], align 8

declare i32 @printf(ptr, ...)
declare ptr @__errno_location()
declare double @sqrt_double(double)
declare float @sqrt_float(float)
declare double @sqrt_live(double, double, double)
declare double @sqrt_loop(ptr, i64)

define i32 @check(i32 %number, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

; Whether errno is `expected`; clears it for the next check.
define i1 @errno_is(i32 %expected) {
  %location = call ptr @__errno_location()
  %errno = load i32, ptr %location, align 4
  store i32 0, ptr %location, align 4
  %ok = icmp eq i32 %errno, %expected
  ret i1 %ok
}

define i32 @main() {
  %location = call ptr @__errno_location()
  store i32 0, ptr %location, align 4

  %d1 = call double @sqrt_double(double 4.0)
  %c1 = fcmp oeq double %d1, 2.0
  %f1 = call i32 @check(i32 1, i1 %c1, i32 0)
  %e1 = call i1 @errno_is(i32 0)
  %f2 = call i32 @check(i32 2, i1 %e1, i32 %f1)

  %d2 = call double @sqrt_double(double -1.0)
  %c2 = fcmp uno double %d2, 0.0
  %f3 = call i32 @check(i32 3, i1 %c2, i32 %f2)
  %e2 = call i1 @errno_is(i32 33)
  %f4 = call i32 @check(i32 4, i1 %e2, i32 %f3)

  ; -0.0 is not negative for sqrt: the result is -0.0, errno stays.
  %d3 = call double @sqrt_double(double -0.0)
  %b3 = bitcast double %d3 to i64
  %c3 = icmp eq i64 %b3, -9223372036854775808
  %f5 = call i32 @check(i32 5, i1 %c3, i32 %f4)
  %e3 = call i1 @errno_is(i32 0)
  %f6 = call i32 @check(i32 6, i1 %e3, i32 %f5)

  %d4 = call double @sqrt_double(double 0x7FF8000000000000)
  %c4 = fcmp uno double %d4, 0.0
  %f7 = call i32 @check(i32 7, i1 %c4, i32 %f6)
  ; glibc leaves errno alone for a NaN argument; clear it all the same.
  %e4 = call i1 @errno_is(i32 0)

  %d5 = call double @sqrt_double(double 0x7FF0000000000000)
  %c5 = fcmp oeq double %d5, 0x7FF0000000000000
  %f8 = call i32 @check(i32 8, i1 %c5, i32 %f7)
  %e5 = call i1 @errno_is(i32 0)
  %f9 = call i32 @check(i32 9, i1 %e5, i32 %f8)

  %s1 = call float @sqrt_float(float 2.25)
  %c6 = fcmp oeq float %s1, 1.5
  %f10 = call i32 @check(i32 10, i1 %c6, i32 %f9)
  %e6 = call i1 @errno_is(i32 0)
  %f11 = call i32 @check(i32 11, i1 %e6, i32 %f10)

  %s2 = call float @sqrt_float(float -2.0)
  %c7 = fcmp uno float %s2, 0.0
  %f12 = call i32 @check(i32 12, i1 %c7, i32 %f11)
  %e7 = call i1 @errno_is(i32 33)
  %f13 = call i32 @check(i32 13, i1 %e7, i32 %f12)

  %l1 = call double @sqrt_live(double 9.0, double 2.0, double 1.0)
  %c8 = fcmp oeq double %l1, 7.0
  %f14 = call i32 @check(i32 14, i1 %c8, i32 %f13)
  %e8 = call i1 @errno_is(i32 0)
  %f15 = call i32 @check(i32 15, i1 %e8, i32 %f14)

  %l2 = call double @sqrt_live(double -4.0, double 2.0, double 1.0)
  %c9 = fcmp uno double %l2, 0.0
  %f16 = call i32 @check(i32 16, i1 %c9, i32 %f15)
  %e9 = call i1 @errno_is(i32 33)
  %f17 = call i32 @check(i32 17, i1 %e9, i32 %f16)

  ; 2 + 3 + 4 + 5: the fourth roots of 16, 81, 256 and 625.
  %r1 = call double @sqrt_loop(ptr @values, i64 4)
  %c10 = fcmp oeq double %r1, 14.0
  %f18 = call i32 @check(i32 18, i1 %c10, i32 %f17)
  %e10 = call i1 @errno_is(i32 0)
  %f19 = call i32 @check(i32 19, i1 %e10, i32 %f18)

  store double -16.0, ptr getelementptr inbounds (double, ptr @values, i64 2), align 8
  %r2 = call double @sqrt_loop(ptr @values, i64 4)
  %c11 = fcmp uno double %r2, 0.0
  %f20 = call i32 @check(i32 20, i1 %c11, i32 %f19)
  %e11 = call i1 @errno_is(i32 33)
  %f21 = call i32 @check(i32 21, i1 %e11, i32 %f20)
  ret i32 %f21
}
