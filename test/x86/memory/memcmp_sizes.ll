; memcmp and bcmp of every size and form that expand_memcmp() expands,
; and a few it leaves as calls, for memcmp_check.ll to run against the C
; library: whether the ranges differ, three-way results and their signs,
; from SSE2 to x86-64-v3, also against a constant global (@k).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@k = constant [112 x i8] c"\08\9F9\D0j\04\9B5\CCf\FD\971\C8b\F9\93-\C4^\F5\8F)\C0Z\F1\8B%\BCV\ED\87!\B8R\E9\83\1D\B4N\E5\7F\19\B0J\E1{\15\ACF\DDw\11\A8B\D9s\0D\A4>\D5o\09\A0:\D1k\05\9C6\CDg\01\982\C9c\FA\94.\C5_\F6\90*\C1[\F2\8C&\BDW\EE\88\22\B9S\EA\84\1E\B5O\E6\80\1A\B1K\E2|\16\ADG", align 1

declare i32 @bcmp(ptr, ptr, i64)
declare i32 @memcmp(ptr, ptr, i64)

define i32 @bcmp_sse2_1(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 1)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_2(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 2)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_3(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 3)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_4(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 4)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_5(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 5)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_6(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 6)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_7(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 7)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_8(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 8)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_9(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 9)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_10(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 10)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_11(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 11)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_12(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 12)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_13(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 13)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_14(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 14)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_15(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 15)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_16(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 16)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_17(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 17)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_18(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 18)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_19(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 19)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_20(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 20)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_21(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 21)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_22(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 22)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_23(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 23)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_24(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 24)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_25(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 25)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_26(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 26)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_27(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 27)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_28(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 28)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_29(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 29)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_30(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 30)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_31(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 31)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_32(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 32)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_33(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 33)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_34(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 34)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_47(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 47)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_48(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 48)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_49(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 49)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_63(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 63)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_64(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 64)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse2_65(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 65)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_1(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 1)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_2(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 2)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_3(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 3)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_4(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 4)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_5(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 5)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_6(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 6)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_7(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 7)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_8(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 8)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_9(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 9)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_10(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 10)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_11(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 11)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_12(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 12)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_13(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 13)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_14(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 14)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_15(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 15)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_16(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 16)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_17(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 17)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_18(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 18)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_19(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 19)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_20(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 20)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_21(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 21)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_22(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 22)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_23(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 23)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_24(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 24)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_25(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 25)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_26(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 26)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_27(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 27)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_28(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 28)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_29(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 29)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_30(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 30)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_31(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 31)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_32(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 32)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_33(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 33)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_34(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 34)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_47(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 47)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_48(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 48)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_49(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 49)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_63(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 63)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_64(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 64)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_sse41_65(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 65)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_1(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 1)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_2(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 2)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_3(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 3)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_4(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 4)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_5(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 5)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_6(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 6)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_7(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 7)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_8(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 8)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_9(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 9)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_10(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 10)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_11(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 11)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_12(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 12)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_13(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 13)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_14(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 14)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_15(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 15)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_16(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 16)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_17(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 17)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_18(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 18)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_19(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 19)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_20(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 20)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_21(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 21)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_22(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 22)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_23(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 23)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_24(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 24)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_25(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 25)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_26(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 26)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_27(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 27)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_28(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 28)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_29(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 29)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_30(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 30)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_31(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 31)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_32(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 32)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_33(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 33)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_34(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 34)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_47(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 47)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_48(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 48)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_49(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 49)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_63(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 63)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_64(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 64)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_v3_65(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 65)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_eq_1(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 1)
  %c = icmp eq i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_eq_2(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 2)
  %c = icmp eq i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_eq_3(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 3)
  %c = icmp eq i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_eq_5(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 5)
  %c = icmp eq i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_eq_8(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  %c = icmp eq i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_eq_16(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 16)
  %c = icmp eq i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_eq_17(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 17)
  %c = icmp eq i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_eq_24(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 24)
  %c = icmp eq i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_eq_32(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 32)
  %c = icmp eq i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_eq_33(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 33)
  %c = icmp eq i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_raw_1(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 1)
  ret i32 %r
}

define i32 @bcmp_raw_5(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 5)
  ret i32 %r
}

define i32 @bcmp_raw_16(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 16)
  ret i32 %r
}

define i32 @bcmp_raw_24(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 24)
  ret i32 %r
}

define i32 @memcmp_sse2_1(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 1)
  ret i32 %r
}

define i32 @memcmp_sse2_2(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 2)
  ret i32 %r
}

define i32 @memcmp_sse2_3(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 3)
  ret i32 %r
}

define i32 @memcmp_sse2_4(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 4)
  ret i32 %r
}

define i32 @memcmp_sse2_5(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 5)
  ret i32 %r
}

define i32 @memcmp_sse2_6(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 6)
  ret i32 %r
}

define i32 @memcmp_sse2_7(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 7)
  ret i32 %r
}

define i32 @memcmp_sse2_8(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  ret i32 %r
}

define i32 @memcmp_sse2_9(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 9)
  ret i32 %r
}

define i32 @memcmp_sse2_10(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 10)
  ret i32 %r
}

define i32 @memcmp_sse2_11(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 11)
  ret i32 %r
}

define i32 @memcmp_sse2_12(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 12)
  ret i32 %r
}

define i32 @memcmp_sse2_13(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 13)
  ret i32 %r
}

define i32 @memcmp_sse2_14(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 14)
  ret i32 %r
}

define i32 @memcmp_sse2_15(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 15)
  ret i32 %r
}

define i32 @memcmp_sse2_16(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 16)
  ret i32 %r
}

define i32 @memcmp_sse2_17(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 17)
  ret i32 %r
}

define i32 @memcmp_v3_1(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 1)
  ret i32 %r
}

define i32 @memcmp_v3_2(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 2)
  ret i32 %r
}

define i32 @memcmp_v3_3(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 3)
  ret i32 %r
}

define i32 @memcmp_v3_4(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 4)
  ret i32 %r
}

define i32 @memcmp_v3_5(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 5)
  ret i32 %r
}

define i32 @memcmp_v3_6(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 6)
  ret i32 %r
}

define i32 @memcmp_v3_7(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 7)
  ret i32 %r
}

define i32 @memcmp_v3_8(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  ret i32 %r
}

define i32 @memcmp_v3_9(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 9)
  ret i32 %r
}

define i32 @memcmp_v3_10(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 10)
  ret i32 %r
}

define i32 @memcmp_v3_11(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 11)
  ret i32 %r
}

define i32 @memcmp_v3_12(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 12)
  ret i32 %r
}

define i32 @memcmp_v3_13(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 13)
  ret i32 %r
}

define i32 @memcmp_v3_14(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 14)
  ret i32 %r
}

define i32 @memcmp_v3_15(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 15)
  ret i32 %r
}

define i32 @memcmp_v3_16(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 16)
  ret i32 %r
}

define i32 @memcmp_v3_17(ptr %a, ptr %b) #2 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 17)
  ret i32 %r
}

define i32 @memcmp_lt_1(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 1)
  %c = icmp slt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_lt_2(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 2)
  %c = icmp slt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_lt_3(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 3)
  %c = icmp slt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_lt_4(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 4)
  %c = icmp slt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_lt_8(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  %c = icmp slt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_lt_12(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 12)
  %c = icmp slt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_lt_16(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 16)
  %c = icmp slt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_gt_1(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 1)
  %c = icmp sgt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_gt_2(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 2)
  %c = icmp sgt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_gt_3(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 3)
  %c = icmp sgt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_gt_4(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 4)
  %c = icmp sgt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_gt_8(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  %c = icmp sgt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_gt_12(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 12)
  %c = icmp sgt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_gt_16(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 16)
  %c = icmp sgt i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_le_1(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 1)
  %c = icmp slt i32 %r, 1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_le_2(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 2)
  %c = icmp slt i32 %r, 1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_le_3(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 3)
  %c = icmp slt i32 %r, 1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_le_4(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 4)
  %c = icmp slt i32 %r, 1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_le_8(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  %c = icmp slt i32 %r, 1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_le_12(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 12)
  %c = icmp slt i32 %r, 1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_le_16(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 16)
  %c = icmp slt i32 %r, 1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_ge_1(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 1)
  %c = icmp sgt i32 %r, -1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_ge_2(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 2)
  %c = icmp sgt i32 %r, -1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_ge_3(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 3)
  %c = icmp sgt i32 %r, -1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_ge_4(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 4)
  %c = icmp sgt i32 %r, -1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_ge_8(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  %c = icmp sgt i32 %r, -1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_ge_12(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 12)
  %c = icmp sgt i32 %r, -1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_ge_16(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 16)
  %c = icmp sgt i32 %r, -1
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_sign_1(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 1)
  %s = lshr i32 %r, 31
  ret i32 %s
}

define i32 @memcmp_sign_2(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 2)
  %s = lshr i32 %r, 31
  ret i32 %s
}

define i32 @memcmp_sign_3(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 3)
  %s = lshr i32 %r, 31
  ret i32 %s
}

define i32 @memcmp_sign_4(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 4)
  %s = lshr i32 %r, 31
  ret i32 %s
}

define i32 @memcmp_sign_8(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  %s = lshr i32 %r, 31
  ret i32 %s
}

define i32 @memcmp_sign_12(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 12)
  %s = lshr i32 %r, 31
  ret i32 %s
}

define i32 @memcmp_sign_16(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 16)
  %s = lshr i32 %r, 31
  ret i32 %s
}

define i32 @bcmp_k_3(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr @k, i64 3)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_k_3(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr @k, i64 3)
  ret i32 %r
}

define i32 @bcmp_k_5(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr @k, i64 5)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_k_5(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr @k, i64 5)
  ret i32 %r
}

define i32 @bcmp_k_8(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr @k, i64 8)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_k_8(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr @k, i64 8)
  ret i32 %r
}

define i32 @bcmp_k_12(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr @k, i64 12)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_k_12(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr @k, i64 12)
  ret i32 %r
}

define i32 @bcmp_k_16(ptr %a, ptr %b) #0 {
  %r = call i32 @bcmp(ptr %a, ptr @k, i64 16)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @memcmp_k_16(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr @k, i64 16)
  ret i32 %r
}

define i32 @bcmp_k_24(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr @k, i64 24)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_k_32(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr @k, i64 32)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

define i32 @bcmp_k_33(ptr %a, ptr %b) #2 {
  %r = call i32 @bcmp(ptr %a, ptr @k, i64 33)
  %c = icmp ne i32 %r, 0
  %z = zext i1 %c to i32
  ret i32 %z
}

attributes #0 = { nounwind "target-cpu"="x86-64" }
attributes #1 = { nounwind "target-cpu"="x86-64" "target-features"="+sse4.1" }
attributes #2 = { nounwind "target-cpu"="x86-64-v3" }
