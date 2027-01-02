target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of lone_lanes.ll and its llc copy (`ref_`) on five
; words from a sequence that mixes signs and extremes, and reports each
; function whose results differ.

declare i32 @puts(ptr)
declare i64 @add_1(ptr)
declare i64 @ref_add_1(ptr)
declare i64 @add_3(ptr)
declare i64 @ref_add_3(ptr)
declare i64 @add_5(ptr)
declare i64 @ref_add_5(ptr)
declare i64 @mul_1(ptr)
declare i64 @ref_mul_1(ptr)
declare i64 @mul_3(ptr)
declare i64 @ref_mul_3(ptr)
declare i64 @mul_5(ptr)
declare i64 @ref_mul_5(ptr)
declare i64 @and_1(ptr)
declare i64 @ref_and_1(ptr)
declare i64 @and_3(ptr)
declare i64 @ref_and_3(ptr)
declare i64 @and_5(ptr)
declare i64 @ref_and_5(ptr)
declare i64 @or_1(ptr)
declare i64 @ref_or_1(ptr)
declare i64 @or_3(ptr)
declare i64 @ref_or_3(ptr)
declare i64 @or_5(ptr)
declare i64 @ref_or_5(ptr)
declare i64 @xor_1(ptr)
declare i64 @ref_xor_1(ptr)
declare i64 @xor_3(ptr)
declare i64 @ref_xor_3(ptr)
declare i64 @xor_5(ptr)
declare i64 @ref_xor_5(ptr)
declare i64 @smin_1(ptr)
declare i64 @ref_smin_1(ptr)
declare i64 @smin_3(ptr)
declare i64 @ref_smin_3(ptr)
declare i64 @smin_5(ptr)
declare i64 @ref_smin_5(ptr)
declare i64 @smax_1(ptr)
declare i64 @ref_smax_1(ptr)
declare i64 @smax_3(ptr)
declare i64 @ref_smax_3(ptr)
declare i64 @smax_5(ptr)
declare i64 @ref_smax_5(ptr)
declare i64 @umin_1(ptr)
declare i64 @ref_umin_1(ptr)
declare i64 @umin_3(ptr)
declare i64 @ref_umin_3(ptr)
declare i64 @umin_5(ptr)
declare i64 @ref_umin_5(ptr)
declare i64 @umax_1(ptr)
declare i64 @ref_umax_1(ptr)
declare i64 @umax_3(ptr)
declare i64 @ref_umax_3(ptr)
declare i64 @umax_5(ptr)
declare i64 @ref_umax_5(ptr)
@n_add_1 = private constant [6 x i8] c"add_1\00"
@n_add_3 = private constant [6 x i8] c"add_3\00"
@n_add_5 = private constant [6 x i8] c"add_5\00"
@n_mul_1 = private constant [6 x i8] c"mul_1\00"
@n_mul_3 = private constant [6 x i8] c"mul_3\00"
@n_mul_5 = private constant [6 x i8] c"mul_5\00"
@n_and_1 = private constant [6 x i8] c"and_1\00"
@n_and_3 = private constant [6 x i8] c"and_3\00"
@n_and_5 = private constant [6 x i8] c"and_5\00"
@n_or_1 = private constant [5 x i8] c"or_1\00"
@n_or_3 = private constant [5 x i8] c"or_3\00"
@n_or_5 = private constant [5 x i8] c"or_5\00"
@n_xor_1 = private constant [6 x i8] c"xor_1\00"
@n_xor_3 = private constant [6 x i8] c"xor_3\00"
@n_xor_5 = private constant [6 x i8] c"xor_5\00"
@n_smin_1 = private constant [7 x i8] c"smin_1\00"
@n_smin_3 = private constant [7 x i8] c"smin_3\00"
@n_smin_5 = private constant [7 x i8] c"smin_5\00"
@n_smax_1 = private constant [7 x i8] c"smax_1\00"
@n_smax_3 = private constant [7 x i8] c"smax_3\00"
@n_smax_5 = private constant [7 x i8] c"smax_5\00"
@n_umin_1 = private constant [7 x i8] c"umin_1\00"
@n_umin_3 = private constant [7 x i8] c"umin_3\00"
@n_umin_5 = private constant [7 x i8] c"umin_5\00"
@n_umax_1 = private constant [7 x i8] c"umax_1\00"
@n_umax_3 = private constant [7 x i8] c"umax_3\00"
@n_umax_5 = private constant [7 x i8] c"umax_5\00"
@extremes = private constant [4 x i64] [i64 -9223372036854775808, i64 9223372036854775807, i64 -1, i64 0]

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
  %a = alloca [5 x i64], align 16
  br label %loop
loop:
  %round = phi i64 [ 0, %entry ], [ %round.next, %loop ]
  %fails = phi i32 [ 0, %entry ], [ %f.last, %loop ]
  %s0 = mul i64 %round, 6364136223846793005
  %w0 = add i64 %s0, 1442695040888963407
  %w1 = mul i64 %w0, 6364136223846793005
  %w2 = xor i64 %w1, %w0
  %w3 = sub i64 0, %w2
  %w4 = or i64 %w1, 1
  %e = and i64 %round, 3
  %pe = getelementptr [4 x i64], ptr @extremes, i64 0, i64 %e
  %x = load i64, ptr %pe
  %k = lshr i64 %round, 2
  %slot = urem i64 %k, 5
  %p1 = getelementptr i64, ptr %a, i64 1
  %p2 = getelementptr i64, ptr %a, i64 2
  %p3 = getelementptr i64, ptr %a, i64 3
  %p4 = getelementptr i64, ptr %a, i64 4
  store i64 %w0, ptr %a
  store i64 %w1, ptr %p1
  store i64 %w2, ptr %p2
  store i64 %w3, ptr %p3
  store i64 %w4, ptr %p4
  %px = getelementptr i64, ptr %a, i64 %slot
  store i64 %x, ptr %px
  %o0 = call i64 @add_1(ptr %a)
  %r0 = call i64 @ref_add_1(ptr %a)
  %e0 = icmp eq i64 %o0, %r0
  %c0 = call i32 @check(i1 %e0, ptr @n_add_1)
  %f0 = add i32 %fails, %c0
  %o1 = call i64 @add_3(ptr %a)
  %r1 = call i64 @ref_add_3(ptr %a)
  %e1 = icmp eq i64 %o1, %r1
  %c1 = call i32 @check(i1 %e1, ptr @n_add_3)
  %f1 = add i32 %f0, %c1
  %o2 = call i64 @add_5(ptr %a)
  %r2 = call i64 @ref_add_5(ptr %a)
  %e2 = icmp eq i64 %o2, %r2
  %c2 = call i32 @check(i1 %e2, ptr @n_add_5)
  %f2 = add i32 %f1, %c2
  %o3 = call i64 @mul_1(ptr %a)
  %r3 = call i64 @ref_mul_1(ptr %a)
  %e3 = icmp eq i64 %o3, %r3
  %c3 = call i32 @check(i1 %e3, ptr @n_mul_1)
  %f3 = add i32 %f2, %c3
  %o4 = call i64 @mul_3(ptr %a)
  %r4 = call i64 @ref_mul_3(ptr %a)
  %e4 = icmp eq i64 %o4, %r4
  %c4 = call i32 @check(i1 %e4, ptr @n_mul_3)
  %f4 = add i32 %f3, %c4
  %o5 = call i64 @mul_5(ptr %a)
  %r5 = call i64 @ref_mul_5(ptr %a)
  %e5 = icmp eq i64 %o5, %r5
  %c5 = call i32 @check(i1 %e5, ptr @n_mul_5)
  %f5 = add i32 %f4, %c5
  %o6 = call i64 @and_1(ptr %a)
  %r6 = call i64 @ref_and_1(ptr %a)
  %e6 = icmp eq i64 %o6, %r6
  %c6 = call i32 @check(i1 %e6, ptr @n_and_1)
  %f6 = add i32 %f5, %c6
  %o7 = call i64 @and_3(ptr %a)
  %r7 = call i64 @ref_and_3(ptr %a)
  %e7 = icmp eq i64 %o7, %r7
  %c7 = call i32 @check(i1 %e7, ptr @n_and_3)
  %f7 = add i32 %f6, %c7
  %o8 = call i64 @and_5(ptr %a)
  %r8 = call i64 @ref_and_5(ptr %a)
  %e8 = icmp eq i64 %o8, %r8
  %c8 = call i32 @check(i1 %e8, ptr @n_and_5)
  %f8 = add i32 %f7, %c8
  %o9 = call i64 @or_1(ptr %a)
  %r9 = call i64 @ref_or_1(ptr %a)
  %e9 = icmp eq i64 %o9, %r9
  %c9 = call i32 @check(i1 %e9, ptr @n_or_1)
  %f9 = add i32 %f8, %c9
  %o10 = call i64 @or_3(ptr %a)
  %r10 = call i64 @ref_or_3(ptr %a)
  %e10 = icmp eq i64 %o10, %r10
  %c10 = call i32 @check(i1 %e10, ptr @n_or_3)
  %f10 = add i32 %f9, %c10
  %o11 = call i64 @or_5(ptr %a)
  %r11 = call i64 @ref_or_5(ptr %a)
  %e11 = icmp eq i64 %o11, %r11
  %c11 = call i32 @check(i1 %e11, ptr @n_or_5)
  %f11 = add i32 %f10, %c11
  %o12 = call i64 @xor_1(ptr %a)
  %r12 = call i64 @ref_xor_1(ptr %a)
  %e12 = icmp eq i64 %o12, %r12
  %c12 = call i32 @check(i1 %e12, ptr @n_xor_1)
  %f12 = add i32 %f11, %c12
  %o13 = call i64 @xor_3(ptr %a)
  %r13 = call i64 @ref_xor_3(ptr %a)
  %e13 = icmp eq i64 %o13, %r13
  %c13 = call i32 @check(i1 %e13, ptr @n_xor_3)
  %f13 = add i32 %f12, %c13
  %o14 = call i64 @xor_5(ptr %a)
  %r14 = call i64 @ref_xor_5(ptr %a)
  %e14 = icmp eq i64 %o14, %r14
  %c14 = call i32 @check(i1 %e14, ptr @n_xor_5)
  %f14 = add i32 %f13, %c14
  %o15 = call i64 @smin_1(ptr %a)
  %r15 = call i64 @ref_smin_1(ptr %a)
  %e15 = icmp eq i64 %o15, %r15
  %c15 = call i32 @check(i1 %e15, ptr @n_smin_1)
  %f15 = add i32 %f14, %c15
  %o16 = call i64 @smin_3(ptr %a)
  %r16 = call i64 @ref_smin_3(ptr %a)
  %e16 = icmp eq i64 %o16, %r16
  %c16 = call i32 @check(i1 %e16, ptr @n_smin_3)
  %f16 = add i32 %f15, %c16
  %o17 = call i64 @smin_5(ptr %a)
  %r17 = call i64 @ref_smin_5(ptr %a)
  %e17 = icmp eq i64 %o17, %r17
  %c17 = call i32 @check(i1 %e17, ptr @n_smin_5)
  %f17 = add i32 %f16, %c17
  %o18 = call i64 @smax_1(ptr %a)
  %r18 = call i64 @ref_smax_1(ptr %a)
  %e18 = icmp eq i64 %o18, %r18
  %c18 = call i32 @check(i1 %e18, ptr @n_smax_1)
  %f18 = add i32 %f17, %c18
  %o19 = call i64 @smax_3(ptr %a)
  %r19 = call i64 @ref_smax_3(ptr %a)
  %e19 = icmp eq i64 %o19, %r19
  %c19 = call i32 @check(i1 %e19, ptr @n_smax_3)
  %f19 = add i32 %f18, %c19
  %o20 = call i64 @smax_5(ptr %a)
  %r20 = call i64 @ref_smax_5(ptr %a)
  %e20 = icmp eq i64 %o20, %r20
  %c20 = call i32 @check(i1 %e20, ptr @n_smax_5)
  %f20 = add i32 %f19, %c20
  %o21 = call i64 @umin_1(ptr %a)
  %r21 = call i64 @ref_umin_1(ptr %a)
  %e21 = icmp eq i64 %o21, %r21
  %c21 = call i32 @check(i1 %e21, ptr @n_umin_1)
  %f21 = add i32 %f20, %c21
  %o22 = call i64 @umin_3(ptr %a)
  %r22 = call i64 @ref_umin_3(ptr %a)
  %e22 = icmp eq i64 %o22, %r22
  %c22 = call i32 @check(i1 %e22, ptr @n_umin_3)
  %f22 = add i32 %f21, %c22
  %o23 = call i64 @umin_5(ptr %a)
  %r23 = call i64 @ref_umin_5(ptr %a)
  %e23 = icmp eq i64 %o23, %r23
  %c23 = call i32 @check(i1 %e23, ptr @n_umin_5)
  %f23 = add i32 %f22, %c23
  %o24 = call i64 @umax_1(ptr %a)
  %r24 = call i64 @ref_umax_1(ptr %a)
  %e24 = icmp eq i64 %o24, %r24
  %c24 = call i32 @check(i1 %e24, ptr @n_umax_1)
  %f24 = add i32 %f23, %c24
  %o25 = call i64 @umax_3(ptr %a)
  %r25 = call i64 @ref_umax_3(ptr %a)
  %e25 = icmp eq i64 %o25, %r25
  %c25 = call i32 @check(i1 %e25, ptr @n_umax_3)
  %f25 = add i32 %f24, %c25
  %o26 = call i64 @umax_5(ptr %a)
  %r26 = call i64 @ref_umax_5(ptr %a)
  %e26 = icmp eq i64 %o26, %r26
  %c26 = call i32 @check(i1 %e26, ptr @n_umax_5)
  %f26 = add i32 %f25, %c26
  %f.last = add i32 %f26, 0
  %round.next = add i64 %round, 1
  %done = icmp eq i64 %round.next, 1000
  br i1 %done, label %exit, label %loop
exit:
  %capped = call i32 @llvm.umin.i32(i32 %f.last, i32 100)
  ret i32 %capped
}

declare i32 @llvm.umin.i32(i32, i32)
