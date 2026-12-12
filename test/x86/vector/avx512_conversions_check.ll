; Execution checker compiled by cg_test.py, independently of the tested
; module avx512_conversions.ll. Compares the masked conversions with
; fptosi, fptoui, llvm.floor and a select of the pass-through lane by lane,
; the approximate reciprocals with fdiv to a relative 2^-14, and a compress
; with its expected lanes. A failed check prints its name and lane; main
; returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @printf(ptr, ...)
declare <2 x i64> @cvtpd2qq128(<2 x double>, <2 x i64>, i8)
declare <4 x i64> @cvttps2uqq256(<4 x float>, <4 x i64>, i8)
declare void @cvtpd2qq512_down(ptr, ptr)
declare void @cvtpd2udq512(ptr, ptr, ptr, i8)
declare void @cvtps2pd512(ptr, ptr)
declare <4 x float> @rcp14(<4 x float>, <4 x float>, i8)
declare void @rsqrt14_512(ptr, ptr)
declare <4 x i64> @compress256(<4 x i64>, <4 x i64>, i8)
declare double @llvm.floor.f64(double)
declare double @llvm.sqrt.f64(double)
declare double @llvm.fabs.f64(double)

@failures = internal global i32 0
@format = private constant [17 x i8] c"%s failed at %d\0A\00"
@doubles = private constant [8 x double] [double 2.5, double -3.5, double 1.0e10, double -0.75, double 7.25, double 0.5, double 123456.875, double 1.5]
@positive = private constant [8 x double] [double 2.5, double 3.75, double 4.0e9, double 0.75, double 7.25, double 0.5, double 123456.875, double 1.5]
@floats = private constant [8 x float] [float 2.5, float 3.75, float 4.0e9, float 0.75, float 7.25, float 0.5, float 123456.875, float 1.5]
@source32 = private constant [8 x i32] [i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18]
@name.cvtpd2qq128 = private constant [12 x i8] c"cvtpd2qq128\00"
@name.cvttps2uqq256 = private constant [14 x i8] c"cvttps2uqq256\00"
@name.down = private constant [17 x i8] c"cvtpd2qq512_down\00"
@name.udq = private constant [13 x i8] c"cvtpd2udq512\00"
@name.pd = private constant [12 x i8] c"cvtps2pd512\00"
@name.rcp14 = private constant [6 x i8] c"rcp14\00"
@name.rsqrt14 = private constant [12 x i8] c"rsqrt14_512\00"
@name.compress = private constant [12 x i8] c"compress256\00"

define internal void @check(i1 %ok, ptr %name, i32 %lane) {
  br i1 %ok, label %done, label %fail

fail:
  %n = load i32, ptr @failures
  %n1 = add i32 %n, 1
  store i32 %n1, ptr @failures
  call i32 (ptr, ...) @printf(ptr @format, ptr %name, i32 %lane)
  br label %done

done:
  ret void
}

define internal i1 @close(double %got, double %want) {
  %d = fsub double %got, %want
  %ad = call double @llvm.fabs.f64(double %d)
  %aw = call double @llvm.fabs.f64(double %want)
  %bound = fmul double %aw, 0x3F10000000000000
  %ok = fcmp ole double %ad, %bound
  ret i1 %ok
}

define i32 @main() #0 {
entry:
  ; Two lanes under mask 0b10: lane 0 keeps 100, lane 1 rounds -3.5 to -4.
  %d2 = load <2 x double>, ptr @doubles
  %q2 = call <2 x i64> @cvtpd2qq128(<2 x double> %d2, <2 x i64> <i64 100, i64 200>, i8 2)
  %q2.0 = extractelement <2 x i64> %q2, i64 0
  %q2.1 = extractelement <2 x i64> %q2, i64 1
  %ok2.0 = icmp eq i64 %q2.0, 100
  %ok2.1 = icmp eq i64 %q2.1, -4
  call void @check(i1 %ok2.0, ptr @name.cvtpd2qq128, i32 0)
  call void @check(i1 %ok2.1, ptr @name.cvtpd2qq128, i32 1)
  ; Four lanes under mask 0b0101 (the upper bits are ignored).
  %f4 = load <4 x float>, ptr @floats
  %u4 = call <4 x i64> @cvttps2uqq256(<4 x float> %f4, <4 x i64> <i64 -1, i64 -2, i64 -3, i64 -4>, i8 -11)
  %want4.c = fptoui <4 x float> %f4 to <4 x i64>
  %want4 = select <4 x i1> <i1 true, i1 false, i1 true, i1 false>, <4 x i64> %want4.c, <4 x i64> <i64 -1, i64 -2, i64 -3, i64 -4>
  %eq4 = icmp eq <4 x i64> %u4, %want4
  %ok4 = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %eq4)
  call void @check(i1 %ok4, ptr @name.cvttps2uqq256, i32 -1)
  %d8 = load <8 x double>, ptr @doubles
  %down = alloca <8 x i64>
  call void @cvtpd2qq512_down(ptr %down, ptr @doubles)
  %got.down = load <8 x i64>, ptr %down
  %fl = call <8 x double> @llvm.floor.v8f64(<8 x double> %d8)
  %want.down = fptosi <8 x double> %fl to <8 x i64>
  %eq.down = icmp eq <8 x i64> %got.down, %want.down
  %ok.down = call i1 @llvm.vector.reduce.and.v8i1(<8 x i1> %eq.down)
  call void @check(i1 %ok.down, ptr @name.down, i32 -1)
  ; Mask 0b10110010.
  %udq = alloca <8 x i32>
  call void @cvtpd2udq512(ptr %udq, ptr @positive, ptr @source32, i8 -78)
  %got.udq = load <8 x i32>, ptr %udq
  %p8 = load <8 x double>, ptr @positive
  %c.udq = fptoui <8 x double> %p8 to <8 x i32>
  %s32 = load <8 x i32>, ptr @source32
  %want.udq = select <8 x i1> <i1 false, i1 true, i1 false, i1 false, i1 true, i1 true, i1 false, i1 true>, <8 x i32> %c.udq, <8 x i32> %s32
  %eq.udq = icmp eq <8 x i32> %got.udq, %want.udq
  %ok.udq = call i1 @llvm.vector.reduce.and.v8i1(<8 x i1> %eq.udq)
  call void @check(i1 %ok.udq, ptr @name.udq, i32 -1)
  %pd = alloca <8 x double>
  call void @cvtps2pd512(ptr %pd, ptr @floats)
  %got.pd = load <8 x double>, ptr %pd
  %f8 = load <8 x float>, ptr @floats
  %want.pd = fpext <8 x float> %f8 to <8 x double>
  %eq.pd = fcmp oeq <8 x double> %got.pd, %want.pd
  %ok.pd = call i1 @llvm.vector.reduce.and.v8i1(<8 x i1> %eq.pd)
  call void @check(i1 %ok.pd, ptr @name.pd, i32 -1)
  ; Mask 0b0110: lanes 0 and 3 keep 9.0.
  %r4 = call <4 x float> @rcp14(<4 x float> %f4, <4 x float> splat (float 9.0), i8 6)
  br label %rcp

rcp:
  %i = phi i32 [ 0, %entry ], [ %i1, %rcp.next ]
  %x = extractelement <4 x float> %f4, i32 %i
  %got = extractelement <4 x float> %r4, i32 %i
  %bit = shl i32 1, %i
  %set = and i32 %bit, 6
  %active = icmp ne i32 %set, 0
  %xd = fpext float %x to double
  %inv = fdiv double 1.0, %xd
  %gd = fpext float %got to double
  %near = call i1 @close(double %gd, double %inv)
  %kept = fcmp oeq float %got, 9.0
  %ok.r = select i1 %active, i1 %near, i1 %kept
  call void @check(i1 %ok.r, ptr @name.rcp14, i32 %i)
  br label %rcp.next

rcp.next:
  %i1 = add i32 %i, 1
  %more = icmp ult i32 %i1, 4
  br i1 %more, label %rcp, label %rsqrt.start

rsqrt.start:
  %rs = alloca <8 x double>
  call void @rsqrt14_512(ptr %rs, ptr @positive)
  %got.rs = load <8 x double>, ptr %rs
  br label %rsqrt

rsqrt:
  %j = phi i32 [ 0, %rsqrt.start ], [ %j1, %rsqrt ]
  %y = extractelement <8 x double> %p8, i32 %j
  %root = call double @llvm.sqrt.f64(double %y)
  %want.rs = fdiv double 1.0, %root
  %g.rs = extractelement <8 x double> %got.rs, i32 %j
  %ok.rs = call i1 @close(double %g.rs, double %want.rs)
  call void @check(i1 %ok.rs, ptr @name.rsqrt14, i32 %j)
  %j1 = add i32 %j, 1
  %more.j = icmp ult i32 %j1, 8
  br i1 %more.j, label %rsqrt, label %done

done:
  ; Lanes 1 and 3 packed to the bottom, the pass-through above.
  %c = call <4 x i64> @compress256(<4 x i64> <i64 1, i64 2, i64 3, i64 4>, <4 x i64> splat (i64 9), i8 10)
  %eq.c = icmp eq <4 x i64> %c, <i64 2, i64 4, i64 9, i64 9>
  %ok.c = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %eq.c)
  call void @check(i1 %ok.c, ptr @name.compress, i32 -1)
  %n = load i32, ptr @failures
  ret i32 %n
}

declare <8 x double> @llvm.floor.v8f64(<8 x double>)
declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>)
declare i1 @llvm.vector.reduce.and.v8i1(<8 x i1>)

attributes #0 = { "target-cpu"="znver4" "min-legal-vector-width"="512" "target-features"="+avx,+avx2,+f16c,+avx512f,+avx512vl,+avx512bw,+avx512dq,+evex512" }
