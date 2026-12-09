target triple = "x86_64-unknown-linux-gnu"

@failure0 = private unnamed_addr constant [10 x i8] c"AVX MINPD\00"
@failure1 = private unnamed_addr constant [11 x i8] c"MASKMOVDQU\00"
@failure2 = private unnamed_addr constant [13 x i8] c"split PSHUFB\00"
@failure3 = private unnamed_addr constant [15 x i8] c"split PMULHRSW\00"

@shuffle_in = private constant <48 x i8> <i8 0, i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 8, i8 9, i8 10, i8 11, i8 12, i8 13, i8 14, i8 15, i8 16, i8 17, i8 18, i8 19, i8 20, i8 21, i8 22, i8 23, i8 24, i8 25, i8 26, i8 27, i8 28, i8 29, i8 30, i8 31, i8 32, i8 33, i8 34, i8 35, i8 36, i8 37, i8 38, i8 39, i8 40, i8 41, i8 42, i8 43, i8 44, i8 45, i8 46, i8 47>
@shuffle_mask = private constant <32 x i8> <i8 15, i8 14, i8 13, i8 12, i8 11, i8 10, i8 9, i8 8, i8 7, i8 6, i8 5, i8 4, i8 3, i8 2, i8 1, i8 0, i8 0, i8 -128, i8 0, i8 -128, i8 0, i8 -128, i8 0, i8 -128, i8 0, i8 -128, i8 0, i8 -128, i8 0, i8 -128, i8 0, i8 -128>
@multiply_in = private constant <24 x i16> <i16 -11000, i16 -10543, i16 -10086, i16 -9629, i16 -9172, i16 -8715, i16 -8258, i16 -7801, i16 -7344, i16 -6887, i16 -6430, i16 -5973, i16 -5516, i16 -5059, i16 -4602, i16 -4145, i16 -3688, i16 -3231, i16 -2774, i16 -2317, i16 -1860, i16 -1403, i16 -946, i16 -489>
@multiply_input = private constant <16 x i16> <i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384, i16 16384>
@left = private constant <4 x double> <double 0x7FF8000000000000, double -0.0, double 3.0, double 4.0>, align 32
@right = private constant <4 x double> <double 2.0, double 0.0, double 5.0, double 0x7FF8000000000000>, align 32
@result = private global <4 x double> zeroinitializer, align 32
@mixed_result = private global [32 x i8] zeroinitializer, align 32
@bytes = private global <16 x i8> zeroinitializer, align 16

declare <4 x double> @llvm.x86.avx.min.pd.256(<4 x double>, <4 x double>)
declare void @llvm.x86.sse2.maskmov.dqu(<16 x i8>, <16 x i8>, ptr)
declare void @llvm.x86.sse.sfence()

define void @avx_min(ptr %p, ptr %q, ptr %out) "target-cpu"="sandybridge" {
  %a = load <4 x double>, ptr %p, align 32
  %b = load <4 x double>, ptr %q, align 32
  %c = call <4 x double> @llvm.x86.avx.min.pd.256(<4 x double> %a, <4 x double> %b)
  store <4 x double> %c, ptr %out, align 32
  ret void
}

define void @sse_mask_store(<16 x i8> %value, <16 x i8> %mask, ptr %out) "target-cpu"="x86-64" {
  call void @llvm.x86.sse2.maskmov.dqu(<16 x i8> %value, <16 x i8> %mask, ptr %out)
  call void @llvm.x86.sse.sfence()
  ret void
}

declare i1 @llvm.vector.reduce.or.v32i1(<32 x i1>)
declare i1 @llvm.vector.reduce.or.v16i1(<16 x i1>)

declare i32 @puts(ptr)

define internal i32 @check(i1 %bad, ptr %message) {
  br i1 %bad, label %fail, label %pass
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  call void @avx_min(ptr @left, ptr @right, ptr @result)
  %data = load <4 x i64>, ptr @result, align 32
  %r0 = extractelement <4 x i64> %data, i32 0
  %r1 = extractelement <4 x i64> %data, i32 1
  %r2 = extractelement <4 x i64> %data, i32 2
  %r3 = extractelement <4 x i64> %data, i32 3
  %wrong0 = icmp ne i64 %r0, 4611686018427387904
  %wrong1 = icmp ne i64 %r1, 0
  %wrong2 = icmp ne i64 %r2, 4613937818241073152
  %wrong3 = icmp ne i64 %r3, 9221120237041090560
  %bad01 = or i1 %wrong0, %wrong1
  %bad23 = or i1 %wrong2, %wrong3
  %bad_min = or i1 %bad01, %bad23
  call void @sse_mask_store(<16 x i8> <i8 6, i8 7, i8 8, i8 9, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 10>, <16 x i8> <i8 -1, i8 127, i8 -128, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -1>, ptr @bytes)
  %lo = load i64, ptr @bytes, align 8
  %hi = load i64, ptr getelementptr (i8, ptr @bytes, i64 8), align 8
  %wrong_lo = icmp ne i64 %lo, 524294
  %wrong_hi = icmp ne i64 %hi, 720575940379279360
  %bad_mask = or i1 %wrong_lo, %wrong_hi
  call void @mixed_shuffle(ptr @shuffle_in, ptr @shuffle_mask, ptr @mixed_result)
  %shuffled = load <32 x i8>, ptr @mixed_result, align 32
  %shuffle_wrong = icmp ne <32 x i8> %shuffled, <i8 15, i8 14, i8 13, i8 12, i8 11, i8 10, i8 9, i8 8, i8 7, i8 6, i8 5, i8 4, i8 3, i8 2, i8 1, i8 0, i8 16, i8 0, i8 16, i8 0, i8 16, i8 0, i8 16, i8 0, i8 16, i8 0, i8 16, i8 0, i8 16, i8 0, i8 16, i8 0>
  %bad_shuffle = call i1 @llvm.vector.reduce.or.v32i1(<32 x i1> %shuffle_wrong)
  call void @mixed_multiply(ptr @multiply_in, ptr @multiply_input, ptr @mixed_result)
  %multiplied = load <16 x i16>, ptr @mixed_result, align 32
  %multiply_wrong = icmp ne <16 x i16> %multiplied, <i16 -5500, i16 -5271, i16 -5043, i16 -4814, i16 -4586, i16 -4357, i16 -4129, i16 -3900, i16 -3672, i16 -3443, i16 -3215, i16 -2986, i16 -2758, i16 -2529, i16 -2301, i16 -2072>
  %bad_multiply = call i1 @llvm.vector.reduce.or.v16i1(<16 x i1> %multiply_wrong)
  %min_status = call i32 @check(i1 %bad_min, ptr @failure0)
  %mask_status = call i32 @check(i1 %bad_mask, ptr @failure1)
  %shuffle_status = call i32 @check(i1 %bad_shuffle, ptr @failure2)
  %multiply_status = call i32 @check(i1 %bad_multiply, ptr @failure3)
  %native = add i32 %min_status, %mask_status
  %mixed = add i32 %shuffle_status, %multiply_status
  %status = add i32 %native, %mixed
  ret i32 %status
}
declare <32 x i8> @llvm.x86.avx2.pshuf.b(<32 x i8>, <32 x i8>)
define void @mixed_shuffle(ptr %src, ptr %b, ptr %out) #2 {
  %a = load <48 x i8>, ptr %src, align 1
  %slice = shufflevector <48 x i8> %a, <48 x i8> poison, <32 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31>
  %rhs = load <32 x i8>, ptr %b, align 1
  %r = call <32 x i8> @llvm.x86.avx2.pshuf.b(<32 x i8> %slice, <32 x i8> %rhs)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}
declare <16 x i16> @llvm.x86.avx2.pmul.hr.sw(<16 x i16>, <16 x i16>)
define void @mixed_multiply(ptr %src, ptr %b, ptr %out) #2 {
  %a = load <24 x i16>, ptr %src, align 1
  %slice = shufflevector <24 x i16> %a, <24 x i16> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %rhs = load <16 x i16>, ptr %b, align 1
  %r = call <16 x i16> @llvm.x86.avx2.pmul.hr.sw(<16 x i16> %slice, <16 x i16> %rhs)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}
attributes #2 = { "target-cpu"="haswell" }
