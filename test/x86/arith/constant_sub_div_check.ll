target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)

define double @reference64(double %x, double %k, double %c) {
  %q = fdiv double %x, %k
  %r = fsub double %c, %q
  ret double %r
}
define float @reference32(float %x, float %k, float %c) {
  %q = fdiv float %x, %k
  %r = fsub float %c, %q
  ret float %r
}

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @check64(double %actual, double %expected, ptr %name) {
  %a = bitcast double %actual to i64
  %e = bitcast double %expected to i64
  %eq = icmp eq i64 %a, %e
  %aa = and i64 %a, 9223372036854775807
  %ea = and i64 %e, 9223372036854775807
  %an = icmp ugt i64 %aa, 9218868437227405312
  %en = icmp ugt i64 %ea, 9218868437227405312
  %both = and i1 %an, %en
  %ok = or i1 %eq, %both
  %result = call i32 @check(i1 %ok, ptr %name)
  ret i32 %result
}

define i32 @check32(float %actual, float %expected, ptr %name) {
  %a = bitcast float %actual to i32
  %e = bitcast float %expected to i32
  %eq = icmp eq i32 %a, %e
  %aa = and i32 %a, 2147483647
  %ea = and i32 %e, 2147483647
  %an = icmp ugt i32 %aa, 2139095040
  %en = icmp ugt i32 %ea, 2139095040
  %both = and i1 %an, %en
  %ok = or i1 %eq, %both
  %result = call i32 @check(i1 %ok, ptr %name)
  ret i32 %result
}

@bits64 = private constant [16 x i64] [i64 0, i64 -9223372036854775808, i64 1, i64 8, i64 -9223372036854775807, i64 4503599627370496, i64 9218868437227405311, i64 -4503599627370497, i64 9218868437227405312, i64 -4503599627370496, i64 9218868437227405313, i64 9221120237041090560, i64 -4556648864387432448, i64 4666723172467343360, i64 4607182418800017408, i64 -4616189618054758400]

@bits32 = private constant [16 x i32] [i32 0, i32 -2147483648, i32 1, i32 8, i32 -2147483647, i32 8388608, i32 2139095039, i32 -8388609, i32 2139095040, i32 -8388608, i32 2139095041, i32 2143289344, i32 -971227136, i32 1176256512, i32 1065353216, i32 -1082130432]
@sub_div64_name = private constant [10 x i8] c"sub_div64\00"
declare double @sub_div64(double)
@sub_div32_name = private constant [10 x i8] c"sub_div32\00"
declare float @sub_div32(float)
@sub_div_negative_name = private constant [17 x i8] c"sub_div_negative\00"
declare double @sub_div_negative(double)
@sub_div_zero_name = private constant [13 x i8] c"sub_div_zero\00"
declare double @sub_div_zero(double)
@sub_div_sse_name = private constant [12 x i8] c"sub_div_sse\00"
declare double @sub_div_sse(double)
@sub_div_zero_divisor_name = private constant [21 x i8] c"sub_div_zero_divisor\00"
declare double @sub_div_zero_divisor(double)
@sub_div_inf_name = private constant [12 x i8] c"sub_div_inf\00"
declare double @sub_div_inf(double)

declare double @sub_div_shared(double, ptr)
@shared_result = private constant [14 x i8] c"shared result\00"
@shared_value = private constant [16 x i8] c"shared quotient\00"

declare double @sub_div_overflow64(double)
declare float @sub_div_overflow32(float)
@overflow64_name = private constant [16 x i8] c"overflow double\00"
@overflow32_name = private constant [15 x i8] c"overflow float\00"

define i32 @main() {
entry:
  %slot = alloca double
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %join ]
  %random = phi i64 [ 1, %entry ], [ %random_next, %join ]
  %failures = phi i32 [ 0, %entry ], [ %sum10, %join ]
  %special = icmp ult i64 %i, 16
  br i1 %special, label %table, label %generated
table:
  %p64 = getelementptr [16 x i64], ptr @bits64, i64 0, i64 %i
  %b64 = load i64, ptr %p64
  %p32 = getelementptr [16 x i32], ptr @bits32, i64 0, i64 %i
  %b32 = load i32, ptr %p32
  br label %join
generated:
  %low = trunc i64 %random to i32
  br label %join
join:
  %pattern64 = phi i64 [ %b64, %table ], [ %random, %generated ]
  %pattern32 = phi i32 [ %b32, %table ], [ %low, %generated ]
  %x64 = bitcast i64 %pattern64 to double
  %x32 = bitcast i32 %pattern32 to float
  %r0 = call double @sub_div64(double %x64)
  %e0 = call double @reference64(double %x64, double 5000.0, double -2.0)
  %f0 = call i32 @check64(double %r0, double %e0, ptr @sub_div64_name)
  %sum0 = add i32 %failures, %f0
  %r1 = call float @sub_div32(float %x32)
  %e1 = call float @reference32(float %x32, float 5000.0, float -2.0)
  %f1 = call i32 @check32(float %r1, float %e1, ptr @sub_div32_name)
  %sum1 = add i32 %sum0, %f1
  %r2 = call double @sub_div_negative(double %x64)
  %e2 = call double @reference64(double %x64, double -3.0, double 2.0)
  %f2 = call i32 @check64(double %r2, double %e2, ptr @sub_div_negative_name)
  %sum2 = add i32 %sum1, %f2
  %r3 = call double @sub_div_zero(double %x64)
  %e3 = call double @reference64(double %x64, double 8.0, double 0x8000000000000000)
  %f3 = call i32 @check64(double %r3, double %e3, ptr @sub_div_zero_name)
  %sum3 = add i32 %sum2, %f3
  %r4 = call double @sub_div_sse(double %x64)
  %e4 = call double @reference64(double %x64, double 5000.0, double -2.0)
  %f4 = call i32 @check64(double %r4, double %e4, ptr @sub_div_sse_name)
  %sum4 = add i32 %sum3, %f4
  %r5 = call double @sub_div_zero_divisor(double %x64)
  %e5 = call double @reference64(double %x64, double 0.0, double -2.0)
  %f5 = call i32 @check64(double %r5, double %e5, ptr @sub_div_zero_divisor_name)
  %sum5 = add i32 %sum4, %f5
  %r6 = call double @sub_div_inf(double %x64)
  %e6 = call double @reference64(double %x64, double 8.0, double 0x7FF0000000000000)
  %f6 = call i32 @check64(double %r6, double %e6, ptr @sub_div_inf_name)
  %sum6 = add i32 %sum5, %f6
  %shared = call double @sub_div_shared(double %x64, ptr %slot)
  %shared_ref = call double @reference64(double %x64, double 5000.0, double -2.0)
  %shared_f = call i32 @check64(double %shared, double %shared_ref, ptr @shared_result)
  %sum7 = add i32 %sum6, %shared_f
  %stored = load volatile double, ptr %slot
  %quotient = fdiv double %x64, 5000.0
  %stored_f = call i32 @check64(double %stored, double %quotient, ptr @shared_value)
  %sum8 = add i32 %sum7, %stored_f
  %overflow64 = call double @sub_div_overflow64(double %x64)
  %overflow64_ref = call double @reference64(double %x64, double 0.125, double -2.0)
  %overflow64_f = call i32 @check64(double %overflow64, double %overflow64_ref, ptr @overflow64_name)
  %sum9 = add i32 %sum8, %overflow64_f
  %overflow32 = call float @sub_div_overflow32(float %x32)
  %overflow32_ref = call float @reference32(float %x32, float 0.125, float -2.0)
  %overflow32_f = call i32 @check32(float %overflow32, float %overflow32_ref, ptr @overflow32_name)
  %sum10 = add i32 %sum9, %overflow32_f
  %random_mul = mul i64 %random, 6364136223846793005
  %random_next = add i64 %random_mul, 1442695040888963407
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 4096
  br i1 %more, label %loop, label %done
done:
  ret i32 %sum10
}
