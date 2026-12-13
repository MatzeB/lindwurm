; Runs lane_stores.ll (cg.lane_stores.t): each function stores lanes of a
; known vector into a buffer of 0xAA bytes, and every byte of the buffer is
; compared with what the stores should leave, the untouched ones included.
; The exit status is the number of failed checks.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@f32_lanes_name = private constant [10 x i8] c"f32_lanes\00"
@f32_upper_name = private constant [10 x i8] c"f32_upper\00"
@i32_lane_name = private constant [9 x i8] c"i32_lane\00"
@i16_lane_name = private constant [9 x i8] c"i16_lane\00"
@i8_lane_name = private constant [8 x i8] c"i8_lane\00"
@i64_upper_name = private constant [10 x i8] c"i64_upper\00"
@f32_shared_name = private constant [11 x i8] c"f32_shared\00"
@f32_sse2_name = private constant [9 x i8] c"f32_sse2\00"
@first_lanes_name = private constant [12 x i8] c"first_lanes\00"
@first_lanes_sse2_name = private constant [17 x i8] c"first_lanes_sse2\00"

; What each function should leave in the first 16 bytes of the buffer.
@f32_lanes_expect = private constant [4 x float] [float 1.0, float 3.0, float 4.0, float 2.0]
@f32_upper_expect = private constant [4 x i32] [i32 1086324736, i32 1088421888, i32 -1431655766, i32 -1431655766]
@i32_lane_expect = private constant [4 x i32] [i32 -559038737, i32 -1431655766, i32 -1431655766, i32 -1431655766]
@i16_lane_expect = private constant [8 x i16] [i16 -21555, i16 -21846, i16 -21846, i16 -21846, i16 -21846, i16 -21846, i16 -21846, i16 -21846]
@i8_lane_expect = private constant [16 x i8] [i8 -97, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86, i8 -86]
@i64_upper_expect = private constant [2 x i64] [i64 81985529216486895, i64 -6148914691236517206]
@f32_shared_expect = private constant [4 x i32] [i32 1077936128, i32 -1431655766, i32 -1431655766, i32 -1431655766]
@f32_sse2_expect = private constant [4 x i32] [i32 1073741824, i32 1082130432, i32 -1431655766, i32 -1431655766]
@first_lanes_expect = private constant [4 x i32] [i32 -1985229329, i32 19088743, i32 -559038737, i32 -1431655766]

declare void @first_lanes(<4 x i64>, <4 x i32>, ptr)
declare void @first_lanes_sse2(<2 x i64>, <4 x i32>, ptr)
declare void @f32_lanes(<4 x float>, ptr)
declare void @f32_upper(<8 x float>, ptr)
declare void @i32_lane(<4 x i32>, ptr)
declare void @i16_lane(<8 x i16>, ptr)
declare void @i8_lane(<16 x i8>, ptr)
declare void @i64_upper(<4 x i64>, ptr)
declare float @f32_shared(<4 x float>, ptr)
declare void @f32_sse2(<4 x float>, ptr)
declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @same(ptr %buffer, ptr %expect, ptr %name) {
  %c = call i32 @memcmp(ptr %buffer, ptr %expect, i64 16)
  %ok = icmp eq i32 %c, 0
  %f = call i32 @check(i1 %ok, ptr %name)
  ret i32 %f
}

define i32 @main() #0 {
  %b = alloca [16 x i8], align 16
  call void @llvm.memset.p0.i64(ptr %b, i8 -86, i64 16, i1 false)
  call void @f32_lanes(<4 x float> <float 1.0, float 2.0, float 3.0, float 4.0>, ptr %b)
  %f0 = call i32 @same(ptr %b, ptr @f32_lanes_expect, ptr @f32_lanes_name)

  call void @llvm.memset.p0.i64(ptr %b, i8 -86, i64 16, i1 false)
  call void @f32_upper(<8 x float> <float 1.0, float 2.0, float 3.0, float 4.0, float 5.0, float 6.0, float 7.0, float 8.0>, ptr %b)
  %f1 = call i32 @same(ptr %b, ptr @f32_upper_expect, ptr @f32_upper_name)

  call void @llvm.memset.p0.i64(ptr %b, i8 -86, i64 16, i1 false)
  call void @i32_lane(<4 x i32> <i32 1, i32 2, i32 3, i32 -559038737>, ptr %b)
  %f2 = call i32 @same(ptr %b, ptr @i32_lane_expect, ptr @i32_lane_name)

  call void @llvm.memset.p0.i64(ptr %b, i8 -86, i64 16, i1 false)
  call void @i16_lane(<8 x i16> <i16 0, i16 1, i16 2, i16 3, i16 4, i16 -21555, i16 6, i16 7>, ptr %b)
  %f3 = call i32 @same(ptr %b, ptr @i16_lane_expect, ptr @i16_lane_name)

  call void @llvm.memset.p0.i64(ptr %b, i8 -86, i64 16, i1 false)
  call void @i8_lane(<16 x i8> <i8 0, i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 8, i8 -97, i8 10, i8 11, i8 12, i8 13, i8 14, i8 15>, ptr %b)
  %f4 = call i32 @same(ptr %b, ptr @i8_lane_expect, ptr @i8_lane_name)

  call void @llvm.memset.p0.i64(ptr %b, i8 -86, i64 16, i1 false)
  call void @i64_upper(<4 x i64> <i64 1, i64 2, i64 3, i64 81985529216486895>, ptr %b)
  %f5 = call i32 @same(ptr %b, ptr @i64_upper_expect, ptr @i64_upper_name)

  call void @llvm.memset.p0.i64(ptr %b, i8 -86, i64 16, i1 false)
  %r = call float @f32_shared(<4 x float> <float 1.0, float 2.0, float 3.0, float 4.0>, ptr %b)
  %f6a = call i32 @same(ptr %b, ptr @f32_shared_expect, ptr @f32_shared_name)
  %rok = fcmp oeq float %r, 4.0
  %f6b = call i32 @check(i1 %rok, ptr @f32_shared_name)

  call void @llvm.memset.p0.i64(ptr %b, i8 -86, i64 16, i1 false)
  call void @f32_sse2(<4 x float> <float 1.0, float 2.0, float 3.0, float 4.0>, ptr %b)
  %f7 = call i32 @same(ptr %b, ptr @f32_sse2_expect, ptr @f32_sse2_name)

  call void @llvm.memset.p0.i64(ptr %b, i8 -86, i64 16, i1 false)
  call void @first_lanes(<4 x i64> <i64 1, i64 2, i64 81985529216486895, i64 4>, <4 x i32> <i32 -559038737, i32 5, i32 6, i32 7>, ptr %b)
  %f8 = call i32 @same(ptr %b, ptr @first_lanes_expect, ptr @first_lanes_name)

  call void @llvm.memset.p0.i64(ptr %b, i8 -86, i64 16, i1 false)
  call void @first_lanes_sse2(<2 x i64> <i64 81985529216486895, i64 4>, <4 x i32> <i32 -559038737, i32 5, i32 6, i32 7>, ptr %b)
  %f9 = call i32 @same(ptr %b, ptr @first_lanes_expect, ptr @first_lanes_sse2_name)

  %s1 = add i32 %f0, %f1
  %s2 = add i32 %s1, %f2
  %s3 = add i32 %s2, %f3
  %s4 = add i32 %s3, %f4
  %s5 = add i32 %s4, %f5
  %s6 = add i32 %s5, %f6a
  %s7 = add i32 %s6, %f6b
  %s8 = add i32 %s7, %f7
  %s9 = add i32 %s8, %f8
  %s10 = add i32 %s9, %f9
  ret i32 %s10
}

attributes #0 = { "target-cpu"="x86-64-v3" }
