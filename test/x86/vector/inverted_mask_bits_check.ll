; Runs the functions of inverted_mask_bits.ll (cg.inverted_mask_bits.t) on
; fixed inputs, generated with their expected results. A failed check prints
; its number; the exit status counts the failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
declare i32 @printf(ptr, ...)

declare i64 @first_outside(ptr, i64)
declare i16 @ne_bits_16i8(ptr, ptr)
declare i32 @ne_count_4i32(ptr, ptr)
declare i32 @ne_bits_32i8(ptr, ptr)

@format = private constant [17 x i8] c"check %d failed\0A\00"
@hay0 = private constant [64 x i8] c"\78\0A\09\0D\20\20\20\0A\20\09\20\20\0D\0D\20\09\20\0D\20\20\09\20\0D\20\09\20\09\0A\0D\09\20\0A\09\20\09\0A\20\20\20\09\0D\0D\0A\0D\0D\0A\0A\09\09\09\20\0A\0D\0A\0D\0A\20\20\0D\09\0A\09\0D\0D"
@hay1 = private constant [64 x i8] c"\20\20\0A\0A\0A\78\0D\0D\20\20\0A\0D\20\20\0A\0D\0A\0D\0A\20\0D\0A\09\20\0D\20\09\0A\09\09\0D\0D\0D\20\09\0D\0D\0A\09\0D\0A\0D\0A\0D\09\09\20\09\09\09\09\20\0D\09\0A\0A\20\09\0D\0A\0A\09\20\0D"
@hay2 = private constant [64 x i8] c"\0D\0D\0D\0D\20\0D\0D\20\09\20\09\0D\09\20\0A\78\20\20\20\09\20\0A\20\20\09\0D\09\0A\0A\0A\0D\20\20\0D\0D\0D\0D\0A\20\09\20\0A\0A\0D\09\20\09\0A\09\20\0A\20\0A\0A\09\0A\09\0A\09\09\09\0D\09\09"
@hay3 = private constant [64 x i8] c"\0D\0A\20\20\0A\0D\0A\09\0A\0D\0A\0A\20\09\20\09\78\0D\09\0A\09\0D\20\0D\0A\20\20\0D\09\0D\09\0D\0A\20\0D\0D\0D\20\09\09\09\20\09\0D\09\0D\0A\09\09\20\20\20\09\0D\09\09\20\0A\09\0A\09\0A\0A\0D"
@hay4 = private constant [64 x i8] c"\09\20\0A\0D\0D\09\09\20\0D\09\20\09\09\09\0D\20\20\78\0A\0D\20\20\09\09\0A\20\20\0D\20\20\0D\0A\09\0A\0D\0D\09\0A\09\0D\09\0D\20\0D\0D\0A\20\09\0D\20\09\0A\20\09\0A\09\0A\09\0D\09\20\0D\0D\09"
@hay5 = private constant [64 x i8] c"\09\09\0D\0D\0A\0D\09\0A\0A\20\0A\20\0A\0D\0D\20\0D\0A\0A\20\20\09\20\20\0A\0A\20\09\0A\09\0D\0A\0D\78\09\0D\0A\20\0A\20\09\0D\20\0A\20\20\0A\20\09\20\0A\20\0D\20\0A\0D\0A\09\20\09\20\09\0A\20"
@hay6 = private constant [64 x i8] c"\09\09\0A\0A\09\0A\0D\09\0A\0A\20\0A\20\20\20\09\0D\09\0D\20\0D\0D\0D\0A\09\09\0A\09\09\0D\0A\20\09\20\20\0A\0D\09\20\20\0D\0A\09\0A\20\0D\09\09\0A\0D\20\0A\0A\0A\0A\09\20\0A\09\0A\09\20\0A\78"
@hayws = private constant [64 x i8] c"\0D\20\0D\0A\09\09\20\20\0A\20\09\0D\20\0D\20\0A\0A\09\20\09\0D\0A\0D\09\0A\09\20\0D\09\20\09\20\20\20\09\0A\20\0D\0D\20\20\09\0D\0A\20\0D\20\20\20\0D\0A\20\0A\09\09\09\0D\0D\0D\20\0D\0A\20\09"
@haymix = private constant [64 x i8] c"\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\40\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20\20"
@a16 = private constant [16 x i8] c"\00\01\02\02\02\01\00\03\00\03\02\00\01\03\02\02"
@b16 = private constant [16 x i8] c"\03\03\03\00\01\02\00\03\00\02\03\00\03\02\03\01"
@a32 = private constant [32 x i8] c"\01\00\00\01\02\02\01\02\00\02\01\03\03\03\00\01\00\03\03\03\02\01\03\02\03\02\00\02\00\02\02\03"
@b32 = private constant [32 x i8] c"\00\01\00\02\02\02\00\03\03\00\02\03\02\00\02\00\00\02\01\01\02\03\02\01\02\03\00\03\01\00\00\03"
@c4a = private constant [4 x i32] [i32 1, i32 2, i32 3, i32 4]
@c4b = private constant [4 x i32] [i32 1, i32 0, i32 3, i32 0]
@c4c = private constant [4 x i32] [i32 5, i32 6, i32 7, i32 8]

define internal i32 @check(i32 %number, i64 %actual, i64 %expected) {
  %same = icmp eq i64 %actual, %expected
  br i1 %same, label %ok, label %failed
ok:
  ret i32 0
failed:
  call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  ret i32 1
}

define i32 @main() {
  %v0 = call i64 @first_outside(ptr @hay0, i64 64)
  %r0 = call i32 @check(i32 0, i64 %v0, i64 0)
  %s0 = add i32 0, %r0
  %v1 = call i64 @first_outside(ptr @hay1, i64 64)
  %r1 = call i32 @check(i32 1, i64 %v1, i64 5)
  %s1 = add i32 %s0, %r1
  %v2 = call i64 @first_outside(ptr @hay2, i64 64)
  %r2 = call i32 @check(i32 2, i64 %v2, i64 15)
  %s2 = add i32 %s1, %r2
  %v3 = call i64 @first_outside(ptr @hay3, i64 64)
  %r3 = call i32 @check(i32 3, i64 %v3, i64 16)
  %s3 = add i32 %s2, %r3
  %v4 = call i64 @first_outside(ptr @hay4, i64 64)
  %r4 = call i32 @check(i32 4, i64 %v4, i64 17)
  %s4 = add i32 %s3, %r4
  %v5 = call i64 @first_outside(ptr @hay5, i64 64)
  %r5 = call i32 @check(i32 5, i64 %v5, i64 33)
  %s5 = add i32 %s4, %r5
  %v6 = call i64 @first_outside(ptr @hay6, i64 64)
  %r6 = call i32 @check(i32 6, i64 %v6, i64 63)
  %s6 = add i32 %s5, %r6
  %v7 = call i64 @first_outside(ptr @hayws, i64 64)
  %r7 = call i32 @check(i32 7, i64 %v7, i64 64)
  %s7 = add i32 %s6, %r7
  %v8 = call i64 @first_outside(ptr @hayws, i64 0)
  %r8 = call i32 @check(i32 8, i64 %v8, i64 0)
  %s8 = add i32 %s7, %r8
  %v9 = call i64 @first_outside(ptr @haymix, i64 64)
  %r9 = call i32 @check(i32 9, i64 %v9, i64 20)
  %s9 = add i32 %s8, %r9
  %m10 = call i16 @ne_bits_16i8(ptr @a16, ptr @b16)
  %v10 = zext i16 %m10 to i64
  %r10 = call i32 @check(i32 10, i64 %v10, i64 63039)
  %s10 = add i32 %s9, %r10
  %m11 = call i16 @ne_bits_16i8(ptr @a16, ptr @a16)
  %v11 = zext i16 %m11 to i64
  %r11 = call i32 @check(i32 11, i64 %v11, i64 0)
  %s11 = add i32 %s10, %r11
  %m12 = call i32 @ne_count_4i32(ptr @c4a, ptr @c4b)
  %v12 = zext i32 %m12 to i64
  %r12 = call i32 @check(i32 12, i64 %v12, i64 2)
  %s12 = add i32 %s11, %r12
  %m13 = call i32 @ne_count_4i32(ptr @c4a, ptr @c4a)
  %v13 = zext i32 %m13 to i64
  %r13 = call i32 @check(i32 13, i64 %v13, i64 0)
  %s13 = add i32 %s12, %r13
  %m14 = call i32 @ne_count_4i32(ptr @c4a, ptr @c4c)
  %v14 = zext i32 %m14 to i64
  %r14 = call i32 @check(i32 14, i64 %v14, i64 100)
  %s14 = add i32 %s13, %r14
  %m15 = call i32 @ne_bits_32i8(ptr @a32, ptr @b32)
  %v15 = zext i32 %m15 to i64
  %r15 = call i32 @check(i32 15, i64 %v15, i64 2079258571)
  %s15 = add i32 %s14, %r15
  ret i32 %s15
}
