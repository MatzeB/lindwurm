; Checks reduce_halving.ll: every lane counts once, and the strict reduction
; adds in order.
target triple = "x86_64-unknown-linux-gnu"
declare i32 @puts(ptr)
declare double @add_start_v2f64(double, <2 x double>)
declare double @mul_v4f64(<4 x double>)
declare float @add_plus_zero_v4f32(<4 x float>)
declare float @add_v3f32(<3 x float>)
declare float @add_v7f32(<7 x float>)
declare float @add_v12f32(<12 x float>)
declare float @add_v1f32(<1 x float>)
declare float @add_sse_v8f32(<8 x float>)
declare half @add_v8f16(<8 x half>)
declare float @strict_v4f32(float, <4 x float>)
declare float @add_v32f32(<32 x float>)
@name0 = private constant [18 x i8] c"add_start_v2f64 0\00"
@name1 = private constant [12 x i8] c"mul_v4f64 1\00"
@name2 = private constant [22 x i8] c"add_plus_zero_v4f32 2\00"
@name3 = private constant [22 x i8] c"add_plus_zero_v4f32 3\00"
@name4 = private constant [12 x i8] c"add_v3f32 4\00"
@name5 = private constant [12 x i8] c"add_v7f32 5\00"
@name6 = private constant [13 x i8] c"add_v12f32 6\00"
@name7 = private constant [12 x i8] c"add_v1f32 7\00"
@name8 = private constant [16 x i8] c"add_sse_v8f32 8\00"
@name9 = private constant [12 x i8] c"add_v8f16 9\00"
@name10 = private constant [16 x i8] c"strict_v4f32 10\00"
@name11 = private constant [14 x i8] c"add_v32f32 11\00"
; Without AVX, as its callee: the vector is passed in two registers.
define internal float @call_sse() #1 {
  %r = call float @add_sse_v8f32(<8 x float> <float 1.0, float 2.0, float 4.0, float 8.0, float 16.0, float 32.0, float 64.0, float 128.0>)
  ret float %r
}
define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}
define i32 @main() #0 {
  %t0 = add i32 0, 0
  %r0 = call double @add_start_v2f64(double 4.0, <2 x double> <double 1.0, double 2.0>)
  %b0 = bitcast double %r0 to i64
  %w0 = bitcast double 0x401C000000000000 to i64
  %c0 = icmp eq i64 %b0, %w0
  %f0 = call i32 @check(i1 %c0, ptr @name0)
  %t1 = add i32 %t0, %f0
  %r1 = call double @mul_v4f64(<4 x double> <double 2.0, double 3.0, double 5.0, double 7.0>)
  %b1 = bitcast double %r1 to i64
  %w1 = bitcast double 0x406A400000000000 to i64
  %c1 = icmp eq i64 %b1, %w1
  %f1 = call i32 @check(i1 %c1, ptr @name1)
  %t2 = add i32 %t1, %f1
  %r2 = call float @add_plus_zero_v4f32(<4 x float> <float 1.0, float 2.0, float 4.0, float 8.0>)
  %b2 = bitcast float %r2 to i32
  %w2 = bitcast float 0x402E000000000000 to i32
  %c2 = icmp eq i32 %b2, %w2
  %f2 = call i32 @check(i1 %c2, ptr @name2)
  %t3 = add i32 %t2, %f2
  %r3 = call float @add_plus_zero_v4f32(<4 x float> splat (float -0.0))
  %b3 = bitcast float %r3 to i32
  %w3 = bitcast float 0x0000000000000000 to i32
  %c3 = icmp eq i32 %b3, %w3
  %f3 = call i32 @check(i1 %c3, ptr @name3)
  %t4 = add i32 %t3, %f3
  %r4 = call float @add_v3f32(<3 x float> <float 1.0, float 2.0, float 4.0>)
  %b4 = bitcast float %r4 to i32
  %w4 = bitcast float 0x401C000000000000 to i32
  %c4 = icmp eq i32 %b4, %w4
  %f4 = call i32 @check(i1 %c4, ptr @name4)
  %t5 = add i32 %t4, %f4
  %r5 = call float @add_v7f32(<7 x float> <float 1.0, float 2.0, float 4.0, float 8.0, float 16.0, float 32.0, float 64.0>)
  %b5 = bitcast float %r5 to i32
  %w5 = bitcast float 0x405FC00000000000 to i32
  %c5 = icmp eq i32 %b5, %w5
  %f5 = call i32 @check(i1 %c5, ptr @name5)
  %t6 = add i32 %t5, %f5
  %r6 = call float @add_v12f32(<12 x float> <float 1.0, float 2.0, float 4.0, float 8.0, float 16.0, float 32.0, float 64.0, float 128.0, float 256.0, float 512.0, float 1024.0, float 2048.0>)
  %b6 = bitcast float %r6 to i32
  %w6 = bitcast float 0x40AFFE0000000000 to i32
  %c6 = icmp eq i32 %b6, %w6
  %f6 = call i32 @check(i1 %c6, ptr @name6)
  %t7 = add i32 %t6, %f6
  %r7 = call float @add_v1f32(<1 x float> <float 5.0>)
  %b7 = bitcast float %r7 to i32
  %w7 = bitcast float 0x4014000000000000 to i32
  %c7 = icmp eq i32 %b7, %w7
  %f7 = call i32 @check(i1 %c7, ptr @name7)
  %t8 = add i32 %t7, %f7
  %r8 = call float @call_sse()
  %b8 = bitcast float %r8 to i32
  %w8 = bitcast float 0x406FE00000000000 to i32
  %c8 = icmp eq i32 %b8, %w8
  %f8 = call i32 @check(i1 %c8, ptr @name8)
  %t9 = add i32 %t8, %f8
  %r9 = call half @add_v8f16(<8 x half> <half 1.0, half 2.0, half 4.0, half 8.0, half 16.0, half 32.0, half 64.0, half 128.0>)
  %b9 = bitcast half %r9 to i16
  %w9 = bitcast half 0x406FE00000000000 to i16
  %c9 = icmp eq i16 %b9, %w9
  %f9 = call i32 @check(i1 %c9, ptr @name9)
  %t10 = add i32 %t9, %f9
  %r10 = call float @strict_v4f32(float 1.0e8, <4 x float> <float 1.0, float -1.0e8, float 3.0, float 4.0>)
  %b10 = bitcast float %r10 to i32
  %w10 = bitcast float 0x401C000000000000 to i32
  %c10 = icmp eq i32 %b10, %w10
  %f10 = call i32 @check(i1 %c10, ptr @name10)
  %t11 = add i32 %t10, %f10
  %r11 = call float @add_v32f32(<32 x float> <float 1.0, float 2.0, float 4.0, float 8.0, float 16.0, float 32.0, float 64.0, float 128.0, float 256.0, float 512.0, float 1024.0, float 2048.0, float 4096.0, float 8192.0, float 16384.0, float 32768.0, float 1.0, float 2.0, float 4.0, float 8.0, float 16.0, float 32.0, float 64.0, float 128.0, float 256.0, float 512.0, float 1024.0, float 2048.0, float 4096.0, float 8192.0, float 16384.0, float 32768.0>)
  %b11 = bitcast float %r11 to i32
  %w11 = bitcast float 0x40FFFFE000000000 to i32
  %c11 = icmp eq i32 %b11, %w11
  %f11 = call i32 @check(i1 %c11, ptr @name11)
  %t12 = add i32 %t11, %f11
  ret i32 %t12
}
attributes #0 = { nounwind "target-cpu"="haswell" }
attributes #1 = { noinline nounwind "target-cpu"="x86-64" }
