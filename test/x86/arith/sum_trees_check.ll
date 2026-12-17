; Checks sum_trees.ll: every operand counts once.
target triple = "x86_64-unknown-linux-gnu"
declare i32 @puts(ptr)
declare float @sum4(float, float, float, float)
declare double @sum8(double, double, double, double, double, double, double, double)
declare <4 x double> @product5(<4 x double>, <4 x double>, <4 x double>, <4 x double>, <4 x double>)
declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>)
declare float @without_nsz(float, float, float, float)
declare double @late_operand(double, double, double, double)
declare double @loads(ptr)
declare double @carried(ptr, ptr, i64)
declare double @shared_link(double, double, double, double, ptr)
@name0 = private constant [7 x i8] c"sum4 0\00"
@name1 = private constant [7 x i8] c"sum8 1\00"
@name2 = private constant [11 x i8] c"product5 2\00"
@name3 = private constant [14 x i8] c"without_nsz 3\00"
@name4 = private constant [15 x i8] c"late_operand 4\00"
@name5 = private constant [8 x i8] c"loads 5\00"
@name6 = private constant [10 x i8] c"carried 6\00"
@name7 = private constant [14 x i8] c"shared_link 7\00"
@values = constant [4 x double] [double 0x3FF0000000000000, double 0x4000000000000000, double 0x4010000000000000, double 0x4020000000000000]
@rows = constant [8 x double] [double 0x4008000000000000, double 0x0000000000000000, double 0x0000000000000000, double 0x0000000000000000, double 0x4018000000000000, double 0x0000000000000000, double 0x0000000000000000, double 0x0000000000000000]
@out = global double 0.0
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
  %r0 = call float @sum4(float 0x3FF0000000000000, float 0x4000000000000000, float 0x4010000000000000, float 0x4020000000000000)
  %b0 = bitcast float %r0 to i32
  %w0 = bitcast float 0x402E000000000000 to i32
  %c0 = icmp eq i32 %b0, %w0
  %f0 = call i32 @check(i1 %c0, ptr @name0)
  %t1 = add i32 %t0, %f0
  %r1 = call double @sum8(double 0x3FF0000000000000, double 0x4000000000000000, double 0x4010000000000000, double 0x4020000000000000, double 0x4030000000000000, double 0x4040000000000000, double 0x4050000000000000, double 0x4060000000000000)
  %b1 = bitcast double %r1 to i64
  %w1 = bitcast double 0x406FE00000000000 to i64
  %c1 = icmp eq i64 %b1, %w1
  %f1 = call i32 @check(i1 %c1, ptr @name1)
  %t2 = add i32 %t1, %f1
  %r2 = call <4 x double> @product5(<4 x double> splat (double 0x4000000000000000), <4 x double> splat (double 0x4008000000000000), <4 x double> splat (double 0x4014000000000000), <4 x double> splat (double 0x401C000000000000), <4 x double> splat (double 0x4026000000000000))
  %b2 = bitcast <4 x double> %r2 to <4 x i64>
  %w2 = bitcast <4 x double> splat (double 0x40A20C0000000000) to <4 x i64>
  %q2 = icmp eq <4 x i64> %b2, %w2
  %c2 = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %q2)
  %f2 = call i32 @check(i1 %c2, ptr @name2)
  %t3 = add i32 %t2, %f2
  %r3 = call float @without_nsz(float 0x3FF0000000000000, float 0x4000000000000000, float 0x4010000000000000, float 0x4020000000000000)
  %b3 = bitcast float %r3 to i32
  %w3 = bitcast float 0x402E000000000000 to i32
  %c3 = icmp eq i32 %b3, %w3
  %f3 = call i32 @check(i1 %c3, ptr @name3)
  %t4 = add i32 %t3, %f3
  %r4 = call double @late_operand(double 0x4028000000000000, double 0x4008000000000000, double 0x4014000000000000, double 0x401C000000000000)
  %b4 = bitcast double %r4 to i64
  %w4 = bitcast double 0x4033000000000000 to i64
  %c4 = icmp eq i64 %b4, %w4
  %f4 = call i32 @check(i1 %c4, ptr @name4)
  %t5 = add i32 %t4, %f4
  %r5 = call double @loads(ptr @values)
  %b5 = bitcast double %r5 to i64
  %w5 = bitcast double 0x402E000000000000 to i64
  %c5 = icmp eq i64 %b5, %w5
  %f5 = call i32 @check(i1 %c5, ptr @name5)
  %t6 = add i32 %t5, %f5
  %r6 = call double @carried(ptr @rows, ptr null, i64 2)
  %b6 = bitcast double %r6 to i64
  %w6 = bitcast double 0x4057400000000000 to i64
  %c6 = icmp eq i64 %b6, %w6
  %f6 = call i32 @check(i1 %c6, ptr @name6)
  %t7 = add i32 %t6, %f6
  %r7 = call double @shared_link(double 0x3FF0000000000000, double 0x4000000000000000, double 0x4010000000000000, double 0x4020000000000000, ptr @out)
  %b7 = bitcast double %r7 to i64
  %w7 = bitcast double 0x402E000000000000 to i64
  %c7 = icmp eq i64 %b7, %w7
  %f7 = call i32 @check(i1 %c7, ptr @name7)
  %t8 = add i32 %t7, %f7
  ret i32 %t8
}
attributes #0 = { nounwind "target-cpu"="haswell" }
