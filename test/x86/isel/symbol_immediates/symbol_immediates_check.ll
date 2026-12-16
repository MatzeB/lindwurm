; Runs symbol_immediates.ll linked without PIE, so that the linker resolves
; the immediates to addresses of the low 2 GB.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@g = external global [100 x i8]
@alias = external global i8
@big = external global [16777300 x i8]
@preempted = global i8 0
@slot = internal global [2 x ptr] zeroinitializer
@passed = internal global ptr null
@called = internal global i32 0

declare i1 @is_g(ptr)
declare i1 @below_g8(ptr)
declare i1 @holds_alias(ptr)
declare i1 @is_absent(ptr)
declare i1 @last_offset(ptr)
declare i1 @far_offset(ptr)
declare i1 @negative_offset(ptr)
declare i1 @is_preempted(ptr)
declare i1 @is_tls(ptr)
declare i1 @low_half(i32)
declare i1 @shares_bits(i64)
declare void @put(ptr)
declare void @put_release(ptr)
declare void @pass()
declare void @dispatch(ptr, ptr)
declare i32 @twice(ptr)
declare i32 @puts(ptr)

define void @seven(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, ptr %p) {
  store ptr %p, ptr @passed
  ret void
}

define void @first(ptr %a) {
  store i32 1, ptr %a
  ret void
}

define void @second(ptr %a) {
  store i32 2, ptr %a
  ret void
}

define internal void @third(ptr %a) {
  store i32 3, ptr %a
  ret void
}

define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
bad:
  %r = call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}

@n0 = private constant [10 x i8] c"is_g at g\00"
@n1 = private constant [15 x i8] c"is_g next to g\00"
@n2 = private constant [10 x i8] c"is_g null\00"
@n3 = private constant [23 x i8] c"is_g in the upper half\00"
@n4 = private constant [14 x i8] c"below_g8 at 7\00"
@n5 = private constant [14 x i8] c"below_g8 at 8\00"
@n6 = private constant [12 x i8] c"holds_alias\00"
@n7 = private constant [23 x i8] c"holds_alias of another\00"
@n8 = private constant [15 x i8] c"absent is null\00"
@n9 = private constant [16 x i8] c"absent is not g\00"
@n10 = private constant [12 x i8] c"last_offset\00"
@n11 = private constant [18 x i8] c"last_offset below\00"
@n12 = private constant [11 x i8] c"far_offset\00"
@n13 = private constant [17 x i8] c"far_offset below\00"
@n14 = private constant [16 x i8] c"negative_offset\00"
@n15 = private constant [21 x i8] c"negative_offset at g\00"
@n16 = private constant [13 x i8] c"is_preempted\00"
@n17 = private constant [18 x i8] c"is_preempted at g\00"
@n18 = private constant [12 x i8] c"is_tls at g\00"
@n19 = private constant [9 x i8] c"low_half\00"
@n20 = private constant [14 x i8] c"low_half zero\00"
@n21 = private constant [24 x i8] c"shares_bits with itself\00"
@n22 = private constant [22 x i8] c"shares_bits with none\00"
@n23 = private constant [4 x i8] c"put\00"
@n24 = private constant [19 x i8] c"put with an offset\00"
@n25 = private constant [12 x i8] c"put_release\00"
@n26 = private constant [5 x i8] c"pass\00"
@n27 = private constant [18 x i8] c"dispatch to first\00"
@n28 = private constant [19 x i8] c"dispatch to second\00"
@n29 = private constant [18 x i8] c"dispatch to third\00"
@n30 = private constant [11 x i8] c"twice at g\00"
@n31 = private constant [16 x i8] c"twice next to g\00"

define i32 @main() {
  %v0 = call i1 @is_g(ptr @g)
  %r0 = call i32 @check(i1 %v0, ptr @n0)
  %v1 = call i1 @is_g(ptr getelementptr (i8, ptr @g, i64 1))
  %v1n = xor i1 %v1, true
  %r1 = call i32 @check(i1 %v1n, ptr @n1)
  %v2 = call i1 @is_g(ptr null)
  %v2n = xor i1 %v2, true
  %r2 = call i32 @check(i1 %v2n, ptr @n2)
  %v3 = call i1 @is_g(ptr getelementptr (i8, ptr @g, i64 4294967296))
  %v3n = xor i1 %v3, true
  %r3 = call i32 @check(i1 %v3n, ptr @n3)
  %v4 = call i1 @below_g8(ptr getelementptr (i8, ptr @g, i64 7))
  %r4 = call i32 @check(i1 %v4, ptr @n4)
  %v5 = call i1 @below_g8(ptr getelementptr (i8, ptr @g, i64 8))
  %v5n = xor i1 %v5, true
  %r5 = call i32 @check(i1 %v5n, ptr @n5)
  store ptr @alias, ptr @slot
  %v6 = call i1 @holds_alias(ptr @slot)
  %r6 = call i32 @check(i1 %v6, ptr @n6)
  store ptr @big, ptr @slot
  %v7 = call i1 @holds_alias(ptr @slot)
  %v7n = xor i1 %v7, true
  %r7 = call i32 @check(i1 %v7n, ptr @n7)
  %v8 = call i1 @is_absent(ptr null)
  %r8 = call i32 @check(i1 %v8, ptr @n8)
  %v9 = call i1 @is_absent(ptr @g)
  %v9n = xor i1 %v9, true
  %r9 = call i32 @check(i1 %v9n, ptr @n9)
  %v10 = call i1 @last_offset(ptr getelementptr (i8, ptr @big, i64 16777215))
  %r10 = call i32 @check(i1 %v10, ptr @n10)
  %v11 = call i1 @last_offset(ptr getelementptr (i8, ptr @big, i64 16777214))
  %v11n = xor i1 %v11, true
  %r11 = call i32 @check(i1 %v11n, ptr @n11)
  %v12 = call i1 @far_offset(ptr getelementptr (i8, ptr @big, i64 16777216))
  %r12 = call i32 @check(i1 %v12, ptr @n12)
  %v13 = call i1 @far_offset(ptr getelementptr (i8, ptr @big, i64 16777215))
  %v13n = xor i1 %v13, true
  %r13 = call i32 @check(i1 %v13n, ptr @n13)
  %v14 = call i1 @negative_offset(ptr getelementptr (i8, ptr @g, i64 -8))
  %r14 = call i32 @check(i1 %v14, ptr @n14)
  %v15 = call i1 @negative_offset(ptr @g)
  %v15n = xor i1 %v15, true
  %r15 = call i32 @check(i1 %v15n, ptr @n15)
  %v16 = call i1 @is_preempted(ptr @preempted)
  %r16 = call i32 @check(i1 %v16, ptr @n16)
  %v17 = call i1 @is_preempted(ptr @g)
  %v17n = xor i1 %v17, true
  %r17 = call i32 @check(i1 %v17n, ptr @n17)
  %v18 = call i1 @is_tls(ptr @g)
  %v18n = xor i1 %v18, true
  %r18 = call i32 @check(i1 %v18n, ptr @n18)
  %v19 = call i1 @low_half(i32 ptrtoint (ptr @g to i32))
  %r19 = call i32 @check(i1 %v19, ptr @n19)
  %v20 = call i1 @low_half(i32 0)
  %v20n = xor i1 %v20, true
  %r20 = call i32 @check(i1 %v20n, ptr @n20)
  %v21 = call i1 @shares_bits(i64 ptrtoint (ptr @g to i64))
  %v21n = xor i1 %v21, true
  %r21 = call i32 @check(i1 %v21n, ptr @n21)
  %v22 = call i1 @shares_bits(i64 xor (i64 ptrtoint (ptr @g to i64), i64 -1))
  %r22 = call i32 @check(i1 %v22, ptr @n22)
  call void @put(ptr @slot)
  %l23 = load ptr, ptr @slot
  %v23 = icmp eq ptr %l23, @g
  %r23 = call i32 @check(i1 %v23, ptr @n23)
  %l24 = load ptr, ptr getelementptr (i8, ptr @slot, i64 8)
  %v24 = icmp eq ptr %l24, getelementptr (i8, ptr @g, i64 8)
  %r24 = call i32 @check(i1 %v24, ptr @n24)
  store ptr null, ptr @slot
  call void @put_release(ptr @slot)
  %l25 = load ptr, ptr @slot
  %v25 = icmp eq ptr %l25, @g
  %r25 = call i32 @check(i1 %v25, ptr @n25)
  call void @pass()
  %l26 = load ptr, ptr @passed
  %v26 = icmp eq ptr %l26, @g
  %r26 = call i32 @check(i1 %v26, ptr @n26)
  call void @dispatch(ptr @called, ptr @first)
  %l27 = load i32, ptr @called
  %v27 = icmp eq i32 %l27, 1
  %r27 = call i32 @check(i1 %v27, ptr @n27)
  call void @dispatch(ptr @called, ptr @second)
  %l28 = load i32, ptr @called
  %v28 = icmp eq i32 %l28, 2
  %r28 = call i32 @check(i1 %v28, ptr @n28)
  call void @dispatch(ptr @called, ptr @third)
  %l29 = load i32, ptr @called
  %v29 = icmp eq i32 %l29, 3
  %r29 = call i32 @check(i1 %v29, ptr @n29)
  %l30 = call i32 @twice(ptr @g)
  %v30 = icmp eq i32 %l30, 1
  %r30 = call i32 @check(i1 %v30, ptr @n30)
  %l31 = call i32 @twice(ptr @called)
  %v31 = icmp eq i32 %l31, 2
  %r31 = call i32 @check(i1 %v31, ptr @n31)
  %s1 = add i32 %r0, %r1
  %s2 = add i32 %s1, %r2
  %s3 = add i32 %s2, %r3
  %s4 = add i32 %s3, %r4
  %s5 = add i32 %s4, %r5
  %s6 = add i32 %s5, %r6
  %s7 = add i32 %s6, %r7
  %s8 = add i32 %s7, %r8
  %s9 = add i32 %s8, %r9
  %s10 = add i32 %s9, %r10
  %s11 = add i32 %s10, %r11
  %s12 = add i32 %s11, %r12
  %s13 = add i32 %s12, %r13
  %s14 = add i32 %s13, %r14
  %s15 = add i32 %s14, %r15
  %s16 = add i32 %s15, %r16
  %s17 = add i32 %s16, %r17
  %s18 = add i32 %s17, %r18
  %s19 = add i32 %s18, %r19
  %s20 = add i32 %s19, %r20
  %s21 = add i32 %s20, %r21
  %s22 = add i32 %s21, %r22
  %s23 = add i32 %s22, %r23
  %s24 = add i32 %s23, %r24
  %s25 = add i32 %s24, %r25
  %s26 = add i32 %s25, %r26
  %s27 = add i32 %s26, %r27
  %s28 = add i32 %s27, %r28
  %s29 = add i32 %s28, %r29
  %s30 = add i32 %s29, %r30
  %s31 = add i32 %s30, %r31
  ret i32 %s31
}
