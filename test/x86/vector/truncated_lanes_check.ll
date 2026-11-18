; Runs the functions of truncated_lanes.ll on a few vectors and compares
; each result with the same lanes computed by scalar shifts: a failed check
; prints its function's name, and the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@inputs = internal global [3 x <4 x i32>] [<4 x i32> <i32 u0x03020100, i32 u0x07060504, i32 u0x0b0a0908, i32 u0x0f0e0d0c>, <4 x i32> <i32 u0xf1e2d3c4, i32 u0x8091a2b3, i32 u0x7f6e5d4c, i32 u0xfedcba98>, <4 x i32> <i32 -1, i32 u0x80000000, i32 u0x00ff00ff, i32 u0x12345678>]
@failures = internal global i32 0

@name_top_bytes = private constant [10 x i8] c"top_bytes\00"
@name_lane_shifts = private constant [12 x i8] c"lane_shifts\00"
@name_words = private constant [6 x i8] c"words\00"
@name_odd_shift = private constant [10 x i8] c"odd_shift\00"
@name_trunc_nuw = private constant [10 x i8] c"trunc_nuw\00"
@name_trunc_nuw_words = private constant [16 x i8] c"trunc_nuw_words\00"
@name_top_bytes_v2 = private constant [13 x i8] c"top_bytes_v2\00"
@name_lane_shifts_v2 = private constant [15 x i8] c"lane_shifts_v2\00"
@name_words_v2 = private constant [9 x i8] c"words_v2\00"
@name_odd_shift_v2 = private constant [13 x i8] c"odd_shift_v2\00"
@name_trunc_nuw_v2 = private constant [13 x i8] c"trunc_nuw_v2\00"
@name_trunc_nuw_words_v2 = private constant [19 x i8] c"trunc_nuw_words_v2\00"

declare i64 @top_bytes(<4 x i32>)
declare i64 @lane_shifts(<4 x i32>)
declare i64 @words(<2 x i64>)
declare i64 @odd_shift(<4 x i32>)
declare <4 x i8> @trunc_nuw(<4 x i32>)
declare <4 x i16> @trunc_nuw_words(<4 x i32>)
declare i64 @top_bytes_v2(<4 x i32>)
declare i64 @lane_shifts_v2(<4 x i32>)
declare i64 @words_v2(<2 x i64>)
declare i64 @odd_shift_v2(<4 x i32>)
declare <4 x i8> @trunc_nuw_v2(<4 x i32>)
declare <4 x i16> @trunc_nuw_words_v2(<4 x i32>)
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  %puts = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

; Byte k: lane k of `v` shifted right by `sk`, its low byte.
define internal i64 @expect_bytes(<4 x i32> %v, i32 %s0, i32 %s1, i32 %s2, i32 %s3) {
entry:
  %e0 = extractelement <4 x i32> %v, i64 0
  %h0 = lshr i32 %e0, %s0
  %b0 = and i32 %h0, 255
  %z0 = zext i32 %b0 to i64
  %p0 = shl i64 %z0, 0
  %e1 = extractelement <4 x i32> %v, i64 1
  %h1 = lshr i32 %e1, %s1
  %b1 = and i32 %h1, 255
  %z1 = zext i32 %b1 to i64
  %p1 = shl i64 %z1, 8
  %e2 = extractelement <4 x i32> %v, i64 2
  %h2 = lshr i32 %e2, %s2
  %b2 = and i32 %h2, 255
  %z2 = zext i32 %b2 to i64
  %p2 = shl i64 %z2, 16
  %e3 = extractelement <4 x i32> %v, i64 3
  %h3 = lshr i32 %e3, %s3
  %b3 = and i32 %h3, 255
  %z3 = zext i32 %b3 to i64
  %p3 = shl i64 %z3, 24
  %p01 = or i64 %p0, %p1
  %p012 = or i64 %p01, %p2
  %r = or i64 %p012, %p3
  ret i64 %r
}

; Word k: the top word of lane k.
define internal i64 @expect_top_words(<4 x i32> %v) {
entry:
  %e0 = extractelement <4 x i32> %v, i64 0
  %h0 = lshr i32 %e0, 16
  %z0 = zext i32 %h0 to i64
  %p0 = shl i64 %z0, 0
  %e1 = extractelement <4 x i32> %v, i64 1
  %h1 = lshr i32 %e1, 16
  %z1 = zext i32 %h1 to i64
  %p1 = shl i64 %z1, 16
  %e2 = extractelement <4 x i32> %v, i64 2
  %h2 = lshr i32 %e2, 16
  %z2 = zext i32 %h2 to i64
  %p2 = shl i64 %z2, 32
  %e3 = extractelement <4 x i32> %v, i64 3
  %h3 = lshr i32 %e3, 16
  %z3 = zext i32 %h3 to i64
  %p3 = shl i64 %z3, 48
  %p01 = or i64 %p0, %p1
  %p012 = or i64 %p01, %p2
  %r = or i64 %p012, %p3
  ret i64 %r
}

; `words`: word 1 of qword 0, then word 3 of qword 1.
define internal i64 @expect_words(<2 x i64> %q) {
entry:
  %e0 = extractelement <2 x i64> %q, i64 0
  %e1 = extractelement <2 x i64> %q, i64 1
  %h0 = lshr i64 %e0, 16
  %w0 = and i64 %h0, 65535
  %h1 = lshr i64 %e1, 48
  %p1 = shl i64 %h1, 16
  %r = or i64 %w0, %p1
  ret i64 %r
}

define internal void @check_vector(<4 x i32> %v) {
entry:
  %q = bitcast <4 x i32> %v to <2 x i64>
  %top = call i64 @expect_bytes(<4 x i32> %v, i32 24, i32 24, i32 24, i32 24)
  %got0 = call i64 @top_bytes(<4 x i32> %v)
  %ok0 = icmp eq i64 %got0, %top
  call void @check(i1 %ok0, ptr @name_top_bytes)
  %want1 = call i64 @expect_bytes(<4 x i32> %v, i32 24, i32 0, i32 8, i32 16)
  %got1 = call i64 @lane_shifts(<4 x i32> %v)
  %ok1 = icmp eq i64 %got1, %want1
  call void @check(i1 %ok1, ptr @name_lane_shifts)
  %want2 = call i64 @expect_words(<2 x i64> %q)
  %got2 = call i64 @words(<2 x i64> %q)
  %ok2 = icmp eq i64 %got2, %want2
  call void @check(i1 %ok2, ptr @name_words)
  %want3 = call i64 @expect_bytes(<4 x i32> %v, i32 12, i32 12, i32 12, i32 12)
  %got3 = call i64 @odd_shift(<4 x i32> %v)
  %ok3 = icmp eq i64 %got3, %want3
  call void @check(i1 %ok3, ptr @name_odd_shift)
  %bytes4 = call <4 x i8> @trunc_nuw(<4 x i32> %v)
  %word4 = bitcast <4 x i8> %bytes4 to i32
  %got4 = zext i32 %word4 to i64
  %ok4 = icmp eq i64 %got4, %top
  call void @check(i1 %ok4, ptr @name_trunc_nuw)
  %want5 = call i64 @expect_top_words(<4 x i32> %v)
  %words5 = call <4 x i16> @trunc_nuw_words(<4 x i32> %v)
  %got5 = bitcast <4 x i16> %words5 to i64
  %ok5 = icmp eq i64 %got5, %want5
  call void @check(i1 %ok5, ptr @name_trunc_nuw_words)
  ret void
}

define internal void @check_vector_v2(<4 x i32> %v) #0 {
entry:
  %q = bitcast <4 x i32> %v to <2 x i64>
  %top = call i64 @expect_bytes(<4 x i32> %v, i32 24, i32 24, i32 24, i32 24)
  %got0 = call i64 @top_bytes_v2(<4 x i32> %v)
  %ok0 = icmp eq i64 %got0, %top
  call void @check(i1 %ok0, ptr @name_top_bytes_v2)
  %want1 = call i64 @expect_bytes(<4 x i32> %v, i32 24, i32 0, i32 8, i32 16)
  %got1 = call i64 @lane_shifts_v2(<4 x i32> %v)
  %ok1 = icmp eq i64 %got1, %want1
  call void @check(i1 %ok1, ptr @name_lane_shifts_v2)
  %want2 = call i64 @expect_words(<2 x i64> %q)
  %got2 = call i64 @words_v2(<2 x i64> %q)
  %ok2 = icmp eq i64 %got2, %want2
  call void @check(i1 %ok2, ptr @name_words_v2)
  %want3 = call i64 @expect_bytes(<4 x i32> %v, i32 12, i32 12, i32 12, i32 12)
  %got3 = call i64 @odd_shift_v2(<4 x i32> %v)
  %ok3 = icmp eq i64 %got3, %want3
  call void @check(i1 %ok3, ptr @name_odd_shift_v2)
  %bytes4 = call <4 x i8> @trunc_nuw_v2(<4 x i32> %v)
  %word4 = bitcast <4 x i8> %bytes4 to i32
  %got4 = zext i32 %word4 to i64
  %ok4 = icmp eq i64 %got4, %top
  call void @check(i1 %ok4, ptr @name_trunc_nuw_v2)
  %want5 = call i64 @expect_top_words(<4 x i32> %v)
  %words5 = call <4 x i16> @trunc_nuw_words_v2(<4 x i32> %v)
  %got5 = bitcast <4 x i16> %words5 to i64
  %ok5 = icmp eq i64 %got5, %want5
  call void @check(i1 %ok5, ptr @name_trunc_nuw_words_v2)
  ret void
}

define i32 @main() {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %at = getelementptr [3 x <4 x i32>], ptr @inputs, i64 0, i64 %i
  %v = load <4 x i32>, ptr %at
  call void @check_vector(<4 x i32> %v)
  call void @check_vector_v2(<4 x i32> %v)
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 3
  br i1 %more, label %loop, label %done

done:
  %failures = load i32, ptr @failures
  ret i32 %failures
}

attributes #0 = { "target-cpu"="x86-64-v2" }
