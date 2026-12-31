target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of constant_stores.ll and its llc copy (`ref_`) on
; two buffers filled alike, with the second pointer at several offsets
; into the buffer, and reports each whose bytes differ.

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

declare void @bytes(ptr, ptr)
declare void @ref_bytes(ptr, ptr)
declare void @overlap(ptr, ptr)
declare void @ref_overlap(ptr, ptr)
declare void @store_between(ptr, ptr)
declare void @ref_store_between(ptr, ptr)
declare void @load_between(ptr, ptr)
declare void @ref_load_between(ptr, ptr)
declare void @volatile_between(ptr, ptr)
declare void @ref_volatile_between(ptr, ptr)
declare void @zeros(ptr, ptr)
declare void @ref_zeros(ptr, ptr)
declare void @unaligned(ptr, ptr)
declare void @ref_unaligned(ptr, ptr)
declare void @beside_variable(ptr, ptr)
declare void @ref_beside_variable(ptr, ptr)
declare void @repeated_floats(ptr, ptr)
declare void @ref_repeated_floats(ptr, ptr)

@s0 = private constant [10 x i8] c"bytes q+1\00"
@s1 = private constant [10 x i8] c"bytes q+2\00"
@s2 = private constant [10 x i8] c"bytes q+3\00"
@s3 = private constant [11 x i8] c"bytes q+40\00"
@s4 = private constant [12 x i8] c"overlap q+1\00"
@s5 = private constant [12 x i8] c"overlap q+2\00"
@s6 = private constant [12 x i8] c"overlap q+3\00"
@s7 = private constant [13 x i8] c"overlap q+40\00"
@s8 = private constant [18 x i8] c"store_between q+1\00"
@s9 = private constant [18 x i8] c"store_between q+2\00"
@s10 = private constant [18 x i8] c"store_between q+3\00"
@s11 = private constant [19 x i8] c"store_between q+40\00"
@s12 = private constant [17 x i8] c"load_between q+1\00"
@s13 = private constant [17 x i8] c"load_between q+2\00"
@s14 = private constant [17 x i8] c"load_between q+3\00"
@s15 = private constant [18 x i8] c"load_between q+40\00"
@s16 = private constant [21 x i8] c"volatile_between q+1\00"
@s17 = private constant [21 x i8] c"volatile_between q+2\00"
@s18 = private constant [21 x i8] c"volatile_between q+3\00"
@s19 = private constant [22 x i8] c"volatile_between q+40\00"
@s20 = private constant [10 x i8] c"zeros q+1\00"
@s21 = private constant [10 x i8] c"zeros q+2\00"
@s22 = private constant [10 x i8] c"zeros q+3\00"
@s23 = private constant [11 x i8] c"zeros q+40\00"
@s24 = private constant [14 x i8] c"unaligned q+1\00"
@s25 = private constant [14 x i8] c"unaligned q+2\00"
@s26 = private constant [14 x i8] c"unaligned q+3\00"
@s27 = private constant [15 x i8] c"unaligned q+40\00"
@s28 = private constant [20 x i8] c"beside_variable q+1\00"
@s29 = private constant [20 x i8] c"beside_variable q+2\00"
@s30 = private constant [20 x i8] c"beside_variable q+3\00"
@s31 = private constant [21 x i8] c"beside_variable q+40\00"
@s32 = private constant [20 x i8] c"repeated_floats q+1\00"
@s33 = private constant [20 x i8] c"repeated_floats q+2\00"
@s34 = private constant [20 x i8] c"repeated_floats q+3\00"
@s35 = private constant [21 x i8] c"repeated_floats q+40\00"

@ours = global [64 x i8] zeroinitializer, align 16
@ref = global [64 x i8] zeroinitializer, align 16

define i32 @check(ptr %name, ptr %f, ptr %g, i64 %offset) {
  call void @llvm.memset.p0.i64(ptr @ours, i8 -91, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr @ref, i8 -91, i64 64, i1 false)
  %q = getelementptr i8, ptr @ours, i64 %offset
  call void %f(ptr @ours, ptr %q)
  %r = getelementptr i8, ptr @ref, i64 %offset
  call void %g(ptr @ref, ptr %r)
  %c = call i32 @memcmp(ptr @ours, ptr @ref, i64 64)
  %bad = icmp ne i32 %c, 0
  br i1 %bad, label %fail, label %ok
fail:
  call i32 @puts(ptr %name)
  ret i32 1
ok:
  ret i32 0
}

define i32 @main() {
  %c0 = call i32 @check(ptr @s0, ptr @bytes, ptr @ref_bytes, i64 1)
  %t0 = add i32 0, %c0
  %c1 = call i32 @check(ptr @s1, ptr @bytes, ptr @ref_bytes, i64 2)
  %t1 = add i32 %t0, %c1
  %c2 = call i32 @check(ptr @s2, ptr @bytes, ptr @ref_bytes, i64 3)
  %t2 = add i32 %t1, %c2
  %c3 = call i32 @check(ptr @s3, ptr @bytes, ptr @ref_bytes, i64 40)
  %t3 = add i32 %t2, %c3
  %c4 = call i32 @check(ptr @s4, ptr @overlap, ptr @ref_overlap, i64 1)
  %t4 = add i32 %t3, %c4
  %c5 = call i32 @check(ptr @s5, ptr @overlap, ptr @ref_overlap, i64 2)
  %t5 = add i32 %t4, %c5
  %c6 = call i32 @check(ptr @s6, ptr @overlap, ptr @ref_overlap, i64 3)
  %t6 = add i32 %t5, %c6
  %c7 = call i32 @check(ptr @s7, ptr @overlap, ptr @ref_overlap, i64 40)
  %t7 = add i32 %t6, %c7
  %c8 = call i32 @check(ptr @s8, ptr @store_between, ptr @ref_store_between, i64 1)
  %t8 = add i32 %t7, %c8
  %c9 = call i32 @check(ptr @s9, ptr @store_between, ptr @ref_store_between, i64 2)
  %t9 = add i32 %t8, %c9
  %c10 = call i32 @check(ptr @s10, ptr @store_between, ptr @ref_store_between, i64 3)
  %t10 = add i32 %t9, %c10
  %c11 = call i32 @check(ptr @s11, ptr @store_between, ptr @ref_store_between, i64 40)
  %t11 = add i32 %t10, %c11
  %c12 = call i32 @check(ptr @s12, ptr @load_between, ptr @ref_load_between, i64 1)
  %t12 = add i32 %t11, %c12
  %c13 = call i32 @check(ptr @s13, ptr @load_between, ptr @ref_load_between, i64 2)
  %t13 = add i32 %t12, %c13
  %c14 = call i32 @check(ptr @s14, ptr @load_between, ptr @ref_load_between, i64 3)
  %t14 = add i32 %t13, %c14
  %c15 = call i32 @check(ptr @s15, ptr @load_between, ptr @ref_load_between, i64 40)
  %t15 = add i32 %t14, %c15
  %c16 = call i32 @check(ptr @s16, ptr @volatile_between, ptr @ref_volatile_between, i64 1)
  %t16 = add i32 %t15, %c16
  %c17 = call i32 @check(ptr @s17, ptr @volatile_between, ptr @ref_volatile_between, i64 2)
  %t17 = add i32 %t16, %c17
  %c18 = call i32 @check(ptr @s18, ptr @volatile_between, ptr @ref_volatile_between, i64 3)
  %t18 = add i32 %t17, %c18
  %c19 = call i32 @check(ptr @s19, ptr @volatile_between, ptr @ref_volatile_between, i64 40)
  %t19 = add i32 %t18, %c19
  %c20 = call i32 @check(ptr @s20, ptr @zeros, ptr @ref_zeros, i64 1)
  %t20 = add i32 %t19, %c20
  %c21 = call i32 @check(ptr @s21, ptr @zeros, ptr @ref_zeros, i64 2)
  %t21 = add i32 %t20, %c21
  %c22 = call i32 @check(ptr @s22, ptr @zeros, ptr @ref_zeros, i64 3)
  %t22 = add i32 %t21, %c22
  %c23 = call i32 @check(ptr @s23, ptr @zeros, ptr @ref_zeros, i64 40)
  %t23 = add i32 %t22, %c23
  %c24 = call i32 @check(ptr @s24, ptr @unaligned, ptr @ref_unaligned, i64 1)
  %t24 = add i32 %t23, %c24
  %c25 = call i32 @check(ptr @s25, ptr @unaligned, ptr @ref_unaligned, i64 2)
  %t25 = add i32 %t24, %c25
  %c26 = call i32 @check(ptr @s26, ptr @unaligned, ptr @ref_unaligned, i64 3)
  %t26 = add i32 %t25, %c26
  %c27 = call i32 @check(ptr @s27, ptr @unaligned, ptr @ref_unaligned, i64 40)
  %t27 = add i32 %t26, %c27
  %c28 = call i32 @check(ptr @s28, ptr @beside_variable, ptr @ref_beside_variable, i64 1)
  %t28 = add i32 %t27, %c28
  %c29 = call i32 @check(ptr @s29, ptr @beside_variable, ptr @ref_beside_variable, i64 2)
  %t29 = add i32 %t28, %c29
  %c30 = call i32 @check(ptr @s30, ptr @beside_variable, ptr @ref_beside_variable, i64 3)
  %t30 = add i32 %t29, %c30
  %c31 = call i32 @check(ptr @s31, ptr @beside_variable, ptr @ref_beside_variable, i64 40)
  %t31 = add i32 %t30, %c31
  %c32 = call i32 @check(ptr @s32, ptr @repeated_floats, ptr @ref_repeated_floats, i64 1)
  %t32 = add i32 %t31, %c32
  %c33 = call i32 @check(ptr @s33, ptr @repeated_floats, ptr @ref_repeated_floats, i64 2)
  %t33 = add i32 %t32, %c33
  %c34 = call i32 @check(ptr @s34, ptr @repeated_floats, ptr @ref_repeated_floats, i64 3)
  %t34 = add i32 %t33, %c34
  %c35 = call i32 @check(ptr @s35, ptr @repeated_floats, ptr @ref_repeated_floats, i64 40)
  %t35 = add i32 %t34, %c35
  ret i32 %t35
}
