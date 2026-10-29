target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@calls = internal global i32 0

declare i32 @puts(ptr)
declare double @pool_calls(i32)
declare float @pool_calls_float(i32)
declare double @pool_no_calls(i32)
declare double @pool_shared(i32)
declare double @pool_left_sub(i32)
declare double @pool_local(double)
declare double @pool_sse(i32)

define double @touch(double %x) {
  %n = load volatile i32, ptr @calls
  %next = add i32 %n, 1
  store volatile i32 %next, ptr @calls
  %result = fmul double %x, 2.0
  ret double %result
}

define float @touch_float(float %x) {
  %n = load volatile i32, ptr @calls
  %next = add i32 %n, 1
  store volatile i32 %next, ptr @calls
  %result = fmul float %x, 2.0
  ret float %result
}

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

@name0 = private constant [14 x i8] c"nested double\00"
@name1 = private constant [13 x i8] c"nested float\00"
@name2 = private constant [9 x i8] c"no calls\00"
@name3 = private constant [16 x i8] c"shared constant\00"
@name4 = private constant [17 x i8] c"left subtraction\00"
@name5 = private constant [10 x i8] c"SSE calls\00"
@call_count = private constant [11 x i8] c"call count\00"
@zero = private constant [12 x i8] c"signed zero\00"
@tiny = private constant [10 x i8] c"subnormal\00"
@nan = private constant [4 x i8] c"NaN\00"
@inf = private constant [9 x i8] c"infinity\00"

define i32 @main() {
  %r0 = call double @pool_calls(i32 3)
  %ok0 = fcmp oeq double %r0, 2.625
  %f0 = call i32 @check(i1 %ok0, ptr @name0)
  %r1 = call float @pool_calls_float(i32 3)
  %ok1 = fcmp oeq float %r1, 2.625
  %f1 = call i32 @check(i1 %ok1, ptr @name1)
  %sum1 = add i32 %f0, %f1
  %r2 = call double @pool_no_calls(i32 3)
  %ok2 = fcmp oeq double %r2, 0.09375
  %f2 = call i32 @check(i1 %ok2, ptr @name2)
  %sum2 = add i32 %sum1, %f2
  %r3 = call double @pool_shared(i32 3)
  %ok3 = fcmp oeq double %r3, 49.5
  %f3 = call i32 @check(i1 %ok3, ptr @name3)
  %sum3 = add i32 %sum2, %f3
  %r4 = call double @pool_left_sub(i32 3)
  %ok4 = fcmp oeq double %r4, 46.5
  %f4 = call i32 @check(i1 %ok4, ptr @name4)
  %sum4 = add i32 %sum3, %f4
  %r5 = call double @pool_sse(i32 3)
  %ok5 = fcmp oeq double %r5, 2.625
  %f5 = call i32 @check(i1 %ok5, ptr @name5)
  %sum5 = add i32 %sum4, %f5
  %count = load volatile i32, ptr @calls
  %count_ok = icmp eq i32 %count, 24
  %count_fail = call i32 @check(i1 %count_ok, ptr @call_count)
  %sum6 = add i32 %sum5, %count_fail
  %z = call double @pool_local(double 0x8000000000000000)
  %zbits = bitcast double %z to i64
  %zok = icmp eq i64 %zbits, -9223372036854775808
  %zf = call i32 @check(i1 %zok, ptr @zero)
  %sum7 = add i32 %sum6, %zf
  %s = call double @pool_local(double 0x0000000000000008)
  %sbits = bitcast double %s to i64
  %sok = icmp eq i64 %sbits, 1
  %sf = call i32 @check(i1 %sok, ptr @tiny)
  %sum8 = add i32 %sum7, %sf
  %n = call double @pool_local(double 0x7FF0000000000001)
  %nok = fcmp uno double %n, %n
  %nf = call i32 @check(i1 %nok, ptr @nan)
  %sum9 = add i32 %sum8, %nf
  %infinity = call double @pool_local(double 0xFFF0000000000000)
  %iok = fcmp oeq double %infinity, 0xFFF0000000000000
  %if = call i32 @check(i1 %iok, ptr @inf)
  %sum10 = add i32 %sum9, %if
  ret i32 %sum10
}
