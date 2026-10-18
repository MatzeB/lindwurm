; Runs the functions of rounding.ll on halfway cases, signed zeros, values
; just below the precision where every value is an integer, infinities and
; NaN, and compares the results bit for bit with libm's (NaNs only as NaNs).
; A failed check prints its number, the operation's times 100 plus the
; value's index, and the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"

@doubles = global [18 x double] [double 0xC004000000000000, double 0xBFF8000000000000, double 0xBFE0000000000000, double 0x8000000000000000, double 0x0000000000000000, double 0x3FD3333333333333, double 0x3FE0000000000000, double 0x3FF8000000000000, double 0x4004000000000000, double 0x400599999999999A, double 0xC00599999999999A, double 0xBFE6666666666666, double 0x3FDFFFFFFFFFFFFF, double 0xBFDFFFFFFFFFFFFF, double 0x432FFFFFFFFFFFFF, double 0x7E37E43C8800759C, double 0x7FF0000000000000, double 0x7FF8000000000000], align 32
@floats = global [18 x float] [float 0xC004000000000000, float 0xBFF8000000000000, float 0xBFE0000000000000, float 0x8000000000000000, float 0x0000000000000000, float 0x3FD3333340000000, float 0x3FE0000000000000, float 0x3FF8000000000000, float 0x4004000000000000, float 0x40059999A0000000, float 0xC0059999A0000000, float 0xBFE6666660000000, float 0x3FE0000000000000, float 0xBFE0000000000000, float 0x415FFFFFE0000000, float 0x46293E5940000000, float 0xFFF0000000000000, float 0x7FF8000000000000], align 32
@out_doubles = global [18 x double] zeroinitializer, align 32
@out_floats = global [18 x float] zeroinitializer, align 32

declare i32 @printf(ptr, ...)
declare double @floor(double)
declare float @floorf(float)
declare double @floor_f64(double)
declare float @floor_f32(float)
declare double @ceil(double)
declare float @ceilf(float)
declare double @ceil_f64(double)
declare float @ceil_f32(float)
declare double @trunc(double)
declare float @truncf(float)
declare double @trunc_f64(double)
declare float @trunc_f32(float)
declare double @rint(double)
declare float @rintf(float)
declare double @rint_f64(double)
declare float @rint_f32(float)
declare double @nearbyint(double)
declare float @nearbyintf(float)
declare double @nearbyint_f64(double)
declare float @nearbyint_f32(float)
declare double @roundeven(double)
declare float @roundevenf(float)
declare double @roundeven_f64(double)
declare float @roundeven_f32(float)
declare double @round(double)
declare float @roundf(float)
declare double @round_f64(double)
declare float @round_f32(float)
declare double @floor_f64_avx(double)
declare float @nearbyint_f32_avx(float)
declare void @floor_v2f64(ptr, ptr, i64)
declare void @nearbyint_v4f32(ptr, ptr, i64)
declare void @trunc_v4f64(ptr, ptr, i64)
declare void @roundeven_v8f32(ptr, ptr, i64)
declare void @ceil_v2f64(ptr, ptr, i64)
declare void @rint_v4f32(ptr, ptr, i64)
declare void @round_v2f64(ptr, ptr, i64)
declare void @round_v8f32(ptr, ptr, i64)

define i32 @check(i32 %number, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

; Whether double %a is %b, or both are NaN.
define i1 @same_double(double %a, double %b) {
  %ai = bitcast double %a to i64
  %bi = bitcast double %b to i64
  %same = icmp eq i64 %ai, %bi
  %nans = fcmp uno double %a, %b
  %ok = or i1 %same, %nans
  %an = fcmp uno double %a, 0.0
  %bn = fcmp uno double %b, 0.0
  %one = xor i1 %an, %bn
  %bad = and i1 %nans, %one
  %result = select i1 %bad, i1 false, i1 %ok
  ret i1 %result
}

; Each value of @doubles through `ours` and `libm`.
define i32 @check_double(ptr %ours, ptr %libm, i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %p = getelementptr inbounds double, ptr @doubles, i64 %i
  %x = load double, ptr %p, align 4
  %a = call double %ours(double %x)
  %b = call double %libm(double %x)
  %ok = call i1 @same_double(double %a, double %b)
  %index = trunc i64 %i to i32
  %numbered = add i32 %number, %index
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 18
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

; `ours` over all of @doubles into @out_doubles, each lane against `libm`.
define i32 @check_vector_double(ptr %ours, ptr %libm, i32 %number, i32 %failures) {
entry:
  call void %ours(ptr @out_doubles, ptr @doubles, i64 18)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %p = getelementptr inbounds double, ptr @doubles, i64 %i
  %x = load double, ptr %p, align 4
  %q = getelementptr inbounds double, ptr @out_doubles, i64 %i
  %a = load double, ptr %q, align 4
  %b = call double %libm(double %x)
  %ok = call i1 @same_double(double %a, double %b)
  %index = trunc i64 %i to i32
  %numbered = add i32 %number, %index
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 18
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

; Whether float %a is %b, or both are NaN.
define i1 @same_float(float %a, float %b) {
  %ai = bitcast float %a to i32
  %bi = bitcast float %b to i32
  %same = icmp eq i32 %ai, %bi
  %nans = fcmp uno float %a, %b
  %ok = or i1 %same, %nans
  %an = fcmp uno float %a, 0.0
  %bn = fcmp uno float %b, 0.0
  %one = xor i1 %an, %bn
  %bad = and i1 %nans, %one
  %result = select i1 %bad, i1 false, i1 %ok
  ret i1 %result
}

; Each value of @floats through `ours` and `libm`.
define i32 @check_float(ptr %ours, ptr %libm, i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %p = getelementptr inbounds float, ptr @floats, i64 %i
  %x = load float, ptr %p, align 4
  %a = call float %ours(float %x)
  %b = call float %libm(float %x)
  %ok = call i1 @same_float(float %a, float %b)
  %index = trunc i64 %i to i32
  %numbered = add i32 %number, %index
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 18
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

; `ours` over all of @floats into @out_floats, each lane against `libm`.
define i32 @check_vector_float(ptr %ours, ptr %libm, i32 %number, i32 %failures) {
entry:
  call void %ours(ptr @out_floats, ptr @floats, i64 18)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %p = getelementptr inbounds float, ptr @floats, i64 %i
  %x = load float, ptr %p, align 4
  %q = getelementptr inbounds float, ptr @out_floats, i64 %i
  %a = load float, ptr %q, align 4
  %b = call float %libm(float %x)
  %ok = call i1 @same_float(float %a, float %b)
  %index = trunc i64 %i to i32
  %numbered = add i32 %number, %index
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 18
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

define i32 @main() {
  %f1 = call i32 @check_double(ptr @floor_f64, ptr @floor, i32 100, i32 0)
  %f2 = call i32 @check_float(ptr @floor_f32, ptr @floorf, i32 200, i32 %f1)
  %f3 = call i32 @check_double(ptr @ceil_f64, ptr @ceil, i32 300, i32 %f2)
  %f4 = call i32 @check_float(ptr @ceil_f32, ptr @ceilf, i32 400, i32 %f3)
  %f5 = call i32 @check_double(ptr @trunc_f64, ptr @trunc, i32 500, i32 %f4)
  %f6 = call i32 @check_float(ptr @trunc_f32, ptr @truncf, i32 600, i32 %f5)
  %f7 = call i32 @check_double(ptr @rint_f64, ptr @rint, i32 700, i32 %f6)
  %f8 = call i32 @check_float(ptr @rint_f32, ptr @rintf, i32 800, i32 %f7)
  %f9 = call i32 @check_double(ptr @nearbyint_f64, ptr @nearbyint, i32 900, i32 %f8)
  %f10 = call i32 @check_float(ptr @nearbyint_f32, ptr @nearbyintf, i32 1000, i32 %f9)
  %f11 = call i32 @check_double(ptr @roundeven_f64, ptr @roundeven, i32 1100, i32 %f10)
  %f12 = call i32 @check_float(ptr @roundeven_f32, ptr @roundevenf, i32 1200, i32 %f11)
  %f13 = call i32 @check_double(ptr @round_f64, ptr @round, i32 1300, i32 %f12)
  %f14 = call i32 @check_float(ptr @round_f32, ptr @roundf, i32 1400, i32 %f13)
  %f15 = call i32 @check_double(ptr @floor_f64_avx, ptr @floor, i32 1500, i32 %f14)
  %f16 = call i32 @check_float(ptr @nearbyint_f32_avx, ptr @nearbyintf, i32 1600, i32 %f15)
  %f17 = call i32 @check_vector_double(ptr @floor_v2f64, ptr @floor, i32 1700, i32 %f16)
  %f18 = call i32 @check_vector_float(ptr @nearbyint_v4f32, ptr @nearbyintf, i32 1800, i32 %f17)
  %f19 = call i32 @check_vector_double(ptr @trunc_v4f64, ptr @trunc, i32 1900, i32 %f18)
  %f20 = call i32 @check_vector_float(ptr @roundeven_v8f32, ptr @roundevenf, i32 2000, i32 %f19)
  %f21 = call i32 @check_vector_double(ptr @ceil_v2f64, ptr @ceil, i32 2100, i32 %f20)
  %f22 = call i32 @check_vector_float(ptr @rint_v4f32, ptr @rintf, i32 2200, i32 %f21)
  %f23 = call i32 @check_vector_double(ptr @round_v2f64, ptr @round, i32 2300, i32 %f22)
  %f24 = call i32 @check_vector_float(ptr @round_v8f32, ptr @roundf, i32 2400, i32 %f23)
  ret i32 %f24
}
