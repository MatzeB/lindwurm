; Scalar word and byte oracles, with unaligned inputs and output canaries.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
@out = global [18 x i8] zeroinitializer, align 32
@message = private constant [16 x i8] c"word check: %d\0A\00"
declare i32 @printf(ptr, ...)
@a = private constant [32 x i8] [i8 -111, i8 -54, i8 3, i8 60, i8 117, i8 -82, i8 -25, i8 32, i8 89, i8 -110, i8 -53, i8 4, i8 61, i8 118, i8 -81, i8 -24, i8 33, i8 90, i8 -109, i8 -52, i8 5, i8 62, i8 119, i8 -80, i8 -23, i8 34, i8 91, i8 -108, i8 -51, i8 6, i8 63, i8 120], align 32
@b = private constant [32 x i8] [i8 7, i8 38, i8 69, i8 100, i8 -125, i8 -94, i8 -63, i8 -32, i8 -1, i8 30, i8 61, i8 92, i8 123, i8 -102, i8 -71, i8 -40, i8 -9, i8 22, i8 53, i8 84, i8 115, i8 -110, i8 -79, i8 -48, i8 -17, i8 14, i8 45, i8 76, i8 107, i8 -118, i8 -87, i8 -56], align 32
declare void @word_low(ptr, ptr, ptr)
declare void @word_high(ptr, ptr, ptr)
declare void @word_short(ptr, ptr, ptr)
declare void @word_second(ptr, ptr, ptr)
declare void @word_cross(ptr, ptr, ptr)
declare void @word_both(ptr, ptr, ptr)
declare void @word_mixed(ptr, ptr, ptr)
declare void @word_undef(ptr, ptr, ptr)
declare void @build_byte(i32, ptr)
declare void @build_word(i32, ptr)
declare void @build_dword(i32, ptr)
declare void @build_qword(i64, ptr)
declare void @build_byte_load(ptr, ptr)
declare void @build_word_load(ptr, ptr)
declare void @build_dword_load(ptr, ptr)
declare void @build_qword_load(ptr, ptr)
declare void @word_nonzero(i32, ptr)
declare void @word_other_index(i32, ptr)
declare void @word_paq(i32, ptr)
declare void @word_paq_shared(i32, ptr)
declare void @word_scalar_upper(i32, ptr)
declare void @word_nonzero_shuffle(i32, ptr)
declare void @word_scalar_wide(i32, ptr)
@expected0 = private constant [16 x i16] [i16 32, i16 89, i16 174, i16 231, i16 202, i16 3, i16 60, i16 117, i16 146, i16 203, i16 4, i16 61, i16 118, i16 175, i16 232, i16 33]
@expected1 = private constant [16 x i16] [i16 202, i16 3, i16 60, i16 117, i16 174, i16 231, i16 32, i16 89, i16 232, i16 33, i16 146, i16 203, i16 118, i16 175, i16 4, i16 61]
@expected2 = private constant [16 x i16] [i16 202, i16 3, i16 60, i16 117, i16 202, i16 3, i16 202, i16 3, i16 90, i16 90, i16 90, i16 90, i16 90, i16 90, i16 90, i16 90]
@expected3 = private constant [16 x i16] [i16 100, i16 131, i16 38, i16 69, i16 162, i16 193, i16 224, i16 255, i16 30, i16 61, i16 92, i16 123, i16 154, i16 185, i16 216, i16 247]
@expected4 = private constant [16 x i16] [i16 146, i16 203, i16 60, i16 117, i16 174, i16 231, i16 32, i16 89, i16 146, i16 203, i16 4, i16 61, i16 118, i16 175, i16 232, i16 33]
@expected5 = private constant [16 x i16] [i16 32, i16 89, i16 174, i16 231, i16 202, i16 3, i16 60, i16 117, i16 232, i16 33, i16 146, i16 203, i16 118, i16 175, i16 4, i16 61]
@expected6 = private constant [16 x i16] [i16 202, i16 3, i16 100, i16 131, i16 174, i16 231, i16 32, i16 89, i16 146, i16 203, i16 4, i16 61, i16 118, i16 175, i16 232, i16 33]
@expected7 = private constant [16 x i16] [i16 -1, i16 -1, i16 174, i16 231, i16 202, i16 3, i16 -1, i16 -1, i16 146, i16 203, i16 4, i16 61, i16 118, i16 175, i16 232, i16 33]
@expected8 = private constant [16 x i16] [i16 235, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected9 = private constant [16 x i16] [i16 235, i16 50, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected10 = private constant [16 x i16] [i16 235, i16 50, i16 164, i16 248, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected11 = private constant [16 x i16] [i16 16, i16 50, i16 84, i16 118, i16 152, i16 186, i16 220, i16 254, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected12 = private constant [16 x i16] [i16 202, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected13 = private constant [16 x i16] [i16 202, i16 3, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected14 = private constant [16 x i16] [i16 202, i16 3, i16 60, i16 117, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected15 = private constant [16 x i16] [i16 202, i16 3, i16 60, i16 117, i16 174, i16 231, i16 32, i16 89, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected16 = private constant [16 x i16] [i16 235, i16 50, i16 7, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected17 = private constant [16 x i16] [i16 0, i16 0, i16 0, i16 0, i16 235, i16 50, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected18 = private constant [16 x i16] [i16 235, i16 50, i16 0, i16 0, i16 235, i16 50, i16 235, i16 50, i16 90, i16 90, i16 90, i16 90, i16 90, i16 90, i16 90, i16 90]
@expected19 = private constant [16 x i16] [i16 235, i16 50, i16 0, i16 0, i16 235, i16 50, i16 235, i16 50, i16 235, i16 50, i16 0, i16 0, i16 -1, i16 -1, i16 -1, i16 -1]
@expected20 = private constant [16 x i16] [i16 235, i16 50, i16 0, i16 0, i16 235, i16 50, i16 235, i16 50, i16 235, i16 50, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]
@expected21 = private constant [16 x i16] [i16 235, i16 50, i16 7, i16 0, i16 235, i16 50, i16 235, i16 50, i16 90, i16 90, i16 90, i16 90, i16 90, i16 90, i16 90, i16 90]
@expected22 = private constant [16 x i16] [i16 235, i16 50, i16 0, i16 0, i16 235, i16 50, i16 235, i16 50, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0]

define i32 @check(i1 %ok, i32 %number, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %printed = call i32 (ptr, ...) @printf(ptr @message, i32 %number)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}

define void @reset() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %p = getelementptr [18 x i8], ptr @out, i64 0, i64 %i
  store i8 90, ptr %p, align 1
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 18
  br i1 %done, label %exit, label %loop
exit:
  store i8 105, ptr @out, align 1
  %last = getelementptr [18 x i8], ptr @out, i64 0, i64 17
  store i8 -106, ptr %last, align 1
  ret void
}

define i32 @verify(ptr %expected, i32 %number, i32 %failures) {
entry:
  %output = getelementptr [18 x i8], ptr @out, i64 0, i64 1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %fnext, %loop ]
  %ep = getelementptr i16, ptr %expected, i64 %i
  %e = load i16, ptr %ep, align 2
  %op = getelementptr i8, ptr %output, i64 %i
  %v = load i8, ptr %op, align 1
  %wide = zext i8 %v to i16
  %same = icmp eq i16 %e, %wide
  %undefined = icmp eq i16 %e, -1
  %ok = or i1 %same, %undefined
  %fnext = call i32 @check(i1 %ok, i32 %number, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  %first = load i8, ptr @out, align 1
  %lastp = getelementptr [18 x i8], ptr @out, i64 0, i64 17
  %last = load i8, ptr %lastp, align 1
  %cf = icmp eq i8 %first, 105
  %cl = icmp eq i8 %last, -106
  %guards = and i1 %cf, %cl
  %fg = call i32 @check(i1 %guards, i32 %number, i32 %fnext)
  ret i32 %fg
}

define i32 @main() {
  %a = getelementptr [32 x i8], ptr @a, i64 0, i64 1
  %b = getelementptr [32 x i8], ptr @b, i64 0, i64 1
  %out = getelementptr [18 x i8], ptr @out, i64 0, i64 1
  call void @reset()
  call void @word_low(ptr %a, ptr %b, ptr %out)
  %f0 = call i32 @verify(ptr @expected0, i32 1, i32 0)
  call void @reset()
  call void @word_high(ptr %a, ptr %b, ptr %out)
  %f1 = call i32 @verify(ptr @expected1, i32 2, i32 %f0)
  call void @reset()
  call void @word_short(ptr %a, ptr %b, ptr %out)
  %f2 = call i32 @verify(ptr @expected2, i32 3, i32 %f1)
  call void @reset()
  call void @word_second(ptr %a, ptr %b, ptr %out)
  %f3 = call i32 @verify(ptr @expected3, i32 4, i32 %f2)
  call void @reset()
  call void @word_cross(ptr %a, ptr %b, ptr %out)
  %f4 = call i32 @verify(ptr @expected4, i32 5, i32 %f3)
  call void @reset()
  call void @word_both(ptr %a, ptr %b, ptr %out)
  %f5 = call i32 @verify(ptr @expected5, i32 6, i32 %f4)
  call void @reset()
  call void @word_mixed(ptr %a, ptr %b, ptr %out)
  %f6 = call i32 @verify(ptr @expected6, i32 7, i32 %f5)
  call void @reset()
  call void @word_undef(ptr %a, ptr %b, ptr %out)
  %f7 = call i32 @verify(ptr @expected7, i32 8, i32 %f6)
  call void @reset()
  call void @build_byte(i32 -123456789, ptr %out)
  %f8 = call i32 @verify(ptr @expected8, i32 9, i32 %f7)
  call void @reset()
  call void @build_word(i32 -123456789, ptr %out)
  %f9 = call i32 @verify(ptr @expected9, i32 10, i32 %f8)
  call void @reset()
  call void @build_dword(i32 -123456789, ptr %out)
  %f10 = call i32 @verify(ptr @expected10, i32 11, i32 %f9)
  call void @reset()
  call void @build_qword(i64 -81985529216486896, ptr %out)
  %f11 = call i32 @verify(ptr @expected11, i32 12, i32 %f10)
  call void @reset()
  call void @build_byte_load(ptr %a, ptr %out)
  %f12 = call i32 @verify(ptr @expected12, i32 13, i32 %f11)
  call void @reset()
  call void @build_word_load(ptr %a, ptr %out)
  %f13 = call i32 @verify(ptr @expected13, i32 14, i32 %f12)
  call void @reset()
  call void @build_dword_load(ptr %a, ptr %out)
  %f14 = call i32 @verify(ptr @expected14, i32 15, i32 %f13)
  call void @reset()
  call void @build_qword_load(ptr %a, ptr %out)
  %f15 = call i32 @verify(ptr @expected15, i32 16, i32 %f14)
  call void @reset()
  call void @word_nonzero(i32 -123456789, ptr %out)
  %f16 = call i32 @verify(ptr @expected16, i32 17, i32 %f15)
  call void @reset()
  call void @word_other_index(i32 -123456789, ptr %out)
  %f17 = call i32 @verify(ptr @expected17, i32 18, i32 %f16)
  call void @reset()
  call void @word_paq(i32 -123456789, ptr %out)
  %f18 = call i32 @verify(ptr @expected18, i32 19, i32 %f17)
  call void @reset()
  call void @word_paq_shared(i32 -123456789, ptr %out)
  %f19 = call i32 @verify(ptr @expected19, i32 20, i32 %f18)
  call void @reset()
  call void @word_scalar_upper(i32 -123456789, ptr %out)
  %f20 = call i32 @verify(ptr @expected20, i32 21, i32 %f19)
  call void @reset()
  call void @word_nonzero_shuffle(i32 -123456789, ptr %out)
  %f21 = call i32 @verify(ptr @expected21, i32 22, i32 %f20)
  call void @reset()
  call void @word_scalar_wide(i32 -123456789, ptr %out)
  %f22 = call i32 @verify(ptr @expected22, i32 23, i32 %f21)
  ret i32 %f22
}
