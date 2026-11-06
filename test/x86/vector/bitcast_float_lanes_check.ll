target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Runtime oracle for bitcast_float_lanes.ll: the lanes a shift and a
; truncation take from a vector cast to an integer are the right ones, bit
; for bit.
@doubles = constant [12 x double] [double 0.5, double 1.5, double 2.5, double 3.5, double 4.5, double -5.25, double 6.125, double 7.5, double 8.5, double 9.5, double 10.5, double 11.5]
@floats = constant [3 x float] [float 1.5, float -2.25, float 3.0]
@ints = constant [3 x i32] [i32 286331153, i32 572662306, i32 858993459]
@out = global [2 x double] zeroinitializer
@name_lane5 = private constant [12 x i8] c"lanes_5_6 5\00"
@name_lane6 = private constant [12 x i8] c"lanes_5_6 6\00"
@name_float = private constant [12 x i8] c"float_lanes\00"
@name_int = private constant [10 x i8] c"int_lanes\00"

declare i32 @puts(ptr)
declare void @lanes_5_6(ptr, ptr)
declare i64 @float_lanes(ptr)
declare i64 @int_lanes(ptr)

define i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
entry:
  call void @lanes_5_6(ptr @doubles, ptr @out)
  %a = load double, ptr @out
  %b = load double, ptr getelementptr (i8, ptr @out, i64 8)
  %oka = fcmp oeq double %a, -5.25
  %okb = fcmp oeq double %b, 6.125
  %ca = call i32 @check(i1 %oka, ptr @name_lane5)
  %cb = call i32 @check(i1 %okb, ptr @name_lane6)
  ; -2.25f is 0xc0100000, 3.0f 0x40400000.
  %f = call i64 @float_lanes(ptr @floats)
  %okf = icmp eq i64 %f, 4629700420159143936
  %cf = call i32 @check(i1 %okf, ptr @name_float)
  ; 0x33333333_22222222
  %i = call i64 @int_lanes(ptr @ints)
  %oki = icmp eq i64 %i, 3689348814455579170
  %ci = call i32 @check(i1 %oki, ptr @name_int)
  %s1 = add i32 %ca, %cb
  %s2 = add i32 %s1, %cf
  %s3 = add i32 %s2, %ci
  ret i32 %s3
}
