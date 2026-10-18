; Runs the functions of ymm_lanes.ll (cg.ymm_lanes.t) on fixed inputs and
; compares each result with the one written out here. A failed check
; prints its number; the exit status counts the failures.
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @memcmp(ptr, ptr, i64)
declare i32 @printf(ptr, ...)

declare void @carried_lane(ptr, i64)
declare void @float_lane(ptr, ptr, float)
declare void @loaded_lane(ptr, ptr, ptr)
declare void @two_lanes(ptr, ptr, double, double)

@format = private constant [11 x i8] c"failed %d\0A\00"
@out = internal global [8 x double] zeroinitializer, align 32

; s116 on 13 doubles: a[j] = a[j + 1] * a[j] for j below 12.
@carried = internal global [13 x double] [double 1.0, double 2.0, double 3.0, double 4.0, double 5.0, double 6.0, double 7.0, double 8.0, double 9.0, double 10.0, double 11.0, double 12.0, double 13.0], align 32
@carried.expected = private constant [13 x double] [double 2.0, double 6.0, double 12.0, double 20.0, double 30.0, double 42.0, double 56.0, double 72.0, double 90.0, double 110.0, double 132.0, double 156.0, double 13.0]

@floats = private constant [8 x float] [float 1.0, float 2.0, float 3.0, float 4.0, float 5.0, float 6.0, float 7.0, float 8.0], align 32
@floats.expected = private constant [8 x float] [float 9.5, float 2.0, float 3.0, float 4.0, float 5.0, float 6.0, float 7.0, float 8.0]

@doubles = private constant [4 x double] [double 1.0, double 2.0, double 3.0, double 4.0], align 32
@scalar = private constant double 7.25
@loaded.expected = private constant [4 x double] [double 7.25, double 2.0, double 3.0, double 4.0]
@two.expected = private constant [4 x double] [double 5.0, double 2.0, double 3.0, double 6.0]

define internal i32 @check(i32 %number, ptr %actual, ptr %expected, i64 %size) {
  %c = call i32 @memcmp(ptr %actual, ptr %expected, i64 %size)
  %bad = icmp ne i32 %c, 0
  br i1 %bad, label %fail, label %pass
fail:
  call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  call void @carried_lane(ptr @carried, i64 12)
  %r0 = call i32 @check(i32 0, ptr @carried, ptr @carried.expected, i64 104)
  call void @float_lane(ptr @out, ptr @floats, float 9.5)
  %r1 = call i32 @check(i32 1, ptr @out, ptr @floats.expected, i64 32)
  call void @loaded_lane(ptr @out, ptr @doubles, ptr @scalar)
  %r2 = call i32 @check(i32 2, ptr @out, ptr @loaded.expected, i64 32)
  call void @two_lanes(ptr @out, ptr @doubles, double 5.0, double 6.0)
  %r3 = call i32 @check(i32 3, ptr @out, ptr @two.expected, i64 32)
  %s1 = add i32 %r0, %r1
  %s2 = add i32 %s1, %r2
  %s3 = add i32 %s2, %r3
  ret i32 %s3
}
