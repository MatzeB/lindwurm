; Compares the products of multiply_by_constant.ll with scalar ones, lane by
; lane. A failed check prints the function's name; the exit status counts
; the failures. Needs AVX-512.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @puts(ptr)
declare <2 x i32> @short_by_3(<2 x i32>)
declare <16 x i32> @wide_by_5(<16 x i32>)
declare <4 x i32> @by_3(<4 x i32>)
declare <4 x i32> @by_5(<4 x i32>)
declare <4 x i32> @by_7(<4 x i32>)
declare <4 x i32> @by_minus_3(<4 x i32>)
declare <4 x i32> @by_minus_7(<4 x i32>)
declare <4 x i32> @by_10(<4 x i32>)
declare <4 x i32> @by_12(<4 x i32>)
declare <4 x i32> @by_minus_12(<4 x i32>)
declare <4 x i32> @by_minus_5(<4 x i32>)
declare <4 x i32> @by_100(<4 x i32>)
declare <4 x i32> @skylake_by_10(<4 x i32>)
declare <4 x i32> @skylake_minus_12(<4 x i32>)
declare <4 x i32> @skylake_by_100(<4 x i32>)
declare <4 x i32> @sse2_by_10(<4 x i32>)

@failures = internal global i32 0
@inputs = private constant [8 x i32] [i32 0, i32 1, i32 -1, i32 12345, i32 -2147483648, i32 2147483647, i32 -1431655766, i32 715827883]
@name_by_3 = private constant [5 x i8] c"by_3\00"
@name_by_5 = private constant [5 x i8] c"by_5\00"
@name_by_7 = private constant [5 x i8] c"by_7\00"
@name_by_minus_3 = private constant [11 x i8] c"by_minus_3\00"
@name_by_minus_7 = private constant [11 x i8] c"by_minus_7\00"
@name_by_10 = private constant [6 x i8] c"by_10\00"
@name_by_12 = private constant [6 x i8] c"by_12\00"
@name_by_minus_12 = private constant [12 x i8] c"by_minus_12\00"
@name_by_minus_5 = private constant [11 x i8] c"by_minus_5\00"
@name_by_100 = private constant [7 x i8] c"by_100\00"
@name_skylake_by_10 = private constant [14 x i8] c"skylake_by_10\00"
@name_skylake_minus_12 = private constant [17 x i8] c"skylake_minus_12\00"
@name_skylake_by_100 = private constant [15 x i8] c"skylake_by_100\00"
@name_sse2_by_10 = private constant [11 x i8] c"sse2_by_10\00"
@name_short_by_3 = private constant [11 x i8] c"short_by_3\00"
@name_wide_by_5 = private constant [10 x i8] c"wide_by_5\00"

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  %puts = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

; Whether lane %i of %products is the input's product with %factor.
define internal i1 @lane_ok(ptr %products, i64 %i, i64 %from, i32 %factor) noinline {
  %at = getelementptr i32, ptr %products, i64 %i
  %product = load i32, ptr %at
  %index = add i64 %i, %from
  %wrapped = and i64 %index, 7
  %input.at = getelementptr [8 x i32], ptr @inputs, i64 0, i64 %wrapped
  %input = load i32, ptr %input.at
  %expected = mul i32 %input, %factor
  %ok = icmp eq i32 %product, %expected
  ret i1 %ok
}

define internal i1 @lanes_ok(ptr %products, i64 %n, i64 %from, i32 %factor) noinline {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %so.far = phi i1 [ true, %entry ], [ %both, %loop ]
  %ok = call i1 @lane_ok(ptr %products, i64 %i, i64 %from, i32 %factor)
  %both = and i1 %so.far, %ok
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done

done:
  ret i1 %both
}

define internal void @check_four(ptr %function, i32 %factor, ptr %name) {
  %products = alloca <4 x i32>
  %second.at = getelementptr i32, ptr @inputs, i64 4
  %a = load <4 x i32>, ptr @inputs, align 4
  %b = load <4 x i32>, ptr %second.at, align 4
  %pa = call <4 x i32> %function(<4 x i32> %a)
  store <4 x i32> %pa, ptr %products
  %oka = call i1 @lanes_ok(ptr %products, i64 4, i64 0, i32 %factor)
  %pb = call <4 x i32> %function(<4 x i32> %b)
  store <4 x i32> %pb, ptr %products
  %okb = call i1 @lanes_ok(ptr %products, i64 4, i64 4, i32 %factor)
  %ok = and i1 %oka, %okb
  call void @check(i1 %ok, ptr %name)
  ret void
}

define i32 @main() "target-cpu"="x86-64-v4" {
  %products = alloca <16 x i32>
  call void @check_four(ptr @by_3, i32 3, ptr @name_by_3)
  call void @check_four(ptr @by_5, i32 5, ptr @name_by_5)
  call void @check_four(ptr @by_7, i32 7, ptr @name_by_7)
  call void @check_four(ptr @by_minus_3, i32 -3, ptr @name_by_minus_3)
  call void @check_four(ptr @by_minus_7, i32 -7, ptr @name_by_minus_7)
  call void @check_four(ptr @by_10, i32 10, ptr @name_by_10)
  call void @check_four(ptr @by_12, i32 12, ptr @name_by_12)
  call void @check_four(ptr @by_minus_12, i32 -12, ptr @name_by_minus_12)
  call void @check_four(ptr @by_minus_5, i32 -5, ptr @name_by_minus_5)
  call void @check_four(ptr @by_100, i32 100, ptr @name_by_100)
  call void @check_four(ptr @skylake_by_10, i32 10, ptr @name_skylake_by_10)
  call void @check_four(ptr @skylake_minus_12, i32 -12, ptr @name_skylake_minus_12)
  call void @check_four(ptr @skylake_by_100, i32 100, ptr @name_skylake_by_100)
  call void @check_four(ptr @sse2_by_10, i32 10, ptr @name_sse2_by_10)
  %short.at = getelementptr i32, ptr @inputs, i64 5
  %short = load <2 x i32>, ptr %short.at, align 4
  %short.product = call <2 x i32> @short_by_3(<2 x i32> %short)
  store <2 x i32> %short.product, ptr %products
  %short.ok = call i1 @lanes_ok(ptr %products, i64 2, i64 5, i32 3)
  call void @check(i1 %short.ok, ptr @name_short_by_3)
  %eight = load <8 x i32>, ptr @inputs, align 4
  %wide = shufflevector <8 x i32> %eight, <8 x i32> %eight, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %wide.product = call <16 x i32> @wide_by_5(<16 x i32> %wide)
  store <16 x i32> %wide.product, ptr %products
  %wide.ok = call i1 @lanes_ok(ptr %products, i64 16, i64 0, i32 5)
  call void @check(i1 %wide.ok, ptr @name_wide_by_5)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
