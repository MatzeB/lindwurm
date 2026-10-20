; Named semantic checks, including high garbage bits and signed boundaries.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"
declare i32 @signed_truncation(ptr)
@signed_trunc = private constant [18 x i8] c"signed_truncation\00"
declare i32 @puts(ptr)
declare i32 @code16(ptr)
declare i1 @code_eq(ptr)
declare i1 @code_signed(ptr)
declare i1 @code_swapped(ptr)
declare i1 @code_out_of_range(ptr)
declare i32 @code8_sparse(ptr)
declare i32 @low32(ptr)
declare i32 @two_masks(ptr)
declare i32 @volatile_code(ptr)
declare i32 @atomic_code(ptr)
declare i32 @wrap_flags(ptr)
declare i32 @before_store(ptr)
declare i32 @masked_and_truncated(ptr)
declare i32 @wide_user(ptr, ptr)
@name0 = private constant [9 x i8] c"code16_0\00"
@name1 = private constant [9 x i8] c"code16_1\00"
@name2 = private constant [10 x i8] c"code_eq_2\00"
@name3 = private constant [10 x i8] c"code_eq_3\00"
@name4 = private constant [14 x i8] c"code_signed_4\00"
@name5 = private constant [14 x i8] c"code_signed_5\00"
@name6 = private constant [14 x i8] c"code_signed_6\00"
@name7 = private constant [15 x i8] c"code_swapped_7\00"
@name8 = private constant [15 x i8] c"code_swapped_8\00"
@name9 = private constant [20 x i8] c"code_out_of_range_9\00"
@name10 = private constant [16 x i8] c"code8_sparse_10\00"
@name11 = private constant [9 x i8] c"low32_11\00"
@name12 = private constant [13 x i8] c"two_masks_12\00"
@name13 = private constant [17 x i8] c"volatile_code_13\00"
@name14 = private constant [15 x i8] c"atomic_code_14\00"
@name15 = private constant [14 x i8] c"wrap_flags_15\00"
@name16 = private constant [16 x i8] c"before_store_16\00"
@name17 = private constant [24 x i8] c"masked_and_truncated_17\00"
@wide = private constant [10 x i8] c"wide_user\00"
@stored = private constant [12 x i8] c"store_order\00"
define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %unused = call i32 @puts(ptr %name)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}
define i32 @main() {
  %p = alloca i64, align 8
  %out = alloca i32, align 4
  store i64 -65475, ptr %p, align 8
  %r0 = call i32 @code16(ptr %p)
  %c0 = icmp eq i32 %r0, 61
  %f0 = call i32 @check(ptr @name0, i1 %c0, i32 0)
  store i64 -1, ptr %p, align 8
  %r1 = call i32 @code16(ptr %p)
  %c1 = icmp eq i32 %r1, 65535
  %f1 = call i32 @check(ptr @name1, i1 %c1, i32 %f0)
  store i64 -65475, ptr %p, align 8
  %r2 = call i1 @code_eq(ptr %p)
  %c2 = icmp eq i1 %r2, 1
  %f2 = call i32 @check(ptr @name2, i1 %c2, i32 %f1)
  store i64 -65474, ptr %p, align 8
  %r3 = call i1 @code_eq(ptr %p)
  %c3 = icmp eq i1 %r3, 0
  %f3 = call i32 @check(ptr @name3, i1 %c3, i32 %f2)
  store i64 -32768, ptr %p, align 8
  %r4 = call i1 @code_signed(ptr %p)
  %c4 = icmp eq i1 %r4, 0
  %f4 = call i32 @check(ptr @name4, i1 %c4, i32 %f3)
  store i64 -32767, ptr %p, align 8
  %r5 = call i1 @code_signed(ptr %p)
  %c5 = icmp eq i1 %r5, 1
  %f5 = call i32 @check(ptr @name5, i1 %c5, i32 %f4)
  store i64 -1, ptr %p, align 8
  %r6 = call i1 @code_signed(ptr %p)
  %c6 = icmp eq i1 %r6, 1
  %f6 = call i32 @check(ptr @name6, i1 %c6, i32 %f5)
  store i64 -128, ptr %p, align 8
  %r7 = call i1 @code_swapped(ptr %p)
  %c7 = icmp eq i1 %r7, 1
  %f7 = call i32 @check(ptr @name7, i1 %c7, i32 %f6)
  store i64 127, ptr %p, align 8
  %r8 = call i1 @code_swapped(ptr %p)
  %c8 = icmp eq i1 %r8, 0
  %f8 = call i32 @check(ptr @name8, i1 %c8, i32 %f7)
  store i64 -65536, ptr %p, align 8
  %r9 = call i1 @code_out_of_range(ptr %p)
  %c9 = icmp eq i1 %r9, 0
  %f9 = call i32 @check(ptr @name9, i1 %c9, i32 %f8)
  store i64 -1, ptr %p, align 8
  %r10 = call i32 @code8_sparse(ptr %p)
  %c10 = icmp eq i32 %r10, 127
  %f10 = call i32 @check(ptr @name10, i1 %c10, i32 %f9)
  store i64 1311768467139281697, ptr %p, align 8
  %r11 = call i32 @low32(ptr %p)
  %c11 = icmp eq i32 %r11, -2023406815
  %f11 = call i32 @check(ptr @name11, i1 %c11, i32 %f10)
  store i64 -1, ptr %p, align 8
  %r12 = call i32 @two_masks(ptr %p)
  %c12 = icmp eq i32 %r12, 65790
  %f12 = call i32 @check(ptr @name12, i1 %c12, i32 %f11)
  store i64 -1, ptr %p, align 8
  %r13 = call i32 @volatile_code(ptr %p)
  %c13 = icmp eq i32 %r13, 65535
  %f13 = call i32 @check(ptr @name13, i1 %c13, i32 %f12)
  store i64 -1, ptr %p, align 8
  %r14 = call i32 @atomic_code(ptr %p)
  %c14 = icmp eq i32 %r14, 65535
  %f14 = call i32 @check(ptr @name14, i1 %c14, i32 %f13)
  store i64 -1, ptr %p, align 8
  %r15 = call i32 @wrap_flags(ptr %p)
  %c15 = icmp eq i32 %r15, 65534
  %f15 = call i32 @check(ptr @name15, i1 %c15, i32 %f14)
  store i64 -1, ptr %p, align 8
  %r16 = call i32 @before_store(ptr %p)
  %c16 = icmp eq i32 %r16, 65535
  %f16 = call i32 @check(ptr @name16, i1 %c16, i32 %f15)
  %stored = load i32, ptr %p, align 4
  %cleared = icmp eq i32 %stored, 0
  %fs = call i32 @check(ptr @stored, i1 %cleared, i32 %f16)
  store i64 -1, ptr %p, align 8
  %r17 = call i32 @masked_and_truncated(ptr %p)
  %c17 = icmp eq i32 %r17, 65534
  %f17 = call i32 @check(ptr @name17, i1 %c17, i32 %fs)
  store i32 -1, ptr %p, align 4
  %w = call i32 @wide_user(ptr %p, ptr %out)
  %full = load i32, ptr %out, align 4
  %cw = icmp eq i32 %w, 65535
  %cf = icmp eq i32 %full, -1
  %both = and i1 %cw, %cf
  %last = call i32 @check(ptr @wide, i1 %both, i32 %f17)
  store i32 -1, ptr %p, align 4
  %tr = call i32 @signed_truncation(ptr %p)
  %tc = icmp eq i32 %tr, 131070
  %tf = call i32 @check(ptr @signed_trunc, i1 %tc, i32 %last)
  ret i32 %tf
}
