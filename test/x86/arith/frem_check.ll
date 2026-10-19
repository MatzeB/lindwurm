; Runs the functions of frem.ll on the operands below and compares the
; results bit for bit with the exact remainders, which have the sign of the
; dividend (NaN results only as NaNs). The vector functions take two or
; four consecutive pairs at a time.
; A failed check puts its name, and the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@x64 = private constant [20 x double] [double 0x401E000000000000, double 0xC01E000000000000, double 0x401E000000000000, double 0x8000000000000000, double 0x0000000000000000, double 0x7E37E43C8800759C, double 0x4014000000000000, double 0xC014000000000000, double 0x3FB999999999999A, double 0x4018000000000000, double 0xC018000000000000, double 0x3FF0000000000000, double 0x7FF0000000000000, double 0x7FF8000000000000, double 0x4004000000000000, double 0x0000000000000001, double 0x7FEE42D130773B76, double 0x3FF0000000000000, double 0x3FF0000000000000, double 0x3FF0000000000000], align 16
@y64 = private constant [20 x double] [double 0x4000000000000000, double 0x4000000000000000, double 0xC000000000000000, double 0x3FF0000000000000, double 0xC008000000000000, double 0x4008000000000000, double 0x7FF0000000000000, double 0x7FF0000000000000, double 0x3F9EB851EB851EB8, double 0x4008000000000000, double 0x4008000000000000, double 0x0000000000000000, double 0x3FF0000000000000, double 0x3FF0000000000000, double 0x7FF8000000000000, double 0x00000000000007E8, double 0x3FF199999999999A, double 0x3FF0000000000000, double 0x3FF0000000000000, double 0x3FF0000000000000], align 16
@r64 = private constant [20 x double] [double 0x3FF8000000000000, double 0xBFF8000000000000, double 0x3FF8000000000000, double 0x8000000000000000, double 0x0000000000000000, double 0x0000000000000000, double 0x4014000000000000, double 0xC014000000000000, double 0x3F847AE147AE1480, double 0x0000000000000000, double 0x8000000000000000, double 0x7FF8000000000000, double 0x7FF8000000000000, double 0x7FF8000000000000, double 0x7FF8000000000000, double 0x0000000000000001, double 0x3FD9689A9034C798, double 0x0000000000000000, double 0x0000000000000000, double 0x0000000000000000], align 16
@x32 = private constant [20 x float] [float 0x401E000000000000, float 0xC01E000000000000, float 0x401E000000000000, float 0x8000000000000000, float 0x0000000000000000, float 0x46293E5940000000, float 0x4014000000000000, float 0xC014000000000000, float 0x3FB99999A0000000, float 0x4018000000000000, float 0xC018000000000000, float 0x3FF0000000000000, float 0x7FF0000000000000, float 0x7FF8000000000000, float 0x4004000000000000, float 0x36A0000000000000, float 0x47EFF933C0000000, float 0x3FF0000000000000, float 0x3FF0000000000000, float 0x3FF0000000000000], align 16
@y32 = private constant [20 x float] [float 0x4000000000000000, float 0x4000000000000000, float 0xC000000000000000, float 0x3FF0000000000000, float 0xC008000000000000, float 0x4008000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x3F9EB851E0000000, float 0x4008000000000000, float 0x4008000000000000, float 0x0000000000000000, float 0x3FF0000000000000, float 0x3FF0000000000000, float 0x7FF8000000000000, float 0x37A16C2000000000, float 0x3FF19999A0000000, float 0x3FF0000000000000, float 0x3FF0000000000000, float 0x3FF0000000000000], align 16
@r32 = private constant [20 x float] [float 0x3FF8000000000000, float 0xBFF8000000000000, float 0x3FF8000000000000, float 0x8000000000000000, float 0x0000000000000000, float 0x0000000000000000, float 0x4014000000000000, float 0xC014000000000000, float 0x3F847AE1C0000000, float 0x0000000000000000, float 0x8000000000000000, float 0x7FF8000000000000, float 0x7FF8000000000000, float 0x7FF8000000000000, float 0x7FF8000000000000, float 0x36A0000000000000, float 0x3FBB98CC00000000, float 0x0000000000000000, float 0x0000000000000000, float 0x0000000000000000], align 16
@out64 = global [2 x double] zeroinitializer, align 16
@out32 = global [4 x float] zeroinitializer, align 16
@name.f64 = private constant [9 x i8] c"frem_f64\00"
@name.f64_scaled = private constant [16 x i8] c"frem_f64_scaled\00"
@name.v2f64 = private constant [11 x i8] c"frem_v2f64\00"
@name.f32 = private constant [9 x i8] c"frem_f32\00"
@name.v4f32 = private constant [11 x i8] c"frem_v4f32\00"

declare i32 @puts(ptr)
declare double @frem_f64(double, double)
declare float @frem_f32(float, float)
declare double @frem_f64_scaled(double, double)
declare void @frem_v2f64(ptr, <2 x double>, <2 x double>)
declare void @frem_v4f32(ptr, <4 x float>, <4 x float>)

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 @puts(ptr %name)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

; Whether `actual` is `expected`, bit for bit, or both are NaNs.
define i1 @same64(double %actual, double %expected) {
  %a = bitcast double %actual to i64
  %e = bitcast double %expected to i64
  %bits = icmp eq i64 %a, %e
  %a.nan = fcmp uno double %actual, 0.0
  %e.nan = fcmp uno double %expected, 0.0
  %nans = and i1 %a.nan, %e.nan
  %same = or i1 %bits, %nans
  ret i1 %same
}

define i1 @same32(float %actual, float %expected) {
  %a = bitcast float %actual to i32
  %e = bitcast float %expected to i32
  %bits = icmp eq i32 %a, %e
  %a.nan = fcmp uno float %actual, 0.0
  %e.nan = fcmp uno float %expected, 0.0
  %nans = and i1 %a.nan, %e.nan
  %same = or i1 %bits, %nans
  ret i1 %same
}

define i32 @main() {
entry:
  br label %scalar
scalar:
  %i = phi i64 [ 0, %entry ], [ %i.next, %scalar ]
  %failures = phi i32 [ 0, %entry ], [ %failures.f32, %scalar ]
  %x64.address = getelementptr inbounds [20 x double], ptr @x64, i64 0, i64 %i
  %x64 = load double, ptr %x64.address
  %y64.address = getelementptr inbounds [20 x double], ptr @y64, i64 0, i64 %i
  %y64 = load double, ptr %y64.address
  %r64.address = getelementptr inbounds [20 x double], ptr @r64, i64 0, i64 %i
  %r64 = load double, ptr %r64.address
  %f64 = call double @frem_f64(double %x64, double %y64)
  %ok.f64 = call i1 @same64(double %f64, double %r64)
  %failures.f64 = call i32 @check(ptr @name.f64, i1 %ok.f64, i32 %failures)
  %scaled = call double @frem_f64_scaled(double %x64, double %y64)
  %r64.scaled = fmul double %r64, 2.0
  %ok.scaled = call i1 @same64(double %scaled, double %r64.scaled)
  %failures.scaled = call i32 @check(ptr @name.f64_scaled, i1 %ok.scaled, i32 %failures.f64)
  %x32.address = getelementptr inbounds [20 x float], ptr @x32, i64 0, i64 %i
  %x32 = load float, ptr %x32.address
  %y32.address = getelementptr inbounds [20 x float], ptr @y32, i64 0, i64 %i
  %y32 = load float, ptr %y32.address
  %r32.address = getelementptr inbounds [20 x float], ptr @r32, i64 0, i64 %i
  %r32 = load float, ptr %r32.address
  %f32 = call float @frem_f32(float %x32, float %y32)
  %ok.f32 = call i1 @same32(float %f32, float %r32)
  %failures.f32 = call i32 @check(ptr @name.f32, i1 %ok.f32, i32 %failures.scaled)
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, 20
  br i1 %i.done, label %v2f64, label %scalar
v2f64:
  %j = phi i64 [ 0, %scalar ], [ %j.next, %v2f64.lanes ]
  %failures.v2 = phi i32 [ %failures.f32, %scalar ], [ %failures.v2.1, %v2f64.lanes ]
  %xv64.address = getelementptr inbounds [20 x double], ptr @x64, i64 0, i64 %j
  %xv64 = load <2 x double>, ptr %xv64.address, align 16
  %yv64.address = getelementptr inbounds [20 x double], ptr @y64, i64 0, i64 %j
  %yv64 = load <2 x double>, ptr %yv64.address, align 16
  call void @frem_v2f64(ptr @out64, <2 x double> %xv64, <2 x double> %yv64)
  br label %v2f64.lanes
v2f64.lanes:
  %r.v2.0.address = getelementptr inbounds [20 x double], ptr @r64, i64 0, i64 %j
  %r.v2.0 = load double, ptr %r.v2.0.address
  %a.v2.0 = load double, ptr @out64
  %ok.v2.0 = call i1 @same64(double %a.v2.0, double %r.v2.0)
  %failures.v2.0 = call i32 @check(ptr @name.v2f64, i1 %ok.v2.0, i32 %failures.v2)
  %j1 = add i64 %j, 1
  %r.v2.1.address = getelementptr inbounds [20 x double], ptr @r64, i64 0, i64 %j1
  %r.v2.1 = load double, ptr %r.v2.1.address
  %a.v2.1.address = getelementptr inbounds [2 x double], ptr @out64, i64 0, i64 1
  %a.v2.1 = load double, ptr %a.v2.1.address
  %ok.v2.1 = call i1 @same64(double %a.v2.1, double %r.v2.1)
  %failures.v2.1 = call i32 @check(ptr @name.v2f64, i1 %ok.v2.1, i32 %failures.v2.0)
  %j.next = add i64 %j, 2
  %j.done = icmp eq i64 %j.next, 20
  br i1 %j.done, label %v4f32, label %v2f64
v4f32:
  %k = phi i64 [ 0, %v2f64.lanes ], [ %k.next, %v4f32.end ]
  %failures.v4 = phi i32 [ %failures.v2.1, %v2f64.lanes ], [ %failures.lane, %v4f32.end ]
  %xv32.address = getelementptr inbounds [20 x float], ptr @x32, i64 0, i64 %k
  %xv32 = load <4 x float>, ptr %xv32.address, align 16
  %yv32.address = getelementptr inbounds [20 x float], ptr @y32, i64 0, i64 %k
  %yv32 = load <4 x float>, ptr %yv32.address, align 16
  call void @frem_v4f32(ptr @out32, <4 x float> %xv32, <4 x float> %yv32)
  br label %v4f32.lane
v4f32.lane:
  %lane = phi i64 [ 0, %v4f32 ], [ %lane.next, %v4f32.lane ]
  %failures.lanes = phi i32 [ %failures.v4, %v4f32 ], [ %failures.lane, %v4f32.lane ]
  %index = add i64 %k, %lane
  %r.v4.address = getelementptr inbounds [20 x float], ptr @r32, i64 0, i64 %index
  %r.v4 = load float, ptr %r.v4.address
  %a.v4.address = getelementptr inbounds [4 x float], ptr @out32, i64 0, i64 %lane
  %a.v4 = load float, ptr %a.v4.address
  %ok.v4 = call i1 @same32(float %a.v4, float %r.v4)
  %failures.lane = call i32 @check(ptr @name.v4f32, i1 %ok.v4, i32 %failures.lanes)
  %lane.next = add i64 %lane, 1
  %lane.done = icmp eq i64 %lane.next, 4
  %k.next = add i64 %k, 4
  %k.done = icmp eq i64 %k.next, 20
  br i1 %lane.done, label %v4f32.end, label %v4f32.lane
v4f32.end:
  br i1 %k.done, label %exit, label %v4f32
exit:
  ret i32 %failures.lane
}
