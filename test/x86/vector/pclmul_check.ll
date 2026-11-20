; Checks the carry-less multiplications of pclmul.ll against a bit-by-bit
; reference over pseudo-random qwords, for the four selections 0x00, 0x01,
; 0x10 and 0x11, folded loads in either operand and an unaligned one. The
; argument names the group: `sse`, `avx` or `ymm`, each for a CPU that has
; it. A failed check prints its name and operands, up to ten; the exit
; status counts the failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <2 x i64> @sse00(<2 x i64>, <2 x i64>)
declare <2 x i64> @sse01(<2 x i64>, <2 x i64>)
declare <2 x i64> @sse10(<2 x i64>, <2 x i64>)
declare <2 x i64> @sse11(<2 x i64>, <2 x i64>)
declare <2 x i64> @sse_load(<2 x i64>, ptr)
declare <2 x i64> @sse_load_first(ptr, <2 x i64>)
declare <2 x i64> @sse_unaligned(<2 x i64>, ptr)
declare <2 x i64> @avx00(<2 x i64>, <2 x i64>)
declare <2 x i64> @avx01(<2 x i64>, <2 x i64>)
declare <2 x i64> @avx10(<2 x i64>, <2 x i64>)
declare <2 x i64> @avx11(<2 x i64>, <2 x i64>)
declare <2 x i64> @avx_unaligned(<2 x i64>, ptr)
declare <2 x i64> @avx_load_first(ptr, <2 x i64>)
declare void @ymm00(ptr, ptr, ptr)
declare void @ymm01(ptr, ptr, ptr)
declare void @ymm10(ptr, ptr, ptr)
declare void @ymm11(ptr, ptr, ptr)
declare void @ymm_load_first(ptr, ptr, ptr)
declare i32 @printf(ptr, ...)

@failures = internal global i32 0
@fmt = private constant [36 x i8] c"%s failed: %llx * %llx -> %llx%llx\0A\00"
@name_sse00 = private constant [6 x i8] c"sse00\00"
@name_sse01 = private constant [6 x i8] c"sse01\00"
@name_sse10 = private constant [6 x i8] c"sse10\00"
@name_sse11 = private constant [6 x i8] c"sse11\00"
@name_sse_load = private constant [9 x i8] c"sse_load\00"
@name_sse_load_first = private constant [15 x i8] c"sse_load_first\00"
@name_sse_unaligned = private constant [14 x i8] c"sse_unaligned\00"
@name_avx00 = private constant [6 x i8] c"avx00\00"
@name_avx01 = private constant [6 x i8] c"avx01\00"
@name_avx10 = private constant [6 x i8] c"avx10\00"
@name_avx11 = private constant [6 x i8] c"avx11\00"
@name_avx_unaligned = private constant [14 x i8] c"avx_unaligned\00"
@name_avx_load_first = private constant [15 x i8] c"avx_load_first\00"
@name_ymm00 = private constant [6 x i8] c"ymm00\00"
@name_ymm01 = private constant [6 x i8] c"ymm01\00"
@name_ymm10 = private constant [6 x i8] c"ymm10\00"
@name_ymm11 = private constant [6 x i8] c"ymm11\00"
@name_ymm_load_first = private constant [15 x i8] c"ymm_load_first\00"

; The carry-less product of %a and %b, bit by bit.
define internal i128 @reference(i64 %a, i64 %b) {
entry:
  %wide = zext i64 %a to i128
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %r = phi i128 [ 0, %entry ], [ %r.next, %loop ]
  %bit.shifted = lshr i64 %b, %i
  %bit = and i64 %bit.shifted, 1
  %set = icmp ne i64 %bit, 0
  %i.wide = zext i64 %i to i128
  %term = shl i128 %wide, %i.wide
  %term.used = select i1 %set, i128 %term, i128 0
  %r.next = xor i128 %r, %term.used
  %next = add i64 %i, 1
  %end = icmp eq i64 %next, 64
  br i1 %end, label %done, label %loop

done:
  ret i128 %r.next
}

; Whether the 128 bits %low and %high are the product of %a and %b.
define internal void @expect(ptr %name, i64 %low, i64 %high, i64 %a, i64 %b) {
entry:
  %product = call i128 @reference(i64 %a, i64 %b)
  %expected.low = trunc i128 %product to i64
  %shifted = lshr i128 %product, 64
  %expected.high = trunc i128 %shifted to i64
  %ok.low = icmp eq i64 %low, %expected.low
  %ok.high = icmp eq i64 %high, %expected.high
  %ok = and i1 %ok.low, %ok.high
  br i1 %ok, label %done, label %failed

failed:
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  %quiet = icmp uge i32 %count, 10
  br i1 %quiet, label %done, label %report

report:
  call i32 (ptr, ...) @printf(ptr @fmt, ptr %name, i64 %a, i64 %b, i64 %high, i64 %low)
  br label %done

done:
  ret void
}

define internal void @expect_vector(ptr %name, <2 x i64> %r, i64 %a, i64 %b) {
  %low = extractelement <2 x i64> %r, i64 0
  %high = extractelement <2 x i64> %r, i64 1
  call void @expect(ptr %name, i64 %low, i64 %high, i64 %a, i64 %b)
  ret void
}

; The two 128-bit lanes at %r: the products of %a0 and %b0, %a1 and %b1.
define internal void @expect_lanes(ptr %name, ptr %r, i64 %a0, i64 %b0, i64 %a1, i64 %b1) {
  %low0 = load i64, ptr %r
  %r1 = getelementptr i8, ptr %r, i64 8
  %high0 = load i64, ptr %r1
  %r2 = getelementptr i8, ptr %r, i64 16
  %low1 = load i64, ptr %r2
  %r3 = getelementptr i8, ptr %r, i64 24
  %high1 = load i64, ptr %r3
  call void @expect(ptr %name, i64 %low0, i64 %high0, i64 %a0, i64 %b0)
  call void @expect(ptr %name, i64 %low1, i64 %high1, i64 %a1, i64 %b1)
  ret void
}

define internal i64 @xorshift(i64 %x) {
  %s1 = shl i64 %x, 13
  %x1 = xor i64 %x, %s1
  %s2 = lshr i64 %x1, 7
  %x2 = xor i64 %x1, %s2
  %s3 = shl i64 %x2, 17
  %x3 = xor i64 %x2, %s3
  ret i64 %x3
}

define internal void @check_sse(i64 %a0, i64 %a1, i64 %b0, i64 %b1, ptr %aligned, ptr %unaligned) {
  %a.0 = insertelement <2 x i64> poison, i64 %a0, i64 0
  %a = insertelement <2 x i64> %a.0, i64 %a1, i64 1
  %b.0 = insertelement <2 x i64> poison, i64 %b0, i64 0
  %b = insertelement <2 x i64> %b.0, i64 %b1, i64 1
  %r00 = call <2 x i64> @sse00(<2 x i64> %a, <2 x i64> %b)
  call void @expect_vector(ptr @name_sse00, <2 x i64> %r00, i64 %a0, i64 %b0)
  %r01 = call <2 x i64> @sse01(<2 x i64> %a, <2 x i64> %b)
  call void @expect_vector(ptr @name_sse01, <2 x i64> %r01, i64 %a1, i64 %b0)
  %r10 = call <2 x i64> @sse10(<2 x i64> %a, <2 x i64> %b)
  call void @expect_vector(ptr @name_sse10, <2 x i64> %r10, i64 %a0, i64 %b1)
  %r11 = call <2 x i64> @sse11(<2 x i64> %a, <2 x i64> %b)
  call void @expect_vector(ptr @name_sse11, <2 x i64> %r11, i64 %a1, i64 %b1)
  store <2 x i64> %b, ptr %aligned, align 16
  %rl = call <2 x i64> @sse_load(<2 x i64> %a, ptr %aligned)
  call void @expect_vector(ptr @name_sse_load, <2 x i64> %rl, i64 %a1, i64 %b0)
  store <2 x i64> %a, ptr %aligned, align 16
  %rf = call <2 x i64> @sse_load_first(ptr %aligned, <2 x i64> %b)
  call void @expect_vector(ptr @name_sse_load_first, <2 x i64> %rf, i64 %a1, i64 %b0)
  store <2 x i64> %b, ptr %unaligned, align 1
  %ru = call <2 x i64> @sse_unaligned(<2 x i64> %a, ptr %unaligned)
  call void @expect_vector(ptr @name_sse_unaligned, <2 x i64> %ru, i64 %a1, i64 %b1)
  ret void
}

define internal void @check_avx(i64 %a0, i64 %a1, i64 %b0, i64 %b1, ptr %unaligned) {
  %a.0 = insertelement <2 x i64> poison, i64 %a0, i64 0
  %a = insertelement <2 x i64> %a.0, i64 %a1, i64 1
  %b.0 = insertelement <2 x i64> poison, i64 %b0, i64 0
  %b = insertelement <2 x i64> %b.0, i64 %b1, i64 1
  %r00 = call <2 x i64> @avx00(<2 x i64> %a, <2 x i64> %b)
  call void @expect_vector(ptr @name_avx00, <2 x i64> %r00, i64 %a0, i64 %b0)
  %r01 = call <2 x i64> @avx01(<2 x i64> %a, <2 x i64> %b)
  call void @expect_vector(ptr @name_avx01, <2 x i64> %r01, i64 %a1, i64 %b0)
  %r10 = call <2 x i64> @avx10(<2 x i64> %a, <2 x i64> %b)
  call void @expect_vector(ptr @name_avx10, <2 x i64> %r10, i64 %a0, i64 %b1)
  %r11 = call <2 x i64> @avx11(<2 x i64> %a, <2 x i64> %b)
  call void @expect_vector(ptr @name_avx11, <2 x i64> %r11, i64 %a1, i64 %b1)
  store <2 x i64> %b, ptr %unaligned, align 1
  %ru = call <2 x i64> @avx_unaligned(<2 x i64> %a, ptr %unaligned)
  call void @expect_vector(ptr @name_avx_unaligned, <2 x i64> %ru, i64 %a0, i64 %b1)
  store <2 x i64> %a, ptr %unaligned, align 1
  %rf = call <2 x i64> @avx_load_first(ptr %unaligned, <2 x i64> %b)
  call void @expect_vector(ptr @name_avx_load_first, <2 x i64> %rf, i64 %a0, i64 %b1)
  ret void
}

; Lane 0 multiplies a0/a1 with b0/b1, lane 1 a2/a3 with b2/b3.
define internal void @check_ymm(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %b0, i64 %b1, i64 %b2, i64 %b3, ptr %r, ptr %p, ptr %q) {
  store i64 %a0, ptr %p, align 1
  %p1 = getelementptr i8, ptr %p, i64 8
  store i64 %a1, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %p, i64 16
  store i64 %a2, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %p, i64 24
  store i64 %a3, ptr %p3, align 1
  store i64 %b0, ptr %q, align 1
  %q1 = getelementptr i8, ptr %q, i64 8
  store i64 %b1, ptr %q1, align 1
  %q2 = getelementptr i8, ptr %q, i64 16
  store i64 %b2, ptr %q2, align 1
  %q3 = getelementptr i8, ptr %q, i64 24
  store i64 %b3, ptr %q3, align 1
  call void @ymm00(ptr %r, ptr %p, ptr %q)
  call void @expect_lanes(ptr @name_ymm00, ptr %r, i64 %a0, i64 %b0, i64 %a2, i64 %b2)
  call void @ymm01(ptr %r, ptr %p, ptr %q)
  call void @expect_lanes(ptr @name_ymm01, ptr %r, i64 %a1, i64 %b0, i64 %a3, i64 %b2)
  call void @ymm10(ptr %r, ptr %p, ptr %q)
  call void @expect_lanes(ptr @name_ymm10, ptr %r, i64 %a0, i64 %b1, i64 %a2, i64 %b3)
  call void @ymm11(ptr %r, ptr %p, ptr %q)
  call void @expect_lanes(ptr @name_ymm11, ptr %r, i64 %a1, i64 %b1, i64 %a3, i64 %b3)
  call void @ymm_load_first(ptr %r, ptr %p, ptr %q)
  %twice0 = add i64 %b0, %b0
  %twice2 = add i64 %b2, %b2
  call void @expect_lanes(ptr @name_ymm_load_first, ptr %r, i64 %a1, i64 %twice0, i64 %a3, i64 %twice2)
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %buffer = alloca [80 x i8], align 32
  %unaligned = getelementptr i8, ptr %buffer, i64 1
  %p = getelementptr i8, ptr %buffer, i64 3
  %q = getelementptr i8, ptr %buffer, i64 37
  %result = alloca [32 x i8], align 32
  %has.group = icmp sge i32 %argc, 2
  br i1 %has.group, label %group, label %finish

group:
  %argument = getelementptr ptr, ptr %argv, i64 1
  %name = load ptr, ptr %argument
  %letter = load i8, ptr %name
  br label %loop

loop:
  %i = phi i32 [ 0, %group ], [ %i.next, %next ]
  %x = phi i64 [ 88172645463325252, %group ], [ %x8, %next ]
  %x1 = call i64 @xorshift(i64 %x)
  %x2 = call i64 @xorshift(i64 %x1)
  %x3 = call i64 @xorshift(i64 %x2)
  %x4 = call i64 @xorshift(i64 %x3)
  %x5 = call i64 @xorshift(i64 %x4)
  %x6 = call i64 @xorshift(i64 %x5)
  %x7 = call i64 @xorshift(i64 %x6)
  %x8 = call i64 @xorshift(i64 %x7)
  switch i8 %letter, label %next [
    i8 115, label %sse
    i8 97, label %avx
    i8 121, label %ymm
  ]

sse:
  call void @check_sse(i64 %x1, i64 %x2, i64 %x3, i64 %x4, ptr %buffer, ptr %unaligned)
  br label %next

avx:
  call void @check_avx(i64 %x1, i64 %x2, i64 %x3, i64 %x4, ptr %unaligned)
  br label %next

ymm:
  call void @check_ymm(i64 %x1, i64 %x2, i64 %x3, i64 %x4, i64 %x5, i64 %x6, i64 %x7, i64 %x8, ptr %result, ptr %p, ptr %q)
  br label %next

next:
  %i.next = add i32 %i, 1
  %more = icmp ult i32 %i.next, 1000
  br i1 %more, label %loop, label %finish

finish:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
