; The checker of target_instructions.ll: each result against the values
; computed for it; the exit status is the number of failures. Those of 256
; bits run only with an argument, where the CPU has AVX2.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)
@pshufb_128_a = private constant [16 x i8] [i8 134, i8 192, i8 44, i8 200, i8 72, i8 141, i8 51, i8 98, i8 20, i8 3, i8 164, i8 82, i8 27, i8 125, i8 33, i8 6]
@pshufb_128_b = private constant [16 x i8] [i8 132, i8 132, i8 164, i8 188, i8 74, i8 221, i8 13, i8 213, i8 144, i8 139, i8 158, i8 246, i8 21, i8 200, i8 244, i8 52]
@pshufb_128_m = private constant [16 x i8] [i8 88, i8 179, i8 76, i8 132, i8 16, i8 32, i8 15, i8 129, i8 45, i8 70, i8 189, i8 60, i8 146, i8 220, i8 193, i8 82]
@pshufb_128_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 164, i8 0, i8 125, i8 0, i8 0, i8 0, i8 0, i8 0, i8 141, i8 0, i8 0, i8 72]
@pshufb_128_name = private constant [11 x i8] c"pshufb_128\00"
declare void @pshufb_128(ptr, ptr, ptr)
@pshufb_256_a = private constant [32 x i8] [i8 99, i8 231, i8 250, i8 245, i8 214, i8 195, i8 234, i8 102, i8 194, i8 19, i8 227, i8 22, i8 243, i8 13, i8 197, i8 127, i8 122, i8 65, i8 16, i8 179, i8 109, i8 158, i8 81, i8 105, i8 212, i8 231, i8 89, i8 80, i8 66, i8 227, i8 26, i8 184]
@pshufb_256_b = private constant [32 x i8] [i8 151, i8 185, i8 93, i8 63, i8 13, i8 171, i8 198, i8 122, i8 131, i8 131, i8 46, i8 247, i8 142, i8 138, i8 68, i8 88, i8 5, i8 85, i8 177, i8 14, i8 142, i8 164, i8 4, i8 102, i8 51, i8 226, i8 56, i8 210, i8 42, i8 161, i8 78, i8 252]
@pshufb_256_m = private constant [32 x i8] [i8 2, i8 37, i8 243, i8 156, i8 238, i8 129, i8 93, i8 236, i8 6, i8 117, i8 187, i8 51, i8 14, i8 106, i8 48, i8 160, i8 45, i8 169, i8 252, i8 84, i8 6, i8 232, i8 27, i8 139, i8 169, i8 248, i8 112, i8 95, i8 163, i8 71, i8 189, i8 117]
@pshufb_256_r = private constant [32 x i8] [i8 0, i8 0, i8 13, i8 127, i8 13, i8 0, i8 0, i8 227, i8 0, i8 0, i8 197, i8 0, i8 0, i8 0, i8 214, i8 194, i8 158, i8 158, i8 0, i8 26, i8 0, i8 0, i8 109, i8 81, i8 179, i8 0, i8 212, i8 0, i8 89, i8 0, i8 26, i8 0]
@pshufb_256_name = private constant [11 x i8] c"pshufb_256\00"
declare void @pshufb_256(ptr, ptr, ptr)
@pmulhu_128_a = private constant [8 x i16] [i16 65535, i16 32768, i16 32767, i16 1, i16 37901, i16 41494, i16 52522, i16 43054]
@pmulhu_128_b = private constant [8 x i16] [i16 65535, i16 65535, i16 32768, i16 0, i16 34308, i16 15291, i16 56711, i16 1459]
@pmulhu_128_m = private constant [8 x i16] [i16 239, i16 193, i16 249, i16 152, i16 131, i16 85, i16 20, i16 129]
@pmulhu_128_r = private constant [8 x i16] [i16 65534, i16 32767, i16 16383, i16 0, i16 19841, i16 9681, i16 45449, i16 958]
@pmulhu_128_name = private constant [11 x i8] c"pmulhu_128\00"
declare void @pmulhu_128(ptr, ptr, ptr)
@pmulhu_256_a = private constant [16 x i16] [i16 65535, i16 32768, i16 32767, i16 1, i16 34969, i16 35984, i16 1970, i16 27823, i16 44705, i16 43935, i16 31078, i16 3195, i16 56175, i16 44580, i16 56403, i16 6160]
@pmulhu_256_b = private constant [16 x i16] [i16 65535, i16 65535, i16 32768, i16 0, i16 46512, i16 25990, i16 41336, i16 60332, i16 48212, i16 1747, i16 14165, i16 20832, i16 38619, i16 28125, i16 9484, i16 64691]
@pmulhu_256_m = private constant [16 x i16] [i16 140, i16 132, i16 207, i16 26, i16 43, i16 35, i16 61, i16 28, i16 225, i16 79, i16 33, i16 253, i16 246, i16 151, i16 232, i16 134]
@pmulhu_256_r = private constant [16 x i16] [i16 65534, i16 32767, i16 16383, i16 0, i16 24818, i16 14270, i16 1242, i16 25613, i16 32887, i16 1171, i16 6717, i16 1015, i16 33102, i16 19131, i16 8162, i16 6080]
@pmulhu_256_name = private constant [11 x i8] c"pmulhu_256\00"
declare void @pmulhu_256(ptr, ptr, ptr)
@pmulh_128_a = private constant [8 x i16] [i16 65535, i16 32768, i16 32767, i16 1, i16 5140, i16 1094, i16 56252, i16 23880]
@pmulh_128_b = private constant [8 x i16] [i16 65535, i16 65535, i16 32768, i16 0, i16 57985, i16 215, i16 42120, i16 2390]
@pmulh_128_m = private constant [8 x i16] [i16 136, i16 43, i16 5, i16 23, i16 41, i16 90, i16 236, i16 190]
@pmulh_128_r = private constant [8 x i16] [i16 0, i16 0, i16 49152, i16 0, i16 64943, i16 3, i16 3317, i16 870]
@pmulh_128_name = private constant [10 x i8] c"pmulh_128\00"
declare void @pmulh_128(ptr, ptr, ptr)
@pmulh_256_a = private constant [16 x i16] [i16 65535, i16 32768, i16 32767, i16 1, i16 33580, i16 42343, i16 56477, i16 58780, i16 32099, i16 5062, i16 3141, i16 33964, i16 13070, i16 14170, i16 48222, i16 20164]
@pmulh_256_b = private constant [16 x i16] [i16 65535, i16 65535, i16 32768, i16 0, i16 7740, i16 13586, i16 13502, i16 42280, i16 46005, i16 52115, i16 31276, i16 31502, i16 15823, i16 12844, i16 21519, i16 53920]
@pmulh_256_m = private constant [16 x i16] [i16 134, i16 178, i16 55, i16 250, i16 209, i16 216, i16 159, i16 39, i16 213, i16 6, i16 185, i16 141, i16 207, i16 189, i16 173, i16 93]
@pmulh_256_r = private constant [16 x i16] [i16 0, i16 0, i16 49152, i16 0, i16 61761, i16 60727, i16 63669, i16 2397, i16 55969, i16 64499, i16 1498, i16 50359, i16 3155, i16 2777, i16 59850, i16 61962]
@pmulh_256_name = private constant [10 x i8] c"pmulh_256\00"
declare void @pmulh_256(ptr, ptr, ptr)
@pblendvb_128_a = private constant [16 x i8] [i8 216, i8 86, i8 160, i8 183, i8 145, i8 59, i8 41, i8 30, i8 203, i8 151, i8 121, i8 29, i8 242, i8 75, i8 195, i8 246]
@pblendvb_128_b = private constant [16 x i8] [i8 232, i8 244, i8 247, i8 121, i8 28, i8 12, i8 146, i8 33, i8 171, i8 111, i8 111, i8 154, i8 247, i8 235, i8 134, i8 37]
@pblendvb_128_m = private constant [16 x i8] [i8 47, i8 132, i8 157, i8 243, i8 96, i8 87, i8 19, i8 106, i8 9, i8 241, i8 205, i8 99, i8 97, i8 110, i8 120, i8 189]
@pblendvb_128_r = private constant [16 x i8] [i8 216, i8 244, i8 247, i8 121, i8 145, i8 59, i8 41, i8 30, i8 203, i8 111, i8 111, i8 29, i8 242, i8 75, i8 195, i8 37]
@pblendvb_128_name = private constant [13 x i8] c"pblendvb_128\00"
declare void @pblendvb_128(ptr, ptr, ptr, ptr)
@pblendvb_128_avx_a = private constant [16 x i8] [i8 118, i8 97, i8 210, i8 217, i8 243, i8 70, i8 126, i8 169, i8 202, i8 216, i8 77, i8 205, i8 148, i8 140, i8 167, i8 168]
@pblendvb_128_avx_b = private constant [16 x i8] [i8 11, i8 141, i8 110, i8 19, i8 40, i8 135, i8 189, i8 25, i8 166, i8 146, i8 127, i8 130, i8 233, i8 71, i8 29, i8 158]
@pblendvb_128_avx_m = private constant [16 x i8] [i8 54, i8 206, i8 4, i8 124, i8 246, i8 205, i8 225, i8 97, i8 89, i8 202, i8 181, i8 205, i8 146, i8 106, i8 64, i8 101]
@pblendvb_128_avx_r = private constant [16 x i8] [i8 118, i8 141, i8 210, i8 217, i8 40, i8 135, i8 189, i8 169, i8 202, i8 146, i8 127, i8 130, i8 233, i8 140, i8 167, i8 168]
@pblendvb_128_avx_name = private constant [17 x i8] c"pblendvb_128_avx\00"
declare void @pblendvb_128_avx(ptr, ptr, ptr, ptr)
@pblendvb_256_a = private constant [32 x i8] [i8 191, i8 101, i8 234, i8 88, i8 12, i8 217, i8 187, i8 111, i8 117, i8 221, i8 93, i8 202, i8 114, i8 159, i8 230, i8 173, i8 191, i8 205, i8 168, i8 32, i8 134, i8 120, i8 59, i8 130, i8 1, i8 118, i8 114, i8 47, i8 30, i8 5, i8 238, i8 202]
@pblendvb_256_b = private constant [32 x i8] [i8 196, i8 68, i8 221, i8 179, i8 102, i8 206, i8 58, i8 41, i8 136, i8 251, i8 193, i8 188, i8 159, i8 84, i8 116, i8 26, i8 24, i8 7, i8 48, i8 19, i8 156, i8 63, i8 248, i8 201, i8 228, i8 200, i8 101, i8 106, i8 38, i8 177, i8 80, i8 66]
@pblendvb_256_m = private constant [32 x i8] [i8 18, i8 93, i8 77, i8 94, i8 125, i8 182, i8 74, i8 49, i8 191, i8 192, i8 42, i8 127, i8 58, i8 221, i8 52, i8 94, i8 34, i8 167, i8 58, i8 221, i8 197, i8 16, i8 192, i8 90, i8 77, i8 141, i8 24, i8 174, i8 253, i8 168, i8 102, i8 41]
@pblendvb_256_r = private constant [32 x i8] [i8 191, i8 101, i8 234, i8 88, i8 12, i8 206, i8 187, i8 111, i8 136, i8 251, i8 93, i8 202, i8 114, i8 84, i8 230, i8 173, i8 191, i8 7, i8 168, i8 19, i8 156, i8 120, i8 248, i8 130, i8 1, i8 200, i8 114, i8 106, i8 38, i8 177, i8 238, i8 202]
@pblendvb_256_name = private constant [13 x i8] c"pblendvb_256\00"
declare void @pblendvb_256(ptr, ptr, ptr, ptr)

define i32 @report(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %out = alloca [32 x i8], align 16
  %wide = icmp sgt i32 %argc, 1
  call void @pshufb_128(ptr %out, ptr @pshufb_128_a, ptr @pshufb_128_b)
  %c0 = call i32 @memcmp(ptr %out, ptr @pshufb_128_r, i64 16)
  %ok0 = icmp eq i32 %c0, 0
  %e0 = call i32 @report(i1 %ok0, ptr @pshufb_128_name)
  %s0 = add i32 0, %e0
  call void @pmulhu_128(ptr %out, ptr @pmulhu_128_a, ptr @pmulhu_128_b)
  %c1 = call i32 @memcmp(ptr %out, ptr @pmulhu_128_r, i64 16)
  %ok1 = icmp eq i32 %c1, 0
  %e1 = call i32 @report(i1 %ok1, ptr @pmulhu_128_name)
  %s1 = add i32 %s0, %e1
  call void @pmulh_128(ptr %out, ptr @pmulh_128_a, ptr @pmulh_128_b)
  %c2 = call i32 @memcmp(ptr %out, ptr @pmulh_128_r, i64 16)
  %ok2 = icmp eq i32 %c2, 0
  %e2 = call i32 @report(i1 %ok2, ptr @pmulh_128_name)
  %s2 = add i32 %s1, %e2
  call void @pblendvb_128(ptr %out, ptr @pblendvb_128_a, ptr @pblendvb_128_b, ptr @pblendvb_128_m)
  %c3 = call i32 @memcmp(ptr %out, ptr @pblendvb_128_r, i64 16)
  %ok3 = icmp eq i32 %c3, 0
  %e3 = call i32 @report(i1 %ok3, ptr @pblendvb_128_name)
  %s3 = add i32 %s2, %e3
  call void @pblendvb_128_avx(ptr %out, ptr @pblendvb_128_avx_a, ptr @pblendvb_128_avx_b, ptr @pblendvb_128_avx_m)
  %c4 = call i32 @memcmp(ptr %out, ptr @pblendvb_128_avx_r, i64 16)
  %ok4 = icmp eq i32 %c4, 0
  %e4 = call i32 @report(i1 %ok4, ptr @pblendvb_128_avx_name)
  %s4 = add i32 %s3, %e4
  br i1 %wide, label %avx2, label %done
avx2:
  call void @pshufb_256(ptr %out, ptr @pshufb_256_a, ptr @pshufb_256_b)
  %c5 = call i32 @memcmp(ptr %out, ptr @pshufb_256_r, i64 32)
  %ok5 = icmp eq i32 %c5, 0
  %e5 = call i32 @report(i1 %ok5, ptr @pshufb_256_name)
  %s5 = add i32 %s4, %e5
  call void @pmulhu_256(ptr %out, ptr @pmulhu_256_a, ptr @pmulhu_256_b)
  %c6 = call i32 @memcmp(ptr %out, ptr @pmulhu_256_r, i64 32)
  %ok6 = icmp eq i32 %c6, 0
  %e6 = call i32 @report(i1 %ok6, ptr @pmulhu_256_name)
  %s6 = add i32 %s5, %e6
  call void @pmulh_256(ptr %out, ptr @pmulh_256_a, ptr @pmulh_256_b)
  %c7 = call i32 @memcmp(ptr %out, ptr @pmulh_256_r, i64 32)
  %ok7 = icmp eq i32 %c7, 0
  %e7 = call i32 @report(i1 %ok7, ptr @pmulh_256_name)
  %s7 = add i32 %s6, %e7
  call void @pblendvb_256(ptr %out, ptr @pblendvb_256_a, ptr @pblendvb_256_b, ptr @pblendvb_256_m)
  %c8 = call i32 @memcmp(ptr %out, ptr @pblendvb_256_r, i64 32)
  %ok8 = icmp eq i32 %c8, 0
  %e8 = call i32 @report(i1 %ok8, ptr @pblendvb_256_name)
  %s8 = add i32 %s7, %e8
  br label %done
done:
  %t = phi i32 [ %s4, %entry ], [ %s8, %avx2 ]
  ret i32 %t
}
