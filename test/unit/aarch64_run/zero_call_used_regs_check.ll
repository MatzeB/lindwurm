target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of zero_call_used_regs.ll and its llc copy (`ref_`)
; and reports each whose results differ.

declare i32 @puts(ptr)
declare i64 @gpr_result(i64, i64, double)
declare i64 @ref_gpr_result(i64, i64, double)
declare i128 @pair_result(i64, i64)
declare i128 @ref_pair_result(i64, i64)
declare double @double_result(double, i64)
declare double @ref_double_result(double, i64)
declare { double, double } @double_pair_result(double, double)
declare { double, double } @ref_double_pair_result(double, double)
declare <4 x i32> @vector_result(<4 x i32>, i32)
declare <4 x i32> @ref_vector_result(<4 x i32>, i32)
declare void @memory_result(ptr sret([4 x i64]), i64)
declare void @ref_memory_result(ptr sret([4 x i64]), i64)
declare i64 @weighted(i64, i64, i64, i64, i64, i64, i64, i64)
declare i64 @sibling_call(i64, i64)
declare i64 @ref_sibling_call(i64, i64)
declare i64 @indirect_sibling_call(ptr, i64, i64)
declare i64 @ref_indirect_sibling_call(ptr, i64, i64)
declare i64 @two_returns(i64, i64)
declare i64 @ref_two_returns(i64, i64)
declare i64 @across_call(i64, i64)
declare i64 @ref_across_call(i64, i64)

@n_gpr = private constant [11 x i8] c"gpr_result\00"
@n_pair = private constant [12 x i8] c"pair_result\00"
@n_double = private constant [14 x i8] c"double_result\00"
@n_double_pair = private constant [19 x i8] c"double_pair_result\00"
@n_vector = private constant [14 x i8] c"vector_result\00"
@n_memory = private constant [14 x i8] c"memory_result\00"
@n_sibling = private constant [13 x i8] c"sibling_call\00"
@n_indirect = private constant [22 x i8] c"indirect_sibling_call\00"
@n_two_a = private constant [14 x i8] c"two_returns a\00"
@n_two_b = private constant [14 x i8] c"two_returns b\00"
@n_across = private constant [12 x i8] c"across_call\00"

define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  %r = call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %g0 = call i64 @gpr_result(i64 123456789, i64 -987, double -4.5e3)
  %g1 = call i64 @ref_gpr_result(i64 123456789, i64 -987, double -4.5e3)
  %cg = icmp eq i64 %g0, %g1
  %f0 = call i32 @check(i1 %cg, ptr @n_gpr)

  %p0 = call i128 @pair_result(i64 -1, i64 -3)
  %p1 = call i128 @ref_pair_result(i64 -1, i64 -3)
  %cp = icmp eq i128 %p0, %p1
  %f1 = call i32 @check(i1 %cp, ptr @n_pair)

  %d0 = call double @double_result(double 2.5, i64 -7)
  %d1 = call double @ref_double_result(double 2.5, i64 -7)
  %cd = fcmp oeq double %d0, %d1
  %f2 = call i32 @check(i1 %cd, ptr @n_double)

  %q0 = call { double, double } @double_pair_result(double 1.25, double 8.0)
  %q1 = call { double, double } @ref_double_pair_result(double 1.25, double 8.0)
  %q0a = extractvalue { double, double } %q0, 0
  %q0b = extractvalue { double, double } %q0, 1
  %q1a = extractvalue { double, double } %q1, 0
  %q1b = extractvalue { double, double } %q1, 1
  %cqa = fcmp oeq double %q0a, %q1a
  %cqb = fcmp oeq double %q0b, %q1b
  %cq = and i1 %cqa, %cqb
  %f3 = call i32 @check(i1 %cq, ptr @n_double_pair)

  %v0 = call <4 x i32> @vector_result(<4 x i32> <i32 1, i32 -2, i32 30000, i32 -400000>, i32 -77)
  %v1 = call <4 x i32> @ref_vector_result(<4 x i32> <i32 1, i32 -2, i32 30000, i32 -400000>, i32 -77)
  %vb0 = bitcast <4 x i32> %v0 to i128
  %vb1 = bitcast <4 x i32> %v1 to i128
  %cv = icmp eq i128 %vb0, %vb1
  %f4 = call i32 @check(i1 %cv, ptr @n_vector)

  %m0 = alloca [4 x i64]
  %m1 = alloca [4 x i64]
  call void @memory_result(ptr sret([4 x i64]) %m0, i64 -12345)
  call void @ref_memory_result(ptr sret([4 x i64]) %m1, i64 -12345)
  %mv0 = load i256, ptr %m0
  %mv1 = load i256, ptr %m1
  %cm = icmp eq i256 %mv0, %mv1
  %f5 = call i32 @check(i1 %cm, ptr @n_memory)

  %s0 = call i64 @sibling_call(i64 1000, i64 -31)
  %s1 = call i64 @ref_sibling_call(i64 1000, i64 -31)
  %cs = icmp eq i64 %s0, %s1
  %f6 = call i32 @check(i1 %cs, ptr @n_sibling)

  %i0 = call i64 @indirect_sibling_call(ptr @weighted, i64 99, i64 -5)
  %i1 = call i64 @ref_indirect_sibling_call(ptr @weighted, i64 99, i64 -5)
  %ci = icmp eq i64 %i0, %i1
  %f7 = call i32 @check(i1 %ci, ptr @n_indirect)

  %t0 = call i64 @two_returns(i64 90, i64 7)
  %t1 = call i64 @ref_two_returns(i64 90, i64 7)
  %cta = icmp eq i64 %t0, %t1
  %f8 = call i32 @check(i1 %cta, ptr @n_two_a)
  %t2 = call i64 @two_returns(i64 7, i64 90)
  %t3 = call i64 @ref_two_returns(i64 7, i64 90)
  %ctb = icmp eq i64 %t2, %t3
  %f9 = call i32 @check(i1 %ctb, ptr @n_two_b)

  %a0 = call i64 @across_call(i64 17, i64 -3)
  %a1 = call i64 @ref_across_call(i64 17, i64 -3)
  %ca = icmp eq i64 %a0, %a1
  %f10 = call i32 @check(i1 %ca, ptr @n_across)

  %r1 = add i32 %f0, %f1
  %r2 = add i32 %r1, %f2
  %r3 = add i32 %r2, %f3
  %r4 = add i32 %r3, %f4
  %r5 = add i32 %r4, %f5
  %r6 = add i32 %r5, %f6
  %r7 = add i32 %r6, %f7
  %r8 = add i32 %r7, %f8
  %r9 = add i32 %r8, %f9
  %r10 = add i32 %r9, %f10
  ret i32 %r10
}
