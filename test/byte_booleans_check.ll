; Runs the functions of byte_booleans.ll on every combination of their
; cases, NaN among them, against results worked out beforehand: a failed
; check prints its number, and the exit status counts the failures.
; Generated; each check is a call and a comparison with a constant.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"
@g = global i8 0

declare i32 @printf(ptr, ...)
declare i32 @all_set(ptr, ptr, ptr, ptr)
declare i64 @either_negative(i64, i64, i64, i64)
declare i64 @exactly_one_zero(i64, i64, i64, i64)
declare i32 @differ_not(i32, i32, i32)
declare i32 @ordered_and_positive(double, i32)
declare i32 @returned(ptr, ptr)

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
  %r1 = call i32 @all_set(ptr null, ptr null, ptr null, ptr null)
  %c1 = icmp eq i32 %r1, 0
  %f1 = call i32 @check(i32 1, i1 %c1, i32 0)
  %r2 = call i32 @all_set(ptr null, ptr null, ptr null, ptr @g)
  %c2 = icmp eq i32 %r2, 0
  %f2 = call i32 @check(i32 2, i1 %c2, i32 %f1)
  %r3 = call i32 @all_set(ptr null, ptr null, ptr @g, ptr null)
  %c3 = icmp eq i32 %r3, 0
  %f3 = call i32 @check(i32 3, i1 %c3, i32 %f2)
  %r4 = call i32 @all_set(ptr null, ptr null, ptr @g, ptr @g)
  %c4 = icmp eq i32 %r4, 0
  %f4 = call i32 @check(i32 4, i1 %c4, i32 %f3)
  %r5 = call i32 @all_set(ptr null, ptr @g, ptr null, ptr null)
  %c5 = icmp eq i32 %r5, 0
  %f5 = call i32 @check(i32 5, i1 %c5, i32 %f4)
  %r6 = call i32 @all_set(ptr null, ptr @g, ptr null, ptr @g)
  %c6 = icmp eq i32 %r6, 0
  %f6 = call i32 @check(i32 6, i1 %c6, i32 %f5)
  %r7 = call i32 @all_set(ptr null, ptr @g, ptr @g, ptr null)
  %c7 = icmp eq i32 %r7, 0
  %f7 = call i32 @check(i32 7, i1 %c7, i32 %f6)
  %r8 = call i32 @all_set(ptr null, ptr @g, ptr @g, ptr @g)
  %c8 = icmp eq i32 %r8, 0
  %f8 = call i32 @check(i32 8, i1 %c8, i32 %f7)
  %r9 = call i32 @all_set(ptr @g, ptr null, ptr null, ptr null)
  %c9 = icmp eq i32 %r9, 0
  %f9 = call i32 @check(i32 9, i1 %c9, i32 %f8)
  %r10 = call i32 @all_set(ptr @g, ptr null, ptr null, ptr @g)
  %c10 = icmp eq i32 %r10, 0
  %f10 = call i32 @check(i32 10, i1 %c10, i32 %f9)
  %r11 = call i32 @all_set(ptr @g, ptr null, ptr @g, ptr null)
  %c11 = icmp eq i32 %r11, 0
  %f11 = call i32 @check(i32 11, i1 %c11, i32 %f10)
  %r12 = call i32 @all_set(ptr @g, ptr null, ptr @g, ptr @g)
  %c12 = icmp eq i32 %r12, 0
  %f12 = call i32 @check(i32 12, i1 %c12, i32 %f11)
  %r13 = call i32 @all_set(ptr @g, ptr @g, ptr null, ptr null)
  %c13 = icmp eq i32 %r13, 0
  %f13 = call i32 @check(i32 13, i1 %c13, i32 %f12)
  %r14 = call i32 @all_set(ptr @g, ptr @g, ptr null, ptr @g)
  %c14 = icmp eq i32 %r14, 0
  %f14 = call i32 @check(i32 14, i1 %c14, i32 %f13)
  %r15 = call i32 @all_set(ptr @g, ptr @g, ptr @g, ptr null)
  %c15 = icmp eq i32 %r15, 0
  %f15 = call i32 @check(i32 15, i1 %c15, i32 %f14)
  %r16 = call i32 @all_set(ptr @g, ptr @g, ptr @g, ptr @g)
  %c16 = icmp eq i32 %r16, 1
  %f16 = call i32 @check(i32 16, i1 %c16, i32 %f15)
  %r17 = call i64 @either_negative(i64 -5, i64 -5, i64 11, i64 22)
  %c17 = icmp eq i64 %r17, 11
  %f17 = call i32 @check(i32 17, i1 %c17, i32 %f16)
  %r18 = call i64 @exactly_one_zero(i64 -5, i64 -5, i64 11, i64 22)
  %c18 = icmp eq i64 %r18, 22
  %f18 = call i32 @check(i32 18, i1 %c18, i32 %f17)
  %r19 = call i64 @either_negative(i64 -5, i64 0, i64 11, i64 22)
  %c19 = icmp eq i64 %r19, 11
  %f19 = call i32 @check(i32 19, i1 %c19, i32 %f18)
  %r20 = call i64 @exactly_one_zero(i64 -5, i64 0, i64 11, i64 22)
  %c20 = icmp eq i64 %r20, 11
  %f20 = call i32 @check(i32 20, i1 %c20, i32 %f19)
  %r21 = call i64 @either_negative(i64 -5, i64 3, i64 11, i64 22)
  %c21 = icmp eq i64 %r21, 11
  %f21 = call i32 @check(i32 21, i1 %c21, i32 %f20)
  %r22 = call i64 @exactly_one_zero(i64 -5, i64 3, i64 11, i64 22)
  %c22 = icmp eq i64 %r22, 22
  %f22 = call i32 @check(i32 22, i1 %c22, i32 %f21)
  %r23 = call i64 @either_negative(i64 0, i64 -5, i64 11, i64 22)
  %c23 = icmp eq i64 %r23, 11
  %f23 = call i32 @check(i32 23, i1 %c23, i32 %f22)
  %r24 = call i64 @exactly_one_zero(i64 0, i64 -5, i64 11, i64 22)
  %c24 = icmp eq i64 %r24, 11
  %f24 = call i32 @check(i32 24, i1 %c24, i32 %f23)
  %r25 = call i64 @either_negative(i64 0, i64 0, i64 11, i64 22)
  %c25 = icmp eq i64 %r25, 22
  %f25 = call i32 @check(i32 25, i1 %c25, i32 %f24)
  %r26 = call i64 @exactly_one_zero(i64 0, i64 0, i64 11, i64 22)
  %c26 = icmp eq i64 %r26, 22
  %f26 = call i32 @check(i32 26, i1 %c26, i32 %f25)
  %r27 = call i64 @either_negative(i64 0, i64 3, i64 11, i64 22)
  %c27 = icmp eq i64 %r27, 22
  %f27 = call i32 @check(i32 27, i1 %c27, i32 %f26)
  %r28 = call i64 @exactly_one_zero(i64 0, i64 3, i64 11, i64 22)
  %c28 = icmp eq i64 %r28, 11
  %f28 = call i32 @check(i32 28, i1 %c28, i32 %f27)
  %r29 = call i64 @either_negative(i64 3, i64 -5, i64 11, i64 22)
  %c29 = icmp eq i64 %r29, 11
  %f29 = call i32 @check(i32 29, i1 %c29, i32 %f28)
  %r30 = call i64 @exactly_one_zero(i64 3, i64 -5, i64 11, i64 22)
  %c30 = icmp eq i64 %r30, 22
  %f30 = call i32 @check(i32 30, i1 %c30, i32 %f29)
  %r31 = call i64 @either_negative(i64 3, i64 0, i64 11, i64 22)
  %c31 = icmp eq i64 %r31, 22
  %f31 = call i32 @check(i32 31, i1 %c31, i32 %f30)
  %r32 = call i64 @exactly_one_zero(i64 3, i64 0, i64 11, i64 22)
  %c32 = icmp eq i64 %r32, 11
  %f32 = call i32 @check(i32 32, i1 %c32, i32 %f31)
  %r33 = call i64 @either_negative(i64 3, i64 3, i64 11, i64 22)
  %c33 = icmp eq i64 %r33, 22
  %f33 = call i32 @check(i32 33, i1 %c33, i32 %f32)
  %r34 = call i64 @exactly_one_zero(i64 3, i64 3, i64 11, i64 22)
  %c34 = icmp eq i64 %r34, 22
  %f34 = call i32 @check(i32 34, i1 %c34, i32 %f33)
  %r35 = call i32 @differ_not(i32 0, i32 0, i32 4)
  %c35 = icmp eq i32 %r35, 7
  %f35 = call i32 @check(i32 35, i1 %c35, i32 %f34)
  %r36 = call i32 @differ_not(i32 0, i32 0, i32 -2)
  %c36 = icmp eq i32 %r36, 7
  %f36 = call i32 @check(i32 36, i1 %c36, i32 %f35)
  %r37 = call i32 @differ_not(i32 0, i32 5, i32 4)
  %c37 = icmp eq i32 %r37, 9
  %f37 = call i32 @check(i32 37, i1 %c37, i32 %f36)
  %r38 = call i32 @differ_not(i32 0, i32 5, i32 -2)
  %c38 = icmp eq i32 %r38, 7
  %f38 = call i32 @check(i32 38, i1 %c38, i32 %f37)
  %r39 = call i32 @differ_not(i32 0, i32 -1, i32 4)
  %c39 = icmp eq i32 %r39, 9
  %f39 = call i32 @check(i32 39, i1 %c39, i32 %f38)
  %r40 = call i32 @differ_not(i32 0, i32 -1, i32 -2)
  %c40 = icmp eq i32 %r40, 9
  %f40 = call i32 @check(i32 40, i1 %c40, i32 %f39)
  %r41 = call i32 @differ_not(i32 5, i32 0, i32 4)
  %c41 = icmp eq i32 %r41, 9
  %f41 = call i32 @check(i32 41, i1 %c41, i32 %f40)
  %r42 = call i32 @differ_not(i32 5, i32 0, i32 -2)
  %c42 = icmp eq i32 %r42, 7
  %f42 = call i32 @check(i32 42, i1 %c42, i32 %f41)
  %r43 = call i32 @differ_not(i32 5, i32 5, i32 4)
  %c43 = icmp eq i32 %r43, 7
  %f43 = call i32 @check(i32 43, i1 %c43, i32 %f42)
  %r44 = call i32 @differ_not(i32 5, i32 5, i32 -2)
  %c44 = icmp eq i32 %r44, 7
  %f44 = call i32 @check(i32 44, i1 %c44, i32 %f43)
  %r45 = call i32 @differ_not(i32 5, i32 -1, i32 4)
  %c45 = icmp eq i32 %r45, 7
  %f45 = call i32 @check(i32 45, i1 %c45, i32 %f44)
  %r46 = call i32 @differ_not(i32 5, i32 -1, i32 -2)
  %c46 = icmp eq i32 %r46, 9
  %f46 = call i32 @check(i32 46, i1 %c46, i32 %f45)
  %r47 = call i32 @differ_not(i32 -1, i32 0, i32 4)
  %c47 = icmp eq i32 %r47, 9
  %f47 = call i32 @check(i32 47, i1 %c47, i32 %f46)
  %r48 = call i32 @differ_not(i32 -1, i32 0, i32 -2)
  %c48 = icmp eq i32 %r48, 9
  %f48 = call i32 @check(i32 48, i1 %c48, i32 %f47)
  %r49 = call i32 @differ_not(i32 -1, i32 5, i32 4)
  %c49 = icmp eq i32 %r49, 7
  %f49 = call i32 @check(i32 49, i1 %c49, i32 %f48)
  %r50 = call i32 @differ_not(i32 -1, i32 5, i32 -2)
  %c50 = icmp eq i32 %r50, 9
  %f50 = call i32 @check(i32 50, i1 %c50, i32 %f49)
  %r51 = call i32 @differ_not(i32 -1, i32 -1, i32 4)
  %c51 = icmp eq i32 %r51, 7
  %f51 = call i32 @check(i32 51, i1 %c51, i32 %f50)
  %r52 = call i32 @differ_not(i32 -1, i32 -1, i32 -2)
  %c52 = icmp eq i32 %r52, 7
  %f52 = call i32 @check(i32 52, i1 %c52, i32 %f51)
  %r53 = call i32 @ordered_and_positive(double 0x3FF8000000000000, i32 3)
  %c53 = icmp eq i32 %r53, 1
  %f53 = call i32 @check(i32 53, i1 %c53, i32 %f52)
  %r54 = call i32 @ordered_and_positive(double 0x3FF8000000000000, i32 0)
  %c54 = icmp eq i32 %r54, 0
  %f54 = call i32 @check(i32 54, i1 %c54, i32 %f53)
  %r55 = call i32 @ordered_and_positive(double 0x3FF8000000000000, i32 -3)
  %c55 = icmp eq i32 %r55, 0
  %f55 = call i32 @check(i32 55, i1 %c55, i32 %f54)
  %r56 = call i32 @ordered_and_positive(double 0x0000000000000000, i32 3)
  %c56 = icmp eq i32 %r56, 0
  %f56 = call i32 @check(i32 56, i1 %c56, i32 %f55)
  %r57 = call i32 @ordered_and_positive(double 0x0000000000000000, i32 0)
  %c57 = icmp eq i32 %r57, 0
  %f57 = call i32 @check(i32 57, i1 %c57, i32 %f56)
  %r58 = call i32 @ordered_and_positive(double 0x0000000000000000, i32 -3)
  %c58 = icmp eq i32 %r58, 0
  %f58 = call i32 @check(i32 58, i1 %c58, i32 %f57)
  %r59 = call i32 @ordered_and_positive(double 0xC000000000000000, i32 3)
  %c59 = icmp eq i32 %r59, 0
  %f59 = call i32 @check(i32 59, i1 %c59, i32 %f58)
  %r60 = call i32 @ordered_and_positive(double 0xC000000000000000, i32 0)
  %c60 = icmp eq i32 %r60, 0
  %f60 = call i32 @check(i32 60, i1 %c60, i32 %f59)
  %r61 = call i32 @ordered_and_positive(double 0xC000000000000000, i32 -3)
  %c61 = icmp eq i32 %r61, 0
  %f61 = call i32 @check(i32 61, i1 %c61, i32 %f60)
  %r62 = call i32 @ordered_and_positive(double 0x7FF8000000000000, i32 3)
  %c62 = icmp eq i32 %r62, 0
  %f62 = call i32 @check(i32 62, i1 %c62, i32 %f61)
  %r63 = call i32 @ordered_and_positive(double 0x7FF8000000000000, i32 0)
  %c63 = icmp eq i32 %r63, 0
  %f63 = call i32 @check(i32 63, i1 %c63, i32 %f62)
  %r64 = call i32 @ordered_and_positive(double 0x7FF8000000000000, i32 -3)
  %c64 = icmp eq i32 %r64, 0
  %f64 = call i32 @check(i32 64, i1 %c64, i32 %f63)
  %r65 = call i32 @ordered_and_positive(double 0x7FF0000000000000, i32 3)
  %c65 = icmp eq i32 %r65, 1
  %f65 = call i32 @check(i32 65, i1 %c65, i32 %f64)
  %r66 = call i32 @ordered_and_positive(double 0x7FF0000000000000, i32 0)
  %c66 = icmp eq i32 %r66, 0
  %f66 = call i32 @check(i32 66, i1 %c66, i32 %f65)
  %r67 = call i32 @ordered_and_positive(double 0x7FF0000000000000, i32 -3)
  %c67 = icmp eq i32 %r67, 0
  %f67 = call i32 @check(i32 67, i1 %c67, i32 %f66)
  %r68 = call i32 @returned(ptr null, ptr null)
  %c68 = icmp eq i32 %r68, 0
  %f68 = call i32 @check(i32 68, i1 %c68, i32 %f67)
  %r69 = call i32 @returned(ptr null, ptr @g)
  %c69 = icmp eq i32 %r69, 0
  %f69 = call i32 @check(i32 69, i1 %c69, i32 %f68)
  %r70 = call i32 @returned(ptr @g, ptr null)
  %c70 = icmp eq i32 %r70, 0
  %f70 = call i32 @check(i32 70, i1 %c70, i32 %f69)
  %r71 = call i32 @returned(ptr @g, ptr @g)
  %c71 = icmp eq i32 %r71, 1
  %f71 = call i32 @check(i32 71, i1 %c71, i32 %f70)
  ret i32 %f71
}
