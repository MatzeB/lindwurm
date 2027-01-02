target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of long_minmax.ll and its llc copy (`ref_`) on four
; words from a sequence that mixes signs and extremes, and reports each
; function whose results differ.

declare i32 @puts(ptr)
declare i64 @smin_2(ptr)
declare i64 @ref_smin_2(ptr)
declare i64 @smin_3(ptr)
declare i64 @ref_smin_3(ptr)
declare i64 @smin_4(ptr)
declare i64 @ref_smin_4(ptr)
declare i64 @smax_2(ptr)
declare i64 @ref_smax_2(ptr)
declare i64 @smax_3(ptr)
declare i64 @ref_smax_3(ptr)
declare i64 @smax_4(ptr)
declare i64 @ref_smax_4(ptr)
declare i64 @umin_2(ptr)
declare i64 @ref_umin_2(ptr)
declare i64 @umin_3(ptr)
declare i64 @ref_umin_3(ptr)
declare i64 @umin_4(ptr)
declare i64 @ref_umin_4(ptr)
declare i64 @umax_2(ptr)
declare i64 @ref_umax_2(ptr)
declare i64 @umax_3(ptr)
declare i64 @ref_umax_3(ptr)
declare i64 @umax_4(ptr)
declare i64 @ref_umax_4(ptr)
@n_smin_2 = private constant [7 x i8] c"smin_2\00"
@n_smin_3 = private constant [7 x i8] c"smin_3\00"
@n_smin_4 = private constant [7 x i8] c"smin_4\00"
@n_smax_2 = private constant [7 x i8] c"smax_2\00"
@n_smax_3 = private constant [7 x i8] c"smax_3\00"
@n_smax_4 = private constant [7 x i8] c"smax_4\00"
@n_umin_2 = private constant [7 x i8] c"umin_2\00"
@n_umin_3 = private constant [7 x i8] c"umin_3\00"
@n_umin_4 = private constant [7 x i8] c"umin_4\00"
@n_umax_2 = private constant [7 x i8] c"umax_2\00"
@n_umax_3 = private constant [7 x i8] c"umax_3\00"
@n_umax_4 = private constant [7 x i8] c"umax_4\00"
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
  %a = alloca [4 x i64], align 16
  br label %loop
loop:
  %round = phi i64 [ 0, %entry ], [ %round.next, %loop ]
  %fails = phi i32 [ 0, %entry ], [ %f.last, %loop ]
  %s0 = mul i64 %round, 6364136223846793005
  %w0 = add i64 %s0, 1442695040888963407
  %w1 = mul i64 %w0, 6364136223846793005
  %w2 = xor i64 %w1, %w0
  %w3 = sub i64 0, %w2
  %e = and i64 %round, 3
  %pe = getelementptr [4 x i64], ptr @extremes, i64 0, i64 %e
  %x = load i64, ptr %pe
  %k = lshr i64 %round, 2
  %slot = and i64 %k, 3
  %p0 = getelementptr i64, ptr %a, i64 0
  %p1 = getelementptr i64, ptr %a, i64 1
  %p2 = getelementptr i64, ptr %a, i64 2
  %p3 = getelementptr i64, ptr %a, i64 3
  store i64 %w0, ptr %p0
  store i64 %w1, ptr %p1
  store i64 %w2, ptr %p2
  store i64 %w3, ptr %p3
  %px = getelementptr i64, ptr %a, i64 %slot
  store i64 %x, ptr %px
  %o0 = call i64 @smin_2(ptr %a)
  %r0 = call i64 @ref_smin_2(ptr %a)
  %e0 = icmp eq i64 %o0, %r0
  %c0 = call i32 @check(i1 %e0, ptr @n_smin_2)
  %f0 = add i32 %fails, %c0
  %o1 = call i64 @smin_3(ptr %a)
  %r1 = call i64 @ref_smin_3(ptr %a)
  %e1 = icmp eq i64 %o1, %r1
  %c1 = call i32 @check(i1 %e1, ptr @n_smin_3)
  %f1 = add i32 %f0, %c1
  %o2 = call i64 @smin_4(ptr %a)
  %r2 = call i64 @ref_smin_4(ptr %a)
  %e2 = icmp eq i64 %o2, %r2
  %c2 = call i32 @check(i1 %e2, ptr @n_smin_4)
  %f2 = add i32 %f1, %c2
  %o3 = call i64 @smax_2(ptr %a)
  %r3 = call i64 @ref_smax_2(ptr %a)
  %e3 = icmp eq i64 %o3, %r3
  %c3 = call i32 @check(i1 %e3, ptr @n_smax_2)
  %f3 = add i32 %f2, %c3
  %o4 = call i64 @smax_3(ptr %a)
  %r4 = call i64 @ref_smax_3(ptr %a)
  %e4 = icmp eq i64 %o4, %r4
  %c4 = call i32 @check(i1 %e4, ptr @n_smax_3)
  %f4 = add i32 %f3, %c4
  %o5 = call i64 @smax_4(ptr %a)
  %r5 = call i64 @ref_smax_4(ptr %a)
  %e5 = icmp eq i64 %o5, %r5
  %c5 = call i32 @check(i1 %e5, ptr @n_smax_4)
  %f5 = add i32 %f4, %c5
  %o6 = call i64 @umin_2(ptr %a)
  %r6 = call i64 @ref_umin_2(ptr %a)
  %e6 = icmp eq i64 %o6, %r6
  %c6 = call i32 @check(i1 %e6, ptr @n_umin_2)
  %f6 = add i32 %f5, %c6
  %o7 = call i64 @umin_3(ptr %a)
  %r7 = call i64 @ref_umin_3(ptr %a)
  %e7 = icmp eq i64 %o7, %r7
  %c7 = call i32 @check(i1 %e7, ptr @n_umin_3)
  %f7 = add i32 %f6, %c7
  %o8 = call i64 @umin_4(ptr %a)
  %r8 = call i64 @ref_umin_4(ptr %a)
  %e8 = icmp eq i64 %o8, %r8
  %c8 = call i32 @check(i1 %e8, ptr @n_umin_4)
  %f8 = add i32 %f7, %c8
  %o9 = call i64 @umax_2(ptr %a)
  %r9 = call i64 @ref_umax_2(ptr %a)
  %e9 = icmp eq i64 %o9, %r9
  %c9 = call i32 @check(i1 %e9, ptr @n_umax_2)
  %f9 = add i32 %f8, %c9
  %o10 = call i64 @umax_3(ptr %a)
  %r10 = call i64 @ref_umax_3(ptr %a)
  %e10 = icmp eq i64 %o10, %r10
  %c10 = call i32 @check(i1 %e10, ptr @n_umax_3)
  %f10 = add i32 %f9, %c10
  %o11 = call i64 @umax_4(ptr %a)
  %r11 = call i64 @ref_umax_4(ptr %a)
  %e11 = icmp eq i64 %o11, %r11
  %c11 = call i32 @check(i1 %e11, ptr @n_umax_4)
  %f11 = add i32 %f10, %c11
  %f.last = add i32 %f11, 0
  %round.next = add i64 %round, 1
  %done = icmp eq i64 %round.next, 1000
  br i1 %done, label %exit, label %loop
exit:
  %capped = call i32 @llvm.umin.i32(i32 %f.last, i32 100)
  ret i32 %capped
}

declare i32 @llvm.umin.i32(i32, i32)
