; The checker of ymm_abi.ll, whose functions it calls and whose ext_*
; callees it defines: results against the values computed for them; the
; exit status is the number of failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <4 x i64> @sum(<4 x i64>, <4 x i64>) #0
declare double @mixed(i64, <8 x float>, double, i32, <4 x float>) #0
declare <2 x i64> @stack(<2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>) #0
declare <32 x i8> @bytes(<32 x i8>, <16 x i16>) #0
declare void @call_sum(ptr, ptr, ptr) #0
declare double @call_mixed(ptr, ptr) #0
declare void @call_stack(ptr, ptr) #0
declare <4 x i64> @forward(<4 x i64>, <4 x i64>) #0
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)

; The callees ymm_abi.ll calls: a - b; v[0] + 2d + i + j + w[3];
; a9 - a8 + a1.
define <4 x i64> @ext_sum(<4 x i64> %a, <4 x i64> %b) #0 {
  %r = sub <4 x i64> %a, %b
  ret <4 x i64> %r
}

define double @ext_mixed(i64 %i, <8 x float> %v, double %d, i32 %j, <4 x float> %w) #0 {
  %e = extractelement <8 x float> %v, i32 0
  %f = fpext float %e to double
  %d2 = fadd double %d, %d
  %g = fadd double %f, %d2
  %k = sitofp i64 %i to double
  %h = fadd double %g, %k
  %l = sitofp i32 %j to double
  %m = fadd double %h, %l
  %n = extractelement <4 x float> %w, i32 3
  %o = fpext float %n to double
  %p = fadd double %m, %o
  ret double %p
}

define <2 x i64> @ext_stack(<2 x i64> %a0, <2 x i64> %a1, <2 x i64> %a2, <2 x i64> %a3, <2 x i64> %a4, <2 x i64> %a5, <2 x i64> %a6, <2 x i64> %a7, <2 x i64> %a8, <2 x i64> %a9) #0 {
  %d = sub <2 x i64> %a9, %a8
  %r = add <2 x i64> %d, %a1
  ret <2 x i64> %r
}

@a = private constant [4 x i64] [i64 1, i64 -2, i64 3, i64 1099511627776]
@b = private constant [4 x i64] [i64 10, i64 20, i64 -30, i64 5]
@sum_expected = private constant [4 x i64] [i64 21, i64 38, i64 -57, i64 1099511627786]
@call_sum_expected = private constant [4 x i64] [i64 -8, i64 -24, i64 36, i64 2199023255547]
@forward_expected = private constant [4 x i64] [i64 9, i64 22, i64 -33, i64 -1099511627771]
@v = private constant [8 x float] [float 0.000000e+00, float 1.500000e+00, float 3.000000e+00, float 4.500000e+00, float 6.000000e+00, float 7.500000e+00, float 9.000000e+00, float 1.050000e+01]
@w = private constant [4 x float] [float 5.000000e-01, float 1.000000e+00, float 2.250000e+00, float 4.000000e+00]
@x = private constant [2 x i64] [i64 5, i64 6]
@stack_expected = private constant [2 x i64] [i64 71, i64 6]
@call_stack_expected = private constant [2 x i64] [i64 104, i64 204]
@bytes_expected = private constant [32 x i8] [i8 34, i8 30, i8 33, i8 29, i8 32, i8 28, i8 31, i8 27, i8 30, i8 26, i8 29, i8 25, i8 28, i8 24, i8 27, i8 23, i8 26, i8 22, i8 25, i8 21, i8 24, i8 20, i8 23, i8 19, i8 22, i8 18, i8 21, i8 17, i8 20, i8 16, i8 19, i8 15]
@sum_name = private constant [4 x i8] c"sum\00"
@mixed_name = private constant [6 x i8] c"mixed\00"
@stack_name = private constant [6 x i8] c"stack\00"
@bytes_name = private constant [6 x i8] c"bytes\00"
@call_sum_name = private constant [9 x i8] c"call_sum\00"
@call_mixed_name = private constant [11 x i8] c"call_mixed\00"
@call_stack_name = private constant [11 x i8] c"call_stack\00"
@forward_name = private constant [8 x i8] c"forward\00"

define i32 @report(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @same(ptr %p, ptr %q, i64 %n, ptr %name) {
  %c = call i32 @memcmp(ptr %p, ptr %q, i64 %n)
  %ok = icmp eq i32 %c, 0
  %r = call i32 @report(i1 %ok, ptr %name)
  ret i32 %r
}

define i32 @main() #0 {
  %out = alloca [32 x i8], align 32
  %va = load <4 x i64>, ptr @a, align 8
  %vb = load <4 x i64>, ptr @b, align 8
  %r0 = call <4 x i64> @sum(<4 x i64> %va, <4 x i64> %vb)
  store <4 x i64> %r0, ptr %out, align 32
  %e0 = call i32 @same(ptr %out, ptr @sum_expected, i64 32, ptr @sum_name)
  %vv = load <8 x float>, ptr @v, align 4
  %vw = load <4 x float>, ptr @w, align 4
  %r1 = call double @mixed(i64 -3, <8 x float> %vv, double 0.75, i32 7, <4 x float> %vw)
  %c1 = fcmp oeq double %r1, 17.5
  %e1 = call i32 @report(i1 %c1, ptr @mixed_name)
  %r2 = call <2 x i64> @stack(<2 x i64> <i64 1, i64 2>, <2 x i64> <i64 9, i64 9>, <2 x i64> <i64 9, i64 9>, <2 x i64> <i64 9, i64 9>, <2 x i64> <i64 9, i64 9>, <2 x i64> <i64 9, i64 9>, <2 x i64> <i64 9, i64 9>, <2 x i64> <i64 9, i64 9>, <2 x i64> <i64 100, i64 7>, <2 x i64> <i64 30, i64 3>)
  store <2 x i64> %r2, ptr %out, align 32
  %e2 = call i32 @same(ptr %out, ptr @stack_expected, i64 16, ptr @stack_name)
  %r3 = call <32 x i8> @bytes(<32 x i8> <i8 0, i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 8, i8 9, i8 10, i8 11, i8 12, i8 13, i8 14, i8 15, i8 16, i8 17, i8 18, i8 19, i8 20, i8 21, i8 22, i8 23, i8 24, i8 25, i8 26, i8 27, i8 28, i8 29, i8 30, i8 31>, <16 x i16> <i16 3, i16 260, i16 517, i16 774, i16 1031, i16 1288, i16 1545, i16 1802, i16 2059, i16 2316, i16 2573, i16 2830, i16 3087, i16 3344, i16 3601, i16 3858>)
  store <32 x i8> %r3, ptr %out, align 32
  %e3 = call i32 @same(ptr %out, ptr @bytes_expected, i64 32, ptr @bytes_name)
  call void @call_sum(ptr %out, ptr @a, ptr @b)
  %e4 = call i32 @same(ptr %out, ptr @call_sum_expected, i64 32, ptr @call_sum_name)
  %r5 = call double @call_mixed(ptr @v, ptr @w)
  %c5 = fcmp oeq double %r5, 999.5
  %e5 = call i32 @report(i1 %c5, ptr @call_mixed_name)
  call void @call_stack(ptr %out, ptr @x)
  %e6 = call i32 @same(ptr %out, ptr @call_stack_expected, i64 16, ptr @call_stack_name)
  %r7 = call <4 x i64> @forward(<4 x i64> %va, <4 x i64> %vb)
  store <4 x i64> %r7, ptr %out, align 32
  %e7 = call i32 @same(ptr %out, ptr @forward_expected, i64 32, ptr @forward_name)
  %s1 = add i32 %e0, %e1
  %s2 = add i32 %s1, %e2
  %s3 = add i32 %s2, %e3
  %s4 = add i32 %s3, %e4
  %s5 = add i32 %s4, %e5
  %s6 = add i32 %s5, %e6
  %s7 = add i32 %s6, %e7
  ret i32 %s7
}

attributes #0 = { "target-features"="+avx2" }
