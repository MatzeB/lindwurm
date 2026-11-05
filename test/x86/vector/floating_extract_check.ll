target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
declare i32 @puts(ptr)
@failures = global i32 0
@input = global [8 x i32] [i32 0, i32 -2147483648, i32 2143363909, i32 2139095041, i32 1065353216, i32 -1, i32 305419896, i32 -8388608]
@whole = global [8 x i32] zeroinitializer
@out = global [2 x i32] zeroinitializer
declare void @extract_sse2_2_1(ptr, ptr, ptr)
@name_extract_sse2_2_1 = private constant [17 x i8] c"extract_sse2_2_1\00"
declare void @extract_sse3_2_1(ptr, ptr, ptr)
@name_extract_sse3_2_1 = private constant [17 x i8] c"extract_sse3_2_1\00"
declare void @extract_sse3_4_1(ptr, ptr, ptr)
@name_extract_sse3_4_1 = private constant [17 x i8] c"extract_sse3_4_1\00"
declare void @extract_avx_4_1(ptr, ptr, ptr)
@name_extract_avx_4_1 = private constant [16 x i8] c"extract_avx_4_1\00"
declare void @extract_avx2_8_5(ptr, ptr, ptr)
@name_extract_avx2_8_5 = private constant [17 x i8] c"extract_avx2_8_5\00"
declare void @extract_avx2_8_3(ptr, ptr, ptr)
@name_extract_avx2_8_3 = private constant [17 x i8] c"extract_avx2_8_3\00"
declare void @contiguous_pair(ptr, ptr, ptr)
@name_contiguous_pair = private constant [16 x i8] c"contiguous_pair\00"
declare void @integer_lane(ptr, ptr, ptr)
@name_integer_lane = private constant [13 x i8] c"integer_lane\00"
define i32 @main() {
  call void @extract_sse2_2_1(ptr @input, ptr @whole, ptr @out)
  %extract_sse2_2_1_p0 = getelementptr i32, ptr @input, i64 1
  %extract_sse2_2_1_o0 = getelementptr i32, ptr @out, i64 0
  %extract_sse2_2_1_raw0 = load i32, ptr %extract_sse2_2_1_p0
  %extract_sse2_2_1_want0 = xor i32 %extract_sse2_2_1_raw0, -2147483648
  %extract_sse2_2_1_actual0 = load i32, ptr %extract_sse2_2_1_o0
  %extract_sse2_2_1_ok0 = icmp eq i32 %extract_sse2_2_1_want0, %extract_sse2_2_1_actual0
  call void @check(i1 %extract_sse2_2_1_ok0, ptr @name_extract_sse2_2_1)
  call void @extract_sse3_2_1(ptr @input, ptr @whole, ptr @out)
  %extract_sse3_2_1_p0 = getelementptr i32, ptr @input, i64 1
  %extract_sse3_2_1_o0 = getelementptr i32, ptr @out, i64 0
  %extract_sse3_2_1_raw0 = load i32, ptr %extract_sse3_2_1_p0
  %extract_sse3_2_1_want0 = xor i32 %extract_sse3_2_1_raw0, -2147483648
  %extract_sse3_2_1_actual0 = load i32, ptr %extract_sse3_2_1_o0
  %extract_sse3_2_1_ok0 = icmp eq i32 %extract_sse3_2_1_want0, %extract_sse3_2_1_actual0
  call void @check(i1 %extract_sse3_2_1_ok0, ptr @name_extract_sse3_2_1)
  call void @extract_sse3_4_1(ptr @input, ptr @whole, ptr @out)
  %extract_sse3_4_1_p0 = getelementptr i32, ptr @input, i64 1
  %extract_sse3_4_1_o0 = getelementptr i32, ptr @out, i64 0
  %extract_sse3_4_1_raw0 = load i32, ptr %extract_sse3_4_1_p0
  %extract_sse3_4_1_want0 = xor i32 %extract_sse3_4_1_raw0, -2147483648
  %extract_sse3_4_1_actual0 = load i32, ptr %extract_sse3_4_1_o0
  %extract_sse3_4_1_ok0 = icmp eq i32 %extract_sse3_4_1_want0, %extract_sse3_4_1_actual0
  call void @check(i1 %extract_sse3_4_1_ok0, ptr @name_extract_sse3_4_1)
  call void @extract_avx_4_1(ptr @input, ptr @whole, ptr @out)
  %extract_avx_4_1_p0 = getelementptr i32, ptr @input, i64 1
  %extract_avx_4_1_o0 = getelementptr i32, ptr @out, i64 0
  %extract_avx_4_1_raw0 = load i32, ptr %extract_avx_4_1_p0
  %extract_avx_4_1_want0 = xor i32 %extract_avx_4_1_raw0, -2147483648
  %extract_avx_4_1_actual0 = load i32, ptr %extract_avx_4_1_o0
  %extract_avx_4_1_ok0 = icmp eq i32 %extract_avx_4_1_want0, %extract_avx_4_1_actual0
  call void @check(i1 %extract_avx_4_1_ok0, ptr @name_extract_avx_4_1)
  call void @extract_avx2_8_5(ptr @input, ptr @whole, ptr @out)
  %extract_avx2_8_5_p0 = getelementptr i32, ptr @input, i64 5
  %extract_avx2_8_5_o0 = getelementptr i32, ptr @out, i64 0
  %extract_avx2_8_5_raw0 = load i32, ptr %extract_avx2_8_5_p0
  %extract_avx2_8_5_want0 = xor i32 %extract_avx2_8_5_raw0, -2147483648
  %extract_avx2_8_5_actual0 = load i32, ptr %extract_avx2_8_5_o0
  %extract_avx2_8_5_ok0 = icmp eq i32 %extract_avx2_8_5_want0, %extract_avx2_8_5_actual0
  call void @check(i1 %extract_avx2_8_5_ok0, ptr @name_extract_avx2_8_5)
  call void @extract_avx2_8_3(ptr @input, ptr @whole, ptr @out)
  %extract_avx2_8_3_p0 = getelementptr i32, ptr @input, i64 3
  %extract_avx2_8_3_o0 = getelementptr i32, ptr @out, i64 0
  %extract_avx2_8_3_raw0 = load i32, ptr %extract_avx2_8_3_p0
  %extract_avx2_8_3_want0 = xor i32 %extract_avx2_8_3_raw0, -2147483648
  %extract_avx2_8_3_actual0 = load i32, ptr %extract_avx2_8_3_o0
  %extract_avx2_8_3_ok0 = icmp eq i32 %extract_avx2_8_3_want0, %extract_avx2_8_3_actual0
  call void @check(i1 %extract_avx2_8_3_ok0, ptr @name_extract_avx2_8_3)
  call void @contiguous_pair(ptr @input, ptr @whole, ptr @out)
  %contiguous_pair_p0 = getelementptr i32, ptr @input, i64 1
  %contiguous_pair_o0 = getelementptr i32, ptr @out, i64 0
  %contiguous_pair_want0 = load i32, ptr %contiguous_pair_p0
  %contiguous_pair_actual0 = load i32, ptr %contiguous_pair_o0
  %contiguous_pair_ok0 = icmp eq i32 %contiguous_pair_want0, %contiguous_pair_actual0
  call void @check(i1 %contiguous_pair_ok0, ptr @name_contiguous_pair)
  %contiguous_pair_p1 = getelementptr i32, ptr @input, i64 2
  %contiguous_pair_o1 = getelementptr i32, ptr @out, i64 1
  %contiguous_pair_want1 = load i32, ptr %contiguous_pair_p1
  %contiguous_pair_actual1 = load i32, ptr %contiguous_pair_o1
  %contiguous_pair_ok1 = icmp eq i32 %contiguous_pair_want1, %contiguous_pair_actual1
  call void @check(i1 %contiguous_pair_ok1, ptr @name_contiguous_pair)
  call void @integer_lane(ptr @input, ptr @whole, ptr @out)
  %integer_lane_p0 = getelementptr i32, ptr @input, i64 1
  %integer_lane_o0 = getelementptr i32, ptr @out, i64 0
  %integer_lane_want0 = load i32, ptr %integer_lane_p0
  %integer_lane_actual0 = load i32, ptr %integer_lane_o0
  %integer_lane_ok0 = icmp eq i32 %integer_lane_want0, %integer_lane_actual0
  call void @check(i1 %integer_lane_ok0, ptr @name_integer_lane)
  %bad = load i32, ptr @failures
  ret i32 %bad
}
define void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %exit, label %fail
fail:
  call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %exit
exit:
  ret void
}
