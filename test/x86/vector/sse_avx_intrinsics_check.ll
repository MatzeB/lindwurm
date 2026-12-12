; Execution checker compiled by cg_test.py, independently of the tested
; module sse_avx_intrinsics.ll. Runs the COMISS/UCOMISD intrinsics on all
; pairs of zeros, ones, infinities and NaNs against fcmp of their lane 0,
; cmp.ss's not-less-than predicate against its mask, and fmaddsub against
; llvm.fma lane by lane. A failed check prints its name and pair; main
; returns the number of failures, at most 255.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @printf(ptr, ...)
declare i32 @comieq(<4 x float>, <4 x float>)
declare i32 @comilt(<4 x float>, <4 x float>)
declare i32 @ucomineq_sd(<2 x double>, <2 x double>)
declare i32 @ucomige_sd(<2 x double>, <2 x double>)
declare <4 x float> @cmp_ss(<4 x float>, <4 x float>)
declare <8 x float> @fmaddsub256(<8 x float>, <8 x float>, <8 x float>)
declare <2 x double> @fmaddsub_pd(<2 x double>, <2 x double>, <2 x double>)
declare float @llvm.fma.f32(float, float, float)
declare double @llvm.fma.f64(double, double, double)
declare i32 @llvm.umin.i32(i32, i32)

@failures = internal global i32 0
@format = private constant [20 x i8] c"%s failed at %d %d\0A\00"
@values = private constant [7 x float] [float 0.0, float -0.0, float 1.0, float -1.5, float 0x7FF0000000000000, float 0xFFF0000000000000, float 0x7FF8000000000000]
@name.comieq = private constant [7 x i8] c"comieq\00"
@name.comilt = private constant [7 x i8] c"comilt\00"
@name.ucomineq = private constant [9 x i8] c"ucomineq\00"
@name.ucomige = private constant [8 x i8] c"ucomige\00"
@name.cmp_ss = private constant [7 x i8] c"cmp_ss\00"
@name.fmaddsub = private constant [9 x i8] c"fmaddsub\00"

define internal void @check(i1 %ok, ptr %name, i32 %i, i32 %j) {
  br i1 %ok, label %done, label %fail

fail:
  %n = load i32, ptr @failures
  %n1 = add i32 %n, 1
  store i32 %n1, ptr @failures
  call i32 (ptr, ...) @printf(ptr @format, ptr %name, i32 %i, i32 %j)
  br label %done

done:
  ret void
}

define internal void @check_result(i32 %got, i1 %want, ptr %name, i32 %i, i32 %j) {
  %w = zext i1 %want to i32
  %ok = icmp eq i32 %got, %w
  call void @check(i1 %ok, ptr %name, i32 %i, i32 %j)
  ret void
}

define internal void @check_pair(i32 %i, i32 %j) {
  %pa = getelementptr float, ptr @values, i32 %i
  %pb = getelementptr float, ptr @values, i32 %j
  %a = load float, ptr %pa
  %b = load float, ptr %pb
  %va = insertelement <4 x float> <float poison, float 2.0, float 3.0, float 4.0>, float %a, i64 0
  %vb = insertelement <4 x float> <float poison, float 5.0, float 6.0, float 7.0>, float %b, i64 0
  %eq = call i32 @comieq(<4 x float> %va, <4 x float> %vb)
  %oeq = fcmp oeq float %a, %b
  call void @check_result(i32 %eq, i1 %oeq, ptr @name.comieq, i32 %i, i32 %j)
  %lt = call i32 @comilt(<4 x float> %va, <4 x float> %vb)
  %olt = fcmp olt float %a, %b
  call void @check_result(i32 %lt, i1 %olt, ptr @name.comilt, i32 %i, i32 %j)
  %da = fpext float %a to double
  %db = fpext float %b to double
  %wa = insertelement <2 x double> <double poison, double 2.0>, double %da, i64 0
  %wb = insertelement <2 x double> <double poison, double 5.0>, double %db, i64 0
  %ne = call i32 @ucomineq_sd(<2 x double> %wa, <2 x double> %wb)
  %une = fcmp une double %da, %db
  call void @check_result(i32 %ne, i1 %une, ptr @name.ucomineq, i32 %i, i32 %j)
  %ge = call i32 @ucomige_sd(<2 x double> %wa, <2 x double> %wb)
  %oge = fcmp oge double %da, %db
  call void @check_result(i32 %ge, i1 %oge, ptr @name.ucomige, i32 %i, i32 %j)
  ; Predicate 5: not less than, true for unordered; lanes 1 to 3 of a.
  %c = call <4 x float> @cmp_ss(<4 x float> %va, <4 x float> %vb)
  %cb = bitcast <4 x float> %c to <4 x i32>
  %lane0 = extractelement <4 x i32> %cb, i64 0
  %uge = fcmp uge float %a, %b
  %mask = sext i1 %uge to i32
  %ok0 = icmp eq i32 %lane0, %mask
  %ab = bitcast <4 x float> %va to <4 x i32>
  %upper = shufflevector <4 x i32> %cb, <4 x i32> poison, <3 x i32> <i32 1, i32 2, i32 3>
  %upper.a = shufflevector <4 x i32> %ab, <4 x i32> poison, <3 x i32> <i32 1, i32 2, i32 3>
  %same = icmp eq <3 x i32> %upper, %upper.a
  %all = call i1 @llvm.vector.reduce.and.v3i1(<3 x i1> %same)
  %ok = and i1 %ok0, %all
  call void @check(i1 %ok, ptr @name.cmp_ss, i32 %i, i32 %j)
  ret void
}

declare i1 @llvm.vector.reduce.and.v3i1(<3 x i1>)

define internal void @check_fmaddsub() #0 {
  %a = bitcast <8 x i32> <i32 1065353216, i32 1073741824, i32 -1082130432, i32 1077936128, i32 1036831949, i32 1112014848, i32 -1054867456, i32 897988541> to <8 x float>
  %b = bitcast <8 x i32> <i32 1069547520, i32 -1069547520, i32 1084227584, i32 1036831949, i32 1078530011, i32 1065353216, i32 1093664768, i32 1120403456> to <8 x float>
  %c = bitcast <8 x i32> <i32 1036831949, i32 1065353216, i32 -1077936128, i32 1084227584, i32 1065353216, i32 1036831949, i32 1120403456, i32 -1082130432> to <8 x float>
  %r = call <8 x float> @fmaddsub256(<8 x float> %a, <8 x float> %b, <8 x float> %c)
  br label %loop

loop:
  %k = phi i32 [ 0, %0 ], [ %k1, %loop ]
  %x = extractelement <8 x float> %a, i32 %k
  %y = extractelement <8 x float> %b, i32 %k
  %z = extractelement <8 x float> %c, i32 %k
  %odd = and i32 %k, 1
  %even = icmp eq i32 %odd, 0
  %nz = fneg float %z
  %addend = select i1 %even, float %nz, float %z
  %want = call float @llvm.fma.f32(float %x, float %y, float %addend)
  %got = extractelement <8 x float> %r, i32 %k
  %gb = bitcast float %got to i32
  %wb = bitcast float %want to i32
  %ok = icmp eq i32 %gb, %wb
  call void @check(i1 %ok, ptr @name.fmaddsub, i32 %k, i32 8)
  %k1 = add i32 %k, 1
  %more = icmp ult i32 %k1, 8
  br i1 %more, label %loop, label %pd

pd:
  %pa = shufflevector <8 x float> %a, <8 x float> poison, <2 x i32> <i32 0, i32 1>
  %pb = shufflevector <8 x float> %b, <8 x float> poison, <2 x i32> <i32 2, i32 3>
  %pc = shufflevector <8 x float> %c, <8 x float> poison, <2 x i32> <i32 4, i32 5>
  %da = fpext <2 x float> %pa to <2 x double>
  %db = fpext <2 x float> %pb to <2 x double>
  %dc = fpext <2 x float> %pc to <2 x double>
  %dr = call <2 x double> @fmaddsub_pd(<2 x double> %da, <2 x double> %db, <2 x double> %dc)
  %a0 = extractelement <2 x double> %da, i64 0
  %b0 = extractelement <2 x double> %db, i64 0
  %c0 = extractelement <2 x double> %dc, i64 0
  %n0 = fneg double %c0
  %w0 = call double @llvm.fma.f64(double %a0, double %b0, double %n0)
  %a1 = extractelement <2 x double> %da, i64 1
  %b1 = extractelement <2 x double> %db, i64 1
  %c1 = extractelement <2 x double> %dc, i64 1
  %w1 = call double @llvm.fma.f64(double %a1, double %b1, double %c1)
  %g0 = extractelement <2 x double> %dr, i64 0
  %g1 = extractelement <2 x double> %dr, i64 1
  %e0 = fcmp oeq double %g0, %w0
  %e1 = fcmp oeq double %g1, %w1
  %e = and i1 %e0, %e1
  call void @check(i1 %e, ptr @name.fmaddsub, i32 0, i32 2)
  ret void
}

define i32 @main() {
entry:
  br label %outer

outer:
  %i = phi i32 [ 0, %entry ], [ %i1, %inner.done ]
  br label %inner

inner:
  %j = phi i32 [ 0, %outer ], [ %j1, %inner ]
  call void @check_pair(i32 %i, i32 %j)
  %j1 = add i32 %j, 1
  %more.j = icmp ult i32 %j1, 7
  br i1 %more.j, label %inner, label %inner.done

inner.done:
  %i1 = add i32 %i, 1
  %more.i = icmp ult i32 %i1, 7
  br i1 %more.i, label %outer, label %done

done:
  call void @check_fmaddsub()
  %n = load i32, ptr @failures
  %capped = call i32 @llvm.umin.i32(i32 %n, i32 255)
  ret i32 %capped
}

attributes #0 = { "target-cpu"="haswell" "target-features"="+avx,+avx2,+f16c,+fma" }
