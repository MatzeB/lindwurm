; Runs the functions of widen.ll on bytes that mix signs, and compares
; every lane with the scalar extension of its source lane, and the dot
; products with a scalar loop. A failed check prints its number: the case
; times 100 plus the feature level times 10000 plus the lane; the exit
; status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"
@source = global [256 x i8] zeroinitializer, align 16
@result = global [256 x i64] zeroinitializer, align 16
@second = global [256 x i64] zeroinitializer, align 16

declare i32 @printf(ptr, ...)

declare void @sext_v16i16_i64_avx2(ptr, ptr)
declare void @zext_v16i16_i64_avx2(ptr, ptr)
declare void @sext_v8i16_i64_avx2(ptr, ptr)
declare void @sext_v32i8_i32_avx2(ptr, ptr)
declare void @zext_v32i8_i64_avx2(ptr, ptr)
declare void @sext_v16i16_i32_avx2(ptr, ptr)
declare void @zext_add_v16i16_i64_avx2(ptr, ptr)
declare void @sext_add_v32i8_i64_avx2(ptr, ptr)
declare void @both_v16i16_i64_avx2(ptr, ptr, ptr)
declare void @copy_v16i16_i64_avx2(ptr, ptr, ptr)
declare i64 @dot40_avx2(ptr, ptr)
declare void @sext_v16i16_i64_sse41(ptr, ptr)
declare void @zext_v16i16_i64_sse41(ptr, ptr)
declare void @sext_v8i16_i64_sse41(ptr, ptr)
declare void @sext_v32i8_i32_sse41(ptr, ptr)
declare void @zext_v32i8_i64_sse41(ptr, ptr)
declare void @sext_v16i16_i32_sse41(ptr, ptr)
declare void @zext_add_v16i16_i64_sse41(ptr, ptr)
declare void @sext_add_v32i8_i64_sse41(ptr, ptr)
declare void @both_v16i16_i64_sse41(ptr, ptr, ptr)
declare void @copy_v16i16_i64_sse41(ptr, ptr, ptr)
declare i64 @dot40_sse41(ptr, ptr)
declare void @sext_v16i16_i64_sse2(ptr, ptr)
declare void @zext_v16i16_i64_sse2(ptr, ptr)
declare void @sext_v8i16_i64_sse2(ptr, ptr)
declare void @sext_v32i8_i32_sse2(ptr, ptr)
declare void @zext_v32i8_i64_sse2(ptr, ptr)
declare void @sext_v16i16_i32_sse2(ptr, ptr)
declare void @zext_add_v16i16_i64_sse2(ptr, ptr)
declare void @sext_add_v32i8_i64_sse2(ptr, ptr)
declare void @both_v16i16_i64_sse2(ptr, ptr, ptr)
declare void @copy_v16i16_i64_sse2(ptr, ptr, ptr)
declare i64 @dot40_sse2(ptr, ptr)

define i32 @check(i32 %number, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

; Bytes 37 * i + 11, which give lanes of either sign at every width.
define void @fill() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %t = mul i64 %i, 37
  %v = add i64 %t, 11
  %b = trunc i64 %v to i8
  %p = getelementptr inbounds i8, ptr @source, i64 %i
  store i8 %b, ptr %p, align 1
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 256
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @expect_sext_v16i16_i64_result(i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %ps = getelementptr inbounds i16, ptr @source, i64 %i
  %x = load i16, ptr %ps, align 1
  %e = sext i16 %x to i64
  %pd = getelementptr inbounds i64, ptr @result, i64 %i
  %r = load i64, ptr %pd, align 1
  %ok = icmp eq i64 %r, %e
  %lane = trunc i64 %i to i32
  %numbered = add i32 %number, %lane
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

define i32 @expect_zext_v16i16_i64_result(i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %ps = getelementptr inbounds i16, ptr @source, i64 %i
  %x = load i16, ptr %ps, align 1
  %e = zext i16 %x to i64
  %pd = getelementptr inbounds i64, ptr @result, i64 %i
  %r = load i64, ptr %pd, align 1
  %ok = icmp eq i64 %r, %e
  %lane = trunc i64 %i to i32
  %numbered = add i32 %number, %lane
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

define i32 @expect_sext_v8i16_i64_result(i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %ps = getelementptr inbounds i16, ptr @source, i64 %i
  %x = load i16, ptr %ps, align 1
  %e = sext i16 %x to i64
  %pd = getelementptr inbounds i64, ptr @result, i64 %i
  %r = load i64, ptr %pd, align 1
  %ok = icmp eq i64 %r, %e
  %lane = trunc i64 %i to i32
  %numbered = add i32 %number, %lane
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 8
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

define i32 @expect_sext_v32i8_i32_result(i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %ps = getelementptr inbounds i8, ptr @source, i64 %i
  %x = load i8, ptr %ps, align 1
  %e = sext i8 %x to i32
  %pd = getelementptr inbounds i32, ptr @result, i64 %i
  %r = load i32, ptr %pd, align 1
  %ok = icmp eq i32 %r, %e
  %lane = trunc i64 %i to i32
  %numbered = add i32 %number, %lane
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 32
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

define i32 @expect_zext_v32i8_i64_result(i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %ps = getelementptr inbounds i8, ptr @source, i64 %i
  %x = load i8, ptr %ps, align 1
  %e = zext i8 %x to i64
  %pd = getelementptr inbounds i64, ptr @result, i64 %i
  %r = load i64, ptr %pd, align 1
  %ok = icmp eq i64 %r, %e
  %lane = trunc i64 %i to i32
  %numbered = add i32 %number, %lane
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 32
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

define i32 @expect_sext_v16i16_i32_result(i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %ps = getelementptr inbounds i16, ptr @source, i64 %i
  %x = load i16, ptr %ps, align 1
  %e = sext i16 %x to i32
  %pd = getelementptr inbounds i32, ptr @result, i64 %i
  %r = load i32, ptr %pd, align 1
  %ok = icmp eq i32 %r, %e
  %lane = trunc i64 %i to i32
  %numbered = add i32 %number, %lane
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

define i32 @expect_zext_add_v16i16_i64_result(i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %ps = getelementptr inbounds i16, ptr @source, i64 %i
  %x = load i16, ptr %ps, align 1
  %y = add i16 %x, %x
  %e = zext i16 %y to i64
  %pd = getelementptr inbounds i64, ptr @result, i64 %i
  %r = load i64, ptr %pd, align 1
  %ok = icmp eq i64 %r, %e
  %lane = trunc i64 %i to i32
  %numbered = add i32 %number, %lane
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

define i32 @expect_sext_add_v32i8_i64_result(i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %ps = getelementptr inbounds i8, ptr @source, i64 %i
  %x = load i8, ptr %ps, align 1
  %y = add i8 %x, %x
  %e = sext i8 %y to i64
  %pd = getelementptr inbounds i64, ptr @result, i64 %i
  %r = load i64, ptr %pd, align 1
  %ok = icmp eq i64 %r, %e
  %lane = trunc i64 %i to i32
  %numbered = add i32 %number, %lane
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 32
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

define i32 @expect_zext_v16i16_i64_second(i32 %number, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %f = phi i32 [ %failures, %entry ], [ %f2, %loop ]
  %ps = getelementptr inbounds i16, ptr @source, i64 %i
  %x = load i16, ptr %ps, align 1
  %e = zext i16 %x to i64
  %pd = getelementptr inbounds i64, ptr @second, i64 %i
  %r = load i64, ptr %pd, align 1
  %ok = icmp eq i64 %r, %e
  %lane = trunc i64 %i to i32
  %numbered = add i32 %number, %lane
  %f2 = call i32 @check(i32 %numbered, i1 %ok, i32 %f)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %f2
}

; The dot product of the 40 words at @source and the 40 from byte 80 on.
define i64 @dot40_scalar() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %add, %loop ]
  %pa = getelementptr inbounds i16, ptr @source, i64 %i
  %j = add i64 %i, 40
  %pb = getelementptr inbounds i16, ptr @source, i64 %j
  %a = load i16, ptr %pa, align 2
  %b = load i16, ptr %pb, align 2
  %sa = sext i16 %a to i64
  %sb = sext i16 %b to i64
  %m = mul i64 %sa, %sb
  %add = add i64 %sum, %m
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 40
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %add
}

define i32 @main() {
  call void @fill()
  %expected = call i64 @dot40_scalar()
  call void @sext_v16i16_i64_avx2(ptr @source, ptr @result)
  %f1 = call i32 @expect_sext_v16i16_i64_result(i32 100, i32 0)
  call void @zext_v16i16_i64_avx2(ptr @source, ptr @result)
  %f2 = call i32 @expect_zext_v16i16_i64_result(i32 200, i32 %f1)
  call void @sext_v8i16_i64_avx2(ptr @source, ptr @result)
  %f3 = call i32 @expect_sext_v8i16_i64_result(i32 300, i32 %f2)
  call void @sext_v32i8_i32_avx2(ptr @source, ptr @result)
  %f4 = call i32 @expect_sext_v32i8_i32_result(i32 400, i32 %f3)
  call void @zext_v32i8_i64_avx2(ptr @source, ptr @result)
  %f5 = call i32 @expect_zext_v32i8_i64_result(i32 500, i32 %f4)
  call void @sext_v16i16_i32_avx2(ptr @source, ptr @result)
  %f6 = call i32 @expect_sext_v16i16_i32_result(i32 600, i32 %f5)
  call void @zext_add_v16i16_i64_avx2(ptr @source, ptr @result)
  %f7 = call i32 @expect_zext_add_v16i16_i64_result(i32 700, i32 %f6)
  call void @sext_add_v32i8_i64_avx2(ptr @source, ptr @result)
  %f8 = call i32 @expect_sext_add_v32i8_i64_result(i32 800, i32 %f7)
  call void @both_v16i16_i64_avx2(ptr @source, ptr @result, ptr @second)
  %f9 = call i32 @expect_sext_v16i16_i64_result(i32 9000, i32 %f8)
  %f10 = call i32 @expect_zext_v16i16_i64_second(i32 9050, i32 %f9)
  call void @copy_v16i16_i64_avx2(ptr @source, ptr @result, ptr @second)
  %f11 = call i32 @expect_sext_v16i16_i64_result(i32 9200, i32 %f10)
  %d12 = call i64 @dot40_avx2(ptr @source, ptr getelementptr inbounds (i8, ptr @source, i64 80))
  %ok12 = icmp eq i64 %d12, %expected
  %f12 = call i32 @check(i32 9099, i1 %ok12, i32 %f11)
  call void @sext_v16i16_i64_sse41(ptr @source, ptr @result)
  %f13 = call i32 @expect_sext_v16i16_i64_result(i32 10100, i32 %f12)
  call void @zext_v16i16_i64_sse41(ptr @source, ptr @result)
  %f14 = call i32 @expect_zext_v16i16_i64_result(i32 10200, i32 %f13)
  call void @sext_v8i16_i64_sse41(ptr @source, ptr @result)
  %f15 = call i32 @expect_sext_v8i16_i64_result(i32 10300, i32 %f14)
  call void @sext_v32i8_i32_sse41(ptr @source, ptr @result)
  %f16 = call i32 @expect_sext_v32i8_i32_result(i32 10400, i32 %f15)
  call void @zext_v32i8_i64_sse41(ptr @source, ptr @result)
  %f17 = call i32 @expect_zext_v32i8_i64_result(i32 10500, i32 %f16)
  call void @sext_v16i16_i32_sse41(ptr @source, ptr @result)
  %f18 = call i32 @expect_sext_v16i16_i32_result(i32 10600, i32 %f17)
  call void @zext_add_v16i16_i64_sse41(ptr @source, ptr @result)
  %f19 = call i32 @expect_zext_add_v16i16_i64_result(i32 10700, i32 %f18)
  call void @sext_add_v32i8_i64_sse41(ptr @source, ptr @result)
  %f20 = call i32 @expect_sext_add_v32i8_i64_result(i32 10800, i32 %f19)
  call void @both_v16i16_i64_sse41(ptr @source, ptr @result, ptr @second)
  %f21 = call i32 @expect_sext_v16i16_i64_result(i32 19000, i32 %f20)
  %f22 = call i32 @expect_zext_v16i16_i64_second(i32 19050, i32 %f21)
  call void @copy_v16i16_i64_sse41(ptr @source, ptr @result, ptr @second)
  %f23 = call i32 @expect_sext_v16i16_i64_result(i32 19200, i32 %f22)
  %d24 = call i64 @dot40_sse41(ptr @source, ptr getelementptr inbounds (i8, ptr @source, i64 80))
  %ok24 = icmp eq i64 %d24, %expected
  %f24 = call i32 @check(i32 19099, i1 %ok24, i32 %f23)
  call void @sext_v16i16_i64_sse2(ptr @source, ptr @result)
  %f25 = call i32 @expect_sext_v16i16_i64_result(i32 20100, i32 %f24)
  call void @zext_v16i16_i64_sse2(ptr @source, ptr @result)
  %f26 = call i32 @expect_zext_v16i16_i64_result(i32 20200, i32 %f25)
  call void @sext_v8i16_i64_sse2(ptr @source, ptr @result)
  %f27 = call i32 @expect_sext_v8i16_i64_result(i32 20300, i32 %f26)
  call void @sext_v32i8_i32_sse2(ptr @source, ptr @result)
  %f28 = call i32 @expect_sext_v32i8_i32_result(i32 20400, i32 %f27)
  call void @zext_v32i8_i64_sse2(ptr @source, ptr @result)
  %f29 = call i32 @expect_zext_v32i8_i64_result(i32 20500, i32 %f28)
  call void @sext_v16i16_i32_sse2(ptr @source, ptr @result)
  %f30 = call i32 @expect_sext_v16i16_i32_result(i32 20600, i32 %f29)
  call void @zext_add_v16i16_i64_sse2(ptr @source, ptr @result)
  %f31 = call i32 @expect_zext_add_v16i16_i64_result(i32 20700, i32 %f30)
  call void @sext_add_v32i8_i64_sse2(ptr @source, ptr @result)
  %f32 = call i32 @expect_sext_add_v32i8_i64_result(i32 20800, i32 %f31)
  call void @both_v16i16_i64_sse2(ptr @source, ptr @result, ptr @second)
  %f33 = call i32 @expect_sext_v16i16_i64_result(i32 29000, i32 %f32)
  %f34 = call i32 @expect_zext_v16i16_i64_second(i32 29050, i32 %f33)
  call void @copy_v16i16_i64_sse2(ptr @source, ptr @result, ptr @second)
  %f35 = call i32 @expect_sext_v16i16_i64_result(i32 29200, i32 %f34)
  %d36 = call i64 @dot40_sse2(ptr @source, ptr getelementptr inbounds (i8, ptr @source, i64 80))
  %ok36 = icmp eq i64 %d36, %expected
  %f36 = call i32 @check(i32 29099, i1 %ok36, i32 %f35)
  ret i32 %f36
}
