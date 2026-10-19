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
declare void @bytes_in_lane(ptr, ptr)
declare void @words_in_lane(ptr, ptr)
declare void @bytes_of_two(ptr, ptr)
declare void @bytes_reversed(ptr, ptr)
declare void @splat_loaded(ptr, ptr)
declare void @splat_dword(ptr, ptr)
declare void @splat_qword(ptr, ptr)
declare void @splat_byte(ptr, ptr)
declare void @interleave_three(ptr, ptr)
declare void @splat_loaded_lane(ptr, ptr)
declare void @splat_word(ptr, ptr)
declare void @qword_lane(ptr, ptr, i64)
declare void @loaded_dword_lane(ptr, ptr, ptr)

@format = private constant [11 x i8] c"failed %d\0A\00"
@out = internal global [12 x double] zeroinitializer, align 32

; s116 on 13 doubles: a[j] = a[j + 1] * a[j] for j below 12.
@carried = internal global [13 x double] [double 1.0, double 2.0, double 3.0, double 4.0, double 5.0, double 6.0, double 7.0, double 8.0, double 9.0, double 10.0, double 11.0, double 12.0, double 13.0], align 32
@carried.expected = private constant [13 x double] [double 2.0, double 6.0, double 12.0, double 20.0, double 30.0, double 42.0, double 56.0, double 72.0, double 90.0, double 110.0, double 132.0, double 156.0, double 13.0]

@floats = private constant [8 x float] [float 1.0, float 2.0, float 3.0, float 4.0, float 5.0, float 6.0, float 7.0, float 8.0], align 32
@floats.expected = private constant [8 x float] [float 9.5, float 2.0, float 3.0, float 4.0, float 5.0, float 6.0, float 7.0, float 8.0]

@doubles = private constant [4 x double] [double 1.0, double 2.0, double 3.0, double 4.0], align 32
@scalar = private constant double 7.25
@loaded.expected = private constant [4 x double] [double 7.25, double 2.0, double 3.0, double 4.0]
@two.expected = private constant [4 x double] [double 5.0, double 2.0, double 3.0, double 6.0]

@bytes = private constant [64 x i8] [i8 0, i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 8, i8 9, i8 10, i8 11, i8 12, i8 13, i8 14, i8 15, i8 16, i8 17, i8 18, i8 19, i8 20, i8 21, i8 22, i8 23, i8 24, i8 25, i8 26, i8 27, i8 28, i8 29, i8 30, i8 31, i8 32, i8 33, i8 34, i8 35, i8 36, i8 37, i8 38, i8 39, i8 40, i8 41, i8 42, i8 43, i8 44, i8 45, i8 46, i8 47, i8 48, i8 49, i8 50, i8 51, i8 52, i8 53, i8 54, i8 55, i8 56, i8 57, i8 58, i8 59, i8 60, i8 61, i8 62, i8 63], align 32
@bytes_in_lane.expected = private constant [32 x i8] [i8 15, i8 14, i8 13, i8 12, i8 11, i8 10, i8 9, i8 8, i8 7, i8 6, i8 5, i8 4, i8 3, i8 2, i8 1, i8 0, i8 31, i8 30, i8 29, i8 28, i8 27, i8 26, i8 25, i8 24, i8 23, i8 22, i8 21, i8 20, i8 19, i8 18, i8 17, i8 16]
@words_in_lane.expected = private constant [32 x i8] [i8 2, i8 3, i8 0, i8 1, i8 6, i8 7, i8 4, i8 5, i8 10, i8 11, i8 8, i8 9, i8 14, i8 15, i8 12, i8 13, i8 18, i8 19, i8 16, i8 17, i8 22, i8 23, i8 20, i8 21, i8 26, i8 27, i8 24, i8 25, i8 30, i8 31, i8 28, i8 29]
@bytes_of_two.expected = private constant [32 x i8] [i8 0, i8 2, i8 4, i8 6, i8 8, i8 10, i8 12, i8 14, i8 32, i8 34, i8 36, i8 38, i8 40, i8 42, i8 44, i8 46, i8 16, i8 18, i8 20, i8 22, i8 24, i8 26, i8 28, i8 30, i8 48, i8 50, i8 52, i8 54, i8 56, i8 58, i8 60, i8 62]
@bytes_reversed.expected = private constant [32 x i8] [i8 31, i8 30, i8 29, i8 28, i8 27, i8 26, i8 25, i8 24, i8 23, i8 22, i8 21, i8 20, i8 19, i8 18, i8 17, i8 16, i8 15, i8 14, i8 13, i8 12, i8 11, i8 10, i8 9, i8 8, i8 7, i8 6, i8 5, i8 4, i8 3, i8 2, i8 1, i8 0]

@splat_loaded.expected = private constant [8 x float] [float 1.0, float 1.0, float 1.0, float 1.0, float 1.0, float 1.0, float 1.0, float 1.0]
@dwords = private constant [4 x i32] [i32 5, i32 6, i32 7, i32 8], align 16
@splat_dword.expected = private constant [8 x i32] [i32 14, i32 14, i32 14, i32 14, i32 14, i32 14, i32 14, i32 14]
@pair = private constant [2 x double] [double 3.0, double 5.0], align 16
@splat_qword.expected = private constant [4 x double] [double 25.0, double 25.0, double 25.0, double 25.0]
@sevens = private constant [16 x i8] [i8 7, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1], align 16
@splat_byte.expected = private constant [32 x i8] [i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14, i8 14]

@floats24 = private constant [24 x float] [float 0.0, float 1.0, float 2.0, float 3.0, float 4.0, float 5.0, float 6.0, float 7.0, float 8.0, float 9.0, float 10.0, float 11.0, float 12.0, float 13.0, float 14.0, float 15.0, float 16.0, float 17.0, float 18.0, float 19.0, float 20.0, float 21.0, float 22.0, float 23.0], align 32
@interleave_three.expected = private constant [24 x float] [float 0.0, float 16.0, float 32.0, float 2.0, float 18.0, float 34.0, float 4.0, float 20.0, float 36.0, float 6.0, float 22.0, float 38.0, float 8.0, float 24.0, float 40.0, float 10.0, float 26.0, float 42.0, float 12.0, float 28.0, float 44.0, float 14.0, float 30.0, float 46.0]

@splat_loaded_lane.expected = private constant [8 x i32] [i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8]
@words = private constant [8 x i16] [i16 1, i16 2, i16 3, i16 4, i16 5, i16 300, i16 7, i16 8], align 16
@splat_word.expected = private constant [16 x i16] [i16 600, i16 600, i16 600, i16 600, i16 600, i16 600, i16 600, i16 600, i16 600, i16 600, i16 600, i16 600, i16 600, i16 600, i16 600, i16 600]
@qwords = private constant [4 x i64] [i64 1, i64 -2, i64 4294967296, i64 5], align 32
@qword_lane.expected = private constant [4 x i64] [i64 -4294967290, i64 -6, i64 12884901888, i64 15]
@dwords8 = private constant [8 x i32] [i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8], align 32
@dword = private constant i32 -100
@loaded_dword_lane.expected = private constant [8 x i32] [i32 -99, i32 6, i32 9, i32 12, i32 15, i32 18, i32 21, i32 24]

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
  call void @bytes_in_lane(ptr @out, ptr @bytes)
  %r4 = call i32 @check(i32 4, ptr @out, ptr @bytes_in_lane.expected, i64 32)
  call void @words_in_lane(ptr @out, ptr @bytes)
  %r5 = call i32 @check(i32 5, ptr @out, ptr @words_in_lane.expected, i64 32)
  call void @bytes_of_two(ptr @out, ptr @bytes)
  %r6 = call i32 @check(i32 6, ptr @out, ptr @bytes_of_two.expected, i64 32)
  call void @bytes_reversed(ptr @out, ptr @bytes)
  %r7 = call i32 @check(i32 7, ptr @out, ptr @bytes_reversed.expected, i64 32)
  %s4 = add i32 %s3, %r4
  %s5 = add i32 %s4, %r5
  %s6 = add i32 %s5, %r6
  %s7 = add i32 %s6, %r7
  call void @splat_loaded(ptr @out, ptr @floats)
  %r8 = call i32 @check(i32 8, ptr @out, ptr @splat_loaded.expected, i64 32)
  call void @splat_dword(ptr @out, ptr @dwords)
  %r9 = call i32 @check(i32 9, ptr @out, ptr @splat_dword.expected, i64 32)
  call void @splat_qword(ptr @out, ptr @pair)
  %r10 = call i32 @check(i32 10, ptr @out, ptr @splat_qword.expected, i64 32)
  call void @splat_byte(ptr @out, ptr @sevens)
  %r11 = call i32 @check(i32 11, ptr @out, ptr @splat_byte.expected, i64 32)
  %s8 = add i32 %s7, %r8
  %s9 = add i32 %s8, %r9
  %s10 = add i32 %s9, %r10
  %s11 = add i32 %s10, %r11
  call void @interleave_three(ptr @out, ptr @floats24)
  %r12 = call i32 @check(i32 12, ptr @out, ptr @interleave_three.expected, i64 96)
  %s12 = add i32 %s11, %r12
  call void @splat_loaded_lane(ptr @out, ptr @dwords)
  %r13 = call i32 @check(i32 13, ptr @out, ptr @splat_loaded_lane.expected, i64 32)
  %s13 = add i32 %s12, %r13
  call void @splat_word(ptr @out, ptr @words)
  %r14 = call i32 @check(i32 14, ptr @out, ptr @splat_word.expected, i64 32)
  %s14 = add i32 %s13, %r14
  call void @qword_lane(ptr @out, ptr @qwords, i64 -4294967291)
  %r15 = call i32 @check(i32 15, ptr @out, ptr @qword_lane.expected, i64 32)
  %s15 = add i32 %s14, %r15
  call void @loaded_dword_lane(ptr @out, ptr @dwords8, ptr @dword)
  %r16 = call i32 @check(i32 16, ptr @out, ptr @loaded_dword_lane.expected, i64 32)
  %s16 = add i32 %s15, %r16
  ret i32 %s16
}
