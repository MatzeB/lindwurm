; Runs the functions of vector_regrouping_bitcasts.ll against results
; worked out beforehand: a failed check prints its number, and the exit
; status counts the failures.
; Generated; each check compares one stored lane with a constant.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"

@a64 = global [2 x i64] [i64 81985529216486895, i64 -81985529216486896], align 8
@b8 = global [16 x i8] [i8 16, i8 17, i8 18, i8 19, i8 20, i8 21, i8 22, i8 23, i8 24, i8 25, i8 26, i8 27, i8 28, i8 29, i8 30, i8 31], align 8
@f = global [4 x float] [float 0x3FF8000000000000, float 0xC002000000000000, float 0x421BF08EC0000000, float 0x0000000000000000], align 8
@d = global [2 x double] [double 0x7E37E43C8800759C, double 0xC01E000000000000], align 8
@out = global [16 x i8] zeroinitializer, align 8

declare i32 @printf(ptr, ...)
declare void @split_v2i64(ptr, ptr)
declare void @join_v16i8(ptr, ptr)
declare void @split_i64(i64, ptr)
declare void @join_v4f32(ptr, ptr)
declare void @split_v2f64(ptr, ptr)

define i32 @check(i32 %number, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %f = add i32 %failures, 1
  ret i32 %f
pass:
  ret i32 %failures
}

define i32 @main() {
  call void @split_v2i64(ptr @a64, ptr @out)
  %p1 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 0
  %v1 = load i8, ptr %p1
  %c1 = icmp eq i8 %v1, -17
  %f1 = call i32 @check(i32 1, i1 %c1, i32 0)
  %p2 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 1
  %v2 = load i8, ptr %p2
  %c2 = icmp eq i8 %v2, -51
  %f2 = call i32 @check(i32 2, i1 %c2, i32 %f1)
  %p3 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 2
  %v3 = load i8, ptr %p3
  %c3 = icmp eq i8 %v3, -85
  %f3 = call i32 @check(i32 3, i1 %c3, i32 %f2)
  %p4 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 3
  %v4 = load i8, ptr %p4
  %c4 = icmp eq i8 %v4, -119
  %f4 = call i32 @check(i32 4, i1 %c4, i32 %f3)
  %p5 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 4
  %v5 = load i8, ptr %p5
  %c5 = icmp eq i8 %v5, 103
  %f5 = call i32 @check(i32 5, i1 %c5, i32 %f4)
  %p6 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 5
  %v6 = load i8, ptr %p6
  %c6 = icmp eq i8 %v6, 69
  %f6 = call i32 @check(i32 6, i1 %c6, i32 %f5)
  %p7 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 6
  %v7 = load i8, ptr %p7
  %c7 = icmp eq i8 %v7, 35
  %f7 = call i32 @check(i32 7, i1 %c7, i32 %f6)
  %p8 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 7
  %v8 = load i8, ptr %p8
  %c8 = icmp eq i8 %v8, 1
  %f8 = call i32 @check(i32 8, i1 %c8, i32 %f7)
  %p9 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 8
  %v9 = load i8, ptr %p9
  %c9 = icmp eq i8 %v9, 16
  %f9 = call i32 @check(i32 9, i1 %c9, i32 %f8)
  %p10 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 9
  %v10 = load i8, ptr %p10
  %c10 = icmp eq i8 %v10, 50
  %f10 = call i32 @check(i32 10, i1 %c10, i32 %f9)
  %p11 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 10
  %v11 = load i8, ptr %p11
  %c11 = icmp eq i8 %v11, 84
  %f11 = call i32 @check(i32 11, i1 %c11, i32 %f10)
  %p12 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 11
  %v12 = load i8, ptr %p12
  %c12 = icmp eq i8 %v12, 118
  %f12 = call i32 @check(i32 12, i1 %c12, i32 %f11)
  %p13 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 12
  %v13 = load i8, ptr %p13
  %c13 = icmp eq i8 %v13, -104
  %f13 = call i32 @check(i32 13, i1 %c13, i32 %f12)
  %p14 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 13
  %v14 = load i8, ptr %p14
  %c14 = icmp eq i8 %v14, -70
  %f14 = call i32 @check(i32 14, i1 %c14, i32 %f13)
  %p15 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 14
  %v15 = load i8, ptr %p15
  %c15 = icmp eq i8 %v15, -36
  %f15 = call i32 @check(i32 15, i1 %c15, i32 %f14)
  %p16 = getelementptr inbounds [16 x i8], ptr @out, i64 0, i64 15
  %v16 = load i8, ptr %p16
  %c16 = icmp eq i8 %v16, -2
  %f16 = call i32 @check(i32 16, i1 %c16, i32 %f15)
  call void @join_v16i8(ptr @b8, ptr @out)
  %p17 = getelementptr inbounds [2 x i64], ptr @out, i64 0, i64 0
  %v17 = load i64, ptr %p17
  %c17 = icmp eq i64 %v17, 1663540288323457296
  %f17 = call i32 @check(i32 17, i1 %c17, i32 %f16)
  %p18 = getelementptr inbounds [2 x i64], ptr @out, i64 0, i64 1
  %v18 = load i64, ptr %p18
  %c18 = icmp eq i64 %v18, 2242261671028070680
  %f18 = call i32 @check(i32 18, i1 %c18, i32 %f17)
  call void @join_v4f32(ptr @f, ptr @out)
  %p19 = getelementptr inbounds [2 x i64], ptr @out, i64 0, i64 0
  %v19 = load i64, ptr %p19
  %c19 = icmp eq i64 %v19, -4607182417730469888
  %f19 = call i32 @check(i32 19, i1 %c19, i32 %f18)
  %p20 = getelementptr inbounds [2 x i64], ptr @out, i64 0, i64 1
  %v20 = load i64, ptr %p20
  %c20 = icmp eq i64 %v20, 1356825718
  %f20 = call i32 @check(i32 20, i1 %c20, i32 %f19)
  call void @split_v2f64(ptr @d, ptr @out)
  %p21 = getelementptr inbounds [4 x i32], ptr @out, i64 0, i64 0
  %v21 = load i32, ptr %p21
  %c21 = icmp eq i32 %v21, -2013235812
  %f21 = call i32 @check(i32 21, i1 %c21, i32 %f20)
  %p22 = getelementptr inbounds [4 x i32], ptr @out, i64 0, i64 1
  %v22 = load i32, ptr %p22
  %c22 = icmp eq i32 %v22, 2117592124
  %f22 = call i32 @check(i32 22, i1 %c22, i32 %f21)
  %p23 = getelementptr inbounds [4 x i32], ptr @out, i64 0, i64 2
  %v23 = load i32, ptr %p23
  %c23 = icmp eq i32 %v23, 0
  %f23 = call i32 @check(i32 23, i1 %c23, i32 %f22)
  %p24 = getelementptr inbounds [4 x i32], ptr @out, i64 0, i64 3
  %v24 = load i32, ptr %p24
  %c24 = icmp eq i32 %v24, -1071775744
  %f24 = call i32 @check(i32 24, i1 %c24, i32 %f23)
  call void @split_i64(i64 1234605616436508552, ptr @out)
  %p25 = getelementptr inbounds [4 x i16], ptr @out, i64 0, i64 0
  %v25 = load i16, ptr %p25
  %c25 = icmp eq i16 %v25, 30600
  %f25 = call i32 @check(i32 25, i1 %c25, i32 %f24)
  %p26 = getelementptr inbounds [4 x i16], ptr @out, i64 0, i64 1
  %v26 = load i16, ptr %p26
  %c26 = icmp eq i16 %v26, 21862
  %f26 = call i32 @check(i32 26, i1 %c26, i32 %f25)
  %p27 = getelementptr inbounds [4 x i16], ptr @out, i64 0, i64 2
  %v27 = load i16, ptr %p27
  %c27 = icmp eq i16 %v27, 13124
  %f27 = call i32 @check(i32 27, i1 %c27, i32 %f26)
  %p28 = getelementptr inbounds [4 x i16], ptr @out, i64 0, i64 3
  %v28 = load i16, ptr %p28
  %c28 = icmp eq i16 %v28, 4386
  %f28 = call i32 @check(i32 28, i1 %c28, i32 %f27)
  ret i32 %f28
}
