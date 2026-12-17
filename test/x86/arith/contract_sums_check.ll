; Checks contract_sums.ll: products that keep their rounding only where they
; are not fused, signs and exact zeros.
target triple = "x86_64-unknown-linux-gnu"
declare i32 @puts(ptr)
declare float @sum(float, float, float)
declare float @minus_addend(float, float, float)
declare <4 x double> @minus_product_v4f64(<4 x double>, <4 x double>, <4 x double>)
declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>)
declare double @minus_both(double, double, double)
declare double @negated(double, double, double)
declare double @negated_signed_zero(double, double, double)
declare double @product_without_contract(double, double, double)
declare double @sum_without_contract(double, double, double)
declare double @without_fma(double, double, double)
declare { double, double } @shared_by_sums(double, double, double, double)
declare { double, double } @shared_with_result(double, double, double)
declare double @chain(double, double, double, double, double)
declare double @chain_subtracted(double, double, double, double, double)
declare double @chain_signed_zero(double, double, double, double, double)
declare double @doubled(double, double)
declare <2 x float> @sum_v2f32(<2 x float>, <2 x float>, <2 x float>)
declare i1 @llvm.vector.reduce.and.v2i1(<2 x i1>)
declare <16 x float> @sum_v16f32(<16 x float>, <16 x float>, <16 x float>)
declare i1 @llvm.vector.reduce.and.v16i1(<16 x i1>)
declare float @memory(ptr, float, ptr)
declare half @sum_half(half, half, half)
@name0 = private constant [6 x i8] c"sum 0\00"
@name1 = private constant [15 x i8] c"minus_addend 1\00"
@name2 = private constant [22 x i8] c"minus_product_v4f64 2\00"
@name3 = private constant [13 x i8] c"minus_both 3\00"
@name4 = private constant [10 x i8] c"negated 4\00"
@name5 = private constant [22 x i8] c"negated_signed_zero 5\00"
@name6 = private constant [22 x i8] c"negated_signed_zero 6\00"
@name7 = private constant [27 x i8] c"product_without_contract 7\00"
@name8 = private constant [23 x i8] c"sum_without_contract 8\00"
@name9 = private constant [14 x i8] c"without_fma 9\00"
@name10 = private constant [18 x i8] c"shared_by_sums 10\00"
@name11 = private constant [18 x i8] c"shared_by_sums 11\00"
@name12 = private constant [22 x i8] c"shared_with_result 12\00"
@name13 = private constant [22 x i8] c"shared_with_result 13\00"
@name14 = private constant [9 x i8] c"chain 14\00"
@name15 = private constant [20 x i8] c"chain_subtracted 15\00"
@name16 = private constant [21 x i8] c"chain_signed_zero 16\00"
@name17 = private constant [21 x i8] c"chain_signed_zero 17\00"
@name18 = private constant [11 x i8] c"doubled 18\00"
@name19 = private constant [13 x i8] c"sum_v2f32 19\00"
@name20 = private constant [14 x i8] c"sum_v16f32 20\00"
@name21 = private constant [10 x i8] c"memory 21\00"
@name22 = private constant [12 x i8] c"sum_half 22\00"
@y = constant float 0x3FF0010000000000
@n = constant float 0xBFF0020000000000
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
  %r0 = call float @sum(float 0x3FF0010000000000, float 0x3FF0010000000000, float 0xBFF0020000000000)
  %b0 = bitcast float %r0 to i32
  %w0 = bitcast float 0x3E70000000000000 to i32
  %c0 = icmp eq i32 %b0, %w0
  %f0 = call i32 @check(i1 %c0, ptr @name0)
  %t1 = add i32 %t0, %f0
  %r1 = call float @minus_addend(float 0x3FF0010000000000, float 0x3FF0010000000000, float 0x3FF0020000000000)
  %b1 = bitcast float %r1 to i32
  %w1 = bitcast float 0x3E70000000000000 to i32
  %c1 = icmp eq i32 %b1, %w1
  %f1 = call i32 @check(i1 %c1, ptr @name1)
  %t2 = add i32 %t1, %f1
  %r2 = call <4 x double> @minus_product_v4f64(<4 x double> splat (double 0x3FF0000000400000), <4 x double> splat (double 0x3FF0000000400000), <4 x double> splat (double 0x3FF0000000800000))
  %b2 = bitcast <4 x double> %r2 to <4 x i64>
  %w2 = bitcast <4 x double> splat (double 0xBC30000000000000) to <4 x i64>
  %q2 = icmp eq <4 x i64> %b2, %w2
  %c2 = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %q2)
  %f2 = call i32 @check(i1 %c2, ptr @name2)
  %t3 = add i32 %t2, %f2
  %r3 = call double @minus_both(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %b3 = bitcast double %r3 to i64
  %w3 = bitcast double 0xBC30000000000000 to i64
  %c3 = icmp eq i64 %b3, %w3
  %f3 = call i32 @check(i1 %c3, ptr @name3)
  %t4 = add i32 %t3, %f3
  %r4 = call double @negated(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %b4 = bitcast double %r4 to i64
  %w4 = bitcast double 0xBC30000000000000 to i64
  %c4 = icmp eq i64 %b4, %w4
  %f4 = call i32 @check(i1 %c4, ptr @name4)
  %t5 = add i32 %t4, %f4
  %r5 = call double @negated_signed_zero(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %b5 = bitcast double %r5 to i64
  %w5 = bitcast double 0xBC30000000000000 to i64
  %c5 = icmp eq i64 %b5, %w5
  %f5 = call i32 @check(i1 %c5, ptr @name5)
  %t6 = add i32 %t5, %f5
  %r6 = call double @negated_signed_zero(double 0x3FF0000000000000, double 0x3FF0000000000000, double 0xBFF0000000000000)
  %b6 = bitcast double %r6 to i64
  %w6 = bitcast double 0x8000000000000000 to i64
  %c6 = icmp eq i64 %b6, %w6
  %f6 = call i32 @check(i1 %c6, ptr @name6)
  %t7 = add i32 %t6, %f6
  %r7 = call double @product_without_contract(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %b7 = bitcast double %r7 to i64
  %w7 = bitcast double 0x0000000000000000 to i64
  %c7 = icmp eq i64 %b7, %w7
  %f7 = call i32 @check(i1 %c7, ptr @name7)
  %t8 = add i32 %t7, %f7
  %r8 = call double @sum_without_contract(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %b8 = bitcast double %r8 to i64
  %w8 = bitcast double 0x0000000000000000 to i64
  %c8 = icmp eq i64 %b8, %w8
  %f8 = call i32 @check(i1 %c8, ptr @name8)
  %t9 = add i32 %t8, %f8
  %r9 = call double @without_fma(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %b9 = bitcast double %r9 to i64
  %w9 = bitcast double 0x0000000000000000 to i64
  %c9 = icmp eq i64 %b9, %w9
  %f9 = call i32 @check(i1 %c9, ptr @name9)
  %t10 = add i32 %t9, %f9
  %r10 = call { double, double } @shared_by_sums(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000, double 0x3FF0000000800000)
  %e10 = extractvalue { double, double } %r10, 0
  %b10 = bitcast double %e10 to i64
  %w10 = bitcast double 0x3C30000000000000 to i64
  %c10 = icmp eq i64 %b10, %w10
  %f10 = call i32 @check(i1 %c10, ptr @name10)
  %t11 = add i32 %t10, %f10
  %r11 = call { double, double } @shared_by_sums(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000, double 0x3FF0000000800000)
  %e11 = extractvalue { double, double } %r11, 1
  %b11 = bitcast double %e11 to i64
  %w11 = bitcast double 0xBC30000000000000 to i64
  %c11 = icmp eq i64 %b11, %w11
  %f11 = call i32 @check(i1 %c11, ptr @name11)
  %t12 = add i32 %t11, %f11
  %r12 = call { double, double } @shared_with_result(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %e12 = extractvalue { double, double } %r12, 0
  %b12 = bitcast double %e12 to i64
  %w12 = bitcast double 0x0000000000000000 to i64
  %c12 = icmp eq i64 %b12, %w12
  %f12 = call i32 @check(i1 %c12, ptr @name12)
  %t13 = add i32 %t12, %f12
  %r13 = call { double, double } @shared_with_result(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %e13 = extractvalue { double, double } %r13, 1
  %b13 = bitcast double %e13 to i64
  %w13 = bitcast double 0x3FF0000000800000 to i64
  %c13 = icmp eq i64 %b13, %w13
  %f13 = call i32 @check(i1 %c13, ptr @name13)
  %t14 = add i32 %t13, %f13
  %r14 = call double @chain(double 0x4000000000000000, double 0x4008000000000000, double 0x4014000000000000, double 0x401C000000000000, double 0x4026000000000000)
  %b14 = bitcast double %r14 to i64
  %w14 = bitcast double 0x404A000000000000 to i64
  %c14 = icmp eq i64 %b14, %w14
  %f14 = call i32 @check(i1 %c14, ptr @name14)
  %t15 = add i32 %t14, %f14
  %r15 = call double @chain_subtracted(double 0x4000000000000000, double 0x4008000000000000, double 0x4014000000000000, double 0x401C000000000000, double 0x4026000000000000)
  %b15 = bitcast double %r15 to i64
  %w15 = bitcast double 0x4044000000000000 to i64
  %c15 = icmp eq i64 %b15, %w15
  %f15 = call i32 @check(i1 %c15, ptr @name15)
  %t16 = add i32 %t15, %f15
  %r16 = call double @chain_signed_zero(double 0x3FF0000000000000, double 0x3FF0000000000000, double 0xBFF0000000000000, double 0x3FF0000000000000, double 0x8000000000000000)
  %b16 = bitcast double %r16 to i64
  %w16 = bitcast double 0x8000000000000000 to i64
  %c16 = icmp eq i64 %b16, %w16
  %f16 = call i32 @check(i1 %c16, ptr @name16)
  %t17 = add i32 %t16, %f16
  %r17 = call double @chain_signed_zero(double 0x4000000000000000, double 0x4008000000000000, double 0x4014000000000000, double 0x401C000000000000, double 0x4026000000000000)
  %b17 = bitcast double %r17 to i64
  %w17 = bitcast double 0xC03E000000000000 to i64
  %c17 = icmp eq i64 %b17, %w17
  %f17 = call i32 @check(i1 %c17, ptr @name17)
  %t18 = add i32 %t17, %f17
  %r18 = call double @doubled(double 0x4008000000000000, double 0x4014000000000000)
  %b18 = bitcast double %r18 to i64
  %w18 = bitcast double 0x403E000000000000 to i64
  %c18 = icmp eq i64 %b18, %w18
  %f18 = call i32 @check(i1 %c18, ptr @name18)
  %t19 = add i32 %t18, %f18
  %r19 = call <2 x float> @sum_v2f32(<2 x float> splat (float 0x3FF0010000000000), <2 x float> splat (float 0x3FF0010000000000), <2 x float> splat (float 0xBFF0020000000000))
  %b19 = bitcast <2 x float> %r19 to <2 x i32>
  %w19 = bitcast <2 x float> splat (float 0x3E70000000000000) to <2 x i32>
  %q19 = icmp eq <2 x i32> %b19, %w19
  %c19 = call i1 @llvm.vector.reduce.and.v2i1(<2 x i1> %q19)
  %f19 = call i32 @check(i1 %c19, ptr @name19)
  %t20 = add i32 %t19, %f19
  %r20 = call <16 x float> @sum_v16f32(<16 x float> splat (float 0x3FF0010000000000), <16 x float> splat (float 0x3FF0010000000000), <16 x float> splat (float 0xBFF0020000000000))
  %b20 = bitcast <16 x float> %r20 to <16 x i32>
  %w20 = bitcast <16 x float> splat (float 0x3E70000000000000) to <16 x i32>
  %q20 = icmp eq <16 x i32> %b20, %w20
  %c20 = call i1 @llvm.vector.reduce.and.v16i1(<16 x i1> %q20)
  %f20 = call i32 @check(i1 %c20, ptr @name20)
  %t21 = add i32 %t20, %f20
  %r21 = call float @memory(ptr @y, float 0x3FF0010000000000, ptr @n)
  %b21 = bitcast float %r21 to i32
  %w21 = bitcast float 0x3E70000000000000 to i32
  %c21 = icmp eq i32 %b21, %w21
  %f21 = call i32 @check(i1 %c21, ptr @name21)
  %t22 = add i32 %t21, %f21
  %r22 = call half @sum_half(half 2.0, half 3.0, half 5.0)
  %b22 = bitcast half %r22 to i16
  %w22 = bitcast half 0x4026000000000000 to i16
  %c22 = icmp eq i16 %b22, %w22
  %f22 = call i32 @check(i1 %c22, ptr @name22)
  %t23 = add i32 %t22, %f22
  ret i32 %t23
}
attributes #0 = { nounwind "target-cpu"="haswell" }
