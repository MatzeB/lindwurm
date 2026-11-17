; Runs the functions of byte_shuffles.ll (cg.byte_shuffles.t) on a fixed
; input and compares each result with the one written out here, computed
; from LLVM's lane semantics. A failed check prints its number; the exit
; status counts the failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @memcmp(ptr, ptr, i64)
declare i32 @printf(ptr, ...)

declare void @aes_index(ptr, ptr)
declare void @top_byte_rotated(ptr, ptr)
declare void @low_byte_rotated(ptr, ptr)
declare void @second_byte(ptr, ptr)
declare void @shifted_up(ptr, ptr)
declare void @rotated_first(ptr, ptr)
declare void @word_high_reversed(ptr, ptr)
declare void @qword_mixed(ptr, ptr)
declare void @zero_lanes(ptr, ptr)
declare void @byte_mask_mixed(ptr, ptr)
declare void @one_shift(ptr, ptr)
declare void @nibble(ptr, ptr)
declare void @aes_index_sse2(ptr, ptr)

@format = private constant [11 x i8] c"failed %d\0A\00"
@out = internal global [16 x i8] zeroinitializer, align 16
@input = private constant [16 x i8] [i8 -96, i8 -95, i8 -94, i8 -93, i8 -92, i8 -91, i8 -90, i8 -89, i8 -88, i8 -87, i8 -86, i8 -85, i8 -84, i8 -83, i8 -82, i8 -81], align 16
@aes_index.expected = private constant [16 x i8] [i8 -86, i8 0, i8 0, i8 0, i8 -82, i8 0, i8 0, i8 0, i8 -94, i8 0, i8 0, i8 0, i8 -90, i8 0, i8 0, i8 0]
@top_byte_rotated.expected = private constant [16 x i8] [i8 -81, i8 0, i8 0, i8 0, i8 -93, i8 0, i8 0, i8 0, i8 -89, i8 0, i8 0, i8 0, i8 -85, i8 0, i8 0, i8 0]
@low_byte_rotated.expected = private constant [16 x i8] [i8 -92, i8 0, i8 0, i8 0, i8 -88, i8 0, i8 0, i8 0, i8 -84, i8 0, i8 0, i8 0, i8 -96, i8 0, i8 0, i8 0]
@second_byte.expected = private constant [16 x i8] [i8 -95, i8 0, i8 0, i8 0, i8 -91, i8 0, i8 0, i8 0, i8 -87, i8 0, i8 0, i8 0, i8 -83, i8 0, i8 0, i8 0]
@shifted_up.expected = private constant [16 x i8] [i8 0, i8 -92, i8 -91, i8 -90, i8 0, i8 -96, i8 -95, i8 -94, i8 0, i8 -84, i8 -83, i8 -82, i8 0, i8 -88, i8 -87, i8 -86]
@rotated_first.expected = private constant [16 x i8] [i8 -90, i8 0, i8 0, i8 0, i8 -86, i8 0, i8 0, i8 0, i8 -82, i8 0, i8 0, i8 0, i8 -94, i8 0, i8 0, i8 0]
@word_high_reversed.expected = private constant [16 x i8] [i8 -81, i8 0, i8 -83, i8 0, i8 -85, i8 0, i8 -87, i8 0, i8 -89, i8 0, i8 -91, i8 0, i8 -93, i8 0, i8 -95, i8 0]
@qword_mixed.expected = private constant [16 x i8] [i8 -91, i8 0, i8 -89, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -87, i8 -86, i8 -85, i8 -84, i8 -83, i8 -82, i8 -81, i8 0]
@zero_lanes.expected = private constant [16 x i8] [i8 -95, i8 -94, i8 -93, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -87, i8 -86, i8 -85, i8 0, i8 0, i8 0, i8 0, i8 0]
@byte_mask_mixed.expected = private constant [16 x i8] [i8 -84, i8 0, i8 0, i8 0, i8 -88, i8 -87, i8 -86, i8 -85, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -95, i8 0, i8 -93]
@one_shift.expected = private constant [16 x i8] [i8 -95, i8 -94, i8 -93, i8 0, i8 -91, i8 -90, i8 -89, i8 0, i8 -87, i8 -86, i8 -85, i8 0, i8 -83, i8 -82, i8 -81, i8 0]
@nibble.expected = private constant [16 x i8] [i8 10, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0]
@aes_index_sse2.expected = private constant [16 x i8] [i8 -86, i8 0, i8 0, i8 0, i8 -82, i8 0, i8 0, i8 0, i8 -94, i8 0, i8 0, i8 0, i8 -90, i8 0, i8 0, i8 0]

define internal i32 @check(i32 %number, ptr %actual, ptr %expected) {
  %c = call i32 @memcmp(ptr %actual, ptr %expected, i64 16)
  %same = icmp eq i32 %c, 0
  br i1 %same, label %ok, label %failed
ok:
  ret i32 0
failed:
  %p = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  ret i32 1
}

define i32 @main() {
entry:
  %s0 = add i32 0, 0
  call void @aes_index(ptr @out, ptr @input)
  %f0 = call i32 @check(i32 0, ptr @out, ptr @aes_index.expected)
  %s1 = add i32 %s0, %f0
  call void @top_byte_rotated(ptr @out, ptr @input)
  %f1 = call i32 @check(i32 1, ptr @out, ptr @top_byte_rotated.expected)
  %s2 = add i32 %s1, %f1
  call void @low_byte_rotated(ptr @out, ptr @input)
  %f2 = call i32 @check(i32 2, ptr @out, ptr @low_byte_rotated.expected)
  %s3 = add i32 %s2, %f2
  call void @second_byte(ptr @out, ptr @input)
  %f3 = call i32 @check(i32 3, ptr @out, ptr @second_byte.expected)
  %s4 = add i32 %s3, %f3
  call void @shifted_up(ptr @out, ptr @input)
  %f4 = call i32 @check(i32 4, ptr @out, ptr @shifted_up.expected)
  %s5 = add i32 %s4, %f4
  call void @rotated_first(ptr @out, ptr @input)
  %f5 = call i32 @check(i32 5, ptr @out, ptr @rotated_first.expected)
  %s6 = add i32 %s5, %f5
  call void @word_high_reversed(ptr @out, ptr @input)
  %f6 = call i32 @check(i32 6, ptr @out, ptr @word_high_reversed.expected)
  %s7 = add i32 %s6, %f6
  call void @qword_mixed(ptr @out, ptr @input)
  %f7 = call i32 @check(i32 7, ptr @out, ptr @qword_mixed.expected)
  %s8 = add i32 %s7, %f7
  call void @zero_lanes(ptr @out, ptr @input)
  %f8 = call i32 @check(i32 8, ptr @out, ptr @zero_lanes.expected)
  %s9 = add i32 %s8, %f8
  call void @byte_mask_mixed(ptr @out, ptr @input)
  %f9 = call i32 @check(i32 9, ptr @out, ptr @byte_mask_mixed.expected)
  %s10 = add i32 %s9, %f9
  call void @one_shift(ptr @out, ptr @input)
  %f10 = call i32 @check(i32 10, ptr @out, ptr @one_shift.expected)
  %s11 = add i32 %s10, %f10
  call void @nibble(ptr @out, ptr @input)
  %f11 = call i32 @check(i32 11, ptr @out, ptr @nibble.expected)
  %s12 = add i32 %s11, %f11
  call void @aes_index_sse2(ptr @out, ptr @input)
  %f12 = call i32 @check(i32 12, ptr @out, ptr @aes_index_sse2.expected)
  %s13 = add i32 %s12, %f12
  ret i32 %s13
}
