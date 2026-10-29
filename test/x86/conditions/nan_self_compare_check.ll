target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; Integer encoding checks are independent of floating comparisons.
@failure = private constant [17 x i8] c"NaN self compare\00"
declare i32 @puts(ptr)
declare i1 @uno_zero_f32(float)
declare i1 @ord_negzero_f32(float)
declare i1 @uno_finite_f32(float)
declare i1 @ord_inf_f32(float)
declare i1 @uno_neginf_f32(float)
declare i1 @ord_qnan_f32(float)
declare i1 @uno_snan_f32(float)
declare i1 @uno_zero_f64(double)
declare i1 @ord_negzero_f64(double)
declare i1 @uno_finite_f64(double)
declare i1 @ord_inf_f64(double)
declare i1 @uno_neginf_f64(double)
declare i1 @ord_qnan_f64(double)
declare i1 @uno_snan_f64(double)
declare i1 @two_inputs_f32(float, float)
declare i1 @volatile_nan_f32(ptr)
declare i1 @two_inputs_f64(double, double)
declare i1 @volatile_nan_f64(ptr)

define i32 @check(i1 %ok) {
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 @puts(ptr @failure)
  ret i32 1
pass:
  ret i32 0
}
@bits_f32 = private constant [12 x i32] [i32 0, i32 -2147483648, i32 1, i32 -2147483647, i32 2139095039, i32 -8388609, i32 2139095040, i32 -8388608, i32 2139095041, i32 -8388607, i32 2143289344, i32 -4194304]

define i32 @run_f32() {
entry:
  %slot = alloca float
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %failures = phi i32 [0, %entry], [%total, %loop]
  %ptr = getelementptr [12 x i32], ptr @bits_f32, i64 0, i64 %i
  %bits = load i32, ptr %ptr
  %x = bitcast i32 %bits to float
  %abs = and i32 %bits, 2147483647
  %nan = icmp ugt i32 %abs, 2139095040
  %ord = xor i1 %nan, true
  %r0 = call i1 @uno_zero_f32(float %x)
  %ok0 = icmp eq i1 %r0, %nan
  %f0 = call i32 @check(i1 %ok0)
  %sum0 = add i32 %failures, %f0
  %r1 = call i1 @ord_negzero_f32(float %x)
  %ok1 = icmp eq i1 %r1, %ord
  %f1 = call i32 @check(i1 %ok1)
  %sum1 = add i32 %sum0, %f1
  %r2 = call i1 @uno_finite_f32(float %x)
  %ok2 = icmp eq i1 %r2, %nan
  %f2 = call i32 @check(i1 %ok2)
  %sum2 = add i32 %sum1, %f2
  %r3 = call i1 @ord_inf_f32(float %x)
  %ok3 = icmp eq i1 %r3, %ord
  %f3 = call i32 @check(i1 %ok3)
  %sum3 = add i32 %sum2, %f3
  %r4 = call i1 @uno_neginf_f32(float %x)
  %ok4 = icmp eq i1 %r4, %nan
  %f4 = call i32 @check(i1 %ok4)
  %sum4 = add i32 %sum3, %f4
  %r5 = call i1 @ord_qnan_f32(float %x)
  %ok5 = icmp eq i1 %r5, false
  %f5 = call i32 @check(i1 %ok5)
  %sum5 = add i32 %sum4, %f5
  %r6 = call i1 @uno_snan_f32(float %x)
  %ok6 = icmp eq i1 %r6, true
  %f6 = call i32 @check(i1 %ok6)
  %sum6 = add i32 %sum5, %f6
  store volatile float %x, ptr %slot
  %vr = call i1 @volatile_nan_f32(ptr %slot)
  %vok = icmp eq i1 %vr, %nan
  %vf = call i32 @check(i1 %vok)
  %vsum = add i32 %sum6, %vf
  %after = load volatile float, ptr %slot
  %afterbits = bitcast float %after to i32
  %sok = icmp eq i32 %afterbits, 1065353216
  %sf = call i32 @check(i1 %sok)
  %ssum = add i32 %vsum, %sf
  %two = call i1 @two_inputs_f32(float 1.0, float %x)
  %tok = icmp eq i1 %two, %nan
  %tf = call i32 @check(i1 %tok)
  %total = add i32 %ssum, %tf
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 12
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %total
}
@bits_f64 = private constant [12 x i64] [i64 0, i64 -9223372036854775808, i64 1, i64 -9223372036854775807, i64 9218868437227405311, i64 -4503599627370497, i64 9218868437227405312, i64 -4503599627370496, i64 9218868437227405313, i64 -4503599627370495, i64 9221120237041090560, i64 -2251799813685248]

define i32 @run_f64() {
entry:
  %slot = alloca double
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %failures = phi i32 [0, %entry], [%total, %loop]
  %ptr = getelementptr [12 x i64], ptr @bits_f64, i64 0, i64 %i
  %bits = load i64, ptr %ptr
  %x = bitcast i64 %bits to double
  %abs = and i64 %bits, 9223372036854775807
  %nan = icmp ugt i64 %abs, 9218868437227405312
  %ord = xor i1 %nan, true
  %r0 = call i1 @uno_zero_f64(double %x)
  %ok0 = icmp eq i1 %r0, %nan
  %f0 = call i32 @check(i1 %ok0)
  %sum0 = add i32 %failures, %f0
  %r1 = call i1 @ord_negzero_f64(double %x)
  %ok1 = icmp eq i1 %r1, %ord
  %f1 = call i32 @check(i1 %ok1)
  %sum1 = add i32 %sum0, %f1
  %r2 = call i1 @uno_finite_f64(double %x)
  %ok2 = icmp eq i1 %r2, %nan
  %f2 = call i32 @check(i1 %ok2)
  %sum2 = add i32 %sum1, %f2
  %r3 = call i1 @ord_inf_f64(double %x)
  %ok3 = icmp eq i1 %r3, %ord
  %f3 = call i32 @check(i1 %ok3)
  %sum3 = add i32 %sum2, %f3
  %r4 = call i1 @uno_neginf_f64(double %x)
  %ok4 = icmp eq i1 %r4, %nan
  %f4 = call i32 @check(i1 %ok4)
  %sum4 = add i32 %sum3, %f4
  %r5 = call i1 @ord_qnan_f64(double %x)
  %ok5 = icmp eq i1 %r5, false
  %f5 = call i32 @check(i1 %ok5)
  %sum5 = add i32 %sum4, %f5
  %r6 = call i1 @uno_snan_f64(double %x)
  %ok6 = icmp eq i1 %r6, true
  %f6 = call i32 @check(i1 %ok6)
  %sum6 = add i32 %sum5, %f6
  store volatile double %x, ptr %slot
  %vr = call i1 @volatile_nan_f64(ptr %slot)
  %vok = icmp eq i1 %vr, %nan
  %vf = call i32 @check(i1 %vok)
  %vsum = add i32 %sum6, %vf
  %after = load volatile double, ptr %slot
  %afterbits = bitcast double %after to i64
  %sok = icmp eq i64 %afterbits, 4607182418800017408
  %sf = call i32 @check(i1 %sok)
  %ssum = add i32 %vsum, %sf
  %two = call i1 @two_inputs_f64(double 1.0, double %x)
  %tok = icmp eq i1 %two, %nan
  %tf = call i32 @check(i1 %tok)
  %total = add i32 %ssum, %tf
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 12
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %total
}

define i32 @main() {
  %a = call i32 @run_f32()
  %b = call i32 @run_f64()
  %r = add i32 %a, %b
  ret i32 %r
}
