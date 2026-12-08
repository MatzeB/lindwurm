; The checker of simd_intrinsics.ll: each result against the values
; computed for it; the exit status is the number of failures. Those
; that need AVX or AVX2 run only with an argument, where the CPU has AVX2.
; The gathers read @table from its middle, at indices from -16 to 15.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)
@table = private constant [256 x i8] [i8 82, i8 235, i8 132, i8 79, i8 146, i8 60, i8 166, i8 79, i8 203, i8 129, i8 61, i8 239, i8 200, i8 13, i8 174, i8 167, i8 60, i8 194, i8 242, i8 137, i8 1, i8 119, i8 77, i8 83, i8 246, i8 68, i8 138, i8 119, i8 188, i8 101, i8 106, i8 31, i8 171, i8 34, i8 220, i8 51, i8 43, i8 167, i8 75, i8 27, i8 101, i8 129, i8 129, i8 176, i8 88, i8 168, i8 106, i8 10, i8 180, i8 197, i8 179, i8 159, i8 80, i8 119, i8 189, i8 159, i8 92, i8 162, i8 186, i8 82, i8 218, i8 83, i8 162, i8 189, i8 88, i8 180, i8 75, i8 25, i8 54, i8 152, i8 249, i8 178, i8 216, i8 177, i8 249, i8 7, i8 22, i8 5, i8 155, i8 85, i8 76, i8 66, i8 11, i8 101, i8 249, i8 182, i8 200, i8 138, i8 131, i8 64, i8 232, i8 44, i8 242, i8 134, i8 100, i8 115, i8 188, i8 145, i8 164, i8 140, i8 235, i8 38, i8 154, i8 54, i8 178, i8 141, i8 125, i8 146, i8 81, i8 41, i8 15, i8 81, i8 82, i8 142, i8 86, i8 113, i8 249, i8 235, i8 18, i8 83, i8 8, i8 72, i8 74, i8 198, i8 89, i8 204, i8 231, i8 227, i8 116, i8 154, i8 174, i8 59, i8 38, i8 207, i8 240, i8 99, i8 70, i8 34, i8 12, i8 26, i8 215, i8 27, i8 7, i8 160, i8 85, i8 211, i8 94, i8 152, i8 182, i8 3, i8 42, i8 144, i8 163, i8 176, i8 145, i8 198, i8 56, i8 158, i8 129, i8 35, i8 68, i8 157, i8 132, i8 169, i8 40, i8 179, i8 172, i8 190, i8 149, i8 67, i8 26, i8 230, i8 251, i8 150, i8 5, i8 185, i8 153, i8 220, i8 37, i8 56, i8 109, i8 198, i8 49, i8 181, i8 49, i8 155, i8 37, i8 55, i8 88, i8 65, i8 125, i8 118, i8 100, i8 70, i8 203, i8 133, i8 243, i8 53, i8 44, i8 121, i8 190, i8 44, i8 153, i8 39, i8 212, i8 174, i8 35, i8 52, i8 132, i8 122, i8 199, i8 64, i8 41, i8 251, i8 84, i8 255, i8 111, i8 177, i8 109, i8 242, i8 89, i8 151, i8 140, i8 103, i8 144, i8 251, i8 161, i8 77, i8 105, i8 227, i8 68, i8 8, i8 148, i8 88, i8 106, i8 71, i8 249, i8 199, i8 74, i8 245, i8 189, i8 199, i8 186, i8 46, i8 102, i8 38, i8 12, i8 20, i8 220, i8 119, i8 71, i8 202, i8 80, i8 39, i8 231, i8 132], align 16
@sse2_packsswb_128_0_a = private constant [16 x i8] [i8 71, i8 52, i8 5, i8 74, i8 36, i8 0, i8 41, i8 255, i8 26, i8 0, i8 142, i8 75, i8 188, i8 255, i8 160, i8 255]
@sse2_packsswb_128_0_b = private constant [16 x i8] [i8 85, i8 255, i8 200, i8 255, i8 186, i8 0, i8 160, i8 249, i8 86, i8 255, i8 29, i8 143, i8 230, i8 128, i8 49, i8 48]
@sse2_packsswb_128_0_r = private constant [16 x i8] [i8 127, i8 127, i8 36, i8 128, i8 26, i8 127, i8 188, i8 160, i8 128, i8 200, i8 127, i8 128, i8 128, i8 128, i8 128, i8 127]
@sse2_packsswb_128_0_name = private constant [20 x i8] c"sse2_packsswb_128_0\00"
@sse2_packsswb_128_1_a = private constant [16 x i8] [i8 23, i8 55, i8 59, i8 255, i8 70, i8 0, i8 227, i8 0, i8 193, i8 193, i8 202, i8 200, i8 134, i8 82, i8 62, i8 255]
@sse2_packsswb_128_1_b = private constant [16 x i8] [i8 40, i8 92, i8 203, i8 0, i8 108, i8 255, i8 14, i8 255, i8 42, i8 1, i8 204, i8 255, i8 38, i8 0, i8 85, i8 42]
@sse2_packsswb_128_1_r = private constant [16 x i8] [i8 127, i8 128, i8 70, i8 127, i8 128, i8 128, i8 127, i8 128, i8 127, i8 127, i8 128, i8 128, i8 127, i8 204, i8 38, i8 127]
@sse2_packsswb_128_1_name = private constant [20 x i8] c"sse2_packsswb_128_1\00"
@sse2_packsswb_128_avx_0_a = private constant [16 x i8] [i8 17, i8 0, i8 29, i8 203, i8 84, i8 255, i8 88, i8 0, i8 0, i8 255, i8 132, i8 255, i8 218, i8 76, i8 227, i8 90]
@sse2_packsswb_128_avx_0_b = private constant [16 x i8] [i8 248, i8 0, i8 103, i8 0, i8 130, i8 255, i8 237, i8 143, i8 42, i8 0, i8 76, i8 180, i8 243, i8 255, i8 138, i8 189]
@sse2_packsswb_128_avx_0_r = private constant [16 x i8] [i8 17, i8 128, i8 128, i8 88, i8 128, i8 132, i8 127, i8 127, i8 127, i8 103, i8 130, i8 128, i8 42, i8 128, i8 243, i8 128]
@sse2_packsswb_128_avx_0_name = private constant [24 x i8] c"sse2_packsswb_128_avx_0\00"
@sse2_packsswb_128_avx_1_a = private constant [16 x i8] [i8 88, i8 77, i8 9, i8 230, i8 13, i8 255, i8 91, i8 19, i8 29, i8 88, i8 77, i8 255, i8 254, i8 255, i8 236, i8 0]
@sse2_packsswb_128_avx_1_b = private constant [16 x i8] [i8 57, i8 241, i8 207, i8 0, i8 142, i8 204, i8 35, i8 81, i8 3, i8 26, i8 230, i8 122, i8 42, i8 255, i8 224, i8 104]
@sse2_packsswb_128_avx_1_r = private constant [16 x i8] [i8 127, i8 128, i8 128, i8 127, i8 127, i8 128, i8 254, i8 127, i8 128, i8 127, i8 128, i8 127, i8 127, i8 127, i8 128, i8 127]
@sse2_packsswb_128_avx_1_name = private constant [24 x i8] c"sse2_packsswb_128_avx_1\00"
@avx2_packsswb_0_a = private constant [32 x i8] [i8 243, i8 254, i8 141, i8 184, i8 30, i8 0, i8 9, i8 49, i8 27, i8 171, i8 67, i8 0, i8 245, i8 128, i8 226, i8 255, i8 18, i8 0, i8 17, i8 255, i8 190, i8 39, i8 26, i8 0, i8 76, i8 39, i8 205, i8 53, i8 123, i8 35, i8 196, i8 209]
@avx2_packsswb_0_b = private constant [32 x i8] [i8 179, i8 0, i8 193, i8 254, i8 68, i8 255, i8 60, i8 159, i8 76, i8 0, i8 96, i8 255, i8 10, i8 255, i8 29, i8 0, i8 52, i8 255, i8 103, i8 0, i8 159, i8 232, i8 225, i8 254, i8 143, i8 102, i8 26, i8 0, i8 162, i8 0, i8 166, i8 0]
@avx2_packsswb_0_r = private constant [32 x i8] [i8 128, i8 128, i8 30, i8 127, i8 128, i8 67, i8 128, i8 226, i8 127, i8 128, i8 128, i8 128, i8 76, i8 128, i8 128, i8 29, i8 18, i8 128, i8 127, i8 26, i8 127, i8 127, i8 127, i8 128, i8 128, i8 103, i8 128, i8 128, i8 127, i8 26, i8 127, i8 127]
@avx2_packsswb_0_name = private constant [16 x i8] c"avx2_packsswb_0\00"
@avx2_packsswb_1_a = private constant [32 x i8] [i8 140, i8 0, i8 120, i8 187, i8 218, i8 128, i8 24, i8 219, i8 39, i8 131, i8 11, i8 246, i8 38, i8 0, i8 51, i8 176, i8 252, i8 254, i8 56, i8 255, i8 253, i8 254, i8 48, i8 194, i8 227, i8 255, i8 122, i8 91, i8 216, i8 254, i8 4, i8 1]
@avx2_packsswb_1_b = private constant [32 x i8] [i8 200, i8 70, i8 22, i8 163, i8 147, i8 57, i8 175, i8 255, i8 211, i8 0, i8 179, i8 255, i8 167, i8 19, i8 203, i8 103, i8 126, i8 20, i8 240, i8 232, i8 114, i8 18, i8 151, i8 223, i8 1, i8 39, i8 29, i8 255, i8 79, i8 0, i8 169, i8 107]
@avx2_packsswb_1_r = private constant [32 x i8] [i8 127, i8 128, i8 128, i8 128, i8 128, i8 128, i8 38, i8 128, i8 127, i8 128, i8 127, i8 175, i8 127, i8 179, i8 127, i8 127, i8 128, i8 128, i8 128, i8 128, i8 227, i8 127, i8 128, i8 127, i8 127, i8 128, i8 127, i8 128, i8 127, i8 128, i8 79, i8 127]
@avx2_packsswb_1_name = private constant [16 x i8] c"avx2_packsswb_1\00"
@sse2_packssdw_128_0_a = private constant [16 x i8] [i8 252, i8 254, i8 255, i8 255, i8 99, i8 0, i8 0, i8 0, i8 70, i8 255, i8 255, i8 255, i8 65, i8 80, i8 111, i8 153]
@sse2_packssdw_128_0_b = private constant [16 x i8] [i8 238, i8 0, i8 0, i8 0, i8 97, i8 47, i8 64, i8 238, i8 34, i8 150, i8 201, i8 213, i8 42, i8 36, i8 170, i8 222]
@sse2_packssdw_128_0_r = private constant [16 x i8] [i8 252, i8 254, i8 99, i8 0, i8 70, i8 255, i8 0, i8 128, i8 238, i8 0, i8 0, i8 128, i8 0, i8 128, i8 0, i8 128]
@sse2_packssdw_128_0_name = private constant [20 x i8] c"sse2_packssdw_128_0\00"
@sse2_packssdw_128_1_a = private constant [16 x i8] [i8 43, i8 51, i8 48, i8 144, i8 138, i8 165, i8 251, i8 153, i8 243, i8 0, i8 0, i8 0, i8 144, i8 255, i8 255, i8 255]
@sse2_packssdw_128_1_b = private constant [16 x i8] [i8 144, i8 124, i8 53, i8 58, i8 154, i8 255, i8 255, i8 255, i8 202, i8 255, i8 255, i8 255, i8 182, i8 255, i8 255, i8 255]
@sse2_packssdw_128_1_r = private constant [16 x i8] [i8 0, i8 128, i8 0, i8 128, i8 243, i8 0, i8 144, i8 255, i8 255, i8 127, i8 154, i8 255, i8 202, i8 255, i8 182, i8 255]
@sse2_packssdw_128_1_name = private constant [20 x i8] c"sse2_packssdw_128_1\00"
@sse2_packssdw_128_avx_0_a = private constant [16 x i8] [i8 131, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 202, i8 0, i8 0, i8 0, i8 97, i8 0, i8 0, i8 0]
@sse2_packssdw_128_avx_0_b = private constant [16 x i8] [i8 164, i8 183, i8 187, i8 201, i8 24, i8 255, i8 255, i8 255, i8 26, i8 215, i8 146, i8 187, i8 69, i8 0, i8 0, i8 0]
@sse2_packssdw_128_avx_0_r = private constant [16 x i8] [i8 131, i8 255, i8 0, i8 0, i8 202, i8 0, i8 97, i8 0, i8 0, i8 128, i8 24, i8 255, i8 0, i8 128, i8 69, i8 0]
@sse2_packssdw_128_avx_0_name = private constant [24 x i8] c"sse2_packssdw_128_avx_0\00"
@sse2_packssdw_128_avx_1_a = private constant [16 x i8] [i8 107, i8 0, i8 0, i8 0, i8 38, i8 1, i8 0, i8 0, i8 243, i8 0, i8 0, i8 0, i8 4, i8 190, i8 33, i8 242]
@sse2_packssdw_128_avx_1_b = private constant [16 x i8] [i8 235, i8 255, i8 255, i8 255, i8 49, i8 255, i8 255, i8 255, i8 52, i8 255, i8 255, i8 255, i8 163, i8 0, i8 0, i8 0]
@sse2_packssdw_128_avx_1_r = private constant [16 x i8] [i8 107, i8 0, i8 38, i8 1, i8 243, i8 0, i8 0, i8 128, i8 235, i8 255, i8 49, i8 255, i8 52, i8 255, i8 163, i8 0]
@sse2_packssdw_128_avx_1_name = private constant [24 x i8] c"sse2_packssdw_128_avx_1\00"
@avx2_packssdw_0_a = private constant [32 x i8] [i8 253, i8 254, i8 255, i8 255, i8 32, i8 164, i8 140, i8 119, i8 0, i8 145, i8 55, i8 65, i8 193, i8 194, i8 9, i8 235, i8 141, i8 92, i8 4, i8 58, i8 69, i8 68, i8 251, i8 229, i8 31, i8 1, i8 0, i8 0, i8 185, i8 0, i8 0, i8 0]
@avx2_packssdw_0_b = private constant [32 x i8] [i8 82, i8 236, i8 177, i8 217, i8 106, i8 0, i8 0, i8 0, i8 150, i8 26, i8 204, i8 4, i8 247, i8 252, i8 117, i8 204, i8 176, i8 223, i8 220, i8 93, i8 139, i8 0, i8 0, i8 0, i8 213, i8 254, i8 255, i8 255, i8 115, i8 238, i8 10, i8 148]
@avx2_packssdw_0_r = private constant [32 x i8] [i8 253, i8 254, i8 255, i8 127, i8 255, i8 127, i8 0, i8 128, i8 0, i8 128, i8 106, i8 0, i8 255, i8 127, i8 0, i8 128, i8 255, i8 127, i8 0, i8 128, i8 31, i8 1, i8 185, i8 0, i8 255, i8 127, i8 139, i8 0, i8 213, i8 254, i8 0, i8 128]
@avx2_packssdw_0_name = private constant [16 x i8] c"avx2_packssdw_0\00"
@avx2_packssdw_1_a = private constant [32 x i8] [i8 246, i8 205, i8 50, i8 144, i8 214, i8 254, i8 81, i8 167, i8 131, i8 0, i8 0, i8 0, i8 24, i8 227, i8 85, i8 255, i8 147, i8 170, i8 128, i8 121, i8 59, i8 251, i8 181, i8 196, i8 142, i8 112, i8 87, i8 144, i8 7, i8 232, i8 95, i8 220]
@avx2_packssdw_1_b = private constant [32 x i8] [i8 231, i8 93, i8 116, i8 227, i8 52, i8 255, i8 255, i8 255, i8 136, i8 165, i8 69, i8 107, i8 65, i8 191, i8 113, i8 82, i8 215, i8 129, i8 23, i8 53, i8 93, i8 29, i8 224, i8 107, i8 119, i8 174, i8 195, i8 27, i8 78, i8 255, i8 255, i8 255]
@avx2_packssdw_1_r = private constant [32 x i8] [i8 0, i8 128, i8 0, i8 128, i8 131, i8 0, i8 0, i8 128, i8 0, i8 128, i8 52, i8 255, i8 255, i8 127, i8 255, i8 127, i8 255, i8 127, i8 0, i8 128, i8 0, i8 128, i8 0, i8 128, i8 255, i8 127, i8 255, i8 127, i8 255, i8 127, i8 78, i8 255]
@avx2_packssdw_1_name = private constant [16 x i8] c"avx2_packssdw_1\00"
@sse2_packuswb_128_0_a = private constant [16 x i8] [i8 78, i8 63, i8 109, i8 255, i8 135, i8 0, i8 160, i8 255, i8 111, i8 0, i8 55, i8 0, i8 253, i8 181, i8 88, i8 92]
@sse2_packuswb_128_0_b = private constant [16 x i8] [i8 56, i8 233, i8 248, i8 255, i8 215, i8 0, i8 133, i8 255, i8 104, i8 165, i8 71, i8 75, i8 183, i8 255, i8 112, i8 255]
@sse2_packuswb_128_0_r = private constant [16 x i8] [i8 255, i8 0, i8 135, i8 0, i8 111, i8 55, i8 0, i8 255, i8 0, i8 0, i8 215, i8 0, i8 0, i8 255, i8 0, i8 0]
@sse2_packuswb_128_0_name = private constant [20 x i8] c"sse2_packuswb_128_0\00"
@sse2_packuswb_128_1_a = private constant [16 x i8] [i8 11, i8 1, i8 182, i8 0, i8 178, i8 255, i8 170, i8 0, i8 194, i8 255, i8 250, i8 255, i8 188, i8 0, i8 133, i8 0]
@sse2_packuswb_128_1_b = private constant [16 x i8] [i8 66, i8 229, i8 204, i8 0, i8 214, i8 35, i8 1, i8 5, i8 154, i8 0, i8 197, i8 64, i8 126, i8 0, i8 68, i8 0]
@sse2_packuswb_128_1_r = private constant [16 x i8] [i8 255, i8 182, i8 0, i8 170, i8 0, i8 0, i8 188, i8 133, i8 0, i8 204, i8 255, i8 255, i8 154, i8 255, i8 126, i8 68]
@sse2_packuswb_128_1_name = private constant [20 x i8] c"sse2_packuswb_128_1\00"
@sse2_packuswb_128_avx_0_a = private constant [16 x i8] [i8 168, i8 0, i8 211, i8 255, i8 203, i8 0, i8 183, i8 0, i8 152, i8 255, i8 122, i8 255, i8 182, i8 0, i8 178, i8 147]
@sse2_packuswb_128_avx_0_b = private constant [16 x i8] [i8 42, i8 0, i8 187, i8 131, i8 7, i8 0, i8 65, i8 95, i8 188, i8 111, i8 135, i8 167, i8 228, i8 0, i8 18, i8 24]
@sse2_packuswb_128_avx_0_r = private constant [16 x i8] [i8 168, i8 0, i8 203, i8 183, i8 0, i8 0, i8 182, i8 0, i8 42, i8 0, i8 7, i8 255, i8 255, i8 0, i8 228, i8 255]
@sse2_packuswb_128_avx_0_name = private constant [24 x i8] c"sse2_packuswb_128_avx_0\00"
@sse2_packuswb_128_avx_1_a = private constant [16 x i8] [i8 137, i8 255, i8 26, i8 1, i8 122, i8 255, i8 206, i8 99, i8 5, i8 255, i8 176, i8 255, i8 29, i8 255, i8 202, i8 0]
@sse2_packuswb_128_avx_1_b = private constant [16 x i8] [i8 190, i8 255, i8 7, i8 255, i8 132, i8 255, i8 53, i8 69, i8 46, i8 255, i8 175, i8 255, i8 143, i8 255, i8 19, i8 1]
@sse2_packuswb_128_avx_1_r = private constant [16 x i8] [i8 0, i8 255, i8 0, i8 255, i8 0, i8 0, i8 0, i8 202, i8 0, i8 0, i8 0, i8 255, i8 0, i8 0, i8 0, i8 255]
@sse2_packuswb_128_avx_1_name = private constant [24 x i8] c"sse2_packuswb_128_avx_1\00"
@avx2_packuswb_0_a = private constant [32 x i8] [i8 109, i8 0, i8 94, i8 255, i8 220, i8 255, i8 203, i8 195, i8 203, i8 0, i8 75, i8 255, i8 188, i8 88, i8 170, i8 160, i8 104, i8 29, i8 244, i8 33, i8 19, i8 210, i8 37, i8 255, i8 250, i8 255, i8 41, i8 199, i8 50, i8 51, i8 181, i8 159]
@avx2_packuswb_0_b = private constant [32 x i8] [i8 111, i8 0, i8 83, i8 252, i8 155, i8 0, i8 125, i8 94, i8 84, i8 255, i8 218, i8 2, i8 234, i8 255, i8 133, i8 177, i8 68, i8 17, i8 86, i8 0, i8 47, i8 129, i8 90, i8 101, i8 41, i8 255, i8 221, i8 0, i8 156, i8 255, i8 8, i8 0]
@avx2_packuswb_0_r = private constant [32 x i8] [i8 109, i8 0, i8 0, i8 0, i8 203, i8 0, i8 255, i8 0, i8 111, i8 0, i8 155, i8 255, i8 0, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 255, i8 0, i8 255, i8 86, i8 0, i8 255, i8 0, i8 221, i8 0, i8 8]
@avx2_packuswb_0_name = private constant [16 x i8] c"avx2_packuswb_0\00"
@avx2_packuswb_1_a = private constant [32 x i8] [i8 233, i8 44, i8 134, i8 0, i8 57, i8 255, i8 130, i8 106, i8 127, i8 76, i8 37, i8 255, i8 90, i8 240, i8 21, i8 239, i8 218, i8 0, i8 136, i8 115, i8 137, i8 0, i8 252, i8 254, i8 114, i8 196, i8 42, i8 0, i8 174, i8 0, i8 120, i8 104]
@avx2_packuswb_1_b = private constant [32 x i8] [i8 117, i8 107, i8 231, i8 92, i8 35, i8 0, i8 75, i8 255, i8 124, i8 6, i8 151, i8 255, i8 217, i8 49, i8 178, i8 255, i8 136, i8 255, i8 7, i8 1, i8 98, i8 0, i8 43, i8 1, i8 221, i8 0, i8 205, i8 255, i8 194, i8 117, i8 237, i8 0]
@avx2_packuswb_1_r = private constant [32 x i8] [i8 255, i8 134, i8 0, i8 255, i8 255, i8 0, i8 0, i8 0, i8 255, i8 255, i8 35, i8 0, i8 255, i8 0, i8 255, i8 0, i8 218, i8 255, i8 137, i8 0, i8 0, i8 42, i8 174, i8 255, i8 0, i8 255, i8 98, i8 255, i8 221, i8 0, i8 255, i8 237]
@avx2_packuswb_1_name = private constant [16 x i8] c"avx2_packuswb_1\00"
@sse41_packusdw_0_a = private constant [16 x i8] [i8 70, i8 25, i8 40, i8 51, i8 66, i8 255, i8 255, i8 255, i8 162, i8 255, i8 255, i8 255, i8 45, i8 0, i8 0, i8 0]
@sse41_packusdw_0_b = private constant [16 x i8] [i8 10, i8 0, i8 0, i8 0, i8 97, i8 173, i8 0, i8 217, i8 39, i8 1, i8 0, i8 0, i8 209, i8 60, i8 65, i8 107]
@sse41_packusdw_0_r = private constant [16 x i8] [i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 45, i8 0, i8 10, i8 0, i8 0, i8 0, i8 39, i8 1, i8 255, i8 255]
@sse41_packusdw_0_name = private constant [17 x i8] c"sse41_packusdw_0\00"
@sse41_packusdw_1_a = private constant [16 x i8] [i8 216, i8 255, i8 255, i8 255, i8 151, i8 0, i8 0, i8 0, i8 203, i8 255, i8 255, i8 255, i8 208, i8 255, i8 255, i8 255]
@sse41_packusdw_1_b = private constant [16 x i8] [i8 28, i8 202, i8 168, i8 247, i8 172, i8 202, i8 15, i8 208, i8 39, i8 0, i8 0, i8 0, i8 229, i8 0, i8 0, i8 0]
@sse41_packusdw_1_r = private constant [16 x i8] [i8 0, i8 0, i8 151, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 39, i8 0, i8 229, i8 0]
@sse41_packusdw_1_name = private constant [17 x i8] c"sse41_packusdw_1\00"
@sse41_packusdw_avx_0_a = private constant [16 x i8] [i8 250, i8 0, i8 0, i8 0, i8 61, i8 209, i8 80, i8 164, i8 88, i8 0, i8 0, i8 0, i8 39, i8 0, i8 0, i8 0]
@sse41_packusdw_avx_0_b = private constant [16 x i8] [i8 221, i8 0, i8 0, i8 0, i8 221, i8 254, i8 255, i8 255, i8 151, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0]
@sse41_packusdw_avx_0_r = private constant [16 x i8] [i8 250, i8 0, i8 0, i8 0, i8 88, i8 0, i8 39, i8 0, i8 221, i8 0, i8 0, i8 0, i8 151, i8 0, i8 3, i8 0]
@sse41_packusdw_avx_0_name = private constant [21 x i8] c"sse41_packusdw_avx_0\00"
@sse41_packusdw_avx_1_a = private constant [16 x i8] [i8 6, i8 39, i8 232, i8 240, i8 31, i8 0, i8 0, i8 0, i8 67, i8 0, i8 0, i8 0, i8 212, i8 155, i8 197, i8 173]
@sse41_packusdw_avx_1_b = private constant [16 x i8] [i8 247, i8 255, i8 255, i8 255, i8 81, i8 255, i8 255, i8 255, i8 170, i8 192, i8 174, i8 97, i8 155, i8 100, i8 72, i8 22]
@sse41_packusdw_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 31, i8 0, i8 67, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255]
@sse41_packusdw_avx_1_name = private constant [21 x i8] c"sse41_packusdw_avx_1\00"
@avx2_packusdw_0_a = private constant [32 x i8] [i8 226, i8 255, i8 255, i8 255, i8 229, i8 255, i8 255, i8 255, i8 233, i8 0, i8 0, i8 0, i8 31, i8 0, i8 0, i8 0, i8 204, i8 0, i8 0, i8 0, i8 83, i8 178, i8 248, i8 4, i8 105, i8 255, i8 255, i8 255, i8 106, i8 197, i8 23, i8 224]
@avx2_packusdw_0_b = private constant [32 x i8] [i8 13, i8 1, i8 0, i8 0, i8 167, i8 100, i8 156, i8 12, i8 79, i8 0, i8 0, i8 0, i8 183, i8 255, i8 255, i8 255, i8 246, i8 254, i8 255, i8 255, i8 212, i8 254, i8 255, i8 255, i8 199, i8 0, i8 0, i8 0, i8 245, i8 0, i8 0, i8 0]
@avx2_packusdw_0_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 233, i8 0, i8 31, i8 0, i8 13, i8 1, i8 255, i8 255, i8 79, i8 0, i8 0, i8 0, i8 204, i8 0, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 199, i8 0, i8 245, i8 0]
@avx2_packusdw_0_name = private constant [16 x i8] c"avx2_packusdw_0\00"
@avx2_packusdw_1_a = private constant [32 x i8] [i8 82, i8 254, i8 84, i8 192, i8 1, i8 0, i8 0, i8 0, i8 191, i8 0, i8 0, i8 0, i8 61, i8 71, i8 254, i8 180, i8 176, i8 255, i8 255, i8 255, i8 63, i8 0, i8 0, i8 0, i8 234, i8 255, i8 255, i8 255, i8 23, i8 22, i8 138, i8 54]
@avx2_packusdw_1_b = private constant [32 x i8] [i8 217, i8 0, i8 0, i8 0, i8 219, i8 254, i8 255, i8 255, i8 186, i8 255, i8 255, i8 255, i8 242, i8 255, i8 255, i8 255, i8 143, i8 255, i8 255, i8 255, i8 236, i8 0, i8 0, i8 0, i8 223, i8 15, i8 59, i8 100, i8 85, i8 255, i8 255, i8 255]
@avx2_packusdw_1_r = private constant [32 x i8] [i8 0, i8 0, i8 1, i8 0, i8 191, i8 0, i8 0, i8 0, i8 217, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 63, i8 0, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 236, i8 0, i8 255, i8 255, i8 0, i8 0]
@avx2_packusdw_1_name = private constant [16 x i8] c"avx2_packusdw_1\00"
@sse2_psad_bw_0_a = private constant [16 x i8] [i8 151, i8 83, i8 81, i8 172, i8 50, i8 148, i8 36, i8 105, i8 243, i8 8, i8 110, i8 158, i8 223, i8 128, i8 110, i8 230]
@sse2_psad_bw_0_b = private constant [16 x i8] [i8 218, i8 221, i8 37, i8 83, i8 160, i8 102, i8 46, i8 212, i8 229, i8 14, i8 74, i8 187, i8 255, i8 241, i8 138, i8 45]
@sse2_psad_bw_0_r = private constant [16 x i8] [i8 99, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 187, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psad_bw_0_name = private constant [15 x i8] c"sse2_psad_bw_0\00"
@sse2_psad_bw_1_a = private constant [16 x i8] [i8 85, i8 136, i8 37, i8 81, i8 117, i8 160, i8 106, i8 24, i8 13, i8 153, i8 136, i8 166, i8 103, i8 95, i8 183, i8 135]
@sse2_psad_bw_1_b = private constant [16 x i8] [i8 102, i8 112, i8 253, i8 255, i8 176, i8 21, i8 158, i8 27, i8 215, i8 164, i8 179, i8 81, i8 69, i8 79, i8 131, i8 202]
@sse2_psad_bw_1_r = private constant [16 x i8] [i8 172, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 254, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psad_bw_1_name = private constant [15 x i8] c"sse2_psad_bw_1\00"
@sse2_psad_bw_avx_0_a = private constant [16 x i8] [i8 87, i8 134, i8 59, i8 14, i8 212, i8 177, i8 156, i8 162, i8 72, i8 2, i8 21, i8 211, i8 150, i8 242, i8 65, i8 90]
@sse2_psad_bw_avx_0_b = private constant [16 x i8] [i8 50, i8 162, i8 32, i8 20, i8 217, i8 83, i8 252, i8 70, i8 79, i8 50, i8 186, i8 102, i8 72, i8 166, i8 177, i8 244]
@sse2_psad_bw_avx_0_r = private constant [16 x i8] [i8 129, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 237, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psad_bw_avx_0_name = private constant [19 x i8] c"sse2_psad_bw_avx_0\00"
@sse2_psad_bw_avx_1_a = private constant [16 x i8] [i8 159, i8 82, i8 9, i8 72, i8 155, i8 242, i8 2, i8 97, i8 87, i8 234, i8 225, i8 76, i8 204, i8 102, i8 144, i8 111]
@sse2_psad_bw_avx_1_b = private constant [16 x i8] [i8 146, i8 41, i8 45, i8 1, i8 104, i8 47, i8 178, i8 242, i8 79, i8 150, i8 63, i8 150, i8 187, i8 253, i8 194, i8 177]
@sse2_psad_bw_avx_1_r = private constant [16 x i8] [i8 216, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 100, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psad_bw_avx_1_name = private constant [19 x i8] c"sse2_psad_bw_avx_1\00"
@avx2_psad_bw_0_a = private constant [32 x i8] [i8 154, i8 204, i8 25, i8 149, i8 102, i8 78, i8 232, i8 88, i8 144, i8 195, i8 155, i8 7, i8 16, i8 152, i8 190, i8 93, i8 215, i8 97, i8 148, i8 110, i8 221, i8 140, i8 160, i8 171, i8 5, i8 125, i8 40, i8 179, i8 82, i8 6, i8 94, i8 167]
@avx2_psad_bw_0_b = private constant [32 x i8] [i8 93, i8 146, i8 70, i8 186, i8 4, i8 73, i8 32, i8 147, i8 144, i8 28, i8 142, i8 35, i8 116, i8 252, i8 212, i8 25, i8 94, i8 112, i8 3, i8 21, i8 76, i8 183, i8 68, i8 12, i8 134, i8 230, i8 79, i8 188, i8 250, i8 49, i8 139, i8 236]
@avx2_psad_bw_0_r = private constant [32 x i8] [i8 51, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 242, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 41, i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 95, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psad_bw_0_name = private constant [15 x i8] c"avx2_psad_bw_0\00"
@avx2_psad_bw_1_a = private constant [32 x i8] [i8 58, i8 126, i8 59, i8 147, i8 219, i8 144, i8 129, i8 221, i8 164, i8 69, i8 209, i8 36, i8 246, i8 74, i8 20, i8 2, i8 205, i8 217, i8 101, i8 126, i8 127, i8 234, i8 216, i8 151, i8 208, i8 199, i8 113, i8 119, i8 250, i8 37, i8 69, i8 124]
@avx2_psad_bw_1_b = private constant [32 x i8] [i8 52, i8 183, i8 215, i8 129, i8 137, i8 221, i8 91, i8 128, i8 73, i8 242, i8 196, i8 112, i8 238, i8 195, i8 152, i8 62, i8 138, i8 32, i8 173, i8 201, i8 75, i8 120, i8 78, i8 164, i8 162, i8 171, i8 160, i8 250, i8 185, i8 88, i8 103, i8 245]
@avx2_psad_bw_1_r = private constant [32 x i8] [i8 15, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 162, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 204, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 11, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psad_bw_1_name = private constant [15 x i8] c"avx2_psad_bw_1\00"
@ssse3_pmul_hr_sw_128_0_a = private constant [16 x i8] [i8 192, i8 218, i8 188, i8 249, i8 22, i8 55, i8 111, i8 146, i8 233, i8 52, i8 59, i8 171, i8 240, i8 74, i8 86, i8 85]
@ssse3_pmul_hr_sw_128_0_b = private constant [16 x i8] [i8 27, i8 0, i8 154, i8 244, i8 68, i8 25, i8 239, i8 74, i8 184, i8 28, i8 234, i8 172, i8 33, i8 133, i8 50, i8 91]
@ssse3_pmul_hr_sw_128_0_r = private constant [16 x i8] [i8 248, i8 255, i8 143, i8 0, i8 224, i8 10, i8 220, i8 191, i8 223, i8 11, i8 6, i8 55, i8 17, i8 184, i8 204, i8 60]
@ssse3_pmul_hr_sw_128_0_name = private constant [23 x i8] c"ssse3_pmul_hr_sw_128_0\00"
@ssse3_pmul_hr_sw_128_1_a = private constant [16 x i8] [i8 134, i8 251, i8 51, i8 250, i8 79, i8 61, i8 14, i8 123, i8 55, i8 238, i8 121, i8 170, i8 25, i8 60, i8 63, i8 132]
@ssse3_pmul_hr_sw_128_1_b = private constant [16 x i8] [i8 177, i8 127, i8 165, i8 252, i8 83, i8 117, i8 146, i8 87, i8 158, i8 113, i8 12, i8 132, i8 217, i8 171, i8 109, i8 252]
@ssse3_pmul_hr_sw_128_1_r = private constant [16 x i8] [i8 137, i8 251, i8 39, i8 0, i8 50, i8 56, i8 48, i8 84, i8 55, i8 240, i8 211, i8 82, i8 125, i8 216, i8 117, i8 3]
@ssse3_pmul_hr_sw_128_1_name = private constant [23 x i8] c"ssse3_pmul_hr_sw_128_1\00"
@ssse3_pmul_hr_sw_128_avx_0_a = private constant [16 x i8] [i8 87, i8 22, i8 212, i8 56, i8 123, i8 161, i8 189, i8 167, i8 231, i8 32, i8 171, i8 192, i8 88, i8 180, i8 184, i8 26]
@ssse3_pmul_hr_sw_128_avx_0_b = private constant [16 x i8] [i8 36, i8 103, i8 204, i8 34, i8 115, i8 8, i8 199, i8 140, i8 54, i8 246, i8 218, i8 128, i8 75, i8 197, i8 110, i8 201]
@ssse3_pmul_hr_sw_128_avx_0_r = private constant [16 x i8] [i8 0, i8 18, i8 115, i8 15, i8 195, i8 249, i8 115, i8 79, i8 124, i8 253, i8 233, i8 62, i8 179, i8 34, i8 156, i8 244]
@ssse3_pmul_hr_sw_128_avx_0_name = private constant [27 x i8] c"ssse3_pmul_hr_sw_128_avx_0\00"
@ssse3_pmul_hr_sw_128_avx_1_a = private constant [16 x i8] [i8 145, i8 226, i8 63, i8 102, i8 241, i8 177, i8 252, i8 40, i8 188, i8 114, i8 253, i8 69, i8 249, i8 237, i8 221, i8 232]
@ssse3_pmul_hr_sw_128_avx_1_b = private constant [16 x i8] [i8 111, i8 208, i8 99, i8 61, i8 60, i8 97, i8 136, i8 213, i8 164, i8 13, i8 15, i8 195, i8 75, i8 11, i8 55, i8 147]
@ssse3_pmul_hr_sw_128_avx_1_r = private constant [16 x i8] [i8 240, i8 10, i8 9, i8 49, i8 180, i8 196, i8 103, i8 242, i8 58, i8 12, i8 174, i8 222, i8 105, i8 254, i8 170, i8 19]
@ssse3_pmul_hr_sw_128_avx_1_name = private constant [27 x i8] c"ssse3_pmul_hr_sw_128_avx_1\00"
@avx2_pmul_hr_sw_0_a = private constant [32 x i8] [i8 22, i8 227, i8 223, i8 67, i8 18, i8 124, i8 143, i8 225, i8 153, i8 168, i8 141, i8 123, i8 219, i8 74, i8 241, i8 59, i8 156, i8 119, i8 156, i8 192, i8 2, i8 251, i8 190, i8 211, i8 126, i8 252, i8 212, i8 233, i8 219, i8 12, i8 200, i8 92]
@avx2_pmul_hr_sw_0_b = private constant [32 x i8] [i8 247, i8 36, i8 251, i8 164, i8 33, i8 52, i8 63, i8 254, i8 107, i8 162, i8 177, i8 152, i8 143, i8 50, i8 101, i8 163, i8 137, i8 207, i8 163, i8 243, i8 41, i8 31, i8 254, i8 252, i8 193, i8 221, i8 161, i8 53, i8 108, i8 208, i8 13, i8 226]
@avx2_pmul_hr_sw_0_r = private constant [32 x i8] [i8 166, i8 247, i8 189, i8 207, i8 135, i8 50, i8 107, i8 0, i8 231, i8 63, i8 72, i8 156, i8 145, i8 29, i8 162, i8 212, i8 182, i8 210, i8 31, i8 6, i8 201, i8 254, i8 10, i8 1, i8 240, i8 0, i8 182, i8 246, i8 57, i8 251, i8 75, i8 234]
@avx2_pmul_hr_sw_0_name = private constant [18 x i8] c"avx2_pmul_hr_sw_0\00"
@avx2_pmul_hr_sw_1_a = private constant [32 x i8] [i8 232, i8 132, i8 84, i8 103, i8 69, i8 26, i8 165, i8 87, i8 135, i8 86, i8 182, i8 119, i8 3, i8 57, i8 169, i8 0, i8 237, i8 29, i8 107, i8 210, i8 33, i8 174, i8 78, i8 158, i8 247, i8 20, i8 80, i8 204, i8 92, i8 205, i8 102, i8 161]
@avx2_pmul_hr_sw_1_b = private constant [32 x i8] [i8 204, i8 33, i8 32, i8 110, i8 78, i8 210, i8 84, i8 228, i8 20, i8 172, i8 170, i8 253, i8 207, i8 85, i8 162, i8 18, i8 188, i8 97, i8 50, i8 60, i8 55, i8 14, i8 8, i8 54, i8 130, i8 191, i8 225, i8 5, i8 142, i8 133, i8 201, i8 22]
@avx2_pmul_hr_sw_1_r = private constant [32 x i8] [i8 128, i8 223, i8 230, i8 88, i8 159, i8 246, i8 13, i8 237, i8 69, i8 199, i8 209, i8 253, i8 56, i8 38, i8 25, i8 0, i8 218, i8 22, i8 144, i8 234, i8 232, i8 246, i8 195, i8 214, i8 112, i8 245, i8 160, i8 253, i8 113, i8 48, i8 41, i8 239]
@avx2_pmul_hr_sw_1_name = private constant [18 x i8] c"avx2_pmul_hr_sw_1\00"
@sse2_pavg_b_0_a = private constant [16 x i8] [i8 140, i8 192, i8 189, i8 56, i8 82, i8 31, i8 108, i8 105, i8 33, i8 51, i8 76, i8 203, i8 69, i8 1, i8 70, i8 26]
@sse2_pavg_b_0_b = private constant [16 x i8] [i8 225, i8 191, i8 77, i8 22, i8 4, i8 198, i8 163, i8 66, i8 244, i8 168, i8 32, i8 63, i8 181, i8 96, i8 232, i8 101]
@sse2_pavg_b_0_r = private constant [16 x i8] [i8 183, i8 192, i8 133, i8 39, i8 43, i8 115, i8 136, i8 86, i8 139, i8 110, i8 54, i8 133, i8 125, i8 49, i8 151, i8 64]
@sse2_pavg_b_0_name = private constant [14 x i8] c"sse2_pavg_b_0\00"
@sse2_pavg_b_1_a = private constant [16 x i8] [i8 123, i8 218, i8 206, i8 160, i8 222, i8 83, i8 189, i8 143, i8 97, i8 78, i8 96, i8 219, i8 134, i8 29, i8 232, i8 173]
@sse2_pavg_b_1_b = private constant [16 x i8] [i8 80, i8 166, i8 74, i8 139, i8 60, i8 158, i8 176, i8 5, i8 28, i8 110, i8 147, i8 217, i8 196, i8 174, i8 82, i8 190]
@sse2_pavg_b_1_r = private constant [16 x i8] [i8 102, i8 192, i8 140, i8 150, i8 141, i8 121, i8 183, i8 74, i8 63, i8 94, i8 122, i8 218, i8 165, i8 102, i8 157, i8 182]
@sse2_pavg_b_1_name = private constant [14 x i8] c"sse2_pavg_b_1\00"
@sse2_pavg_b_avx_0_a = private constant [16 x i8] [i8 70, i8 77, i8 203, i8 48, i8 196, i8 191, i8 43, i8 38, i8 143, i8 255, i8 27, i8 188, i8 102, i8 245, i8 193, i8 214]
@sse2_pavg_b_avx_0_b = private constant [16 x i8] [i8 133, i8 133, i8 138, i8 171, i8 187, i8 65, i8 89, i8 37, i8 185, i8 177, i8 247, i8 56, i8 42, i8 145, i8 146, i8 121]
@sse2_pavg_b_avx_0_r = private constant [16 x i8] [i8 102, i8 105, i8 171, i8 110, i8 192, i8 128, i8 66, i8 38, i8 164, i8 216, i8 137, i8 122, i8 72, i8 195, i8 170, i8 168]
@sse2_pavg_b_avx_0_name = private constant [18 x i8] c"sse2_pavg_b_avx_0\00"
@sse2_pavg_b_avx_1_a = private constant [16 x i8] [i8 39, i8 113, i8 249, i8 250, i8 10, i8 155, i8 83, i8 4, i8 36, i8 123, i8 46, i8 105, i8 3, i8 18, i8 210, i8 15]
@sse2_pavg_b_avx_1_b = private constant [16 x i8] [i8 21, i8 155, i8 44, i8 12, i8 196, i8 64, i8 39, i8 107, i8 209, i8 29, i8 225, i8 85, i8 112, i8 100, i8 167, i8 218]
@sse2_pavg_b_avx_1_r = private constant [16 x i8] [i8 30, i8 134, i8 147, i8 131, i8 103, i8 110, i8 61, i8 56, i8 123, i8 76, i8 136, i8 95, i8 58, i8 59, i8 189, i8 117]
@sse2_pavg_b_avx_1_name = private constant [18 x i8] c"sse2_pavg_b_avx_1\00"
@avx2_pavg_b_0_a = private constant [32 x i8] [i8 171, i8 160, i8 240, i8 26, i8 163, i8 251, i8 104, i8 84, i8 97, i8 115, i8 248, i8 34, i8 96, i8 238, i8 185, i8 227, i8 11, i8 39, i8 151, i8 143, i8 159, i8 149, i8 24, i8 203, i8 92, i8 167, i8 173, i8 143, i8 144, i8 209, i8 71, i8 158]
@avx2_pavg_b_0_b = private constant [32 x i8] [i8 75, i8 1, i8 77, i8 202, i8 218, i8 120, i8 164, i8 8, i8 150, i8 78, i8 161, i8 65, i8 200, i8 46, i8 177, i8 154, i8 185, i8 27, i8 59, i8 89, i8 211, i8 4, i8 5, i8 70, i8 65, i8 205, i8 57, i8 160, i8 43, i8 191, i8 50, i8 245]
@avx2_pavg_b_0_r = private constant [32 x i8] [i8 123, i8 81, i8 159, i8 114, i8 191, i8 186, i8 134, i8 46, i8 124, i8 97, i8 205, i8 50, i8 148, i8 142, i8 181, i8 191, i8 98, i8 33, i8 105, i8 116, i8 185, i8 77, i8 15, i8 137, i8 79, i8 186, i8 115, i8 152, i8 94, i8 200, i8 61, i8 202]
@avx2_pavg_b_0_name = private constant [14 x i8] c"avx2_pavg_b_0\00"
@avx2_pavg_b_1_a = private constant [32 x i8] [i8 227, i8 244, i8 255, i8 71, i8 118, i8 181, i8 147, i8 156, i8 128, i8 229, i8 203, i8 10, i8 159, i8 198, i8 238, i8 9, i8 133, i8 136, i8 66, i8 25, i8 116, i8 109, i8 169, i8 223, i8 179, i8 71, i8 172, i8 249, i8 221, i8 143, i8 84, i8 46]
@avx2_pavg_b_1_b = private constant [32 x i8] [i8 7, i8 38, i8 122, i8 4, i8 135, i8 224, i8 253, i8 16, i8 45, i8 10, i8 151, i8 118, i8 49, i8 169, i8 88, i8 214, i8 5, i8 233, i8 30, i8 66, i8 125, i8 199, i8 114, i8 229, i8 7, i8 155, i8 33, i8 103, i8 39, i8 179, i8 89, i8 72]
@avx2_pavg_b_1_r = private constant [32 x i8] [i8 117, i8 141, i8 189, i8 38, i8 127, i8 203, i8 200, i8 86, i8 87, i8 120, i8 177, i8 64, i8 104, i8 184, i8 163, i8 112, i8 69, i8 185, i8 48, i8 46, i8 121, i8 154, i8 142, i8 226, i8 93, i8 113, i8 103, i8 176, i8 130, i8 161, i8 87, i8 59]
@avx2_pavg_b_1_name = private constant [14 x i8] c"avx2_pavg_b_1\00"
@ssse3_psign_b_128_0_a = private constant [16 x i8] [i8 4, i8 179, i8 151, i8 48, i8 244, i8 254, i8 204, i8 114, i8 43, i8 200, i8 236, i8 147, i8 187, i8 134, i8 119, i8 152]
@ssse3_psign_b_128_0_b = private constant [16 x i8] [i8 130, i8 34, i8 146, i8 177, i8 193, i8 51, i8 151, i8 12, i8 234, i8 120, i8 117, i8 183, i8 155, i8 4, i8 96, i8 168]
@ssse3_psign_b_128_0_r = private constant [16 x i8] [i8 252, i8 179, i8 105, i8 208, i8 12, i8 254, i8 52, i8 114, i8 213, i8 200, i8 236, i8 109, i8 69, i8 134, i8 119, i8 104]
@ssse3_psign_b_128_0_name = private constant [20 x i8] c"ssse3_psign_b_128_0\00"
@ssse3_psign_b_128_1_a = private constant [16 x i8] [i8 80, i8 228, i8 101, i8 224, i8 127, i8 18, i8 245, i8 7, i8 249, i8 101, i8 46, i8 243, i8 142, i8 80, i8 37, i8 221]
@ssse3_psign_b_128_1_b = private constant [16 x i8] [i8 20, i8 200, i8 120, i8 15, i8 239, i8 91, i8 1, i8 82, i8 21, i8 190, i8 206, i8 234, i8 137, i8 103, i8 79, i8 78]
@ssse3_psign_b_128_1_r = private constant [16 x i8] [i8 80, i8 28, i8 101, i8 224, i8 129, i8 18, i8 245, i8 7, i8 249, i8 155, i8 210, i8 13, i8 114, i8 80, i8 37, i8 221]
@ssse3_psign_b_128_1_name = private constant [20 x i8] c"ssse3_psign_b_128_1\00"
@ssse3_psign_b_128_avx_0_a = private constant [16 x i8] [i8 64, i8 123, i8 237, i8 138, i8 178, i8 235, i8 134, i8 123, i8 95, i8 134, i8 51, i8 245, i8 246, i8 60, i8 141, i8 70]
@ssse3_psign_b_128_avx_0_b = private constant [16 x i8] [i8 43, i8 203, i8 23, i8 66, i8 64, i8 61, i8 58, i8 20, i8 53, i8 47, i8 154, i8 200, i8 220, i8 101, i8 166, i8 126]
@ssse3_psign_b_128_avx_0_r = private constant [16 x i8] [i8 64, i8 133, i8 237, i8 138, i8 178, i8 235, i8 134, i8 123, i8 95, i8 134, i8 205, i8 11, i8 10, i8 60, i8 115, i8 70]
@ssse3_psign_b_128_avx_0_name = private constant [24 x i8] c"ssse3_psign_b_128_avx_0\00"
@ssse3_psign_b_128_avx_1_a = private constant [16 x i8] [i8 131, i8 18, i8 152, i8 39, i8 157, i8 134, i8 108, i8 53, i8 151, i8 187, i8 34, i8 30, i8 185, i8 30, i8 190, i8 242]
@ssse3_psign_b_128_avx_1_b = private constant [16 x i8] [i8 222, i8 148, i8 198, i8 188, i8 189, i8 112, i8 171, i8 201, i8 210, i8 149, i8 227, i8 98, i8 175, i8 203, i8 204, i8 36]
@ssse3_psign_b_128_avx_1_r = private constant [16 x i8] [i8 125, i8 238, i8 104, i8 217, i8 99, i8 134, i8 148, i8 203, i8 105, i8 69, i8 222, i8 30, i8 71, i8 226, i8 66, i8 242]
@ssse3_psign_b_128_avx_1_name = private constant [24 x i8] c"ssse3_psign_b_128_avx_1\00"
@avx2_psign_b_0_a = private constant [32 x i8] [i8 39, i8 40, i8 133, i8 37, i8 201, i8 192, i8 169, i8 98, i8 210, i8 159, i8 167, i8 16, i8 81, i8 17, i8 150, i8 53, i8 163, i8 186, i8 206, i8 98, i8 95, i8 62, i8 13, i8 97, i8 36, i8 229, i8 246, i8 93, i8 123, i8 51, i8 219, i8 237]
@avx2_psign_b_0_b = private constant [32 x i8] [i8 176, i8 9, i8 161, i8 216, i8 158, i8 246, i8 9, i8 236, i8 252, i8 25, i8 66, i8 73, i8 80, i8 189, i8 181, i8 209, i8 45, i8 37, i8 213, i8 69, i8 7, i8 184, i8 216, i8 113, i8 164, i8 192, i8 198, i8 83, i8 29, i8 234, i8 36, i8 238]
@avx2_psign_b_0_r = private constant [32 x i8] [i8 217, i8 40, i8 123, i8 219, i8 55, i8 64, i8 169, i8 158, i8 46, i8 159, i8 167, i8 16, i8 81, i8 239, i8 106, i8 203, i8 163, i8 186, i8 50, i8 98, i8 95, i8 194, i8 243, i8 97, i8 220, i8 27, i8 10, i8 93, i8 123, i8 205, i8 219, i8 19]
@avx2_psign_b_0_name = private constant [15 x i8] c"avx2_psign_b_0\00"
@avx2_psign_b_1_a = private constant [32 x i8] [i8 147, i8 73, i8 195, i8 21, i8 95, i8 224, i8 48, i8 106, i8 131, i8 40, i8 3, i8 113, i8 191, i8 225, i8 202, i8 149, i8 87, i8 8, i8 196, i8 119, i8 204, i8 32, i8 255, i8 38, i8 19, i8 21, i8 148, i8 181, i8 213, i8 137, i8 107, i8 211]
@avx2_psign_b_1_b = private constant [32 x i8] [i8 21, i8 245, i8 128, i8 135, i8 155, i8 122, i8 59, i8 28, i8 110, i8 34, i8 158, i8 95, i8 111, i8 214, i8 174, i8 0, i8 149, i8 198, i8 212, i8 205, i8 127, i8 124, i8 206, i8 66, i8 60, i8 176, i8 36, i8 101, i8 0, i8 38, i8 82, i8 123]
@avx2_psign_b_1_r = private constant [32 x i8] [i8 147, i8 183, i8 61, i8 235, i8 161, i8 224, i8 48, i8 106, i8 131, i8 40, i8 253, i8 113, i8 191, i8 31, i8 54, i8 0, i8 169, i8 248, i8 60, i8 137, i8 204, i8 32, i8 1, i8 38, i8 19, i8 235, i8 148, i8 181, i8 0, i8 137, i8 107, i8 211]
@avx2_psign_b_1_name = private constant [15 x i8] c"avx2_psign_b_1\00"
@sse2_pavg_w_0_a = private constant [16 x i8] [i8 201, i8 236, i8 151, i8 198, i8 118, i8 217, i8 28, i8 178, i8 52, i8 2, i8 224, i8 53, i8 217, i8 117, i8 213, i8 35]
@sse2_pavg_w_0_b = private constant [16 x i8] [i8 225, i8 62, i8 73, i8 13, i8 115, i8 106, i8 32, i8 82, i8 88, i8 141, i8 19, i8 183, i8 79, i8 235, i8 251, i8 40]
@sse2_pavg_w_0_r = private constant [16 x i8] [i8 213, i8 149, i8 240, i8 105, i8 245, i8 161, i8 30, i8 130, i8 198, i8 71, i8 122, i8 118, i8 148, i8 176, i8 104, i8 38]
@sse2_pavg_w_0_name = private constant [14 x i8] c"sse2_pavg_w_0\00"
@sse2_pavg_w_1_a = private constant [16 x i8] [i8 186, i8 64, i8 23, i8 38, i8 57, i8 6, i8 38, i8 249, i8 48, i8 79, i8 185, i8 217, i8 63, i8 162, i8 156, i8 108]
@sse2_pavg_w_1_b = private constant [16 x i8] [i8 22, i8 185, i8 100, i8 31, i8 41, i8 76, i8 243, i8 9, i8 73, i8 230, i8 137, i8 152, i8 197, i8 112, i8 133, i8 123]
@sse2_pavg_w_1_r = private constant [16 x i8] [i8 232, i8 124, i8 190, i8 34, i8 49, i8 41, i8 141, i8 129, i8 189, i8 154, i8 33, i8 185, i8 130, i8 137, i8 17, i8 116]
@sse2_pavg_w_1_name = private constant [14 x i8] c"sse2_pavg_w_1\00"
@sse2_pavg_w_avx_0_a = private constant [16 x i8] [i8 238, i8 191, i8 208, i8 117, i8 184, i8 67, i8 179, i8 235, i8 208, i8 166, i8 108, i8 127, i8 231, i8 185, i8 76, i8 200]
@sse2_pavg_w_avx_0_b = private constant [16 x i8] [i8 27, i8 94, i8 243, i8 182, i8 135, i8 180, i8 7, i8 169, i8 248, i8 108, i8 118, i8 19, i8 200, i8 173, i8 15, i8 189]
@sse2_pavg_w_avx_0_r = private constant [16 x i8] [i8 5, i8 143, i8 98, i8 150, i8 32, i8 124, i8 93, i8 202, i8 228, i8 137, i8 113, i8 73, i8 216, i8 179, i8 174, i8 194]
@sse2_pavg_w_avx_0_name = private constant [18 x i8] c"sse2_pavg_w_avx_0\00"
@sse2_pavg_w_avx_1_a = private constant [16 x i8] [i8 65, i8 85, i8 80, i8 105, i8 35, i8 201, i8 110, i8 68, i8 120, i8 188, i8 115, i8 123, i8 113, i8 86, i8 139, i8 250]
@sse2_pavg_w_avx_1_b = private constant [16 x i8] [i8 9, i8 157, i8 231, i8 242, i8 192, i8 184, i8 240, i8 207, i8 118, i8 94, i8 148, i8 123, i8 157, i8 69, i8 199, i8 40]
@sse2_pavg_w_avx_1_r = private constant [16 x i8] [i8 37, i8 121, i8 28, i8 174, i8 242, i8 192, i8 47, i8 138, i8 119, i8 141, i8 132, i8 123, i8 7, i8 78, i8 169, i8 145]
@sse2_pavg_w_avx_1_name = private constant [18 x i8] c"sse2_pavg_w_avx_1\00"
@avx2_pavg_w_0_a = private constant [32 x i8] [i8 206, i8 201, i8 67, i8 15, i8 169, i8 220, i8 55, i8 172, i8 83, i8 63, i8 185, i8 181, i8 122, i8 10, i8 210, i8 152, i8 240, i8 195, i8 95, i8 22, i8 12, i8 110, i8 49, i8 237, i8 65, i8 252, i8 185, i8 33, i8 118, i8 128, i8 247, i8 43]
@avx2_pavg_w_0_b = private constant [32 x i8] [i8 146, i8 240, i8 90, i8 225, i8 249, i8 153, i8 226, i8 214, i8 193, i8 24, i8 227, i8 58, i8 200, i8 161, i8 89, i8 86, i8 221, i8 226, i8 220, i8 79, i8 14, i8 131, i8 75, i8 207, i8 172, i8 64, i8 104, i8 254, i8 43, i8 69, i8 201, i8 5]
@avx2_pavg_w_0_r = private constant [32 x i8] [i8 48, i8 221, i8 79, i8 120, i8 81, i8 187, i8 141, i8 193, i8 10, i8 44, i8 78, i8 120, i8 33, i8 86, i8 150, i8 119, i8 103, i8 211, i8 30, i8 51, i8 141, i8 120, i8 62, i8 222, i8 119, i8 158, i8 17, i8 144, i8 209, i8 98, i8 224, i8 24]
@avx2_pavg_w_0_name = private constant [14 x i8] c"avx2_pavg_w_0\00"
@avx2_pavg_w_1_a = private constant [32 x i8] [i8 240, i8 240, i8 72, i8 6, i8 141, i8 46, i8 14, i8 49, i8 205, i8 111, i8 45, i8 28, i8 39, i8 65, i8 54, i8 37, i8 156, i8 42, i8 23, i8 6, i8 55, i8 141, i8 112, i8 239, i8 163, i8 138, i8 115, i8 10, i8 136, i8 148, i8 118, i8 135]
@avx2_pavg_w_1_b = private constant [32 x i8] [i8 234, i8 112, i8 205, i8 65, i8 194, i8 167, i8 104, i8 202, i8 69, i8 10, i8 185, i8 92, i8 211, i8 230, i8 115, i8 96, i8 45, i8 232, i8 119, i8 111, i8 138, i8 18, i8 162, i8 170, i8 70, i8 36, i8 177, i8 215, i8 188, i8 112, i8 62, i8 165]
@avx2_pavg_w_1_r = private constant [32 x i8] [i8 237, i8 176, i8 11, i8 36, i8 40, i8 107, i8 187, i8 125, i8 9, i8 61, i8 115, i8 60, i8 253, i8 147, i8 213, i8 66, i8 101, i8 137, i8 199, i8 58, i8 225, i8 79, i8 9, i8 205, i8 117, i8 87, i8 18, i8 113, i8 162, i8 130, i8 90, i8 150]
@avx2_pavg_w_1_name = private constant [14 x i8] c"avx2_pavg_w_1\00"
@ssse3_psign_w_128_0_a = private constant [16 x i8] [i8 27, i8 66, i8 10, i8 195, i8 232, i8 28, i8 147, i8 122, i8 15, i8 141, i8 96, i8 133, i8 186, i8 136, i8 0, i8 227]
@ssse3_psign_w_128_0_b = private constant [16 x i8] [i8 5, i8 187, i8 136, i8 187, i8 247, i8 214, i8 126, i8 221, i8 22, i8 40, i8 157, i8 9, i8 176, i8 154, i8 130, i8 34]
@ssse3_psign_w_128_0_r = private constant [16 x i8] [i8 229, i8 189, i8 246, i8 60, i8 24, i8 227, i8 109, i8 133, i8 15, i8 141, i8 96, i8 133, i8 70, i8 119, i8 0, i8 227]
@ssse3_psign_w_128_0_name = private constant [20 x i8] c"ssse3_psign_w_128_0\00"
@ssse3_psign_w_128_1_a = private constant [16 x i8] [i8 193, i8 127, i8 78, i8 184, i8 106, i8 111, i8 40, i8 112, i8 138, i8 123, i8 173, i8 112, i8 189, i8 192, i8 81, i8 107]
@ssse3_psign_w_128_1_b = private constant [16 x i8] [i8 190, i8 154, i8 169, i8 105, i8 44, i8 124, i8 3, i8 33, i8 245, i8 149, i8 33, i8 32, i8 165, i8 101, i8 224, i8 142]
@ssse3_psign_w_128_1_r = private constant [16 x i8] [i8 63, i8 128, i8 78, i8 184, i8 106, i8 111, i8 40, i8 112, i8 118, i8 132, i8 173, i8 112, i8 189, i8 192, i8 175, i8 148]
@ssse3_psign_w_128_1_name = private constant [20 x i8] c"ssse3_psign_w_128_1\00"
@ssse3_psign_w_128_avx_0_a = private constant [16 x i8] [i8 109, i8 236, i8 208, i8 11, i8 95, i8 198, i8 220, i8 175, i8 67, i8 224, i8 151, i8 146, i8 107, i8 211, i8 122, i8 151]
@ssse3_psign_w_128_avx_0_b = private constant [16 x i8] [i8 25, i8 11, i8 53, i8 65, i8 121, i8 109, i8 47, i8 227, i8 38, i8 185, i8 156, i8 176, i8 224, i8 9, i8 158, i8 94]
@ssse3_psign_w_128_avx_0_r = private constant [16 x i8] [i8 109, i8 236, i8 208, i8 11, i8 95, i8 198, i8 36, i8 80, i8 189, i8 31, i8 105, i8 109, i8 107, i8 211, i8 122, i8 151]
@ssse3_psign_w_128_avx_0_name = private constant [24 x i8] c"ssse3_psign_w_128_avx_0\00"
@ssse3_psign_w_128_avx_1_a = private constant [16 x i8] [i8 206, i8 79, i8 21, i8 55, i8 134, i8 243, i8 43, i8 100, i8 106, i8 223, i8 46, i8 36, i8 196, i8 224, i8 244, i8 218]
@ssse3_psign_w_128_avx_1_b = private constant [16 x i8] [i8 80, i8 51, i8 18, i8 116, i8 80, i8 2, i8 227, i8 132, i8 29, i8 176, i8 46, i8 32, i8 102, i8 168, i8 196, i8 200]
@ssse3_psign_w_128_avx_1_r = private constant [16 x i8] [i8 206, i8 79, i8 21, i8 55, i8 134, i8 243, i8 213, i8 155, i8 150, i8 32, i8 46, i8 36, i8 60, i8 31, i8 12, i8 37]
@ssse3_psign_w_128_avx_1_name = private constant [24 x i8] c"ssse3_psign_w_128_avx_1\00"
@avx2_psign_w_0_a = private constant [32 x i8] [i8 254, i8 38, i8 70, i8 174, i8 119, i8 152, i8 177, i8 167, i8 67, i8 222, i8 14, i8 28, i8 122, i8 106, i8 127, i8 91, i8 210, i8 17, i8 31, i8 191, i8 128, i8 246, i8 113, i8 85, i8 26, i8 199, i8 197, i8 63, i8 201, i8 10, i8 99, i8 24]
@avx2_psign_w_0_b = private constant [32 x i8] [i8 10, i8 58, i8 127, i8 65, i8 145, i8 119, i8 198, i8 147, i8 84, i8 5, i8 43, i8 75, i8 146, i8 145, i8 107, i8 83, i8 3, i8 191, i8 220, i8 203, i8 192, i8 206, i8 162, i8 18, i8 160, i8 133, i8 183, i8 219, i8 147, i8 28, i8 214, i8 183]
@avx2_psign_w_0_r = private constant [32 x i8] [i8 254, i8 38, i8 70, i8 174, i8 119, i8 152, i8 79, i8 88, i8 67, i8 222, i8 14, i8 28, i8 134, i8 149, i8 127, i8 91, i8 46, i8 238, i8 225, i8 64, i8 128, i8 9, i8 113, i8 85, i8 230, i8 56, i8 59, i8 192, i8 201, i8 10, i8 157, i8 231]
@avx2_psign_w_0_name = private constant [15 x i8] c"avx2_psign_w_0\00"
@avx2_psign_w_1_a = private constant [32 x i8] [i8 237, i8 144, i8 67, i8 153, i8 73, i8 158, i8 136, i8 122, i8 10, i8 223, i8 39, i8 214, i8 159, i8 172, i8 103, i8 15, i8 95, i8 167, i8 142, i8 243, i8 191, i8 106, i8 225, i8 17, i8 77, i8 7, i8 183, i8 189, i8 123, i8 66, i8 144, i8 82]
@avx2_psign_w_1_b = private constant [32 x i8] [i8 212, i8 105, i8 24, i8 126, i8 98, i8 92, i8 140, i8 220, i8 159, i8 120, i8 42, i8 235, i8 164, i8 4, i8 97, i8 225, i8 45, i8 50, i8 107, i8 122, i8 188, i8 204, i8 192, i8 174, i8 94, i8 124, i8 132, i8 251, i8 234, i8 122, i8 106, i8 22]
@avx2_psign_w_1_r = private constant [32 x i8] [i8 237, i8 144, i8 67, i8 153, i8 73, i8 158, i8 120, i8 133, i8 10, i8 223, i8 217, i8 41, i8 159, i8 172, i8 153, i8 240, i8 95, i8 167, i8 142, i8 243, i8 65, i8 149, i8 31, i8 238, i8 77, i8 7, i8 73, i8 66, i8 123, i8 66, i8 144, i8 82]
@avx2_psign_w_1_name = private constant [15 x i8] c"avx2_psign_w_1\00"
@ssse3_psign_d_128_0_a = private constant [16 x i8] [i8 114, i8 46, i8 127, i8 58, i8 152, i8 242, i8 140, i8 203, i8 218, i8 114, i8 37, i8 126, i8 188, i8 10, i8 219, i8 251]
@ssse3_psign_d_128_0_b = private constant [16 x i8] [i8 185, i8 27, i8 137, i8 54, i8 123, i8 158, i8 24, i8 98, i8 93, i8 161, i8 175, i8 75, i8 78, i8 104, i8 56, i8 188]
@ssse3_psign_d_128_0_r = private constant [16 x i8] [i8 114, i8 46, i8 127, i8 58, i8 152, i8 242, i8 140, i8 203, i8 218, i8 114, i8 37, i8 126, i8 68, i8 245, i8 36, i8 4]
@ssse3_psign_d_128_0_name = private constant [20 x i8] c"ssse3_psign_d_128_0\00"
@ssse3_psign_d_128_1_a = private constant [16 x i8] [i8 255, i8 74, i8 197, i8 221, i8 229, i8 82, i8 208, i8 160, i8 158, i8 25, i8 50, i8 208, i8 54, i8 23, i8 206, i8 193]
@ssse3_psign_d_128_1_b = private constant [16 x i8] [i8 41, i8 28, i8 210, i8 94, i8 204, i8 238, i8 97, i8 118, i8 30, i8 230, i8 83, i8 54, i8 79, i8 150, i8 255, i8 56]
@ssse3_psign_d_128_1_r = private constant [16 x i8] [i8 255, i8 74, i8 197, i8 221, i8 229, i8 82, i8 208, i8 160, i8 158, i8 25, i8 50, i8 208, i8 54, i8 23, i8 206, i8 193]
@ssse3_psign_d_128_1_name = private constant [20 x i8] c"ssse3_psign_d_128_1\00"
@ssse3_psign_d_128_avx_0_a = private constant [16 x i8] [i8 210, i8 134, i8 108, i8 39, i8 114, i8 73, i8 94, i8 2, i8 187, i8 137, i8 148, i8 128, i8 28, i8 208, i8 165, i8 26]
@ssse3_psign_d_128_avx_0_b = private constant [16 x i8] [i8 48, i8 119, i8 166, i8 237, i8 25, i8 2, i8 245, i8 228, i8 39, i8 55, i8 179, i8 231, i8 126, i8 71, i8 89, i8 59]
@ssse3_psign_d_128_avx_0_r = private constant [16 x i8] [i8 46, i8 121, i8 147, i8 216, i8 142, i8 182, i8 161, i8 253, i8 69, i8 118, i8 107, i8 127, i8 28, i8 208, i8 165, i8 26]
@ssse3_psign_d_128_avx_0_name = private constant [24 x i8] c"ssse3_psign_d_128_avx_0\00"
@ssse3_psign_d_128_avx_1_a = private constant [16 x i8] [i8 63, i8 3, i8 83, i8 40, i8 147, i8 10, i8 76, i8 78, i8 116, i8 185, i8 95, i8 92, i8 188, i8 172, i8 169, i8 215]
@ssse3_psign_d_128_avx_1_b = private constant [16 x i8] [i8 169, i8 86, i8 135, i8 93, i8 196, i8 180, i8 68, i8 60, i8 235, i8 55, i8 49, i8 55, i8 23, i8 20, i8 47, i8 104]
@ssse3_psign_d_128_avx_1_r = private constant [16 x i8] [i8 63, i8 3, i8 83, i8 40, i8 147, i8 10, i8 76, i8 78, i8 116, i8 185, i8 95, i8 92, i8 188, i8 172, i8 169, i8 215]
@ssse3_psign_d_128_avx_1_name = private constant [24 x i8] c"ssse3_psign_d_128_avx_1\00"
@avx2_psign_d_0_a = private constant [32 x i8] [i8 185, i8 245, i8 208, i8 18, i8 209, i8 115, i8 160, i8 104, i8 27, i8 82, i8 117, i8 171, i8 134, i8 188, i8 12, i8 75, i8 78, i8 43, i8 13, i8 21, i8 130, i8 106, i8 140, i8 121, i8 49, i8 135, i8 16, i8 40, i8 224, i8 121, i8 139, i8 215]
@avx2_psign_d_0_b = private constant [32 x i8] [i8 38, i8 15, i8 87, i8 206, i8 157, i8 114, i8 95, i8 186, i8 59, i8 214, i8 90, i8 94, i8 128, i8 213, i8 10, i8 203, i8 220, i8 66, i8 70, i8 232, i8 117, i8 18, i8 64, i8 227, i8 19, i8 223, i8 53, i8 191, i8 12, i8 168, i8 89, i8 101]
@avx2_psign_d_0_r = private constant [32 x i8] [i8 71, i8 10, i8 47, i8 237, i8 47, i8 140, i8 95, i8 151, i8 27, i8 82, i8 117, i8 171, i8 122, i8 67, i8 243, i8 180, i8 178, i8 212, i8 242, i8 234, i8 126, i8 149, i8 115, i8 134, i8 207, i8 120, i8 239, i8 215, i8 224, i8 121, i8 139, i8 215]
@avx2_psign_d_0_name = private constant [15 x i8] c"avx2_psign_d_0\00"
@avx2_psign_d_1_a = private constant [32 x i8] [i8 232, i8 207, i8 244, i8 231, i8 64, i8 129, i8 14, i8 53, i8 182, i8 31, i8 89, i8 148, i8 83, i8 250, i8 152, i8 146, i8 50, i8 89, i8 59, i8 219, i8 9, i8 233, i8 194, i8 65, i8 123, i8 121, i8 145, i8 203, i8 171, i8 175, i8 189, i8 201]
@avx2_psign_d_1_b = private constant [32 x i8] [i8 104, i8 251, i8 190, i8 136, i8 238, i8 86, i8 68, i8 200, i8 121, i8 36, i8 80, i8 105, i8 18, i8 151, i8 93, i8 90, i8 208, i8 30, i8 253, i8 95, i8 200, i8 146, i8 37, i8 84, i8 197, i8 90, i8 106, i8 133, i8 159, i8 254, i8 141, i8 31]
@avx2_psign_d_1_r = private constant [32 x i8] [i8 24, i8 48, i8 11, i8 24, i8 192, i8 126, i8 241, i8 202, i8 182, i8 31, i8 89, i8 148, i8 83, i8 250, i8 152, i8 146, i8 50, i8 89, i8 59, i8 219, i8 9, i8 233, i8 194, i8 65, i8 133, i8 134, i8 110, i8 52, i8 171, i8 175, i8 189, i8 201]
@avx2_psign_d_1_name = private constant [15 x i8] c"avx2_psign_d_1\00"
@ssse3_phadd_w_128_0_a = private constant [16 x i8] [i8 230, i8 251, i8 124, i8 98, i8 217, i8 235, i8 121, i8 178, i8 116, i8 198, i8 130, i8 82, i8 9, i8 203, i8 156, i8 228]
@ssse3_phadd_w_128_0_b = private constant [16 x i8] [i8 147, i8 150, i8 96, i8 112, i8 103, i8 151, i8 54, i8 70, i8 26, i8 88, i8 7, i8 184, i8 69, i8 35, i8 26, i8 26]
@ssse3_phadd_w_128_0_r = private constant [16 x i8] [i8 98, i8 94, i8 82, i8 158, i8 246, i8 24, i8 165, i8 175, i8 243, i8 6, i8 157, i8 221, i8 33, i8 16, i8 95, i8 61]
@ssse3_phadd_w_128_0_name = private constant [20 x i8] c"ssse3_phadd_w_128_0\00"
@ssse3_phadd_w_128_1_a = private constant [16 x i8] [i8 173, i8 4, i8 85, i8 128, i8 199, i8 137, i8 14, i8 46, i8 216, i8 245, i8 240, i8 197, i8 191, i8 65, i8 15, i8 6]
@ssse3_phadd_w_128_1_b = private constant [16 x i8] [i8 216, i8 172, i8 21, i8 191, i8 197, i8 115, i8 172, i8 74, i8 119, i8 34, i8 175, i8 156, i8 222, i8 90, i8 94, i8 135]
@ssse3_phadd_w_128_1_r = private constant [16 x i8] [i8 2, i8 133, i8 213, i8 183, i8 200, i8 187, i8 206, i8 71, i8 237, i8 107, i8 113, i8 190, i8 38, i8 191, i8 60, i8 226]
@ssse3_phadd_w_128_1_name = private constant [20 x i8] c"ssse3_phadd_w_128_1\00"
@ssse3_phadd_w_128_avx_0_a = private constant [16 x i8] [i8 90, i8 159, i8 121, i8 0, i8 155, i8 168, i8 183, i8 31, i8 242, i8 178, i8 59, i8 152, i8 206, i8 240, i8 30, i8 239]
@ssse3_phadd_w_128_avx_0_b = private constant [16 x i8] [i8 170, i8 100, i8 130, i8 64, i8 151, i8 88, i8 143, i8 97, i8 116, i8 196, i8 69, i8 115, i8 135, i8 23, i8 106, i8 131]
@ssse3_phadd_w_128_avx_0_r = private constant [16 x i8] [i8 211, i8 159, i8 82, i8 200, i8 45, i8 75, i8 236, i8 223, i8 44, i8 165, i8 38, i8 186, i8 185, i8 55, i8 241, i8 154]
@ssse3_phadd_w_128_avx_0_name = private constant [24 x i8] c"ssse3_phadd_w_128_avx_0\00"
@ssse3_phadd_w_128_avx_1_a = private constant [16 x i8] [i8 7, i8 70, i8 5, i8 5, i8 253, i8 216, i8 143, i8 106, i8 126, i8 92, i8 145, i8 70, i8 94, i8 115, i8 142, i8 71]
@ssse3_phadd_w_128_avx_1_b = private constant [16 x i8] [i8 9, i8 187, i8 93, i8 104, i8 9, i8 147, i8 58, i8 9, i8 105, i8 197, i8 229, i8 246, i8 248, i8 195, i8 115, i8 4]
@ssse3_phadd_w_128_avx_1_r = private constant [16 x i8] [i8 12, i8 75, i8 140, i8 67, i8 15, i8 163, i8 236, i8 186, i8 102, i8 35, i8 67, i8 156, i8 78, i8 188, i8 107, i8 200]
@ssse3_phadd_w_128_avx_1_name = private constant [24 x i8] c"ssse3_phadd_w_128_avx_1\00"
@avx2_phadd_w_0_a = private constant [32 x i8] [i8 187, i8 163, i8 26, i8 45, i8 157, i8 6, i8 112, i8 149, i8 0, i8 134, i8 33, i8 43, i8 123, i8 19, i8 148, i8 31, i8 101, i8 5, i8 207, i8 38, i8 78, i8 111, i8 70, i8 37, i8 122, i8 98, i8 227, i8 57, i8 132, i8 233, i8 232, i8 91]
@avx2_phadd_w_0_b = private constant [32 x i8] [i8 103, i8 101, i8 115, i8 134, i8 245, i8 52, i8 174, i8 46, i8 27, i8 99, i8 104, i8 226, i8 147, i8 160, i8 51, i8 30, i8 10, i8 142, i8 99, i8 214, i8 50, i8 11, i8 87, i8 154, i8 77, i8 62, i8 222, i8 52, i8 172, i8 246, i8 225, i8 162]
@avx2_phadd_w_0_r = private constant [32 x i8] [i8 213, i8 208, i8 13, i8 156, i8 33, i8 177, i8 15, i8 51, i8 218, i8 235, i8 163, i8 99, i8 131, i8 69, i8 198, i8 190, i8 52, i8 44, i8 148, i8 148, i8 93, i8 156, i8 108, i8 69, i8 109, i8 100, i8 137, i8 165, i8 43, i8 115, i8 141, i8 153]
@avx2_phadd_w_0_name = private constant [15 x i8] c"avx2_phadd_w_0\00"
@avx2_phadd_w_1_a = private constant [32 x i8] [i8 115, i8 89, i8 63, i8 210, i8 139, i8 169, i8 200, i8 152, i8 7, i8 27, i8 113, i8 112, i8 104, i8 51, i8 156, i8 134, i8 243, i8 218, i8 152, i8 94, i8 112, i8 240, i8 171, i8 170, i8 147, i8 251, i8 29, i8 248, i8 205, i8 57, i8 188, i8 241]
@avx2_phadd_w_1_b = private constant [32 x i8] [i8 89, i8 24, i8 48, i8 167, i8 158, i8 65, i8 19, i8 250, i8 252, i8 6, i8 248, i8 69, i8 37, i8 33, i8 158, i8 106, i8 214, i8 81, i8 24, i8 93, i8 44, i8 219, i8 104, i8 0, i8 136, i8 209, i8 3, i8 61, i8 126, i8 225, i8 129, i8 10]
@avx2_phadd_w_1_r = private constant [32 x i8] [i8 178, i8 43, i8 83, i8 66, i8 120, i8 139, i8 4, i8 186, i8 137, i8 191, i8 177, i8 59, i8 244, i8 76, i8 195, i8 139, i8 139, i8 57, i8 27, i8 155, i8 176, i8 243, i8 137, i8 43, i8 238, i8 174, i8 148, i8 219, i8 139, i8 14, i8 255, i8 235]
@avx2_phadd_w_1_name = private constant [15 x i8] c"avx2_phadd_w_1\00"
@ssse3_phadd_d_128_0_a = private constant [16 x i8] [i8 233, i8 131, i8 125, i8 52, i8 91, i8 171, i8 55, i8 79, i8 109, i8 19, i8 118, i8 228, i8 221, i8 204, i8 107, i8 103]
@ssse3_phadd_d_128_0_b = private constant [16 x i8] [i8 30, i8 65, i8 72, i8 205, i8 231, i8 71, i8 10, i8 79, i8 240, i8 143, i8 140, i8 30, i8 97, i8 245, i8 225, i8 202]
@ssse3_phadd_d_128_0_r = private constant [16 x i8] [i8 68, i8 47, i8 181, i8 131, i8 74, i8 224, i8 225, i8 75, i8 5, i8 137, i8 82, i8 28, i8 81, i8 133, i8 110, i8 233]
@ssse3_phadd_d_128_0_name = private constant [20 x i8] c"ssse3_phadd_d_128_0\00"
@ssse3_phadd_d_128_1_a = private constant [16 x i8] [i8 232, i8 82, i8 227, i8 191, i8 17, i8 235, i8 198, i8 116, i8 184, i8 174, i8 7, i8 183, i8 152, i8 30, i8 40, i8 94]
@ssse3_phadd_d_128_1_b = private constant [16 x i8] [i8 82, i8 0, i8 156, i8 32, i8 210, i8 232, i8 146, i8 87, i8 222, i8 72, i8 233, i8 49, i8 189, i8 229, i8 233, i8 130]
@ssse3_phadd_d_128_1_r = private constant [16 x i8] [i8 249, i8 61, i8 170, i8 52, i8 80, i8 205, i8 47, i8 21, i8 36, i8 233, i8 46, i8 120, i8 155, i8 46, i8 211, i8 180]
@ssse3_phadd_d_128_1_name = private constant [20 x i8] c"ssse3_phadd_d_128_1\00"
@ssse3_phadd_d_128_avx_0_a = private constant [16 x i8] [i8 90, i8 155, i8 6, i8 157, i8 26, i8 236, i8 168, i8 179, i8 48, i8 250, i8 63, i8 66, i8 22, i8 93, i8 29, i8 109]
@ssse3_phadd_d_128_avx_0_b = private constant [16 x i8] [i8 175, i8 65, i8 100, i8 1, i8 124, i8 112, i8 149, i8 163, i8 1, i8 118, i8 220, i8 51, i8 97, i8 168, i8 72, i8 105]
@ssse3_phadd_d_128_avx_0_r = private constant [16 x i8] [i8 116, i8 135, i8 175, i8 80, i8 70, i8 87, i8 93, i8 175, i8 43, i8 178, i8 249, i8 164, i8 98, i8 30, i8 37, i8 157]
@ssse3_phadd_d_128_avx_0_name = private constant [24 x i8] c"ssse3_phadd_d_128_avx_0\00"
@ssse3_phadd_d_128_avx_1_a = private constant [16 x i8] [i8 161, i8 27, i8 233, i8 88, i8 82, i8 71, i8 190, i8 124, i8 79, i8 189, i8 204, i8 109, i8 253, i8 70, i8 95, i8 238]
@ssse3_phadd_d_128_avx_1_b = private constant [16 x i8] [i8 61, i8 148, i8 160, i8 118, i8 107, i8 190, i8 195, i8 169, i8 74, i8 177, i8 37, i8 215, i8 121, i8 197, i8 169, i8 212]
@ssse3_phadd_d_128_avx_1_r = private constant [16 x i8] [i8 243, i8 98, i8 167, i8 213, i8 76, i8 4, i8 44, i8 92, i8 168, i8 82, i8 100, i8 32, i8 195, i8 118, i8 207, i8 171]
@ssse3_phadd_d_128_avx_1_name = private constant [24 x i8] c"ssse3_phadd_d_128_avx_1\00"
@avx2_phadd_d_0_a = private constant [32 x i8] [i8 169, i8 45, i8 124, i8 26, i8 197, i8 248, i8 1, i8 11, i8 151, i8 192, i8 151, i8 113, i8 187, i8 84, i8 85, i8 72, i8 233, i8 168, i8 11, i8 104, i8 246, i8 127, i8 159, i8 234, i8 6, i8 45, i8 179, i8 1, i8 9, i8 133, i8 124, i8 186]
@avx2_phadd_d_0_b = private constant [32 x i8] [i8 120, i8 118, i8 47, i8 110, i8 37, i8 187, i8 145, i8 213, i8 243, i8 102, i8 209, i8 234, i8 114, i8 125, i8 32, i8 43, i8 53, i8 171, i8 163, i8 90, i8 44, i8 225, i8 164, i8 9, i8 95, i8 91, i8 65, i8 142, i8 43, i8 117, i8 37, i8 174]
@avx2_phadd_d_0_r = private constant [32 x i8] [i8 110, i8 38, i8 126, i8 37, i8 82, i8 21, i8 237, i8 185, i8 157, i8 49, i8 193, i8 67, i8 101, i8 228, i8 241, i8 21, i8 223, i8 40, i8 171, i8 82, i8 15, i8 178, i8 47, i8 188, i8 97, i8 140, i8 72, i8 100, i8 138, i8 208, i8 102, i8 60]
@avx2_phadd_d_0_name = private constant [15 x i8] c"avx2_phadd_d_0\00"
@avx2_phadd_d_1_a = private constant [32 x i8] [i8 39, i8 238, i8 224, i8 240, i8 224, i8 207, i8 182, i8 194, i8 134, i8 65, i8 195, i8 244, i8 202, i8 74, i8 32, i8 94, i8 220, i8 122, i8 227, i8 18, i8 71, i8 120, i8 81, i8 168, i8 155, i8 19, i8 231, i8 97, i8 17, i8 51, i8 81, i8 15]
@avx2_phadd_d_1_b = private constant [32 x i8] [i8 146, i8 221, i8 219, i8 190, i8 119, i8 60, i8 64, i8 122, i8 54, i8 18, i8 216, i8 82, i8 176, i8 71, i8 223, i8 89, i8 249, i8 95, i8 85, i8 2, i8 196, i8 252, i8 70, i8 104, i8 65, i8 155, i8 63, i8 66, i8 138, i8 93, i8 154, i8 219]
@avx2_phadd_d_1_r = private constant [32 x i8] [i8 7, i8 190, i8 151, i8 179, i8 80, i8 140, i8 227, i8 82, i8 9, i8 26, i8 28, i8 57, i8 230, i8 89, i8 183, i8 172, i8 35, i8 243, i8 52, i8 187, i8 172, i8 70, i8 56, i8 113, i8 189, i8 92, i8 156, i8 106, i8 203, i8 248, i8 217, i8 29]
@avx2_phadd_d_1_name = private constant [15 x i8] c"avx2_phadd_d_1\00"
@ssse3_phadd_sw_128_0_a = private constant [16 x i8] [i8 179, i8 53, i8 225, i8 34, i8 7, i8 169, i8 11, i8 151, i8 15, i8 69, i8 18, i8 255, i8 149, i8 105, i8 246, i8 103]
@ssse3_phadd_sw_128_0_b = private constant [16 x i8] [i8 180, i8 157, i8 234, i8 92, i8 178, i8 45, i8 49, i8 197, i8 198, i8 212, i8 131, i8 233, i8 158, i8 6, i8 252, i8 197]
@ssse3_phadd_sw_128_0_r = private constant [16 x i8] [i8 148, i8 88, i8 0, i8 128, i8 33, i8 68, i8 255, i8 127, i8 158, i8 250, i8 227, i8 242, i8 73, i8 190, i8 154, i8 204]
@ssse3_phadd_sw_128_0_name = private constant [21 x i8] c"ssse3_phadd_sw_128_0\00"
@ssse3_phadd_sw_128_1_a = private constant [16 x i8] [i8 244, i8 109, i8 155, i8 160, i8 47, i8 182, i8 8, i8 60, i8 209, i8 155, i8 77, i8 222, i8 169, i8 242, i8 53, i8 105]
@ssse3_phadd_sw_128_1_b = private constant [16 x i8] [i8 189, i8 100, i8 125, i8 1, i8 249, i8 153, i8 215, i8 10, i8 123, i8 6, i8 133, i8 112, i8 123, i8 30, i8 254, i8 200]
@ssse3_phadd_sw_128_1_r = private constant [16 x i8] [i8 143, i8 14, i8 55, i8 242, i8 0, i8 128, i8 222, i8 91, i8 58, i8 102, i8 208, i8 164, i8 0, i8 119, i8 121, i8 231]
@ssse3_phadd_sw_128_1_name = private constant [21 x i8] c"ssse3_phadd_sw_128_1\00"
@ssse3_phadd_sw_128_avx_0_a = private constant [16 x i8] [i8 236, i8 228, i8 255, i8 60, i8 8, i8 191, i8 157, i8 138, i8 87, i8 52, i8 96, i8 152, i8 206, i8 242, i8 158, i8 227]
@ssse3_phadd_sw_128_avx_0_b = private constant [16 x i8] [i8 190, i8 175, i8 155, i8 39, i8 181, i8 126, i8 16, i8 24, i8 182, i8 83, i8 24, i8 47, i8 145, i8 146, i8 195, i8 33]
@ssse3_phadd_sw_128_avx_0_r = private constant [16 x i8] [i8 235, i8 33, i8 0, i8 128, i8 183, i8 204, i8 108, i8 214, i8 89, i8 215, i8 255, i8 127, i8 255, i8 127, i8 84, i8 180]
@ssse3_phadd_sw_128_avx_0_name = private constant [25 x i8] c"ssse3_phadd_sw_128_avx_0\00"
@ssse3_phadd_sw_128_avx_1_a = private constant [16 x i8] [i8 210, i8 187, i8 166, i8 127, i8 150, i8 224, i8 254, i8 166, i8 57, i8 107, i8 78, i8 4, i8 41, i8 156, i8 39, i8 112]
@ssse3_phadd_sw_128_avx_1_b = private constant [16 x i8] [i8 205, i8 102, i8 167, i8 11, i8 247, i8 50, i8 31, i8 244, i8 179, i8 35, i8 176, i8 186, i8 1, i8 232, i8 56, i8 137]
@ssse3_phadd_sw_128_avx_1_r = private constant [16 x i8] [i8 120, i8 59, i8 148, i8 135, i8 135, i8 111, i8 80, i8 12, i8 116, i8 114, i8 22, i8 39, i8 99, i8 222, i8 0, i8 128]
@ssse3_phadd_sw_128_avx_1_name = private constant [25 x i8] c"ssse3_phadd_sw_128_avx_1\00"
@avx2_phadd_sw_0_a = private constant [32 x i8] [i8 30, i8 25, i8 181, i8 102, i8 116, i8 147, i8 164, i8 89, i8 178, i8 158, i8 78, i8 215, i8 136, i8 47, i8 167, i8 0, i8 117, i8 11, i8 251, i8 48, i8 232, i8 18, i8 211, i8 20, i8 246, i8 146, i8 34, i8 53, i8 220, i8 90, i8 137, i8 230]
@avx2_phadd_sw_0_b = private constant [32 x i8] [i8 209, i8 187, i8 34, i8 121, i8 169, i8 235, i8 174, i8 78, i8 227, i8 154, i8 227, i8 75, i8 183, i8 145, i8 41, i8 59, i8 132, i8 2, i8 147, i8 171, i8 174, i8 226, i8 126, i8 107, i8 202, i8 47, i8 143, i8 149, i8 250, i8 36, i8 79, i8 150]
@avx2_phadd_sw_0_r = private constant [32 x i8] [i8 211, i8 127, i8 24, i8 237, i8 0, i8 128, i8 47, i8 48, i8 243, i8 52, i8 87, i8 58, i8 198, i8 230, i8 224, i8 204, i8 112, i8 60, i8 187, i8 39, i8 24, i8 200, i8 101, i8 65, i8 23, i8 174, i8 44, i8 78, i8 89, i8 197, i8 73, i8 187]
@avx2_phadd_sw_0_name = private constant [16 x i8] c"avx2_phadd_sw_0\00"
@avx2_phadd_sw_1_a = private constant [32 x i8] [i8 244, i8 190, i8 55, i8 99, i8 219, i8 224, i8 8, i8 250, i8 51, i8 193, i8 82, i8 83, i8 46, i8 134, i8 82, i8 198, i8 255, i8 234, i8 130, i8 195, i8 138, i8 95, i8 20, i8 92, i8 98, i8 71, i8 11, i8 213, i8 206, i8 20, i8 3, i8 18]
@avx2_phadd_sw_1_b = private constant [32 x i8] [i8 145, i8 41, i8 228, i8 48, i8 13, i8 215, i8 121, i8 8, i8 208, i8 200, i8 68, i8 237, i8 12, i8 146, i8 209, i8 38, i8 95, i8 223, i8 181, i8 35, i8 119, i8 1, i8 250, i8 227, i8 21, i8 254, i8 253, i8 235, i8 216, i8 78, i8 31, i8 59]
@avx2_phadd_sw_1_r = private constant [32 x i8] [i8 43, i8 34, i8 227, i8 218, i8 133, i8 20, i8 0, i8 128, i8 117, i8 90, i8 134, i8 223, i8 20, i8 182, i8 221, i8 184, i8 129, i8 174, i8 255, i8 127, i8 109, i8 28, i8 209, i8 38, i8 20, i8 3, i8 113, i8 229, i8 18, i8 234, i8 255, i8 127]
@avx2_phadd_sw_1_name = private constant [16 x i8] c"avx2_phadd_sw_1\00"
@ssse3_phsub_w_128_0_a = private constant [16 x i8] [i8 73, i8 236, i8 35, i8 214, i8 111, i8 216, i8 58, i8 34, i8 80, i8 35, i8 16, i8 116, i8 198, i8 205, i8 167, i8 176]
@ssse3_phsub_w_128_0_b = private constant [16 x i8] [i8 248, i8 236, i8 121, i8 195, i8 42, i8 133, i8 232, i8 19, i8 247, i8 187, i8 23, i8 57, i8 166, i8 105, i8 123, i8 42]
@ssse3_phsub_w_128_0_r = private constant [16 x i8] [i8 38, i8 22, i8 53, i8 182, i8 64, i8 175, i8 31, i8 29, i8 127, i8 41, i8 66, i8 113, i8 224, i8 130, i8 43, i8 63]
@ssse3_phsub_w_128_0_name = private constant [20 x i8] c"ssse3_phsub_w_128_0\00"
@ssse3_phsub_w_128_1_a = private constant [16 x i8] [i8 180, i8 130, i8 85, i8 220, i8 18, i8 221, i8 232, i8 16, i8 115, i8 31, i8 81, i8 215, i8 44, i8 117, i8 233, i8 240]
@ssse3_phsub_w_128_1_b = private constant [16 x i8] [i8 63, i8 21, i8 139, i8 157, i8 141, i8 89, i8 109, i8 47, i8 245, i8 243, i8 69, i8 232, i8 85, i8 253, i8 130, i8 230]
@ssse3_phsub_w_128_1_r = private constant [16 x i8] [i8 95, i8 166, i8 42, i8 204, i8 34, i8 72, i8 67, i8 132, i8 180, i8 119, i8 32, i8 42, i8 176, i8 11, i8 211, i8 22]
@ssse3_phsub_w_128_1_name = private constant [20 x i8] c"ssse3_phsub_w_128_1\00"
@ssse3_phsub_w_128_avx_0_a = private constant [16 x i8] [i8 247, i8 159, i8 69, i8 20, i8 106, i8 93, i8 76, i8 30, i8 224, i8 129, i8 90, i8 111, i8 209, i8 147, i8 15, i8 133]
@ssse3_phsub_w_128_avx_0_b = private constant [16 x i8] [i8 70, i8 137, i8 157, i8 194, i8 90, i8 10, i8 227, i8 83, i8 47, i8 117, i8 71, i8 166, i8 205, i8 246, i8 169, i8 182]
@ssse3_phsub_w_128_avx_0_r = private constant [16 x i8] [i8 178, i8 139, i8 30, i8 63, i8 134, i8 18, i8 194, i8 14, i8 169, i8 198, i8 119, i8 182, i8 232, i8 206, i8 36, i8 64]
@ssse3_phsub_w_128_avx_0_name = private constant [24 x i8] c"ssse3_phsub_w_128_avx_0\00"
@ssse3_phsub_w_128_avx_1_a = private constant [16 x i8] [i8 251, i8 210, i8 175, i8 142, i8 83, i8 195, i8 97, i8 10, i8 142, i8 99, i8 246, i8 69, i8 169, i8 69, i8 236, i8 240]
@ssse3_phsub_w_128_avx_1_b = private constant [16 x i8] [i8 227, i8 27, i8 245, i8 19, i8 219, i8 53, i8 209, i8 96, i8 146, i8 208, i8 27, i8 87, i8 5, i8 58, i8 204, i8 7]
@ssse3_phsub_w_128_avx_1_r = private constant [16 x i8] [i8 76, i8 68, i8 242, i8 184, i8 152, i8 29, i8 189, i8 84, i8 238, i8 7, i8 10, i8 213, i8 119, i8 121, i8 57, i8 50]
@ssse3_phsub_w_128_avx_1_name = private constant [24 x i8] c"ssse3_phsub_w_128_avx_1\00"
@avx2_phsub_w_0_a = private constant [32 x i8] [i8 63, i8 25, i8 170, i8 156, i8 90, i8 230, i8 235, i8 201, i8 183, i8 64, i8 23, i8 77, i8 22, i8 100, i8 184, i8 21, i8 230, i8 111, i8 29, i8 226, i8 61, i8 47, i8 172, i8 225, i8 69, i8 155, i8 101, i8 0, i8 38, i8 252, i8 30, i8 113]
@avx2_phsub_w_0_b = private constant [32 x i8] [i8 123, i8 176, i8 132, i8 214, i8 159, i8 157, i8 57, i8 7, i8 88, i8 255, i8 81, i8 50, i8 47, i8 120, i8 50, i8 246, i8 74, i8 175, i8 120, i8 229, i8 23, i8 39, i8 139, i8 161, i8 172, i8 46, i8 89, i8 234, i8 171, i8 3, i8 28, i8 120]
@avx2_phsub_w_0_r = private constant [32 x i8] [i8 149, i8 124, i8 111, i8 28, i8 160, i8 243, i8 94, i8 78, i8 247, i8 217, i8 102, i8 150, i8 7, i8 205, i8 253, i8 129, i8 201, i8 141, i8 145, i8 77, i8 224, i8 154, i8 8, i8 139, i8 210, i8 201, i8 140, i8 133, i8 83, i8 68, i8 143, i8 139]
@avx2_phsub_w_0_name = private constant [15 x i8] c"avx2_phsub_w_0\00"
@avx2_phsub_w_1_a = private constant [32 x i8] [i8 228, i8 218, i8 221, i8 29, i8 233, i8 166, i8 131, i8 145, i8 112, i8 129, i8 18, i8 222, i8 188, i8 73, i8 70, i8 137, i8 111, i8 174, i8 118, i8 144, i8 30, i8 83, i8 151, i8 104, i8 251, i8 175, i8 43, i8 168, i8 236, i8 83, i8 134, i8 24]
@avx2_phsub_w_1_b = private constant [32 x i8] [i8 232, i8 91, i8 207, i8 123, i8 122, i8 95, i8 237, i8 205, i8 102, i8 230, i8 162, i8 147, i8 49, i8 152, i8 30, i8 106, i8 169, i8 63, i8 40, i8 157, i8 141, i8 230, i8 23, i8 247, i8 41, i8 56, i8 180, i8 191, i8 252, i8 214, i8 39, i8 58]
@avx2_phsub_w_1_r = private constant [32 x i8] [i8 7, i8 189, i8 102, i8 21, i8 94, i8 163, i8 118, i8 192, i8 25, i8 224, i8 141, i8 145, i8 196, i8 82, i8 19, i8 46, i8 249, i8 29, i8 135, i8 234, i8 208, i8 7, i8 102, i8 59, i8 129, i8 162, i8 118, i8 239, i8 117, i8 120, i8 213, i8 156]
@avx2_phsub_w_1_name = private constant [15 x i8] c"avx2_phsub_w_1\00"
@ssse3_phsub_d_128_0_a = private constant [16 x i8] [i8 140, i8 34, i8 42, i8 110, i8 100, i8 104, i8 105, i8 240, i8 59, i8 62, i8 18, i8 189, i8 19, i8 192, i8 219, i8 254]
@ssse3_phsub_d_128_0_b = private constant [16 x i8] [i8 90, i8 68, i8 25, i8 67, i8 7, i8 34, i8 21, i8 13, i8 173, i8 8, i8 165, i8 142, i8 93, i8 95, i8 97, i8 2]
@ssse3_phsub_d_128_0_r = private constant [16 x i8] [i8 40, i8 186, i8 192, i8 125, i8 40, i8 126, i8 54, i8 190, i8 83, i8 34, i8 4, i8 54, i8 80, i8 169, i8 67, i8 140]
@ssse3_phsub_d_128_0_name = private constant [20 x i8] c"ssse3_phsub_d_128_0\00"
@ssse3_phsub_d_128_1_a = private constant [16 x i8] [i8 39, i8 91, i8 103, i8 221, i8 66, i8 240, i8 175, i8 121, i8 233, i8 212, i8 75, i8 225, i8 208, i8 56, i8 191, i8 190]
@ssse3_phsub_d_128_1_b = private constant [16 x i8] [i8 25, i8 48, i8 63, i8 70, i8 26, i8 255, i8 200, i8 128, i8 139, i8 77, i8 120, i8 70, i8 165, i8 253, i8 149, i8 215]
@ssse3_phsub_d_128_1_r = private constant [16 x i8] [i8 229, i8 106, i8 183, i8 99, i8 25, i8 156, i8 140, i8 34, i8 255, i8 48, i8 118, i8 197, i8 230, i8 79, i8 226, i8 110]
@ssse3_phsub_d_128_1_name = private constant [20 x i8] c"ssse3_phsub_d_128_1\00"
@ssse3_phsub_d_128_avx_0_a = private constant [16 x i8] [i8 1, i8 155, i8 185, i8 78, i8 127, i8 24, i8 146, i8 124, i8 149, i8 5, i8 151, i8 37, i8 51, i8 208, i8 47, i8 73]
@ssse3_phsub_d_128_avx_0_b = private constant [16 x i8] [i8 25, i8 112, i8 167, i8 196, i8 224, i8 27, i8 232, i8 4, i8 176, i8 224, i8 212, i8 39, i8 34, i8 78, i8 240, i8 59]
@ssse3_phsub_d_128_avx_0_r = private constant [16 x i8] [i8 130, i8 130, i8 39, i8 210, i8 98, i8 53, i8 103, i8 220, i8 57, i8 84, i8 191, i8 191, i8 142, i8 146, i8 228, i8 235]
@ssse3_phsub_d_128_avx_0_name = private constant [24 x i8] c"ssse3_phsub_d_128_avx_0\00"
@ssse3_phsub_d_128_avx_1_a = private constant [16 x i8] [i8 147, i8 223, i8 175, i8 51, i8 128, i8 127, i8 224, i8 36, i8 214, i8 253, i8 116, i8 139, i8 37, i8 39, i8 240, i8 95]
@ssse3_phsub_d_128_avx_1_b = private constant [16 x i8] [i8 174, i8 74, i8 254, i8 140, i8 157, i8 230, i8 21, i8 105, i8 200, i8 55, i8 108, i8 245, i8 76, i8 247, i8 50, i8 222]
@ssse3_phsub_d_128_avx_1_r = private constant [16 x i8] [i8 19, i8 96, i8 207, i8 14, i8 177, i8 214, i8 132, i8 43, i8 17, i8 100, i8 232, i8 35, i8 124, i8 64, i8 57, i8 23]
@ssse3_phsub_d_128_avx_1_name = private constant [24 x i8] c"ssse3_phsub_d_128_avx_1\00"
@avx2_phsub_d_0_a = private constant [32 x i8] [i8 75, i8 33, i8 139, i8 80, i8 242, i8 124, i8 127, i8 215, i8 191, i8 243, i8 156, i8 26, i8 161, i8 56, i8 6, i8 228, i8 76, i8 134, i8 223, i8 73, i8 179, i8 181, i8 121, i8 7, i8 82, i8 87, i8 110, i8 226, i8 140, i8 27, i8 56, i8 39]
@avx2_phsub_d_0_b = private constant [32 x i8] [i8 118, i8 35, i8 36, i8 222, i8 225, i8 251, i8 160, i8 239, i8 232, i8 86, i8 225, i8 208, i8 212, i8 187, i8 119, i8 58, i8 234, i8 0, i8 209, i8 98, i8 231, i8 249, i8 100, i8 203, i8 226, i8 237, i8 0, i8 63, i8 153, i8 174, i8 60, i8 117]
@avx2_phsub_d_0_r = private constant [32 x i8] [i8 89, i8 164, i8 11, i8 121, i8 30, i8 187, i8 150, i8 54, i8 149, i8 39, i8 131, i8 238, i8 20, i8 155, i8 105, i8 150, i8 153, i8 208, i8 101, i8 66, i8 198, i8 59, i8 54, i8 187, i8 3, i8 7, i8 108, i8 151, i8 73, i8 63, i8 196, i8 201]
@avx2_phsub_d_0_name = private constant [15 x i8] c"avx2_phsub_d_0\00"
@avx2_phsub_d_1_a = private constant [32 x i8] [i8 36, i8 67, i8 107, i8 198, i8 173, i8 23, i8 68, i8 143, i8 115, i8 253, i8 173, i8 19, i8 197, i8 236, i8 239, i8 223, i8 57, i8 143, i8 129, i8 122, i8 49, i8 51, i8 233, i8 181, i8 7, i8 163, i8 148, i8 99, i8 139, i8 194, i8 78, i8 45]
@avx2_phsub_d_1_b = private constant [32 x i8] [i8 142, i8 243, i8 108, i8 31, i8 216, i8 124, i8 250, i8 209, i8 138, i8 211, i8 219, i8 224, i8 151, i8 216, i8 191, i8 93, i8 145, i8 154, i8 155, i8 186, i8 82, i8 87, i8 222, i8 204, i8 244, i8 245, i8 235, i8 238, i8 49, i8 67, i8 4, i8 162]
@avx2_phsub_d_1_r = private constant [32 x i8] [i8 119, i8 43, i8 39, i8 55, i8 174, i8 16, i8 190, i8 51, i8 182, i8 118, i8 114, i8 77, i8 243, i8 250, i8 27, i8 131, i8 8, i8 92, i8 152, i8 196, i8 124, i8 224, i8 69, i8 54, i8 63, i8 67, i8 189, i8 237, i8 195, i8 178, i8 231, i8 76]
@avx2_phsub_d_1_name = private constant [15 x i8] c"avx2_phsub_d_1\00"
@ssse3_phsub_sw_128_0_a = private constant [16 x i8] [i8 44, i8 188, i8 55, i8 196, i8 164, i8 67, i8 254, i8 69, i8 224, i8 141, i8 137, i8 142, i8 177, i8 133, i8 107, i8 222]
@ssse3_phsub_sw_128_0_b = private constant [16 x i8] [i8 24, i8 83, i8 128, i8 77, i8 199, i8 77, i8 47, i8 77, i8 85, i8 170, i8 139, i8 70, i8 107, i8 52, i8 145, i8 70]
@ssse3_phsub_sw_128_0_r = private constant [16 x i8] [i8 245, i8 247, i8 166, i8 253, i8 87, i8 255, i8 70, i8 167, i8 152, i8 5, i8 152, i8 0, i8 0, i8 128, i8 218, i8 237]
@ssse3_phsub_sw_128_0_name = private constant [21 x i8] c"ssse3_phsub_sw_128_0\00"
@ssse3_phsub_sw_128_1_a = private constant [16 x i8] [i8 22, i8 131, i8 83, i8 166, i8 210, i8 131, i8 8, i8 146, i8 19, i8 150, i8 250, i8 89, i8 177, i8 129, i8 187, i8 223]
@ssse3_phsub_sw_128_1_b = private constant [16 x i8] [i8 81, i8 252, i8 33, i8 166, i8 233, i8 210, i8 63, i8 165, i8 208, i8 231, i8 52, i8 30, i8 241, i8 77, i8 85, i8 169]
@ssse3_phsub_sw_128_1_r = private constant [16 x i8] [i8 195, i8 220, i8 202, i8 241, i8 0, i8 128, i8 246, i8 161, i8 48, i8 86, i8 170, i8 45, i8 156, i8 201, i8 255, i8 127]
@ssse3_phsub_sw_128_1_name = private constant [21 x i8] c"ssse3_phsub_sw_128_1\00"
@ssse3_phsub_sw_128_avx_0_a = private constant [16 x i8] [i8 237, i8 99, i8 237, i8 228, i8 134, i8 249, i8 52, i8 183, i8 193, i8 66, i8 5, i8 11, i8 96, i8 237, i8 207, i8 91]
@ssse3_phsub_sw_128_avx_0_b = private constant [16 x i8] [i8 2, i8 175, i8 82, i8 80, i8 10, i8 102, i8 81, i8 129, i8 182, i8 199, i8 120, i8 32, i8 120, i8 239, i8 179, i8 116]
@ssse3_phsub_sw_128_avx_0_r = private constant [16 x i8] [i8 0, i8 127, i8 82, i8 66, i8 188, i8 55, i8 145, i8 145, i8 0, i8 128, i8 255, i8 127, i8 62, i8 167, i8 0, i8 128]
@ssse3_phsub_sw_128_avx_0_name = private constant [25 x i8] c"ssse3_phsub_sw_128_avx_0\00"
@ssse3_phsub_sw_128_avx_1_a = private constant [16 x i8] [i8 253, i8 161, i8 214, i8 100, i8 193, i8 18, i8 45, i8 175, i8 136, i8 13, i8 246, i8 247, i8 106, i8 140, i8 59, i8 121]
@ssse3_phsub_sw_128_avx_1_b = private constant [16 x i8] [i8 65, i8 201, i8 106, i8 153, i8 161, i8 220, i8 23, i8 199, i8 12, i8 94, i8 68, i8 211, i8 55, i8 208, i8 221, i8 54]
@ssse3_phsub_sw_128_avx_1_r = private constant [16 x i8] [i8 0, i8 128, i8 148, i8 99, i8 146, i8 21, i8 0, i8 128, i8 215, i8 47, i8 138, i8 21, i8 255, i8 127, i8 90, i8 153]
@ssse3_phsub_sw_128_avx_1_name = private constant [25 x i8] c"ssse3_phsub_sw_128_avx_1\00"
@avx2_phsub_sw_0_a = private constant [32 x i8] [i8 64, i8 175, i8 7, i8 101, i8 187, i8 62, i8 230, i8 166, i8 20, i8 50, i8 236, i8 137, i8 82, i8 81, i8 194, i8 178, i8 185, i8 178, i8 59, i8 178, i8 75, i8 74, i8 184, i8 154, i8 129, i8 0, i8 87, i8 69, i8 250, i8 213, i8 149, i8 60]
@avx2_phsub_sw_0_b = private constant [32 x i8] [i8 78, i8 95, i8 49, i8 243, i8 92, i8 239, i8 242, i8 33, i8 31, i8 89, i8 148, i8 227, i8 210, i8 198, i8 173, i8 125, i8 114, i8 136, i8 127, i8 166, i8 33, i8 117, i8 185, i8 160, i8 47, i8 161, i8 150, i8 252, i8 138, i8 23, i8 184, i8 89]
@avx2_phsub_sw_0_r = private constant [32 x i8] [i8 0, i8 128, i8 255, i8 127, i8 255, i8 127, i8 255, i8 127, i8 29, i8 108, i8 106, i8 205, i8 139, i8 117, i8 0, i8 128, i8 126, i8 0, i8 255, i8 127, i8 42, i8 187, i8 101, i8 153, i8 243, i8 225, i8 255, i8 127, i8 153, i8 164, i8 210, i8 189]
@avx2_phsub_sw_0_name = private constant [16 x i8] c"avx2_phsub_sw_0\00"
@avx2_phsub_sw_1_a = private constant [32 x i8] [i8 92, i8 45, i8 49, i8 110, i8 200, i8 188, i8 216, i8 116, i8 245, i8 198, i8 68, i8 24, i8 127, i8 142, i8 61, i8 19, i8 230, i8 113, i8 201, i8 212, i8 189, i8 214, i8 2, i8 209, i8 15, i8 102, i8 78, i8 20, i8 221, i8 71, i8 5, i8 38]
@avx2_phsub_sw_1_b = private constant [32 x i8] [i8 115, i8 131, i8 157, i8 176, i8 240, i8 138, i8 149, i8 28, i8 124, i8 227, i8 178, i8 73, i8 98, i8 227, i8 87, i8 32, i8 126, i8 19, i8 236, i8 72, i8 41, i8 63, i8 228, i8 43, i8 92, i8 24, i8 121, i8 153, i8 187, i8 176, i8 151, i8 251]
@avx2_phsub_sw_1_r = private constant [32 x i8] [i8 43, i8 191, i8 0, i8 128, i8 177, i8 174, i8 0, i8 128, i8 214, i8 210, i8 0, i8 128, i8 202, i8 153, i8 11, i8 195, i8 255, i8 127, i8 187, i8 5, i8 193, i8 81, i8 216, i8 33, i8 146, i8 202, i8 69, i8 19, i8 227, i8 126, i8 36, i8 181]
@avx2_phsub_sw_1_name = private constant [16 x i8] c"avx2_phsub_sw_1\00"
@sse3_hadd_ps_0_a = private constant [16 x i8] [i8 0, i8 96, i8 75, i8 67, i8 0, i8 0, i8 222, i8 193, i8 0, i8 32, i8 2, i8 67, i8 0, i8 176, i8 190, i8 195]
@sse3_hadd_ps_0_b = private constant [16 x i8] [i8 0, i8 64, i8 140, i8 67, i8 0, i8 208, i8 192, i8 67, i8 0, i8 80, i8 149, i8 195, i8 0, i8 224, i8 11, i8 195]
@sse3_hadd_ps_0_r = private constant [16 x i8] [i8 0, i8 160, i8 47, i8 67, i8 0, i8 64, i8 123, i8 195, i8 0, i8 136, i8 38, i8 68, i8 0, i8 64, i8 219, i8 195]
@sse3_hadd_ps_0_name = private constant [15 x i8] c"sse3_hadd_ps_0\00"
@sse3_hadd_ps_1_a = private constant [16 x i8] [i8 0, i8 224, i8 132, i8 195, i8 0, i8 128, i8 26, i8 194, i8 0, i8 192, i8 159, i8 66, i8 0, i8 48, i8 194, i8 67]
@sse3_hadd_ps_1_b = private constant [16 x i8] [i8 0, i8 224, i8 207, i8 195, i8 0, i8 0, i8 194, i8 66, i8 0, i8 64, i8 211, i8 195, i8 0, i8 192, i8 150, i8 67]
@sse3_hadd_ps_1_r = private constant [16 x i8] [i8 0, i8 48, i8 152, i8 195, i8 0, i8 32, i8 234, i8 67, i8 0, i8 96, i8 159, i8 195, i8 0, i8 0, i8 242, i8 194]
@sse3_hadd_ps_1_name = private constant [15 x i8] c"sse3_hadd_ps_1\00"
@sse3_hadd_ps_avx_0_a = private constant [16 x i8] [i8 0, i8 32, i8 247, i8 67, i8 0, i8 16, i8 176, i8 195, i8 0, i8 240, i8 245, i8 195, i8 0, i8 176, i8 241, i8 195]
@sse3_hadd_ps_avx_0_b = private constant [16 x i8] [i8 0, i8 64, i8 147, i8 67, i8 0, i8 160, i8 184, i8 195, i8 0, i8 128, i8 210, i8 194, i8 0, i8 96, i8 21, i8 195]
@sse3_hadd_ps_avx_0_r = private constant [16 x i8] [i8 0, i8 32, i8 14, i8 67, i8 0, i8 208, i8 115, i8 196, i8 0, i8 128, i8 149, i8 194, i8 0, i8 160, i8 126, i8 195]
@sse3_hadd_ps_avx_0_name = private constant [19 x i8] c"sse3_hadd_ps_avx_0\00"
@sse3_hadd_ps_avx_1_a = private constant [16 x i8] [i8 0, i8 192, i8 121, i8 67, i8 0, i8 240, i8 141, i8 67, i8 0, i8 48, i8 158, i8 67, i8 0, i8 128, i8 249, i8 66]
@sse3_hadd_ps_avx_1_b = private constant [16 x i8] [i8 0, i8 96, i8 46, i8 195, i8 0, i8 128, i8 231, i8 194, i8 0, i8 128, i8 19, i8 194, i8 0, i8 32, i8 20, i8 195]
@sse3_hadd_ps_avx_1_r = private constant [16 x i8] [i8 0, i8 104, i8 5, i8 68, i8 0, i8 144, i8 220, i8 67, i8 0, i8 16, i8 145, i8 195, i8 0, i8 0, i8 57, i8 195]
@sse3_hadd_ps_avx_1_name = private constant [19 x i8] c"sse3_hadd_ps_avx_1\00"
@avx_hadd_ps_256_0_a = private constant [32 x i8] [i8 0, i8 16, i8 234, i8 195, i8 0, i8 64, i8 239, i8 66, i8 0, i8 176, i8 187, i8 67, i8 0, i8 192, i8 179, i8 66, i8 0, i8 64, i8 127, i8 195, i8 0, i8 0, i8 50, i8 194, i8 0, i8 0, i8 152, i8 66, i8 0, i8 96, i8 212, i8 195]
@avx_hadd_ps_256_0_b = private constant [32 x i8] [i8 0, i8 64, i8 81, i8 195, i8 0, i8 192, i8 210, i8 67, i8 0, i8 192, i8 223, i8 194, i8 0, i8 144, i8 158, i8 195, i8 0, i8 32, i8 152, i8 195, i8 0, i8 48, i8 203, i8 195, i8 0, i8 64, i8 175, i8 66, i8 0, i8 176, i8 128, i8 195]
@avx_hadd_ps_256_0_r = private constant [32 x i8] [i8 0, i8 64, i8 174, i8 195, i8 0, i8 160, i8 232, i8 67, i8 0, i8 64, i8 84, i8 67, i8 0, i8 128, i8 214, i8 195, i8 0, i8 224, i8 149, i8 195, i8 0, i8 96, i8 174, i8 195, i8 0, i8 168, i8 49, i8 196, i8 0, i8 192, i8 41, i8 195]
@avx_hadd_ps_256_0_name = private constant [18 x i8] c"avx_hadd_ps_256_0\00"
@avx_hadd_ps_256_1_a = private constant [32 x i8] [i8 0, i8 0, i8 90, i8 193, i8 0, i8 48, i8 131, i8 67, i8 0, i8 128, i8 159, i8 195, i8 0, i8 112, i8 228, i8 195, i8 0, i8 128, i8 176, i8 194, i8 0, i8 192, i8 98, i8 67, i8 0, i8 128, i8 79, i8 195, i8 0, i8 32, i8 154, i8 195]
@avx_hadd_ps_256_1_b = private constant [32 x i8] [i8 0, i8 0, i8 104, i8 192, i8 0, i8 64, i8 168, i8 194, i8 0, i8 0, i8 157, i8 193, i8 0, i8 224, i8 132, i8 67, i8 0, i8 0, i8 102, i8 67, i8 0, i8 128, i8 126, i8 67, i8 0, i8 80, i8 170, i8 195, i8 0, i8 224, i8 247, i8 195]
@avx_hadd_ps_256_1_r = private constant [32 x i8] [i8 0, i8 192, i8 120, i8 67, i8 0, i8 248, i8 65, i8 196, i8 0, i8 128, i8 175, i8 194, i8 0, i8 32, i8 118, i8 67, i8 0, i8 128, i8 10, i8 67, i8 0, i8 240, i8 0, i8 196, i8 0, i8 64, i8 242, i8 67, i8 0, i8 24, i8 81, i8 196]
@avx_hadd_ps_256_1_name = private constant [18 x i8] c"avx_hadd_ps_256_1\00"
@sse3_hadd_pd_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 160, i8 76, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 160, i8 71, i8 64]
@sse3_hadd_pd_0_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 152, i8 101, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 54, i8 126, i8 192]
@sse3_hadd_pd_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 36, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 106, i8 115, i8 192]
@sse3_hadd_pd_0_name = private constant [15 x i8] c"sse3_hadd_pd_0\00"
@sse3_hadd_pd_1_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 232, i8 125, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 104, i8 91, i8 192]
@sse3_hadd_pd_1_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 100, i8 123, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 146, i8 120, i8 192]
@sse3_hadd_pd_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 97, i8 130, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 144, i8 70, i8 64]
@sse3_hadd_pd_1_name = private constant [15 x i8] c"sse3_hadd_pd_1\00"
@sse3_hadd_pd_avx_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 180, i8 124, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 60, i8 115, i8 192]
@sse3_hadd_pd_avx_0_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 228, i8 99, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 66, i8 64]
@sse3_hadd_pd_avx_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 248, i8 135, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 136, i8 94, i8 192]
@sse3_hadd_pd_avx_0_name = private constant [19 x i8] c"sse3_hadd_pd_avx_0\00"
@sse3_hadd_pd_avx_1_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 240, i8 86, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 160, i8 102, i8 192]
@sse3_hadd_pd_avx_1_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 56, i8 88, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 120, i8 108, i8 64]
@sse3_hadd_pd_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 80, i8 86, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 74, i8 116, i8 64]
@sse3_hadd_pd_avx_1_name = private constant [19 x i8] c"sse3_hadd_pd_avx_1\00"
@avx_hadd_pd_256_0_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 154, i8 124, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 127, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 13, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 148, i8 125, i8 64]
@avx_hadd_pd_256_0_b = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 250, i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 240, i8 64, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 55, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 116, i8 64]
@avx_hadd_pd_256_0_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 48, i8 67, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 64, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 206, i8 125, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 160, i8 114, i8 64]
@avx_hadd_pd_256_0_name = private constant [18 x i8] c"avx_hadd_pd_256_0\00"
@avx_hadd_pd_256_1_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 182, i8 126, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 224, i8 84, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 216, i8 122, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 96, i8 61, i8 192]
@avx_hadd_pd_256_1_b = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 196, i8 104, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 80, i8 122, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 46, i8 123, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 194, i8 117, i8 64]
@avx_hadd_pd_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 126, i8 121, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 89, i8 131, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 2, i8 121, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 176, i8 85, i8 192]
@avx_hadd_pd_256_1_name = private constant [18 x i8] c"avx_hadd_pd_256_1\00"
@sse3_hsub_ps_0_a = private constant [16 x i8] [i8 0, i8 80, i8 246, i8 67, i8 0, i8 128, i8 57, i8 66, i8 0, i8 80, i8 204, i8 67, i8 0, i8 144, i8 176, i8 195]
@sse3_hsub_ps_0_b = private constant [16 x i8] [i8 0, i8 80, i8 244, i8 67, i8 0, i8 64, i8 147, i8 195, i8 0, i8 64, i8 237, i8 67, i8 0, i8 128, i8 181, i8 67]
@sse3_hsub_ps_0_r = private constant [16 x i8] [i8 0, i8 32, i8 223, i8 67, i8 0, i8 112, i8 62, i8 68, i8 0, i8 200, i8 67, i8 68, i8 0, i8 0, i8 223, i8 66]
@sse3_hsub_ps_0_name = private constant [15 x i8] c"sse3_hsub_ps_0\00"
@sse3_hsub_ps_1_a = private constant [16 x i8] [i8 0, i8 224, i8 54, i8 195, i8 0, i8 128, i8 18, i8 194, i8 0, i8 144, i8 185, i8 195, i8 0, i8 80, i8 143, i8 195]
@sse3_hsub_ps_1_b = private constant [16 x i8] [i8 0, i8 192, i8 210, i8 195, i8 0, i8 176, i8 131, i8 67, i8 0, i8 240, i8 160, i8 67, i8 0, i8 128, i8 12, i8 194]
@sse3_hsub_ps_1_r = private constant [16 x i8] [i8 0, i8 64, i8 18, i8 195, i8 0, i8 0, i8 169, i8 194, i8 0, i8 56, i8 43, i8 196, i8 0, i8 128, i8 178, i8 67]
@sse3_hsub_ps_1_name = private constant [15 x i8] c"sse3_hsub_ps_1\00"
@sse3_hsub_ps_avx_0_a = private constant [16 x i8] [i8 0, i8 112, i8 181, i8 67, i8 0, i8 112, i8 174, i8 67, i8 0, i8 0, i8 81, i8 194, i8 0, i8 32, i8 45, i8 195]
@sse3_hsub_ps_avx_0_b = private constant [16 x i8] [i8 0, i8 240, i8 214, i8 67, i8 0, i8 0, i8 58, i8 194, i8 0, i8 0, i8 196, i8 66, i8 0, i8 192, i8 11, i8 67]
@sse3_hsub_ps_avx_0_r = private constant [16 x i8] [i8 0, i8 0, i8 96, i8 65, i8 0, i8 192, i8 241, i8 66, i8 0, i8 48, i8 238, i8 67, i8 0, i8 0, i8 39, i8 194]
@sse3_hsub_ps_avx_0_name = private constant [19 x i8] c"sse3_hsub_ps_avx_0\00"
@sse3_hsub_ps_avx_1_a = private constant [16 x i8] [i8 0, i8 0, i8 177, i8 67, i8 0, i8 96, i8 84, i8 195, i8 0, i8 208, i8 209, i8 67, i8 0, i8 128, i8 127, i8 66]
@sse3_hsub_ps_avx_1_b = private constant [16 x i8] [i8 0, i8 208, i8 239, i8 195, i8 0, i8 128, i8 81, i8 66, i8 0, i8 16, i8 224, i8 67, i8 0, i8 0, i8 107, i8 194]
@sse3_hsub_ps_avx_1_r = private constant [16 x i8] [i8 0, i8 152, i8 13, i8 68, i8 0, i8 224, i8 177, i8 67, i8 0, i8 0, i8 5, i8 196, i8 0, i8 112, i8 253, i8 67]
@sse3_hsub_ps_avx_1_name = private constant [19 x i8] c"sse3_hsub_ps_avx_1\00"
@avx_hsub_ps_256_0_a = private constant [32 x i8] [i8 0, i8 96, i8 168, i8 67, i8 0, i8 80, i8 154, i8 195, i8 0, i8 192, i8 203, i8 195, i8 0, i8 64, i8 0, i8 195, i8 0, i8 32, i8 168, i8 67, i8 0, i8 160, i8 129, i8 67, i8 0, i8 0, i8 209, i8 67, i8 0, i8 192, i8 30, i8 195]
@avx_hsub_ps_256_0_b = private constant [32 x i8] [i8 0, i8 208, i8 194, i8 195, i8 0, i8 16, i8 236, i8 195, i8 0, i8 160, i8 33, i8 67, i8 0, i8 0, i8 89, i8 194, i8 0, i8 64, i8 52, i8 195, i8 0, i8 64, i8 19, i8 67, i8 0, i8 192, i8 234, i8 67, i8 0, i8 32, i8 72, i8 195]
@avx_hsub_ps_256_0_r = private constant [32 x i8] [i8 0, i8 88, i8 33, i8 68, i8 0, i8 160, i8 139, i8 195, i8 0, i8 0, i8 165, i8 66, i8 0, i8 224, i8 87, i8 67, i8 0, i8 0, i8 154, i8 66, i8 0, i8 48, i8 16, i8 68, i8 0, i8 192, i8 163, i8 195, i8 0, i8 104, i8 39, i8 68]
@avx_hsub_ps_256_0_name = private constant [18 x i8] c"avx_hsub_ps_256_0\00"
@avx_hsub_ps_256_1_a = private constant [32 x i8] [i8 0, i8 96, i8 189, i8 67, i8 0, i8 192, i8 103, i8 195, i8 0, i8 128, i8 70, i8 67, i8 0, i8 192, i8 178, i8 194, i8 0, i8 0, i8 203, i8 66, i8 0, i8 0, i8 14, i8 195, i8 0, i8 96, i8 149, i8 67, i8 0, i8 48, i8 227, i8 67]
@avx_hsub_ps_256_1_b = private constant [32 x i8] [i8 0, i8 96, i8 132, i8 195, i8 0, i8 128, i8 230, i8 194, i8 0, i8 144, i8 179, i8 67, i8 0, i8 112, i8 147, i8 67, i8 0, i8 0, i8 240, i8 65, i8 0, i8 16, i8 190, i8 195, i8 0, i8 224, i8 118, i8 67, i8 0, i8 48, i8 148, i8 195]
@avx_hsub_ps_256_1_r = private constant [32 x i8] [i8 0, i8 160, i8 24, i8 68, i8 0, i8 240, i8 143, i8 67, i8 0, i8 128, i8 21, i8 195, i8 0, i8 128, i8 128, i8 66, i8 0, i8 128, i8 115, i8 67, i8 0, i8 160, i8 27, i8 195, i8 0, i8 16, i8 205, i8 67, i8 0, i8 208, i8 7, i8 68]
@avx_hsub_ps_256_1_name = private constant [18 x i8] c"avx_hsub_ps_256_1\00"
@sse3_hsub_pd_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 94, i8 120, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 192, i8 48, i8 192]
@sse3_hsub_pd_0_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 226, i8 113, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 232, i8 118, i8 64]
@sse3_hsub_pd_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 106, i8 121, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 84, i8 192]
@sse3_hsub_pd_0_name = private constant [15 x i8] c"sse3_hsub_pd_0\00"
@sse3_hsub_pd_1_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 176, i8 115, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 254, i8 112, i8 64]
@sse3_hsub_pd_1_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 200, i8 87, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 74, i8 118, i8 192]
@sse3_hsub_pd_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 144, i8 69, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 60, i8 124, i8 64]
@sse3_hsub_pd_1_name = private constant [15 x i8] c"sse3_hsub_pd_1\00"
@sse3_hsub_pd_avx_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 36, i8 103, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 244, i8 112, i8 64]
@sse3_hsub_pd_avx_0_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 104, i8 88, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 62, i8 64]
@sse3_hsub_pd_avx_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 134, i8 124, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 200, i8 80, i8 64]
@sse3_hsub_pd_avx_0_name = private constant [19 x i8] c"sse3_hsub_pd_avx_0\00"
@sse3_hsub_pd_avx_1_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 140, i8 103, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 176, i8 68, i8 192]
@sse3_hsub_pd_avx_1_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 76, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 101, i8 192]
@sse3_hsub_pd_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 96, i8 98, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 108, i8 64]
@sse3_hsub_pd_avx_1_name = private constant [19 x i8] c"sse3_hsub_pd_avx_1\00"
@avx_hsub_pd_256_0_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 224, i8 52, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 76, i8 101, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 81, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 212, i8 98, i8 64]
@avx_hsub_pd_256_0_b = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 220, i8 124, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 144, i8 112, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 236, i8 96, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 124, i8 118, i8 64]
@avx_hsub_pd_256_0_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 232, i8 103, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 152, i8 104, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 136, i8 84, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 12, i8 108, i8 192]
@avx_hsub_pd_256_0_name = private constant [18 x i8] c"avx_hsub_pd_256_0\00"
@avx_hsub_pd_256_1_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 194, i8 123, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 76, i8 119, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 12, i8 116, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 90, i8 120, i8 192]
@avx_hsub_pd_256_1_b = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 134, i8 122, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 210, i8 120, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 200, i8 95, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 38, i8 121, i8 64]
@avx_hsub_pd_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 135, i8 137, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 172, i8 137, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 56, i8 81, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 140, i8 128, i8 192]
@avx_hsub_pd_256_1_name = private constant [18 x i8] c"avx_hsub_pd_256_1\00"
@avx2_psllv_d_0_a = private constant [16 x i8] [i8 19, i8 177, i8 166, i8 152, i8 71, i8 220, i8 176, i8 35, i8 19, i8 41, i8 48, i8 26, i8 188, i8 21, i8 93, i8 48]
@avx2_psllv_d_0_b = private constant [16 x i8] [i8 46, i8 141, i8 111, i8 0, i8 151, i8 80, i8 205, i8 146, i8 81, i8 91, i8 129, i8 64, i8 85, i8 247, i8 152, i8 160]
@avx2_psllv_d_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psllv_d_0_name = private constant [15 x i8] c"avx2_psllv_d_0\00"
@avx2_psllv_d_1_a = private constant [16 x i8] [i8 44, i8 15, i8 231, i8 50, i8 2, i8 47, i8 64, i8 4, i8 11, i8 1, i8 4, i8 138, i8 76, i8 183, i8 110, i8 35]
@avx2_psllv_d_1_b = private constant [16 x i8] [i8 135, i8 42, i8 48, i8 35, i8 1, i8 103, i8 17, i8 161, i8 212, i8 28, i8 92, i8 81, i8 249, i8 25, i8 19, i8 3]
@avx2_psllv_d_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psllv_d_1_name = private constant [15 x i8] c"avx2_psllv_d_1\00"
@avx2_psllv_d_256_0_a = private constant [32 x i8] [i8 187, i8 107, i8 13, i8 156, i8 47, i8 3, i8 182, i8 206, i8 206, i8 131, i8 131, i8 212, i8 115, i8 27, i8 107, i8 82, i8 203, i8 35, i8 4, i8 136, i8 160, i8 251, i8 44, i8 64, i8 219, i8 50, i8 209, i8 205, i8 108, i8 131, i8 206, i8 107]
@avx2_psllv_d_256_0_b = private constant [32 x i8] [i8 144, i8 48, i8 44, i8 24, i8 84, i8 188, i8 150, i8 170, i8 27, i8 189, i8 148, i8 57, i8 145, i8 205, i8 61, i8 80, i8 213, i8 0, i8 60, i8 224, i8 5, i8 45, i8 152, i8 83, i8 112, i8 205, i8 39, i8 245, i8 164, i8 145, i8 11, i8 64]
@avx2_psllv_d_256_0_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psllv_d_256_0_name = private constant [19 x i8] c"avx2_psllv_d_256_0\00"
@avx2_psllv_d_256_1_a = private constant [32 x i8] [i8 108, i8 44, i8 188, i8 185, i8 65, i8 240, i8 184, i8 227, i8 227, i8 88, i8 244, i8 166, i8 85, i8 46, i8 117, i8 220, i8 195, i8 208, i8 99, i8 138, i8 45, i8 8, i8 30, i8 184, i8 142, i8 211, i8 94, i8 176, i8 10, i8 56, i8 220, i8 242]
@avx2_psllv_d_256_1_b = private constant [32 x i8] [i8 162, i8 141, i8 89, i8 3, i8 173, i8 114, i8 89, i8 183, i8 89, i8 23, i8 229, i8 62, i8 140, i8 209, i8 69, i8 60, i8 29, i8 63, i8 72, i8 5, i8 134, i8 39, i8 66, i8 13, i8 216, i8 198, i8 189, i8 188, i8 221, i8 186, i8 181, i8 28]
@avx2_psllv_d_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psllv_d_256_1_name = private constant [19 x i8] c"avx2_psllv_d_256_1\00"
@avx2_psllv_q_0_a = private constant [16 x i8] [i8 129, i8 147, i8 231, i8 146, i8 22, i8 196, i8 193, i8 18, i8 144, i8 74, i8 198, i8 191, i8 202, i8 167, i8 209, i8 99]
@avx2_psllv_q_0_b = private constant [16 x i8] [i8 8, i8 10, i8 238, i8 149, i8 204, i8 223, i8 88, i8 20, i8 161, i8 62, i8 47, i8 99, i8 119, i8 71, i8 202, i8 154]
@avx2_psllv_q_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psllv_q_0_name = private constant [15 x i8] c"avx2_psllv_q_0\00"
@avx2_psllv_q_1_a = private constant [16 x i8] [i8 10, i8 166, i8 140, i8 120, i8 15, i8 69, i8 53, i8 250, i8 100, i8 48, i8 125, i8 0, i8 206, i8 6, i8 42, i8 156]
@avx2_psllv_q_1_b = private constant [16 x i8] [i8 133, i8 225, i8 189, i8 0, i8 18, i8 30, i8 227, i8 148, i8 21, i8 12, i8 125, i8 43, i8 22, i8 173, i8 92, i8 61]
@avx2_psllv_q_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psllv_q_1_name = private constant [15 x i8] c"avx2_psllv_q_1\00"
@avx2_psllv_q_256_0_a = private constant [32 x i8] [i8 96, i8 232, i8 133, i8 90, i8 109, i8 221, i8 35, i8 211, i8 115, i8 29, i8 167, i8 171, i8 170, i8 221, i8 157, i8 217, i8 36, i8 71, i8 44, i8 142, i8 85, i8 99, i8 33, i8 64, i8 68, i8 9, i8 151, i8 87, i8 101, i8 167, i8 34, i8 1]
@avx2_psllv_q_256_0_b = private constant [32 x i8] [i8 79, i8 64, i8 168, i8 119, i8 109, i8 2, i8 27, i8 73, i8 247, i8 61, i8 79, i8 71, i8 186, i8 14, i8 125, i8 231, i8 105, i8 181, i8 93, i8 19, i8 216, i8 52, i8 183, i8 245, i8 213, i8 105, i8 32, i8 180, i8 43, i8 171, i8 22, i8 144]
@avx2_psllv_q_256_0_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psllv_q_256_0_name = private constant [19 x i8] c"avx2_psllv_q_256_0\00"
@avx2_psllv_q_256_1_a = private constant [32 x i8] [i8 185, i8 88, i8 0, i8 18, i8 88, i8 154, i8 80, i8 251, i8 164, i8 23, i8 104, i8 187, i8 33, i8 181, i8 255, i8 77, i8 233, i8 252, i8 166, i8 117, i8 118, i8 84, i8 17, i8 245, i8 129, i8 19, i8 21, i8 56, i8 53, i8 161, i8 42, i8 250]
@avx2_psllv_q_256_1_b = private constant [32 x i8] [i8 221, i8 174, i8 213, i8 220, i8 195, i8 243, i8 228, i8 234, i8 197, i8 225, i8 56, i8 81, i8 189, i8 103, i8 109, i8 146, i8 201, i8 35, i8 240, i8 188, i8 26, i8 99, i8 61, i8 68, i8 165, i8 78, i8 21, i8 254, i8 2, i8 21, i8 205, i8 147]
@avx2_psllv_q_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psllv_q_256_1_name = private constant [19 x i8] c"avx2_psllv_q_256_1\00"
@avx2_psrlv_d_0_a = private constant [16 x i8] [i8 134, i8 136, i8 110, i8 11, i8 111, i8 54, i8 218, i8 198, i8 203, i8 53, i8 123, i8 161, i8 82, i8 18, i8 185, i8 125]
@avx2_psrlv_d_0_b = private constant [16 x i8] [i8 184, i8 251, i8 118, i8 122, i8 57, i8 195, i8 170, i8 189, i8 54, i8 205, i8 168, i8 158, i8 126, i8 165, i8 71, i8 71]
@avx2_psrlv_d_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrlv_d_0_name = private constant [15 x i8] c"avx2_psrlv_d_0\00"
@avx2_psrlv_d_1_a = private constant [16 x i8] [i8 172, i8 206, i8 4, i8 178, i8 239, i8 220, i8 137, i8 200, i8 215, i8 181, i8 72, i8 77, i8 123, i8 95, i8 88, i8 147]
@avx2_psrlv_d_1_b = private constant [16 x i8] [i8 100, i8 57, i8 23, i8 94, i8 19, i8 80, i8 191, i8 199, i8 243, i8 111, i8 121, i8 118, i8 129, i8 119, i8 91, i8 179]
@avx2_psrlv_d_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrlv_d_1_name = private constant [15 x i8] c"avx2_psrlv_d_1\00"
@avx2_psrlv_d_256_0_a = private constant [32 x i8] [i8 223, i8 206, i8 123, i8 19, i8 118, i8 47, i8 239, i8 123, i8 201, i8 173, i8 230, i8 21, i8 29, i8 122, i8 1, i8 125, i8 170, i8 27, i8 38, i8 54, i8 80, i8 9, i8 34, i8 115, i8 124, i8 86, i8 157, i8 37, i8 23, i8 227, i8 36, i8 35]
@avx2_psrlv_d_256_0_b = private constant [32 x i8] [i8 59, i8 121, i8 107, i8 6, i8 81, i8 8, i8 197, i8 251, i8 248, i8 11, i8 26, i8 164, i8 104, i8 100, i8 152, i8 44, i8 152, i8 176, i8 31, i8 235, i8 226, i8 0, i8 68, i8 29, i8 230, i8 169, i8 93, i8 34, i8 37, i8 101, i8 96, i8 57]
@avx2_psrlv_d_256_0_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrlv_d_256_0_name = private constant [19 x i8] c"avx2_psrlv_d_256_0\00"
@avx2_psrlv_d_256_1_a = private constant [32 x i8] [i8 121, i8 20, i8 149, i8 121, i8 126, i8 111, i8 88, i8 172, i8 36, i8 226, i8 6, i8 114, i8 87, i8 141, i8 167, i8 156, i8 39, i8 85, i8 157, i8 91, i8 237, i8 48, i8 170, i8 157, i8 151, i8 122, i8 24, i8 246, i8 115, i8 189, i8 214, i8 185]
@avx2_psrlv_d_256_1_b = private constant [32 x i8] [i8 166, i8 173, i8 111, i8 39, i8 132, i8 251, i8 2, i8 224, i8 91, i8 29, i8 208, i8 14, i8 144, i8 139, i8 17, i8 212, i8 129, i8 136, i8 108, i8 88, i8 94, i8 230, i8 31, i8 224, i8 94, i8 161, i8 195, i8 178, i8 153, i8 167, i8 225, i8 10]
@avx2_psrlv_d_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrlv_d_256_1_name = private constant [19 x i8] c"avx2_psrlv_d_256_1\00"
@avx2_psrlv_q_0_a = private constant [16 x i8] [i8 0, i8 208, i8 193, i8 127, i8 21, i8 108, i8 89, i8 129, i8 155, i8 140, i8 22, i8 166, i8 144, i8 134, i8 163, i8 100]
@avx2_psrlv_q_0_b = private constant [16 x i8] [i8 230, i8 50, i8 248, i8 34, i8 151, i8 184, i8 121, i8 187, i8 182, i8 87, i8 89, i8 90, i8 147, i8 155, i8 112, i8 84]
@avx2_psrlv_q_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrlv_q_0_name = private constant [15 x i8] c"avx2_psrlv_q_0\00"
@avx2_psrlv_q_1_a = private constant [16 x i8] [i8 129, i8 232, i8 191, i8 235, i8 90, i8 29, i8 27, i8 77, i8 66, i8 167, i8 90, i8 173, i8 229, i8 70, i8 43, i8 101]
@avx2_psrlv_q_1_b = private constant [16 x i8] [i8 99, i8 151, i8 197, i8 107, i8 249, i8 189, i8 157, i8 2, i8 206, i8 117, i8 229, i8 183, i8 243, i8 52, i8 36, i8 52]
@avx2_psrlv_q_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrlv_q_1_name = private constant [15 x i8] c"avx2_psrlv_q_1\00"
@avx2_psrlv_q_256_0_a = private constant [32 x i8] [i8 140, i8 253, i8 184, i8 0, i8 49, i8 109, i8 43, i8 5, i8 75, i8 136, i8 211, i8 138, i8 15, i8 121, i8 115, i8 5, i8 27, i8 8, i8 56, i8 48, i8 120, i8 194, i8 34, i8 176, i8 121, i8 74, i8 131, i8 214, i8 34, i8 25, i8 109, i8 138]
@avx2_psrlv_q_256_0_b = private constant [32 x i8] [i8 139, i8 17, i8 80, i8 199, i8 235, i8 129, i8 248, i8 249, i8 128, i8 202, i8 129, i8 23, i8 244, i8 0, i8 33, i8 112, i8 122, i8 205, i8 145, i8 224, i8 199, i8 154, i8 203, i8 155, i8 221, i8 174, i8 184, i8 251, i8 169, i8 147, i8 27, i8 188]
@avx2_psrlv_q_256_0_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrlv_q_256_0_name = private constant [19 x i8] c"avx2_psrlv_q_256_0\00"
@avx2_psrlv_q_256_1_a = private constant [32 x i8] [i8 131, i8 214, i8 170, i8 227, i8 21, i8 177, i8 32, i8 17, i8 112, i8 180, i8 66, i8 155, i8 114, i8 68, i8 132, i8 180, i8 61, i8 55, i8 189, i8 149, i8 247, i8 93, i8 85, i8 67, i8 91, i8 120, i8 65, i8 249, i8 221, i8 231, i8 126, i8 219]
@avx2_psrlv_q_256_1_b = private constant [32 x i8] [i8 196, i8 135, i8 125, i8 174, i8 193, i8 210, i8 77, i8 151, i8 212, i8 12, i8 222, i8 145, i8 26, i8 55, i8 119, i8 65, i8 73, i8 116, i8 19, i8 48, i8 28, i8 9, i8 206, i8 164, i8 220, i8 23, i8 171, i8 173, i8 57, i8 21, i8 227, i8 22]
@avx2_psrlv_q_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrlv_q_256_1_name = private constant [19 x i8] c"avx2_psrlv_q_256_1\00"
@avx2_psrav_d_0_a = private constant [16 x i8] [i8 52, i8 36, i8 47, i8 56, i8 34, i8 183, i8 33, i8 126, i8 101, i8 11, i8 94, i8 37, i8 20, i8 243, i8 198, i8 102]
@avx2_psrav_d_0_b = private constant [16 x i8] [i8 176, i8 102, i8 155, i8 204, i8 39, i8 242, i8 235, i8 210, i8 64, i8 190, i8 245, i8 254, i8 1, i8 66, i8 48, i8 152]
@avx2_psrav_d_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrav_d_0_name = private constant [15 x i8] c"avx2_psrav_d_0\00"
@avx2_psrav_d_1_a = private constant [16 x i8] [i8 47, i8 70, i8 146, i8 31, i8 239, i8 61, i8 176, i8 255, i8 154, i8 148, i8 125, i8 65, i8 59, i8 4, i8 215, i8 53]
@avx2_psrav_d_1_b = private constant [16 x i8] [i8 52, i8 18, i8 113, i8 225, i8 246, i8 78, i8 211, i8 70, i8 226, i8 168, i8 110, i8 108, i8 60, i8 242, i8 247, i8 210]
@avx2_psrav_d_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrav_d_1_name = private constant [15 x i8] c"avx2_psrav_d_1\00"
@avx2_psrav_d_256_0_a = private constant [32 x i8] [i8 16, i8 49, i8 106, i8 253, i8 194, i8 233, i8 53, i8 106, i8 10, i8 144, i8 122, i8 95, i8 165, i8 252, i8 124, i8 64, i8 209, i8 81, i8 53, i8 35, i8 19, i8 76, i8 47, i8 135, i8 229, i8 200, i8 55, i8 248, i8 250, i8 79, i8 78, i8 86]
@avx2_psrav_d_256_0_b = private constant [32 x i8] [i8 226, i8 240, i8 147, i8 253, i8 169, i8 83, i8 192, i8 218, i8 234, i8 227, i8 78, i8 222, i8 181, i8 199, i8 74, i8 111, i8 196, i8 35, i8 139, i8 100, i8 217, i8 199, i8 156, i8 161, i8 203, i8 212, i8 18, i8 236, i8 4, i8 6, i8 206, i8 233]
@avx2_psrav_d_256_0_r = private constant [32 x i8] [i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0]
@avx2_psrav_d_256_0_name = private constant [19 x i8] c"avx2_psrav_d_256_0\00"
@avx2_psrav_d_256_1_a = private constant [32 x i8] [i8 184, i8 249, i8 24, i8 68, i8 230, i8 245, i8 55, i8 189, i8 57, i8 199, i8 76, i8 213, i8 96, i8 30, i8 170, i8 43, i8 44, i8 147, i8 16, i8 202, i8 239, i8 110, i8 130, i8 26, i8 200, i8 41, i8 152, i8 2, i8 99, i8 177, i8 23, i8 137]
@avx2_psrav_d_256_1_b = private constant [32 x i8] [i8 44, i8 80, i8 125, i8 134, i8 82, i8 34, i8 155, i8 25, i8 78, i8 160, i8 118, i8 210, i8 54, i8 168, i8 28, i8 191, i8 48, i8 164, i8 78, i8 41, i8 61, i8 52, i8 150, i8 239, i8 162, i8 46, i8 192, i8 132, i8 35, i8 202, i8 133, i8 63]
@avx2_psrav_d_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255]
@avx2_psrav_d_256_1_name = private constant [19 x i8] c"avx2_psrav_d_256_1\00"
@avx_vpermilvar_ps_0_a = private constant [16 x i8] [i8 0, i8 144, i8 133, i8 67, i8 0, i8 64, i8 153, i8 195, i8 0, i8 128, i8 110, i8 194, i8 0, i8 80, i8 233, i8 67]
@avx_vpermilvar_ps_0_b = private constant [16 x i8] [i8 206, i8 150, i8 248, i8 140, i8 2, i8 2, i8 228, i8 48, i8 70, i8 123, i8 22, i8 46, i8 102, i8 7, i8 105, i8 54]
@avx_vpermilvar_ps_0_r = private constant [16 x i8] [i8 0, i8 128, i8 110, i8 194, i8 0, i8 128, i8 110, i8 194, i8 0, i8 128, i8 110, i8 194, i8 0, i8 128, i8 110, i8 194]
@avx_vpermilvar_ps_0_name = private constant [20 x i8] c"avx_vpermilvar_ps_0\00"
@avx_vpermilvar_ps_1_a = private constant [16 x i8] [i8 0, i8 224, i8 227, i8 67, i8 0, i8 0, i8 155, i8 65, i8 0, i8 240, i8 168, i8 67, i8 0, i8 32, i8 68, i8 195]
@avx_vpermilvar_ps_1_b = private constant [16 x i8] [i8 61, i8 32, i8 28, i8 58, i8 56, i8 218, i8 156, i8 71, i8 88, i8 97, i8 93, i8 77, i8 190, i8 215, i8 64, i8 20]
@avx_vpermilvar_ps_1_r = private constant [16 x i8] [i8 0, i8 0, i8 155, i8 65, i8 0, i8 224, i8 227, i8 67, i8 0, i8 224, i8 227, i8 67, i8 0, i8 240, i8 168, i8 67]
@avx_vpermilvar_ps_1_name = private constant [20 x i8] c"avx_vpermilvar_ps_1\00"
@avx_vpermilvar_ps_256_0_a = private constant [32 x i8] [i8 0, i8 64, i8 146, i8 195, i8 0, i8 80, i8 163, i8 67, i8 0, i8 128, i8 31, i8 66, i8 0, i8 80, i8 141, i8 195, i8 0, i8 112, i8 188, i8 67, i8 0, i8 192, i8 132, i8 67, i8 0, i8 192, i8 49, i8 195, i8 0, i8 64, i8 122, i8 67]
@avx_vpermilvar_ps_256_0_b = private constant [32 x i8] [i8 236, i8 117, i8 19, i8 151, i8 47, i8 88, i8 225, i8 205, i8 18, i8 87, i8 139, i8 26, i8 175, i8 176, i8 162, i8 169, i8 247, i8 58, i8 166, i8 79, i8 124, i8 142, i8 157, i8 82, i8 68, i8 119, i8 154, i8 148, i8 127, i8 51, i8 240, i8 12]
@avx_vpermilvar_ps_256_0_r = private constant [32 x i8] [i8 0, i8 64, i8 146, i8 195, i8 0, i8 80, i8 141, i8 195, i8 0, i8 128, i8 31, i8 66, i8 0, i8 80, i8 141, i8 195, i8 0, i8 64, i8 122, i8 67, i8 0, i8 112, i8 188, i8 67, i8 0, i8 112, i8 188, i8 67, i8 0, i8 64, i8 122, i8 67]
@avx_vpermilvar_ps_256_0_name = private constant [24 x i8] c"avx_vpermilvar_ps_256_0\00"
@avx_vpermilvar_ps_256_1_a = private constant [32 x i8] [i8 0, i8 128, i8 28, i8 66, i8 0, i8 160, i8 208, i8 195, i8 0, i8 80, i8 222, i8 195, i8 0, i8 0, i8 236, i8 66, i8 0, i8 224, i8 22, i8 67, i8 0, i8 128, i8 43, i8 66, i8 0, i8 192, i8 237, i8 67, i8 0, i8 16, i8 247, i8 195]
@avx_vpermilvar_ps_256_1_b = private constant [32 x i8] [i8 51, i8 111, i8 192, i8 146, i8 159, i8 42, i8 114, i8 191, i8 135, i8 126, i8 98, i8 132, i8 178, i8 74, i8 137, i8 211, i8 1, i8 71, i8 49, i8 73, i8 39, i8 169, i8 49, i8 32, i8 207, i8 51, i8 64, i8 205, i8 17, i8 183, i8 74, i8 7]
@avx_vpermilvar_ps_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 236, i8 66, i8 0, i8 0, i8 236, i8 66, i8 0, i8 0, i8 236, i8 66, i8 0, i8 80, i8 222, i8 195, i8 0, i8 128, i8 43, i8 66, i8 0, i8 16, i8 247, i8 195, i8 0, i8 16, i8 247, i8 195, i8 0, i8 128, i8 43, i8 66]
@avx_vpermilvar_ps_256_1_name = private constant [24 x i8] c"avx_vpermilvar_ps_256_1\00"
@avx_vpermilvar_pd_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 62, i8 121, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 120, i8 86, i8 192]
@avx_vpermilvar_pd_0_b = private constant [16 x i8] [i8 60, i8 84, i8 233, i8 218, i8 49, i8 36, i8 172, i8 10, i8 140, i8 103, i8 2, i8 15, i8 71, i8 239, i8 198, i8 170]
@avx_vpermilvar_pd_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 62, i8 121, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 62, i8 121, i8 192]
@avx_vpermilvar_pd_0_name = private constant [20 x i8] c"avx_vpermilvar_pd_0\00"
@avx_vpermilvar_pd_1_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 50, i8 114, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 72, i8 82, i8 192]
@avx_vpermilvar_pd_1_b = private constant [16 x i8] [i8 180, i8 253, i8 113, i8 6, i8 199, i8 17, i8 206, i8 59, i8 232, i8 125, i8 254, i8 178, i8 75, i8 105, i8 152, i8 157]
@avx_vpermilvar_pd_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 50, i8 114, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 50, i8 114, i8 192]
@avx_vpermilvar_pd_1_name = private constant [20 x i8] c"avx_vpermilvar_pd_1\00"
@avx_vpermilvar_pd_256_0_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 104, i8 87, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 212, i8 123, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 119, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 88, i8 95, i8 64]
@avx_vpermilvar_pd_256_0_b = private constant [32 x i8] [i8 35, i8 4, i8 37, i8 229, i8 139, i8 230, i8 163, i8 164, i8 7, i8 135, i8 14, i8 181, i8 4, i8 47, i8 161, i8 132, i8 21, i8 194, i8 38, i8 68, i8 190, i8 211, i8 163, i8 3, i8 128, i8 35, i8 235, i8 82, i8 4, i8 202, i8 191, i8 165]
@avx_vpermilvar_pd_256_0_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 212, i8 123, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 212, i8 123, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 119, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 119, i8 192]
@avx_vpermilvar_pd_256_0_name = private constant [24 x i8] c"avx_vpermilvar_pd_256_0\00"
@avx_vpermilvar_pd_256_1_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 230, i8 122, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 228, i8 125, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 216, i8 91, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 50, i8 114, i8 192]
@avx_vpermilvar_pd_256_1_b = private constant [32 x i8] [i8 222, i8 193, i8 116, i8 137, i8 65, i8 134, i8 18, i8 57, i8 123, i8 15, i8 232, i8 141, i8 69, i8 56, i8 198, i8 127, i8 146, i8 146, i8 48, i8 172, i8 73, i8 142, i8 160, i8 104, i8 163, i8 147, i8 163, i8 151, i8 29, i8 41, i8 211, i8 35]
@avx_vpermilvar_pd_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 228, i8 125, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 228, i8 125, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 50, i8 114, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 50, i8 114, i8 192]
@avx_vpermilvar_pd_256_1_name = private constant [24 x i8] c"avx_vpermilvar_pd_256_1\00"
@avx2_permd_0_a = private constant [32 x i8] [i8 19, i8 3, i8 17, i8 227, i8 203, i8 167, i8 172, i8 218, i8 115, i8 143, i8 185, i8 253, i8 67, i8 51, i8 200, i8 120, i8 237, i8 110, i8 255, i8 243, i8 236, i8 154, i8 208, i8 169, i8 111, i8 57, i8 38, i8 252, i8 197, i8 193, i8 238, i8 68]
@avx2_permd_0_b = private constant [32 x i8] [i8 72, i8 110, i8 139, i8 191, i8 149, i8 111, i8 29, i8 13, i8 74, i8 138, i8 208, i8 8, i8 150, i8 21, i8 1, i8 33, i8 69, i8 203, i8 129, i8 134, i8 86, i8 93, i8 34, i8 182, i8 186, i8 166, i8 34, i8 44, i8 234, i8 44, i8 6, i8 250]
@avx2_permd_0_r = private constant [32 x i8] [i8 19, i8 3, i8 17, i8 227, i8 236, i8 154, i8 208, i8 169, i8 115, i8 143, i8 185, i8 253, i8 111, i8 57, i8 38, i8 252, i8 236, i8 154, i8 208, i8 169, i8 111, i8 57, i8 38, i8 252, i8 115, i8 143, i8 185, i8 253, i8 115, i8 143, i8 185, i8 253]
@avx2_permd_0_name = private constant [13 x i8] c"avx2_permd_0\00"
@avx2_permd_1_a = private constant [32 x i8] [i8 53, i8 74, i8 141, i8 147, i8 136, i8 40, i8 64, i8 55, i8 148, i8 251, i8 253, i8 2, i8 32, i8 248, i8 193, i8 86, i8 226, i8 110, i8 249, i8 217, i8 79, i8 174, i8 54, i8 37, i8 145, i8 105, i8 44, i8 4, i8 106, i8 21, i8 178, i8 1]
@avx2_permd_1_b = private constant [32 x i8] [i8 92, i8 175, i8 107, i8 9, i8 200, i8 141, i8 88, i8 45, i8 247, i8 45, i8 123, i8 221, i8 28, i8 69, i8 251, i8 104, i8 221, i8 254, i8 119, i8 211, i8 15, i8 151, i8 46, i8 190, i8 138, i8 111, i8 233, i8 116, i8 93, i8 178, i8 4, i8 59]
@avx2_permd_1_r = private constant [32 x i8] [i8 226, i8 110, i8 249, i8 217, i8 53, i8 74, i8 141, i8 147, i8 106, i8 21, i8 178, i8 1, i8 226, i8 110, i8 249, i8 217, i8 79, i8 174, i8 54, i8 37, i8 106, i8 21, i8 178, i8 1, i8 148, i8 251, i8 253, i8 2, i8 79, i8 174, i8 54, i8 37]
@avx2_permd_1_name = private constant [13 x i8] c"avx2_permd_1\00"
@avx2_permps_0_a = private constant [32 x i8] [i8 0, i8 0, i8 139, i8 195, i8 0, i8 128, i8 127, i8 66, i8 0, i8 0, i8 212, i8 195, i8 0, i8 192, i8 220, i8 66, i8 0, i8 64, i8 13, i8 67, i8 0, i8 32, i8 220, i8 67, i8 0, i8 96, i8 145, i8 67, i8 0, i8 0, i8 30, i8 193]
@avx2_permps_0_b = private constant [32 x i8] [i8 232, i8 217, i8 98, i8 25, i8 179, i8 196, i8 247, i8 219, i8 164, i8 190, i8 249, i8 54, i8 212, i8 37, i8 134, i8 44, i8 185, i8 134, i8 2, i8 148, i8 216, i8 180, i8 199, i8 236, i8 196, i8 108, i8 38, i8 94, i8 220, i8 161, i8 252, i8 73]
@avx2_permps_0_r = private constant [32 x i8] [i8 0, i8 0, i8 139, i8 195, i8 0, i8 192, i8 220, i8 66, i8 0, i8 64, i8 13, i8 67, i8 0, i8 64, i8 13, i8 67, i8 0, i8 128, i8 127, i8 66, i8 0, i8 0, i8 139, i8 195, i8 0, i8 64, i8 13, i8 67, i8 0, i8 64, i8 13, i8 67]
@avx2_permps_0_name = private constant [14 x i8] c"avx2_permps_0\00"
@avx2_permps_1_a = private constant [32 x i8] [i8 0, i8 32, i8 60, i8 67, i8 0, i8 0, i8 212, i8 67, i8 0, i8 224, i8 223, i8 67, i8 0, i8 160, i8 122, i8 67, i8 0, i8 224, i8 212, i8 67, i8 0, i8 64, i8 23, i8 195, i8 0, i8 128, i8 18, i8 66, i8 0, i8 96, i8 179, i8 67]
@avx2_permps_1_b = private constant [32 x i8] [i8 86, i8 42, i8 227, i8 24, i8 78, i8 183, i8 0, i8 135, i8 9, i8 239, i8 202, i8 199, i8 50, i8 12, i8 94, i8 159, i8 68, i8 231, i8 238, i8 161, i8 5, i8 200, i8 95, i8 23, i8 247, i8 94, i8 99, i8 233, i8 91, i8 124, i8 79, i8 193]
@avx2_permps_1_r = private constant [32 x i8] [i8 0, i8 128, i8 18, i8 66, i8 0, i8 128, i8 18, i8 66, i8 0, i8 0, i8 212, i8 67, i8 0, i8 224, i8 223, i8 67, i8 0, i8 224, i8 212, i8 67, i8 0, i8 64, i8 23, i8 195, i8 0, i8 96, i8 179, i8 67, i8 0, i8 160, i8 122, i8 67]
@avx2_permps_1_name = private constant [14 x i8] c"avx2_permps_1\00"
@sse2_psll_w_0_a = private constant [16 x i8] [i8 143, i8 164, i8 199, i8 238, i8 82, i8 145, i8 56, i8 57, i8 93, i8 2, i8 31, i8 83, i8 18, i8 51, i8 255, i8 251]
@sse2_psll_w_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 156, i8 171, i8 34, i8 120, i8 54, i8 224, i8 129, i8 105]
@sse2_psll_w_0_r = private constant [16 x i8] [i8 120, i8 36, i8 56, i8 118, i8 144, i8 138, i8 192, i8 201, i8 232, i8 18, i8 248, i8 152, i8 144, i8 152, i8 248, i8 223]
@sse2_psll_w_0_name = private constant [14 x i8] c"sse2_psll_w_0\00"
@sse2_psll_w_1_a = private constant [16 x i8] [i8 222, i8 167, i8 193, i8 38, i8 232, i8 110, i8 32, i8 170, i8 125, i8 193, i8 111, i8 205, i8 38, i8 113, i8 38, i8 176]
@sse2_psll_w_1_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 236, i8 123, i8 27, i8 14, i8 167, i8 7, i8 240, i8 135]
@sse2_psll_w_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 128, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 0, i8 128, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_w_1_name = private constant [14 x i8] c"sse2_psll_w_1\00"
@sse2_psll_w_2_a = private constant [16 x i8] [i8 29, i8 122, i8 76, i8 231, i8 9, i8 24, i8 70, i8 213, i8 123, i8 84, i8 41, i8 38, i8 115, i8 110, i8 103, i8 143]
@sse2_psll_w_2_b = private constant [16 x i8] [i8 21, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 50, i8 28, i8 242, i8 74, i8 12, i8 240, i8 202, i8 97]
@sse2_psll_w_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_w_2_name = private constant [14 x i8] c"sse2_psll_w_2\00"
@sse2_psll_w_avx_0_a = private constant [16 x i8] [i8 41, i8 229, i8 228, i8 87, i8 117, i8 21, i8 234, i8 63, i8 213, i8 39, i8 165, i8 19, i8 65, i8 11, i8 28, i8 180]
@sse2_psll_w_avx_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 12, i8 40, i8 203, i8 109, i8 7, i8 142, i8 213, i8 114]
@sse2_psll_w_avx_0_r = private constant [16 x i8] [i8 72, i8 41, i8 32, i8 191, i8 168, i8 171, i8 80, i8 255, i8 168, i8 62, i8 40, i8 157, i8 8, i8 90, i8 224, i8 160]
@sse2_psll_w_avx_0_name = private constant [18 x i8] c"sse2_psll_w_avx_0\00"
@sse2_psll_w_avx_1_a = private constant [16 x i8] [i8 153, i8 251, i8 214, i8 109, i8 177, i8 194, i8 68, i8 101, i8 108, i8 101, i8 102, i8 3, i8 194, i8 12, i8 160, i8 200]
@sse2_psll_w_avx_1_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 119, i8 171, i8 86, i8 81, i8 255, i8 1, i8 144, i8 232]
@sse2_psll_w_avx_1_r = private constant [16 x i8] [i8 0, i8 128, i8 0, i8 0, i8 0, i8 128, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_w_avx_1_name = private constant [18 x i8] c"sse2_psll_w_avx_1\00"
@sse2_psll_w_avx_2_a = private constant [16 x i8] [i8 37, i8 51, i8 121, i8 36, i8 247, i8 30, i8 242, i8 164, i8 236, i8 233, i8 173, i8 200, i8 72, i8 14, i8 68, i8 142]
@sse2_psll_w_avx_2_b = private constant [16 x i8] [i8 21, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 226, i8 165, i8 222, i8 53, i8 161, i8 166, i8 76, i8 142]
@sse2_psll_w_avx_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_w_avx_2_name = private constant [18 x i8] c"sse2_psll_w_avx_2\00"
@sse2_pslli_w_0_a = private constant [16 x i8] [i8 187, i8 238, i8 152, i8 84, i8 107, i8 46, i8 9, i8 89, i8 155, i8 138, i8 148, i8 115, i8 111, i8 151, i8 130, i8 13]
@sse2_pslli_w_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_pslli_w_0_r = private constant [16 x i8] [i8 216, i8 117, i8 192, i8 164, i8 88, i8 115, i8 72, i8 200, i8 216, i8 84, i8 160, i8 156, i8 120, i8 187, i8 16, i8 108]
@sse2_pslli_w_0_name = private constant [15 x i8] c"sse2_pslli_w_0\00"
@sse2_pslli_w_1_a = private constant [16 x i8] [i8 247, i8 83, i8 110, i8 160, i8 7, i8 1, i8 196, i8 85, i8 40, i8 87, i8 81, i8 220, i8 135, i8 135, i8 239, i8 202]
@sse2_pslli_w_1_b = private constant [4 x i8] [i8 21, i8 0, i8 0, i8 0]
@sse2_pslli_w_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_pslli_w_1_name = private constant [15 x i8] c"sse2_pslli_w_1\00"
@sse2_pslli_w_avx_0_a = private constant [16 x i8] [i8 107, i8 55, i8 141, i8 107, i8 135, i8 188, i8 151, i8 37, i8 96, i8 133, i8 144, i8 52, i8 42, i8 237, i8 234, i8 15]
@sse2_pslli_w_avx_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_pslli_w_avx_0_r = private constant [16 x i8] [i8 88, i8 187, i8 104, i8 92, i8 56, i8 228, i8 184, i8 44, i8 0, i8 43, i8 128, i8 164, i8 80, i8 105, i8 80, i8 127]
@sse2_pslli_w_avx_0_name = private constant [19 x i8] c"sse2_pslli_w_avx_0\00"
@sse2_pslli_w_avx_1_a = private constant [16 x i8] [i8 244, i8 154, i8 190, i8 247, i8 120, i8 63, i8 179, i8 92, i8 29, i8 125, i8 23, i8 158, i8 254, i8 88, i8 5, i8 22]
@sse2_pslli_w_avx_1_b = private constant [4 x i8] [i8 21, i8 0, i8 0, i8 0]
@sse2_pslli_w_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_pslli_w_avx_1_name = private constant [19 x i8] c"sse2_pslli_w_avx_1\00"
@sse2_pslli_w_3_a = private constant [16 x i8] [i8 17, i8 235, i8 90, i8 222, i8 141, i8 133, i8 31, i8 102, i8 15, i8 231, i8 210, i8 50, i8 140, i8 49, i8 220, i8 105]
@sse2_pslli_w_3_r = private constant [16 x i8] [i8 136, i8 88, i8 208, i8 242, i8 104, i8 44, i8 248, i8 48, i8 120, i8 56, i8 144, i8 150, i8 96, i8 140, i8 224, i8 78]
@sse2_pslli_w_3_name = private constant [15 x i8] c"sse2_pslli_w_3\00"
@sse2_pslli_w_1000_a = private constant [16 x i8] [i8 77, i8 21, i8 226, i8 164, i8 57, i8 32, i8 80, i8 228, i8 115, i8 227, i8 255, i8 85, i8 58, i8 93, i8 22, i8 239]
@sse2_pslli_w_1000_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_pslli_w_1000_name = private constant [18 x i8] c"sse2_pslli_w_1000\00"
@avx2_psll_w_0_a = private constant [32 x i8] [i8 10, i8 84, i8 155, i8 121, i8 6, i8 253, i8 78, i8 114, i8 180, i8 228, i8 6, i8 118, i8 45, i8 153, i8 108, i8 171, i8 108, i8 115, i8 82, i8 123, i8 9, i8 166, i8 156, i8 155, i8 74, i8 145, i8 35, i8 65, i8 96, i8 209, i8 139, i8 12]
@avx2_psll_w_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 138, i8 164, i8 29, i8 99, i8 34, i8 145, i8 208, i8 132]
@avx2_psll_w_0_r = private constant [32 x i8] [i8 80, i8 160, i8 216, i8 204, i8 48, i8 232, i8 112, i8 146, i8 160, i8 37, i8 48, i8 176, i8 104, i8 201, i8 96, i8 91, i8 96, i8 155, i8 144, i8 218, i8 72, i8 48, i8 224, i8 220, i8 80, i8 138, i8 24, i8 9, i8 0, i8 139, i8 88, i8 100]
@avx2_psll_w_0_name = private constant [14 x i8] c"avx2_psll_w_0\00"
@avx2_psll_w_1_a = private constant [32 x i8] [i8 214, i8 78, i8 22, i8 221, i8 206, i8 39, i8 186, i8 106, i8 116, i8 207, i8 206, i8 4, i8 110, i8 186, i8 40, i8 102, i8 252, i8 44, i8 63, i8 127, i8 73, i8 254, i8 213, i8 202, i8 41, i8 240, i8 109, i8 241, i8 203, i8 210, i8 219, i8 240]
@avx2_psll_w_1_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 132, i8 22, i8 129, i8 16, i8 59, i8 117, i8 30, i8 229]
@avx2_psll_w_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 0, i8 128, i8 0, i8 128, i8 0, i8 128, i8 0, i8 128, i8 0, i8 128, i8 0, i8 128]
@avx2_psll_w_1_name = private constant [14 x i8] c"avx2_psll_w_1\00"
@avx2_psll_w_2_a = private constant [32 x i8] [i8 146, i8 172, i8 121, i8 30, i8 171, i8 202, i8 99, i8 226, i8 160, i8 199, i8 235, i8 96, i8 80, i8 212, i8 130, i8 143, i8 27, i8 30, i8 8, i8 12, i8 42, i8 2, i8 118, i8 11, i8 76, i8 19, i8 120, i8 0, i8 179, i8 225, i8 103, i8 20]
@avx2_psll_w_2_b = private constant [16 x i8] [i8 21, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 86, i8 95, i8 69, i8 80, i8 230, i8 131, i8 255, i8 226]
@avx2_psll_w_2_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psll_w_2_name = private constant [14 x i8] c"avx2_psll_w_2\00"
@avx2_pslli_w_0_a = private constant [32 x i8] [i8 103, i8 5, i8 113, i8 180, i8 68, i8 249, i8 227, i8 208, i8 2, i8 150, i8 178, i8 126, i8 199, i8 225, i8 93, i8 18, i8 192, i8 68, i8 97, i8 227, i8 157, i8 102, i8 0, i8 148, i8 185, i8 149, i8 208, i8 94, i8 1, i8 88, i8 139, i8 73]
@avx2_pslli_w_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@avx2_pslli_w_0_r = private constant [32 x i8] [i8 56, i8 43, i8 136, i8 163, i8 32, i8 202, i8 24, i8 135, i8 16, i8 176, i8 144, i8 245, i8 56, i8 14, i8 232, i8 146, i8 0, i8 38, i8 8, i8 27, i8 232, i8 52, i8 0, i8 160, i8 200, i8 173, i8 128, i8 246, i8 8, i8 192, i8 88, i8 76]
@avx2_pslli_w_0_name = private constant [15 x i8] c"avx2_pslli_w_0\00"
@avx2_pslli_w_1_a = private constant [32 x i8] [i8 123, i8 37, i8 43, i8 19, i8 233, i8 185, i8 66, i8 105, i8 92, i8 160, i8 255, i8 159, i8 132, i8 123, i8 107, i8 87, i8 125, i8 177, i8 118, i8 25, i8 204, i8 207, i8 3, i8 45, i8 49, i8 113, i8 97, i8 22, i8 130, i8 104, i8 106, i8 44]
@avx2_pslli_w_1_b = private constant [4 x i8] [i8 21, i8 0, i8 0, i8 0]
@avx2_pslli_w_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_pslli_w_1_name = private constant [15 x i8] c"avx2_pslli_w_1\00"
@avx2_pslli_w_3_a = private constant [32 x i8] [i8 223, i8 220, i8 2, i8 251, i8 202, i8 75, i8 190, i8 224, i8 29, i8 114, i8 216, i8 240, i8 3, i8 173, i8 238, i8 185, i8 121, i8 94, i8 94, i8 236, i8 251, i8 75, i8 208, i8 161, i8 5, i8 172, i8 59, i8 108, i8 89, i8 208, i8 221, i8 103]
@avx2_pslli_w_3_r = private constant [32 x i8] [i8 248, i8 230, i8 16, i8 216, i8 80, i8 94, i8 240, i8 5, i8 232, i8 144, i8 192, i8 134, i8 24, i8 104, i8 112, i8 207, i8 200, i8 243, i8 240, i8 98, i8 216, i8 95, i8 128, i8 14, i8 40, i8 96, i8 216, i8 97, i8 200, i8 130, i8 232, i8 62]
@avx2_pslli_w_3_name = private constant [15 x i8] c"avx2_pslli_w_3\00"
@avx2_pslli_w_1000_a = private constant [32 x i8] [i8 98, i8 208, i8 158, i8 184, i8 173, i8 41, i8 156, i8 146, i8 101, i8 64, i8 110, i8 35, i8 160, i8 16, i8 187, i8 95, i8 55, i8 149, i8 217, i8 42, i8 26, i8 246, i8 163, i8 177, i8 110, i8 245, i8 215, i8 168, i8 163, i8 120, i8 106, i8 219]
@avx2_pslli_w_1000_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_pslli_w_1000_name = private constant [18 x i8] c"avx2_pslli_w_1000\00"
@sse2_psll_d_0_a = private constant [16 x i8] [i8 78, i8 79, i8 76, i8 12, i8 220, i8 138, i8 178, i8 84, i8 233, i8 153, i8 0, i8 42, i8 66, i8 229, i8 103, i8 41]
@sse2_psll_d_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 244, i8 161, i8 245, i8 89, i8 42, i8 197, i8 91, i8 142]
@sse2_psll_d_0_r = private constant [16 x i8] [i8 112, i8 122, i8 98, i8 98, i8 224, i8 86, i8 148, i8 165, i8 72, i8 207, i8 4, i8 80, i8 16, i8 42, i8 63, i8 75]
@sse2_psll_d_0_name = private constant [14 x i8] c"sse2_psll_d_0\00"
@sse2_psll_d_1_a = private constant [16 x i8] [i8 184, i8 211, i8 199, i8 105, i8 224, i8 218, i8 226, i8 176, i8 73, i8 9, i8 79, i8 253, i8 202, i8 4, i8 252, i8 171]
@sse2_psll_d_1_b = private constant [16 x i8] [i8 31, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 250, i8 125, i8 212, i8 193, i8 159, i8 68, i8 81]
@sse2_psll_d_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_d_1_name = private constant [14 x i8] c"sse2_psll_d_1\00"
@sse2_psll_d_2_a = private constant [16 x i8] [i8 127, i8 153, i8 125, i8 79, i8 51, i8 117, i8 237, i8 65, i8 21, i8 147, i8 22, i8 195, i8 70, i8 79, i8 211, i8 191]
@sse2_psll_d_2_b = private constant [16 x i8] [i8 37, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 215, i8 49, i8 48, i8 1, i8 72, i8 97, i8 211, i8 72]
@sse2_psll_d_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_d_2_name = private constant [14 x i8] c"sse2_psll_d_2\00"
@sse2_psll_d_avx_0_a = private constant [16 x i8] [i8 18, i8 208, i8 202, i8 214, i8 180, i8 136, i8 127, i8 125, i8 183, i8 150, i8 115, i8 183, i8 241, i8 159, i8 73, i8 192]
@sse2_psll_d_avx_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 181, i8 69, i8 132, i8 97, i8 17, i8 176, i8 64, i8 56]
@sse2_psll_d_avx_0_r = private constant [16 x i8] [i8 144, i8 128, i8 86, i8 182, i8 160, i8 69, i8 252, i8 235, i8 184, i8 181, i8 156, i8 187, i8 136, i8 255, i8 76, i8 2]
@sse2_psll_d_avx_0_name = private constant [18 x i8] c"sse2_psll_d_avx_0\00"
@sse2_psll_d_avx_1_a = private constant [16 x i8] [i8 175, i8 135, i8 131, i8 19, i8 102, i8 18, i8 23, i8 99, i8 68, i8 15, i8 152, i8 144, i8 169, i8 19, i8 54, i8 190]
@sse2_psll_d_avx_1_b = private constant [16 x i8] [i8 31, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 177, i8 202, i8 161, i8 4, i8 136, i8 166, i8 62, i8 36]
@sse2_psll_d_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 128, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128]
@sse2_psll_d_avx_1_name = private constant [18 x i8] c"sse2_psll_d_avx_1\00"
@sse2_psll_d_avx_2_a = private constant [16 x i8] [i8 132, i8 104, i8 197, i8 63, i8 180, i8 175, i8 12, i8 155, i8 119, i8 205, i8 150, i8 242, i8 41, i8 211, i8 94, i8 191]
@sse2_psll_d_avx_2_b = private constant [16 x i8] [i8 37, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 43, i8 238, i8 154, i8 4, i8 62, i8 63, i8 248]
@sse2_psll_d_avx_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_d_avx_2_name = private constant [18 x i8] c"sse2_psll_d_avx_2\00"
@sse2_pslli_d_0_a = private constant [16 x i8] [i8 98, i8 36, i8 150, i8 144, i8 48, i8 68, i8 254, i8 255, i8 82, i8 48, i8 30, i8 176, i8 13, i8 184, i8 113, i8 240]
@sse2_pslli_d_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_pslli_d_0_r = private constant [16 x i8] [i8 16, i8 35, i8 177, i8 132, i8 128, i8 33, i8 242, i8 255, i8 144, i8 130, i8 241, i8 128, i8 104, i8 192, i8 141, i8 131]
@sse2_pslli_d_0_name = private constant [15 x i8] c"sse2_pslli_d_0\00"
@sse2_pslli_d_1_a = private constant [16 x i8] [i8 191, i8 165, i8 185, i8 145, i8 127, i8 184, i8 238, i8 41, i8 31, i8 3, i8 239, i8 62, i8 112, i8 187, i8 156, i8 64]
@sse2_pslli_d_1_b = private constant [4 x i8] [i8 37, i8 0, i8 0, i8 0]
@sse2_pslli_d_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_pslli_d_1_name = private constant [15 x i8] c"sse2_pslli_d_1\00"
@sse2_pslli_d_avx_0_a = private constant [16 x i8] [i8 198, i8 252, i8 157, i8 5, i8 227, i8 21, i8 63, i8 116, i8 148, i8 217, i8 103, i8 114, i8 146, i8 132, i8 52, i8 193]
@sse2_pslli_d_avx_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_pslli_d_avx_0_r = private constant [16 x i8] [i8 48, i8 230, i8 239, i8 44, i8 24, i8 175, i8 248, i8 161, i8 160, i8 204, i8 62, i8 147, i8 144, i8 36, i8 164, i8 9]
@sse2_pslli_d_avx_0_name = private constant [19 x i8] c"sse2_pslli_d_avx_0\00"
@sse2_pslli_d_avx_1_a = private constant [16 x i8] [i8 218, i8 234, i8 193, i8 33, i8 79, i8 169, i8 206, i8 233, i8 232, i8 164, i8 42, i8 51, i8 254, i8 223, i8 109, i8 89]
@sse2_pslli_d_avx_1_b = private constant [4 x i8] [i8 37, i8 0, i8 0, i8 0]
@sse2_pslli_d_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_pslli_d_avx_1_name = private constant [19 x i8] c"sse2_pslli_d_avx_1\00"
@sse2_pslli_d_3_a = private constant [16 x i8] [i8 105, i8 33, i8 92, i8 164, i8 63, i8 146, i8 173, i8 57, i8 238, i8 250, i8 51, i8 80, i8 248, i8 96, i8 211, i8 36]
@sse2_pslli_d_3_r = private constant [16 x i8] [i8 72, i8 11, i8 225, i8 34, i8 248, i8 145, i8 108, i8 205, i8 112, i8 215, i8 159, i8 129, i8 192, i8 7, i8 155, i8 38]
@sse2_pslli_d_3_name = private constant [15 x i8] c"sse2_pslli_d_3\00"
@sse2_pslli_d_1000_a = private constant [16 x i8] [i8 96, i8 74, i8 216, i8 230, i8 7, i8 159, i8 7, i8 143, i8 83, i8 77, i8 37, i8 106, i8 162, i8 74, i8 127, i8 222]
@sse2_pslli_d_1000_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_pslli_d_1000_name = private constant [18 x i8] c"sse2_pslli_d_1000\00"
@avx2_psll_d_0_a = private constant [32 x i8] [i8 160, i8 13, i8 198, i8 245, i8 19, i8 230, i8 245, i8 152, i8 102, i8 206, i8 73, i8 40, i8 79, i8 150, i8 105, i8 229, i8 234, i8 90, i8 216, i8 89, i8 120, i8 174, i8 104, i8 13, i8 165, i8 237, i8 227, i8 238, i8 0, i8 73, i8 72, i8 190]
@avx2_psll_d_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 193, i8 71, i8 180, i8 253, i8 48, i8 41, i8 149, i8 236]
@avx2_psll_d_0_r = private constant [32 x i8] [i8 0, i8 109, i8 48, i8 174, i8 152, i8 48, i8 175, i8 199, i8 48, i8 115, i8 78, i8 66, i8 120, i8 178, i8 76, i8 43, i8 80, i8 215, i8 194, i8 206, i8 192, i8 115, i8 69, i8 107, i8 40, i8 109, i8 31, i8 119, i8 0, i8 72, i8 66, i8 242]
@avx2_psll_d_0_name = private constant [14 x i8] c"avx2_psll_d_0\00"
@avx2_psll_d_1_a = private constant [32 x i8] [i8 5, i8 145, i8 94, i8 38, i8 184, i8 255, i8 94, i8 75, i8 248, i8 255, i8 84, i8 14, i8 116, i8 115, i8 74, i8 76, i8 231, i8 164, i8 171, i8 87, i8 21, i8 59, i8 158, i8 152, i8 25, i8 142, i8 248, i8 26, i8 12, i8 249, i8 248, i8 14]
@avx2_psll_d_1_b = private constant [16 x i8] [i8 31, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 92, i8 45, i8 202, i8 8, i8 211, i8 114, i8 154, i8 196]
@avx2_psll_d_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 128, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 0, i8 0, i8 0, i8 128, i8 0, i8 0, i8 0, i8 128, i8 0, i8 0, i8 0, i8 0]
@avx2_psll_d_1_name = private constant [14 x i8] c"avx2_psll_d_1\00"
@avx2_psll_d_2_a = private constant [32 x i8] [i8 250, i8 48, i8 22, i8 83, i8 37, i8 127, i8 44, i8 39, i8 113, i8 213, i8 3, i8 248, i8 142, i8 46, i8 188, i8 178, i8 176, i8 6, i8 116, i8 120, i8 198, i8 81, i8 64, i8 170, i8 207, i8 216, i8 65, i8 158, i8 40, i8 104, i8 220, i8 110]
@avx2_psll_d_2_b = private constant [16 x i8] [i8 37, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 37, i8 40, i8 110, i8 100, i8 134, i8 178, i8 213, i8 151]
@avx2_psll_d_2_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psll_d_2_name = private constant [14 x i8] c"avx2_psll_d_2\00"
@avx2_pslli_d_0_a = private constant [32 x i8] [i8 201, i8 43, i8 123, i8 176, i8 223, i8 209, i8 169, i8 66, i8 243, i8 184, i8 20, i8 138, i8 89, i8 169, i8 153, i8 58, i8 62, i8 160, i8 152, i8 183, i8 215, i8 33, i8 209, i8 52, i8 61, i8 85, i8 148, i8 212, i8 47, i8 81, i8 241, i8 22]
@avx2_pslli_d_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@avx2_pslli_d_0_r = private constant [32 x i8] [i8 72, i8 94, i8 217, i8 131, i8 248, i8 142, i8 78, i8 21, i8 152, i8 199, i8 165, i8 80, i8 200, i8 74, i8 205, i8 212, i8 240, i8 1, i8 197, i8 188, i8 184, i8 14, i8 137, i8 166, i8 232, i8 169, i8 162, i8 164, i8 120, i8 137, i8 138, i8 183]
@avx2_pslli_d_0_name = private constant [15 x i8] c"avx2_pslli_d_0\00"
@avx2_pslli_d_1_a = private constant [32 x i8] [i8 221, i8 22, i8 136, i8 17, i8 132, i8 92, i8 165, i8 240, i8 195, i8 107, i8 95, i8 86, i8 251, i8 48, i8 163, i8 106, i8 191, i8 34, i8 54, i8 205, i8 172, i8 30, i8 188, i8 138, i8 58, i8 249, i8 170, i8 217, i8 102, i8 63, i8 99, i8 180]
@avx2_pslli_d_1_b = private constant [4 x i8] [i8 37, i8 0, i8 0, i8 0]
@avx2_pslli_d_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_pslli_d_1_name = private constant [15 x i8] c"avx2_pslli_d_1\00"
@avx2_pslli_d_3_a = private constant [32 x i8] [i8 103, i8 184, i8 225, i8 55, i8 180, i8 98, i8 191, i8 244, i8 243, i8 192, i8 85, i8 227, i8 56, i8 46, i8 252, i8 93, i8 179, i8 40, i8 87, i8 127, i8 142, i8 159, i8 26, i8 204, i8 201, i8 173, i8 140, i8 242, i8 254, i8 253, i8 1, i8 220]
@avx2_pslli_d_3_r = private constant [32 x i8] [i8 56, i8 195, i8 13, i8 191, i8 160, i8 21, i8 251, i8 165, i8 152, i8 7, i8 174, i8 26, i8 192, i8 113, i8 225, i8 239, i8 152, i8 69, i8 185, i8 250, i8 112, i8 252, i8 212, i8 96, i8 72, i8 110, i8 101, i8 148, i8 240, i8 239, i8 15, i8 224]
@avx2_pslli_d_3_name = private constant [15 x i8] c"avx2_pslli_d_3\00"
@avx2_pslli_d_1000_a = private constant [32 x i8] [i8 160, i8 195, i8 3, i8 106, i8 226, i8 222, i8 63, i8 57, i8 156, i8 140, i8 98, i8 158, i8 177, i8 119, i8 206, i8 202, i8 130, i8 61, i8 0, i8 143, i8 189, i8 246, i8 81, i8 12, i8 120, i8 175, i8 201, i8 28, i8 182, i8 148, i8 42, i8 161]
@avx2_pslli_d_1000_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_pslli_d_1000_name = private constant [18 x i8] c"avx2_pslli_d_1000\00"
@sse2_psll_q_0_a = private constant [16 x i8] [i8 150, i8 225, i8 201, i8 42, i8 230, i8 166, i8 138, i8 185, i8 86, i8 236, i8 182, i8 27, i8 79, i8 151, i8 22, i8 178]
@sse2_psll_q_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 62, i8 172, i8 138, i8 247, i8 159, i8 45, i8 131, i8 113]
@sse2_psll_q_0_r = private constant [16 x i8] [i8 176, i8 12, i8 79, i8 86, i8 49, i8 55, i8 85, i8 204, i8 176, i8 98, i8 183, i8 221, i8 120, i8 186, i8 180, i8 144]
@sse2_psll_q_0_name = private constant [14 x i8] c"sse2_psll_q_0\00"
@sse2_psll_q_1_a = private constant [16 x i8] [i8 32, i8 197, i8 203, i8 141, i8 179, i8 252, i8 240, i8 85, i8 90, i8 178, i8 27, i8 175, i8 223, i8 134, i8 192, i8 113]
@sse2_psll_q_1_b = private constant [16 x i8] [i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 47, i8 192, i8 210, i8 200, i8 77, i8 72, i8 187, i8 80]
@sse2_psll_q_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_q_1_name = private constant [14 x i8] c"sse2_psll_q_1\00"
@sse2_psll_q_2_a = private constant [16 x i8] [i8 128, i8 168, i8 125, i8 151, i8 160, i8 87, i8 6, i8 146, i8 97, i8 45, i8 65, i8 163, i8 239, i8 224, i8 187, i8 50]
@sse2_psll_q_2_b = private constant [16 x i8] [i8 69, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 234, i8 106, i8 126, i8 163, i8 246, i8 254, i8 250, i8 130]
@sse2_psll_q_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_q_2_name = private constant [14 x i8] c"sse2_psll_q_2\00"
@sse2_psll_q_avx_0_a = private constant [16 x i8] [i8 65, i8 56, i8 156, i8 95, i8 4, i8 48, i8 207, i8 45, i8 195, i8 72, i8 34, i8 46, i8 3, i8 165, i8 169, i8 181]
@sse2_psll_q_avx_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 180, i8 133, i8 233, i8 239, i8 63, i8 55, i8 105, i8 185]
@sse2_psll_q_avx_0_r = private constant [16 x i8] [i8 8, i8 194, i8 225, i8 252, i8 34, i8 128, i8 121, i8 110, i8 24, i8 70, i8 18, i8 113, i8 25, i8 40, i8 77, i8 173]
@sse2_psll_q_avx_0_name = private constant [18 x i8] c"sse2_psll_q_avx_0\00"
@sse2_psll_q_avx_1_a = private constant [16 x i8] [i8 112, i8 176, i8 167, i8 152, i8 14, i8 37, i8 9, i8 33, i8 106, i8 46, i8 186, i8 80, i8 206, i8 124, i8 122, i8 32]
@sse2_psll_q_avx_1_b = private constant [16 x i8] [i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 221, i8 82, i8 29, i8 156, i8 181, i8 234, i8 243, i8 133]
@sse2_psll_q_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_q_avx_1_name = private constant [18 x i8] c"sse2_psll_q_avx_1\00"
@sse2_psll_q_avx_2_a = private constant [16 x i8] [i8 183, i8 182, i8 88, i8 166, i8 136, i8 26, i8 245, i8 79, i8 19, i8 147, i8 22, i8 111, i8 153, i8 239, i8 205, i8 104]
@sse2_psll_q_avx_2_b = private constant [16 x i8] [i8 69, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 249, i8 46, i8 150, i8 132, i8 243, i8 10, i8 46, i8 156]
@sse2_psll_q_avx_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psll_q_avx_2_name = private constant [18 x i8] c"sse2_psll_q_avx_2\00"
@sse2_pslli_q_0_a = private constant [16 x i8] [i8 220, i8 64, i8 86, i8 110, i8 191, i8 79, i8 108, i8 153, i8 154, i8 157, i8 73, i8 85, i8 207, i8 162, i8 7, i8 157]
@sse2_pslli_q_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_pslli_q_0_r = private constant [16 x i8] [i8 224, i8 6, i8 178, i8 114, i8 251, i8 125, i8 98, i8 203, i8 208, i8 236, i8 76, i8 170, i8 122, i8 22, i8 61, i8 232]
@sse2_pslli_q_0_name = private constant [15 x i8] c"sse2_pslli_q_0\00"
@sse2_pslli_q_1_a = private constant [16 x i8] [i8 182, i8 91, i8 181, i8 129, i8 169, i8 61, i8 35, i8 19, i8 220, i8 240, i8 247, i8 151, i8 125, i8 158, i8 0, i8 87]
@sse2_pslli_q_1_b = private constant [4 x i8] [i8 69, i8 0, i8 0, i8 0]
@sse2_pslli_q_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_pslli_q_1_name = private constant [15 x i8] c"sse2_pslli_q_1\00"
@sse2_pslli_q_avx_0_a = private constant [16 x i8] [i8 237, i8 107, i8 189, i8 156, i8 220, i8 64, i8 28, i8 31, i8 52, i8 201, i8 57, i8 92, i8 202, i8 156, i8 37, i8 72]
@sse2_pslli_q_avx_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_pslli_q_avx_0_r = private constant [16 x i8] [i8 104, i8 95, i8 235, i8 229, i8 228, i8 6, i8 226, i8 248, i8 160, i8 73, i8 206, i8 225, i8 82, i8 230, i8 44, i8 65]
@sse2_pslli_q_avx_0_name = private constant [19 x i8] c"sse2_pslli_q_avx_0\00"
@sse2_pslli_q_avx_1_a = private constant [16 x i8] [i8 129, i8 180, i8 166, i8 58, i8 170, i8 177, i8 96, i8 232, i8 112, i8 7, i8 115, i8 241, i8 47, i8 138, i8 194, i8 246]
@sse2_pslli_q_avx_1_b = private constant [4 x i8] [i8 69, i8 0, i8 0, i8 0]
@sse2_pslli_q_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_pslli_q_avx_1_name = private constant [19 x i8] c"sse2_pslli_q_avx_1\00"
@sse2_pslli_q_3_a = private constant [16 x i8] [i8 191, i8 193, i8 55, i8 139, i8 14, i8 108, i8 199, i8 221, i8 252, i8 203, i8 253, i8 205, i8 53, i8 163, i8 251, i8 153]
@sse2_pslli_q_3_r = private constant [16 x i8] [i8 248, i8 13, i8 190, i8 89, i8 116, i8 96, i8 59, i8 238, i8 224, i8 95, i8 238, i8 111, i8 174, i8 25, i8 221, i8 207]
@sse2_pslli_q_3_name = private constant [15 x i8] c"sse2_pslli_q_3\00"
@sse2_pslli_q_1000_a = private constant [16 x i8] [i8 3, i8 248, i8 222, i8 65, i8 71, i8 78, i8 4, i8 45, i8 18, i8 105, i8 107, i8 50, i8 25, i8 59, i8 209, i8 121]
@sse2_pslli_q_1000_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_pslli_q_1000_name = private constant [18 x i8] c"sse2_pslli_q_1000\00"
@avx2_psll_q_0_a = private constant [32 x i8] [i8 204, i8 82, i8 68, i8 3, i8 79, i8 178, i8 202, i8 23, i8 39, i8 198, i8 6, i8 76, i8 228, i8 251, i8 11, i8 28, i8 141, i8 146, i8 63, i8 138, i8 153, i8 114, i8 140, i8 248, i8 157, i8 87, i8 124, i8 13, i8 27, i8 68, i8 79, i8 148]
@avx2_psll_q_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 96, i8 51, i8 216, i8 74, i8 99, i8 158, i8 234, i8 234]
@avx2_psll_q_0_r = private constant [32 x i8] [i8 96, i8 150, i8 34, i8 26, i8 120, i8 146, i8 85, i8 190, i8 56, i8 49, i8 54, i8 96, i8 34, i8 223, i8 95, i8 224, i8 104, i8 148, i8 252, i8 81, i8 204, i8 148, i8 99, i8 196, i8 232, i8 188, i8 226, i8 107, i8 216, i8 32, i8 122, i8 162]
@avx2_psll_q_0_name = private constant [14 x i8] c"avx2_psll_q_0\00"
@avx2_psll_q_1_a = private constant [32 x i8] [i8 100, i8 175, i8 237, i8 249, i8 173, i8 45, i8 157, i8 7, i8 57, i8 147, i8 241, i8 4, i8 110, i8 34, i8 166, i8 90, i8 38, i8 248, i8 163, i8 131, i8 21, i8 241, i8 72, i8 74, i8 66, i8 128, i8 243, i8 133, i8 50, i8 139, i8 217, i8 91]
@avx2_psll_q_1_b = private constant [16 x i8] [i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 20, i8 98, i8 79, i8 113, i8 116, i8 159, i8 67, i8 119]
@avx2_psll_q_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psll_q_1_name = private constant [14 x i8] c"avx2_psll_q_1\00"
@avx2_psll_q_2_a = private constant [32 x i8] [i8 172, i8 42, i8 135, i8 207, i8 219, i8 138, i8 193, i8 78, i8 224, i8 125, i8 210, i8 238, i8 175, i8 107, i8 166, i8 196, i8 94, i8 66, i8 188, i8 90, i8 164, i8 138, i8 251, i8 232, i8 24, i8 27, i8 35, i8 54, i8 238, i8 242, i8 146, i8 11]
@avx2_psll_q_2_b = private constant [16 x i8] [i8 69, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 225, i8 130, i8 229, i8 141, i8 236, i8 252, i8 43, i8 179]
@avx2_psll_q_2_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psll_q_2_name = private constant [14 x i8] c"avx2_psll_q_2\00"
@avx2_pslli_q_0_a = private constant [32 x i8] [i8 246, i8 92, i8 42, i8 55, i8 176, i8 8, i8 137, i8 251, i8 158, i8 176, i8 72, i8 162, i8 63, i8 153, i8 4, i8 91, i8 179, i8 91, i8 227, i8 236, i8 231, i8 24, i8 233, i8 59, i8 54, i8 45, i8 16, i8 73, i8 39, i8 75, i8 227, i8 26]
@avx2_pslli_q_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@avx2_pslli_q_0_r = private constant [32 x i8] [i8 176, i8 231, i8 82, i8 185, i8 129, i8 69, i8 72, i8 220, i8 240, i8 132, i8 69, i8 18, i8 253, i8 201, i8 36, i8 216, i8 152, i8 221, i8 26, i8 103, i8 63, i8 199, i8 72, i8 223, i8 176, i8 105, i8 129, i8 72, i8 58, i8 89, i8 26, i8 215]
@avx2_pslli_q_0_name = private constant [15 x i8] c"avx2_pslli_q_0\00"
@avx2_pslli_q_1_a = private constant [32 x i8] [i8 47, i8 154, i8 242, i8 101, i8 250, i8 68, i8 85, i8 243, i8 70, i8 199, i8 123, i8 151, i8 190, i8 220, i8 205, i8 13, i8 107, i8 59, i8 174, i8 56, i8 232, i8 154, i8 226, i8 191, i8 78, i8 194, i8 17, i8 66, i8 9, i8 231, i8 26, i8 187]
@avx2_pslli_q_1_b = private constant [4 x i8] [i8 69, i8 0, i8 0, i8 0]
@avx2_pslli_q_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_pslli_q_1_name = private constant [15 x i8] c"avx2_pslli_q_1\00"
@avx2_pslli_q_3_a = private constant [32 x i8] [i8 16, i8 125, i8 110, i8 59, i8 187, i8 63, i8 253, i8 53, i8 160, i8 82, i8 173, i8 149, i8 53, i8 255, i8 178, i8 183, i8 16, i8 184, i8 177, i8 24, i8 51, i8 89, i8 97, i8 193, i8 115, i8 185, i8 94, i8 99, i8 113, i8 24, i8 69, i8 193]
@avx2_pslli_q_3_r = private constant [32 x i8] [i8 128, i8 232, i8 115, i8 219, i8 217, i8 253, i8 233, i8 175, i8 0, i8 149, i8 106, i8 173, i8 172, i8 249, i8 151, i8 189, i8 128, i8 192, i8 141, i8 197, i8 152, i8 201, i8 10, i8 11, i8 152, i8 203, i8 245, i8 26, i8 139, i8 195, i8 40, i8 10]
@avx2_pslli_q_3_name = private constant [15 x i8] c"avx2_pslli_q_3\00"
@avx2_pslli_q_1000_a = private constant [32 x i8] [i8 194, i8 85, i8 56, i8 208, i8 159, i8 64, i8 228, i8 105, i8 66, i8 189, i8 195, i8 95, i8 184, i8 137, i8 226, i8 201, i8 245, i8 194, i8 123, i8 39, i8 181, i8 44, i8 13, i8 217, i8 46, i8 60, i8 255, i8 143, i8 191, i8 35, i8 103, i8 140]
@avx2_pslli_q_1000_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_pslli_q_1000_name = private constant [18 x i8] c"avx2_pslli_q_1000\00"
@sse2_psrl_w_0_a = private constant [16 x i8] [i8 131, i8 53, i8 129, i8 5, i8 26, i8 68, i8 239, i8 158, i8 40, i8 158, i8 5, i8 207, i8 150, i8 15, i8 98, i8 16]
@sse2_psrl_w_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 85, i8 251, i8 49, i8 206, i8 8, i8 86, i8 153, i8 129]
@sse2_psrl_w_0_r = private constant [16 x i8] [i8 176, i8 6, i8 176, i8 0, i8 131, i8 8, i8 221, i8 19, i8 197, i8 19, i8 224, i8 25, i8 242, i8 1, i8 12, i8 2]
@sse2_psrl_w_0_name = private constant [14 x i8] c"sse2_psrl_w_0\00"
@sse2_psrl_w_1_a = private constant [16 x i8] [i8 230, i8 66, i8 141, i8 17, i8 27, i8 40, i8 134, i8 59, i8 233, i8 229, i8 247, i8 247, i8 180, i8 157, i8 125, i8 92]
@sse2_psrl_w_1_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 53, i8 107, i8 171, i8 4, i8 247, i8 42, i8 206, i8 176]
@sse2_psrl_w_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 1, i8 0, i8 1, i8 0, i8 0, i8 0]
@sse2_psrl_w_1_name = private constant [14 x i8] c"sse2_psrl_w_1\00"
@sse2_psrl_w_2_a = private constant [16 x i8] [i8 102, i8 144, i8 81, i8 126, i8 119, i8 223, i8 78, i8 13, i8 220, i8 96, i8 72, i8 46, i8 98, i8 77, i8 48, i8 73]
@sse2_psrl_w_2_b = private constant [16 x i8] [i8 21, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 50, i8 38, i8 42, i8 235, i8 93, i8 68, i8 136, i8 254]
@sse2_psrl_w_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrl_w_2_name = private constant [14 x i8] c"sse2_psrl_w_2\00"
@sse2_psrl_w_avx_0_a = private constant [16 x i8] [i8 152, i8 66, i8 109, i8 90, i8 99, i8 92, i8 11, i8 10, i8 248, i8 205, i8 46, i8 143, i8 69, i8 164, i8 3, i8 136]
@sse2_psrl_w_avx_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 59, i8 140, i8 240, i8 108, i8 171, i8 181, i8 226, i8 182]
@sse2_psrl_w_avx_0_r = private constant [16 x i8] [i8 83, i8 8, i8 77, i8 11, i8 140, i8 11, i8 65, i8 1, i8 191, i8 25, i8 229, i8 17, i8 136, i8 20, i8 0, i8 17]
@sse2_psrl_w_avx_0_name = private constant [18 x i8] c"sse2_psrl_w_avx_0\00"
@sse2_psrl_w_avx_1_a = private constant [16 x i8] [i8 11, i8 188, i8 144, i8 66, i8 224, i8 105, i8 63, i8 118, i8 136, i8 168, i8 181, i8 202, i8 246, i8 98, i8 71, i8 85]
@sse2_psrl_w_avx_1_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 187, i8 40, i8 203, i8 178, i8 42, i8 239, i8 231, i8 213]
@sse2_psrl_w_avx_1_r = private constant [16 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrl_w_avx_1_name = private constant [18 x i8] c"sse2_psrl_w_avx_1\00"
@sse2_psrl_w_avx_2_a = private constant [16 x i8] [i8 174, i8 157, i8 175, i8 243, i8 41, i8 87, i8 109, i8 73, i8 191, i8 180, i8 91, i8 72, i8 104, i8 101, i8 116, i8 104]
@sse2_psrl_w_avx_2_b = private constant [16 x i8] [i8 21, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 211, i8 240, i8 231, i8 78, i8 88, i8 132, i8 129, i8 125]
@sse2_psrl_w_avx_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrl_w_avx_2_name = private constant [18 x i8] c"sse2_psrl_w_avx_2\00"
@sse2_psrli_w_0_a = private constant [16 x i8] [i8 55, i8 166, i8 236, i8 207, i8 46, i8 36, i8 150, i8 134, i8 169, i8 253, i8 180, i8 248, i8 119, i8 137, i8 32, i8 252]
@sse2_psrli_w_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_psrli_w_0_r = private constant [16 x i8] [i8 198, i8 20, i8 253, i8 25, i8 133, i8 4, i8 210, i8 16, i8 181, i8 31, i8 22, i8 31, i8 46, i8 17, i8 132, i8 31]
@sse2_psrli_w_0_name = private constant [15 x i8] c"sse2_psrli_w_0\00"
@sse2_psrli_w_1_a = private constant [16 x i8] [i8 143, i8 134, i8 222, i8 50, i8 77, i8 72, i8 59, i8 229, i8 208, i8 24, i8 241, i8 192, i8 251, i8 168, i8 39, i8 217]
@sse2_psrli_w_1_b = private constant [4 x i8] [i8 21, i8 0, i8 0, i8 0]
@sse2_psrli_w_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrli_w_1_name = private constant [15 x i8] c"sse2_psrli_w_1\00"
@sse2_psrli_w_avx_0_a = private constant [16 x i8] [i8 14, i8 214, i8 94, i8 199, i8 217, i8 188, i8 29, i8 80, i8 130, i8 56, i8 41, i8 209, i8 118, i8 77, i8 54, i8 6]
@sse2_psrli_w_avx_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_psrli_w_avx_0_r = private constant [16 x i8] [i8 193, i8 26, i8 235, i8 24, i8 155, i8 23, i8 3, i8 10, i8 16, i8 7, i8 37, i8 26, i8 174, i8 9, i8 198, i8 0]
@sse2_psrli_w_avx_0_name = private constant [19 x i8] c"sse2_psrli_w_avx_0\00"
@sse2_psrli_w_avx_1_a = private constant [16 x i8] [i8 118, i8 130, i8 131, i8 77, i8 241, i8 75, i8 142, i8 133, i8 150, i8 86, i8 208, i8 21, i8 238, i8 150, i8 42, i8 153]
@sse2_psrli_w_avx_1_b = private constant [4 x i8] [i8 21, i8 0, i8 0, i8 0]
@sse2_psrli_w_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrli_w_avx_1_name = private constant [19 x i8] c"sse2_psrli_w_avx_1\00"
@sse2_psrli_w_3_a = private constant [16 x i8] [i8 89, i8 74, i8 220, i8 182, i8 116, i8 174, i8 49, i8 126, i8 52, i8 101, i8 149, i8 136, i8 7, i8 119, i8 158, i8 203]
@sse2_psrli_w_3_r = private constant [16 x i8] [i8 75, i8 9, i8 219, i8 22, i8 206, i8 21, i8 198, i8 15, i8 166, i8 12, i8 18, i8 17, i8 224, i8 14, i8 115, i8 25]
@sse2_psrli_w_3_name = private constant [15 x i8] c"sse2_psrli_w_3\00"
@sse2_psrli_w_1000_a = private constant [16 x i8] [i8 238, i8 129, i8 238, i8 160, i8 57, i8 165, i8 47, i8 100, i8 252, i8 133, i8 79, i8 127, i8 95, i8 186, i8 179, i8 48]
@sse2_psrli_w_1000_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrli_w_1000_name = private constant [18 x i8] c"sse2_psrli_w_1000\00"
@avx2_psrl_w_0_a = private constant [32 x i8] [i8 178, i8 245, i8 57, i8 40, i8 192, i8 107, i8 139, i8 191, i8 212, i8 233, i8 106, i8 27, i8 162, i8 255, i8 50, i8 177, i8 114, i8 184, i8 219, i8 128, i8 83, i8 29, i8 127, i8 250, i8 95, i8 194, i8 35, i8 15, i8 74, i8 201, i8 227, i8 194]
@avx2_psrl_w_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 160, i8 231, i8 59, i8 238, i8 131, i8 203, i8 103, i8 213]
@avx2_psrl_w_0_r = private constant [32 x i8] [i8 182, i8 30, i8 7, i8 5, i8 120, i8 13, i8 241, i8 23, i8 58, i8 29, i8 109, i8 3, i8 244, i8 31, i8 38, i8 22, i8 14, i8 23, i8 27, i8 16, i8 170, i8 3, i8 79, i8 31, i8 75, i8 24, i8 228, i8 1, i8 41, i8 25, i8 92, i8 24]
@avx2_psrl_w_0_name = private constant [14 x i8] c"avx2_psrl_w_0\00"
@avx2_psrl_w_1_a = private constant [32 x i8] [i8 239, i8 176, i8 146, i8 183, i8 167, i8 48, i8 245, i8 61, i8 25, i8 222, i8 235, i8 46, i8 131, i8 103, i8 35, i8 167, i8 45, i8 7, i8 121, i8 29, i8 0, i8 144, i8 97, i8 144, i8 73, i8 63, i8 111, i8 219, i8 155, i8 159, i8 19, i8 161]
@avx2_psrl_w_1_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 19, i8 151, i8 38, i8 121, i8 229, i8 159, i8 185, i8 41]
@avx2_psrl_w_1_r = private constant [32 x i8] [i8 1, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 0, i8 1, i8 0, i8 1, i8 0]
@avx2_psrl_w_1_name = private constant [14 x i8] c"avx2_psrl_w_1\00"
@avx2_psrl_w_2_a = private constant [32 x i8] [i8 43, i8 160, i8 212, i8 145, i8 220, i8 141, i8 207, i8 157, i8 117, i8 143, i8 80, i8 55, i8 204, i8 218, i8 86, i8 224, i8 155, i8 199, i8 39, i8 11, i8 198, i8 232, i8 31, i8 120, i8 208, i8 214, i8 240, i8 206, i8 56, i8 59, i8 132, i8 235]
@avx2_psrl_w_2_b = private constant [16 x i8] [i8 21, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 138, i8 13, i8 46, i8 155, i8 243, i8 21, i8 98, i8 241]
@avx2_psrl_w_2_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrl_w_2_name = private constant [14 x i8] c"avx2_psrl_w_2\00"
@avx2_psrli_w_0_a = private constant [32 x i8] [i8 73, i8 98, i8 41, i8 18, i8 182, i8 72, i8 102, i8 186, i8 144, i8 51, i8 254, i8 85, i8 207, i8 153, i8 48, i8 14, i8 77, i8 163, i8 156, i8 238, i8 91, i8 239, i8 168, i8 103, i8 162, i8 66, i8 86, i8 114, i8 39, i8 176, i8 88, i8 146]
@avx2_psrli_w_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@avx2_psrli_w_0_r = private constant [32 x i8] [i8 73, i8 12, i8 69, i8 2, i8 22, i8 9, i8 76, i8 23, i8 114, i8 6, i8 191, i8 10, i8 57, i8 19, i8 198, i8 1, i8 105, i8 20, i8 211, i8 29, i8 235, i8 29, i8 245, i8 12, i8 84, i8 8, i8 74, i8 14, i8 4, i8 22, i8 75, i8 18]
@avx2_psrli_w_0_name = private constant [15 x i8] c"avx2_psrli_w_0\00"
@avx2_psrli_w_1_a = private constant [32 x i8] [i8 233, i8 124, i8 232, i8 202, i8 80, i8 144, i8 102, i8 246, i8 196, i8 18, i8 55, i8 227, i8 102, i8 66, i8 188, i8 39, i8 109, i8 226, i8 168, i8 86, i8 104, i8 23, i8 19, i8 198, i8 237, i8 144, i8 243, i8 92, i8 28, i8 224, i8 169, i8 209]
@avx2_psrli_w_1_b = private constant [4 x i8] [i8 21, i8 0, i8 0, i8 0]
@avx2_psrli_w_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrli_w_1_name = private constant [15 x i8] c"avx2_psrli_w_1\00"
@avx2_psrli_w_3_a = private constant [32 x i8] [i8 180, i8 9, i8 249, i8 11, i8 66, i8 244, i8 17, i8 151, i8 209, i8 166, i8 63, i8 125, i8 163, i8 97, i8 52, i8 233, i8 88, i8 131, i8 22, i8 179, i8 182, i8 179, i8 193, i8 97, i8 226, i8 181, i8 141, i8 229, i8 88, i8 191, i8 174, i8 64]
@avx2_psrli_w_3_r = private constant [32 x i8] [i8 54, i8 1, i8 127, i8 1, i8 136, i8 30, i8 226, i8 18, i8 218, i8 20, i8 167, i8 15, i8 52, i8 12, i8 38, i8 29, i8 107, i8 16, i8 98, i8 22, i8 118, i8 22, i8 56, i8 12, i8 188, i8 22, i8 177, i8 28, i8 235, i8 23, i8 21, i8 8]
@avx2_psrli_w_3_name = private constant [15 x i8] c"avx2_psrli_w_3\00"
@avx2_psrli_w_1000_a = private constant [32 x i8] [i8 239, i8 111, i8 57, i8 20, i8 56, i8 164, i8 29, i8 169, i8 228, i8 133, i8 101, i8 203, i8 122, i8 131, i8 55, i8 227, i8 220, i8 89, i8 9, i8 145, i8 236, i8 216, i8 241, i8 171, i8 43, i8 154, i8 66, i8 160, i8 188, i8 144, i8 22, i8 73]
@avx2_psrli_w_1000_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrli_w_1000_name = private constant [18 x i8] c"avx2_psrli_w_1000\00"
@sse2_psrl_d_0_a = private constant [16 x i8] [i8 87, i8 161, i8 107, i8 74, i8 197, i8 40, i8 244, i8 122, i8 2, i8 203, i8 94, i8 67, i8 216, i8 132, i8 63, i8 150]
@sse2_psrl_d_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 213, i8 245, i8 142, i8 158, i8 41, i8 50, i8 130, i8 137]
@sse2_psrl_d_0_r = private constant [16 x i8] [i8 42, i8 116, i8 77, i8 9, i8 24, i8 133, i8 94, i8 15, i8 96, i8 217, i8 107, i8 8, i8 155, i8 240, i8 199, i8 18]
@sse2_psrl_d_0_name = private constant [14 x i8] c"sse2_psrl_d_0\00"
@sse2_psrl_d_1_a = private constant [16 x i8] [i8 35, i8 145, i8 186, i8 221, i8 136, i8 0, i8 91, i8 107, i8 43, i8 219, i8 132, i8 208, i8 175, i8 35, i8 129, i8 150]
@sse2_psrl_d_1_b = private constant [16 x i8] [i8 31, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 39, i8 193, i8 112, i8 220, i8 204, i8 128, i8 79, i8 218]
@sse2_psrl_d_1_r = private constant [16 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0]
@sse2_psrl_d_1_name = private constant [14 x i8] c"sse2_psrl_d_1\00"
@sse2_psrl_d_2_a = private constant [16 x i8] [i8 194, i8 92, i8 154, i8 107, i8 21, i8 84, i8 77, i8 244, i8 30, i8 217, i8 43, i8 185, i8 147, i8 43, i8 194, i8 229]
@sse2_psrl_d_2_b = private constant [16 x i8] [i8 37, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 91, i8 89, i8 111, i8 2, i8 96, i8 183, i8 27, i8 123]
@sse2_psrl_d_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrl_d_2_name = private constant [14 x i8] c"sse2_psrl_d_2\00"
@sse2_psrl_d_avx_0_a = private constant [16 x i8] [i8 233, i8 188, i8 110, i8 218, i8 123, i8 213, i8 145, i8 10, i8 194, i8 93, i8 121, i8 184, i8 136, i8 215, i8 152, i8 4]
@sse2_psrl_d_avx_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 225, i8 238, i8 109, i8 168, i8 140, i8 172, i8 254, i8 145]
@sse2_psrl_d_avx_0_r = private constant [16 x i8] [i8 157, i8 215, i8 77, i8 27, i8 175, i8 58, i8 82, i8 1, i8 184, i8 43, i8 15, i8 23, i8 241, i8 26, i8 147, i8 0]
@sse2_psrl_d_avx_0_name = private constant [18 x i8] c"sse2_psrl_d_avx_0\00"
@sse2_psrl_d_avx_1_a = private constant [16 x i8] [i8 87, i8 158, i8 105, i8 150, i8 205, i8 252, i8 204, i8 102, i8 119, i8 138, i8 209, i8 13, i8 133, i8 86, i8 164, i8 138]
@sse2_psrl_d_avx_1_b = private constant [16 x i8] [i8 31, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 166, i8 127, i8 24, i8 120, i8 128, i8 137, i8 237, i8 200]
@sse2_psrl_d_avx_1_r = private constant [16 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0]
@sse2_psrl_d_avx_1_name = private constant [18 x i8] c"sse2_psrl_d_avx_1\00"
@sse2_psrl_d_avx_2_a = private constant [16 x i8] [i8 164, i8 63, i8 106, i8 155, i8 65, i8 215, i8 118, i8 110, i8 152, i8 247, i8 109, i8 84, i8 182, i8 192, i8 230, i8 129]
@sse2_psrl_d_avx_2_b = private constant [16 x i8] [i8 37, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 118, i8 110, i8 165, i8 2, i8 32, i8 102, i8 117, i8 239]
@sse2_psrl_d_avx_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrl_d_avx_2_name = private constant [18 x i8] c"sse2_psrl_d_avx_2\00"
@sse2_psrli_d_0_a = private constant [16 x i8] [i8 34, i8 113, i8 166, i8 250, i8 81, i8 216, i8 4, i8 193, i8 149, i8 78, i8 253, i8 21, i8 231, i8 216, i8 63, i8 121]
@sse2_psrli_d_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_psrli_d_0_r = private constant [16 x i8] [i8 36, i8 206, i8 84, i8 31, i8 10, i8 155, i8 32, i8 24, i8 210, i8 169, i8 191, i8 2, i8 28, i8 251, i8 39, i8 15]
@sse2_psrli_d_0_name = private constant [15 x i8] c"sse2_psrli_d_0\00"
@sse2_psrli_d_1_a = private constant [16 x i8] [i8 112, i8 244, i8 215, i8 253, i8 255, i8 61, i8 39, i8 119, i8 86, i8 0, i8 109, i8 152, i8 104, i8 125, i8 196, i8 15]
@sse2_psrli_d_1_b = private constant [4 x i8] [i8 37, i8 0, i8 0, i8 0]
@sse2_psrli_d_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrli_d_1_name = private constant [15 x i8] c"sse2_psrli_d_1\00"
@sse2_psrli_d_avx_0_a = private constant [16 x i8] [i8 30, i8 217, i8 248, i8 33, i8 4, i8 192, i8 4, i8 247, i8 19, i8 20, i8 134, i8 194, i8 168, i8 151, i8 238, i8 199]
@sse2_psrli_d_avx_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_psrli_d_avx_0_r = private constant [16 x i8] [i8 35, i8 27, i8 63, i8 4, i8 0, i8 152, i8 224, i8 30, i8 130, i8 194, i8 80, i8 24, i8 245, i8 210, i8 253, i8 24]
@sse2_psrli_d_avx_0_name = private constant [19 x i8] c"sse2_psrli_d_avx_0\00"
@sse2_psrli_d_avx_1_a = private constant [16 x i8] [i8 16, i8 51, i8 164, i8 235, i8 132, i8 240, i8 172, i8 163, i8 100, i8 10, i8 55, i8 141, i8 164, i8 106, i8 47, i8 206]
@sse2_psrli_d_avx_1_b = private constant [4 x i8] [i8 37, i8 0, i8 0, i8 0]
@sse2_psrli_d_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrli_d_avx_1_name = private constant [19 x i8] c"sse2_psrli_d_avx_1\00"
@sse2_psrli_d_3_a = private constant [16 x i8] [i8 141, i8 139, i8 63, i8 123, i8 75, i8 201, i8 117, i8 118, i8 201, i8 75, i8 90, i8 63, i8 215, i8 226, i8 127, i8 219]
@sse2_psrli_d_3_r = private constant [16 x i8] [i8 113, i8 241, i8 103, i8 15, i8 41, i8 185, i8 206, i8 14, i8 121, i8 73, i8 235, i8 7, i8 90, i8 252, i8 111, i8 27]
@sse2_psrli_d_3_name = private constant [15 x i8] c"sse2_psrli_d_3\00"
@sse2_psrli_d_1000_a = private constant [16 x i8] [i8 213, i8 204, i8 125, i8 179, i8 131, i8 190, i8 45, i8 32, i8 230, i8 196, i8 164, i8 23, i8 225, i8 211, i8 148, i8 180]
@sse2_psrli_d_1000_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrli_d_1000_name = private constant [18 x i8] c"sse2_psrli_d_1000\00"
@avx2_psrl_d_0_a = private constant [32 x i8] [i8 155, i8 193, i8 208, i8 108, i8 164, i8 136, i8 83, i8 176, i8 230, i8 40, i8 74, i8 227, i8 49, i8 162, i8 26, i8 124, i8 32, i8 47, i8 139, i8 191, i8 148, i8 159, i8 210, i8 214, i8 88, i8 69, i8 227, i8 68, i8 85, i8 202, i8 241, i8 17]
@avx2_psrl_d_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 96, i8 234, i8 161, i8 205, i8 165, i8 48, i8 59, i8 180]
@avx2_psrl_d_0_r = private constant [32 x i8] [i8 51, i8 24, i8 154, i8 13, i8 20, i8 113, i8 10, i8 22, i8 28, i8 69, i8 105, i8 28, i8 70, i8 84, i8 131, i8 15, i8 228, i8 101, i8 241, i8 23, i8 242, i8 83, i8 218, i8 26, i8 171, i8 104, i8 156, i8 8, i8 74, i8 57, i8 62, i8 2]
@avx2_psrl_d_0_name = private constant [14 x i8] c"avx2_psrl_d_0\00"
@avx2_psrl_d_1_a = private constant [32 x i8] [i8 151, i8 158, i8 110, i8 157, i8 39, i8 98, i8 176, i8 101, i8 141, i8 38, i8 210, i8 244, i8 118, i8 20, i8 165, i8 242, i8 73, i8 2, i8 22, i8 210, i8 75, i8 139, i8 127, i8 52, i8 6, i8 90, i8 65, i8 191, i8 112, i8 81, i8 56, i8 100]
@avx2_psrl_d_1_b = private constant [16 x i8] [i8 31, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 127, i8 170, i8 81, i8 203, i8 254, i8 98, i8 226, i8 210]
@avx2_psrl_d_1_r = private constant [32 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrl_d_1_name = private constant [14 x i8] c"avx2_psrl_d_1\00"
@avx2_psrl_d_2_a = private constant [32 x i8] [i8 3, i8 236, i8 190, i8 94, i8 187, i8 82, i8 116, i8 119, i8 159, i8 39, i8 158, i8 177, i8 39, i8 94, i8 46, i8 230, i8 143, i8 138, i8 139, i8 70, i8 228, i8 180, i8 165, i8 179, i8 93, i8 17, i8 60, i8 9, i8 129, i8 67, i8 234, i8 205]
@avx2_psrl_d_2_b = private constant [16 x i8] [i8 37, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 200, i8 26, i8 143, i8 188, i8 21, i8 37, i8 152, i8 236]
@avx2_psrl_d_2_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrl_d_2_name = private constant [14 x i8] c"avx2_psrl_d_2\00"
@avx2_psrli_d_0_a = private constant [32 x i8] [i8 5, i8 67, i8 73, i8 7, i8 116, i8 147, i8 79, i8 191, i8 112, i8 106, i8 159, i8 87, i8 38, i8 5, i8 78, i8 67, i8 176, i8 168, i8 147, i8 162, i8 112, i8 250, i8 237, i8 235, i8 241, i8 209, i8 204, i8 187, i8 231, i8 188, i8 71, i8 232]
@avx2_psrli_d_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@avx2_psrli_d_0_r = private constant [32 x i8] [i8 96, i8 40, i8 233, i8 0, i8 110, i8 242, i8 233, i8 23, i8 78, i8 237, i8 243, i8 10, i8 164, i8 192, i8 105, i8 8, i8 22, i8 117, i8 82, i8 20, i8 78, i8 191, i8 125, i8 29, i8 62, i8 154, i8 121, i8 23, i8 156, i8 247, i8 8, i8 29]
@avx2_psrli_d_0_name = private constant [15 x i8] c"avx2_psrli_d_0\00"
@avx2_psrli_d_1_a = private constant [32 x i8] [i8 7, i8 102, i8 138, i8 161, i8 223, i8 31, i8 158, i8 102, i8 185, i8 189, i8 122, i8 237, i8 73, i8 219, i8 243, i8 192, i8 55, i8 106, i8 213, i8 81, i8 136, i8 53, i8 207, i8 148, i8 77, i8 144, i8 67, i8 190, i8 251, i8 184, i8 211, i8 204]
@avx2_psrli_d_1_b = private constant [4 x i8] [i8 37, i8 0, i8 0, i8 0]
@avx2_psrli_d_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrli_d_1_name = private constant [15 x i8] c"avx2_psrli_d_1\00"
@avx2_psrli_d_3_a = private constant [32 x i8] [i8 13, i8 25, i8 89, i8 248, i8 23, i8 196, i8 87, i8 156, i8 142, i8 134, i8 148, i8 206, i8 6, i8 147, i8 73, i8 102, i8 114, i8 18, i8 67, i8 46, i8 154, i8 192, i8 73, i8 217, i8 218, i8 238, i8 174, i8 77, i8 159, i8 199, i8 139, i8 55]
@avx2_psrli_d_3_r = private constant [32 x i8] [i8 33, i8 35, i8 11, i8 31, i8 130, i8 248, i8 138, i8 19, i8 209, i8 144, i8 210, i8 25, i8 96, i8 50, i8 201, i8 12, i8 78, i8 98, i8 200, i8 5, i8 19, i8 56, i8 41, i8 27, i8 219, i8 221, i8 181, i8 9, i8 243, i8 120, i8 241, i8 6]
@avx2_psrli_d_3_name = private constant [15 x i8] c"avx2_psrli_d_3\00"
@avx2_psrli_d_1000_a = private constant [32 x i8] [i8 74, i8 168, i8 5, i8 181, i8 220, i8 163, i8 247, i8 205, i8 127, i8 142, i8 32, i8 42, i8 193, i8 166, i8 112, i8 253, i8 53, i8 22, i8 252, i8 115, i8 181, i8 163, i8 159, i8 224, i8 132, i8 83, i8 198, i8 134, i8 157, i8 191, i8 50, i8 20]
@avx2_psrli_d_1000_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrli_d_1000_name = private constant [18 x i8] c"avx2_psrli_d_1000\00"
@sse2_psrl_q_0_a = private constant [16 x i8] [i8 152, i8 46, i8 111, i8 57, i8 151, i8 199, i8 143, i8 194, i8 47, i8 17, i8 29, i8 88, i8 47, i8 62, i8 83, i8 140]
@sse2_psrl_q_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 251, i8 79, i8 64, i8 4, i8 220, i8 156, i8 98, i8 164]
@sse2_psrl_q_0_r = private constant [16 x i8] [i8 211, i8 229, i8 45, i8 231, i8 242, i8 248, i8 81, i8 24, i8 37, i8 162, i8 3, i8 235, i8 197, i8 103, i8 138, i8 17]
@sse2_psrl_q_0_name = private constant [14 x i8] c"sse2_psrl_q_0\00"
@sse2_psrl_q_1_a = private constant [16 x i8] [i8 26, i8 144, i8 56, i8 129, i8 233, i8 187, i8 96, i8 92, i8 19, i8 54, i8 159, i8 137, i8 175, i8 243, i8 185, i8 76]
@sse2_psrl_q_1_b = private constant [16 x i8] [i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 141, i8 165, i8 4, i8 170, i8 37, i8 53, i8 193, i8 167]
@sse2_psrl_q_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrl_q_1_name = private constant [14 x i8] c"sse2_psrl_q_1\00"
@sse2_psrl_q_2_a = private constant [16 x i8] [i8 75, i8 11, i8 33, i8 72, i8 170, i8 54, i8 106, i8 214, i8 24, i8 156, i8 216, i8 225, i8 175, i8 176, i8 13, i8 197]
@sse2_psrl_q_2_b = private constant [16 x i8] [i8 69, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 5, i8 185, i8 97, i8 241, i8 87, i8 132, i8 66, i8 33]
@sse2_psrl_q_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrl_q_2_name = private constant [14 x i8] c"sse2_psrl_q_2\00"
@sse2_psrl_q_avx_0_a = private constant [16 x i8] [i8 190, i8 95, i8 1, i8 142, i8 131, i8 76, i8 74, i8 117, i8 59, i8 28, i8 189, i8 80, i8 115, i8 48, i8 139, i8 224]
@sse2_psrl_q_avx_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 146, i8 194, i8 72, i8 68, i8 177, i8 1, i8 59, i8 177]
@sse2_psrl_q_avx_0_r = private constant [16 x i8] [i8 247, i8 43, i8 192, i8 113, i8 144, i8 73, i8 169, i8 14, i8 135, i8 163, i8 23, i8 106, i8 14, i8 102, i8 17, i8 28]
@sse2_psrl_q_avx_0_name = private constant [18 x i8] c"sse2_psrl_q_avx_0\00"
@sse2_psrl_q_avx_1_a = private constant [16 x i8] [i8 89, i8 107, i8 215, i8 77, i8 16, i8 244, i8 196, i8 90, i8 109, i8 52, i8 196, i8 19, i8 63, i8 92, i8 182, i8 58]
@sse2_psrl_q_avx_1_b = private constant [16 x i8] [i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 176, i8 185, i8 241, i8 124, i8 119, i8 14, i8 184, i8 248]
@sse2_psrl_q_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrl_q_avx_1_name = private constant [18 x i8] c"sse2_psrl_q_avx_1\00"
@sse2_psrl_q_avx_2_a = private constant [16 x i8] [i8 218, i8 42, i8 190, i8 31, i8 255, i8 214, i8 121, i8 158, i8 43, i8 187, i8 168, i8 193, i8 99, i8 249, i8 82, i8 151]
@sse2_psrl_q_avx_2_b = private constant [16 x i8] [i8 69, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 192, i8 71, i8 182, i8 187, i8 148, i8 252, i8 74, i8 19]
@sse2_psrl_q_avx_2_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrl_q_avx_2_name = private constant [18 x i8] c"sse2_psrl_q_avx_2\00"
@sse2_psrli_q_0_a = private constant [16 x i8] [i8 47, i8 3, i8 14, i8 223, i8 188, i8 136, i8 164, i8 15, i8 221, i8 179, i8 13, i8 167, i8 162, i8 46, i8 123, i8 26]
@sse2_psrli_q_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_psrli_q_0_r = private constant [16 x i8] [i8 101, i8 192, i8 225, i8 155, i8 23, i8 145, i8 244, i8 1, i8 123, i8 182, i8 225, i8 84, i8 212, i8 101, i8 79, i8 3]
@sse2_psrli_q_0_name = private constant [15 x i8] c"sse2_psrli_q_0\00"
@sse2_psrli_q_1_a = private constant [16 x i8] [i8 225, i8 61, i8 141, i8 140, i8 113, i8 13, i8 142, i8 214, i8 59, i8 249, i8 155, i8 154, i8 14, i8 74, i8 137, i8 154]
@sse2_psrli_q_1_b = private constant [4 x i8] [i8 69, i8 0, i8 0, i8 0]
@sse2_psrli_q_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrli_q_1_name = private constant [15 x i8] c"sse2_psrli_q_1\00"
@sse2_psrli_q_avx_0_a = private constant [16 x i8] [i8 150, i8 186, i8 251, i8 61, i8 106, i8 48, i8 133, i8 49, i8 179, i8 142, i8 5, i8 185, i8 101, i8 249, i8 210, i8 25]
@sse2_psrli_q_avx_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_psrli_q_avx_0_r = private constant [16 x i8] [i8 82, i8 119, i8 191, i8 71, i8 13, i8 166, i8 48, i8 6, i8 214, i8 177, i8 32, i8 183, i8 44, i8 95, i8 58, i8 3]
@sse2_psrli_q_avx_0_name = private constant [19 x i8] c"sse2_psrli_q_avx_0\00"
@sse2_psrli_q_avx_1_a = private constant [16 x i8] [i8 50, i8 60, i8 58, i8 172, i8 28, i8 36, i8 255, i8 67, i8 95, i8 247, i8 130, i8 216, i8 144, i8 0, i8 221, i8 116]
@sse2_psrli_q_avx_1_b = private constant [4 x i8] [i8 69, i8 0, i8 0, i8 0]
@sse2_psrli_q_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrli_q_avx_1_name = private constant [19 x i8] c"sse2_psrli_q_avx_1\00"
@sse2_psrli_q_3_a = private constant [16 x i8] [i8 1, i8 220, i8 227, i8 8, i8 252, i8 1, i8 36, i8 201, i8 205, i8 37, i8 241, i8 194, i8 248, i8 126, i8 148, i8 11]
@sse2_psrli_q_3_r = private constant [16 x i8] [i8 128, i8 123, i8 28, i8 129, i8 63, i8 128, i8 36, i8 25, i8 185, i8 36, i8 94, i8 24, i8 223, i8 143, i8 114, i8 1]
@sse2_psrli_q_3_name = private constant [15 x i8] c"sse2_psrli_q_3\00"
@sse2_psrli_q_1000_a = private constant [16 x i8] [i8 244, i8 76, i8 38, i8 116, i8 40, i8 98, i8 200, i8 152, i8 112, i8 84, i8 64, i8 195, i8 76, i8 71, i8 90, i8 89]
@sse2_psrli_q_1000_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psrli_q_1000_name = private constant [18 x i8] c"sse2_psrli_q_1000\00"
@avx2_psrl_q_0_a = private constant [32 x i8] [i8 223, i8 55, i8 48, i8 120, i8 175, i8 32, i8 8, i8 60, i8 181, i8 17, i8 151, i8 30, i8 50, i8 195, i8 97, i8 10, i8 212, i8 211, i8 142, i8 51, i8 105, i8 128, i8 192, i8 243, i8 134, i8 182, i8 6, i8 106, i8 67, i8 114, i8 42, i8 253]
@avx2_psrl_q_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 43, i8 5, i8 1, i8 128, i8 47, i8 191, i8 2, i8 3]
@avx2_psrl_q_0_r = private constant [32 x i8] [i8 251, i8 6, i8 6, i8 239, i8 21, i8 4, i8 129, i8 7, i8 54, i8 226, i8 210, i8 67, i8 102, i8 56, i8 76, i8 1, i8 122, i8 218, i8 113, i8 38, i8 13, i8 16, i8 120, i8 30, i8 208, i8 214, i8 64, i8 109, i8 72, i8 78, i8 165, i8 31]
@avx2_psrl_q_0_name = private constant [14 x i8] c"avx2_psrl_q_0\00"
@avx2_psrl_q_1_a = private constant [32 x i8] [i8 124, i8 42, i8 26, i8 116, i8 163, i8 95, i8 248, i8 151, i8 11, i8 145, i8 113, i8 121, i8 87, i8 229, i8 48, i8 66, i8 97, i8 0, i8 251, i8 151, i8 235, i8 65, i8 173, i8 1, i8 73, i8 10, i8 16, i8 22, i8 189, i8 102, i8 74, i8 234]
@avx2_psrl_q_1_b = private constant [16 x i8] [i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 179, i8 2, i8 1, i8 205, i8 241, i8 139, i8 47, i8 75]
@avx2_psrl_q_1_r = private constant [32 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrl_q_1_name = private constant [14 x i8] c"avx2_psrl_q_1\00"
@avx2_psrl_q_2_a = private constant [32 x i8] [i8 224, i8 141, i8 83, i8 36, i8 62, i8 15, i8 61, i8 19, i8 181, i8 199, i8 24, i8 244, i8 172, i8 159, i8 127, i8 138, i8 41, i8 235, i8 17, i8 126, i8 171, i8 250, i8 211, i8 245, i8 199, i8 184, i8 84, i8 75, i8 215, i8 177, i8 233, i8 174]
@avx2_psrl_q_2_b = private constant [16 x i8] [i8 69, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 137, i8 9, i8 175, i8 155, i8 36, i8 19, i8 137, i8 201]
@avx2_psrl_q_2_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrl_q_2_name = private constant [14 x i8] c"avx2_psrl_q_2\00"
@avx2_psrli_q_0_a = private constant [32 x i8] [i8 120, i8 242, i8 151, i8 99, i8 7, i8 147, i8 139, i8 20, i8 199, i8 110, i8 113, i8 10, i8 56, i8 18, i8 58, i8 126, i8 87, i8 173, i8 53, i8 181, i8 3, i8 222, i8 173, i8 40, i8 182, i8 31, i8 182, i8 52, i8 107, i8 19, i8 250, i8 236]
@avx2_psrli_q_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@avx2_psrli_q_0_r = private constant [32 x i8] [i8 79, i8 254, i8 114, i8 236, i8 96, i8 114, i8 145, i8 2, i8 216, i8 45, i8 78, i8 1, i8 71, i8 66, i8 199, i8 15, i8 170, i8 181, i8 166, i8 118, i8 192, i8 187, i8 21, i8 5, i8 246, i8 195, i8 150, i8 102, i8 109, i8 66, i8 159, i8 29]
@avx2_psrli_q_0_name = private constant [15 x i8] c"avx2_psrli_q_0\00"
@avx2_psrli_q_1_a = private constant [32 x i8] [i8 19, i8 205, i8 7, i8 168, i8 190, i8 115, i8 194, i8 131, i8 138, i8 176, i8 197, i8 248, i8 136, i8 60, i8 196, i8 206, i8 151, i8 108, i8 23, i8 222, i8 30, i8 206, i8 202, i8 145, i8 237, i8 243, i8 86, i8 52, i8 197, i8 15, i8 111, i8 176]
@avx2_psrli_q_1_b = private constant [4 x i8] [i8 69, i8 0, i8 0, i8 0]
@avx2_psrli_q_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrli_q_1_name = private constant [15 x i8] c"avx2_psrli_q_1\00"
@avx2_psrli_q_3_a = private constant [32 x i8] [i8 192, i8 235, i8 46, i8 238, i8 192, i8 249, i8 89, i8 121, i8 128, i8 86, i8 59, i8 28, i8 70, i8 183, i8 203, i8 163, i8 168, i8 37, i8 97, i8 33, i8 75, i8 158, i8 3, i8 193, i8 248, i8 217, i8 49, i8 123, i8 10, i8 26, i8 171, i8 155]
@avx2_psrli_q_3_r = private constant [32 x i8] [i8 120, i8 221, i8 197, i8 29, i8 56, i8 63, i8 43, i8 15, i8 208, i8 106, i8 135, i8 195, i8 232, i8 118, i8 121, i8 20, i8 181, i8 36, i8 44, i8 100, i8 201, i8 115, i8 32, i8 24, i8 63, i8 59, i8 102, i8 79, i8 65, i8 99, i8 117, i8 19]
@avx2_psrli_q_3_name = private constant [15 x i8] c"avx2_psrli_q_3\00"
@avx2_psrli_q_1000_a = private constant [32 x i8] [i8 62, i8 196, i8 64, i8 79, i8 194, i8 107, i8 167, i8 241, i8 111, i8 106, i8 107, i8 217, i8 11, i8 254, i8 252, i8 204, i8 116, i8 252, i8 65, i8 205, i8 1, i8 38, i8 255, i8 152, i8 110, i8 226, i8 245, i8 157, i8 72, i8 169, i8 18, i8 179]
@avx2_psrli_q_1000_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrli_q_1000_name = private constant [18 x i8] c"avx2_psrli_q_1000\00"
@sse2_psra_w_0_a = private constant [16 x i8] [i8 217, i8 173, i8 177, i8 173, i8 67, i8 114, i8 189, i8 118, i8 118, i8 246, i8 154, i8 39, i8 17, i8 5, i8 20, i8 102]
@sse2_psra_w_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 66, i8 184, i8 165, i8 124, i8 214, i8 75, i8 19, i8 253]
@sse2_psra_w_0_r = private constant [16 x i8] [i8 187, i8 245, i8 182, i8 245, i8 72, i8 14, i8 215, i8 14, i8 206, i8 254, i8 243, i8 4, i8 162, i8 0, i8 194, i8 12]
@sse2_psra_w_0_name = private constant [14 x i8] c"sse2_psra_w_0\00"
@sse2_psra_w_1_a = private constant [16 x i8] [i8 32, i8 166, i8 36, i8 152, i8 68, i8 251, i8 142, i8 41, i8 212, i8 164, i8 177, i8 76, i8 75, i8 194, i8 81, i8 204]
@sse2_psra_w_1_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 117, i8 66, i8 132, i8 209, i8 28, i8 251, i8 204, i8 13]
@sse2_psra_w_1_r = private constant [16 x i8] [i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255]
@sse2_psra_w_1_name = private constant [14 x i8] c"sse2_psra_w_1\00"
@sse2_psra_w_2_a = private constant [16 x i8] [i8 205, i8 233, i8 239, i8 101, i8 72, i8 25, i8 82, i8 23, i8 28, i8 1, i8 174, i8 84, i8 32, i8 21, i8 58, i8 11]
@sse2_psra_w_2_b = private constant [16 x i8] [i8 21, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 21, i8 60, i8 125, i8 227, i8 129, i8 253, i8 120, i8 68]
@sse2_psra_w_2_r = private constant [16 x i8] [i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psra_w_2_name = private constant [14 x i8] c"sse2_psra_w_2\00"
@sse2_psra_w_avx_0_a = private constant [16 x i8] [i8 103, i8 239, i8 5, i8 220, i8 55, i8 207, i8 62, i8 115, i8 118, i8 223, i8 100, i8 9, i8 88, i8 45, i8 145, i8 232]
@sse2_psra_w_avx_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 72, i8 213, i8 31, i8 109, i8 61, i8 14, i8 82, i8 105]
@sse2_psra_w_avx_0_r = private constant [16 x i8] [i8 236, i8 253, i8 128, i8 251, i8 230, i8 249, i8 103, i8 14, i8 238, i8 251, i8 44, i8 1, i8 171, i8 5, i8 18, i8 253]
@sse2_psra_w_avx_0_name = private constant [18 x i8] c"sse2_psra_w_avx_0\00"
@sse2_psra_w_avx_1_a = private constant [16 x i8] [i8 176, i8 119, i8 135, i8 134, i8 136, i8 223, i8 161, i8 194, i8 118, i8 126, i8 176, i8 102, i8 255, i8 213, i8 115, i8 228]
@sse2_psra_w_avx_1_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 195, i8 81, i8 158, i8 29, i8 9, i8 89, i8 232, i8 41]
@sse2_psra_w_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255]
@sse2_psra_w_avx_1_name = private constant [18 x i8] c"sse2_psra_w_avx_1\00"
@sse2_psra_w_avx_2_a = private constant [16 x i8] [i8 49, i8 211, i8 131, i8 38, i8 0, i8 142, i8 151, i8 218, i8 151, i8 37, i8 195, i8 193, i8 58, i8 52, i8 162, i8 197]
@sse2_psra_w_avx_2_b = private constant [16 x i8] [i8 21, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 46, i8 250, i8 124, i8 85, i8 69, i8 189, i8 161, i8 238]
@sse2_psra_w_avx_2_r = private constant [16 x i8] [i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255]
@sse2_psra_w_avx_2_name = private constant [18 x i8] c"sse2_psra_w_avx_2\00"
@sse2_psrai_w_0_a = private constant [16 x i8] [i8 200, i8 175, i8 17, i8 152, i8 93, i8 217, i8 82, i8 129, i8 224, i8 82, i8 239, i8 212, i8 212, i8 190, i8 199, i8 125]
@sse2_psrai_w_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_psrai_w_0_r = private constant [16 x i8] [i8 249, i8 245, i8 2, i8 243, i8 43, i8 251, i8 42, i8 240, i8 92, i8 10, i8 157, i8 250, i8 218, i8 247, i8 184, i8 15]
@sse2_psrai_w_0_name = private constant [15 x i8] c"sse2_psrai_w_0\00"
@sse2_psrai_w_1_a = private constant [16 x i8] [i8 167, i8 101, i8 54, i8 196, i8 43, i8 34, i8 156, i8 243, i8 43, i8 93, i8 124, i8 166, i8 47, i8 247, i8 22, i8 35]
@sse2_psrai_w_1_b = private constant [4 x i8] [i8 21, i8 0, i8 0, i8 0]
@sse2_psrai_w_1_r = private constant [16 x i8] [i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0]
@sse2_psrai_w_1_name = private constant [15 x i8] c"sse2_psrai_w_1\00"
@sse2_psrai_w_avx_0_a = private constant [16 x i8] [i8 205, i8 136, i8 49, i8 216, i8 14, i8 221, i8 168, i8 126, i8 13, i8 227, i8 160, i8 68, i8 254, i8 227, i8 137, i8 7]
@sse2_psrai_w_avx_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_psrai_w_avx_0_r = private constant [16 x i8] [i8 25, i8 241, i8 6, i8 251, i8 161, i8 251, i8 213, i8 15, i8 97, i8 252, i8 148, i8 8, i8 127, i8 252, i8 241, i8 0]
@sse2_psrai_w_avx_0_name = private constant [19 x i8] c"sse2_psrai_w_avx_0\00"
@sse2_psrai_w_avx_1_a = private constant [16 x i8] [i8 34, i8 38, i8 193, i8 251, i8 193, i8 211, i8 148, i8 48, i8 74, i8 169, i8 248, i8 70, i8 162, i8 245, i8 165, i8 84]
@sse2_psrai_w_avx_1_b = private constant [4 x i8] [i8 21, i8 0, i8 0, i8 0]
@sse2_psrai_w_avx_1_r = private constant [16 x i8] [i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0]
@sse2_psrai_w_avx_1_name = private constant [19 x i8] c"sse2_psrai_w_avx_1\00"
@sse2_psrai_w_3_a = private constant [16 x i8] [i8 193, i8 229, i8 0, i8 7, i8 175, i8 71, i8 61, i8 245, i8 185, i8 234, i8 15, i8 230, i8 180, i8 169, i8 84, i8 55]
@sse2_psrai_w_3_r = private constant [16 x i8] [i8 184, i8 252, i8 224, i8 0, i8 245, i8 8, i8 167, i8 254, i8 87, i8 253, i8 193, i8 252, i8 54, i8 245, i8 234, i8 6]
@sse2_psrai_w_3_name = private constant [15 x i8] c"sse2_psrai_w_3\00"
@sse2_psrai_w_1000_a = private constant [16 x i8] [i8 67, i8 234, i8 31, i8 139, i8 28, i8 122, i8 67, i8 205, i8 69, i8 28, i8 173, i8 215, i8 142, i8 231, i8 111, i8 41]
@sse2_psrai_w_1000_r = private constant [16 x i8] [i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0]
@sse2_psrai_w_1000_name = private constant [18 x i8] c"sse2_psrai_w_1000\00"
@avx2_psra_w_0_a = private constant [32 x i8] [i8 237, i8 224, i8 196, i8 247, i8 37, i8 19, i8 15, i8 96, i8 202, i8 17, i8 228, i8 247, i8 130, i8 149, i8 120, i8 179, i8 242, i8 200, i8 156, i8 39, i8 62, i8 151, i8 65, i8 222, i8 196, i8 247, i8 252, i8 94, i8 48, i8 195, i8 14, i8 224]
@avx2_psra_w_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 149, i8 110, i8 160, i8 15, i8 14, i8 120, i8 89, i8 123]
@avx2_psra_w_0_r = private constant [32 x i8] [i8 29, i8 252, i8 248, i8 254, i8 100, i8 2, i8 1, i8 12, i8 57, i8 2, i8 252, i8 254, i8 176, i8 242, i8 111, i8 246, i8 30, i8 249, i8 243, i8 4, i8 231, i8 242, i8 200, i8 251, i8 248, i8 254, i8 223, i8 11, i8 102, i8 248, i8 1, i8 252]
@avx2_psra_w_0_name = private constant [14 x i8] c"avx2_psra_w_0\00"
@avx2_psra_w_1_a = private constant [32 x i8] [i8 58, i8 95, i8 117, i8 196, i8 144, i8 153, i8 175, i8 226, i8 100, i8 255, i8 200, i8 224, i8 153, i8 41, i8 124, i8 249, i8 111, i8 84, i8 198, i8 6, i8 37, i8 134, i8 45, i8 122, i8 237, i8 10, i8 228, i8 175, i8 93, i8 251, i8 86, i8 19]
@avx2_psra_w_1_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 165, i8 84, i8 195, i8 137, i8 2, i8 43, i8 131]
@avx2_psra_w_1_r = private constant [32 x i8] [i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0]
@avx2_psra_w_1_name = private constant [14 x i8] c"avx2_psra_w_1\00"
@avx2_psra_w_2_a = private constant [32 x i8] [i8 75, i8 230, i8 135, i8 108, i8 6, i8 243, i8 0, i8 244, i8 60, i8 231, i8 57, i8 165, i8 90, i8 231, i8 16, i8 50, i8 153, i8 60, i8 187, i8 1, i8 78, i8 230, i8 171, i8 67, i8 99, i8 74, i8 232, i8 80, i8 64, i8 76, i8 203, i8 242]
@avx2_psra_w_2_b = private constant [16 x i8] [i8 21, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 191, i8 250, i8 177, i8 33, i8 38, i8 78, i8 110, i8 169]
@avx2_psra_w_2_r = private constant [32 x i8] [i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255]
@avx2_psra_w_2_name = private constant [14 x i8] c"avx2_psra_w_2\00"
@avx2_psrai_w_0_a = private constant [32 x i8] [i8 21, i8 175, i8 189, i8 247, i8 41, i8 228, i8 90, i8 172, i8 89, i8 125, i8 26, i8 158, i8 108, i8 6, i8 41, i8 35, i8 16, i8 248, i8 107, i8 120, i8 21, i8 77, i8 131, i8 198, i8 163, i8 245, i8 191, i8 200, i8 253, i8 46, i8 5, i8 145]
@avx2_psrai_w_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@avx2_psrai_w_0_r = private constant [32 x i8] [i8 226, i8 245, i8 247, i8 254, i8 133, i8 252, i8 139, i8 245, i8 171, i8 15, i8 195, i8 243, i8 205, i8 0, i8 101, i8 4, i8 2, i8 255, i8 13, i8 15, i8 162, i8 9, i8 208, i8 248, i8 180, i8 254, i8 23, i8 249, i8 223, i8 5, i8 32, i8 242]
@avx2_psrai_w_0_name = private constant [15 x i8] c"avx2_psrai_w_0\00"
@avx2_psrai_w_1_a = private constant [32 x i8] [i8 158, i8 237, i8 96, i8 20, i8 203, i8 252, i8 74, i8 156, i8 32, i8 6, i8 143, i8 191, i8 99, i8 5, i8 91, i8 33, i8 92, i8 217, i8 170, i8 38, i8 152, i8 221, i8 102, i8 30, i8 122, i8 242, i8 14, i8 65, i8 74, i8 162, i8 92, i8 178]
@avx2_psrai_w_1_b = private constant [4 x i8] [i8 21, i8 0, i8 0, i8 0]
@avx2_psrai_w_1_r = private constant [32 x i8] [i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255]
@avx2_psrai_w_1_name = private constant [15 x i8] c"avx2_psrai_w_1\00"
@avx2_psrai_w_3_a = private constant [32 x i8] [i8 121, i8 134, i8 144, i8 195, i8 209, i8 36, i8 204, i8 88, i8 103, i8 223, i8 236, i8 111, i8 87, i8 176, i8 144, i8 141, i8 30, i8 32, i8 219, i8 237, i8 240, i8 182, i8 170, i8 107, i8 254, i8 159, i8 97, i8 164, i8 168, i8 154, i8 145, i8 100]
@avx2_psrai_w_3_r = private constant [32 x i8] [i8 207, i8 240, i8 114, i8 248, i8 154, i8 4, i8 25, i8 11, i8 236, i8 251, i8 253, i8 13, i8 10, i8 246, i8 178, i8 241, i8 3, i8 4, i8 187, i8 253, i8 222, i8 246, i8 117, i8 13, i8 255, i8 243, i8 140, i8 244, i8 85, i8 243, i8 146, i8 12]
@avx2_psrai_w_3_name = private constant [15 x i8] c"avx2_psrai_w_3\00"
@avx2_psrai_w_1000_a = private constant [32 x i8] [i8 203, i8 21, i8 144, i8 202, i8 67, i8 27, i8 59, i8 10, i8 167, i8 128, i8 81, i8 193, i8 185, i8 192, i8 139, i8 59, i8 21, i8 65, i8 81, i8 162, i8 74, i8 203, i8 150, i8 22, i8 250, i8 210, i8 226, i8 108, i8 237, i8 238, i8 128, i8 210]
@avx2_psrai_w_1000_r = private constant [32 x i8] [i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255]
@avx2_psrai_w_1000_name = private constant [18 x i8] c"avx2_psrai_w_1000\00"
@sse2_psra_d_0_a = private constant [16 x i8] [i8 110, i8 222, i8 163, i8 235, i8 208, i8 96, i8 79, i8 32, i8 119, i8 139, i8 240, i8 252, i8 26, i8 24, i8 172, i8 201]
@sse2_psra_d_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 17, i8 47, i8 251, i8 127, i8 138, i8 158, i8 204, i8 116]
@sse2_psra_d_0_r = private constant [16 x i8] [i8 205, i8 123, i8 116, i8 253, i8 26, i8 236, i8 9, i8 4, i8 110, i8 17, i8 158, i8 255, i8 3, i8 131, i8 53, i8 249]
@sse2_psra_d_0_name = private constant [14 x i8] c"sse2_psra_d_0\00"
@sse2_psra_d_1_a = private constant [16 x i8] [i8 17, i8 76, i8 138, i8 169, i8 76, i8 176, i8 166, i8 12, i8 218, i8 86, i8 234, i8 238, i8 164, i8 197, i8 55, i8 20]
@sse2_psra_d_1_b = private constant [16 x i8] [i8 31, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 47, i8 75, i8 58, i8 148, i8 119, i8 234, i8 25, i8 69]
@sse2_psra_d_1_r = private constant [16 x i8] [i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0]
@sse2_psra_d_1_name = private constant [14 x i8] c"sse2_psra_d_1\00"
@sse2_psra_d_2_a = private constant [16 x i8] [i8 77, i8 80, i8 25, i8 158, i8 234, i8 163, i8 122, i8 142, i8 69, i8 66, i8 167, i8 18, i8 14, i8 12, i8 186, i8 66]
@sse2_psra_d_2_b = private constant [16 x i8] [i8 37, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 130, i8 233, i8 171, i8 20, i8 19, i8 87, i8 98, i8 199]
@sse2_psra_d_2_r = private constant [16 x i8] [i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@sse2_psra_d_2_name = private constant [14 x i8] c"sse2_psra_d_2\00"
@sse2_psra_d_avx_0_a = private constant [16 x i8] [i8 151, i8 121, i8 187, i8 17, i8 237, i8 79, i8 73, i8 11, i8 147, i8 119, i8 112, i8 194, i8 163, i8 174, i8 247, i8 177]
@sse2_psra_d_avx_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 162, i8 79, i8 223, i8 131, i8 82, i8 142, i8 147, i8 249]
@sse2_psra_d_avx_0_r = private constant [16 x i8] [i8 50, i8 111, i8 55, i8 2, i8 253, i8 41, i8 105, i8 1, i8 242, i8 14, i8 78, i8 248, i8 212, i8 245, i8 62, i8 246]
@sse2_psra_d_avx_0_name = private constant [18 x i8] c"sse2_psra_d_avx_0\00"
@sse2_psra_d_avx_1_a = private constant [16 x i8] [i8 169, i8 238, i8 110, i8 236, i8 80, i8 237, i8 194, i8 190, i8 125, i8 20, i8 172, i8 194, i8 103, i8 115, i8 166, i8 208]
@sse2_psra_d_avx_1_b = private constant [16 x i8] [i8 31, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 184, i8 223, i8 179, i8 65, i8 135, i8 96, i8 167, i8 186]
@sse2_psra_d_avx_1_r = private constant [16 x i8] [i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@sse2_psra_d_avx_1_name = private constant [18 x i8] c"sse2_psra_d_avx_1\00"
@sse2_psra_d_avx_2_a = private constant [16 x i8] [i8 96, i8 87, i8 39, i8 230, i8 197, i8 6, i8 76, i8 149, i8 231, i8 165, i8 63, i8 237, i8 226, i8 98, i8 45, i8 181]
@sse2_psra_d_avx_2_b = private constant [16 x i8] [i8 37, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 80, i8 162, i8 17, i8 252, i8 234, i8 87, i8 231, i8 177]
@sse2_psra_d_avx_2_r = private constant [16 x i8] [i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@sse2_psra_d_avx_2_name = private constant [18 x i8] c"sse2_psra_d_avx_2\00"
@sse2_psrai_d_0_a = private constant [16 x i8] [i8 212, i8 46, i8 18, i8 216, i8 227, i8 201, i8 167, i8 168, i8 27, i8 91, i8 232, i8 31, i8 159, i8 93, i8 186, i8 193]
@sse2_psrai_d_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_psrai_d_0_r = private constant [16 x i8] [i8 218, i8 69, i8 2, i8 251, i8 60, i8 249, i8 20, i8 245, i8 99, i8 11, i8 253, i8 3, i8 179, i8 75, i8 55, i8 248]
@sse2_psrai_d_0_name = private constant [15 x i8] c"sse2_psrai_d_0\00"
@sse2_psrai_d_1_a = private constant [16 x i8] [i8 27, i8 253, i8 173, i8 68, i8 133, i8 78, i8 75, i8 219, i8 153, i8 54, i8 222, i8 217, i8 132, i8 139, i8 214, i8 126]
@sse2_psrai_d_1_b = private constant [4 x i8] [i8 37, i8 0, i8 0, i8 0]
@sse2_psrai_d_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0]
@sse2_psrai_d_1_name = private constant [15 x i8] c"sse2_psrai_d_1\00"
@sse2_psrai_d_avx_0_a = private constant [16 x i8] [i8 162, i8 247, i8 117, i8 51, i8 41, i8 94, i8 50, i8 208, i8 51, i8 54, i8 68, i8 34, i8 162, i8 113, i8 5, i8 3]
@sse2_psrai_d_avx_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@sse2_psrai_d_avx_0_r = private constant [16 x i8] [i8 244, i8 190, i8 110, i8 6, i8 197, i8 75, i8 6, i8 250, i8 198, i8 134, i8 72, i8 4, i8 52, i8 174, i8 96, i8 0]
@sse2_psrai_d_avx_0_name = private constant [19 x i8] c"sse2_psrai_d_avx_0\00"
@sse2_psrai_d_avx_1_a = private constant [16 x i8] [i8 25, i8 168, i8 82, i8 157, i8 187, i8 178, i8 35, i8 211, i8 30, i8 136, i8 126, i8 176, i8 242, i8 3, i8 202, i8 21]
@sse2_psrai_d_avx_1_b = private constant [4 x i8] [i8 37, i8 0, i8 0, i8 0]
@sse2_psrai_d_avx_1_r = private constant [16 x i8] [i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0]
@sse2_psrai_d_avx_1_name = private constant [19 x i8] c"sse2_psrai_d_avx_1\00"
@sse2_psrai_d_3_a = private constant [16 x i8] [i8 59, i8 202, i8 28, i8 110, i8 71, i8 246, i8 91, i8 236, i8 127, i8 133, i8 217, i8 224, i8 91, i8 130, i8 175, i8 229]
@sse2_psrai_d_3_r = private constant [16 x i8] [i8 71, i8 153, i8 195, i8 13, i8 200, i8 126, i8 139, i8 253, i8 175, i8 48, i8 27, i8 252, i8 75, i8 240, i8 181, i8 252]
@sse2_psrai_d_3_name = private constant [15 x i8] c"sse2_psrai_d_3\00"
@sse2_psrai_d_1000_a = private constant [16 x i8] [i8 127, i8 86, i8 104, i8 87, i8 8, i8 58, i8 132, i8 68, i8 16, i8 5, i8 230, i8 120, i8 250, i8 181, i8 211, i8 240]
@sse2_psrai_d_1000_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255]
@sse2_psrai_d_1000_name = private constant [18 x i8] c"sse2_psrai_d_1000\00"
@avx2_psra_d_0_a = private constant [32 x i8] [i8 119, i8 118, i8 190, i8 66, i8 120, i8 39, i8 240, i8 68, i8 99, i8 107, i8 79, i8 253, i8 42, i8 144, i8 244, i8 18, i8 216, i8 247, i8 242, i8 205, i8 49, i8 69, i8 129, i8 131, i8 8, i8 104, i8 109, i8 143, i8 134, i8 199, i8 51, i8 50]
@avx2_psra_d_0_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 214, i8 82, i8 160, i8 164, i8 96, i8 58, i8 142, i8 252]
@avx2_psra_d_0_r = private constant [32 x i8] [i8 206, i8 206, i8 87, i8 8, i8 239, i8 4, i8 158, i8 8, i8 108, i8 237, i8 169, i8 255, i8 5, i8 146, i8 94, i8 2, i8 251, i8 94, i8 190, i8 249, i8 166, i8 40, i8 112, i8 240, i8 1, i8 173, i8 237, i8 241, i8 240, i8 120, i8 70, i8 6]
@avx2_psra_d_0_name = private constant [14 x i8] c"avx2_psra_d_0\00"
@avx2_psra_d_1_a = private constant [32 x i8] [i8 152, i8 244, i8 197, i8 67, i8 102, i8 148, i8 246, i8 61, i8 69, i8 60, i8 154, i8 193, i8 101, i8 137, i8 53, i8 28, i8 25, i8 126, i8 167, i8 64, i8 208, i8 214, i8 60, i8 193, i8 81, i8 122, i8 7, i8 148, i8 4, i8 156, i8 119, i8 67]
@avx2_psra_d_1_b = private constant [16 x i8] [i8 31, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 133, i8 21, i8 135, i8 215, i8 30, i8 96, i8 59, i8 120]
@avx2_psra_d_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0]
@avx2_psra_d_1_name = private constant [14 x i8] c"avx2_psra_d_1\00"
@avx2_psra_d_2_a = private constant [32 x i8] [i8 5, i8 63, i8 2, i8 33, i8 242, i8 197, i8 26, i8 62, i8 26, i8 115, i8 67, i8 237, i8 214, i8 164, i8 39, i8 133, i8 124, i8 91, i8 111, i8 61, i8 6, i8 126, i8 127, i8 64, i8 93, i8 175, i8 115, i8 226, i8 72, i8 135, i8 87, i8 249]
@avx2_psra_d_2_b = private constant [16 x i8] [i8 37, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 6, i8 250, i8 226, i8 188, i8 137, i8 202, i8 180, i8 95]
@avx2_psra_d_2_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_psra_d_2_name = private constant [14 x i8] c"avx2_psra_d_2\00"
@avx2_psrai_d_0_a = private constant [32 x i8] [i8 199, i8 122, i8 29, i8 102, i8 115, i8 10, i8 115, i8 130, i8 134, i8 85, i8 43, i8 189, i8 99, i8 166, i8 193, i8 252, i8 241, i8 98, i8 90, i8 241, i8 118, i8 96, i8 247, i8 159, i8 197, i8 194, i8 77, i8 25, i8 12, i8 37, i8 18, i8 95]
@avx2_psrai_d_0_b = private constant [4 x i8] [i8 3, i8 0, i8 0, i8 0]
@avx2_psrai_d_0_r = private constant [32 x i8] [i8 88, i8 175, i8 195, i8 12, i8 78, i8 97, i8 78, i8 240, i8 176, i8 106, i8 165, i8 247, i8 204, i8 52, i8 152, i8 255, i8 94, i8 76, i8 43, i8 254, i8 14, i8 236, i8 254, i8 243, i8 88, i8 184, i8 41, i8 3, i8 161, i8 68, i8 226, i8 11]
@avx2_psrai_d_0_name = private constant [15 x i8] c"avx2_psrai_d_0\00"
@avx2_psrai_d_1_a = private constant [32 x i8] [i8 249, i8 227, i8 165, i8 92, i8 151, i8 101, i8 153, i8 87, i8 211, i8 107, i8 251, i8 85, i8 172, i8 123, i8 109, i8 238, i8 36, i8 104, i8 86, i8 149, i8 189, i8 12, i8 27, i8 19, i8 22, i8 164, i8 132, i8 65, i8 17, i8 236, i8 90, i8 22]
@avx2_psrai_d_1_b = private constant [4 x i8] [i8 37, i8 0, i8 0, i8 0]
@avx2_psrai_d_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrai_d_1_name = private constant [15 x i8] c"avx2_psrai_d_1\00"
@avx2_psrai_d_3_a = private constant [32 x i8] [i8 4, i8 157, i8 76, i8 19, i8 61, i8 240, i8 5, i8 162, i8 118, i8 133, i8 71, i8 247, i8 166, i8 245, i8 192, i8 28, i8 216, i8 27, i8 81, i8 3, i8 235, i8 124, i8 208, i8 44, i8 169, i8 19, i8 85, i8 174, i8 8, i8 159, i8 149, i8 182]
@avx2_psrai_d_3_r = private constant [32 x i8] [i8 160, i8 147, i8 105, i8 2, i8 7, i8 190, i8 64, i8 244, i8 174, i8 240, i8 232, i8 254, i8 180, i8 30, i8 152, i8 3, i8 123, i8 35, i8 106, i8 0, i8 157, i8 15, i8 154, i8 5, i8 117, i8 162, i8 202, i8 245, i8 225, i8 179, i8 210, i8 246]
@avx2_psrai_d_3_name = private constant [15 x i8] c"avx2_psrai_d_3\00"
@avx2_psrai_d_1000_a = private constant [32 x i8] [i8 101, i8 90, i8 169, i8 40, i8 164, i8 170, i8 255, i8 194, i8 181, i8 137, i8 30, i8 151, i8 134, i8 172, i8 116, i8 108, i8 14, i8 168, i8 136, i8 95, i8 138, i8 37, i8 79, i8 142, i8 255, i8 24, i8 9, i8 52, i8 62, i8 82, i8 45, i8 28]
@avx2_psrai_d_1000_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_psrai_d_1000_name = private constant [18 x i8] c"avx2_psrai_d_1000\00"
@sse41_blendvps_0_a = private constant [16 x i8] [i8 0, i8 112, i8 134, i8 195, i8 0, i8 16, i8 200, i8 195, i8 0, i8 144, i8 225, i8 195, i8 0, i8 128, i8 46, i8 195]
@sse41_blendvps_0_b = private constant [16 x i8] [i8 0, i8 16, i8 209, i8 67, i8 0, i8 144, i8 191, i8 195, i8 0, i8 80, i8 181, i8 67, i8 0, i8 96, i8 156, i8 195]
@sse41_blendvps_0_c = private constant [16 x i8] [i8 199, i8 133, i8 110, i8 18, i8 115, i8 132, i8 240, i8 161, i8 106, i8 70, i8 102, i8 196, i8 19, i8 239, i8 97, i8 241]
@sse41_blendvps_0_r = private constant [16 x i8] [i8 0, i8 112, i8 134, i8 195, i8 0, i8 144, i8 191, i8 195, i8 0, i8 80, i8 181, i8 67, i8 0, i8 96, i8 156, i8 195]
@sse41_blendvps_0_name = private constant [17 x i8] c"sse41_blendvps_0\00"
@sse41_blendvps_avx_0_a = private constant [16 x i8] [i8 0, i8 224, i8 20, i8 67, i8 0, i8 208, i8 145, i8 67, i8 0, i8 0, i8 248, i8 193, i8 0, i8 0, i8 255, i8 194]
@sse41_blendvps_avx_0_b = private constant [16 x i8] [i8 0, i8 0, i8 73, i8 66, i8 0, i8 96, i8 233, i8 67, i8 0, i8 208, i8 195, i8 67, i8 0, i8 0, i8 29, i8 66]
@sse41_blendvps_avx_0_c = private constant [16 x i8] [i8 163, i8 12, i8 138, i8 247, i8 180, i8 75, i8 156, i8 251, i8 176, i8 233, i8 250, i8 32, i8 251, i8 184, i8 7, i8 108]
@sse41_blendvps_avx_0_r = private constant [16 x i8] [i8 0, i8 0, i8 73, i8 66, i8 0, i8 96, i8 233, i8 67, i8 0, i8 0, i8 248, i8 193, i8 0, i8 0, i8 255, i8 194]
@sse41_blendvps_avx_0_name = private constant [21 x i8] c"sse41_blendvps_avx_0\00"
@avx_blendv_ps_256_0_a = private constant [32 x i8] [i8 0, i8 80, i8 241, i8 67, i8 0, i8 176, i8 161, i8 195, i8 0, i8 240, i8 134, i8 195, i8 0, i8 128, i8 252, i8 66, i8 0, i8 96, i8 71, i8 67, i8 0, i8 192, i8 170, i8 66, i8 0, i8 208, i8 246, i8 195, i8 0, i8 128, i8 73, i8 195]
@avx_blendv_ps_256_0_b = private constant [32 x i8] [i8 0, i8 32, i8 143, i8 67, i8 0, i8 144, i8 132, i8 67, i8 0, i8 16, i8 150, i8 195, i8 0, i8 224, i8 95, i8 195, i8 0, i8 64, i8 73, i8 195, i8 0, i8 0, i8 99, i8 67, i8 0, i8 96, i8 15, i8 195, i8 0, i8 0, i8 108, i8 65]
@avx_blendv_ps_256_0_c = private constant [32 x i8] [i8 92, i8 99, i8 199, i8 63, i8 12, i8 226, i8 8, i8 135, i8 150, i8 224, i8 79, i8 227, i8 127, i8 125, i8 246, i8 192, i8 167, i8 131, i8 218, i8 96, i8 238, i8 75, i8 141, i8 168, i8 28, i8 226, i8 134, i8 3, i8 237, i8 25, i8 185, i8 139]
@avx_blendv_ps_256_0_r = private constant [32 x i8] [i8 0, i8 80, i8 241, i8 67, i8 0, i8 144, i8 132, i8 67, i8 0, i8 16, i8 150, i8 195, i8 0, i8 224, i8 95, i8 195, i8 0, i8 96, i8 71, i8 67, i8 0, i8 0, i8 99, i8 67, i8 0, i8 208, i8 246, i8 195, i8 0, i8 0, i8 108, i8 65]
@avx_blendv_ps_256_0_name = private constant [20 x i8] c"avx_blendv_ps_256_0\00"
@sse41_blendvpd_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 116, i8 121, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 244, i8 122, i8 64]
@sse41_blendvpd_0_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 232, i8 106, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 96, i8 80, i8 192]
@sse41_blendvpd_0_c = private constant [16 x i8] [i8 130, i8 135, i8 24, i8 125, i8 118, i8 51, i8 129, i8 35, i8 223, i8 75, i8 218, i8 74, i8 7, i8 69, i8 125, i8 94]
@sse41_blendvpd_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 116, i8 121, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 244, i8 122, i8 64]
@sse41_blendvpd_0_name = private constant [17 x i8] c"sse41_blendvpd_0\00"
@sse41_blendvpd_avx_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 146, i8 117, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 26, i8 113, i8 192]
@sse41_blendvpd_avx_0_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 110, i8 124, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 112, i8 68, i8 192]
@sse41_blendvpd_avx_0_c = private constant [16 x i8] [i8 210, i8 10, i8 31, i8 237, i8 228, i8 144, i8 184, i8 40, i8 31, i8 164, i8 179, i8 134, i8 69, i8 80, i8 170, i8 247]
@sse41_blendvpd_avx_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 146, i8 117, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 112, i8 68, i8 192]
@sse41_blendvpd_avx_0_name = private constant [21 x i8] c"sse41_blendvpd_avx_0\00"
@avx_blendv_pd_256_0_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 120, i8 99, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 56, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 96, i8 113, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 210, i8 120, i8 192]
@avx_blendv_pd_256_0_b = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 68, i8 101, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 16, i8 70, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 56, i8 95, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 58, i8 125, i8 64]
@avx_blendv_pd_256_0_c = private constant [32 x i8] [i8 69, i8 203, i8 117, i8 7, i8 216, i8 15, i8 102, i8 36, i8 67, i8 204, i8 75, i8 92, i8 238, i8 154, i8 216, i8 45, i8 42, i8 34, i8 155, i8 135, i8 86, i8 155, i8 83, i8 79, i8 217, i8 184, i8 58, i8 74, i8 0, i8 13, i8 20, i8 144]
@avx_blendv_pd_256_0_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 120, i8 99, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 56, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 96, i8 113, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 58, i8 125, i8 64]
@avx_blendv_pd_256_0_name = private constant [20 x i8] c"avx_blendv_pd_256_0\00"
@sse41_ptestz_0_a = private constant [16 x i8] [i8 235, i8 151, i8 250, i8 247, i8 46, i8 100, i8 95, i8 62, i8 79, i8 57, i8 75, i8 154, i8 32, i8 156, i8 135, i8 179]
@sse41_ptestz_0_b = private constant [16 x i8] [i8 144, i8 118, i8 120, i8 158, i8 206, i8 153, i8 187, i8 111, i8 2, i8 66, i8 212, i8 39, i8 63, i8 16, i8 25, i8 181]
@sse41_ptestz_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestz_0_name = private constant [15 x i8] c"sse41_ptestz_0\00"
@sse41_ptestz_1_a = private constant [16 x i8] [i8 235, i8 151, i8 250, i8 247, i8 46, i8 100, i8 95, i8 62, i8 79, i8 57, i8 75, i8 154, i8 32, i8 156, i8 135, i8 179]
@sse41_ptestz_1_b = private constant [16 x i8] [i8 20, i8 104, i8 5, i8 8, i8 209, i8 155, i8 160, i8 193, i8 176, i8 198, i8 180, i8 101, i8 223, i8 99, i8 120, i8 76]
@sse41_ptestz_1_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@sse41_ptestz_1_name = private constant [15 x i8] c"sse41_ptestz_1\00"
@sse41_ptestz_2_a = private constant [16 x i8] [i8 235, i8 151, i8 250, i8 247, i8 46, i8 100, i8 95, i8 62, i8 79, i8 57, i8 75, i8 154, i8 32, i8 156, i8 135, i8 179]
@sse41_ptestz_2_b = private constant [16 x i8] [i8 128, i8 22, i8 120, i8 150, i8 14, i8 0, i8 27, i8 46, i8 2, i8 0, i8 64, i8 2, i8 32, i8 16, i8 1, i8 177]
@sse41_ptestz_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestz_2_name = private constant [15 x i8] c"sse41_ptestz_2\00"
@sse41_ptestz_3_a = private constant [16 x i8] [i8 235, i8 151, i8 250, i8 247, i8 46, i8 100, i8 95, i8 62, i8 79, i8 57, i8 75, i8 154, i8 32, i8 156, i8 135, i8 179]
@sse41_ptestz_3_b = private constant [16 x i8] [i8 235, i8 151, i8 250, i8 247, i8 46, i8 100, i8 95, i8 62, i8 79, i8 57, i8 75, i8 154, i8 32, i8 156, i8 135, i8 179]
@sse41_ptestz_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestz_3_name = private constant [15 x i8] c"sse41_ptestz_3\00"
@sse41_ptestz_avx_0_a = private constant [16 x i8] [i8 212, i8 132, i8 209, i8 158, i8 47, i8 255, i8 174, i8 225, i8 181, i8 9, i8 150, i8 96, i8 209, i8 25, i8 16, i8 95]
@sse41_ptestz_avx_0_b = private constant [16 x i8] [i8 143, i8 232, i8 73, i8 28, i8 148, i8 48, i8 19, i8 71, i8 96, i8 22, i8 234, i8 142, i8 128, i8 110, i8 139, i8 94]
@sse41_ptestz_avx_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestz_avx_0_name = private constant [19 x i8] c"sse41_ptestz_avx_0\00"
@sse41_ptestz_avx_1_a = private constant [16 x i8] [i8 212, i8 132, i8 209, i8 158, i8 47, i8 255, i8 174, i8 225, i8 181, i8 9, i8 150, i8 96, i8 209, i8 25, i8 16, i8 95]
@sse41_ptestz_avx_1_b = private constant [16 x i8] [i8 43, i8 123, i8 46, i8 97, i8 208, i8 0, i8 81, i8 30, i8 74, i8 246, i8 105, i8 159, i8 46, i8 230, i8 239, i8 160]
@sse41_ptestz_avx_1_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@sse41_ptestz_avx_1_name = private constant [19 x i8] c"sse41_ptestz_avx_1\00"
@sse41_ptestz_avx_2_a = private constant [16 x i8] [i8 212, i8 132, i8 209, i8 158, i8 47, i8 255, i8 174, i8 225, i8 181, i8 9, i8 150, i8 96, i8 209, i8 25, i8 16, i8 95]
@sse41_ptestz_avx_2_b = private constant [16 x i8] [i8 132, i8 128, i8 65, i8 28, i8 4, i8 48, i8 2, i8 65, i8 32, i8 0, i8 130, i8 0, i8 128, i8 8, i8 0, i8 94]
@sse41_ptestz_avx_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestz_avx_2_name = private constant [19 x i8] c"sse41_ptestz_avx_2\00"
@sse41_ptestz_avx_3_a = private constant [16 x i8] [i8 212, i8 132, i8 209, i8 158, i8 47, i8 255, i8 174, i8 225, i8 181, i8 9, i8 150, i8 96, i8 209, i8 25, i8 16, i8 95]
@sse41_ptestz_avx_3_b = private constant [16 x i8] [i8 212, i8 132, i8 209, i8 158, i8 47, i8 255, i8 174, i8 225, i8 181, i8 9, i8 150, i8 96, i8 209, i8 25, i8 16, i8 95]
@sse41_ptestz_avx_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestz_avx_3_name = private constant [19 x i8] c"sse41_ptestz_avx_3\00"
@avx_ptestz_256_0_a = private constant [32 x i8] [i8 127, i8 77, i8 129, i8 80, i8 101, i8 74, i8 65, i8 82, i8 225, i8 40, i8 182, i8 0, i8 133, i8 80, i8 25, i8 23, i8 130, i8 10, i8 99, i8 135, i8 52, i8 147, i8 37, i8 166, i8 220, i8 233, i8 97, i8 113, i8 187, i8 116, i8 8, i8 108]
@avx_ptestz_256_0_b = private constant [32 x i8] [i8 129, i8 57, i8 219, i8 240, i8 90, i8 56, i8 101, i8 15, i8 208, i8 80, i8 2, i8 224, i8 160, i8 215, i8 27, i8 231, i8 92, i8 212, i8 184, i8 240, i8 248, i8 238, i8 131, i8 187, i8 137, i8 78, i8 143, i8 186, i8 51, i8 208, i8 75, i8 105]
@avx_ptestz_256_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_ptestz_256_0_name = private constant [17 x i8] c"avx_ptestz_256_0\00"
@avx_ptestz_256_1_a = private constant [32 x i8] [i8 127, i8 77, i8 129, i8 80, i8 101, i8 74, i8 65, i8 82, i8 225, i8 40, i8 182, i8 0, i8 133, i8 80, i8 25, i8 23, i8 130, i8 10, i8 99, i8 135, i8 52, i8 147, i8 37, i8 166, i8 220, i8 233, i8 97, i8 113, i8 187, i8 116, i8 8, i8 108]
@avx_ptestz_256_1_b = private constant [32 x i8] [i8 128, i8 178, i8 126, i8 175, i8 154, i8 181, i8 190, i8 173, i8 30, i8 215, i8 73, i8 255, i8 122, i8 175, i8 230, i8 232, i8 125, i8 245, i8 156, i8 120, i8 203, i8 108, i8 218, i8 89, i8 35, i8 22, i8 158, i8 142, i8 68, i8 139, i8 247, i8 147]
@avx_ptestz_256_1_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_ptestz_256_1_name = private constant [17 x i8] c"avx_ptestz_256_1\00"
@avx_ptestz_256_2_a = private constant [32 x i8] [i8 127, i8 77, i8 129, i8 80, i8 101, i8 74, i8 65, i8 82, i8 225, i8 40, i8 182, i8 0, i8 133, i8 80, i8 25, i8 23, i8 130, i8 10, i8 99, i8 135, i8 52, i8 147, i8 37, i8 166, i8 220, i8 233, i8 97, i8 113, i8 187, i8 116, i8 8, i8 108]
@avx_ptestz_256_2_b = private constant [32 x i8] [i8 1, i8 9, i8 129, i8 80, i8 64, i8 8, i8 65, i8 2, i8 192, i8 0, i8 2, i8 0, i8 128, i8 80, i8 25, i8 7, i8 0, i8 0, i8 32, i8 128, i8 48, i8 130, i8 1, i8 162, i8 136, i8 72, i8 1, i8 48, i8 51, i8 80, i8 8, i8 104]
@avx_ptestz_256_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_ptestz_256_2_name = private constant [17 x i8] c"avx_ptestz_256_2\00"
@avx_ptestz_256_3_a = private constant [32 x i8] [i8 127, i8 77, i8 129, i8 80, i8 101, i8 74, i8 65, i8 82, i8 225, i8 40, i8 182, i8 0, i8 133, i8 80, i8 25, i8 23, i8 130, i8 10, i8 99, i8 135, i8 52, i8 147, i8 37, i8 166, i8 220, i8 233, i8 97, i8 113, i8 187, i8 116, i8 8, i8 108]
@avx_ptestz_256_3_b = private constant [32 x i8] [i8 127, i8 77, i8 129, i8 80, i8 101, i8 74, i8 65, i8 82, i8 225, i8 40, i8 182, i8 0, i8 133, i8 80, i8 25, i8 23, i8 130, i8 10, i8 99, i8 135, i8 52, i8 147, i8 37, i8 166, i8 220, i8 233, i8 97, i8 113, i8 187, i8 116, i8 8, i8 108]
@avx_ptestz_256_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_ptestz_256_3_name = private constant [17 x i8] c"avx_ptestz_256_3\00"
@avx_vtestz_ps_0_a = private constant [16 x i8] [i8 181, i8 51, i8 55, i8 38, i8 3, i8 105, i8 242, i8 1, i8 151, i8 115, i8 17, i8 129, i8 204, i8 214, i8 227, i8 100]
@avx_vtestz_ps_0_b = private constant [16 x i8] [i8 67, i8 64, i8 81, i8 179, i8 150, i8 239, i8 77, i8 44, i8 244, i8 154, i8 54, i8 198, i8 116, i8 49, i8 161, i8 192]
@avx_vtestz_ps_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_ps_0_name = private constant [16 x i8] c"avx_vtestz_ps_0\00"
@avx_vtestz_ps_1_a = private constant [16 x i8] [i8 181, i8 51, i8 55, i8 38, i8 3, i8 105, i8 242, i8 1, i8 151, i8 115, i8 17, i8 129, i8 204, i8 214, i8 227, i8 100]
@avx_vtestz_ps_1_b = private constant [16 x i8] [i8 74, i8 204, i8 200, i8 217, i8 252, i8 150, i8 13, i8 254, i8 104, i8 140, i8 238, i8 126, i8 51, i8 41, i8 28, i8 155]
@avx_vtestz_ps_1_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestz_ps_1_name = private constant [16 x i8] c"avx_vtestz_ps_1\00"
@avx_vtestz_ps_2_a = private constant [16 x i8] [i8 181, i8 51, i8 55, i8 38, i8 3, i8 105, i8 242, i8 1, i8 151, i8 115, i8 17, i8 129, i8 204, i8 214, i8 227, i8 100]
@avx_vtestz_ps_2_b = private constant [16 x i8] [i8 1, i8 0, i8 17, i8 34, i8 2, i8 105, i8 64, i8 0, i8 148, i8 18, i8 16, i8 128, i8 68, i8 16, i8 161, i8 64]
@avx_vtestz_ps_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_ps_2_name = private constant [16 x i8] c"avx_vtestz_ps_2\00"
@avx_vtestz_ps_3_a = private constant [16 x i8] [i8 181, i8 51, i8 55, i8 38, i8 3, i8 105, i8 242, i8 1, i8 151, i8 115, i8 17, i8 129, i8 204, i8 214, i8 227, i8 100]
@avx_vtestz_ps_3_b = private constant [16 x i8] [i8 181, i8 51, i8 55, i8 38, i8 3, i8 105, i8 242, i8 1, i8 151, i8 115, i8 17, i8 129, i8 204, i8 214, i8 227, i8 100]
@avx_vtestz_ps_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_ps_3_name = private constant [16 x i8] c"avx_vtestz_ps_3\00"
@avx_vtestz_ps_256_0_a = private constant [32 x i8] [i8 175, i8 222, i8 157, i8 140, i8 198, i8 99, i8 57, i8 80, i8 170, i8 241, i8 253, i8 11, i8 202, i8 183, i8 230, i8 48, i8 144, i8 67, i8 214, i8 101, i8 254, i8 33, i8 246, i8 246, i8 146, i8 36, i8 73, i8 176, i8 114, i8 180, i8 69, i8 247]
@avx_vtestz_ps_256_0_b = private constant [32 x i8] [i8 54, i8 138, i8 221, i8 245, i8 148, i8 205, i8 237, i8 195, i8 173, i8 249, i8 79, i8 200, i8 57, i8 65, i8 239, i8 210, i8 37, i8 220, i8 55, i8 0, i8 183, i8 188, i8 19, i8 122, i8 142, i8 8, i8 112, i8 104, i8 92, i8 47, i8 157, i8 155]
@avx_vtestz_ps_256_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_ps_256_0_name = private constant [20 x i8] c"avx_vtestz_ps_256_0\00"
@avx_vtestz_ps_256_1_a = private constant [32 x i8] [i8 175, i8 222, i8 157, i8 140, i8 198, i8 99, i8 57, i8 80, i8 170, i8 241, i8 253, i8 11, i8 202, i8 183, i8 230, i8 48, i8 144, i8 67, i8 214, i8 101, i8 254, i8 33, i8 246, i8 246, i8 146, i8 36, i8 73, i8 176, i8 114, i8 180, i8 69, i8 247]
@avx_vtestz_ps_256_1_b = private constant [32 x i8] [i8 80, i8 33, i8 98, i8 115, i8 57, i8 156, i8 198, i8 175, i8 85, i8 14, i8 2, i8 244, i8 53, i8 72, i8 25, i8 207, i8 111, i8 188, i8 41, i8 154, i8 1, i8 222, i8 9, i8 9, i8 109, i8 219, i8 182, i8 79, i8 141, i8 75, i8 186, i8 8]
@avx_vtestz_ps_256_1_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestz_ps_256_1_name = private constant [20 x i8] c"avx_vtestz_ps_256_1\00"
@avx_vtestz_ps_256_2_a = private constant [32 x i8] [i8 175, i8 222, i8 157, i8 140, i8 198, i8 99, i8 57, i8 80, i8 170, i8 241, i8 253, i8 11, i8 202, i8 183, i8 230, i8 48, i8 144, i8 67, i8 214, i8 101, i8 254, i8 33, i8 246, i8 246, i8 146, i8 36, i8 73, i8 176, i8 114, i8 180, i8 69, i8 247]
@avx_vtestz_ps_256_2_b = private constant [32 x i8] [i8 38, i8 138, i8 157, i8 132, i8 132, i8 65, i8 41, i8 64, i8 168, i8 241, i8 77, i8 8, i8 8, i8 1, i8 230, i8 16, i8 0, i8 64, i8 22, i8 0, i8 182, i8 32, i8 18, i8 114, i8 130, i8 0, i8 64, i8 32, i8 80, i8 36, i8 5, i8 147]
@avx_vtestz_ps_256_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_ps_256_2_name = private constant [20 x i8] c"avx_vtestz_ps_256_2\00"
@avx_vtestz_ps_256_3_a = private constant [32 x i8] [i8 175, i8 222, i8 157, i8 140, i8 198, i8 99, i8 57, i8 80, i8 170, i8 241, i8 253, i8 11, i8 202, i8 183, i8 230, i8 48, i8 144, i8 67, i8 214, i8 101, i8 254, i8 33, i8 246, i8 246, i8 146, i8 36, i8 73, i8 176, i8 114, i8 180, i8 69, i8 247]
@avx_vtestz_ps_256_3_b = private constant [32 x i8] [i8 175, i8 222, i8 157, i8 140, i8 198, i8 99, i8 57, i8 80, i8 170, i8 241, i8 253, i8 11, i8 202, i8 183, i8 230, i8 48, i8 144, i8 67, i8 214, i8 101, i8 254, i8 33, i8 246, i8 246, i8 146, i8 36, i8 73, i8 176, i8 114, i8 180, i8 69, i8 247]
@avx_vtestz_ps_256_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_ps_256_3_name = private constant [20 x i8] c"avx_vtestz_ps_256_3\00"
@avx_vtestz_pd_0_a = private constant [16 x i8] [i8 218, i8 2, i8 40, i8 149, i8 106, i8 98, i8 142, i8 206, i8 132, i8 80, i8 242, i8 216, i8 71, i8 243, i8 233, i8 128]
@avx_vtestz_pd_0_b = private constant [16 x i8] [i8 161, i8 217, i8 105, i8 34, i8 213, i8 224, i8 225, i8 206, i8 236, i8 133, i8 231, i8 48, i8 148, i8 57, i8 63, i8 32]
@avx_vtestz_pd_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_pd_0_name = private constant [16 x i8] c"avx_vtestz_pd_0\00"
@avx_vtestz_pd_1_a = private constant [16 x i8] [i8 218, i8 2, i8 40, i8 149, i8 106, i8 98, i8 142, i8 206, i8 132, i8 80, i8 242, i8 216, i8 71, i8 243, i8 233, i8 128]
@avx_vtestz_pd_1_b = private constant [16 x i8] [i8 37, i8 253, i8 215, i8 106, i8 149, i8 157, i8 113, i8 49, i8 123, i8 175, i8 13, i8 39, i8 184, i8 12, i8 22, i8 127]
@avx_vtestz_pd_1_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestz_pd_1_name = private constant [16 x i8] c"avx_vtestz_pd_1\00"
@avx_vtestz_pd_2_a = private constant [16 x i8] [i8 218, i8 2, i8 40, i8 149, i8 106, i8 98, i8 142, i8 206, i8 132, i8 80, i8 242, i8 216, i8 71, i8 243, i8 233, i8 128]
@avx_vtestz_pd_2_b = private constant [16 x i8] [i8 128, i8 0, i8 40, i8 0, i8 64, i8 96, i8 128, i8 206, i8 132, i8 0, i8 226, i8 16, i8 4, i8 49, i8 41, i8 0]
@avx_vtestz_pd_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_pd_2_name = private constant [16 x i8] c"avx_vtestz_pd_2\00"
@avx_vtestz_pd_3_a = private constant [16 x i8] [i8 218, i8 2, i8 40, i8 149, i8 106, i8 98, i8 142, i8 206, i8 132, i8 80, i8 242, i8 216, i8 71, i8 243, i8 233, i8 128]
@avx_vtestz_pd_3_b = private constant [16 x i8] [i8 218, i8 2, i8 40, i8 149, i8 106, i8 98, i8 142, i8 206, i8 132, i8 80, i8 242, i8 216, i8 71, i8 243, i8 233, i8 128]
@avx_vtestz_pd_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_pd_3_name = private constant [16 x i8] c"avx_vtestz_pd_3\00"
@avx_vtestz_pd_256_0_a = private constant [32 x i8] [i8 54, i8 150, i8 225, i8 251, i8 19, i8 157, i8 174, i8 22, i8 248, i8 118, i8 19, i8 243, i8 152, i8 2, i8 119, i8 93, i8 27, i8 237, i8 161, i8 70, i8 191, i8 190, i8 200, i8 129, i8 147, i8 93, i8 179, i8 1, i8 85, i8 241, i8 166, i8 81]
@avx_vtestz_pd_256_0_b = private constant [32 x i8] [i8 54, i8 162, i8 152, i8 165, i8 250, i8 144, i8 47, i8 159, i8 245, i8 228, i8 127, i8 179, i8 185, i8 114, i8 182, i8 209, i8 121, i8 147, i8 68, i8 229, i8 187, i8 174, i8 6, i8 252, i8 15, i8 207, i8 92, i8 92, i8 147, i8 200, i8 243, i8 252]
@avx_vtestz_pd_256_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_pd_256_0_name = private constant [20 x i8] c"avx_vtestz_pd_256_0\00"
@avx_vtestz_pd_256_1_a = private constant [32 x i8] [i8 54, i8 150, i8 225, i8 251, i8 19, i8 157, i8 174, i8 22, i8 248, i8 118, i8 19, i8 243, i8 152, i8 2, i8 119, i8 93, i8 27, i8 237, i8 161, i8 70, i8 191, i8 190, i8 200, i8 129, i8 147, i8 93, i8 179, i8 1, i8 85, i8 241, i8 166, i8 81]
@avx_vtestz_pd_256_1_b = private constant [32 x i8] [i8 201, i8 105, i8 30, i8 4, i8 236, i8 98, i8 81, i8 233, i8 7, i8 137, i8 236, i8 12, i8 103, i8 253, i8 136, i8 162, i8 228, i8 18, i8 94, i8 185, i8 64, i8 65, i8 55, i8 126, i8 108, i8 162, i8 76, i8 254, i8 170, i8 14, i8 89, i8 174]
@avx_vtestz_pd_256_1_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestz_pd_256_1_name = private constant [20 x i8] c"avx_vtestz_pd_256_1\00"
@avx_vtestz_pd_256_2_a = private constant [32 x i8] [i8 54, i8 150, i8 225, i8 251, i8 19, i8 157, i8 174, i8 22, i8 248, i8 118, i8 19, i8 243, i8 152, i8 2, i8 119, i8 93, i8 27, i8 237, i8 161, i8 70, i8 191, i8 190, i8 200, i8 129, i8 147, i8 93, i8 179, i8 1, i8 85, i8 241, i8 166, i8 81]
@avx_vtestz_pd_256_2_b = private constant [32 x i8] [i8 54, i8 130, i8 128, i8 161, i8 18, i8 144, i8 46, i8 22, i8 240, i8 100, i8 19, i8 179, i8 152, i8 2, i8 54, i8 81, i8 25, i8 129, i8 0, i8 68, i8 187, i8 174, i8 0, i8 128, i8 3, i8 77, i8 16, i8 0, i8 17, i8 192, i8 162, i8 80]
@avx_vtestz_pd_256_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_pd_256_2_name = private constant [20 x i8] c"avx_vtestz_pd_256_2\00"
@avx_vtestz_pd_256_3_a = private constant [32 x i8] [i8 54, i8 150, i8 225, i8 251, i8 19, i8 157, i8 174, i8 22, i8 248, i8 118, i8 19, i8 243, i8 152, i8 2, i8 119, i8 93, i8 27, i8 237, i8 161, i8 70, i8 191, i8 190, i8 200, i8 129, i8 147, i8 93, i8 179, i8 1, i8 85, i8 241, i8 166, i8 81]
@avx_vtestz_pd_256_3_b = private constant [32 x i8] [i8 54, i8 150, i8 225, i8 251, i8 19, i8 157, i8 174, i8 22, i8 248, i8 118, i8 19, i8 243, i8 152, i8 2, i8 119, i8 93, i8 27, i8 237, i8 161, i8 70, i8 191, i8 190, i8 200, i8 129, i8 147, i8 93, i8 179, i8 1, i8 85, i8 241, i8 166, i8 81]
@avx_vtestz_pd_256_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestz_pd_256_3_name = private constant [20 x i8] c"avx_vtestz_pd_256_3\00"
@sse41_ptestc_0_a = private constant [16 x i8] [i8 103, i8 199, i8 147, i8 207, i8 153, i8 248, i8 147, i8 130, i8 65, i8 76, i8 104, i8 146, i8 62, i8 132, i8 21, i8 134]
@sse41_ptestc_0_b = private constant [16 x i8] [i8 131, i8 198, i8 72, i8 44, i8 145, i8 243, i8 67, i8 117, i8 107, i8 228, i8 23, i8 250, i8 51, i8 132, i8 32, i8 54]
@sse41_ptestc_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestc_0_name = private constant [15 x i8] c"sse41_ptestc_0\00"
@sse41_ptestc_1_a = private constant [16 x i8] [i8 103, i8 199, i8 147, i8 207, i8 153, i8 248, i8 147, i8 130, i8 65, i8 76, i8 104, i8 146, i8 62, i8 132, i8 21, i8 134]
@sse41_ptestc_1_b = private constant [16 x i8] [i8 152, i8 56, i8 108, i8 48, i8 102, i8 7, i8 108, i8 125, i8 190, i8 179, i8 151, i8 109, i8 193, i8 123, i8 234, i8 121]
@sse41_ptestc_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestc_1_name = private constant [15 x i8] c"sse41_ptestc_1\00"
@sse41_ptestc_2_a = private constant [16 x i8] [i8 103, i8 199, i8 147, i8 207, i8 153, i8 248, i8 147, i8 130, i8 65, i8 76, i8 104, i8 146, i8 62, i8 132, i8 21, i8 134]
@sse41_ptestc_2_b = private constant [16 x i8] [i8 3, i8 198, i8 0, i8 12, i8 145, i8 240, i8 3, i8 0, i8 65, i8 68, i8 0, i8 146, i8 50, i8 132, i8 0, i8 6]
@sse41_ptestc_2_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@sse41_ptestc_2_name = private constant [15 x i8] c"sse41_ptestc_2\00"
@sse41_ptestc_3_a = private constant [16 x i8] [i8 103, i8 199, i8 147, i8 207, i8 153, i8 248, i8 147, i8 130, i8 65, i8 76, i8 104, i8 146, i8 62, i8 132, i8 21, i8 134]
@sse41_ptestc_3_b = private constant [16 x i8] [i8 103, i8 199, i8 147, i8 207, i8 153, i8 248, i8 147, i8 130, i8 65, i8 76, i8 104, i8 146, i8 62, i8 132, i8 21, i8 134]
@sse41_ptestc_3_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@sse41_ptestc_3_name = private constant [15 x i8] c"sse41_ptestc_3\00"
@sse41_ptestc_avx_0_a = private constant [16 x i8] [i8 30, i8 123, i8 42, i8 188, i8 179, i8 201, i8 62, i8 221, i8 183, i8 176, i8 133, i8 74, i8 228, i8 52, i8 200, i8 41]
@sse41_ptestc_avx_0_b = private constant [16 x i8] [i8 184, i8 140, i8 201, i8 98, i8 8, i8 11, i8 82, i8 125, i8 174, i8 232, i8 199, i8 252, i8 94, i8 18, i8 76, i8 228]
@sse41_ptestc_avx_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestc_avx_0_name = private constant [19 x i8] c"sse41_ptestc_avx_0\00"
@sse41_ptestc_avx_1_a = private constant [16 x i8] [i8 30, i8 123, i8 42, i8 188, i8 179, i8 201, i8 62, i8 221, i8 183, i8 176, i8 133, i8 74, i8 228, i8 52, i8 200, i8 41]
@sse41_ptestc_avx_1_b = private constant [16 x i8] [i8 225, i8 132, i8 213, i8 67, i8 76, i8 54, i8 193, i8 34, i8 72, i8 79, i8 122, i8 181, i8 27, i8 203, i8 55, i8 214]
@sse41_ptestc_avx_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestc_avx_1_name = private constant [19 x i8] c"sse41_ptestc_avx_1\00"
@sse41_ptestc_avx_2_a = private constant [16 x i8] [i8 30, i8 123, i8 42, i8 188, i8 179, i8 201, i8 62, i8 221, i8 183, i8 176, i8 133, i8 74, i8 228, i8 52, i8 200, i8 41]
@sse41_ptestc_avx_2_b = private constant [16 x i8] [i8 24, i8 8, i8 8, i8 32, i8 0, i8 9, i8 18, i8 93, i8 166, i8 160, i8 133, i8 72, i8 68, i8 16, i8 72, i8 32]
@sse41_ptestc_avx_2_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@sse41_ptestc_avx_2_name = private constant [19 x i8] c"sse41_ptestc_avx_2\00"
@sse41_ptestc_avx_3_a = private constant [16 x i8] [i8 30, i8 123, i8 42, i8 188, i8 179, i8 201, i8 62, i8 221, i8 183, i8 176, i8 133, i8 74, i8 228, i8 52, i8 200, i8 41]
@sse41_ptestc_avx_3_b = private constant [16 x i8] [i8 30, i8 123, i8 42, i8 188, i8 179, i8 201, i8 62, i8 221, i8 183, i8 176, i8 133, i8 74, i8 228, i8 52, i8 200, i8 41]
@sse41_ptestc_avx_3_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@sse41_ptestc_avx_3_name = private constant [19 x i8] c"sse41_ptestc_avx_3\00"
@avx_ptestc_256_0_a = private constant [32 x i8] [i8 161, i8 107, i8 184, i8 158, i8 40, i8 175, i8 136, i8 191, i8 90, i8 43, i8 44, i8 223, i8 92, i8 183, i8 56, i8 72, i8 136, i8 37, i8 234, i8 140, i8 163, i8 31, i8 218, i8 213, i8 244, i8 17, i8 240, i8 51, i8 247, i8 200, i8 197, i8 150]
@avx_ptestc_256_0_b = private constant [32 x i8] [i8 49, i8 93, i8 34, i8 26, i8 252, i8 10, i8 254, i8 137, i8 16, i8 33, i8 88, i8 51, i8 152, i8 113, i8 144, i8 178, i8 148, i8 162, i8 91, i8 206, i8 206, i8 156, i8 80, i8 156, i8 212, i8 48, i8 116, i8 240, i8 223, i8 40, i8 87, i8 148]
@avx_ptestc_256_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_ptestc_256_0_name = private constant [17 x i8] c"avx_ptestc_256_0\00"
@avx_ptestc_256_1_a = private constant [32 x i8] [i8 161, i8 107, i8 184, i8 158, i8 40, i8 175, i8 136, i8 191, i8 90, i8 43, i8 44, i8 223, i8 92, i8 183, i8 56, i8 72, i8 136, i8 37, i8 234, i8 140, i8 163, i8 31, i8 218, i8 213, i8 244, i8 17, i8 240, i8 51, i8 247, i8 200, i8 197, i8 150]
@avx_ptestc_256_1_b = private constant [32 x i8] [i8 94, i8 148, i8 71, i8 97, i8 215, i8 80, i8 119, i8 64, i8 165, i8 212, i8 211, i8 32, i8 163, i8 72, i8 199, i8 183, i8 119, i8 218, i8 21, i8 115, i8 92, i8 224, i8 37, i8 42, i8 11, i8 238, i8 15, i8 204, i8 8, i8 55, i8 58, i8 105]
@avx_ptestc_256_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_ptestc_256_1_name = private constant [17 x i8] c"avx_ptestc_256_1\00"
@avx_ptestc_256_2_a = private constant [32 x i8] [i8 161, i8 107, i8 184, i8 158, i8 40, i8 175, i8 136, i8 191, i8 90, i8 43, i8 44, i8 223, i8 92, i8 183, i8 56, i8 72, i8 136, i8 37, i8 234, i8 140, i8 163, i8 31, i8 218, i8 213, i8 244, i8 17, i8 240, i8 51, i8 247, i8 200, i8 197, i8 150]
@avx_ptestc_256_2_b = private constant [32 x i8] [i8 33, i8 73, i8 32, i8 26, i8 40, i8 10, i8 136, i8 137, i8 16, i8 33, i8 8, i8 19, i8 24, i8 49, i8 16, i8 0, i8 128, i8 32, i8 74, i8 140, i8 130, i8 28, i8 80, i8 148, i8 212, i8 16, i8 112, i8 48, i8 215, i8 8, i8 69, i8 148]
@avx_ptestc_256_2_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_ptestc_256_2_name = private constant [17 x i8] c"avx_ptestc_256_2\00"
@avx_ptestc_256_3_a = private constant [32 x i8] [i8 161, i8 107, i8 184, i8 158, i8 40, i8 175, i8 136, i8 191, i8 90, i8 43, i8 44, i8 223, i8 92, i8 183, i8 56, i8 72, i8 136, i8 37, i8 234, i8 140, i8 163, i8 31, i8 218, i8 213, i8 244, i8 17, i8 240, i8 51, i8 247, i8 200, i8 197, i8 150]
@avx_ptestc_256_3_b = private constant [32 x i8] [i8 161, i8 107, i8 184, i8 158, i8 40, i8 175, i8 136, i8 191, i8 90, i8 43, i8 44, i8 223, i8 92, i8 183, i8 56, i8 72, i8 136, i8 37, i8 234, i8 140, i8 163, i8 31, i8 218, i8 213, i8 244, i8 17, i8 240, i8 51, i8 247, i8 200, i8 197, i8 150]
@avx_ptestc_256_3_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_ptestc_256_3_name = private constant [17 x i8] c"avx_ptestc_256_3\00"
@avx_vtestc_ps_0_a = private constant [16 x i8] [i8 140, i8 132, i8 24, i8 71, i8 217, i8 146, i8 82, i8 120, i8 90, i8 162, i8 91, i8 159, i8 122, i8 38, i8 255, i8 251]
@avx_vtestc_ps_0_b = private constant [16 x i8] [i8 54, i8 12, i8 143, i8 143, i8 135, i8 220, i8 63, i8 7, i8 7, i8 100, i8 86, i8 157, i8 0, i8 89, i8 53, i8 185]
@avx_vtestc_ps_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestc_ps_0_name = private constant [16 x i8] c"avx_vtestc_ps_0\00"
@avx_vtestc_ps_1_a = private constant [16 x i8] [i8 140, i8 132, i8 24, i8 71, i8 217, i8 146, i8 82, i8 120, i8 90, i8 162, i8 91, i8 159, i8 122, i8 38, i8 255, i8 251]
@avx_vtestc_ps_1_b = private constant [16 x i8] [i8 115, i8 123, i8 231, i8 184, i8 38, i8 109, i8 173, i8 135, i8 165, i8 93, i8 164, i8 96, i8 133, i8 217, i8 0, i8 4]
@avx_vtestc_ps_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestc_ps_1_name = private constant [16 x i8] c"avx_vtestc_ps_1\00"
@avx_vtestc_ps_2_a = private constant [16 x i8] [i8 140, i8 132, i8 24, i8 71, i8 217, i8 146, i8 82, i8 120, i8 90, i8 162, i8 91, i8 159, i8 122, i8 38, i8 255, i8 251]
@avx_vtestc_ps_2_b = private constant [16 x i8] [i8 4, i8 4, i8 8, i8 7, i8 129, i8 144, i8 18, i8 0, i8 2, i8 32, i8 82, i8 157, i8 0, i8 0, i8 53, i8 185]
@avx_vtestc_ps_2_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestc_ps_2_name = private constant [16 x i8] c"avx_vtestc_ps_2\00"
@avx_vtestc_ps_3_a = private constant [16 x i8] [i8 140, i8 132, i8 24, i8 71, i8 217, i8 146, i8 82, i8 120, i8 90, i8 162, i8 91, i8 159, i8 122, i8 38, i8 255, i8 251]
@avx_vtestc_ps_3_b = private constant [16 x i8] [i8 140, i8 132, i8 24, i8 71, i8 217, i8 146, i8 82, i8 120, i8 90, i8 162, i8 91, i8 159, i8 122, i8 38, i8 255, i8 251]
@avx_vtestc_ps_3_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestc_ps_3_name = private constant [16 x i8] c"avx_vtestc_ps_3\00"
@avx_vtestc_ps_256_0_a = private constant [32 x i8] [i8 156, i8 243, i8 92, i8 95, i8 180, i8 10, i8 5, i8 218, i8 194, i8 38, i8 103, i8 169, i8 103, i8 192, i8 234, i8 224, i8 186, i8 244, i8 227, i8 30, i8 42, i8 16, i8 91, i8 157, i8 79, i8 220, i8 109, i8 75, i8 142, i8 75, i8 187, i8 176]
@avx_vtestc_ps_256_0_b = private constant [32 x i8] [i8 99, i8 255, i8 90, i8 233, i8 143, i8 241, i8 34, i8 86, i8 66, i8 244, i8 222, i8 137, i8 238, i8 8, i8 145, i8 51, i8 102, i8 84, i8 191, i8 91, i8 99, i8 29, i8 9, i8 251, i8 245, i8 148, i8 96, i8 238, i8 54, i8 163, i8 137, i8 106]
@avx_vtestc_ps_256_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestc_ps_256_0_name = private constant [20 x i8] c"avx_vtestc_ps_256_0\00"
@avx_vtestc_ps_256_1_a = private constant [32 x i8] [i8 156, i8 243, i8 92, i8 95, i8 180, i8 10, i8 5, i8 218, i8 194, i8 38, i8 103, i8 169, i8 103, i8 192, i8 234, i8 224, i8 186, i8 244, i8 227, i8 30, i8 42, i8 16, i8 91, i8 157, i8 79, i8 220, i8 109, i8 75, i8 142, i8 75, i8 187, i8 176]
@avx_vtestc_ps_256_1_b = private constant [32 x i8] [i8 99, i8 12, i8 163, i8 160, i8 75, i8 245, i8 250, i8 37, i8 61, i8 217, i8 152, i8 86, i8 152, i8 63, i8 21, i8 31, i8 69, i8 11, i8 28, i8 225, i8 213, i8 239, i8 164, i8 98, i8 176, i8 35, i8 146, i8 180, i8 113, i8 180, i8 68, i8 79]
@avx_vtestc_ps_256_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestc_ps_256_1_name = private constant [20 x i8] c"avx_vtestc_ps_256_1\00"
@avx_vtestc_ps_256_2_a = private constant [32 x i8] [i8 156, i8 243, i8 92, i8 95, i8 180, i8 10, i8 5, i8 218, i8 194, i8 38, i8 103, i8 169, i8 103, i8 192, i8 234, i8 224, i8 186, i8 244, i8 227, i8 30, i8 42, i8 16, i8 91, i8 157, i8 79, i8 220, i8 109, i8 75, i8 142, i8 75, i8 187, i8 176]
@avx_vtestc_ps_256_2_b = private constant [32 x i8] [i8 0, i8 243, i8 88, i8 73, i8 132, i8 0, i8 0, i8 82, i8 66, i8 36, i8 70, i8 137, i8 102, i8 0, i8 128, i8 32, i8 34, i8 84, i8 163, i8 26, i8 34, i8 16, i8 9, i8 153, i8 69, i8 148, i8 96, i8 74, i8 6, i8 3, i8 137, i8 32]
@avx_vtestc_ps_256_2_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestc_ps_256_2_name = private constant [20 x i8] c"avx_vtestc_ps_256_2\00"
@avx_vtestc_ps_256_3_a = private constant [32 x i8] [i8 156, i8 243, i8 92, i8 95, i8 180, i8 10, i8 5, i8 218, i8 194, i8 38, i8 103, i8 169, i8 103, i8 192, i8 234, i8 224, i8 186, i8 244, i8 227, i8 30, i8 42, i8 16, i8 91, i8 157, i8 79, i8 220, i8 109, i8 75, i8 142, i8 75, i8 187, i8 176]
@avx_vtestc_ps_256_3_b = private constant [32 x i8] [i8 156, i8 243, i8 92, i8 95, i8 180, i8 10, i8 5, i8 218, i8 194, i8 38, i8 103, i8 169, i8 103, i8 192, i8 234, i8 224, i8 186, i8 244, i8 227, i8 30, i8 42, i8 16, i8 91, i8 157, i8 79, i8 220, i8 109, i8 75, i8 142, i8 75, i8 187, i8 176]
@avx_vtestc_ps_256_3_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestc_ps_256_3_name = private constant [20 x i8] c"avx_vtestc_ps_256_3\00"
@avx_vtestc_pd_0_a = private constant [16 x i8] [i8 89, i8 191, i8 113, i8 66, i8 242, i8 152, i8 225, i8 73, i8 75, i8 3, i8 171, i8 176, i8 240, i8 253, i8 162, i8 10]
@avx_vtestc_pd_0_b = private constant [16 x i8] [i8 226, i8 188, i8 40, i8 183, i8 242, i8 76, i8 141, i8 252, i8 98, i8 97, i8 206, i8 204, i8 255, i8 78, i8 57, i8 33]
@avx_vtestc_pd_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestc_pd_0_name = private constant [16 x i8] c"avx_vtestc_pd_0\00"
@avx_vtestc_pd_1_a = private constant [16 x i8] [i8 89, i8 191, i8 113, i8 66, i8 242, i8 152, i8 225, i8 73, i8 75, i8 3, i8 171, i8 176, i8 240, i8 253, i8 162, i8 10]
@avx_vtestc_pd_1_b = private constant [16 x i8] [i8 166, i8 64, i8 142, i8 189, i8 13, i8 103, i8 30, i8 182, i8 180, i8 252, i8 84, i8 79, i8 15, i8 2, i8 93, i8 245]
@avx_vtestc_pd_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestc_pd_1_name = private constant [16 x i8] c"avx_vtestc_pd_1\00"
@avx_vtestc_pd_2_a = private constant [16 x i8] [i8 89, i8 191, i8 113, i8 66, i8 242, i8 152, i8 225, i8 73, i8 75, i8 3, i8 171, i8 176, i8 240, i8 253, i8 162, i8 10]
@avx_vtestc_pd_2_b = private constant [16 x i8] [i8 64, i8 188, i8 32, i8 2, i8 242, i8 8, i8 129, i8 72, i8 66, i8 1, i8 138, i8 128, i8 240, i8 76, i8 32, i8 0]
@avx_vtestc_pd_2_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestc_pd_2_name = private constant [16 x i8] c"avx_vtestc_pd_2\00"
@avx_vtestc_pd_3_a = private constant [16 x i8] [i8 89, i8 191, i8 113, i8 66, i8 242, i8 152, i8 225, i8 73, i8 75, i8 3, i8 171, i8 176, i8 240, i8 253, i8 162, i8 10]
@avx_vtestc_pd_3_b = private constant [16 x i8] [i8 89, i8 191, i8 113, i8 66, i8 242, i8 152, i8 225, i8 73, i8 75, i8 3, i8 171, i8 176, i8 240, i8 253, i8 162, i8 10]
@avx_vtestc_pd_3_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestc_pd_3_name = private constant [16 x i8] c"avx_vtestc_pd_3\00"
@avx_vtestc_pd_256_0_a = private constant [32 x i8] [i8 162, i8 220, i8 61, i8 191, i8 181, i8 128, i8 133, i8 126, i8 1, i8 170, i8 3, i8 117, i8 174, i8 197, i8 6, i8 235, i8 87, i8 247, i8 75, i8 219, i8 208, i8 31, i8 108, i8 198, i8 46, i8 27, i8 167, i8 45, i8 128, i8 225, i8 129, i8 50]
@avx_vtestc_pd_256_0_b = private constant [32 x i8] [i8 251, i8 118, i8 113, i8 155, i8 210, i8 225, i8 154, i8 216, i8 244, i8 39, i8 103, i8 2, i8 176, i8 198, i8 247, i8 186, i8 198, i8 161, i8 206, i8 50, i8 205, i8 25, i8 183, i8 223, i8 212, i8 156, i8 240, i8 216, i8 99, i8 105, i8 252, i8 181]
@avx_vtestc_pd_256_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestc_pd_256_0_name = private constant [20 x i8] c"avx_vtestc_pd_256_0\00"
@avx_vtestc_pd_256_1_a = private constant [32 x i8] [i8 162, i8 220, i8 61, i8 191, i8 181, i8 128, i8 133, i8 126, i8 1, i8 170, i8 3, i8 117, i8 174, i8 197, i8 6, i8 235, i8 87, i8 247, i8 75, i8 219, i8 208, i8 31, i8 108, i8 198, i8 46, i8 27, i8 167, i8 45, i8 128, i8 225, i8 129, i8 50]
@avx_vtestc_pd_256_1_b = private constant [32 x i8] [i8 93, i8 35, i8 194, i8 64, i8 74, i8 127, i8 122, i8 129, i8 254, i8 85, i8 252, i8 138, i8 81, i8 58, i8 249, i8 20, i8 168, i8 8, i8 180, i8 36, i8 47, i8 224, i8 147, i8 57, i8 209, i8 228, i8 88, i8 210, i8 127, i8 30, i8 126, i8 205]
@avx_vtestc_pd_256_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestc_pd_256_1_name = private constant [20 x i8] c"avx_vtestc_pd_256_1\00"
@avx_vtestc_pd_256_2_a = private constant [32 x i8] [i8 162, i8 220, i8 61, i8 191, i8 181, i8 128, i8 133, i8 126, i8 1, i8 170, i8 3, i8 117, i8 174, i8 197, i8 6, i8 235, i8 87, i8 247, i8 75, i8 219, i8 208, i8 31, i8 108, i8 198, i8 46, i8 27, i8 167, i8 45, i8 128, i8 225, i8 129, i8 50]
@avx_vtestc_pd_256_2_b = private constant [32 x i8] [i8 162, i8 84, i8 49, i8 155, i8 144, i8 128, i8 128, i8 88, i8 0, i8 34, i8 3, i8 0, i8 160, i8 196, i8 6, i8 170, i8 70, i8 161, i8 74, i8 18, i8 192, i8 25, i8 36, i8 198, i8 4, i8 24, i8 160, i8 8, i8 0, i8 97, i8 128, i8 48]
@avx_vtestc_pd_256_2_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestc_pd_256_2_name = private constant [20 x i8] c"avx_vtestc_pd_256_2\00"
@avx_vtestc_pd_256_3_a = private constant [32 x i8] [i8 162, i8 220, i8 61, i8 191, i8 181, i8 128, i8 133, i8 126, i8 1, i8 170, i8 3, i8 117, i8 174, i8 197, i8 6, i8 235, i8 87, i8 247, i8 75, i8 219, i8 208, i8 31, i8 108, i8 198, i8 46, i8 27, i8 167, i8 45, i8 128, i8 225, i8 129, i8 50]
@avx_vtestc_pd_256_3_b = private constant [32 x i8] [i8 162, i8 220, i8 61, i8 191, i8 181, i8 128, i8 133, i8 126, i8 1, i8 170, i8 3, i8 117, i8 174, i8 197, i8 6, i8 235, i8 87, i8 247, i8 75, i8 219, i8 208, i8 31, i8 108, i8 198, i8 46, i8 27, i8 167, i8 45, i8 128, i8 225, i8 129, i8 50]
@avx_vtestc_pd_256_3_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestc_pd_256_3_name = private constant [20 x i8] c"avx_vtestc_pd_256_3\00"
@sse41_ptestnzc_0_a = private constant [16 x i8] [i8 117, i8 110, i8 2, i8 158, i8 97, i8 141, i8 23, i8 179, i8 8, i8 141, i8 203, i8 142, i8 233, i8 253, i8 56, i8 190]
@sse41_ptestnzc_0_b = private constant [16 x i8] [i8 204, i8 119, i8 243, i8 169, i8 174, i8 182, i8 202, i8 39, i8 211, i8 121, i8 47, i8 105, i8 7, i8 204, i8 50, i8 148]
@sse41_ptestnzc_0_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@sse41_ptestnzc_0_name = private constant [17 x i8] c"sse41_ptestnzc_0\00"
@sse41_ptestnzc_1_a = private constant [16 x i8] [i8 117, i8 110, i8 2, i8 158, i8 97, i8 141, i8 23, i8 179, i8 8, i8 141, i8 203, i8 142, i8 233, i8 253, i8 56, i8 190]
@sse41_ptestnzc_1_b = private constant [16 x i8] [i8 138, i8 145, i8 253, i8 97, i8 158, i8 114, i8 232, i8 76, i8 247, i8 114, i8 52, i8 113, i8 22, i8 2, i8 199, i8 65]
@sse41_ptestnzc_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestnzc_1_name = private constant [17 x i8] c"sse41_ptestnzc_1\00"
@sse41_ptestnzc_2_a = private constant [16 x i8] [i8 117, i8 110, i8 2, i8 158, i8 97, i8 141, i8 23, i8 179, i8 8, i8 141, i8 203, i8 142, i8 233, i8 253, i8 56, i8 190]
@sse41_ptestnzc_2_b = private constant [16 x i8] [i8 68, i8 102, i8 2, i8 136, i8 32, i8 132, i8 2, i8 35, i8 0, i8 9, i8 11, i8 8, i8 1, i8 204, i8 48, i8 148]
@sse41_ptestnzc_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestnzc_2_name = private constant [17 x i8] c"sse41_ptestnzc_2\00"
@sse41_ptestnzc_3_a = private constant [16 x i8] [i8 117, i8 110, i8 2, i8 158, i8 97, i8 141, i8 23, i8 179, i8 8, i8 141, i8 203, i8 142, i8 233, i8 253, i8 56, i8 190]
@sse41_ptestnzc_3_b = private constant [16 x i8] [i8 117, i8 110, i8 2, i8 158, i8 97, i8 141, i8 23, i8 179, i8 8, i8 141, i8 203, i8 142, i8 233, i8 253, i8 56, i8 190]
@sse41_ptestnzc_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestnzc_3_name = private constant [17 x i8] c"sse41_ptestnzc_3\00"
@sse41_ptestnzc_avx_0_a = private constant [16 x i8] [i8 95, i8 99, i8 186, i8 83, i8 147, i8 94, i8 155, i8 8, i8 112, i8 138, i8 97, i8 210, i8 27, i8 232, i8 34, i8 83]
@sse41_ptestnzc_avx_0_b = private constant [16 x i8] [i8 217, i8 92, i8 213, i8 245, i8 134, i8 15, i8 29, i8 150, i8 131, i8 133, i8 11, i8 148, i8 59, i8 171, i8 43, i8 145]
@sse41_ptestnzc_avx_0_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@sse41_ptestnzc_avx_0_name = private constant [21 x i8] c"sse41_ptestnzc_avx_0\00"
@sse41_ptestnzc_avx_1_a = private constant [16 x i8] [i8 95, i8 99, i8 186, i8 83, i8 147, i8 94, i8 155, i8 8, i8 112, i8 138, i8 97, i8 210, i8 27, i8 232, i8 34, i8 83]
@sse41_ptestnzc_avx_1_b = private constant [16 x i8] [i8 160, i8 156, i8 69, i8 172, i8 108, i8 161, i8 100, i8 247, i8 143, i8 117, i8 158, i8 45, i8 228, i8 23, i8 221, i8 172]
@sse41_ptestnzc_avx_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestnzc_avx_1_name = private constant [21 x i8] c"sse41_ptestnzc_avx_1\00"
@sse41_ptestnzc_avx_2_a = private constant [16 x i8] [i8 95, i8 99, i8 186, i8 83, i8 147, i8 94, i8 155, i8 8, i8 112, i8 138, i8 97, i8 210, i8 27, i8 232, i8 34, i8 83]
@sse41_ptestnzc_avx_2_b = private constant [16 x i8] [i8 89, i8 64, i8 144, i8 81, i8 130, i8 14, i8 25, i8 0, i8 0, i8 128, i8 1, i8 144, i8 27, i8 168, i8 34, i8 17]
@sse41_ptestnzc_avx_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestnzc_avx_2_name = private constant [21 x i8] c"sse41_ptestnzc_avx_2\00"
@sse41_ptestnzc_avx_3_a = private constant [16 x i8] [i8 95, i8 99, i8 186, i8 83, i8 147, i8 94, i8 155, i8 8, i8 112, i8 138, i8 97, i8 210, i8 27, i8 232, i8 34, i8 83]
@sse41_ptestnzc_avx_3_b = private constant [16 x i8] [i8 95, i8 99, i8 186, i8 83, i8 147, i8 94, i8 155, i8 8, i8 112, i8 138, i8 97, i8 210, i8 27, i8 232, i8 34, i8 83]
@sse41_ptestnzc_avx_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@sse41_ptestnzc_avx_3_name = private constant [21 x i8] c"sse41_ptestnzc_avx_3\00"
@avx_ptestnzc_256_0_a = private constant [32 x i8] [i8 99, i8 178, i8 169, i8 209, i8 97, i8 84, i8 250, i8 109, i8 161, i8 189, i8 228, i8 134, i8 21, i8 205, i8 71, i8 22, i8 163, i8 170, i8 103, i8 183, i8 240, i8 27, i8 115, i8 62, i8 11, i8 228, i8 86, i8 165, i8 118, i8 214, i8 60, i8 7]
@avx_ptestnzc_256_0_b = private constant [32 x i8] [i8 43, i8 184, i8 29, i8 137, i8 32, i8 132, i8 248, i8 109, i8 81, i8 212, i8 103, i8 63, i8 252, i8 255, i8 239, i8 77, i8 152, i8 246, i8 158, i8 26, i8 91, i8 155, i8 149, i8 210, i8 100, i8 26, i8 152, i8 67, i8 145, i8 145, i8 177, i8 10]
@avx_ptestnzc_256_0_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_ptestnzc_256_0_name = private constant [19 x i8] c"avx_ptestnzc_256_0\00"
@avx_ptestnzc_256_1_a = private constant [32 x i8] [i8 99, i8 178, i8 169, i8 209, i8 97, i8 84, i8 250, i8 109, i8 161, i8 189, i8 228, i8 134, i8 21, i8 205, i8 71, i8 22, i8 163, i8 170, i8 103, i8 183, i8 240, i8 27, i8 115, i8 62, i8 11, i8 228, i8 86, i8 165, i8 118, i8 214, i8 60, i8 7]
@avx_ptestnzc_256_1_b = private constant [32 x i8] [i8 156, i8 77, i8 86, i8 46, i8 158, i8 171, i8 5, i8 146, i8 94, i8 66, i8 27, i8 121, i8 234, i8 50, i8 184, i8 233, i8 92, i8 85, i8 152, i8 72, i8 15, i8 228, i8 140, i8 193, i8 244, i8 27, i8 169, i8 90, i8 137, i8 41, i8 195, i8 248]
@avx_ptestnzc_256_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_ptestnzc_256_1_name = private constant [19 x i8] c"avx_ptestnzc_256_1\00"
@avx_ptestnzc_256_2_a = private constant [32 x i8] [i8 99, i8 178, i8 169, i8 209, i8 97, i8 84, i8 250, i8 109, i8 161, i8 189, i8 228, i8 134, i8 21, i8 205, i8 71, i8 22, i8 163, i8 170, i8 103, i8 183, i8 240, i8 27, i8 115, i8 62, i8 11, i8 228, i8 86, i8 165, i8 118, i8 214, i8 60, i8 7]
@avx_ptestnzc_256_2_b = private constant [32 x i8] [i8 35, i8 176, i8 9, i8 129, i8 32, i8 4, i8 248, i8 109, i8 1, i8 148, i8 100, i8 6, i8 20, i8 205, i8 71, i8 4, i8 128, i8 162, i8 6, i8 18, i8 80, i8 27, i8 17, i8 18, i8 0, i8 0, i8 16, i8 1, i8 16, i8 144, i8 48, i8 2]
@avx_ptestnzc_256_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_ptestnzc_256_2_name = private constant [19 x i8] c"avx_ptestnzc_256_2\00"
@avx_ptestnzc_256_3_a = private constant [32 x i8] [i8 99, i8 178, i8 169, i8 209, i8 97, i8 84, i8 250, i8 109, i8 161, i8 189, i8 228, i8 134, i8 21, i8 205, i8 71, i8 22, i8 163, i8 170, i8 103, i8 183, i8 240, i8 27, i8 115, i8 62, i8 11, i8 228, i8 86, i8 165, i8 118, i8 214, i8 60, i8 7]
@avx_ptestnzc_256_3_b = private constant [32 x i8] [i8 99, i8 178, i8 169, i8 209, i8 97, i8 84, i8 250, i8 109, i8 161, i8 189, i8 228, i8 134, i8 21, i8 205, i8 71, i8 22, i8 163, i8 170, i8 103, i8 183, i8 240, i8 27, i8 115, i8 62, i8 11, i8 228, i8 86, i8 165, i8 118, i8 214, i8 60, i8 7]
@avx_ptestnzc_256_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_ptestnzc_256_3_name = private constant [19 x i8] c"avx_ptestnzc_256_3\00"
@avx_vtestnzc_ps_0_a = private constant [16 x i8] [i8 85, i8 122, i8 41, i8 144, i8 74, i8 155, i8 181, i8 132, i8 201, i8 209, i8 240, i8 140, i8 155, i8 196, i8 16, i8 26]
@avx_vtestnzc_ps_0_b = private constant [16 x i8] [i8 21, i8 126, i8 233, i8 119, i8 230, i8 62, i8 136, i8 202, i8 60, i8 31, i8 9, i8 128, i8 58, i8 34, i8 193, i8 206]
@avx_vtestnzc_ps_0_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestnzc_ps_0_name = private constant [18 x i8] c"avx_vtestnzc_ps_0\00"
@avx_vtestnzc_ps_1_a = private constant [16 x i8] [i8 85, i8 122, i8 41, i8 144, i8 74, i8 155, i8 181, i8 132, i8 201, i8 209, i8 240, i8 140, i8 155, i8 196, i8 16, i8 26]
@avx_vtestnzc_ps_1_b = private constant [16 x i8] [i8 170, i8 133, i8 214, i8 111, i8 181, i8 100, i8 74, i8 123, i8 54, i8 46, i8 15, i8 115, i8 100, i8 59, i8 239, i8 229]
@avx_vtestnzc_ps_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_ps_1_name = private constant [18 x i8] c"avx_vtestnzc_ps_1\00"
@avx_vtestnzc_ps_2_a = private constant [16 x i8] [i8 85, i8 122, i8 41, i8 144, i8 74, i8 155, i8 181, i8 132, i8 201, i8 209, i8 240, i8 140, i8 155, i8 196, i8 16, i8 26]
@avx_vtestnzc_ps_2_b = private constant [16 x i8] [i8 21, i8 122, i8 41, i8 16, i8 66, i8 26, i8 128, i8 128, i8 8, i8 17, i8 0, i8 128, i8 26, i8 0, i8 0, i8 10]
@avx_vtestnzc_ps_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_ps_2_name = private constant [18 x i8] c"avx_vtestnzc_ps_2\00"
@avx_vtestnzc_ps_3_a = private constant [16 x i8] [i8 85, i8 122, i8 41, i8 144, i8 74, i8 155, i8 181, i8 132, i8 201, i8 209, i8 240, i8 140, i8 155, i8 196, i8 16, i8 26]
@avx_vtestnzc_ps_3_b = private constant [16 x i8] [i8 85, i8 122, i8 41, i8 144, i8 74, i8 155, i8 181, i8 132, i8 201, i8 209, i8 240, i8 140, i8 155, i8 196, i8 16, i8 26]
@avx_vtestnzc_ps_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_ps_3_name = private constant [18 x i8] c"avx_vtestnzc_ps_3\00"
@avx_vtestnzc_ps_256_0_a = private constant [32 x i8] [i8 0, i8 171, i8 183, i8 75, i8 198, i8 224, i8 176, i8 173, i8 113, i8 207, i8 209, i8 253, i8 139, i8 93, i8 34, i8 16, i8 105, i8 81, i8 213, i8 11, i8 24, i8 172, i8 42, i8 237, i8 177, i8 183, i8 66, i8 75, i8 165, i8 76, i8 233, i8 142]
@avx_vtestnzc_ps_256_0_b = private constant [32 x i8] [i8 33, i8 230, i8 253, i8 112, i8 178, i8 74, i8 38, i8 243, i8 51, i8 235, i8 170, i8 67, i8 180, i8 41, i8 217, i8 68, i8 23, i8 1, i8 8, i8 110, i8 126, i8 130, i8 206, i8 23, i8 226, i8 190, i8 214, i8 145, i8 84, i8 72, i8 89, i8 46]
@avx_vtestnzc_ps_256_0_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestnzc_ps_256_0_name = private constant [22 x i8] c"avx_vtestnzc_ps_256_0\00"
@avx_vtestnzc_ps_256_1_a = private constant [32 x i8] [i8 0, i8 171, i8 183, i8 75, i8 198, i8 224, i8 176, i8 173, i8 113, i8 207, i8 209, i8 253, i8 139, i8 93, i8 34, i8 16, i8 105, i8 81, i8 213, i8 11, i8 24, i8 172, i8 42, i8 237, i8 177, i8 183, i8 66, i8 75, i8 165, i8 76, i8 233, i8 142]
@avx_vtestnzc_ps_256_1_b = private constant [32 x i8] [i8 255, i8 84, i8 72, i8 180, i8 57, i8 31, i8 79, i8 82, i8 142, i8 48, i8 46, i8 2, i8 116, i8 162, i8 221, i8 239, i8 150, i8 174, i8 42, i8 244, i8 231, i8 83, i8 213, i8 18, i8 78, i8 72, i8 189, i8 180, i8 90, i8 179, i8 22, i8 113]
@avx_vtestnzc_ps_256_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_ps_256_1_name = private constant [22 x i8] c"avx_vtestnzc_ps_256_1\00"
@avx_vtestnzc_ps_256_2_a = private constant [32 x i8] [i8 0, i8 171, i8 183, i8 75, i8 198, i8 224, i8 176, i8 173, i8 113, i8 207, i8 209, i8 253, i8 139, i8 93, i8 34, i8 16, i8 105, i8 81, i8 213, i8 11, i8 24, i8 172, i8 42, i8 237, i8 177, i8 183, i8 66, i8 75, i8 165, i8 76, i8 233, i8 142]
@avx_vtestnzc_ps_256_2_b = private constant [32 x i8] [i8 0, i8 162, i8 181, i8 64, i8 130, i8 64, i8 32, i8 161, i8 49, i8 203, i8 128, i8 65, i8 128, i8 9, i8 0, i8 0, i8 1, i8 1, i8 0, i8 10, i8 24, i8 128, i8 10, i8 5, i8 160, i8 182, i8 66, i8 1, i8 4, i8 72, i8 73, i8 14]
@avx_vtestnzc_ps_256_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_ps_256_2_name = private constant [22 x i8] c"avx_vtestnzc_ps_256_2\00"
@avx_vtestnzc_ps_256_3_a = private constant [32 x i8] [i8 0, i8 171, i8 183, i8 75, i8 198, i8 224, i8 176, i8 173, i8 113, i8 207, i8 209, i8 253, i8 139, i8 93, i8 34, i8 16, i8 105, i8 81, i8 213, i8 11, i8 24, i8 172, i8 42, i8 237, i8 177, i8 183, i8 66, i8 75, i8 165, i8 76, i8 233, i8 142]
@avx_vtestnzc_ps_256_3_b = private constant [32 x i8] [i8 0, i8 171, i8 183, i8 75, i8 198, i8 224, i8 176, i8 173, i8 113, i8 207, i8 209, i8 253, i8 139, i8 93, i8 34, i8 16, i8 105, i8 81, i8 213, i8 11, i8 24, i8 172, i8 42, i8 237, i8 177, i8 183, i8 66, i8 75, i8 165, i8 76, i8 233, i8 142]
@avx_vtestnzc_ps_256_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_ps_256_3_name = private constant [22 x i8] c"avx_vtestnzc_ps_256_3\00"
@avx_vtestnzc_pd_0_a = private constant [16 x i8] [i8 75, i8 222, i8 95, i8 3, i8 113, i8 15, i8 222, i8 212, i8 222, i8 133, i8 53, i8 107, i8 182, i8 14, i8 54, i8 96]
@avx_vtestnzc_pd_0_b = private constant [16 x i8] [i8 96, i8 11, i8 208, i8 131, i8 218, i8 85, i8 41, i8 118, i8 193, i8 106, i8 158, i8 228, i8 136, i8 70, i8 246, i8 58]
@avx_vtestnzc_pd_0_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_pd_0_name = private constant [18 x i8] c"avx_vtestnzc_pd_0\00"
@avx_vtestnzc_pd_1_a = private constant [16 x i8] [i8 75, i8 222, i8 95, i8 3, i8 113, i8 15, i8 222, i8 212, i8 222, i8 133, i8 53, i8 107, i8 182, i8 14, i8 54, i8 96]
@avx_vtestnzc_pd_1_b = private constant [16 x i8] [i8 180, i8 33, i8 160, i8 252, i8 142, i8 240, i8 33, i8 43, i8 33, i8 122, i8 202, i8 148, i8 73, i8 241, i8 201, i8 159]
@avx_vtestnzc_pd_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_pd_1_name = private constant [18 x i8] c"avx_vtestnzc_pd_1\00"
@avx_vtestnzc_pd_2_a = private constant [16 x i8] [i8 75, i8 222, i8 95, i8 3, i8 113, i8 15, i8 222, i8 212, i8 222, i8 133, i8 53, i8 107, i8 182, i8 14, i8 54, i8 96]
@avx_vtestnzc_pd_2_b = private constant [16 x i8] [i8 64, i8 10, i8 80, i8 3, i8 80, i8 5, i8 8, i8 84, i8 192, i8 0, i8 20, i8 96, i8 128, i8 6, i8 54, i8 32]
@avx_vtestnzc_pd_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_pd_2_name = private constant [18 x i8] c"avx_vtestnzc_pd_2\00"
@avx_vtestnzc_pd_3_a = private constant [16 x i8] [i8 75, i8 222, i8 95, i8 3, i8 113, i8 15, i8 222, i8 212, i8 222, i8 133, i8 53, i8 107, i8 182, i8 14, i8 54, i8 96]
@avx_vtestnzc_pd_3_b = private constant [16 x i8] [i8 75, i8 222, i8 95, i8 3, i8 113, i8 15, i8 222, i8 212, i8 222, i8 133, i8 53, i8 107, i8 182, i8 14, i8 54, i8 96]
@avx_vtestnzc_pd_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_pd_3_name = private constant [18 x i8] c"avx_vtestnzc_pd_3\00"
@avx_vtestnzc_pd_256_0_a = private constant [32 x i8] [i8 251, i8 198, i8 16, i8 96, i8 169, i8 126, i8 229, i8 83, i8 252, i8 166, i8 107, i8 52, i8 7, i8 205, i8 197, i8 53, i8 108, i8 114, i8 213, i8 231, i8 178, i8 70, i8 122, i8 186, i8 71, i8 93, i8 235, i8 109, i8 178, i8 215, i8 77, i8 70]
@avx_vtestnzc_pd_256_0_b = private constant [32 x i8] [i8 93, i8 164, i8 73, i8 124, i8 217, i8 225, i8 221, i8 44, i8 246, i8 81, i8 194, i8 197, i8 6, i8 238, i8 212, i8 240, i8 135, i8 206, i8 179, i8 47, i8 65, i8 73, i8 233, i8 237, i8 186, i8 114, i8 1, i8 229, i8 90, i8 92, i8 37, i8 228]
@avx_vtestnzc_pd_256_0_r = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@avx_vtestnzc_pd_256_0_name = private constant [22 x i8] c"avx_vtestnzc_pd_256_0\00"
@avx_vtestnzc_pd_256_1_a = private constant [32 x i8] [i8 251, i8 198, i8 16, i8 96, i8 169, i8 126, i8 229, i8 83, i8 252, i8 166, i8 107, i8 52, i8 7, i8 205, i8 197, i8 53, i8 108, i8 114, i8 213, i8 231, i8 178, i8 70, i8 122, i8 186, i8 71, i8 93, i8 235, i8 109, i8 178, i8 215, i8 77, i8 70]
@avx_vtestnzc_pd_256_1_b = private constant [32 x i8] [i8 4, i8 57, i8 239, i8 159, i8 86, i8 129, i8 26, i8 172, i8 3, i8 89, i8 148, i8 203, i8 248, i8 50, i8 58, i8 202, i8 147, i8 141, i8 42, i8 24, i8 77, i8 185, i8 133, i8 69, i8 184, i8 162, i8 20, i8 146, i8 77, i8 40, i8 178, i8 185]
@avx_vtestnzc_pd_256_1_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_pd_256_1_name = private constant [22 x i8] c"avx_vtestnzc_pd_256_1\00"
@avx_vtestnzc_pd_256_2_a = private constant [32 x i8] [i8 251, i8 198, i8 16, i8 96, i8 169, i8 126, i8 229, i8 83, i8 252, i8 166, i8 107, i8 52, i8 7, i8 205, i8 197, i8 53, i8 108, i8 114, i8 213, i8 231, i8 178, i8 70, i8 122, i8 186, i8 71, i8 93, i8 235, i8 109, i8 178, i8 215, i8 77, i8 70]
@avx_vtestnzc_pd_256_2_b = private constant [32 x i8] [i8 89, i8 132, i8 0, i8 96, i8 137, i8 96, i8 197, i8 0, i8 244, i8 0, i8 66, i8 4, i8 6, i8 204, i8 196, i8 48, i8 4, i8 66, i8 145, i8 39, i8 0, i8 64, i8 104, i8 168, i8 2, i8 80, i8 1, i8 101, i8 18, i8 84, i8 5, i8 68]
@avx_vtestnzc_pd_256_2_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_pd_256_2_name = private constant [22 x i8] c"avx_vtestnzc_pd_256_2\00"
@avx_vtestnzc_pd_256_3_a = private constant [32 x i8] [i8 251, i8 198, i8 16, i8 96, i8 169, i8 126, i8 229, i8 83, i8 252, i8 166, i8 107, i8 52, i8 7, i8 205, i8 197, i8 53, i8 108, i8 114, i8 213, i8 231, i8 178, i8 70, i8 122, i8 186, i8 71, i8 93, i8 235, i8 109, i8 178, i8 215, i8 77, i8 70]
@avx_vtestnzc_pd_256_3_b = private constant [32 x i8] [i8 251, i8 198, i8 16, i8 96, i8 169, i8 126, i8 229, i8 83, i8 252, i8 166, i8 107, i8 52, i8 7, i8 205, i8 197, i8 53, i8 108, i8 114, i8 213, i8 231, i8 178, i8 70, i8 122, i8 186, i8 71, i8 93, i8 235, i8 109, i8 178, i8 215, i8 77, i8 70]
@avx_vtestnzc_pd_256_3_r = private constant [4 x i8] [i8 0, i8 0, i8 0, i8 0]
@avx_vtestnzc_pd_256_3_name = private constant [22 x i8] c"avx_vtestnzc_pd_256_3\00"
@avx2_gather_d_d_0_a = private constant [16 x i8] [i8 29, i8 116, i8 226, i8 1, i8 89, i8 215, i8 253, i8 3, i8 76, i8 160, i8 84, i8 103, i8 167, i8 119, i8 250, i8 228]
@avx2_gather_d_d_0_b = private constant [16 x i8] [i8 251, i8 255, i8 255, i8 255, i8 9, i8 0, i8 0, i8 0, i8 240, i8 255, i8 255, i8 255, i8 240, i8 255, i8 255, i8 255]
@avx2_gather_d_d_0_c = private constant [16 x i8] [i8 234, i8 206, i8 58, i8 60, i8 38, i8 73, i8 91, i8 124, i8 112, i8 25, i8 123, i8 192, i8 17, i8 218, i8 187, i8 191]
@avx2_gather_d_d_0_r = private constant [16 x i8] [i8 29, i8 116, i8 226, i8 1, i8 89, i8 215, i8 253, i8 3, i8 88, i8 180, i8 75, i8 25, i8 88, i8 180, i8 75, i8 25]
@avx2_gather_d_d_0_name = private constant [18 x i8] c"avx2_gather_d_d_0\00"
@avx2_gather_d_d_1_a = private constant [16 x i8] [i8 84, i8 134, i8 118, i8 39, i8 192, i8 143, i8 31, i8 134, i8 182, i8 21, i8 66, i8 19, i8 169, i8 211, i8 101, i8 239]
@avx2_gather_d_d_1_b = private constant [16 x i8] [i8 251, i8 255, i8 255, i8 255, i8 241, i8 255, i8 255, i8 255, i8 1, i8 0, i8 0, i8 0, i8 254, i8 255, i8 255, i8 255]
@avx2_gather_d_d_1_c = private constant [16 x i8] [i8 179, i8 185, i8 156, i8 255, i8 11, i8 68, i8 39, i8 153, i8 216, i8 115, i8 112, i8 164, i8 207, i8 212, i8 24, i8 43]
@avx2_gather_d_d_1_r = private constant [16 x i8] [i8 81, i8 41, i8 15, i8 81, i8 54, i8 152, i8 249, i8 178, i8 38, i8 207, i8 240, i8 99, i8 169, i8 211, i8 101, i8 239]
@avx2_gather_d_d_1_name = private constant [18 x i8] c"avx2_gather_d_d_1\00"
@avx2_gather_d_d_all_0_a = private constant [16 x i8] [i8 74, i8 242, i8 99, i8 237, i8 42, i8 87, i8 98, i8 233, i8 139, i8 53, i8 63, i8 36, i8 144, i8 156, i8 88, i8 191]
@avx2_gather_d_d_all_0_b = private constant [16 x i8] [i8 11, i8 0, i8 0, i8 0, i8 242, i8 255, i8 255, i8 255, i8 7, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0]
@avx2_gather_d_d_all_0_c = private constant [16 x i8] [i8 59, i8 94, i8 129, i8 16, i8 212, i8 150, i8 226, i8 57, i8 80, i8 197, i8 232, i8 254, i8 0, i8 74, i8 94, i8 152]
@avx2_gather_d_d_all_0_r = private constant [16 x i8] [i8 251, i8 150, i8 5, i8 185, i8 216, i8 177, i8 249, i8 7, i8 56, i8 158, i8 129, i8 35, i8 38, i8 207, i8 240, i8 99]
@avx2_gather_d_d_all_0_name = private constant [22 x i8] c"avx2_gather_d_d_all_0\00"
@avx2_gather_d_d_all_1_a = private constant [16 x i8] [i8 116, i8 113, i8 63, i8 218, i8 118, i8 17, i8 218, i8 71, i8 113, i8 220, i8 76, i8 211, i8 37, i8 174, i8 69, i8 104]
@avx2_gather_d_d_all_1_b = private constant [16 x i8] [i8 7, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 247, i8 255, i8 255, i8 255, i8 8, i8 0, i8 0, i8 0]
@avx2_gather_d_d_all_1_c = private constant [16 x i8] [i8 219, i8 72, i8 47, i8 54, i8 28, i8 72, i8 230, i8 238, i8 177, i8 74, i8 20, i8 165, i8 194, i8 94, i8 37, i8 226]
@avx2_gather_d_d_all_1_r = private constant [16 x i8] [i8 56, i8 158, i8 129, i8 35, i8 215, i8 27, i8 7, i8 160, i8 242, i8 134, i8 100, i8 115, i8 68, i8 157, i8 132, i8 169]
@avx2_gather_d_d_all_1_name = private constant [22 x i8] c"avx2_gather_d_d_all_1\00"
@avx2_gather_d_d_256_0_a = private constant [32 x i8] [i8 29, i8 80, i8 30, i8 174, i8 43, i8 191, i8 52, i8 251, i8 176, i8 97, i8 253, i8 230, i8 122, i8 61, i8 115, i8 56, i8 56, i8 55, i8 190, i8 240, i8 65, i8 8, i8 231, i8 246, i8 183, i8 176, i8 213, i8 45, i8 117, i8 243, i8 136, i8 15]
@avx2_gather_d_d_256_0_b = private constant [32 x i8] [i8 5, i8 0, i8 0, i8 0, i8 243, i8 255, i8 255, i8 255, i8 13, i8 0, i8 0, i8 0, i8 240, i8 255, i8 255, i8 255, i8 252, i8 255, i8 255, i8 255, i8 251, i8 255, i8 255, i8 255, i8 15, i8 0, i8 0, i8 0, i8 251, i8 255, i8 255, i8 255]
@avx2_gather_d_d_256_0_c = private constant [32 x i8] [i8 77, i8 36, i8 2, i8 126, i8 31, i8 78, i8 209, i8 93, i8 82, i8 158, i8 167, i8 237, i8 192, i8 145, i8 245, i8 153, i8 241, i8 38, i8 14, i8 15, i8 126, i8 20, i8 219, i8 193, i8 73, i8 56, i8 137, i8 31, i8 101, i8 28, i8 253, i8 246]
@avx2_gather_d_d_256_0_r = private constant [32 x i8] [i8 29, i8 80, i8 30, i8 174, i8 43, i8 191, i8 52, i8 251, i8 109, i8 198, i8 49, i8 181, i8 88, i8 180, i8 75, i8 25, i8 56, i8 55, i8 190, i8 240, i8 81, i8 41, i8 15, i8 81, i8 183, i8 176, i8 213, i8 45, i8 81, i8 41, i8 15, i8 81]
@avx2_gather_d_d_256_0_name = private constant [22 x i8] c"avx2_gather_d_d_256_0\00"
@avx2_gather_d_d_256_1_a = private constant [32 x i8] [i8 106, i8 244, i8 26, i8 57, i8 4, i8 130, i8 190, i8 98, i8 133, i8 65, i8 8, i8 118, i8 17, i8 243, i8 60, i8 155, i8 64, i8 244, i8 71, i8 136, i8 168, i8 2, i8 56, i8 240, i8 48, i8 146, i8 42, i8 179, i8 188, i8 52, i8 145, i8 93]
@avx2_gather_d_d_256_1_b = private constant [32 x i8] [i8 9, i8 0, i8 0, i8 0, i8 242, i8 255, i8 255, i8 255, i8 246, i8 255, i8 255, i8 255, i8 241, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 15, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 247, i8 255, i8 255, i8 255]
@avx2_gather_d_d_256_1_c = private constant [32 x i8] [i8 143, i8 136, i8 194, i8 221, i8 28, i8 237, i8 40, i8 252, i8 66, i8 70, i8 40, i8 116, i8 220, i8 180, i8 212, i8 73, i8 5, i8 162, i8 27, i8 168, i8 127, i8 93, i8 136, i8 74, i8 213, i8 177, i8 187, i8 120, i8 164, i8 16, i8 149, i8 3]
@avx2_gather_d_d_256_1_r = private constant [32 x i8] [i8 40, i8 179, i8 172, i8 190, i8 216, i8 177, i8 249, i8 7, i8 133, i8 65, i8 8, i8 118, i8 17, i8 243, i8 60, i8 155, i8 89, i8 204, i8 231, i8 227, i8 168, i8 2, i8 56, i8 240, i8 48, i8 146, i8 42, i8 179, i8 188, i8 52, i8 145, i8 93]
@avx2_gather_d_d_256_1_name = private constant [22 x i8] c"avx2_gather_d_d_256_1\00"
@avx2_gather_d_d_256_all_0_a = private constant [32 x i8] [i8 14, i8 194, i8 167, i8 215, i8 40, i8 236, i8 54, i8 234, i8 66, i8 179, i8 213, i8 217, i8 110, i8 146, i8 67, i8 87, i8 54, i8 105, i8 225, i8 93, i8 55, i8 250, i8 194, i8 226, i8 156, i8 241, i8 208, i8 54, i8 62, i8 156, i8 35, i8 141]
@avx2_gather_d_d_256_all_0_b = private constant [32 x i8] [i8 255, i8 255, i8 255, i8 255, i8 250, i8 255, i8 255, i8 255, i8 254, i8 255, i8 255, i8 255, i8 14, i8 0, i8 0, i8 0, i8 244, i8 255, i8 255, i8 255, i8 2, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_d_d_256_all_0_c = private constant [32 x i8] [i8 27, i8 83, i8 81, i8 159, i8 9, i8 104, i8 179, i8 127, i8 251, i8 1, i8 140, i8 214, i8 67, i8 113, i8 35, i8 102, i8 85, i8 98, i8 168, i8 149, i8 197, i8 201, i8 210, i8 201, i8 19, i8 93, i8 227, i8 246, i8 172, i8 111, i8 109, i8 42]
@avx2_gather_d_d_256_all_0_r = private constant [32 x i8] [i8 89, i8 204, i8 231, i8 227, i8 178, i8 141, i8 125, i8 146, i8 8, i8 72, i8 74, i8 198, i8 49, i8 155, i8 37, i8 55, i8 76, i8 66, i8 11, i8 101, i8 70, i8 34, i8 12, i8 26, i8 251, i8 150, i8 5, i8 185, i8 116, i8 154, i8 174, i8 59]
@avx2_gather_d_d_256_all_0_name = private constant [26 x i8] c"avx2_gather_d_d_256_all_0\00"
@avx2_gather_d_d_256_all_1_a = private constant [32 x i8] [i8 228, i8 130, i8 128, i8 30, i8 246, i8 7, i8 88, i8 153, i8 115, i8 203, i8 154, i8 50, i8 12, i8 11, i8 3, i8 128, i8 243, i8 25, i8 255, i8 6, i8 253, i8 196, i8 89, i8 61, i8 33, i8 51, i8 47, i8 237, i8 228, i8 54, i8 250, i8 191]
@avx2_gather_d_d_256_all_1_b = private constant [32 x i8] [i8 4, i8 0, i8 0, i8 0, i8 241, i8 255, i8 255, i8 255, i8 243, i8 255, i8 255, i8 255, i8 11, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 14, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0]
@avx2_gather_d_d_256_all_1_c = private constant [32 x i8] [i8 239, i8 232, i8 14, i8 227, i8 120, i8 179, i8 163, i8 166, i8 131, i8 3, i8 5, i8 28, i8 39, i8 185, i8 48, i8 40, i8 159, i8 211, i8 255, i8 119, i8 34, i8 195, i8 8, i8 116, i8 63, i8 186, i8 232, i8 225, i8 187, i8 246, i8 216, i8 49]
@avx2_gather_d_d_256_all_1_r = private constant [32 x i8] [i8 85, i8 211, i8 94, i8 152, i8 54, i8 152, i8 249, i8 178, i8 22, i8 5, i8 155, i8 85, i8 251, i8 150, i8 5, i8 185, i8 109, i8 198, i8 49, i8 181, i8 49, i8 155, i8 37, i8 55, i8 149, i8 67, i8 26, i8 230, i8 56, i8 158, i8 129, i8 35]
@avx2_gather_d_d_256_all_1_name = private constant [26 x i8] c"avx2_gather_d_d_256_all_1\00"
@avx2_gather_d_q_0_a = private constant [16 x i8] [i8 102, i8 81, i8 236, i8 214, i8 62, i8 104, i8 154, i8 27, i8 255, i8 32, i8 71, i8 80, i8 248, i8 224, i8 190, i8 125]
@avx2_gather_d_q_0_b = private constant [16 x i8] [i8 6, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 241, i8 255, i8 255, i8 255]
@avx2_gather_d_q_0_c = private constant [16 x i8] [i8 121, i8 29, i8 198, i8 217, i8 92, i8 60, i8 95, i8 197, i8 106, i8 18, i8 242, i8 180, i8 68, i8 48, i8 136, i8 68]
@avx2_gather_d_q_0_r = private constant [16 x i8] [i8 153, i8 220, i8 37, i8 56, i8 109, i8 198, i8 49, i8 181, i8 255, i8 32, i8 71, i8 80, i8 248, i8 224, i8 190, i8 125]
@avx2_gather_d_q_0_name = private constant [18 x i8] c"avx2_gather_d_q_0\00"
@avx2_gather_d_q_1_a = private constant [16 x i8] [i8 97, i8 111, i8 188, i8 92, i8 16, i8 222, i8 129, i8 43, i8 17, i8 244, i8 35, i8 216, i8 231, i8 92, i8 11, i8 10]
@avx2_gather_d_q_1_b = private constant [16 x i8] [i8 247, i8 255, i8 255, i8 255, i8 15, i8 0, i8 0, i8 0, i8 250, i8 255, i8 255, i8 255, i8 244, i8 255, i8 255, i8 255]
@avx2_gather_d_q_1_c = private constant [16 x i8] [i8 237, i8 42, i8 179, i8 112, i8 60, i8 17, i8 227, i8 249, i8 226, i8 214, i8 159, i8 77, i8 121, i8 217, i8 54, i8 243]
@avx2_gather_d_q_1_r = private constant [16 x i8] [i8 92, i8 162, i8 186, i8 82, i8 218, i8 83, i8 162, i8 189, i8 220, i8 119, i8 71, i8 202, i8 80, i8 39, i8 231, i8 132]
@avx2_gather_d_q_1_name = private constant [18 x i8] c"avx2_gather_d_q_1\00"
@avx2_gather_d_q_all_0_a = private constant [16 x i8] [i8 25, i8 250, i8 145, i8 12, i8 68, i8 240, i8 181, i8 52, i8 179, i8 177, i8 183, i8 75, i8 224, i8 249, i8 79, i8 119]
@avx2_gather_d_q_all_0_b = private constant [16 x i8] [i8 250, i8 255, i8 255, i8 255, i8 7, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0]
@avx2_gather_d_q_all_0_c = private constant [16 x i8] [i8 88, i8 174, i8 170, i8 118, i8 207, i8 199, i8 114, i8 251, i8 161, i8 6, i8 213, i8 249, i8 7, i8 52, i8 131, i8 116]
@avx2_gather_d_q_all_0_r = private constant [16 x i8] [i8 76, i8 66, i8 11, i8 101, i8 249, i8 182, i8 200, i8 138, i8 49, i8 155, i8 37, i8 55, i8 88, i8 65, i8 125, i8 118]
@avx2_gather_d_q_all_0_name = private constant [22 x i8] c"avx2_gather_d_q_all_0\00"
@avx2_gather_d_q_all_1_a = private constant [16 x i8] [i8 180, i8 85, i8 137, i8 121, i8 205, i8 46, i8 54, i8 223, i8 37, i8 110, i8 190, i8 220, i8 17, i8 196, i8 139, i8 170]
@avx2_gather_d_q_all_1_b = private constant [16 x i8] [i8 9, i8 0, i8 0, i8 0, i8 244, i8 255, i8 255, i8 255, i8 250, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_d_q_all_1_c = private constant [16 x i8] [i8 124, i8 73, i8 44, i8 74, i8 58, i8 211, i8 255, i8 215, i8 60, i8 73, i8 250, i8 111, i8 11, i8 76, i8 23, i8 133]
@avx2_gather_d_q_all_1_r = private constant [16 x i8] [i8 190, i8 44, i8 153, i8 39, i8 212, i8 174, i8 35, i8 52, i8 171, i8 34, i8 220, i8 51, i8 43, i8 167, i8 75, i8 27]
@avx2_gather_d_q_all_1_name = private constant [22 x i8] c"avx2_gather_d_q_all_1\00"
@avx2_gather_d_q_256_0_a = private constant [32 x i8] [i8 118, i8 32, i8 218, i8 69, i8 182, i8 96, i8 178, i8 56, i8 84, i8 236, i8 220, i8 21, i8 118, i8 63, i8 52, i8 252, i8 202, i8 220, i8 101, i8 82, i8 195, i8 52, i8 222, i8 192, i8 218, i8 75, i8 19, i8 112, i8 107, i8 150, i8 157, i8 4]
@avx2_gather_d_q_256_0_b = private constant [16 x i8] [i8 251, i8 255, i8 255, i8 255, i8 251, i8 255, i8 255, i8 255, i8 246, i8 255, i8 255, i8 255, i8 253, i8 255, i8 255, i8 255]
@avx2_gather_d_q_256_0_c = private constant [32 x i8] [i8 15, i8 28, i8 20, i8 210, i8 182, i8 251, i8 174, i8 164, i8 125, i8 26, i8 135, i8 157, i8 179, i8 200, i8 229, i8 127, i8 190, i8 207, i8 91, i8 2, i8 81, i8 226, i8 5, i8 49, i8 125, i8 112, i8 154, i8 35, i8 47, i8 95, i8 203, i8 179]
@avx2_gather_d_q_256_0_r = private constant [32 x i8] [i8 131, i8 64, i8 232, i8 44, i8 242, i8 134, i8 100, i8 115, i8 84, i8 236, i8 220, i8 21, i8 118, i8 63, i8 52, i8 252, i8 202, i8 220, i8 101, i8 82, i8 195, i8 52, i8 222, i8 192, i8 178, i8 141, i8 125, i8 146, i8 81, i8 41, i8 15, i8 81]
@avx2_gather_d_q_256_0_name = private constant [22 x i8] c"avx2_gather_d_q_256_0\00"
@avx2_gather_d_q_256_1_a = private constant [32 x i8] [i8 37, i8 201, i8 145, i8 131, i8 54, i8 48, i8 35, i8 67, i8 178, i8 120, i8 19, i8 176, i8 249, i8 151, i8 56, i8 38, i8 217, i8 221, i8 191, i8 198, i8 166, i8 217, i8 137, i8 211, i8 114, i8 194, i8 184, i8 190, i8 247, i8 159, i8 86, i8 117]
@avx2_gather_d_q_256_1_b = private constant [16 x i8] [i8 8, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0, i8 249, i8 255, i8 255, i8 255, i8 250, i8 255, i8 255, i8 255]
@avx2_gather_d_q_256_1_c = private constant [32 x i8] [i8 143, i8 16, i8 96, i8 235, i8 215, i8 147, i8 33, i8 22, i8 23, i8 193, i8 137, i8 181, i8 218, i8 164, i8 92, i8 94, i8 246, i8 221, i8 48, i8 144, i8 245, i8 182, i8 95, i8 37, i8 220, i8 171, i8 247, i8 3, i8 152, i8 89, i8 168, i8 215]
@avx2_gather_d_q_256_1_r = private constant [32 x i8] [i8 37, i8 201, i8 145, i8 131, i8 54, i8 48, i8 35, i8 67, i8 178, i8 120, i8 19, i8 176, i8 249, i8 151, i8 56, i8 38, i8 217, i8 221, i8 191, i8 198, i8 166, i8 217, i8 137, i8 211, i8 76, i8 66, i8 11, i8 101, i8 249, i8 182, i8 200, i8 138]
@avx2_gather_d_q_256_1_name = private constant [22 x i8] c"avx2_gather_d_q_256_1\00"
@avx2_gather_d_q_256_all_0_a = private constant [32 x i8] [i8 75, i8 36, i8 204, i8 249, i8 46, i8 3, i8 75, i8 65, i8 147, i8 251, i8 95, i8 161, i8 235, i8 86, i8 44, i8 234, i8 40, i8 69, i8 220, i8 67, i8 129, i8 233, i8 46, i8 21, i8 137, i8 155, i8 142, i8 53, i8 63, i8 22, i8 123, i8 92]
@avx2_gather_d_q_256_all_0_b = private constant [16 x i8] [i8 250, i8 255, i8 255, i8 255, i8 11, i8 0, i8 0, i8 0, i8 242, i8 255, i8 255, i8 255, i8 249, i8 255, i8 255, i8 255]
@avx2_gather_d_q_256_all_0_c = private constant [32 x i8] [i8 120, i8 89, i8 143, i8 139, i8 209, i8 34, i8 50, i8 21, i8 201, i8 113, i8 145, i8 149, i8 199, i8 145, i8 162, i8 196, i8 64, i8 79, i8 106, i8 235, i8 173, i8 187, i8 248, i8 173, i8 65, i8 107, i8 204, i8 160, i8 135, i8 246, i8 194, i8 234]
@avx2_gather_d_q_256_all_0_r = private constant [32 x i8] [i8 76, i8 66, i8 11, i8 101, i8 249, i8 182, i8 200, i8 138, i8 111, i8 177, i8 109, i8 242, i8 89, i8 151, i8 140, i8 103, i8 60, i8 194, i8 242, i8 137, i8 1, i8 119, i8 77, i8 83, i8 216, i8 177, i8 249, i8 7, i8 22, i8 5, i8 155, i8 85]
@avx2_gather_d_q_256_all_0_name = private constant [26 x i8] c"avx2_gather_d_q_256_all_0\00"
@avx2_gather_d_q_256_all_1_a = private constant [32 x i8] [i8 71, i8 160, i8 210, i8 244, i8 97, i8 210, i8 118, i8 140, i8 184, i8 53, i8 247, i8 183, i8 246, i8 94, i8 3, i8 9, i8 107, i8 131, i8 85, i8 183, i8 166, i8 55, i8 111, i8 64, i8 198, i8 24, i8 155, i8 129, i8 101, i8 194, i8 184, i8 172]
@avx2_gather_d_q_256_all_1_b = private constant [16 x i8] [i8 247, i8 255, i8 255, i8 255, i8 3, i8 0, i8 0, i8 0, i8 251, i8 255, i8 255, i8 255, i8 250, i8 255, i8 255, i8 255]
@avx2_gather_d_q_256_all_1_c = private constant [32 x i8] [i8 142, i8 212, i8 129, i8 1, i8 230, i8 78, i8 215, i8 34, i8 14, i8 124, i8 12, i8 165, i8 46, i8 221, i8 209, i8 179, i8 139, i8 218, i8 33, i8 155, i8 206, i8 184, i8 127, i8 56, i8 153, i8 70, i8 183, i8 234, i8 192, i8 143, i8 117, i8 142]
@avx2_gather_d_q_256_all_1_r = private constant [32 x i8] [i8 92, i8 162, i8 186, i8 82, i8 218, i8 83, i8 162, i8 189, i8 163, i8 176, i8 145, i8 198, i8 56, i8 158, i8 129, i8 35, i8 131, i8 64, i8 232, i8 44, i8 242, i8 134, i8 100, i8 115, i8 76, i8 66, i8 11, i8 101, i8 249, i8 182, i8 200, i8 138]
@avx2_gather_d_q_256_all_1_name = private constant [26 x i8] c"avx2_gather_d_q_256_all_1\00"
@avx2_gather_d_ps_0_a = private constant [16 x i8] [i8 0, i8 0, i8 246, i8 193, i8 0, i8 224, i8 192, i8 195, i8 0, i8 128, i8 248, i8 66, i8 0, i8 64, i8 194, i8 195]
@avx2_gather_d_ps_0_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_d_ps_0_c = private constant [16 x i8] [i8 153, i8 6, i8 36, i8 204, i8 94, i8 84, i8 32, i8 90, i8 197, i8 147, i8 75, i8 164, i8 93, i8 0, i8 37, i8 115]
@avx2_gather_d_ps_0_r = private constant [16 x i8] [i8 88, i8 65, i8 125, i8 118, i8 0, i8 224, i8 192, i8 195, i8 251, i8 150, i8 5, i8 185, i8 0, i8 64, i8 194, i8 195]
@avx2_gather_d_ps_0_name = private constant [19 x i8] c"avx2_gather_d_ps_0\00"
@avx2_gather_d_ps_1_a = private constant [16 x i8] [i8 0, i8 160, i8 51, i8 67, i8 0, i8 64, i8 50, i8 195, i8 0, i8 208, i8 139, i8 67, i8 0, i8 96, i8 150, i8 195]
@avx2_gather_d_ps_1_b = private constant [16 x i8] [i8 6, i8 0, i8 0, i8 0, i8 241, i8 255, i8 255, i8 255, i8 241, i8 255, i8 255, i8 255, i8 15, i8 0, i8 0, i8 0]
@avx2_gather_d_ps_1_c = private constant [16 x i8] [i8 128, i8 154, i8 50, i8 24, i8 25, i8 3, i8 13, i8 76, i8 161, i8 122, i8 22, i8 244, i8 96, i8 168, i8 129, i8 109]
@avx2_gather_d_ps_1_r = private constant [16 x i8] [i8 0, i8 160, i8 51, i8 67, i8 0, i8 64, i8 50, i8 195, i8 54, i8 152, i8 249, i8 178, i8 0, i8 96, i8 150, i8 195]
@avx2_gather_d_ps_1_name = private constant [19 x i8] c"avx2_gather_d_ps_1\00"
@avx2_gather_d_ps_all_0_a = private constant [16 x i8] [i8 0, i8 64, i8 162, i8 195, i8 0, i8 16, i8 240, i8 67, i8 0, i8 0, i8 200, i8 195, i8 0, i8 80, i8 152, i8 67]
@avx2_gather_d_ps_all_0_b = private constant [16 x i8] [i8 254, i8 255, i8 255, i8 255, i8 246, i8 255, i8 255, i8 255, i8 246, i8 255, i8 255, i8 255, i8 12, i8 0, i8 0, i8 0]
@avx2_gather_d_ps_all_0_c = private constant [16 x i8] [i8 86, i8 120, i8 99, i8 71, i8 166, i8 174, i8 92, i8 121, i8 92, i8 159, i8 86, i8 182, i8 166, i8 196, i8 212, i8 97]
@avx2_gather_d_ps_all_0_r = private constant [16 x i8] [i8 8, i8 72, i8 74, i8 198, i8 131, i8 64, i8 232, i8 44, i8 131, i8 64, i8 232, i8 44, i8 153, i8 220, i8 37, i8 56]
@avx2_gather_d_ps_all_0_name = private constant [23 x i8] c"avx2_gather_d_ps_all_0\00"
@avx2_gather_d_ps_all_1_a = private constant [16 x i8] [i8 0, i8 0, i8 229, i8 193, i8 0, i8 64, i8 52, i8 67, i8 0, i8 224, i8 226, i8 195, i8 0, i8 16, i8 242, i8 195]
@avx2_gather_d_ps_all_1_b = private constant [16 x i8] [i8 2, i8 0, i8 0, i8 0, i8 250, i8 255, i8 255, i8 255, i8 5, i8 0, i8 0, i8 0, i8 245, i8 255, i8 255, i8 255]
@avx2_gather_d_ps_all_1_c = private constant [16 x i8] [i8 97, i8 208, i8 174, i8 139, i8 134, i8 237, i8 118, i8 174, i8 241, i8 227, i8 61, i8 132, i8 222, i8 70, i8 24, i8 9]
@avx2_gather_d_ps_all_1_r = private constant [16 x i8] [i8 70, i8 34, i8 12, i8 26, i8 178, i8 141, i8 125, i8 146, i8 182, i8 3, i8 42, i8 144, i8 249, i8 182, i8 200, i8 138]
@avx2_gather_d_ps_all_1_name = private constant [23 x i8] c"avx2_gather_d_ps_all_1\00"
@avx2_gather_d_ps_256_0_a = private constant [32 x i8] [i8 0, i8 64, i8 13, i8 195, i8 0, i8 0, i8 232, i8 65, i8 0, i8 160, i8 60, i8 195, i8 0, i8 128, i8 101, i8 194, i8 0, i8 192, i8 188, i8 194, i8 0, i8 128, i8 16, i8 67, i8 0, i8 192, i8 175, i8 195, i8 0, i8 64, i8 200, i8 66]
@avx2_gather_d_ps_256_0_b = private constant [32 x i8] [i8 251, i8 255, i8 255, i8 255, i8 245, i8 255, i8 255, i8 255, i8 252, i8 255, i8 255, i8 255, i8 248, i8 255, i8 255, i8 255, i8 242, i8 255, i8 255, i8 255, i8 252, i8 255, i8 255, i8 255, i8 13, i8 0, i8 0, i8 0, i8 250, i8 255, i8 255, i8 255]
@avx2_gather_d_ps_256_0_c = private constant [32 x i8] [i8 16, i8 3, i8 164, i8 25, i8 185, i8 68, i8 185, i8 147, i8 132, i8 193, i8 131, i8 100, i8 96, i8 184, i8 77, i8 233, i8 8, i8 68, i8 140, i8 36, i8 146, i8 144, i8 254, i8 228, i8 172, i8 220, i8 215, i8 75, i8 78, i8 61, i8 91, i8 129]
@avx2_gather_d_ps_256_0_r = private constant [32 x i8] [i8 0, i8 64, i8 13, i8 195, i8 249, i8 182, i8 200, i8 138, i8 0, i8 160, i8 60, i8 195, i8 188, i8 145, i8 164, i8 140, i8 0, i8 192, i8 188, i8 194, i8 82, i8 142, i8 86, i8 113, i8 0, i8 192, i8 175, i8 195, i8 178, i8 141, i8 125, i8 146]
@avx2_gather_d_ps_256_0_name = private constant [23 x i8] c"avx2_gather_d_ps_256_0\00"
@avx2_gather_d_ps_256_1_a = private constant [32 x i8] [i8 0, i8 96, i8 191, i8 67, i8 0, i8 96, i8 76, i8 195, i8 0, i8 128, i8 171, i8 194, i8 0, i8 160, i8 40, i8 67, i8 0, i8 176, i8 160, i8 195, i8 0, i8 224, i8 143, i8 67, i8 0, i8 240, i8 181, i8 67, i8 0, i8 32, i8 121, i8 195]
@avx2_gather_d_ps_256_1_b = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 249, i8 255, i8 255, i8 255, i8 3, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 247, i8 255, i8 255, i8 255, i8 2, i8 0, i8 0, i8 0, i8 253, i8 255, i8 255, i8 255, i8 14, i8 0, i8 0, i8 0]
@avx2_gather_d_ps_256_1_c = private constant [32 x i8] [i8 228, i8 119, i8 170, i8 43, i8 143, i8 203, i8 145, i8 10, i8 197, i8 64, i8 216, i8 163, i8 98, i8 133, i8 191, i8 169, i8 203, i8 151, i8 47, i8 121, i8 47, i8 195, i8 110, i8 193, i8 140, i8 190, i8 177, i8 20, i8 207, i8 230, i8 189, i8 39]
@avx2_gather_d_ps_256_1_r = private constant [32 x i8] [i8 0, i8 96, i8 191, i8 67, i8 0, i8 96, i8 76, i8 195, i8 215, i8 27, i8 7, i8 160, i8 153, i8 220, i8 37, i8 56, i8 0, i8 176, i8 160, i8 195, i8 70, i8 34, i8 12, i8 26, i8 0, i8 240, i8 181, i8 67, i8 0, i8 32, i8 121, i8 195]
@avx2_gather_d_ps_256_1_name = private constant [23 x i8] c"avx2_gather_d_ps_256_1\00"
@avx2_gather_d_ps_256_all_0_a = private constant [32 x i8] [i8 0, i8 128, i8 26, i8 66, i8 0, i8 208, i8 193, i8 195, i8 0, i8 240, i8 168, i8 67, i8 0, i8 0, i8 89, i8 194, i8 0, i8 96, i8 20, i8 195, i8 0, i8 208, i8 239, i8 67, i8 0, i8 192, i8 155, i8 194, i8 0, i8 0, i8 123, i8 66]
@avx2_gather_d_ps_256_all_0_b = private constant [32 x i8] [i8 241, i8 255, i8 255, i8 255, i8 250, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 252, i8 255, i8 255, i8 255, i8 245, i8 255, i8 255, i8 255, i8 8, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0]
@avx2_gather_d_ps_256_all_0_c = private constant [32 x i8] [i8 84, i8 97, i8 79, i8 136, i8 227, i8 20, i8 219, i8 214, i8 237, i8 241, i8 148, i8 49, i8 108, i8 240, i8 219, i8 129, i8 46, i8 18, i8 197, i8 164, i8 174, i8 4, i8 224, i8 43, i8 138, i8 105, i8 37, i8 39, i8 1, i8 75, i8 155, i8 111]
@avx2_gather_d_ps_256_all_0_r = private constant [32 x i8] [i8 54, i8 152, i8 249, i8 178, i8 178, i8 141, i8 125, i8 146, i8 116, i8 154, i8 174, i8 59, i8 38, i8 207, i8 240, i8 99, i8 82, i8 142, i8 86, i8 113, i8 249, i8 182, i8 200, i8 138, i8 68, i8 157, i8 132, i8 169, i8 109, i8 198, i8 49, i8 181]
@avx2_gather_d_ps_256_all_0_name = private constant [27 x i8] c"avx2_gather_d_ps_256_all_0\00"
@avx2_gather_d_ps_256_all_1_a = private constant [32 x i8] [i8 0, i8 64, i8 172, i8 194, i8 0, i8 192, i8 177, i8 67, i8 0, i8 160, i8 158, i8 195, i8 0, i8 0, i8 220, i8 66, i8 0, i8 112, i8 140, i8 67, i8 0, i8 224, i8 110, i8 67, i8 0, i8 224, i8 12, i8 67, i8 0, i8 224, i8 222, i8 67]
@avx2_gather_d_ps_256_all_1_b = private constant [32 x i8] [i8 253, i8 255, i8 255, i8 255, i8 249, i8 255, i8 255, i8 255, i8 3, i8 0, i8 0, i8 0, i8 242, i8 255, i8 255, i8 255, i8 4, i8 0, i8 0, i8 0, i8 246, i8 255, i8 255, i8 255, i8 8, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0]
@avx2_gather_d_ps_256_all_1_c = private constant [32 x i8] [i8 102, i8 96, i8 34, i8 182, i8 89, i8 235, i8 97, i8 141, i8 195, i8 137, i8 14, i8 208, i8 19, i8 52, i8 202, i8 232, i8 112, i8 107, i8 53, i8 224, i8 234, i8 161, i8 66, i8 234, i8 65, i8 180, i8 81, i8 95, i8 119, i8 86, i8 161, i8 36]
@avx2_gather_d_ps_256_all_1_r = private constant [32 x i8] [i8 249, i8 235, i8 18, i8 83, i8 235, i8 38, i8 154, i8 54, i8 215, i8 27, i8 7, i8 160, i8 216, i8 177, i8 249, i8 7, i8 85, i8 211, i8 94, i8 152, i8 131, i8 64, i8 232, i8 44, i8 68, i8 157, i8 132, i8 169, i8 163, i8 176, i8 145, i8 198]
@avx2_gather_d_ps_256_all_1_name = private constant [27 x i8] c"avx2_gather_d_ps_256_all_1\00"
@avx2_gather_d_pd_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 208, i8 103, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 88, i8 101, i8 192]
@avx2_gather_d_pd_0_b = private constant [16 x i8] [i8 247, i8 255, i8 255, i8 255, i8 245, i8 255, i8 255, i8 255, i8 9, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_d_pd_0_c = private constant [16 x i8] [i8 84, i8 110, i8 78, i8 200, i8 33, i8 75, i8 47, i8 100, i8 72, i8 155, i8 255, i8 7, i8 171, i8 229, i8 79, i8 29]
@avx2_gather_d_pd_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 208, i8 103, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 88, i8 101, i8 192]
@avx2_gather_d_pd_0_name = private constant [19 x i8] c"avx2_gather_d_pd_0\00"
@avx2_gather_d_pd_1_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 86, i8 116, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 146, i8 126, i8 64]
@avx2_gather_d_pd_1_b = private constant [16 x i8] [i8 241, i8 255, i8 255, i8 255, i8 250, i8 255, i8 255, i8 255, i8 4, i8 0, i8 0, i8 0, i8 246, i8 255, i8 255, i8 255]
@avx2_gather_d_pd_1_c = private constant [16 x i8] [i8 190, i8 167, i8 115, i8 235, i8 31, i8 72, i8 157, i8 126, i8 211, i8 250, i8 113, i8 157, i8 54, i8 73, i8 93, i8 40]
@avx2_gather_d_pd_1_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 86, i8 116, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 146, i8 126, i8 64]
@avx2_gather_d_pd_1_name = private constant [19 x i8] c"avx2_gather_d_pd_1\00"
@avx2_gather_d_pd_all_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 228, i8 120, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 20, i8 125, i8 192]
@avx2_gather_d_pd_all_0_b = private constant [16 x i8] [i8 251, i8 255, i8 255, i8 255, i8 10, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_d_pd_all_0_c = private constant [16 x i8] [i8 29, i8 177, i8 157, i8 13, i8 85, i8 176, i8 12, i8 49, i8 24, i8 107, i8 240, i8 157, i8 120, i8 240, i8 132, i8 66]
@avx2_gather_d_pd_all_0_r = private constant [16 x i8] [i8 131, i8 64, i8 232, i8 44, i8 242, i8 134, i8 100, i8 115, i8 132, i8 122, i8 199, i8 64, i8 41, i8 251, i8 84, i8 255]
@avx2_gather_d_pd_all_0_name = private constant [23 x i8] c"avx2_gather_d_pd_all_0\00"
@avx2_gather_d_pd_all_1_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 128, i8 56, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 106, i8 192]
@avx2_gather_d_pd_all_1_b = private constant [16 x i8] [i8 252, i8 255, i8 255, i8 255, i8 240, i8 255, i8 255, i8 255, i8 4, i8 0, i8 0, i8 0, i8 244, i8 255, i8 255, i8 255]
@avx2_gather_d_pd_all_1_c = private constant [16 x i8] [i8 43, i8 220, i8 81, i8 31, i8 117, i8 18, i8 254, i8 46, i8 119, i8 147, i8 186, i8 237, i8 123, i8 195, i8 238, i8 52]
@avx2_gather_d_pd_all_1_r = private constant [16 x i8] [i8 188, i8 145, i8 164, i8 140, i8 235, i8 38, i8 154, i8 54, i8 82, i8 235, i8 132, i8 79, i8 146, i8 60, i8 166, i8 79]
@avx2_gather_d_pd_all_1_name = private constant [23 x i8] c"avx2_gather_d_pd_all_1\00"
@avx2_gather_d_pd_256_0_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 216, i8 119, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 70, i8 112, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 48, i8 77, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 152, i8 83, i8 64]
@avx2_gather_d_pd_256_0_b = private constant [16 x i8] [i8 253, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 253, i8 255, i8 255, i8 255]
@avx2_gather_d_pd_256_0_c = private constant [32 x i8] [i8 72, i8 218, i8 89, i8 26, i8 249, i8 234, i8 183, i8 72, i8 167, i8 127, i8 243, i8 98, i8 142, i8 11, i8 48, i8 225, i8 157, i8 25, i8 240, i8 145, i8 98, i8 117, i8 215, i8 253, i8 131, i8 23, i8 103, i8 141, i8 135, i8 138, i8 170, i8 79]
@avx2_gather_d_pd_256_0_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 216, i8 119, i8 192, i8 116, i8 154, i8 174, i8 59, i8 38, i8 207, i8 240, i8 99, i8 70, i8 34, i8 12, i8 26, i8 215, i8 27, i8 7, i8 160, i8 0, i8 0, i8 0, i8 0, i8 0, i8 152, i8 83, i8 64]
@avx2_gather_d_pd_256_0_name = private constant [23 x i8] c"avx2_gather_d_pd_256_0\00"
@avx2_gather_d_pd_256_1_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 36, i8 104, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 118, i8 125, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 208, i8 79, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 54, i8 126, i8 64]
@avx2_gather_d_pd_256_1_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 250, i8 255, i8 255, i8 255, i8 240, i8 255, i8 255, i8 255]
@avx2_gather_d_pd_256_1_c = private constant [32 x i8] [i8 118, i8 9, i8 126, i8 160, i8 240, i8 220, i8 171, i8 79, i8 172, i8 201, i8 69, i8 213, i8 170, i8 232, i8 205, i8 139, i8 164, i8 57, i8 192, i8 251, i8 74, i8 33, i8 155, i8 246, i8 16, i8 146, i8 68, i8 243, i8 50, i8 91, i8 170, i8 71]
@avx2_gather_d_pd_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 36, i8 104, i8 192, i8 49, i8 155, i8 37, i8 55, i8 88, i8 65, i8 125, i8 118, i8 76, i8 66, i8 11, i8 101, i8 249, i8 182, i8 200, i8 138, i8 0, i8 0, i8 0, i8 0, i8 0, i8 54, i8 126, i8 64]
@avx2_gather_d_pd_256_1_name = private constant [23 x i8] c"avx2_gather_d_pd_256_1\00"
@avx2_gather_d_pd_256_all_0_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 70, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 168, i8 82, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 96, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 190, i8 126, i8 64]
@avx2_gather_d_pd_256_all_0_b = private constant [16 x i8] [i8 248, i8 255, i8 255, i8 255, i8 6, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0]
@avx2_gather_d_pd_256_all_0_c = private constant [32 x i8] [i8 91, i8 27, i8 9, i8 237, i8 175, i8 226, i8 4, i8 12, i8 33, i8 133, i8 82, i8 141, i8 42, i8 147, i8 94, i8 255, i8 30, i8 196, i8 223, i8 72, i8 7, i8 180, i8 20, i8 180, i8 245, i8 34, i8 0, i8 223, i8 80, i8 76, i8 156, i8 234]
@avx2_gather_d_pd_256_all_0_r = private constant [32 x i8] [i8 88, i8 180, i8 75, i8 25, i8 54, i8 152, i8 249, i8 178, i8 153, i8 220, i8 37, i8 56, i8 109, i8 198, i8 49, i8 181, i8 85, i8 211, i8 94, i8 152, i8 182, i8 3, i8 42, i8 144, i8 111, i8 177, i8 109, i8 242, i8 89, i8 151, i8 140, i8 103]
@avx2_gather_d_pd_256_all_0_name = private constant [27 x i8] c"avx2_gather_d_pd_256_all_0\00"
@avx2_gather_d_pd_256_all_1_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 248, i8 119, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 146, i8 116, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 130, i8 117, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 80, i8 70, i8 64]
@avx2_gather_d_pd_256_all_1_b = private constant [16 x i8] [i8 252, i8 255, i8 255, i8 255, i8 11, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 254, i8 255, i8 255, i8 255]
@avx2_gather_d_pd_256_all_1_c = private constant [32 x i8] [i8 185, i8 64, i8 6, i8 145, i8 108, i8 36, i8 238, i8 100, i8 232, i8 186, i8 4, i8 164, i8 217, i8 236, i8 246, i8 64, i8 170, i8 6, i8 92, i8 34, i8 129, i8 160, i8 232, i8 248, i8 174, i8 135, i8 28, i8 129, i8 129, i8 88, i8 91, i8 235]
@avx2_gather_d_pd_256_all_1_r = private constant [32 x i8] [i8 188, i8 145, i8 164, i8 140, i8 235, i8 38, i8 154, i8 54, i8 111, i8 177, i8 109, i8 242, i8 89, i8 151, i8 140, i8 103, i8 149, i8 67, i8 26, i8 230, i8 251, i8 150, i8 5, i8 185, i8 82, i8 142, i8 86, i8 113, i8 249, i8 235, i8 18, i8 83]
@avx2_gather_d_pd_256_all_1_name = private constant [27 x i8] c"avx2_gather_d_pd_256_all_1\00"
@avx2_gather_q_d_0_a = private constant [16 x i8] [i8 148, i8 166, i8 204, i8 33, i8 180, i8 144, i8 247, i8 20, i8 175, i8 223, i8 4, i8 126, i8 198, i8 53, i8 207, i8 82]
@avx2_gather_q_d_0_b = private constant [16 x i8] [i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_d_0_c = private constant [16 x i8] [i8 216, i8 97, i8 7, i8 231, i8 171, i8 235, i8 21, i8 167, i8 179, i8 104, i8 221, i8 108, i8 48, i8 53, i8 251, i8 75]
@avx2_gather_q_d_0_r = private constant [16 x i8] [i8 182, i8 3, i8 42, i8 144, i8 215, i8 27, i8 7, i8 160, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_d_0_name = private constant [18 x i8] c"avx2_gather_q_d_0\00"
@avx2_gather_q_d_1_a = private constant [16 x i8] [i8 23, i8 179, i8 190, i8 149, i8 76, i8 109, i8 207, i8 146, i8 190, i8 225, i8 126, i8 183, i8 44, i8 191, i8 209, i8 116]
@avx2_gather_q_d_1_b = private constant [16 x i8] [i8 245, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_d_1_c = private constant [16 x i8] [i8 136, i8 178, i8 206, i8 117, i8 90, i8 72, i8 177, i8 70, i8 132, i8 245, i8 6, i8 185, i8 93, i8 130, i8 69, i8 82]
@avx2_gather_q_d_1_r = private constant [16 x i8] [i8 23, i8 179, i8 190, i8 149, i8 76, i8 109, i8 207, i8 146, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_d_1_name = private constant [18 x i8] c"avx2_gather_q_d_1\00"
@avx2_gather_q_d_all_0_a = private constant [16 x i8] [i8 99, i8 230, i8 165, i8 94, i8 237, i8 33, i8 227, i8 86, i8 93, i8 48, i8 218, i8 207, i8 144, i8 186, i8 57, i8 63]
@avx2_gather_q_d_all_0_b = private constant [16 x i8] [i8 12, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_d_all_0_c = private constant [16 x i8] [i8 120, i8 252, i8 140, i8 207, i8 116, i8 177, i8 17, i8 59, i8 153, i8 106, i8 186, i8 80, i8 108, i8 180, i8 88, i8 105]
@avx2_gather_q_d_all_0_r = private constant [16 x i8] [i8 153, i8 220, i8 37, i8 56, i8 153, i8 220, i8 37, i8 56, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_d_all_0_name = private constant [22 x i8] c"avx2_gather_q_d_all_0\00"
@avx2_gather_q_d_all_1_a = private constant [16 x i8] [i8 135, i8 211, i8 137, i8 216, i8 232, i8 235, i8 92, i8 190, i8 178, i8 254, i8 116, i8 89, i8 238, i8 12, i8 194, i8 31]
@avx2_gather_q_d_all_1_b = private constant [16 x i8] [i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_d_all_1_c = private constant [16 x i8] [i8 51, i8 234, i8 50, i8 134, i8 28, i8 224, i8 174, i8 141, i8 251, i8 200, i8 36, i8 18, i8 67, i8 30, i8 150, i8 29]
@avx2_gather_q_d_all_1_r = private constant [16 x i8] [i8 215, i8 27, i8 7, i8 160, i8 88, i8 65, i8 125, i8 118, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_d_all_1_name = private constant [22 x i8] c"avx2_gather_q_d_all_1\00"
@avx2_gather_q_d_256_0_a = private constant [16 x i8] [i8 182, i8 253, i8 6, i8 25, i8 174, i8 37, i8 11, i8 144, i8 98, i8 98, i8 8, i8 34, i8 52, i8 174, i8 25, i8 55]
@avx2_gather_q_d_256_0_b = private constant [32 x i8] [i8 241, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_d_256_0_c = private constant [16 x i8] [i8 129, i8 100, i8 34, i8 197, i8 75, i8 224, i8 158, i8 237, i8 207, i8 190, i8 173, i8 236, i8 87, i8 24, i8 85, i8 190]
@avx2_gather_q_d_256_0_r = private constant [16 x i8] [i8 54, i8 152, i8 249, i8 178, i8 116, i8 154, i8 174, i8 59, i8 251, i8 150, i8 5, i8 185, i8 163, i8 176, i8 145, i8 198]
@avx2_gather_q_d_256_0_name = private constant [22 x i8] c"avx2_gather_q_d_256_0\00"
@avx2_gather_q_d_256_1_a = private constant [16 x i8] [i8 221, i8 3, i8 170, i8 131, i8 123, i8 152, i8 4, i8 187, i8 233, i8 30, i8 55, i8 221, i8 68, i8 48, i8 214, i8 128]
@avx2_gather_q_d_256_1_b = private constant [32 x i8] [i8 6, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 251, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 9, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 249, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_d_256_1_c = private constant [16 x i8] [i8 144, i8 113, i8 12, i8 88, i8 189, i8 253, i8 248, i8 146, i8 206, i8 148, i8 48, i8 100, i8 211, i8 176, i8 244, i8 80]
@avx2_gather_q_d_256_1_r = private constant [16 x i8] [i8 221, i8 3, i8 170, i8 131, i8 81, i8 41, i8 15, i8 81, i8 233, i8 30, i8 55, i8 221, i8 68, i8 48, i8 214, i8 128]
@avx2_gather_q_d_256_1_name = private constant [22 x i8] c"avx2_gather_q_d_256_1\00"
@avx2_gather_q_d_256_all_0_a = private constant [16 x i8] [i8 250, i8 81, i8 175, i8 26, i8 35, i8 104, i8 42, i8 79, i8 208, i8 21, i8 132, i8 248, i8 165, i8 152, i8 138, i8 53]
@avx2_gather_q_d_256_all_0_b = private constant [32 x i8] [i8 251, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 252, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_d_256_all_0_c = private constant [16 x i8] [i8 34, i8 107, i8 247, i8 80, i8 176, i8 170, i8 213, i8 150, i8 223, i8 20, i8 240, i8 138, i8 25, i8 228, i8 90, i8 87]
@avx2_gather_q_d_256_all_0_r = private constant [16 x i8] [i8 81, i8 41, i8 15, i8 81, i8 116, i8 154, i8 174, i8 59, i8 109, i8 198, i8 49, i8 181, i8 82, i8 142, i8 86, i8 113]
@avx2_gather_q_d_256_all_0_name = private constant [26 x i8] c"avx2_gather_q_d_256_all_0\00"
@avx2_gather_q_d_256_all_1_a = private constant [16 x i8] [i8 250, i8 214, i8 17, i8 126, i8 173, i8 116, i8 155, i8 1, i8 3, i8 101, i8 140, i8 180, i8 129, i8 229, i8 13, i8 50]
@avx2_gather_q_d_256_all_1_b = private constant [32 x i8] [i8 241, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 252, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 246, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 253, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_d_256_all_1_c = private constant [16 x i8] [i8 244, i8 133, i8 180, i8 42, i8 26, i8 135, i8 196, i8 149, i8 174, i8 123, i8 148, i8 229, i8 205, i8 109, i8 37, i8 176]
@avx2_gather_q_d_256_all_1_r = private constant [16 x i8] [i8 54, i8 152, i8 249, i8 178, i8 82, i8 142, i8 86, i8 113, i8 131, i8 64, i8 232, i8 44, i8 249, i8 235, i8 18, i8 83]
@avx2_gather_q_d_256_all_1_name = private constant [26 x i8] c"avx2_gather_q_d_256_all_1\00"
@avx2_gather_q_q_0_a = private constant [16 x i8] [i8 4, i8 26, i8 69, i8 80, i8 209, i8 16, i8 68, i8 69, i8 197, i8 233, i8 52, i8 168, i8 149, i8 155, i8 139, i8 10]
@avx2_gather_q_q_0_b = private constant [16 x i8] [i8 240, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 242, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_q_0_c = private constant [16 x i8] [i8 202, i8 201, i8 91, i8 107, i8 33, i8 45, i8 21, i8 135, i8 178, i8 14, i8 126, i8 92, i8 208, i8 238, i8 247, i8 191]
@avx2_gather_q_q_0_r = private constant [16 x i8] [i8 82, i8 235, i8 132, i8 79, i8 146, i8 60, i8 166, i8 79, i8 60, i8 194, i8 242, i8 137, i8 1, i8 119, i8 77, i8 83]
@avx2_gather_q_q_0_name = private constant [18 x i8] c"avx2_gather_q_q_0\00"
@avx2_gather_q_q_1_a = private constant [16 x i8] [i8 124, i8 204, i8 51, i8 197, i8 174, i8 170, i8 248, i8 68, i8 122, i8 5, i8 238, i8 85, i8 242, i8 188, i8 160, i8 114]
@avx2_gather_q_q_1_b = private constant [16 x i8] [i8 250, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 4, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_q_1_c = private constant [16 x i8] [i8 104, i8 255, i8 243, i8 237, i8 184, i8 200, i8 203, i8 206, i8 1, i8 168, i8 226, i8 8, i8 163, i8 76, i8 225, i8 172]
@avx2_gather_q_q_1_r = private constant [16 x i8] [i8 76, i8 66, i8 11, i8 101, i8 249, i8 182, i8 200, i8 138, i8 68, i8 157, i8 132, i8 169, i8 40, i8 179, i8 172, i8 190]
@avx2_gather_q_q_1_name = private constant [18 x i8] c"avx2_gather_q_q_1\00"
@avx2_gather_q_q_all_0_a = private constant [16 x i8] [i8 113, i8 44, i8 192, i8 28, i8 255, i8 160, i8 68, i8 127, i8 6, i8 95, i8 227, i8 31, i8 247, i8 127, i8 115, i8 234]
@avx2_gather_q_q_all_0_b = private constant [16 x i8] [i8 253, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 250, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_q_all_0_c = private constant [16 x i8] [i8 104, i8 86, i8 20, i8 130, i8 29, i8 9, i8 65, i8 44, i8 3, i8 232, i8 126, i8 15, i8 218, i8 169, i8 6, i8 54]
@avx2_gather_q_q_all_0_r = private constant [16 x i8] [i8 178, i8 141, i8 125, i8 146, i8 81, i8 41, i8 15, i8 81, i8 76, i8 66, i8 11, i8 101, i8 249, i8 182, i8 200, i8 138]
@avx2_gather_q_q_all_0_name = private constant [22 x i8] c"avx2_gather_q_q_all_0\00"
@avx2_gather_q_q_all_1_a = private constant [16 x i8] [i8 36, i8 185, i8 155, i8 151, i8 102, i8 244, i8 117, i8 17, i8 183, i8 153, i8 61, i8 133, i8 124, i8 29, i8 135, i8 95]
@avx2_gather_q_q_all_1_b = private constant [16 x i8] [i8 240, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 9, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_q_all_1_c = private constant [16 x i8] [i8 66, i8 14, i8 175, i8 178, i8 141, i8 44, i8 61, i8 121, i8 196, i8 101, i8 79, i8 189, i8 243, i8 136, i8 56, i8 136]
@avx2_gather_q_q_all_1_r = private constant [16 x i8] [i8 82, i8 235, i8 132, i8 79, i8 146, i8 60, i8 166, i8 79, i8 190, i8 44, i8 153, i8 39, i8 212, i8 174, i8 35, i8 52]
@avx2_gather_q_q_all_1_name = private constant [22 x i8] c"avx2_gather_q_q_all_1\00"
@avx2_gather_q_q_256_0_a = private constant [32 x i8] [i8 24, i8 190, i8 111, i8 217, i8 125, i8 83, i8 38, i8 252, i8 73, i8 202, i8 248, i8 93, i8 128, i8 135, i8 52, i8 196, i8 153, i8 182, i8 27, i8 15, i8 39, i8 241, i8 248, i8 231, i8 61, i8 113, i8 132, i8 51, i8 140, i8 107, i8 35, i8 186]
@avx2_gather_q_q_256_0_b = private constant [32 x i8] [i8 252, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 249, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 11, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 243, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_q_256_0_c = private constant [32 x i8] [i8 115, i8 146, i8 11, i8 14, i8 238, i8 113, i8 160, i8 104, i8 211, i8 207, i8 70, i8 20, i8 4, i8 234, i8 165, i8 176, i8 136, i8 38, i8 197, i8 199, i8 146, i8 97, i8 180, i8 179, i8 254, i8 89, i8 83, i8 213, i8 39, i8 238, i8 117, i8 48]
@avx2_gather_q_q_256_0_r = private constant [32 x i8] [i8 24, i8 190, i8 111, i8 217, i8 125, i8 83, i8 38, i8 252, i8 216, i8 177, i8 249, i8 7, i8 22, i8 5, i8 155, i8 85, i8 111, i8 177, i8 109, i8 242, i8 89, i8 151, i8 140, i8 103, i8 61, i8 113, i8 132, i8 51, i8 140, i8 107, i8 35, i8 186]
@avx2_gather_q_q_256_0_name = private constant [22 x i8] c"avx2_gather_q_q_256_0\00"
@avx2_gather_q_q_256_1_a = private constant [32 x i8] [i8 222, i8 101, i8 222, i8 159, i8 106, i8 112, i8 114, i8 42, i8 64, i8 226, i8 89, i8 254, i8 162, i8 35, i8 14, i8 122, i8 143, i8 21, i8 204, i8 10, i8 234, i8 131, i8 233, i8 180, i8 245, i8 198, i8 197, i8 100, i8 231, i8 208, i8 211, i8 244]
@avx2_gather_q_q_256_1_b = private constant [32 x i8] [i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 253, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_q_256_1_c = private constant [32 x i8] [i8 60, i8 237, i8 67, i8 27, i8 170, i8 113, i8 42, i8 210, i8 102, i8 206, i8 50, i8 24, i8 42, i8 13, i8 13, i8 173, i8 46, i8 233, i8 122, i8 106, i8 30, i8 150, i8 252, i8 252, i8 187, i8 31, i8 228, i8 85, i8 28, i8 164, i8 197, i8 216]
@avx2_gather_q_q_256_1_r = private constant [32 x i8] [i8 100, i8 70, i8 203, i8 133, i8 243, i8 53, i8 44, i8 121, i8 85, i8 211, i8 94, i8 152, i8 182, i8 3, i8 42, i8 144, i8 68, i8 157, i8 132, i8 169, i8 40, i8 179, i8 172, i8 190, i8 178, i8 141, i8 125, i8 146, i8 81, i8 41, i8 15, i8 81]
@avx2_gather_q_q_256_1_name = private constant [22 x i8] c"avx2_gather_q_q_256_1\00"
@avx2_gather_q_q_256_all_0_a = private constant [32 x i8] [i8 95, i8 186, i8 98, i8 197, i8 217, i8 108, i8 254, i8 27, i8 81, i8 216, i8 163, i8 30, i8 194, i8 251, i8 190, i8 148, i8 226, i8 203, i8 232, i8 54, i8 81, i8 29, i8 99, i8 155, i8 100, i8 29, i8 188, i8 52, i8 0, i8 64, i8 167, i8 157]
@avx2_gather_q_q_256_all_0_b = private constant [32 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_q_256_all_0_c = private constant [32 x i8] [i8 216, i8 232, i8 246, i8 249, i8 33, i8 243, i8 168, i8 255, i8 83, i8 163, i8 63, i8 29, i8 213, i8 212, i8 214, i8 43, i8 137, i8 105, i8 140, i8 89, i8 212, i8 247, i8 170, i8 237, i8 181, i8 22, i8 83, i8 2, i8 62, i8 248, i8 173, i8 118]
@avx2_gather_q_q_256_all_0_r = private constant [32 x i8] [i8 220, i8 119, i8 71, i8 202, i8 80, i8 39, i8 231, i8 132, i8 220, i8 119, i8 71, i8 202, i8 80, i8 39, i8 231, i8 132, i8 144, i8 251, i8 161, i8 77, i8 105, i8 227, i8 68, i8 8, i8 49, i8 155, i8 37, i8 55, i8 88, i8 65, i8 125, i8 118]
@avx2_gather_q_q_256_all_0_name = private constant [26 x i8] c"avx2_gather_q_q_256_all_0\00"
@avx2_gather_q_q_256_all_1_a = private constant [32 x i8] [i8 183, i8 154, i8 234, i8 37, i8 208, i8 123, i8 195, i8 143, i8 218, i8 124, i8 167, i8 24, i8 149, i8 200, i8 98, i8 107, i8 180, i8 216, i8 56, i8 194, i8 80, i8 216, i8 136, i8 197, i8 85, i8 92, i8 125, i8 63, i8 69, i8 70, i8 125, i8 80]
@avx2_gather_q_q_256_all_1_b = private constant [32 x i8] [i8 250, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 10, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 254, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_q_256_all_1_c = private constant [32 x i8] [i8 145, i8 26, i8 86, i8 20, i8 204, i8 172, i8 190, i8 47, i8 82, i8 238, i8 119, i8 63, i8 216, i8 75, i8 133, i8 104, i8 166, i8 1, i8 189, i8 139, i8 151, i8 32, i8 236, i8 229, i8 74, i8 102, i8 223, i8 71, i8 12, i8 177, i8 111, i8 53]
@avx2_gather_q_q_256_all_1_r = private constant [32 x i8] [i8 76, i8 66, i8 11, i8 101, i8 249, i8 182, i8 200, i8 138, i8 132, i8 122, i8 199, i8 64, i8 41, i8 251, i8 84, i8 255, i8 132, i8 122, i8 199, i8 64, i8 41, i8 251, i8 84, i8 255, i8 82, i8 142, i8 86, i8 113, i8 249, i8 235, i8 18, i8 83]
@avx2_gather_q_q_256_all_1_name = private constant [26 x i8] c"avx2_gather_q_q_256_all_1\00"
@avx2_gather_q_ps_0_a = private constant [16 x i8] [i8 0, i8 144, i8 179, i8 195, i8 0, i8 0, i8 93, i8 195, i8 0, i8 128, i8 113, i8 194, i8 0, i8 48, i8 237, i8 67]
@avx2_gather_q_ps_0_b = private constant [16 x i8] [i8 252, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 245, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_ps_0_c = private constant [16 x i8] [i8 221, i8 22, i8 127, i8 122, i8 33, i8 108, i8 39, i8 146, i8 81, i8 137, i8 238, i8 87, i8 248, i8 104, i8 96, i8 85]
@avx2_gather_q_ps_0_r = private constant [16 x i8] [i8 0, i8 144, i8 179, i8 195, i8 249, i8 182, i8 200, i8 138, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_ps_0_name = private constant [19 x i8] c"avx2_gather_q_ps_0\00"
@avx2_gather_q_ps_1_a = private constant [16 x i8] [i8 0, i8 96, i8 74, i8 195, i8 0, i8 0, i8 79, i8 195, i8 0, i8 64, i8 216, i8 195, i8 0, i8 64, i8 205, i8 195]
@avx2_gather_q_ps_1_b = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 244, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_ps_1_c = private constant [16 x i8] [i8 101, i8 47, i8 170, i8 197, i8 191, i8 93, i8 30, i8 164, i8 69, i8 84, i8 14, i8 182, i8 55, i8 61, i8 74, i8 214]
@avx2_gather_q_ps_1_r = private constant [16 x i8] [i8 116, i8 154, i8 174, i8 59, i8 76, i8 66, i8 11, i8 101, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_ps_1_name = private constant [19 x i8] c"avx2_gather_q_ps_1\00"
@avx2_gather_q_ps_all_0_a = private constant [16 x i8] [i8 0, i8 48, i8 182, i8 67, i8 0, i8 128, i8 181, i8 195, i8 0, i8 160, i8 166, i8 67, i8 0, i8 176, i8 197, i8 195]
@avx2_gather_q_ps_all_0_b = private constant [16 x i8] [i8 249, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 245, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_ps_all_0_c = private constant [16 x i8] [i8 231, i8 166, i8 12, i8 143, i8 172, i8 158, i8 179, i8 210, i8 255, i8 43, i8 170, i8 48, i8 80, i8 242, i8 92, i8 237]
@avx2_gather_q_ps_all_0_r = private constant [16 x i8] [i8 235, i8 38, i8 154, i8 54, i8 249, i8 182, i8 200, i8 138, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_ps_all_0_name = private constant [23 x i8] c"avx2_gather_q_ps_all_0\00"
@avx2_gather_q_ps_all_1_a = private constant [16 x i8] [i8 0, i8 0, i8 106, i8 194, i8 0, i8 0, i8 188, i8 194, i8 0, i8 128, i8 239, i8 66, i8 0, i8 128, i8 27, i8 67]
@avx2_gather_q_ps_all_1_b = private constant [16 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 241, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_ps_all_1_c = private constant [16 x i8] [i8 166, i8 10, i8 214, i8 34, i8 46, i8 54, i8 203, i8 83, i8 214, i8 104, i8 35, i8 73, i8 155, i8 27, i8 143, i8 57]
@avx2_gather_q_ps_all_1_r = private constant [16 x i8] [i8 88, i8 65, i8 125, i8 118, i8 54, i8 152, i8 249, i8 178, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_ps_all_1_name = private constant [23 x i8] c"avx2_gather_q_ps_all_1\00"
@avx2_gather_q_ps_256_0_a = private constant [16 x i8] [i8 0, i8 192, i8 228, i8 66, i8 0, i8 0, i8 227, i8 67, i8 0, i8 224, i8 82, i8 67, i8 0, i8 0, i8 172, i8 192]
@avx2_gather_q_ps_256_0_b = private constant [32 x i8] [i8 14, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 252, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 10, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_ps_256_0_c = private constant [16 x i8] [i8 36, i8 163, i8 105, i8 202, i8 40, i8 124, i8 249, i8 174, i8 141, i8 225, i8 186, i8 46, i8 113, i8 111, i8 229, i8 169]
@avx2_gather_q_ps_256_0_r = private constant [16 x i8] [i8 49, i8 155, i8 37, i8 55, i8 82, i8 142, i8 86, i8 113, i8 0, i8 224, i8 82, i8 67, i8 68, i8 157, i8 132, i8 169]
@avx2_gather_q_ps_256_0_name = private constant [23 x i8] c"avx2_gather_q_ps_256_0\00"
@avx2_gather_q_ps_256_1_a = private constant [16 x i8] [i8 0, i8 0, i8 147, i8 195, i8 0, i8 160, i8 198, i8 195, i8 0, i8 112, i8 146, i8 67, i8 0, i8 64, i8 127, i8 67]
@avx2_gather_q_ps_256_1_b = private constant [32 x i8] [i8 12, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 242, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_ps_256_1_c = private constant [16 x i8] [i8 77, i8 242, i8 231, i8 143, i8 27, i8 102, i8 254, i8 3, i8 116, i8 160, i8 53, i8 55, i8 94, i8 225, i8 185, i8 214]
@avx2_gather_q_ps_256_1_r = private constant [16 x i8] [i8 153, i8 220, i8 37, i8 56, i8 0, i8 160, i8 198, i8 195, i8 0, i8 112, i8 146, i8 67, i8 216, i8 177, i8 249, i8 7]
@avx2_gather_q_ps_256_1_name = private constant [23 x i8] c"avx2_gather_q_ps_256_1\00"
@avx2_gather_q_ps_256_all_0_a = private constant [16 x i8] [i8 0, i8 32, i8 128, i8 67, i8 0, i8 128, i8 174, i8 195, i8 0, i8 240, i8 241, i8 67, i8 0, i8 0, i8 21, i8 195]
@avx2_gather_q_ps_256_all_0_b = private constant [32 x i8] [i8 15, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 249, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 11, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 251, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_ps_256_all_0_c = private constant [16 x i8] [i8 139, i8 61, i8 152, i8 53, i8 148, i8 180, i8 243, i8 252, i8 80, i8 119, i8 133, i8 88, i8 63, i8 77, i8 166, i8 58]
@avx2_gather_q_ps_256_all_0_r = private constant [16 x i8] [i8 88, i8 65, i8 125, i8 118, i8 235, i8 38, i8 154, i8 54, i8 251, i8 150, i8 5, i8 185, i8 81, i8 41, i8 15, i8 81]
@avx2_gather_q_ps_256_all_0_name = private constant [27 x i8] c"avx2_gather_q_ps_256_all_0\00"
@avx2_gather_q_ps_256_all_1_a = private constant [16 x i8] [i8 0, i8 0, i8 46, i8 194, i8 0, i8 80, i8 191, i8 67, i8 0, i8 0, i8 142, i8 194, i8 0, i8 64, i8 124, i8 195]
@avx2_gather_q_ps_256_all_1_b = private constant [32 x i8] [i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 244, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 242, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 11, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_ps_256_all_1_c = private constant [16 x i8] [i8 198, i8 167, i8 83, i8 15, i8 230, i8 58, i8 174, i8 4, i8 167, i8 95, i8 88, i8 226, i8 100, i8 1, i8 190, i8 114]
@avx2_gather_q_ps_256_all_1_r = private constant [16 x i8] [i8 68, i8 157, i8 132, i8 169, i8 76, i8 66, i8 11, i8 101, i8 216, i8 177, i8 249, i8 7, i8 251, i8 150, i8 5, i8 185]
@avx2_gather_q_ps_256_all_1_name = private constant [27 x i8] c"avx2_gather_q_ps_256_all_1\00"
@avx2_gather_q_pd_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 240, i8 91, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 216, i8 101, i8 192]
@avx2_gather_q_pd_0_b = private constant [16 x i8] [i8 248, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 244, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_pd_0_c = private constant [16 x i8] [i8 209, i8 161, i8 247, i8 203, i8 84, i8 146, i8 230, i8 86, i8 182, i8 169, i8 192, i8 242, i8 70, i8 204, i8 153, i8 141]
@avx2_gather_q_pd_0_r = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 240, i8 91, i8 192, i8 171, i8 34, i8 220, i8 51, i8 43, i8 167, i8 75, i8 27]
@avx2_gather_q_pd_0_name = private constant [19 x i8] c"avx2_gather_q_pd_0\00"
@avx2_gather_q_pd_1_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 252, i8 113, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 60, i8 100, i8 192]
@avx2_gather_q_pd_1_b = private constant [16 x i8] [i8 245, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 241, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_pd_1_c = private constant [16 x i8] [i8 60, i8 49, i8 206, i8 16, i8 254, i8 90, i8 140, i8 191, i8 169, i8 181, i8 77, i8 116, i8 77, i8 247, i8 92, i8 124]
@avx2_gather_q_pd_1_r = private constant [16 x i8] [i8 101, i8 129, i8 129, i8 176, i8 88, i8 168, i8 106, i8 10, i8 0, i8 0, i8 0, i8 0, i8 0, i8 60, i8 100, i8 192]
@avx2_gather_q_pd_1_name = private constant [19 x i8] c"avx2_gather_q_pd_1\00"
@avx2_gather_q_pd_all_0_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 176, i8 68, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 126, i8 121, i8 64]
@avx2_gather_q_pd_all_0_b = private constant [16 x i8] [i8 12, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_pd_all_0_c = private constant [16 x i8] [i8 12, i8 58, i8 50, i8 242, i8 148, i8 1, i8 38, i8 201, i8 222, i8 48, i8 189, i8 166, i8 51, i8 221, i8 99, i8 248]
@avx2_gather_q_pd_all_0_r = private constant [16 x i8] [i8 144, i8 251, i8 161, i8 77, i8 105, i8 227, i8 68, i8 8, i8 149, i8 67, i8 26, i8 230, i8 251, i8 150, i8 5, i8 185]
@avx2_gather_q_pd_all_0_name = private constant [23 x i8] c"avx2_gather_q_pd_all_0\00"
@avx2_gather_q_pd_all_1_a = private constant [16 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 170, i8 125, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 124, i8 99, i8 192]
@avx2_gather_q_pd_all_1_b = private constant [16 x i8] [i8 249, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 250, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_pd_all_1_c = private constant [16 x i8] [i8 32, i8 106, i8 227, i8 43, i8 122, i8 29, i8 14, i8 219, i8 73, i8 249, i8 47, i8 170, i8 180, i8 220, i8 169, i8 58]
@avx2_gather_q_pd_all_1_r = private constant [16 x i8] [i8 216, i8 177, i8 249, i8 7, i8 22, i8 5, i8 155, i8 85, i8 76, i8 66, i8 11, i8 101, i8 249, i8 182, i8 200, i8 138]
@avx2_gather_q_pd_all_1_name = private constant [23 x i8] c"avx2_gather_q_pd_all_1\00"
@avx2_gather_q_pd_256_0_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 22, i8 119, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 80, i8 125, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 178, i8 120, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 72, i8 116, i8 192]
@avx2_gather_q_pd_256_0_b = private constant [32 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 254, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 246, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_pd_256_0_c = private constant [32 x i8] [i8 40, i8 42, i8 243, i8 245, i8 62, i8 177, i8 81, i8 161, i8 228, i8 33, i8 115, i8 66, i8 80, i8 245, i8 173, i8 139, i8 159, i8 66, i8 204, i8 23, i8 183, i8 198, i8 112, i8 164, i8 12, i8 218, i8 100, i8 232, i8 204, i8 198, i8 62, i8 19]
@avx2_gather_q_pd_256_0_r = private constant [32 x i8] [i8 70, i8 34, i8 12, i8 26, i8 215, i8 27, i8 7, i8 160, i8 8, i8 72, i8 74, i8 198, i8 89, i8 204, i8 231, i8 227, i8 82, i8 142, i8 86, i8 113, i8 249, i8 235, i8 18, i8 83, i8 0, i8 0, i8 0, i8 0, i8 0, i8 72, i8 116, i8 192]
@avx2_gather_q_pd_256_0_name = private constant [23 x i8] c"avx2_gather_q_pd_256_0\00"
@avx2_gather_q_pd_256_1_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 130, i8 113, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 120, i8 80, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 93, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 104, i8 124, i8 64]
@avx2_gather_q_pd_256_1_b = private constant [32 x i8] [i8 254, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 251, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 252, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_pd_256_1_c = private constant [32 x i8] [i8 225, i8 153, i8 169, i8 29, i8 167, i8 153, i8 169, i8 88, i8 211, i8 18, i8 182, i8 134, i8 25, i8 160, i8 70, i8 182, i8 160, i8 243, i8 63, i8 243, i8 39, i8 20, i8 164, i8 240, i8 102, i8 18, i8 75, i8 107, i8 183, i8 214, i8 104, i8 35]
@avx2_gather_q_pd_256_1_r = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 130, i8 113, i8 64, i8 149, i8 67, i8 26, i8 230, i8 251, i8 150, i8 5, i8 185, i8 131, i8 64, i8 232, i8 44, i8 242, i8 134, i8 100, i8 115, i8 0, i8 0, i8 0, i8 0, i8 0, i8 104, i8 124, i8 64]
@avx2_gather_q_pd_256_1_name = private constant [23 x i8] c"avx2_gather_q_pd_256_1\00"
@avx2_gather_q_pd_256_all_0_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 104, i8 87, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 48, i8 70, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 240, i8 116, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 220, i8 118, i8 64]
@avx2_gather_q_pd_256_all_0_b = private constant [32 x i8] [i8 248, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 254, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 240, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 253, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255]
@avx2_gather_q_pd_256_all_0_c = private constant [32 x i8] [i8 70, i8 68, i8 138, i8 56, i8 122, i8 208, i8 105, i8 32, i8 149, i8 93, i8 22, i8 211, i8 251, i8 33, i8 179, i8 196, i8 157, i8 111, i8 110, i8 200, i8 1, i8 105, i8 29, i8 131, i8 55, i8 160, i8 150, i8 44, i8 76, i8 28, i8 230, i8 201]
@avx2_gather_q_pd_256_all_0_r = private constant [32 x i8] [i8 88, i8 180, i8 75, i8 25, i8 54, i8 152, i8 249, i8 178, i8 82, i8 142, i8 86, i8 113, i8 249, i8 235, i8 18, i8 83, i8 82, i8 235, i8 132, i8 79, i8 146, i8 60, i8 166, i8 79, i8 178, i8 141, i8 125, i8 146, i8 81, i8 41, i8 15, i8 81]
@avx2_gather_q_pd_256_all_0_name = private constant [27 x i8] c"avx2_gather_q_pd_256_all_0\00"
@avx2_gather_q_pd_256_all_1_a = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 76, i8 115, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 242, i8 122, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 36, i8 106, i8 192, i8 0, i8 0, i8 0, i8 0, i8 0, i8 54, i8 125, i8 64]
@avx2_gather_q_pd_256_all_1_b = private constant [32 x i8] [i8 248, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 10, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0]
@avx2_gather_q_pd_256_all_1_c = private constant [32 x i8] [i8 32, i8 75, i8 236, i8 161, i8 108, i8 153, i8 208, i8 198, i8 117, i8 245, i8 241, i8 238, i8 143, i8 229, i8 198, i8 245, i8 239, i8 231, i8 182, i8 91, i8 179, i8 231, i8 111, i8 249, i8 120, i8 240, i8 187, i8 202, i8 87, i8 121, i8 145, i8 150]
@avx2_gather_q_pd_256_all_1_r = private constant [32 x i8] [i8 88, i8 180, i8 75, i8 25, i8 54, i8 152, i8 249, i8 178, i8 132, i8 122, i8 199, i8 64, i8 41, i8 251, i8 84, i8 255, i8 163, i8 176, i8 145, i8 198, i8 56, i8 158, i8 129, i8 35, i8 49, i8 155, i8 37, i8 55, i8 88, i8 65, i8 125, i8 118]
@avx2_gather_q_pd_256_all_1_name = private constant [27 x i8] c"avx2_gather_q_pd_256_all_1\00"
declare void @sse2_packsswb_128(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_packsswb_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_packsswb(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_packssdw_128(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_packssdw_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_packssdw(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_packuswb_128(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_packuswb_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_packuswb(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_packusdw(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_packusdw_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_packusdw(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psad_bw(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psad_bw_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psad_bw(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_pmul_hr_sw_128(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_pmul_hr_sw_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pmul_hr_sw(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pavg_b(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pavg_b_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pavg_b(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_psign_b_128(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_psign_b_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psign_b(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pavg_w(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pavg_w_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pavg_w(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_psign_w_128(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_psign_w_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psign_w(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_psign_d_128(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_psign_d_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psign_d(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phadd_w_128(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phadd_w_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_phadd_w(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phadd_d_128(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phadd_d_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_phadd_d(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phadd_sw_128(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phadd_sw_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_phadd_sw(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phsub_w_128(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phsub_w_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_phsub_w(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phsub_d_128(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phsub_d_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_phsub_d(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phsub_sw_128(ptr, ptr, ptr, ptr, ptr)
declare void @ssse3_phsub_sw_128_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_phsub_sw(ptr, ptr, ptr, ptr, ptr)
declare void @sse3_hadd_ps(ptr, ptr, ptr, ptr, ptr)
declare void @sse3_hadd_ps_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx_hadd_ps_256(ptr, ptr, ptr, ptr, ptr)
declare void @sse3_hadd_pd(ptr, ptr, ptr, ptr, ptr)
declare void @sse3_hadd_pd_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx_hadd_pd_256(ptr, ptr, ptr, ptr, ptr)
declare void @sse3_hsub_ps(ptr, ptr, ptr, ptr, ptr)
declare void @sse3_hsub_ps_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx_hsub_ps_256(ptr, ptr, ptr, ptr, ptr)
declare void @sse3_hsub_pd(ptr, ptr, ptr, ptr, ptr)
declare void @sse3_hsub_pd_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx_hsub_pd_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psllv_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psllv_d_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psllv_q(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psllv_q_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrlv_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrlv_d_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrlv_q(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrlv_q_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrav_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrav_d_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vpermilvar_ps(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vpermilvar_ps_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vpermilvar_pd(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vpermilvar_pd_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_permd(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_permps(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psll_w(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psll_w_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_w(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_w_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_w_3(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_w_1000(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psll_w(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pslli_w(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pslli_w_3(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pslli_w_1000(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psll_d(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psll_d_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_d(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_d_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_d_3(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_d_1000(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psll_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pslli_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pslli_d_3(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pslli_d_1000(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psll_q(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psll_q_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_q(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_q_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_q_3(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_pslli_q_1000(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psll_q(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pslli_q(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pslli_q_3(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_pslli_q_1000(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrl_w(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrl_w_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_w(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_w_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_w_3(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_w_1000(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrl_w(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrli_w(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrli_w_3(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrli_w_1000(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrl_d(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrl_d_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_d(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_d_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_d_3(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_d_1000(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrl_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrli_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrli_d_3(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrli_d_1000(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrl_q(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrl_q_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_q(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_q_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_q_3(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrli_q_1000(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrl_q(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrli_q(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrli_q_3(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrli_q_1000(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psra_w(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psra_w_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrai_w(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrai_w_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrai_w_3(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrai_w_1000(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psra_w(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrai_w(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrai_w_3(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrai_w_1000(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psra_d(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psra_d_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrai_d(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrai_d_avx(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrai_d_3(ptr, ptr, ptr, ptr, ptr)
declare void @sse2_psrai_d_1000(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psra_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrai_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrai_d_3(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_psrai_d_1000(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_blendvps(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_blendvps_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx_blendv_ps_256(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_blendvpd(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_blendvpd_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx_blendv_pd_256(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_ptestz(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_ptestz_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx_ptestz_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestz_ps(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestz_ps_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestz_pd(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestz_pd_256(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_ptestc(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_ptestc_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx_ptestc_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestc_ps(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestc_ps_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestc_pd(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestc_pd_256(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_ptestnzc(ptr, ptr, ptr, ptr, ptr)
declare void @sse41_ptestnzc_avx(ptr, ptr, ptr, ptr, ptr)
declare void @avx_ptestnzc_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestnzc_ps(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestnzc_ps_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestnzc_pd(ptr, ptr, ptr, ptr, ptr)
declare void @avx_vtestnzc_pd_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_d_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_d_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_d_256_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_q(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_q_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_q_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_q_256_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_ps(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_ps_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_ps_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_ps_256_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_pd(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_pd_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_pd_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_d_pd_256_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_d(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_d_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_d_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_d_256_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_q(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_q_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_q_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_q_256_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_ps(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_ps_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_ps_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_ps_256_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_pd(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_pd_all(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_pd_256(ptr, ptr, ptr, ptr, ptr)
declare void @avx2_gather_q_pd_256_all(ptr, ptr, ptr, ptr, ptr)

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
  %out = alloca [32 x i8], align 32
  %wide = icmp sgt i32 %argc, 1
  call void @sse2_packsswb_128(ptr %out, ptr @sse2_packsswb_128_0_a, ptr @sse2_packsswb_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c0 = call i32 @memcmp(ptr %out, ptr @sse2_packsswb_128_0_r, i64 16)
  %ok0 = icmp eq i32 %c0, 0
  %e0 = call i32 @report(i1 %ok0, ptr @sse2_packsswb_128_0_name)
  %s0 = add i32 0, %e0
  call void @sse2_packsswb_128(ptr %out, ptr @sse2_packsswb_128_1_a, ptr @sse2_packsswb_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c1 = call i32 @memcmp(ptr %out, ptr @sse2_packsswb_128_1_r, i64 16)
  %ok1 = icmp eq i32 %c1, 0
  %e1 = call i32 @report(i1 %ok1, ptr @sse2_packsswb_128_1_name)
  %s1 = add i32 %s0, %e1
  call void @sse2_packssdw_128(ptr %out, ptr @sse2_packssdw_128_0_a, ptr @sse2_packssdw_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c2 = call i32 @memcmp(ptr %out, ptr @sse2_packssdw_128_0_r, i64 16)
  %ok2 = icmp eq i32 %c2, 0
  %e2 = call i32 @report(i1 %ok2, ptr @sse2_packssdw_128_0_name)
  %s2 = add i32 %s1, %e2
  call void @sse2_packssdw_128(ptr %out, ptr @sse2_packssdw_128_1_a, ptr @sse2_packssdw_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c3 = call i32 @memcmp(ptr %out, ptr @sse2_packssdw_128_1_r, i64 16)
  %ok3 = icmp eq i32 %c3, 0
  %e3 = call i32 @report(i1 %ok3, ptr @sse2_packssdw_128_1_name)
  %s3 = add i32 %s2, %e3
  call void @sse2_packuswb_128(ptr %out, ptr @sse2_packuswb_128_0_a, ptr @sse2_packuswb_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c4 = call i32 @memcmp(ptr %out, ptr @sse2_packuswb_128_0_r, i64 16)
  %ok4 = icmp eq i32 %c4, 0
  %e4 = call i32 @report(i1 %ok4, ptr @sse2_packuswb_128_0_name)
  %s4 = add i32 %s3, %e4
  call void @sse2_packuswb_128(ptr %out, ptr @sse2_packuswb_128_1_a, ptr @sse2_packuswb_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c5 = call i32 @memcmp(ptr %out, ptr @sse2_packuswb_128_1_r, i64 16)
  %ok5 = icmp eq i32 %c5, 0
  %e5 = call i32 @report(i1 %ok5, ptr @sse2_packuswb_128_1_name)
  %s5 = add i32 %s4, %e5
  call void @sse41_packusdw(ptr %out, ptr @sse41_packusdw_0_a, ptr @sse41_packusdw_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c6 = call i32 @memcmp(ptr %out, ptr @sse41_packusdw_0_r, i64 16)
  %ok6 = icmp eq i32 %c6, 0
  %e6 = call i32 @report(i1 %ok6, ptr @sse41_packusdw_0_name)
  %s6 = add i32 %s5, %e6
  call void @sse41_packusdw(ptr %out, ptr @sse41_packusdw_1_a, ptr @sse41_packusdw_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c7 = call i32 @memcmp(ptr %out, ptr @sse41_packusdw_1_r, i64 16)
  %ok7 = icmp eq i32 %c7, 0
  %e7 = call i32 @report(i1 %ok7, ptr @sse41_packusdw_1_name)
  %s7 = add i32 %s6, %e7
  call void @sse2_psad_bw(ptr %out, ptr @sse2_psad_bw_0_a, ptr @sse2_psad_bw_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c8 = call i32 @memcmp(ptr %out, ptr @sse2_psad_bw_0_r, i64 16)
  %ok8 = icmp eq i32 %c8, 0
  %e8 = call i32 @report(i1 %ok8, ptr @sse2_psad_bw_0_name)
  %s8 = add i32 %s7, %e8
  call void @sse2_psad_bw(ptr %out, ptr @sse2_psad_bw_1_a, ptr @sse2_psad_bw_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c9 = call i32 @memcmp(ptr %out, ptr @sse2_psad_bw_1_r, i64 16)
  %ok9 = icmp eq i32 %c9, 0
  %e9 = call i32 @report(i1 %ok9, ptr @sse2_psad_bw_1_name)
  %s9 = add i32 %s8, %e9
  call void @ssse3_pmul_hr_sw_128(ptr %out, ptr @ssse3_pmul_hr_sw_128_0_a, ptr @ssse3_pmul_hr_sw_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c10 = call i32 @memcmp(ptr %out, ptr @ssse3_pmul_hr_sw_128_0_r, i64 16)
  %ok10 = icmp eq i32 %c10, 0
  %e10 = call i32 @report(i1 %ok10, ptr @ssse3_pmul_hr_sw_128_0_name)
  %s10 = add i32 %s9, %e10
  call void @ssse3_pmul_hr_sw_128(ptr %out, ptr @ssse3_pmul_hr_sw_128_1_a, ptr @ssse3_pmul_hr_sw_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c11 = call i32 @memcmp(ptr %out, ptr @ssse3_pmul_hr_sw_128_1_r, i64 16)
  %ok11 = icmp eq i32 %c11, 0
  %e11 = call i32 @report(i1 %ok11, ptr @ssse3_pmul_hr_sw_128_1_name)
  %s11 = add i32 %s10, %e11
  call void @sse2_pavg_b(ptr %out, ptr @sse2_pavg_b_0_a, ptr @sse2_pavg_b_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c12 = call i32 @memcmp(ptr %out, ptr @sse2_pavg_b_0_r, i64 16)
  %ok12 = icmp eq i32 %c12, 0
  %e12 = call i32 @report(i1 %ok12, ptr @sse2_pavg_b_0_name)
  %s12 = add i32 %s11, %e12
  call void @sse2_pavg_b(ptr %out, ptr @sse2_pavg_b_1_a, ptr @sse2_pavg_b_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c13 = call i32 @memcmp(ptr %out, ptr @sse2_pavg_b_1_r, i64 16)
  %ok13 = icmp eq i32 %c13, 0
  %e13 = call i32 @report(i1 %ok13, ptr @sse2_pavg_b_1_name)
  %s13 = add i32 %s12, %e13
  call void @ssse3_psign_b_128(ptr %out, ptr @ssse3_psign_b_128_0_a, ptr @ssse3_psign_b_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c14 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_b_128_0_r, i64 16)
  %ok14 = icmp eq i32 %c14, 0
  %e14 = call i32 @report(i1 %ok14, ptr @ssse3_psign_b_128_0_name)
  %s14 = add i32 %s13, %e14
  call void @ssse3_psign_b_128(ptr %out, ptr @ssse3_psign_b_128_1_a, ptr @ssse3_psign_b_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c15 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_b_128_1_r, i64 16)
  %ok15 = icmp eq i32 %c15, 0
  %e15 = call i32 @report(i1 %ok15, ptr @ssse3_psign_b_128_1_name)
  %s15 = add i32 %s14, %e15
  call void @sse2_pavg_w(ptr %out, ptr @sse2_pavg_w_0_a, ptr @sse2_pavg_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c16 = call i32 @memcmp(ptr %out, ptr @sse2_pavg_w_0_r, i64 16)
  %ok16 = icmp eq i32 %c16, 0
  %e16 = call i32 @report(i1 %ok16, ptr @sse2_pavg_w_0_name)
  %s16 = add i32 %s15, %e16
  call void @sse2_pavg_w(ptr %out, ptr @sse2_pavg_w_1_a, ptr @sse2_pavg_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c17 = call i32 @memcmp(ptr %out, ptr @sse2_pavg_w_1_r, i64 16)
  %ok17 = icmp eq i32 %c17, 0
  %e17 = call i32 @report(i1 %ok17, ptr @sse2_pavg_w_1_name)
  %s17 = add i32 %s16, %e17
  call void @ssse3_psign_w_128(ptr %out, ptr @ssse3_psign_w_128_0_a, ptr @ssse3_psign_w_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c18 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_w_128_0_r, i64 16)
  %ok18 = icmp eq i32 %c18, 0
  %e18 = call i32 @report(i1 %ok18, ptr @ssse3_psign_w_128_0_name)
  %s18 = add i32 %s17, %e18
  call void @ssse3_psign_w_128(ptr %out, ptr @ssse3_psign_w_128_1_a, ptr @ssse3_psign_w_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c19 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_w_128_1_r, i64 16)
  %ok19 = icmp eq i32 %c19, 0
  %e19 = call i32 @report(i1 %ok19, ptr @ssse3_psign_w_128_1_name)
  %s19 = add i32 %s18, %e19
  call void @ssse3_psign_d_128(ptr %out, ptr @ssse3_psign_d_128_0_a, ptr @ssse3_psign_d_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c20 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_d_128_0_r, i64 16)
  %ok20 = icmp eq i32 %c20, 0
  %e20 = call i32 @report(i1 %ok20, ptr @ssse3_psign_d_128_0_name)
  %s20 = add i32 %s19, %e20
  call void @ssse3_psign_d_128(ptr %out, ptr @ssse3_psign_d_128_1_a, ptr @ssse3_psign_d_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c21 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_d_128_1_r, i64 16)
  %ok21 = icmp eq i32 %c21, 0
  %e21 = call i32 @report(i1 %ok21, ptr @ssse3_psign_d_128_1_name)
  %s21 = add i32 %s20, %e21
  call void @ssse3_phadd_w_128(ptr %out, ptr @ssse3_phadd_w_128_0_a, ptr @ssse3_phadd_w_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c22 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_w_128_0_r, i64 16)
  %ok22 = icmp eq i32 %c22, 0
  %e22 = call i32 @report(i1 %ok22, ptr @ssse3_phadd_w_128_0_name)
  %s22 = add i32 %s21, %e22
  call void @ssse3_phadd_w_128(ptr %out, ptr @ssse3_phadd_w_128_1_a, ptr @ssse3_phadd_w_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c23 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_w_128_1_r, i64 16)
  %ok23 = icmp eq i32 %c23, 0
  %e23 = call i32 @report(i1 %ok23, ptr @ssse3_phadd_w_128_1_name)
  %s23 = add i32 %s22, %e23
  call void @ssse3_phadd_d_128(ptr %out, ptr @ssse3_phadd_d_128_0_a, ptr @ssse3_phadd_d_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c24 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_d_128_0_r, i64 16)
  %ok24 = icmp eq i32 %c24, 0
  %e24 = call i32 @report(i1 %ok24, ptr @ssse3_phadd_d_128_0_name)
  %s24 = add i32 %s23, %e24
  call void @ssse3_phadd_d_128(ptr %out, ptr @ssse3_phadd_d_128_1_a, ptr @ssse3_phadd_d_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c25 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_d_128_1_r, i64 16)
  %ok25 = icmp eq i32 %c25, 0
  %e25 = call i32 @report(i1 %ok25, ptr @ssse3_phadd_d_128_1_name)
  %s25 = add i32 %s24, %e25
  call void @ssse3_phadd_sw_128(ptr %out, ptr @ssse3_phadd_sw_128_0_a, ptr @ssse3_phadd_sw_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c26 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_sw_128_0_r, i64 16)
  %ok26 = icmp eq i32 %c26, 0
  %e26 = call i32 @report(i1 %ok26, ptr @ssse3_phadd_sw_128_0_name)
  %s26 = add i32 %s25, %e26
  call void @ssse3_phadd_sw_128(ptr %out, ptr @ssse3_phadd_sw_128_1_a, ptr @ssse3_phadd_sw_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c27 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_sw_128_1_r, i64 16)
  %ok27 = icmp eq i32 %c27, 0
  %e27 = call i32 @report(i1 %ok27, ptr @ssse3_phadd_sw_128_1_name)
  %s27 = add i32 %s26, %e27
  call void @ssse3_phsub_w_128(ptr %out, ptr @ssse3_phsub_w_128_0_a, ptr @ssse3_phsub_w_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c28 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_w_128_0_r, i64 16)
  %ok28 = icmp eq i32 %c28, 0
  %e28 = call i32 @report(i1 %ok28, ptr @ssse3_phsub_w_128_0_name)
  %s28 = add i32 %s27, %e28
  call void @ssse3_phsub_w_128(ptr %out, ptr @ssse3_phsub_w_128_1_a, ptr @ssse3_phsub_w_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c29 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_w_128_1_r, i64 16)
  %ok29 = icmp eq i32 %c29, 0
  %e29 = call i32 @report(i1 %ok29, ptr @ssse3_phsub_w_128_1_name)
  %s29 = add i32 %s28, %e29
  call void @ssse3_phsub_d_128(ptr %out, ptr @ssse3_phsub_d_128_0_a, ptr @ssse3_phsub_d_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c30 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_d_128_0_r, i64 16)
  %ok30 = icmp eq i32 %c30, 0
  %e30 = call i32 @report(i1 %ok30, ptr @ssse3_phsub_d_128_0_name)
  %s30 = add i32 %s29, %e30
  call void @ssse3_phsub_d_128(ptr %out, ptr @ssse3_phsub_d_128_1_a, ptr @ssse3_phsub_d_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c31 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_d_128_1_r, i64 16)
  %ok31 = icmp eq i32 %c31, 0
  %e31 = call i32 @report(i1 %ok31, ptr @ssse3_phsub_d_128_1_name)
  %s31 = add i32 %s30, %e31
  call void @ssse3_phsub_sw_128(ptr %out, ptr @ssse3_phsub_sw_128_0_a, ptr @ssse3_phsub_sw_128_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c32 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_sw_128_0_r, i64 16)
  %ok32 = icmp eq i32 %c32, 0
  %e32 = call i32 @report(i1 %ok32, ptr @ssse3_phsub_sw_128_0_name)
  %s32 = add i32 %s31, %e32
  call void @ssse3_phsub_sw_128(ptr %out, ptr @ssse3_phsub_sw_128_1_a, ptr @ssse3_phsub_sw_128_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c33 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_sw_128_1_r, i64 16)
  %ok33 = icmp eq i32 %c33, 0
  %e33 = call i32 @report(i1 %ok33, ptr @ssse3_phsub_sw_128_1_name)
  %s33 = add i32 %s32, %e33
  call void @sse3_hadd_ps(ptr %out, ptr @sse3_hadd_ps_0_a, ptr @sse3_hadd_ps_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c34 = call i32 @memcmp(ptr %out, ptr @sse3_hadd_ps_0_r, i64 16)
  %ok34 = icmp eq i32 %c34, 0
  %e34 = call i32 @report(i1 %ok34, ptr @sse3_hadd_ps_0_name)
  %s34 = add i32 %s33, %e34
  call void @sse3_hadd_ps(ptr %out, ptr @sse3_hadd_ps_1_a, ptr @sse3_hadd_ps_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c35 = call i32 @memcmp(ptr %out, ptr @sse3_hadd_ps_1_r, i64 16)
  %ok35 = icmp eq i32 %c35, 0
  %e35 = call i32 @report(i1 %ok35, ptr @sse3_hadd_ps_1_name)
  %s35 = add i32 %s34, %e35
  call void @sse3_hadd_pd(ptr %out, ptr @sse3_hadd_pd_0_a, ptr @sse3_hadd_pd_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c36 = call i32 @memcmp(ptr %out, ptr @sse3_hadd_pd_0_r, i64 16)
  %ok36 = icmp eq i32 %c36, 0
  %e36 = call i32 @report(i1 %ok36, ptr @sse3_hadd_pd_0_name)
  %s36 = add i32 %s35, %e36
  call void @sse3_hadd_pd(ptr %out, ptr @sse3_hadd_pd_1_a, ptr @sse3_hadd_pd_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c37 = call i32 @memcmp(ptr %out, ptr @sse3_hadd_pd_1_r, i64 16)
  %ok37 = icmp eq i32 %c37, 0
  %e37 = call i32 @report(i1 %ok37, ptr @sse3_hadd_pd_1_name)
  %s37 = add i32 %s36, %e37
  call void @sse3_hsub_ps(ptr %out, ptr @sse3_hsub_ps_0_a, ptr @sse3_hsub_ps_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c38 = call i32 @memcmp(ptr %out, ptr @sse3_hsub_ps_0_r, i64 16)
  %ok38 = icmp eq i32 %c38, 0
  %e38 = call i32 @report(i1 %ok38, ptr @sse3_hsub_ps_0_name)
  %s38 = add i32 %s37, %e38
  call void @sse3_hsub_ps(ptr %out, ptr @sse3_hsub_ps_1_a, ptr @sse3_hsub_ps_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c39 = call i32 @memcmp(ptr %out, ptr @sse3_hsub_ps_1_r, i64 16)
  %ok39 = icmp eq i32 %c39, 0
  %e39 = call i32 @report(i1 %ok39, ptr @sse3_hsub_ps_1_name)
  %s39 = add i32 %s38, %e39
  call void @sse3_hsub_pd(ptr %out, ptr @sse3_hsub_pd_0_a, ptr @sse3_hsub_pd_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c40 = call i32 @memcmp(ptr %out, ptr @sse3_hsub_pd_0_r, i64 16)
  %ok40 = icmp eq i32 %c40, 0
  %e40 = call i32 @report(i1 %ok40, ptr @sse3_hsub_pd_0_name)
  %s40 = add i32 %s39, %e40
  call void @sse3_hsub_pd(ptr %out, ptr @sse3_hsub_pd_1_a, ptr @sse3_hsub_pd_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c41 = call i32 @memcmp(ptr %out, ptr @sse3_hsub_pd_1_r, i64 16)
  %ok41 = icmp eq i32 %c41, 0
  %e41 = call i32 @report(i1 %ok41, ptr @sse3_hsub_pd_1_name)
  %s41 = add i32 %s40, %e41
  call void @sse2_psll_w(ptr %out, ptr @sse2_psll_w_0_a, ptr @sse2_psll_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c42 = call i32 @memcmp(ptr %out, ptr @sse2_psll_w_0_r, i64 16)
  %ok42 = icmp eq i32 %c42, 0
  %e42 = call i32 @report(i1 %ok42, ptr @sse2_psll_w_0_name)
  %s42 = add i32 %s41, %e42
  call void @sse2_psll_w(ptr %out, ptr @sse2_psll_w_1_a, ptr @sse2_psll_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c43 = call i32 @memcmp(ptr %out, ptr @sse2_psll_w_1_r, i64 16)
  %ok43 = icmp eq i32 %c43, 0
  %e43 = call i32 @report(i1 %ok43, ptr @sse2_psll_w_1_name)
  %s43 = add i32 %s42, %e43
  call void @sse2_psll_w(ptr %out, ptr @sse2_psll_w_2_a, ptr @sse2_psll_w_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c44 = call i32 @memcmp(ptr %out, ptr @sse2_psll_w_2_r, i64 16)
  %ok44 = icmp eq i32 %c44, 0
  %e44 = call i32 @report(i1 %ok44, ptr @sse2_psll_w_2_name)
  %s44 = add i32 %s43, %e44
  call void @sse2_pslli_w(ptr %out, ptr @sse2_pslli_w_0_a, ptr @sse2_pslli_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c45 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_w_0_r, i64 16)
  %ok45 = icmp eq i32 %c45, 0
  %e45 = call i32 @report(i1 %ok45, ptr @sse2_pslli_w_0_name)
  %s45 = add i32 %s44, %e45
  call void @sse2_pslli_w(ptr %out, ptr @sse2_pslli_w_1_a, ptr @sse2_pslli_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c46 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_w_1_r, i64 16)
  %ok46 = icmp eq i32 %c46, 0
  %e46 = call i32 @report(i1 %ok46, ptr @sse2_pslli_w_1_name)
  %s46 = add i32 %s45, %e46
  call void @sse2_pslli_w_3(ptr %out, ptr @sse2_pslli_w_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c47 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_w_3_r, i64 16)
  %ok47 = icmp eq i32 %c47, 0
  %e47 = call i32 @report(i1 %ok47, ptr @sse2_pslli_w_3_name)
  %s47 = add i32 %s46, %e47
  call void @sse2_pslli_w_1000(ptr %out, ptr @sse2_pslli_w_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c48 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_w_1000_r, i64 16)
  %ok48 = icmp eq i32 %c48, 0
  %e48 = call i32 @report(i1 %ok48, ptr @sse2_pslli_w_1000_name)
  %s48 = add i32 %s47, %e48
  call void @sse2_psll_d(ptr %out, ptr @sse2_psll_d_0_a, ptr @sse2_psll_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c49 = call i32 @memcmp(ptr %out, ptr @sse2_psll_d_0_r, i64 16)
  %ok49 = icmp eq i32 %c49, 0
  %e49 = call i32 @report(i1 %ok49, ptr @sse2_psll_d_0_name)
  %s49 = add i32 %s48, %e49
  call void @sse2_psll_d(ptr %out, ptr @sse2_psll_d_1_a, ptr @sse2_psll_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c50 = call i32 @memcmp(ptr %out, ptr @sse2_psll_d_1_r, i64 16)
  %ok50 = icmp eq i32 %c50, 0
  %e50 = call i32 @report(i1 %ok50, ptr @sse2_psll_d_1_name)
  %s50 = add i32 %s49, %e50
  call void @sse2_psll_d(ptr %out, ptr @sse2_psll_d_2_a, ptr @sse2_psll_d_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c51 = call i32 @memcmp(ptr %out, ptr @sse2_psll_d_2_r, i64 16)
  %ok51 = icmp eq i32 %c51, 0
  %e51 = call i32 @report(i1 %ok51, ptr @sse2_psll_d_2_name)
  %s51 = add i32 %s50, %e51
  call void @sse2_pslli_d(ptr %out, ptr @sse2_pslli_d_0_a, ptr @sse2_pslli_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c52 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_d_0_r, i64 16)
  %ok52 = icmp eq i32 %c52, 0
  %e52 = call i32 @report(i1 %ok52, ptr @sse2_pslli_d_0_name)
  %s52 = add i32 %s51, %e52
  call void @sse2_pslli_d(ptr %out, ptr @sse2_pslli_d_1_a, ptr @sse2_pslli_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c53 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_d_1_r, i64 16)
  %ok53 = icmp eq i32 %c53, 0
  %e53 = call i32 @report(i1 %ok53, ptr @sse2_pslli_d_1_name)
  %s53 = add i32 %s52, %e53
  call void @sse2_pslli_d_3(ptr %out, ptr @sse2_pslli_d_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c54 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_d_3_r, i64 16)
  %ok54 = icmp eq i32 %c54, 0
  %e54 = call i32 @report(i1 %ok54, ptr @sse2_pslli_d_3_name)
  %s54 = add i32 %s53, %e54
  call void @sse2_pslli_d_1000(ptr %out, ptr @sse2_pslli_d_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c55 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_d_1000_r, i64 16)
  %ok55 = icmp eq i32 %c55, 0
  %e55 = call i32 @report(i1 %ok55, ptr @sse2_pslli_d_1000_name)
  %s55 = add i32 %s54, %e55
  call void @sse2_psll_q(ptr %out, ptr @sse2_psll_q_0_a, ptr @sse2_psll_q_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c56 = call i32 @memcmp(ptr %out, ptr @sse2_psll_q_0_r, i64 16)
  %ok56 = icmp eq i32 %c56, 0
  %e56 = call i32 @report(i1 %ok56, ptr @sse2_psll_q_0_name)
  %s56 = add i32 %s55, %e56
  call void @sse2_psll_q(ptr %out, ptr @sse2_psll_q_1_a, ptr @sse2_psll_q_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c57 = call i32 @memcmp(ptr %out, ptr @sse2_psll_q_1_r, i64 16)
  %ok57 = icmp eq i32 %c57, 0
  %e57 = call i32 @report(i1 %ok57, ptr @sse2_psll_q_1_name)
  %s57 = add i32 %s56, %e57
  call void @sse2_psll_q(ptr %out, ptr @sse2_psll_q_2_a, ptr @sse2_psll_q_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c58 = call i32 @memcmp(ptr %out, ptr @sse2_psll_q_2_r, i64 16)
  %ok58 = icmp eq i32 %c58, 0
  %e58 = call i32 @report(i1 %ok58, ptr @sse2_psll_q_2_name)
  %s58 = add i32 %s57, %e58
  call void @sse2_pslli_q(ptr %out, ptr @sse2_pslli_q_0_a, ptr @sse2_pslli_q_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c59 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_q_0_r, i64 16)
  %ok59 = icmp eq i32 %c59, 0
  %e59 = call i32 @report(i1 %ok59, ptr @sse2_pslli_q_0_name)
  %s59 = add i32 %s58, %e59
  call void @sse2_pslli_q(ptr %out, ptr @sse2_pslli_q_1_a, ptr @sse2_pslli_q_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c60 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_q_1_r, i64 16)
  %ok60 = icmp eq i32 %c60, 0
  %e60 = call i32 @report(i1 %ok60, ptr @sse2_pslli_q_1_name)
  %s60 = add i32 %s59, %e60
  call void @sse2_pslli_q_3(ptr %out, ptr @sse2_pslli_q_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c61 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_q_3_r, i64 16)
  %ok61 = icmp eq i32 %c61, 0
  %e61 = call i32 @report(i1 %ok61, ptr @sse2_pslli_q_3_name)
  %s61 = add i32 %s60, %e61
  call void @sse2_pslli_q_1000(ptr %out, ptr @sse2_pslli_q_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c62 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_q_1000_r, i64 16)
  %ok62 = icmp eq i32 %c62, 0
  %e62 = call i32 @report(i1 %ok62, ptr @sse2_pslli_q_1000_name)
  %s62 = add i32 %s61, %e62
  call void @sse2_psrl_w(ptr %out, ptr @sse2_psrl_w_0_a, ptr @sse2_psrl_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c63 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_w_0_r, i64 16)
  %ok63 = icmp eq i32 %c63, 0
  %e63 = call i32 @report(i1 %ok63, ptr @sse2_psrl_w_0_name)
  %s63 = add i32 %s62, %e63
  call void @sse2_psrl_w(ptr %out, ptr @sse2_psrl_w_1_a, ptr @sse2_psrl_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c64 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_w_1_r, i64 16)
  %ok64 = icmp eq i32 %c64, 0
  %e64 = call i32 @report(i1 %ok64, ptr @sse2_psrl_w_1_name)
  %s64 = add i32 %s63, %e64
  call void @sse2_psrl_w(ptr %out, ptr @sse2_psrl_w_2_a, ptr @sse2_psrl_w_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c65 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_w_2_r, i64 16)
  %ok65 = icmp eq i32 %c65, 0
  %e65 = call i32 @report(i1 %ok65, ptr @sse2_psrl_w_2_name)
  %s65 = add i32 %s64, %e65
  call void @sse2_psrli_w(ptr %out, ptr @sse2_psrli_w_0_a, ptr @sse2_psrli_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c66 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_w_0_r, i64 16)
  %ok66 = icmp eq i32 %c66, 0
  %e66 = call i32 @report(i1 %ok66, ptr @sse2_psrli_w_0_name)
  %s66 = add i32 %s65, %e66
  call void @sse2_psrli_w(ptr %out, ptr @sse2_psrli_w_1_a, ptr @sse2_psrli_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c67 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_w_1_r, i64 16)
  %ok67 = icmp eq i32 %c67, 0
  %e67 = call i32 @report(i1 %ok67, ptr @sse2_psrli_w_1_name)
  %s67 = add i32 %s66, %e67
  call void @sse2_psrli_w_3(ptr %out, ptr @sse2_psrli_w_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c68 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_w_3_r, i64 16)
  %ok68 = icmp eq i32 %c68, 0
  %e68 = call i32 @report(i1 %ok68, ptr @sse2_psrli_w_3_name)
  %s68 = add i32 %s67, %e68
  call void @sse2_psrli_w_1000(ptr %out, ptr @sse2_psrli_w_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c69 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_w_1000_r, i64 16)
  %ok69 = icmp eq i32 %c69, 0
  %e69 = call i32 @report(i1 %ok69, ptr @sse2_psrli_w_1000_name)
  %s69 = add i32 %s68, %e69
  call void @sse2_psrl_d(ptr %out, ptr @sse2_psrl_d_0_a, ptr @sse2_psrl_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c70 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_d_0_r, i64 16)
  %ok70 = icmp eq i32 %c70, 0
  %e70 = call i32 @report(i1 %ok70, ptr @sse2_psrl_d_0_name)
  %s70 = add i32 %s69, %e70
  call void @sse2_psrl_d(ptr %out, ptr @sse2_psrl_d_1_a, ptr @sse2_psrl_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c71 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_d_1_r, i64 16)
  %ok71 = icmp eq i32 %c71, 0
  %e71 = call i32 @report(i1 %ok71, ptr @sse2_psrl_d_1_name)
  %s71 = add i32 %s70, %e71
  call void @sse2_psrl_d(ptr %out, ptr @sse2_psrl_d_2_a, ptr @sse2_psrl_d_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c72 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_d_2_r, i64 16)
  %ok72 = icmp eq i32 %c72, 0
  %e72 = call i32 @report(i1 %ok72, ptr @sse2_psrl_d_2_name)
  %s72 = add i32 %s71, %e72
  call void @sse2_psrli_d(ptr %out, ptr @sse2_psrli_d_0_a, ptr @sse2_psrli_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c73 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_d_0_r, i64 16)
  %ok73 = icmp eq i32 %c73, 0
  %e73 = call i32 @report(i1 %ok73, ptr @sse2_psrli_d_0_name)
  %s73 = add i32 %s72, %e73
  call void @sse2_psrli_d(ptr %out, ptr @sse2_psrli_d_1_a, ptr @sse2_psrli_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c74 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_d_1_r, i64 16)
  %ok74 = icmp eq i32 %c74, 0
  %e74 = call i32 @report(i1 %ok74, ptr @sse2_psrli_d_1_name)
  %s74 = add i32 %s73, %e74
  call void @sse2_psrli_d_3(ptr %out, ptr @sse2_psrli_d_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c75 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_d_3_r, i64 16)
  %ok75 = icmp eq i32 %c75, 0
  %e75 = call i32 @report(i1 %ok75, ptr @sse2_psrli_d_3_name)
  %s75 = add i32 %s74, %e75
  call void @sse2_psrli_d_1000(ptr %out, ptr @sse2_psrli_d_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c76 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_d_1000_r, i64 16)
  %ok76 = icmp eq i32 %c76, 0
  %e76 = call i32 @report(i1 %ok76, ptr @sse2_psrli_d_1000_name)
  %s76 = add i32 %s75, %e76
  call void @sse2_psrl_q(ptr %out, ptr @sse2_psrl_q_0_a, ptr @sse2_psrl_q_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c77 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_q_0_r, i64 16)
  %ok77 = icmp eq i32 %c77, 0
  %e77 = call i32 @report(i1 %ok77, ptr @sse2_psrl_q_0_name)
  %s77 = add i32 %s76, %e77
  call void @sse2_psrl_q(ptr %out, ptr @sse2_psrl_q_1_a, ptr @sse2_psrl_q_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c78 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_q_1_r, i64 16)
  %ok78 = icmp eq i32 %c78, 0
  %e78 = call i32 @report(i1 %ok78, ptr @sse2_psrl_q_1_name)
  %s78 = add i32 %s77, %e78
  call void @sse2_psrl_q(ptr %out, ptr @sse2_psrl_q_2_a, ptr @sse2_psrl_q_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c79 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_q_2_r, i64 16)
  %ok79 = icmp eq i32 %c79, 0
  %e79 = call i32 @report(i1 %ok79, ptr @sse2_psrl_q_2_name)
  %s79 = add i32 %s78, %e79
  call void @sse2_psrli_q(ptr %out, ptr @sse2_psrli_q_0_a, ptr @sse2_psrli_q_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c80 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_q_0_r, i64 16)
  %ok80 = icmp eq i32 %c80, 0
  %e80 = call i32 @report(i1 %ok80, ptr @sse2_psrli_q_0_name)
  %s80 = add i32 %s79, %e80
  call void @sse2_psrli_q(ptr %out, ptr @sse2_psrli_q_1_a, ptr @sse2_psrli_q_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c81 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_q_1_r, i64 16)
  %ok81 = icmp eq i32 %c81, 0
  %e81 = call i32 @report(i1 %ok81, ptr @sse2_psrli_q_1_name)
  %s81 = add i32 %s80, %e81
  call void @sse2_psrli_q_3(ptr %out, ptr @sse2_psrli_q_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c82 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_q_3_r, i64 16)
  %ok82 = icmp eq i32 %c82, 0
  %e82 = call i32 @report(i1 %ok82, ptr @sse2_psrli_q_3_name)
  %s82 = add i32 %s81, %e82
  call void @sse2_psrli_q_1000(ptr %out, ptr @sse2_psrli_q_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c83 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_q_1000_r, i64 16)
  %ok83 = icmp eq i32 %c83, 0
  %e83 = call i32 @report(i1 %ok83, ptr @sse2_psrli_q_1000_name)
  %s83 = add i32 %s82, %e83
  call void @sse2_psra_w(ptr %out, ptr @sse2_psra_w_0_a, ptr @sse2_psra_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c84 = call i32 @memcmp(ptr %out, ptr @sse2_psra_w_0_r, i64 16)
  %ok84 = icmp eq i32 %c84, 0
  %e84 = call i32 @report(i1 %ok84, ptr @sse2_psra_w_0_name)
  %s84 = add i32 %s83, %e84
  call void @sse2_psra_w(ptr %out, ptr @sse2_psra_w_1_a, ptr @sse2_psra_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c85 = call i32 @memcmp(ptr %out, ptr @sse2_psra_w_1_r, i64 16)
  %ok85 = icmp eq i32 %c85, 0
  %e85 = call i32 @report(i1 %ok85, ptr @sse2_psra_w_1_name)
  %s85 = add i32 %s84, %e85
  call void @sse2_psra_w(ptr %out, ptr @sse2_psra_w_2_a, ptr @sse2_psra_w_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c86 = call i32 @memcmp(ptr %out, ptr @sse2_psra_w_2_r, i64 16)
  %ok86 = icmp eq i32 %c86, 0
  %e86 = call i32 @report(i1 %ok86, ptr @sse2_psra_w_2_name)
  %s86 = add i32 %s85, %e86
  call void @sse2_psrai_w(ptr %out, ptr @sse2_psrai_w_0_a, ptr @sse2_psrai_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c87 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_w_0_r, i64 16)
  %ok87 = icmp eq i32 %c87, 0
  %e87 = call i32 @report(i1 %ok87, ptr @sse2_psrai_w_0_name)
  %s87 = add i32 %s86, %e87
  call void @sse2_psrai_w(ptr %out, ptr @sse2_psrai_w_1_a, ptr @sse2_psrai_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c88 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_w_1_r, i64 16)
  %ok88 = icmp eq i32 %c88, 0
  %e88 = call i32 @report(i1 %ok88, ptr @sse2_psrai_w_1_name)
  %s88 = add i32 %s87, %e88
  call void @sse2_psrai_w_3(ptr %out, ptr @sse2_psrai_w_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c89 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_w_3_r, i64 16)
  %ok89 = icmp eq i32 %c89, 0
  %e89 = call i32 @report(i1 %ok89, ptr @sse2_psrai_w_3_name)
  %s89 = add i32 %s88, %e89
  call void @sse2_psrai_w_1000(ptr %out, ptr @sse2_psrai_w_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c90 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_w_1000_r, i64 16)
  %ok90 = icmp eq i32 %c90, 0
  %e90 = call i32 @report(i1 %ok90, ptr @sse2_psrai_w_1000_name)
  %s90 = add i32 %s89, %e90
  call void @sse2_psra_d(ptr %out, ptr @sse2_psra_d_0_a, ptr @sse2_psra_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c91 = call i32 @memcmp(ptr %out, ptr @sse2_psra_d_0_r, i64 16)
  %ok91 = icmp eq i32 %c91, 0
  %e91 = call i32 @report(i1 %ok91, ptr @sse2_psra_d_0_name)
  %s91 = add i32 %s90, %e91
  call void @sse2_psra_d(ptr %out, ptr @sse2_psra_d_1_a, ptr @sse2_psra_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c92 = call i32 @memcmp(ptr %out, ptr @sse2_psra_d_1_r, i64 16)
  %ok92 = icmp eq i32 %c92, 0
  %e92 = call i32 @report(i1 %ok92, ptr @sse2_psra_d_1_name)
  %s92 = add i32 %s91, %e92
  call void @sse2_psra_d(ptr %out, ptr @sse2_psra_d_2_a, ptr @sse2_psra_d_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c93 = call i32 @memcmp(ptr %out, ptr @sse2_psra_d_2_r, i64 16)
  %ok93 = icmp eq i32 %c93, 0
  %e93 = call i32 @report(i1 %ok93, ptr @sse2_psra_d_2_name)
  %s93 = add i32 %s92, %e93
  call void @sse2_psrai_d(ptr %out, ptr @sse2_psrai_d_0_a, ptr @sse2_psrai_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c94 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_d_0_r, i64 16)
  %ok94 = icmp eq i32 %c94, 0
  %e94 = call i32 @report(i1 %ok94, ptr @sse2_psrai_d_0_name)
  %s94 = add i32 %s93, %e94
  call void @sse2_psrai_d(ptr %out, ptr @sse2_psrai_d_1_a, ptr @sse2_psrai_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c95 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_d_1_r, i64 16)
  %ok95 = icmp eq i32 %c95, 0
  %e95 = call i32 @report(i1 %ok95, ptr @sse2_psrai_d_1_name)
  %s95 = add i32 %s94, %e95
  call void @sse2_psrai_d_3(ptr %out, ptr @sse2_psrai_d_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c96 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_d_3_r, i64 16)
  %ok96 = icmp eq i32 %c96, 0
  %e96 = call i32 @report(i1 %ok96, ptr @sse2_psrai_d_3_name)
  %s96 = add i32 %s95, %e96
  call void @sse2_psrai_d_1000(ptr %out, ptr @sse2_psrai_d_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c97 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_d_1000_r, i64 16)
  %ok97 = icmp eq i32 %c97, 0
  %e97 = call i32 @report(i1 %ok97, ptr @sse2_psrai_d_1000_name)
  %s97 = add i32 %s96, %e97
  call void @sse41_blendvps(ptr %out, ptr @sse41_blendvps_0_a, ptr @sse41_blendvps_0_b, ptr @sse41_blendvps_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c98 = call i32 @memcmp(ptr %out, ptr @sse41_blendvps_0_r, i64 16)
  %ok98 = icmp eq i32 %c98, 0
  %e98 = call i32 @report(i1 %ok98, ptr @sse41_blendvps_0_name)
  %s98 = add i32 %s97, %e98
  call void @sse41_blendvpd(ptr %out, ptr @sse41_blendvpd_0_a, ptr @sse41_blendvpd_0_b, ptr @sse41_blendvpd_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c99 = call i32 @memcmp(ptr %out, ptr @sse41_blendvpd_0_r, i64 16)
  %ok99 = icmp eq i32 %c99, 0
  %e99 = call i32 @report(i1 %ok99, ptr @sse41_blendvpd_0_name)
  %s99 = add i32 %s98, %e99
  call void @sse41_ptestz(ptr %out, ptr @sse41_ptestz_0_a, ptr @sse41_ptestz_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c100 = call i32 @memcmp(ptr %out, ptr @sse41_ptestz_0_r, i64 4)
  %ok100 = icmp eq i32 %c100, 0
  %e100 = call i32 @report(i1 %ok100, ptr @sse41_ptestz_0_name)
  %s100 = add i32 %s99, %e100
  call void @sse41_ptestz(ptr %out, ptr @sse41_ptestz_1_a, ptr @sse41_ptestz_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c101 = call i32 @memcmp(ptr %out, ptr @sse41_ptestz_1_r, i64 4)
  %ok101 = icmp eq i32 %c101, 0
  %e101 = call i32 @report(i1 %ok101, ptr @sse41_ptestz_1_name)
  %s101 = add i32 %s100, %e101
  call void @sse41_ptestz(ptr %out, ptr @sse41_ptestz_2_a, ptr @sse41_ptestz_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c102 = call i32 @memcmp(ptr %out, ptr @sse41_ptestz_2_r, i64 4)
  %ok102 = icmp eq i32 %c102, 0
  %e102 = call i32 @report(i1 %ok102, ptr @sse41_ptestz_2_name)
  %s102 = add i32 %s101, %e102
  call void @sse41_ptestz(ptr %out, ptr @sse41_ptestz_3_a, ptr @sse41_ptestz_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c103 = call i32 @memcmp(ptr %out, ptr @sse41_ptestz_3_r, i64 4)
  %ok103 = icmp eq i32 %c103, 0
  %e103 = call i32 @report(i1 %ok103, ptr @sse41_ptestz_3_name)
  %s103 = add i32 %s102, %e103
  call void @sse41_ptestc(ptr %out, ptr @sse41_ptestc_0_a, ptr @sse41_ptestc_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c104 = call i32 @memcmp(ptr %out, ptr @sse41_ptestc_0_r, i64 4)
  %ok104 = icmp eq i32 %c104, 0
  %e104 = call i32 @report(i1 %ok104, ptr @sse41_ptestc_0_name)
  %s104 = add i32 %s103, %e104
  call void @sse41_ptestc(ptr %out, ptr @sse41_ptestc_1_a, ptr @sse41_ptestc_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c105 = call i32 @memcmp(ptr %out, ptr @sse41_ptestc_1_r, i64 4)
  %ok105 = icmp eq i32 %c105, 0
  %e105 = call i32 @report(i1 %ok105, ptr @sse41_ptestc_1_name)
  %s105 = add i32 %s104, %e105
  call void @sse41_ptestc(ptr %out, ptr @sse41_ptestc_2_a, ptr @sse41_ptestc_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c106 = call i32 @memcmp(ptr %out, ptr @sse41_ptestc_2_r, i64 4)
  %ok106 = icmp eq i32 %c106, 0
  %e106 = call i32 @report(i1 %ok106, ptr @sse41_ptestc_2_name)
  %s106 = add i32 %s105, %e106
  call void @sse41_ptestc(ptr %out, ptr @sse41_ptestc_3_a, ptr @sse41_ptestc_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c107 = call i32 @memcmp(ptr %out, ptr @sse41_ptestc_3_r, i64 4)
  %ok107 = icmp eq i32 %c107, 0
  %e107 = call i32 @report(i1 %ok107, ptr @sse41_ptestc_3_name)
  %s107 = add i32 %s106, %e107
  call void @sse41_ptestnzc(ptr %out, ptr @sse41_ptestnzc_0_a, ptr @sse41_ptestnzc_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c108 = call i32 @memcmp(ptr %out, ptr @sse41_ptestnzc_0_r, i64 4)
  %ok108 = icmp eq i32 %c108, 0
  %e108 = call i32 @report(i1 %ok108, ptr @sse41_ptestnzc_0_name)
  %s108 = add i32 %s107, %e108
  call void @sse41_ptestnzc(ptr %out, ptr @sse41_ptestnzc_1_a, ptr @sse41_ptestnzc_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c109 = call i32 @memcmp(ptr %out, ptr @sse41_ptestnzc_1_r, i64 4)
  %ok109 = icmp eq i32 %c109, 0
  %e109 = call i32 @report(i1 %ok109, ptr @sse41_ptestnzc_1_name)
  %s109 = add i32 %s108, %e109
  call void @sse41_ptestnzc(ptr %out, ptr @sse41_ptestnzc_2_a, ptr @sse41_ptestnzc_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c110 = call i32 @memcmp(ptr %out, ptr @sse41_ptestnzc_2_r, i64 4)
  %ok110 = icmp eq i32 %c110, 0
  %e110 = call i32 @report(i1 %ok110, ptr @sse41_ptestnzc_2_name)
  %s110 = add i32 %s109, %e110
  call void @sse41_ptestnzc(ptr %out, ptr @sse41_ptestnzc_3_a, ptr @sse41_ptestnzc_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c111 = call i32 @memcmp(ptr %out, ptr @sse41_ptestnzc_3_r, i64 4)
  %ok111 = icmp eq i32 %c111, 0
  %e111 = call i32 @report(i1 %ok111, ptr @sse41_ptestnzc_3_name)
  %s111 = add i32 %s110, %e111
  br i1 %wide, label %avx2, label %done
avx2:
  call void @sse2_packsswb_128_avx(ptr %out, ptr @sse2_packsswb_128_avx_0_a, ptr @sse2_packsswb_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c112 = call i32 @memcmp(ptr %out, ptr @sse2_packsswb_128_avx_0_r, i64 16)
  %ok112 = icmp eq i32 %c112, 0
  %e112 = call i32 @report(i1 %ok112, ptr @sse2_packsswb_128_avx_0_name)
  %s112 = add i32 %s111, %e112
  call void @sse2_packsswb_128_avx(ptr %out, ptr @sse2_packsswb_128_avx_1_a, ptr @sse2_packsswb_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c113 = call i32 @memcmp(ptr %out, ptr @sse2_packsswb_128_avx_1_r, i64 16)
  %ok113 = icmp eq i32 %c113, 0
  %e113 = call i32 @report(i1 %ok113, ptr @sse2_packsswb_128_avx_1_name)
  %s113 = add i32 %s112, %e113
  call void @avx2_packsswb(ptr %out, ptr @avx2_packsswb_0_a, ptr @avx2_packsswb_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c114 = call i32 @memcmp(ptr %out, ptr @avx2_packsswb_0_r, i64 32)
  %ok114 = icmp eq i32 %c114, 0
  %e114 = call i32 @report(i1 %ok114, ptr @avx2_packsswb_0_name)
  %s114 = add i32 %s113, %e114
  call void @avx2_packsswb(ptr %out, ptr @avx2_packsswb_1_a, ptr @avx2_packsswb_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c115 = call i32 @memcmp(ptr %out, ptr @avx2_packsswb_1_r, i64 32)
  %ok115 = icmp eq i32 %c115, 0
  %e115 = call i32 @report(i1 %ok115, ptr @avx2_packsswb_1_name)
  %s115 = add i32 %s114, %e115
  call void @sse2_packssdw_128_avx(ptr %out, ptr @sse2_packssdw_128_avx_0_a, ptr @sse2_packssdw_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c116 = call i32 @memcmp(ptr %out, ptr @sse2_packssdw_128_avx_0_r, i64 16)
  %ok116 = icmp eq i32 %c116, 0
  %e116 = call i32 @report(i1 %ok116, ptr @sse2_packssdw_128_avx_0_name)
  %s116 = add i32 %s115, %e116
  call void @sse2_packssdw_128_avx(ptr %out, ptr @sse2_packssdw_128_avx_1_a, ptr @sse2_packssdw_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c117 = call i32 @memcmp(ptr %out, ptr @sse2_packssdw_128_avx_1_r, i64 16)
  %ok117 = icmp eq i32 %c117, 0
  %e117 = call i32 @report(i1 %ok117, ptr @sse2_packssdw_128_avx_1_name)
  %s117 = add i32 %s116, %e117
  call void @avx2_packssdw(ptr %out, ptr @avx2_packssdw_0_a, ptr @avx2_packssdw_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c118 = call i32 @memcmp(ptr %out, ptr @avx2_packssdw_0_r, i64 32)
  %ok118 = icmp eq i32 %c118, 0
  %e118 = call i32 @report(i1 %ok118, ptr @avx2_packssdw_0_name)
  %s118 = add i32 %s117, %e118
  call void @avx2_packssdw(ptr %out, ptr @avx2_packssdw_1_a, ptr @avx2_packssdw_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c119 = call i32 @memcmp(ptr %out, ptr @avx2_packssdw_1_r, i64 32)
  %ok119 = icmp eq i32 %c119, 0
  %e119 = call i32 @report(i1 %ok119, ptr @avx2_packssdw_1_name)
  %s119 = add i32 %s118, %e119
  call void @sse2_packuswb_128_avx(ptr %out, ptr @sse2_packuswb_128_avx_0_a, ptr @sse2_packuswb_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c120 = call i32 @memcmp(ptr %out, ptr @sse2_packuswb_128_avx_0_r, i64 16)
  %ok120 = icmp eq i32 %c120, 0
  %e120 = call i32 @report(i1 %ok120, ptr @sse2_packuswb_128_avx_0_name)
  %s120 = add i32 %s119, %e120
  call void @sse2_packuswb_128_avx(ptr %out, ptr @sse2_packuswb_128_avx_1_a, ptr @sse2_packuswb_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c121 = call i32 @memcmp(ptr %out, ptr @sse2_packuswb_128_avx_1_r, i64 16)
  %ok121 = icmp eq i32 %c121, 0
  %e121 = call i32 @report(i1 %ok121, ptr @sse2_packuswb_128_avx_1_name)
  %s121 = add i32 %s120, %e121
  call void @avx2_packuswb(ptr %out, ptr @avx2_packuswb_0_a, ptr @avx2_packuswb_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c122 = call i32 @memcmp(ptr %out, ptr @avx2_packuswb_0_r, i64 32)
  %ok122 = icmp eq i32 %c122, 0
  %e122 = call i32 @report(i1 %ok122, ptr @avx2_packuswb_0_name)
  %s122 = add i32 %s121, %e122
  call void @avx2_packuswb(ptr %out, ptr @avx2_packuswb_1_a, ptr @avx2_packuswb_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c123 = call i32 @memcmp(ptr %out, ptr @avx2_packuswb_1_r, i64 32)
  %ok123 = icmp eq i32 %c123, 0
  %e123 = call i32 @report(i1 %ok123, ptr @avx2_packuswb_1_name)
  %s123 = add i32 %s122, %e123
  call void @sse41_packusdw_avx(ptr %out, ptr @sse41_packusdw_avx_0_a, ptr @sse41_packusdw_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c124 = call i32 @memcmp(ptr %out, ptr @sse41_packusdw_avx_0_r, i64 16)
  %ok124 = icmp eq i32 %c124, 0
  %e124 = call i32 @report(i1 %ok124, ptr @sse41_packusdw_avx_0_name)
  %s124 = add i32 %s123, %e124
  call void @sse41_packusdw_avx(ptr %out, ptr @sse41_packusdw_avx_1_a, ptr @sse41_packusdw_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c125 = call i32 @memcmp(ptr %out, ptr @sse41_packusdw_avx_1_r, i64 16)
  %ok125 = icmp eq i32 %c125, 0
  %e125 = call i32 @report(i1 %ok125, ptr @sse41_packusdw_avx_1_name)
  %s125 = add i32 %s124, %e125
  call void @avx2_packusdw(ptr %out, ptr @avx2_packusdw_0_a, ptr @avx2_packusdw_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c126 = call i32 @memcmp(ptr %out, ptr @avx2_packusdw_0_r, i64 32)
  %ok126 = icmp eq i32 %c126, 0
  %e126 = call i32 @report(i1 %ok126, ptr @avx2_packusdw_0_name)
  %s126 = add i32 %s125, %e126
  call void @avx2_packusdw(ptr %out, ptr @avx2_packusdw_1_a, ptr @avx2_packusdw_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c127 = call i32 @memcmp(ptr %out, ptr @avx2_packusdw_1_r, i64 32)
  %ok127 = icmp eq i32 %c127, 0
  %e127 = call i32 @report(i1 %ok127, ptr @avx2_packusdw_1_name)
  %s127 = add i32 %s126, %e127
  call void @sse2_psad_bw_avx(ptr %out, ptr @sse2_psad_bw_avx_0_a, ptr @sse2_psad_bw_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c128 = call i32 @memcmp(ptr %out, ptr @sse2_psad_bw_avx_0_r, i64 16)
  %ok128 = icmp eq i32 %c128, 0
  %e128 = call i32 @report(i1 %ok128, ptr @sse2_psad_bw_avx_0_name)
  %s128 = add i32 %s127, %e128
  call void @sse2_psad_bw_avx(ptr %out, ptr @sse2_psad_bw_avx_1_a, ptr @sse2_psad_bw_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c129 = call i32 @memcmp(ptr %out, ptr @sse2_psad_bw_avx_1_r, i64 16)
  %ok129 = icmp eq i32 %c129, 0
  %e129 = call i32 @report(i1 %ok129, ptr @sse2_psad_bw_avx_1_name)
  %s129 = add i32 %s128, %e129
  call void @avx2_psad_bw(ptr %out, ptr @avx2_psad_bw_0_a, ptr @avx2_psad_bw_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c130 = call i32 @memcmp(ptr %out, ptr @avx2_psad_bw_0_r, i64 32)
  %ok130 = icmp eq i32 %c130, 0
  %e130 = call i32 @report(i1 %ok130, ptr @avx2_psad_bw_0_name)
  %s130 = add i32 %s129, %e130
  call void @avx2_psad_bw(ptr %out, ptr @avx2_psad_bw_1_a, ptr @avx2_psad_bw_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c131 = call i32 @memcmp(ptr %out, ptr @avx2_psad_bw_1_r, i64 32)
  %ok131 = icmp eq i32 %c131, 0
  %e131 = call i32 @report(i1 %ok131, ptr @avx2_psad_bw_1_name)
  %s131 = add i32 %s130, %e131
  call void @ssse3_pmul_hr_sw_128_avx(ptr %out, ptr @ssse3_pmul_hr_sw_128_avx_0_a, ptr @ssse3_pmul_hr_sw_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c132 = call i32 @memcmp(ptr %out, ptr @ssse3_pmul_hr_sw_128_avx_0_r, i64 16)
  %ok132 = icmp eq i32 %c132, 0
  %e132 = call i32 @report(i1 %ok132, ptr @ssse3_pmul_hr_sw_128_avx_0_name)
  %s132 = add i32 %s131, %e132
  call void @ssse3_pmul_hr_sw_128_avx(ptr %out, ptr @ssse3_pmul_hr_sw_128_avx_1_a, ptr @ssse3_pmul_hr_sw_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c133 = call i32 @memcmp(ptr %out, ptr @ssse3_pmul_hr_sw_128_avx_1_r, i64 16)
  %ok133 = icmp eq i32 %c133, 0
  %e133 = call i32 @report(i1 %ok133, ptr @ssse3_pmul_hr_sw_128_avx_1_name)
  %s133 = add i32 %s132, %e133
  call void @avx2_pmul_hr_sw(ptr %out, ptr @avx2_pmul_hr_sw_0_a, ptr @avx2_pmul_hr_sw_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c134 = call i32 @memcmp(ptr %out, ptr @avx2_pmul_hr_sw_0_r, i64 32)
  %ok134 = icmp eq i32 %c134, 0
  %e134 = call i32 @report(i1 %ok134, ptr @avx2_pmul_hr_sw_0_name)
  %s134 = add i32 %s133, %e134
  call void @avx2_pmul_hr_sw(ptr %out, ptr @avx2_pmul_hr_sw_1_a, ptr @avx2_pmul_hr_sw_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c135 = call i32 @memcmp(ptr %out, ptr @avx2_pmul_hr_sw_1_r, i64 32)
  %ok135 = icmp eq i32 %c135, 0
  %e135 = call i32 @report(i1 %ok135, ptr @avx2_pmul_hr_sw_1_name)
  %s135 = add i32 %s134, %e135
  call void @sse2_pavg_b_avx(ptr %out, ptr @sse2_pavg_b_avx_0_a, ptr @sse2_pavg_b_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c136 = call i32 @memcmp(ptr %out, ptr @sse2_pavg_b_avx_0_r, i64 16)
  %ok136 = icmp eq i32 %c136, 0
  %e136 = call i32 @report(i1 %ok136, ptr @sse2_pavg_b_avx_0_name)
  %s136 = add i32 %s135, %e136
  call void @sse2_pavg_b_avx(ptr %out, ptr @sse2_pavg_b_avx_1_a, ptr @sse2_pavg_b_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c137 = call i32 @memcmp(ptr %out, ptr @sse2_pavg_b_avx_1_r, i64 16)
  %ok137 = icmp eq i32 %c137, 0
  %e137 = call i32 @report(i1 %ok137, ptr @sse2_pavg_b_avx_1_name)
  %s137 = add i32 %s136, %e137
  call void @avx2_pavg_b(ptr %out, ptr @avx2_pavg_b_0_a, ptr @avx2_pavg_b_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c138 = call i32 @memcmp(ptr %out, ptr @avx2_pavg_b_0_r, i64 32)
  %ok138 = icmp eq i32 %c138, 0
  %e138 = call i32 @report(i1 %ok138, ptr @avx2_pavg_b_0_name)
  %s138 = add i32 %s137, %e138
  call void @avx2_pavg_b(ptr %out, ptr @avx2_pavg_b_1_a, ptr @avx2_pavg_b_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c139 = call i32 @memcmp(ptr %out, ptr @avx2_pavg_b_1_r, i64 32)
  %ok139 = icmp eq i32 %c139, 0
  %e139 = call i32 @report(i1 %ok139, ptr @avx2_pavg_b_1_name)
  %s139 = add i32 %s138, %e139
  call void @ssse3_psign_b_128_avx(ptr %out, ptr @ssse3_psign_b_128_avx_0_a, ptr @ssse3_psign_b_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c140 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_b_128_avx_0_r, i64 16)
  %ok140 = icmp eq i32 %c140, 0
  %e140 = call i32 @report(i1 %ok140, ptr @ssse3_psign_b_128_avx_0_name)
  %s140 = add i32 %s139, %e140
  call void @ssse3_psign_b_128_avx(ptr %out, ptr @ssse3_psign_b_128_avx_1_a, ptr @ssse3_psign_b_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c141 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_b_128_avx_1_r, i64 16)
  %ok141 = icmp eq i32 %c141, 0
  %e141 = call i32 @report(i1 %ok141, ptr @ssse3_psign_b_128_avx_1_name)
  %s141 = add i32 %s140, %e141
  call void @avx2_psign_b(ptr %out, ptr @avx2_psign_b_0_a, ptr @avx2_psign_b_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c142 = call i32 @memcmp(ptr %out, ptr @avx2_psign_b_0_r, i64 32)
  %ok142 = icmp eq i32 %c142, 0
  %e142 = call i32 @report(i1 %ok142, ptr @avx2_psign_b_0_name)
  %s142 = add i32 %s141, %e142
  call void @avx2_psign_b(ptr %out, ptr @avx2_psign_b_1_a, ptr @avx2_psign_b_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c143 = call i32 @memcmp(ptr %out, ptr @avx2_psign_b_1_r, i64 32)
  %ok143 = icmp eq i32 %c143, 0
  %e143 = call i32 @report(i1 %ok143, ptr @avx2_psign_b_1_name)
  %s143 = add i32 %s142, %e143
  call void @sse2_pavg_w_avx(ptr %out, ptr @sse2_pavg_w_avx_0_a, ptr @sse2_pavg_w_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c144 = call i32 @memcmp(ptr %out, ptr @sse2_pavg_w_avx_0_r, i64 16)
  %ok144 = icmp eq i32 %c144, 0
  %e144 = call i32 @report(i1 %ok144, ptr @sse2_pavg_w_avx_0_name)
  %s144 = add i32 %s143, %e144
  call void @sse2_pavg_w_avx(ptr %out, ptr @sse2_pavg_w_avx_1_a, ptr @sse2_pavg_w_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c145 = call i32 @memcmp(ptr %out, ptr @sse2_pavg_w_avx_1_r, i64 16)
  %ok145 = icmp eq i32 %c145, 0
  %e145 = call i32 @report(i1 %ok145, ptr @sse2_pavg_w_avx_1_name)
  %s145 = add i32 %s144, %e145
  call void @avx2_pavg_w(ptr %out, ptr @avx2_pavg_w_0_a, ptr @avx2_pavg_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c146 = call i32 @memcmp(ptr %out, ptr @avx2_pavg_w_0_r, i64 32)
  %ok146 = icmp eq i32 %c146, 0
  %e146 = call i32 @report(i1 %ok146, ptr @avx2_pavg_w_0_name)
  %s146 = add i32 %s145, %e146
  call void @avx2_pavg_w(ptr %out, ptr @avx2_pavg_w_1_a, ptr @avx2_pavg_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c147 = call i32 @memcmp(ptr %out, ptr @avx2_pavg_w_1_r, i64 32)
  %ok147 = icmp eq i32 %c147, 0
  %e147 = call i32 @report(i1 %ok147, ptr @avx2_pavg_w_1_name)
  %s147 = add i32 %s146, %e147
  call void @ssse3_psign_w_128_avx(ptr %out, ptr @ssse3_psign_w_128_avx_0_a, ptr @ssse3_psign_w_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c148 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_w_128_avx_0_r, i64 16)
  %ok148 = icmp eq i32 %c148, 0
  %e148 = call i32 @report(i1 %ok148, ptr @ssse3_psign_w_128_avx_0_name)
  %s148 = add i32 %s147, %e148
  call void @ssse3_psign_w_128_avx(ptr %out, ptr @ssse3_psign_w_128_avx_1_a, ptr @ssse3_psign_w_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c149 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_w_128_avx_1_r, i64 16)
  %ok149 = icmp eq i32 %c149, 0
  %e149 = call i32 @report(i1 %ok149, ptr @ssse3_psign_w_128_avx_1_name)
  %s149 = add i32 %s148, %e149
  call void @avx2_psign_w(ptr %out, ptr @avx2_psign_w_0_a, ptr @avx2_psign_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c150 = call i32 @memcmp(ptr %out, ptr @avx2_psign_w_0_r, i64 32)
  %ok150 = icmp eq i32 %c150, 0
  %e150 = call i32 @report(i1 %ok150, ptr @avx2_psign_w_0_name)
  %s150 = add i32 %s149, %e150
  call void @avx2_psign_w(ptr %out, ptr @avx2_psign_w_1_a, ptr @avx2_psign_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c151 = call i32 @memcmp(ptr %out, ptr @avx2_psign_w_1_r, i64 32)
  %ok151 = icmp eq i32 %c151, 0
  %e151 = call i32 @report(i1 %ok151, ptr @avx2_psign_w_1_name)
  %s151 = add i32 %s150, %e151
  call void @ssse3_psign_d_128_avx(ptr %out, ptr @ssse3_psign_d_128_avx_0_a, ptr @ssse3_psign_d_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c152 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_d_128_avx_0_r, i64 16)
  %ok152 = icmp eq i32 %c152, 0
  %e152 = call i32 @report(i1 %ok152, ptr @ssse3_psign_d_128_avx_0_name)
  %s152 = add i32 %s151, %e152
  call void @ssse3_psign_d_128_avx(ptr %out, ptr @ssse3_psign_d_128_avx_1_a, ptr @ssse3_psign_d_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c153 = call i32 @memcmp(ptr %out, ptr @ssse3_psign_d_128_avx_1_r, i64 16)
  %ok153 = icmp eq i32 %c153, 0
  %e153 = call i32 @report(i1 %ok153, ptr @ssse3_psign_d_128_avx_1_name)
  %s153 = add i32 %s152, %e153
  call void @avx2_psign_d(ptr %out, ptr @avx2_psign_d_0_a, ptr @avx2_psign_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c154 = call i32 @memcmp(ptr %out, ptr @avx2_psign_d_0_r, i64 32)
  %ok154 = icmp eq i32 %c154, 0
  %e154 = call i32 @report(i1 %ok154, ptr @avx2_psign_d_0_name)
  %s154 = add i32 %s153, %e154
  call void @avx2_psign_d(ptr %out, ptr @avx2_psign_d_1_a, ptr @avx2_psign_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c155 = call i32 @memcmp(ptr %out, ptr @avx2_psign_d_1_r, i64 32)
  %ok155 = icmp eq i32 %c155, 0
  %e155 = call i32 @report(i1 %ok155, ptr @avx2_psign_d_1_name)
  %s155 = add i32 %s154, %e155
  call void @ssse3_phadd_w_128_avx(ptr %out, ptr @ssse3_phadd_w_128_avx_0_a, ptr @ssse3_phadd_w_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c156 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_w_128_avx_0_r, i64 16)
  %ok156 = icmp eq i32 %c156, 0
  %e156 = call i32 @report(i1 %ok156, ptr @ssse3_phadd_w_128_avx_0_name)
  %s156 = add i32 %s155, %e156
  call void @ssse3_phadd_w_128_avx(ptr %out, ptr @ssse3_phadd_w_128_avx_1_a, ptr @ssse3_phadd_w_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c157 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_w_128_avx_1_r, i64 16)
  %ok157 = icmp eq i32 %c157, 0
  %e157 = call i32 @report(i1 %ok157, ptr @ssse3_phadd_w_128_avx_1_name)
  %s157 = add i32 %s156, %e157
  call void @avx2_phadd_w(ptr %out, ptr @avx2_phadd_w_0_a, ptr @avx2_phadd_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c158 = call i32 @memcmp(ptr %out, ptr @avx2_phadd_w_0_r, i64 32)
  %ok158 = icmp eq i32 %c158, 0
  %e158 = call i32 @report(i1 %ok158, ptr @avx2_phadd_w_0_name)
  %s158 = add i32 %s157, %e158
  call void @avx2_phadd_w(ptr %out, ptr @avx2_phadd_w_1_a, ptr @avx2_phadd_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c159 = call i32 @memcmp(ptr %out, ptr @avx2_phadd_w_1_r, i64 32)
  %ok159 = icmp eq i32 %c159, 0
  %e159 = call i32 @report(i1 %ok159, ptr @avx2_phadd_w_1_name)
  %s159 = add i32 %s158, %e159
  call void @ssse3_phadd_d_128_avx(ptr %out, ptr @ssse3_phadd_d_128_avx_0_a, ptr @ssse3_phadd_d_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c160 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_d_128_avx_0_r, i64 16)
  %ok160 = icmp eq i32 %c160, 0
  %e160 = call i32 @report(i1 %ok160, ptr @ssse3_phadd_d_128_avx_0_name)
  %s160 = add i32 %s159, %e160
  call void @ssse3_phadd_d_128_avx(ptr %out, ptr @ssse3_phadd_d_128_avx_1_a, ptr @ssse3_phadd_d_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c161 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_d_128_avx_1_r, i64 16)
  %ok161 = icmp eq i32 %c161, 0
  %e161 = call i32 @report(i1 %ok161, ptr @ssse3_phadd_d_128_avx_1_name)
  %s161 = add i32 %s160, %e161
  call void @avx2_phadd_d(ptr %out, ptr @avx2_phadd_d_0_a, ptr @avx2_phadd_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c162 = call i32 @memcmp(ptr %out, ptr @avx2_phadd_d_0_r, i64 32)
  %ok162 = icmp eq i32 %c162, 0
  %e162 = call i32 @report(i1 %ok162, ptr @avx2_phadd_d_0_name)
  %s162 = add i32 %s161, %e162
  call void @avx2_phadd_d(ptr %out, ptr @avx2_phadd_d_1_a, ptr @avx2_phadd_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c163 = call i32 @memcmp(ptr %out, ptr @avx2_phadd_d_1_r, i64 32)
  %ok163 = icmp eq i32 %c163, 0
  %e163 = call i32 @report(i1 %ok163, ptr @avx2_phadd_d_1_name)
  %s163 = add i32 %s162, %e163
  call void @ssse3_phadd_sw_128_avx(ptr %out, ptr @ssse3_phadd_sw_128_avx_0_a, ptr @ssse3_phadd_sw_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c164 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_sw_128_avx_0_r, i64 16)
  %ok164 = icmp eq i32 %c164, 0
  %e164 = call i32 @report(i1 %ok164, ptr @ssse3_phadd_sw_128_avx_0_name)
  %s164 = add i32 %s163, %e164
  call void @ssse3_phadd_sw_128_avx(ptr %out, ptr @ssse3_phadd_sw_128_avx_1_a, ptr @ssse3_phadd_sw_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c165 = call i32 @memcmp(ptr %out, ptr @ssse3_phadd_sw_128_avx_1_r, i64 16)
  %ok165 = icmp eq i32 %c165, 0
  %e165 = call i32 @report(i1 %ok165, ptr @ssse3_phadd_sw_128_avx_1_name)
  %s165 = add i32 %s164, %e165
  call void @avx2_phadd_sw(ptr %out, ptr @avx2_phadd_sw_0_a, ptr @avx2_phadd_sw_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c166 = call i32 @memcmp(ptr %out, ptr @avx2_phadd_sw_0_r, i64 32)
  %ok166 = icmp eq i32 %c166, 0
  %e166 = call i32 @report(i1 %ok166, ptr @avx2_phadd_sw_0_name)
  %s166 = add i32 %s165, %e166
  call void @avx2_phadd_sw(ptr %out, ptr @avx2_phadd_sw_1_a, ptr @avx2_phadd_sw_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c167 = call i32 @memcmp(ptr %out, ptr @avx2_phadd_sw_1_r, i64 32)
  %ok167 = icmp eq i32 %c167, 0
  %e167 = call i32 @report(i1 %ok167, ptr @avx2_phadd_sw_1_name)
  %s167 = add i32 %s166, %e167
  call void @ssse3_phsub_w_128_avx(ptr %out, ptr @ssse3_phsub_w_128_avx_0_a, ptr @ssse3_phsub_w_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c168 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_w_128_avx_0_r, i64 16)
  %ok168 = icmp eq i32 %c168, 0
  %e168 = call i32 @report(i1 %ok168, ptr @ssse3_phsub_w_128_avx_0_name)
  %s168 = add i32 %s167, %e168
  call void @ssse3_phsub_w_128_avx(ptr %out, ptr @ssse3_phsub_w_128_avx_1_a, ptr @ssse3_phsub_w_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c169 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_w_128_avx_1_r, i64 16)
  %ok169 = icmp eq i32 %c169, 0
  %e169 = call i32 @report(i1 %ok169, ptr @ssse3_phsub_w_128_avx_1_name)
  %s169 = add i32 %s168, %e169
  call void @avx2_phsub_w(ptr %out, ptr @avx2_phsub_w_0_a, ptr @avx2_phsub_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c170 = call i32 @memcmp(ptr %out, ptr @avx2_phsub_w_0_r, i64 32)
  %ok170 = icmp eq i32 %c170, 0
  %e170 = call i32 @report(i1 %ok170, ptr @avx2_phsub_w_0_name)
  %s170 = add i32 %s169, %e170
  call void @avx2_phsub_w(ptr %out, ptr @avx2_phsub_w_1_a, ptr @avx2_phsub_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c171 = call i32 @memcmp(ptr %out, ptr @avx2_phsub_w_1_r, i64 32)
  %ok171 = icmp eq i32 %c171, 0
  %e171 = call i32 @report(i1 %ok171, ptr @avx2_phsub_w_1_name)
  %s171 = add i32 %s170, %e171
  call void @ssse3_phsub_d_128_avx(ptr %out, ptr @ssse3_phsub_d_128_avx_0_a, ptr @ssse3_phsub_d_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c172 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_d_128_avx_0_r, i64 16)
  %ok172 = icmp eq i32 %c172, 0
  %e172 = call i32 @report(i1 %ok172, ptr @ssse3_phsub_d_128_avx_0_name)
  %s172 = add i32 %s171, %e172
  call void @ssse3_phsub_d_128_avx(ptr %out, ptr @ssse3_phsub_d_128_avx_1_a, ptr @ssse3_phsub_d_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c173 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_d_128_avx_1_r, i64 16)
  %ok173 = icmp eq i32 %c173, 0
  %e173 = call i32 @report(i1 %ok173, ptr @ssse3_phsub_d_128_avx_1_name)
  %s173 = add i32 %s172, %e173
  call void @avx2_phsub_d(ptr %out, ptr @avx2_phsub_d_0_a, ptr @avx2_phsub_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c174 = call i32 @memcmp(ptr %out, ptr @avx2_phsub_d_0_r, i64 32)
  %ok174 = icmp eq i32 %c174, 0
  %e174 = call i32 @report(i1 %ok174, ptr @avx2_phsub_d_0_name)
  %s174 = add i32 %s173, %e174
  call void @avx2_phsub_d(ptr %out, ptr @avx2_phsub_d_1_a, ptr @avx2_phsub_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c175 = call i32 @memcmp(ptr %out, ptr @avx2_phsub_d_1_r, i64 32)
  %ok175 = icmp eq i32 %c175, 0
  %e175 = call i32 @report(i1 %ok175, ptr @avx2_phsub_d_1_name)
  %s175 = add i32 %s174, %e175
  call void @ssse3_phsub_sw_128_avx(ptr %out, ptr @ssse3_phsub_sw_128_avx_0_a, ptr @ssse3_phsub_sw_128_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c176 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_sw_128_avx_0_r, i64 16)
  %ok176 = icmp eq i32 %c176, 0
  %e176 = call i32 @report(i1 %ok176, ptr @ssse3_phsub_sw_128_avx_0_name)
  %s176 = add i32 %s175, %e176
  call void @ssse3_phsub_sw_128_avx(ptr %out, ptr @ssse3_phsub_sw_128_avx_1_a, ptr @ssse3_phsub_sw_128_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c177 = call i32 @memcmp(ptr %out, ptr @ssse3_phsub_sw_128_avx_1_r, i64 16)
  %ok177 = icmp eq i32 %c177, 0
  %e177 = call i32 @report(i1 %ok177, ptr @ssse3_phsub_sw_128_avx_1_name)
  %s177 = add i32 %s176, %e177
  call void @avx2_phsub_sw(ptr %out, ptr @avx2_phsub_sw_0_a, ptr @avx2_phsub_sw_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c178 = call i32 @memcmp(ptr %out, ptr @avx2_phsub_sw_0_r, i64 32)
  %ok178 = icmp eq i32 %c178, 0
  %e178 = call i32 @report(i1 %ok178, ptr @avx2_phsub_sw_0_name)
  %s178 = add i32 %s177, %e178
  call void @avx2_phsub_sw(ptr %out, ptr @avx2_phsub_sw_1_a, ptr @avx2_phsub_sw_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c179 = call i32 @memcmp(ptr %out, ptr @avx2_phsub_sw_1_r, i64 32)
  %ok179 = icmp eq i32 %c179, 0
  %e179 = call i32 @report(i1 %ok179, ptr @avx2_phsub_sw_1_name)
  %s179 = add i32 %s178, %e179
  call void @sse3_hadd_ps_avx(ptr %out, ptr @sse3_hadd_ps_avx_0_a, ptr @sse3_hadd_ps_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c180 = call i32 @memcmp(ptr %out, ptr @sse3_hadd_ps_avx_0_r, i64 16)
  %ok180 = icmp eq i32 %c180, 0
  %e180 = call i32 @report(i1 %ok180, ptr @sse3_hadd_ps_avx_0_name)
  %s180 = add i32 %s179, %e180
  call void @sse3_hadd_ps_avx(ptr %out, ptr @sse3_hadd_ps_avx_1_a, ptr @sse3_hadd_ps_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c181 = call i32 @memcmp(ptr %out, ptr @sse3_hadd_ps_avx_1_r, i64 16)
  %ok181 = icmp eq i32 %c181, 0
  %e181 = call i32 @report(i1 %ok181, ptr @sse3_hadd_ps_avx_1_name)
  %s181 = add i32 %s180, %e181
  call void @avx_hadd_ps_256(ptr %out, ptr @avx_hadd_ps_256_0_a, ptr @avx_hadd_ps_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c182 = call i32 @memcmp(ptr %out, ptr @avx_hadd_ps_256_0_r, i64 32)
  %ok182 = icmp eq i32 %c182, 0
  %e182 = call i32 @report(i1 %ok182, ptr @avx_hadd_ps_256_0_name)
  %s182 = add i32 %s181, %e182
  call void @avx_hadd_ps_256(ptr %out, ptr @avx_hadd_ps_256_1_a, ptr @avx_hadd_ps_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c183 = call i32 @memcmp(ptr %out, ptr @avx_hadd_ps_256_1_r, i64 32)
  %ok183 = icmp eq i32 %c183, 0
  %e183 = call i32 @report(i1 %ok183, ptr @avx_hadd_ps_256_1_name)
  %s183 = add i32 %s182, %e183
  call void @sse3_hadd_pd_avx(ptr %out, ptr @sse3_hadd_pd_avx_0_a, ptr @sse3_hadd_pd_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c184 = call i32 @memcmp(ptr %out, ptr @sse3_hadd_pd_avx_0_r, i64 16)
  %ok184 = icmp eq i32 %c184, 0
  %e184 = call i32 @report(i1 %ok184, ptr @sse3_hadd_pd_avx_0_name)
  %s184 = add i32 %s183, %e184
  call void @sse3_hadd_pd_avx(ptr %out, ptr @sse3_hadd_pd_avx_1_a, ptr @sse3_hadd_pd_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c185 = call i32 @memcmp(ptr %out, ptr @sse3_hadd_pd_avx_1_r, i64 16)
  %ok185 = icmp eq i32 %c185, 0
  %e185 = call i32 @report(i1 %ok185, ptr @sse3_hadd_pd_avx_1_name)
  %s185 = add i32 %s184, %e185
  call void @avx_hadd_pd_256(ptr %out, ptr @avx_hadd_pd_256_0_a, ptr @avx_hadd_pd_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c186 = call i32 @memcmp(ptr %out, ptr @avx_hadd_pd_256_0_r, i64 32)
  %ok186 = icmp eq i32 %c186, 0
  %e186 = call i32 @report(i1 %ok186, ptr @avx_hadd_pd_256_0_name)
  %s186 = add i32 %s185, %e186
  call void @avx_hadd_pd_256(ptr %out, ptr @avx_hadd_pd_256_1_a, ptr @avx_hadd_pd_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c187 = call i32 @memcmp(ptr %out, ptr @avx_hadd_pd_256_1_r, i64 32)
  %ok187 = icmp eq i32 %c187, 0
  %e187 = call i32 @report(i1 %ok187, ptr @avx_hadd_pd_256_1_name)
  %s187 = add i32 %s186, %e187
  call void @sse3_hsub_ps_avx(ptr %out, ptr @sse3_hsub_ps_avx_0_a, ptr @sse3_hsub_ps_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c188 = call i32 @memcmp(ptr %out, ptr @sse3_hsub_ps_avx_0_r, i64 16)
  %ok188 = icmp eq i32 %c188, 0
  %e188 = call i32 @report(i1 %ok188, ptr @sse3_hsub_ps_avx_0_name)
  %s188 = add i32 %s187, %e188
  call void @sse3_hsub_ps_avx(ptr %out, ptr @sse3_hsub_ps_avx_1_a, ptr @sse3_hsub_ps_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c189 = call i32 @memcmp(ptr %out, ptr @sse3_hsub_ps_avx_1_r, i64 16)
  %ok189 = icmp eq i32 %c189, 0
  %e189 = call i32 @report(i1 %ok189, ptr @sse3_hsub_ps_avx_1_name)
  %s189 = add i32 %s188, %e189
  call void @avx_hsub_ps_256(ptr %out, ptr @avx_hsub_ps_256_0_a, ptr @avx_hsub_ps_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c190 = call i32 @memcmp(ptr %out, ptr @avx_hsub_ps_256_0_r, i64 32)
  %ok190 = icmp eq i32 %c190, 0
  %e190 = call i32 @report(i1 %ok190, ptr @avx_hsub_ps_256_0_name)
  %s190 = add i32 %s189, %e190
  call void @avx_hsub_ps_256(ptr %out, ptr @avx_hsub_ps_256_1_a, ptr @avx_hsub_ps_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c191 = call i32 @memcmp(ptr %out, ptr @avx_hsub_ps_256_1_r, i64 32)
  %ok191 = icmp eq i32 %c191, 0
  %e191 = call i32 @report(i1 %ok191, ptr @avx_hsub_ps_256_1_name)
  %s191 = add i32 %s190, %e191
  call void @sse3_hsub_pd_avx(ptr %out, ptr @sse3_hsub_pd_avx_0_a, ptr @sse3_hsub_pd_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c192 = call i32 @memcmp(ptr %out, ptr @sse3_hsub_pd_avx_0_r, i64 16)
  %ok192 = icmp eq i32 %c192, 0
  %e192 = call i32 @report(i1 %ok192, ptr @sse3_hsub_pd_avx_0_name)
  %s192 = add i32 %s191, %e192
  call void @sse3_hsub_pd_avx(ptr %out, ptr @sse3_hsub_pd_avx_1_a, ptr @sse3_hsub_pd_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c193 = call i32 @memcmp(ptr %out, ptr @sse3_hsub_pd_avx_1_r, i64 16)
  %ok193 = icmp eq i32 %c193, 0
  %e193 = call i32 @report(i1 %ok193, ptr @sse3_hsub_pd_avx_1_name)
  %s193 = add i32 %s192, %e193
  call void @avx_hsub_pd_256(ptr %out, ptr @avx_hsub_pd_256_0_a, ptr @avx_hsub_pd_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c194 = call i32 @memcmp(ptr %out, ptr @avx_hsub_pd_256_0_r, i64 32)
  %ok194 = icmp eq i32 %c194, 0
  %e194 = call i32 @report(i1 %ok194, ptr @avx_hsub_pd_256_0_name)
  %s194 = add i32 %s193, %e194
  call void @avx_hsub_pd_256(ptr %out, ptr @avx_hsub_pd_256_1_a, ptr @avx_hsub_pd_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c195 = call i32 @memcmp(ptr %out, ptr @avx_hsub_pd_256_1_r, i64 32)
  %ok195 = icmp eq i32 %c195, 0
  %e195 = call i32 @report(i1 %ok195, ptr @avx_hsub_pd_256_1_name)
  %s195 = add i32 %s194, %e195
  call void @avx2_psllv_d(ptr %out, ptr @avx2_psllv_d_0_a, ptr @avx2_psllv_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c196 = call i32 @memcmp(ptr %out, ptr @avx2_psllv_d_0_r, i64 16)
  %ok196 = icmp eq i32 %c196, 0
  %e196 = call i32 @report(i1 %ok196, ptr @avx2_psllv_d_0_name)
  %s196 = add i32 %s195, %e196
  call void @avx2_psllv_d(ptr %out, ptr @avx2_psllv_d_1_a, ptr @avx2_psllv_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c197 = call i32 @memcmp(ptr %out, ptr @avx2_psllv_d_1_r, i64 16)
  %ok197 = icmp eq i32 %c197, 0
  %e197 = call i32 @report(i1 %ok197, ptr @avx2_psllv_d_1_name)
  %s197 = add i32 %s196, %e197
  call void @avx2_psllv_d_256(ptr %out, ptr @avx2_psllv_d_256_0_a, ptr @avx2_psllv_d_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c198 = call i32 @memcmp(ptr %out, ptr @avx2_psllv_d_256_0_r, i64 32)
  %ok198 = icmp eq i32 %c198, 0
  %e198 = call i32 @report(i1 %ok198, ptr @avx2_psllv_d_256_0_name)
  %s198 = add i32 %s197, %e198
  call void @avx2_psllv_d_256(ptr %out, ptr @avx2_psllv_d_256_1_a, ptr @avx2_psllv_d_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c199 = call i32 @memcmp(ptr %out, ptr @avx2_psllv_d_256_1_r, i64 32)
  %ok199 = icmp eq i32 %c199, 0
  %e199 = call i32 @report(i1 %ok199, ptr @avx2_psllv_d_256_1_name)
  %s199 = add i32 %s198, %e199
  call void @avx2_psllv_q(ptr %out, ptr @avx2_psllv_q_0_a, ptr @avx2_psllv_q_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c200 = call i32 @memcmp(ptr %out, ptr @avx2_psllv_q_0_r, i64 16)
  %ok200 = icmp eq i32 %c200, 0
  %e200 = call i32 @report(i1 %ok200, ptr @avx2_psllv_q_0_name)
  %s200 = add i32 %s199, %e200
  call void @avx2_psllv_q(ptr %out, ptr @avx2_psllv_q_1_a, ptr @avx2_psllv_q_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c201 = call i32 @memcmp(ptr %out, ptr @avx2_psllv_q_1_r, i64 16)
  %ok201 = icmp eq i32 %c201, 0
  %e201 = call i32 @report(i1 %ok201, ptr @avx2_psllv_q_1_name)
  %s201 = add i32 %s200, %e201
  call void @avx2_psllv_q_256(ptr %out, ptr @avx2_psllv_q_256_0_a, ptr @avx2_psllv_q_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c202 = call i32 @memcmp(ptr %out, ptr @avx2_psllv_q_256_0_r, i64 32)
  %ok202 = icmp eq i32 %c202, 0
  %e202 = call i32 @report(i1 %ok202, ptr @avx2_psllv_q_256_0_name)
  %s202 = add i32 %s201, %e202
  call void @avx2_psllv_q_256(ptr %out, ptr @avx2_psllv_q_256_1_a, ptr @avx2_psllv_q_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c203 = call i32 @memcmp(ptr %out, ptr @avx2_psllv_q_256_1_r, i64 32)
  %ok203 = icmp eq i32 %c203, 0
  %e203 = call i32 @report(i1 %ok203, ptr @avx2_psllv_q_256_1_name)
  %s203 = add i32 %s202, %e203
  call void @avx2_psrlv_d(ptr %out, ptr @avx2_psrlv_d_0_a, ptr @avx2_psrlv_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c204 = call i32 @memcmp(ptr %out, ptr @avx2_psrlv_d_0_r, i64 16)
  %ok204 = icmp eq i32 %c204, 0
  %e204 = call i32 @report(i1 %ok204, ptr @avx2_psrlv_d_0_name)
  %s204 = add i32 %s203, %e204
  call void @avx2_psrlv_d(ptr %out, ptr @avx2_psrlv_d_1_a, ptr @avx2_psrlv_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c205 = call i32 @memcmp(ptr %out, ptr @avx2_psrlv_d_1_r, i64 16)
  %ok205 = icmp eq i32 %c205, 0
  %e205 = call i32 @report(i1 %ok205, ptr @avx2_psrlv_d_1_name)
  %s205 = add i32 %s204, %e205
  call void @avx2_psrlv_d_256(ptr %out, ptr @avx2_psrlv_d_256_0_a, ptr @avx2_psrlv_d_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c206 = call i32 @memcmp(ptr %out, ptr @avx2_psrlv_d_256_0_r, i64 32)
  %ok206 = icmp eq i32 %c206, 0
  %e206 = call i32 @report(i1 %ok206, ptr @avx2_psrlv_d_256_0_name)
  %s206 = add i32 %s205, %e206
  call void @avx2_psrlv_d_256(ptr %out, ptr @avx2_psrlv_d_256_1_a, ptr @avx2_psrlv_d_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c207 = call i32 @memcmp(ptr %out, ptr @avx2_psrlv_d_256_1_r, i64 32)
  %ok207 = icmp eq i32 %c207, 0
  %e207 = call i32 @report(i1 %ok207, ptr @avx2_psrlv_d_256_1_name)
  %s207 = add i32 %s206, %e207
  call void @avx2_psrlv_q(ptr %out, ptr @avx2_psrlv_q_0_a, ptr @avx2_psrlv_q_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c208 = call i32 @memcmp(ptr %out, ptr @avx2_psrlv_q_0_r, i64 16)
  %ok208 = icmp eq i32 %c208, 0
  %e208 = call i32 @report(i1 %ok208, ptr @avx2_psrlv_q_0_name)
  %s208 = add i32 %s207, %e208
  call void @avx2_psrlv_q(ptr %out, ptr @avx2_psrlv_q_1_a, ptr @avx2_psrlv_q_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c209 = call i32 @memcmp(ptr %out, ptr @avx2_psrlv_q_1_r, i64 16)
  %ok209 = icmp eq i32 %c209, 0
  %e209 = call i32 @report(i1 %ok209, ptr @avx2_psrlv_q_1_name)
  %s209 = add i32 %s208, %e209
  call void @avx2_psrlv_q_256(ptr %out, ptr @avx2_psrlv_q_256_0_a, ptr @avx2_psrlv_q_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c210 = call i32 @memcmp(ptr %out, ptr @avx2_psrlv_q_256_0_r, i64 32)
  %ok210 = icmp eq i32 %c210, 0
  %e210 = call i32 @report(i1 %ok210, ptr @avx2_psrlv_q_256_0_name)
  %s210 = add i32 %s209, %e210
  call void @avx2_psrlv_q_256(ptr %out, ptr @avx2_psrlv_q_256_1_a, ptr @avx2_psrlv_q_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c211 = call i32 @memcmp(ptr %out, ptr @avx2_psrlv_q_256_1_r, i64 32)
  %ok211 = icmp eq i32 %c211, 0
  %e211 = call i32 @report(i1 %ok211, ptr @avx2_psrlv_q_256_1_name)
  %s211 = add i32 %s210, %e211
  call void @avx2_psrav_d(ptr %out, ptr @avx2_psrav_d_0_a, ptr @avx2_psrav_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c212 = call i32 @memcmp(ptr %out, ptr @avx2_psrav_d_0_r, i64 16)
  %ok212 = icmp eq i32 %c212, 0
  %e212 = call i32 @report(i1 %ok212, ptr @avx2_psrav_d_0_name)
  %s212 = add i32 %s211, %e212
  call void @avx2_psrav_d(ptr %out, ptr @avx2_psrav_d_1_a, ptr @avx2_psrav_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c213 = call i32 @memcmp(ptr %out, ptr @avx2_psrav_d_1_r, i64 16)
  %ok213 = icmp eq i32 %c213, 0
  %e213 = call i32 @report(i1 %ok213, ptr @avx2_psrav_d_1_name)
  %s213 = add i32 %s212, %e213
  call void @avx2_psrav_d_256(ptr %out, ptr @avx2_psrav_d_256_0_a, ptr @avx2_psrav_d_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c214 = call i32 @memcmp(ptr %out, ptr @avx2_psrav_d_256_0_r, i64 32)
  %ok214 = icmp eq i32 %c214, 0
  %e214 = call i32 @report(i1 %ok214, ptr @avx2_psrav_d_256_0_name)
  %s214 = add i32 %s213, %e214
  call void @avx2_psrav_d_256(ptr %out, ptr @avx2_psrav_d_256_1_a, ptr @avx2_psrav_d_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c215 = call i32 @memcmp(ptr %out, ptr @avx2_psrav_d_256_1_r, i64 32)
  %ok215 = icmp eq i32 %c215, 0
  %e215 = call i32 @report(i1 %ok215, ptr @avx2_psrav_d_256_1_name)
  %s215 = add i32 %s214, %e215
  call void @avx_vpermilvar_ps(ptr %out, ptr @avx_vpermilvar_ps_0_a, ptr @avx_vpermilvar_ps_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c216 = call i32 @memcmp(ptr %out, ptr @avx_vpermilvar_ps_0_r, i64 16)
  %ok216 = icmp eq i32 %c216, 0
  %e216 = call i32 @report(i1 %ok216, ptr @avx_vpermilvar_ps_0_name)
  %s216 = add i32 %s215, %e216
  call void @avx_vpermilvar_ps(ptr %out, ptr @avx_vpermilvar_ps_1_a, ptr @avx_vpermilvar_ps_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c217 = call i32 @memcmp(ptr %out, ptr @avx_vpermilvar_ps_1_r, i64 16)
  %ok217 = icmp eq i32 %c217, 0
  %e217 = call i32 @report(i1 %ok217, ptr @avx_vpermilvar_ps_1_name)
  %s217 = add i32 %s216, %e217
  call void @avx_vpermilvar_ps_256(ptr %out, ptr @avx_vpermilvar_ps_256_0_a, ptr @avx_vpermilvar_ps_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c218 = call i32 @memcmp(ptr %out, ptr @avx_vpermilvar_ps_256_0_r, i64 32)
  %ok218 = icmp eq i32 %c218, 0
  %e218 = call i32 @report(i1 %ok218, ptr @avx_vpermilvar_ps_256_0_name)
  %s218 = add i32 %s217, %e218
  call void @avx_vpermilvar_ps_256(ptr %out, ptr @avx_vpermilvar_ps_256_1_a, ptr @avx_vpermilvar_ps_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c219 = call i32 @memcmp(ptr %out, ptr @avx_vpermilvar_ps_256_1_r, i64 32)
  %ok219 = icmp eq i32 %c219, 0
  %e219 = call i32 @report(i1 %ok219, ptr @avx_vpermilvar_ps_256_1_name)
  %s219 = add i32 %s218, %e219
  call void @avx_vpermilvar_pd(ptr %out, ptr @avx_vpermilvar_pd_0_a, ptr @avx_vpermilvar_pd_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c220 = call i32 @memcmp(ptr %out, ptr @avx_vpermilvar_pd_0_r, i64 16)
  %ok220 = icmp eq i32 %c220, 0
  %e220 = call i32 @report(i1 %ok220, ptr @avx_vpermilvar_pd_0_name)
  %s220 = add i32 %s219, %e220
  call void @avx_vpermilvar_pd(ptr %out, ptr @avx_vpermilvar_pd_1_a, ptr @avx_vpermilvar_pd_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c221 = call i32 @memcmp(ptr %out, ptr @avx_vpermilvar_pd_1_r, i64 16)
  %ok221 = icmp eq i32 %c221, 0
  %e221 = call i32 @report(i1 %ok221, ptr @avx_vpermilvar_pd_1_name)
  %s221 = add i32 %s220, %e221
  call void @avx_vpermilvar_pd_256(ptr %out, ptr @avx_vpermilvar_pd_256_0_a, ptr @avx_vpermilvar_pd_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c222 = call i32 @memcmp(ptr %out, ptr @avx_vpermilvar_pd_256_0_r, i64 32)
  %ok222 = icmp eq i32 %c222, 0
  %e222 = call i32 @report(i1 %ok222, ptr @avx_vpermilvar_pd_256_0_name)
  %s222 = add i32 %s221, %e222
  call void @avx_vpermilvar_pd_256(ptr %out, ptr @avx_vpermilvar_pd_256_1_a, ptr @avx_vpermilvar_pd_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c223 = call i32 @memcmp(ptr %out, ptr @avx_vpermilvar_pd_256_1_r, i64 32)
  %ok223 = icmp eq i32 %c223, 0
  %e223 = call i32 @report(i1 %ok223, ptr @avx_vpermilvar_pd_256_1_name)
  %s223 = add i32 %s222, %e223
  call void @avx2_permd(ptr %out, ptr @avx2_permd_0_a, ptr @avx2_permd_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c224 = call i32 @memcmp(ptr %out, ptr @avx2_permd_0_r, i64 32)
  %ok224 = icmp eq i32 %c224, 0
  %e224 = call i32 @report(i1 %ok224, ptr @avx2_permd_0_name)
  %s224 = add i32 %s223, %e224
  call void @avx2_permd(ptr %out, ptr @avx2_permd_1_a, ptr @avx2_permd_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c225 = call i32 @memcmp(ptr %out, ptr @avx2_permd_1_r, i64 32)
  %ok225 = icmp eq i32 %c225, 0
  %e225 = call i32 @report(i1 %ok225, ptr @avx2_permd_1_name)
  %s225 = add i32 %s224, %e225
  call void @avx2_permps(ptr %out, ptr @avx2_permps_0_a, ptr @avx2_permps_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c226 = call i32 @memcmp(ptr %out, ptr @avx2_permps_0_r, i64 32)
  %ok226 = icmp eq i32 %c226, 0
  %e226 = call i32 @report(i1 %ok226, ptr @avx2_permps_0_name)
  %s226 = add i32 %s225, %e226
  call void @avx2_permps(ptr %out, ptr @avx2_permps_1_a, ptr @avx2_permps_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c227 = call i32 @memcmp(ptr %out, ptr @avx2_permps_1_r, i64 32)
  %ok227 = icmp eq i32 %c227, 0
  %e227 = call i32 @report(i1 %ok227, ptr @avx2_permps_1_name)
  %s227 = add i32 %s226, %e227
  call void @sse2_psll_w_avx(ptr %out, ptr @sse2_psll_w_avx_0_a, ptr @sse2_psll_w_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c228 = call i32 @memcmp(ptr %out, ptr @sse2_psll_w_avx_0_r, i64 16)
  %ok228 = icmp eq i32 %c228, 0
  %e228 = call i32 @report(i1 %ok228, ptr @sse2_psll_w_avx_0_name)
  %s228 = add i32 %s227, %e228
  call void @sse2_psll_w_avx(ptr %out, ptr @sse2_psll_w_avx_1_a, ptr @sse2_psll_w_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c229 = call i32 @memcmp(ptr %out, ptr @sse2_psll_w_avx_1_r, i64 16)
  %ok229 = icmp eq i32 %c229, 0
  %e229 = call i32 @report(i1 %ok229, ptr @sse2_psll_w_avx_1_name)
  %s229 = add i32 %s228, %e229
  call void @sse2_psll_w_avx(ptr %out, ptr @sse2_psll_w_avx_2_a, ptr @sse2_psll_w_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c230 = call i32 @memcmp(ptr %out, ptr @sse2_psll_w_avx_2_r, i64 16)
  %ok230 = icmp eq i32 %c230, 0
  %e230 = call i32 @report(i1 %ok230, ptr @sse2_psll_w_avx_2_name)
  %s230 = add i32 %s229, %e230
  call void @sse2_pslli_w_avx(ptr %out, ptr @sse2_pslli_w_avx_0_a, ptr @sse2_pslli_w_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c231 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_w_avx_0_r, i64 16)
  %ok231 = icmp eq i32 %c231, 0
  %e231 = call i32 @report(i1 %ok231, ptr @sse2_pslli_w_avx_0_name)
  %s231 = add i32 %s230, %e231
  call void @sse2_pslli_w_avx(ptr %out, ptr @sse2_pslli_w_avx_1_a, ptr @sse2_pslli_w_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c232 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_w_avx_1_r, i64 16)
  %ok232 = icmp eq i32 %c232, 0
  %e232 = call i32 @report(i1 %ok232, ptr @sse2_pslli_w_avx_1_name)
  %s232 = add i32 %s231, %e232
  call void @avx2_psll_w(ptr %out, ptr @avx2_psll_w_0_a, ptr @avx2_psll_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c233 = call i32 @memcmp(ptr %out, ptr @avx2_psll_w_0_r, i64 32)
  %ok233 = icmp eq i32 %c233, 0
  %e233 = call i32 @report(i1 %ok233, ptr @avx2_psll_w_0_name)
  %s233 = add i32 %s232, %e233
  call void @avx2_psll_w(ptr %out, ptr @avx2_psll_w_1_a, ptr @avx2_psll_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c234 = call i32 @memcmp(ptr %out, ptr @avx2_psll_w_1_r, i64 32)
  %ok234 = icmp eq i32 %c234, 0
  %e234 = call i32 @report(i1 %ok234, ptr @avx2_psll_w_1_name)
  %s234 = add i32 %s233, %e234
  call void @avx2_psll_w(ptr %out, ptr @avx2_psll_w_2_a, ptr @avx2_psll_w_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c235 = call i32 @memcmp(ptr %out, ptr @avx2_psll_w_2_r, i64 32)
  %ok235 = icmp eq i32 %c235, 0
  %e235 = call i32 @report(i1 %ok235, ptr @avx2_psll_w_2_name)
  %s235 = add i32 %s234, %e235
  call void @avx2_pslli_w(ptr %out, ptr @avx2_pslli_w_0_a, ptr @avx2_pslli_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c236 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_w_0_r, i64 32)
  %ok236 = icmp eq i32 %c236, 0
  %e236 = call i32 @report(i1 %ok236, ptr @avx2_pslli_w_0_name)
  %s236 = add i32 %s235, %e236
  call void @avx2_pslli_w(ptr %out, ptr @avx2_pslli_w_1_a, ptr @avx2_pslli_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c237 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_w_1_r, i64 32)
  %ok237 = icmp eq i32 %c237, 0
  %e237 = call i32 @report(i1 %ok237, ptr @avx2_pslli_w_1_name)
  %s237 = add i32 %s236, %e237
  call void @avx2_pslli_w_3(ptr %out, ptr @avx2_pslli_w_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c238 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_w_3_r, i64 32)
  %ok238 = icmp eq i32 %c238, 0
  %e238 = call i32 @report(i1 %ok238, ptr @avx2_pslli_w_3_name)
  %s238 = add i32 %s237, %e238
  call void @avx2_pslli_w_1000(ptr %out, ptr @avx2_pslli_w_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c239 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_w_1000_r, i64 32)
  %ok239 = icmp eq i32 %c239, 0
  %e239 = call i32 @report(i1 %ok239, ptr @avx2_pslli_w_1000_name)
  %s239 = add i32 %s238, %e239
  call void @sse2_psll_d_avx(ptr %out, ptr @sse2_psll_d_avx_0_a, ptr @sse2_psll_d_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c240 = call i32 @memcmp(ptr %out, ptr @sse2_psll_d_avx_0_r, i64 16)
  %ok240 = icmp eq i32 %c240, 0
  %e240 = call i32 @report(i1 %ok240, ptr @sse2_psll_d_avx_0_name)
  %s240 = add i32 %s239, %e240
  call void @sse2_psll_d_avx(ptr %out, ptr @sse2_psll_d_avx_1_a, ptr @sse2_psll_d_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c241 = call i32 @memcmp(ptr %out, ptr @sse2_psll_d_avx_1_r, i64 16)
  %ok241 = icmp eq i32 %c241, 0
  %e241 = call i32 @report(i1 %ok241, ptr @sse2_psll_d_avx_1_name)
  %s241 = add i32 %s240, %e241
  call void @sse2_psll_d_avx(ptr %out, ptr @sse2_psll_d_avx_2_a, ptr @sse2_psll_d_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c242 = call i32 @memcmp(ptr %out, ptr @sse2_psll_d_avx_2_r, i64 16)
  %ok242 = icmp eq i32 %c242, 0
  %e242 = call i32 @report(i1 %ok242, ptr @sse2_psll_d_avx_2_name)
  %s242 = add i32 %s241, %e242
  call void @sse2_pslli_d_avx(ptr %out, ptr @sse2_pslli_d_avx_0_a, ptr @sse2_pslli_d_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c243 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_d_avx_0_r, i64 16)
  %ok243 = icmp eq i32 %c243, 0
  %e243 = call i32 @report(i1 %ok243, ptr @sse2_pslli_d_avx_0_name)
  %s243 = add i32 %s242, %e243
  call void @sse2_pslli_d_avx(ptr %out, ptr @sse2_pslli_d_avx_1_a, ptr @sse2_pslli_d_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c244 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_d_avx_1_r, i64 16)
  %ok244 = icmp eq i32 %c244, 0
  %e244 = call i32 @report(i1 %ok244, ptr @sse2_pslli_d_avx_1_name)
  %s244 = add i32 %s243, %e244
  call void @avx2_psll_d(ptr %out, ptr @avx2_psll_d_0_a, ptr @avx2_psll_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c245 = call i32 @memcmp(ptr %out, ptr @avx2_psll_d_0_r, i64 32)
  %ok245 = icmp eq i32 %c245, 0
  %e245 = call i32 @report(i1 %ok245, ptr @avx2_psll_d_0_name)
  %s245 = add i32 %s244, %e245
  call void @avx2_psll_d(ptr %out, ptr @avx2_psll_d_1_a, ptr @avx2_psll_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c246 = call i32 @memcmp(ptr %out, ptr @avx2_psll_d_1_r, i64 32)
  %ok246 = icmp eq i32 %c246, 0
  %e246 = call i32 @report(i1 %ok246, ptr @avx2_psll_d_1_name)
  %s246 = add i32 %s245, %e246
  call void @avx2_psll_d(ptr %out, ptr @avx2_psll_d_2_a, ptr @avx2_psll_d_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c247 = call i32 @memcmp(ptr %out, ptr @avx2_psll_d_2_r, i64 32)
  %ok247 = icmp eq i32 %c247, 0
  %e247 = call i32 @report(i1 %ok247, ptr @avx2_psll_d_2_name)
  %s247 = add i32 %s246, %e247
  call void @avx2_pslli_d(ptr %out, ptr @avx2_pslli_d_0_a, ptr @avx2_pslli_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c248 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_d_0_r, i64 32)
  %ok248 = icmp eq i32 %c248, 0
  %e248 = call i32 @report(i1 %ok248, ptr @avx2_pslli_d_0_name)
  %s248 = add i32 %s247, %e248
  call void @avx2_pslli_d(ptr %out, ptr @avx2_pslli_d_1_a, ptr @avx2_pslli_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c249 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_d_1_r, i64 32)
  %ok249 = icmp eq i32 %c249, 0
  %e249 = call i32 @report(i1 %ok249, ptr @avx2_pslli_d_1_name)
  %s249 = add i32 %s248, %e249
  call void @avx2_pslli_d_3(ptr %out, ptr @avx2_pslli_d_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c250 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_d_3_r, i64 32)
  %ok250 = icmp eq i32 %c250, 0
  %e250 = call i32 @report(i1 %ok250, ptr @avx2_pslli_d_3_name)
  %s250 = add i32 %s249, %e250
  call void @avx2_pslli_d_1000(ptr %out, ptr @avx2_pslli_d_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c251 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_d_1000_r, i64 32)
  %ok251 = icmp eq i32 %c251, 0
  %e251 = call i32 @report(i1 %ok251, ptr @avx2_pslli_d_1000_name)
  %s251 = add i32 %s250, %e251
  call void @sse2_psll_q_avx(ptr %out, ptr @sse2_psll_q_avx_0_a, ptr @sse2_psll_q_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c252 = call i32 @memcmp(ptr %out, ptr @sse2_psll_q_avx_0_r, i64 16)
  %ok252 = icmp eq i32 %c252, 0
  %e252 = call i32 @report(i1 %ok252, ptr @sse2_psll_q_avx_0_name)
  %s252 = add i32 %s251, %e252
  call void @sse2_psll_q_avx(ptr %out, ptr @sse2_psll_q_avx_1_a, ptr @sse2_psll_q_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c253 = call i32 @memcmp(ptr %out, ptr @sse2_psll_q_avx_1_r, i64 16)
  %ok253 = icmp eq i32 %c253, 0
  %e253 = call i32 @report(i1 %ok253, ptr @sse2_psll_q_avx_1_name)
  %s253 = add i32 %s252, %e253
  call void @sse2_psll_q_avx(ptr %out, ptr @sse2_psll_q_avx_2_a, ptr @sse2_psll_q_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c254 = call i32 @memcmp(ptr %out, ptr @sse2_psll_q_avx_2_r, i64 16)
  %ok254 = icmp eq i32 %c254, 0
  %e254 = call i32 @report(i1 %ok254, ptr @sse2_psll_q_avx_2_name)
  %s254 = add i32 %s253, %e254
  call void @sse2_pslli_q_avx(ptr %out, ptr @sse2_pslli_q_avx_0_a, ptr @sse2_pslli_q_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c255 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_q_avx_0_r, i64 16)
  %ok255 = icmp eq i32 %c255, 0
  %e255 = call i32 @report(i1 %ok255, ptr @sse2_pslli_q_avx_0_name)
  %s255 = add i32 %s254, %e255
  call void @sse2_pslli_q_avx(ptr %out, ptr @sse2_pslli_q_avx_1_a, ptr @sse2_pslli_q_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c256 = call i32 @memcmp(ptr %out, ptr @sse2_pslli_q_avx_1_r, i64 16)
  %ok256 = icmp eq i32 %c256, 0
  %e256 = call i32 @report(i1 %ok256, ptr @sse2_pslli_q_avx_1_name)
  %s256 = add i32 %s255, %e256
  call void @avx2_psll_q(ptr %out, ptr @avx2_psll_q_0_a, ptr @avx2_psll_q_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c257 = call i32 @memcmp(ptr %out, ptr @avx2_psll_q_0_r, i64 32)
  %ok257 = icmp eq i32 %c257, 0
  %e257 = call i32 @report(i1 %ok257, ptr @avx2_psll_q_0_name)
  %s257 = add i32 %s256, %e257
  call void @avx2_psll_q(ptr %out, ptr @avx2_psll_q_1_a, ptr @avx2_psll_q_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c258 = call i32 @memcmp(ptr %out, ptr @avx2_psll_q_1_r, i64 32)
  %ok258 = icmp eq i32 %c258, 0
  %e258 = call i32 @report(i1 %ok258, ptr @avx2_psll_q_1_name)
  %s258 = add i32 %s257, %e258
  call void @avx2_psll_q(ptr %out, ptr @avx2_psll_q_2_a, ptr @avx2_psll_q_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c259 = call i32 @memcmp(ptr %out, ptr @avx2_psll_q_2_r, i64 32)
  %ok259 = icmp eq i32 %c259, 0
  %e259 = call i32 @report(i1 %ok259, ptr @avx2_psll_q_2_name)
  %s259 = add i32 %s258, %e259
  call void @avx2_pslli_q(ptr %out, ptr @avx2_pslli_q_0_a, ptr @avx2_pslli_q_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c260 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_q_0_r, i64 32)
  %ok260 = icmp eq i32 %c260, 0
  %e260 = call i32 @report(i1 %ok260, ptr @avx2_pslli_q_0_name)
  %s260 = add i32 %s259, %e260
  call void @avx2_pslli_q(ptr %out, ptr @avx2_pslli_q_1_a, ptr @avx2_pslli_q_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c261 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_q_1_r, i64 32)
  %ok261 = icmp eq i32 %c261, 0
  %e261 = call i32 @report(i1 %ok261, ptr @avx2_pslli_q_1_name)
  %s261 = add i32 %s260, %e261
  call void @avx2_pslli_q_3(ptr %out, ptr @avx2_pslli_q_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c262 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_q_3_r, i64 32)
  %ok262 = icmp eq i32 %c262, 0
  %e262 = call i32 @report(i1 %ok262, ptr @avx2_pslli_q_3_name)
  %s262 = add i32 %s261, %e262
  call void @avx2_pslli_q_1000(ptr %out, ptr @avx2_pslli_q_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c263 = call i32 @memcmp(ptr %out, ptr @avx2_pslli_q_1000_r, i64 32)
  %ok263 = icmp eq i32 %c263, 0
  %e263 = call i32 @report(i1 %ok263, ptr @avx2_pslli_q_1000_name)
  %s263 = add i32 %s262, %e263
  call void @sse2_psrl_w_avx(ptr %out, ptr @sse2_psrl_w_avx_0_a, ptr @sse2_psrl_w_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c264 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_w_avx_0_r, i64 16)
  %ok264 = icmp eq i32 %c264, 0
  %e264 = call i32 @report(i1 %ok264, ptr @sse2_psrl_w_avx_0_name)
  %s264 = add i32 %s263, %e264
  call void @sse2_psrl_w_avx(ptr %out, ptr @sse2_psrl_w_avx_1_a, ptr @sse2_psrl_w_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c265 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_w_avx_1_r, i64 16)
  %ok265 = icmp eq i32 %c265, 0
  %e265 = call i32 @report(i1 %ok265, ptr @sse2_psrl_w_avx_1_name)
  %s265 = add i32 %s264, %e265
  call void @sse2_psrl_w_avx(ptr %out, ptr @sse2_psrl_w_avx_2_a, ptr @sse2_psrl_w_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c266 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_w_avx_2_r, i64 16)
  %ok266 = icmp eq i32 %c266, 0
  %e266 = call i32 @report(i1 %ok266, ptr @sse2_psrl_w_avx_2_name)
  %s266 = add i32 %s265, %e266
  call void @sse2_psrli_w_avx(ptr %out, ptr @sse2_psrli_w_avx_0_a, ptr @sse2_psrli_w_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c267 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_w_avx_0_r, i64 16)
  %ok267 = icmp eq i32 %c267, 0
  %e267 = call i32 @report(i1 %ok267, ptr @sse2_psrli_w_avx_0_name)
  %s267 = add i32 %s266, %e267
  call void @sse2_psrli_w_avx(ptr %out, ptr @sse2_psrli_w_avx_1_a, ptr @sse2_psrli_w_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c268 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_w_avx_1_r, i64 16)
  %ok268 = icmp eq i32 %c268, 0
  %e268 = call i32 @report(i1 %ok268, ptr @sse2_psrli_w_avx_1_name)
  %s268 = add i32 %s267, %e268
  call void @avx2_psrl_w(ptr %out, ptr @avx2_psrl_w_0_a, ptr @avx2_psrl_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c269 = call i32 @memcmp(ptr %out, ptr @avx2_psrl_w_0_r, i64 32)
  %ok269 = icmp eq i32 %c269, 0
  %e269 = call i32 @report(i1 %ok269, ptr @avx2_psrl_w_0_name)
  %s269 = add i32 %s268, %e269
  call void @avx2_psrl_w(ptr %out, ptr @avx2_psrl_w_1_a, ptr @avx2_psrl_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c270 = call i32 @memcmp(ptr %out, ptr @avx2_psrl_w_1_r, i64 32)
  %ok270 = icmp eq i32 %c270, 0
  %e270 = call i32 @report(i1 %ok270, ptr @avx2_psrl_w_1_name)
  %s270 = add i32 %s269, %e270
  call void @avx2_psrl_w(ptr %out, ptr @avx2_psrl_w_2_a, ptr @avx2_psrl_w_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c271 = call i32 @memcmp(ptr %out, ptr @avx2_psrl_w_2_r, i64 32)
  %ok271 = icmp eq i32 %c271, 0
  %e271 = call i32 @report(i1 %ok271, ptr @avx2_psrl_w_2_name)
  %s271 = add i32 %s270, %e271
  call void @avx2_psrli_w(ptr %out, ptr @avx2_psrli_w_0_a, ptr @avx2_psrli_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c272 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_w_0_r, i64 32)
  %ok272 = icmp eq i32 %c272, 0
  %e272 = call i32 @report(i1 %ok272, ptr @avx2_psrli_w_0_name)
  %s272 = add i32 %s271, %e272
  call void @avx2_psrli_w(ptr %out, ptr @avx2_psrli_w_1_a, ptr @avx2_psrli_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c273 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_w_1_r, i64 32)
  %ok273 = icmp eq i32 %c273, 0
  %e273 = call i32 @report(i1 %ok273, ptr @avx2_psrli_w_1_name)
  %s273 = add i32 %s272, %e273
  call void @avx2_psrli_w_3(ptr %out, ptr @avx2_psrli_w_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c274 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_w_3_r, i64 32)
  %ok274 = icmp eq i32 %c274, 0
  %e274 = call i32 @report(i1 %ok274, ptr @avx2_psrli_w_3_name)
  %s274 = add i32 %s273, %e274
  call void @avx2_psrli_w_1000(ptr %out, ptr @avx2_psrli_w_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c275 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_w_1000_r, i64 32)
  %ok275 = icmp eq i32 %c275, 0
  %e275 = call i32 @report(i1 %ok275, ptr @avx2_psrli_w_1000_name)
  %s275 = add i32 %s274, %e275
  call void @sse2_psrl_d_avx(ptr %out, ptr @sse2_psrl_d_avx_0_a, ptr @sse2_psrl_d_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c276 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_d_avx_0_r, i64 16)
  %ok276 = icmp eq i32 %c276, 0
  %e276 = call i32 @report(i1 %ok276, ptr @sse2_psrl_d_avx_0_name)
  %s276 = add i32 %s275, %e276
  call void @sse2_psrl_d_avx(ptr %out, ptr @sse2_psrl_d_avx_1_a, ptr @sse2_psrl_d_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c277 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_d_avx_1_r, i64 16)
  %ok277 = icmp eq i32 %c277, 0
  %e277 = call i32 @report(i1 %ok277, ptr @sse2_psrl_d_avx_1_name)
  %s277 = add i32 %s276, %e277
  call void @sse2_psrl_d_avx(ptr %out, ptr @sse2_psrl_d_avx_2_a, ptr @sse2_psrl_d_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c278 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_d_avx_2_r, i64 16)
  %ok278 = icmp eq i32 %c278, 0
  %e278 = call i32 @report(i1 %ok278, ptr @sse2_psrl_d_avx_2_name)
  %s278 = add i32 %s277, %e278
  call void @sse2_psrli_d_avx(ptr %out, ptr @sse2_psrli_d_avx_0_a, ptr @sse2_psrli_d_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c279 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_d_avx_0_r, i64 16)
  %ok279 = icmp eq i32 %c279, 0
  %e279 = call i32 @report(i1 %ok279, ptr @sse2_psrli_d_avx_0_name)
  %s279 = add i32 %s278, %e279
  call void @sse2_psrli_d_avx(ptr %out, ptr @sse2_psrli_d_avx_1_a, ptr @sse2_psrli_d_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c280 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_d_avx_1_r, i64 16)
  %ok280 = icmp eq i32 %c280, 0
  %e280 = call i32 @report(i1 %ok280, ptr @sse2_psrli_d_avx_1_name)
  %s280 = add i32 %s279, %e280
  call void @avx2_psrl_d(ptr %out, ptr @avx2_psrl_d_0_a, ptr @avx2_psrl_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c281 = call i32 @memcmp(ptr %out, ptr @avx2_psrl_d_0_r, i64 32)
  %ok281 = icmp eq i32 %c281, 0
  %e281 = call i32 @report(i1 %ok281, ptr @avx2_psrl_d_0_name)
  %s281 = add i32 %s280, %e281
  call void @avx2_psrl_d(ptr %out, ptr @avx2_psrl_d_1_a, ptr @avx2_psrl_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c282 = call i32 @memcmp(ptr %out, ptr @avx2_psrl_d_1_r, i64 32)
  %ok282 = icmp eq i32 %c282, 0
  %e282 = call i32 @report(i1 %ok282, ptr @avx2_psrl_d_1_name)
  %s282 = add i32 %s281, %e282
  call void @avx2_psrl_d(ptr %out, ptr @avx2_psrl_d_2_a, ptr @avx2_psrl_d_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c283 = call i32 @memcmp(ptr %out, ptr @avx2_psrl_d_2_r, i64 32)
  %ok283 = icmp eq i32 %c283, 0
  %e283 = call i32 @report(i1 %ok283, ptr @avx2_psrl_d_2_name)
  %s283 = add i32 %s282, %e283
  call void @avx2_psrli_d(ptr %out, ptr @avx2_psrli_d_0_a, ptr @avx2_psrli_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c284 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_d_0_r, i64 32)
  %ok284 = icmp eq i32 %c284, 0
  %e284 = call i32 @report(i1 %ok284, ptr @avx2_psrli_d_0_name)
  %s284 = add i32 %s283, %e284
  call void @avx2_psrli_d(ptr %out, ptr @avx2_psrli_d_1_a, ptr @avx2_psrli_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c285 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_d_1_r, i64 32)
  %ok285 = icmp eq i32 %c285, 0
  %e285 = call i32 @report(i1 %ok285, ptr @avx2_psrli_d_1_name)
  %s285 = add i32 %s284, %e285
  call void @avx2_psrli_d_3(ptr %out, ptr @avx2_psrli_d_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c286 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_d_3_r, i64 32)
  %ok286 = icmp eq i32 %c286, 0
  %e286 = call i32 @report(i1 %ok286, ptr @avx2_psrli_d_3_name)
  %s286 = add i32 %s285, %e286
  call void @avx2_psrli_d_1000(ptr %out, ptr @avx2_psrli_d_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c287 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_d_1000_r, i64 32)
  %ok287 = icmp eq i32 %c287, 0
  %e287 = call i32 @report(i1 %ok287, ptr @avx2_psrli_d_1000_name)
  %s287 = add i32 %s286, %e287
  call void @sse2_psrl_q_avx(ptr %out, ptr @sse2_psrl_q_avx_0_a, ptr @sse2_psrl_q_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c288 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_q_avx_0_r, i64 16)
  %ok288 = icmp eq i32 %c288, 0
  %e288 = call i32 @report(i1 %ok288, ptr @sse2_psrl_q_avx_0_name)
  %s288 = add i32 %s287, %e288
  call void @sse2_psrl_q_avx(ptr %out, ptr @sse2_psrl_q_avx_1_a, ptr @sse2_psrl_q_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c289 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_q_avx_1_r, i64 16)
  %ok289 = icmp eq i32 %c289, 0
  %e289 = call i32 @report(i1 %ok289, ptr @sse2_psrl_q_avx_1_name)
  %s289 = add i32 %s288, %e289
  call void @sse2_psrl_q_avx(ptr %out, ptr @sse2_psrl_q_avx_2_a, ptr @sse2_psrl_q_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c290 = call i32 @memcmp(ptr %out, ptr @sse2_psrl_q_avx_2_r, i64 16)
  %ok290 = icmp eq i32 %c290, 0
  %e290 = call i32 @report(i1 %ok290, ptr @sse2_psrl_q_avx_2_name)
  %s290 = add i32 %s289, %e290
  call void @sse2_psrli_q_avx(ptr %out, ptr @sse2_psrli_q_avx_0_a, ptr @sse2_psrli_q_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c291 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_q_avx_0_r, i64 16)
  %ok291 = icmp eq i32 %c291, 0
  %e291 = call i32 @report(i1 %ok291, ptr @sse2_psrli_q_avx_0_name)
  %s291 = add i32 %s290, %e291
  call void @sse2_psrli_q_avx(ptr %out, ptr @sse2_psrli_q_avx_1_a, ptr @sse2_psrli_q_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c292 = call i32 @memcmp(ptr %out, ptr @sse2_psrli_q_avx_1_r, i64 16)
  %ok292 = icmp eq i32 %c292, 0
  %e292 = call i32 @report(i1 %ok292, ptr @sse2_psrli_q_avx_1_name)
  %s292 = add i32 %s291, %e292
  call void @avx2_psrl_q(ptr %out, ptr @avx2_psrl_q_0_a, ptr @avx2_psrl_q_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c293 = call i32 @memcmp(ptr %out, ptr @avx2_psrl_q_0_r, i64 32)
  %ok293 = icmp eq i32 %c293, 0
  %e293 = call i32 @report(i1 %ok293, ptr @avx2_psrl_q_0_name)
  %s293 = add i32 %s292, %e293
  call void @avx2_psrl_q(ptr %out, ptr @avx2_psrl_q_1_a, ptr @avx2_psrl_q_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c294 = call i32 @memcmp(ptr %out, ptr @avx2_psrl_q_1_r, i64 32)
  %ok294 = icmp eq i32 %c294, 0
  %e294 = call i32 @report(i1 %ok294, ptr @avx2_psrl_q_1_name)
  %s294 = add i32 %s293, %e294
  call void @avx2_psrl_q(ptr %out, ptr @avx2_psrl_q_2_a, ptr @avx2_psrl_q_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c295 = call i32 @memcmp(ptr %out, ptr @avx2_psrl_q_2_r, i64 32)
  %ok295 = icmp eq i32 %c295, 0
  %e295 = call i32 @report(i1 %ok295, ptr @avx2_psrl_q_2_name)
  %s295 = add i32 %s294, %e295
  call void @avx2_psrli_q(ptr %out, ptr @avx2_psrli_q_0_a, ptr @avx2_psrli_q_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c296 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_q_0_r, i64 32)
  %ok296 = icmp eq i32 %c296, 0
  %e296 = call i32 @report(i1 %ok296, ptr @avx2_psrli_q_0_name)
  %s296 = add i32 %s295, %e296
  call void @avx2_psrli_q(ptr %out, ptr @avx2_psrli_q_1_a, ptr @avx2_psrli_q_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c297 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_q_1_r, i64 32)
  %ok297 = icmp eq i32 %c297, 0
  %e297 = call i32 @report(i1 %ok297, ptr @avx2_psrli_q_1_name)
  %s297 = add i32 %s296, %e297
  call void @avx2_psrli_q_3(ptr %out, ptr @avx2_psrli_q_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c298 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_q_3_r, i64 32)
  %ok298 = icmp eq i32 %c298, 0
  %e298 = call i32 @report(i1 %ok298, ptr @avx2_psrli_q_3_name)
  %s298 = add i32 %s297, %e298
  call void @avx2_psrli_q_1000(ptr %out, ptr @avx2_psrli_q_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c299 = call i32 @memcmp(ptr %out, ptr @avx2_psrli_q_1000_r, i64 32)
  %ok299 = icmp eq i32 %c299, 0
  %e299 = call i32 @report(i1 %ok299, ptr @avx2_psrli_q_1000_name)
  %s299 = add i32 %s298, %e299
  call void @sse2_psra_w_avx(ptr %out, ptr @sse2_psra_w_avx_0_a, ptr @sse2_psra_w_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c300 = call i32 @memcmp(ptr %out, ptr @sse2_psra_w_avx_0_r, i64 16)
  %ok300 = icmp eq i32 %c300, 0
  %e300 = call i32 @report(i1 %ok300, ptr @sse2_psra_w_avx_0_name)
  %s300 = add i32 %s299, %e300
  call void @sse2_psra_w_avx(ptr %out, ptr @sse2_psra_w_avx_1_a, ptr @sse2_psra_w_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c301 = call i32 @memcmp(ptr %out, ptr @sse2_psra_w_avx_1_r, i64 16)
  %ok301 = icmp eq i32 %c301, 0
  %e301 = call i32 @report(i1 %ok301, ptr @sse2_psra_w_avx_1_name)
  %s301 = add i32 %s300, %e301
  call void @sse2_psra_w_avx(ptr %out, ptr @sse2_psra_w_avx_2_a, ptr @sse2_psra_w_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c302 = call i32 @memcmp(ptr %out, ptr @sse2_psra_w_avx_2_r, i64 16)
  %ok302 = icmp eq i32 %c302, 0
  %e302 = call i32 @report(i1 %ok302, ptr @sse2_psra_w_avx_2_name)
  %s302 = add i32 %s301, %e302
  call void @sse2_psrai_w_avx(ptr %out, ptr @sse2_psrai_w_avx_0_a, ptr @sse2_psrai_w_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c303 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_w_avx_0_r, i64 16)
  %ok303 = icmp eq i32 %c303, 0
  %e303 = call i32 @report(i1 %ok303, ptr @sse2_psrai_w_avx_0_name)
  %s303 = add i32 %s302, %e303
  call void @sse2_psrai_w_avx(ptr %out, ptr @sse2_psrai_w_avx_1_a, ptr @sse2_psrai_w_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c304 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_w_avx_1_r, i64 16)
  %ok304 = icmp eq i32 %c304, 0
  %e304 = call i32 @report(i1 %ok304, ptr @sse2_psrai_w_avx_1_name)
  %s304 = add i32 %s303, %e304
  call void @avx2_psra_w(ptr %out, ptr @avx2_psra_w_0_a, ptr @avx2_psra_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c305 = call i32 @memcmp(ptr %out, ptr @avx2_psra_w_0_r, i64 32)
  %ok305 = icmp eq i32 %c305, 0
  %e305 = call i32 @report(i1 %ok305, ptr @avx2_psra_w_0_name)
  %s305 = add i32 %s304, %e305
  call void @avx2_psra_w(ptr %out, ptr @avx2_psra_w_1_a, ptr @avx2_psra_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c306 = call i32 @memcmp(ptr %out, ptr @avx2_psra_w_1_r, i64 32)
  %ok306 = icmp eq i32 %c306, 0
  %e306 = call i32 @report(i1 %ok306, ptr @avx2_psra_w_1_name)
  %s306 = add i32 %s305, %e306
  call void @avx2_psra_w(ptr %out, ptr @avx2_psra_w_2_a, ptr @avx2_psra_w_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c307 = call i32 @memcmp(ptr %out, ptr @avx2_psra_w_2_r, i64 32)
  %ok307 = icmp eq i32 %c307, 0
  %e307 = call i32 @report(i1 %ok307, ptr @avx2_psra_w_2_name)
  %s307 = add i32 %s306, %e307
  call void @avx2_psrai_w(ptr %out, ptr @avx2_psrai_w_0_a, ptr @avx2_psrai_w_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c308 = call i32 @memcmp(ptr %out, ptr @avx2_psrai_w_0_r, i64 32)
  %ok308 = icmp eq i32 %c308, 0
  %e308 = call i32 @report(i1 %ok308, ptr @avx2_psrai_w_0_name)
  %s308 = add i32 %s307, %e308
  call void @avx2_psrai_w(ptr %out, ptr @avx2_psrai_w_1_a, ptr @avx2_psrai_w_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c309 = call i32 @memcmp(ptr %out, ptr @avx2_psrai_w_1_r, i64 32)
  %ok309 = icmp eq i32 %c309, 0
  %e309 = call i32 @report(i1 %ok309, ptr @avx2_psrai_w_1_name)
  %s309 = add i32 %s308, %e309
  call void @avx2_psrai_w_3(ptr %out, ptr @avx2_psrai_w_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c310 = call i32 @memcmp(ptr %out, ptr @avx2_psrai_w_3_r, i64 32)
  %ok310 = icmp eq i32 %c310, 0
  %e310 = call i32 @report(i1 %ok310, ptr @avx2_psrai_w_3_name)
  %s310 = add i32 %s309, %e310
  call void @avx2_psrai_w_1000(ptr %out, ptr @avx2_psrai_w_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c311 = call i32 @memcmp(ptr %out, ptr @avx2_psrai_w_1000_r, i64 32)
  %ok311 = icmp eq i32 %c311, 0
  %e311 = call i32 @report(i1 %ok311, ptr @avx2_psrai_w_1000_name)
  %s311 = add i32 %s310, %e311
  call void @sse2_psra_d_avx(ptr %out, ptr @sse2_psra_d_avx_0_a, ptr @sse2_psra_d_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c312 = call i32 @memcmp(ptr %out, ptr @sse2_psra_d_avx_0_r, i64 16)
  %ok312 = icmp eq i32 %c312, 0
  %e312 = call i32 @report(i1 %ok312, ptr @sse2_psra_d_avx_0_name)
  %s312 = add i32 %s311, %e312
  call void @sse2_psra_d_avx(ptr %out, ptr @sse2_psra_d_avx_1_a, ptr @sse2_psra_d_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c313 = call i32 @memcmp(ptr %out, ptr @sse2_psra_d_avx_1_r, i64 16)
  %ok313 = icmp eq i32 %c313, 0
  %e313 = call i32 @report(i1 %ok313, ptr @sse2_psra_d_avx_1_name)
  %s313 = add i32 %s312, %e313
  call void @sse2_psra_d_avx(ptr %out, ptr @sse2_psra_d_avx_2_a, ptr @sse2_psra_d_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c314 = call i32 @memcmp(ptr %out, ptr @sse2_psra_d_avx_2_r, i64 16)
  %ok314 = icmp eq i32 %c314, 0
  %e314 = call i32 @report(i1 %ok314, ptr @sse2_psra_d_avx_2_name)
  %s314 = add i32 %s313, %e314
  call void @sse2_psrai_d_avx(ptr %out, ptr @sse2_psrai_d_avx_0_a, ptr @sse2_psrai_d_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c315 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_d_avx_0_r, i64 16)
  %ok315 = icmp eq i32 %c315, 0
  %e315 = call i32 @report(i1 %ok315, ptr @sse2_psrai_d_avx_0_name)
  %s315 = add i32 %s314, %e315
  call void @sse2_psrai_d_avx(ptr %out, ptr @sse2_psrai_d_avx_1_a, ptr @sse2_psrai_d_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c316 = call i32 @memcmp(ptr %out, ptr @sse2_psrai_d_avx_1_r, i64 16)
  %ok316 = icmp eq i32 %c316, 0
  %e316 = call i32 @report(i1 %ok316, ptr @sse2_psrai_d_avx_1_name)
  %s316 = add i32 %s315, %e316
  call void @avx2_psra_d(ptr %out, ptr @avx2_psra_d_0_a, ptr @avx2_psra_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c317 = call i32 @memcmp(ptr %out, ptr @avx2_psra_d_0_r, i64 32)
  %ok317 = icmp eq i32 %c317, 0
  %e317 = call i32 @report(i1 %ok317, ptr @avx2_psra_d_0_name)
  %s317 = add i32 %s316, %e317
  call void @avx2_psra_d(ptr %out, ptr @avx2_psra_d_1_a, ptr @avx2_psra_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c318 = call i32 @memcmp(ptr %out, ptr @avx2_psra_d_1_r, i64 32)
  %ok318 = icmp eq i32 %c318, 0
  %e318 = call i32 @report(i1 %ok318, ptr @avx2_psra_d_1_name)
  %s318 = add i32 %s317, %e318
  call void @avx2_psra_d(ptr %out, ptr @avx2_psra_d_2_a, ptr @avx2_psra_d_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c319 = call i32 @memcmp(ptr %out, ptr @avx2_psra_d_2_r, i64 32)
  %ok319 = icmp eq i32 %c319, 0
  %e319 = call i32 @report(i1 %ok319, ptr @avx2_psra_d_2_name)
  %s319 = add i32 %s318, %e319
  call void @avx2_psrai_d(ptr %out, ptr @avx2_psrai_d_0_a, ptr @avx2_psrai_d_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c320 = call i32 @memcmp(ptr %out, ptr @avx2_psrai_d_0_r, i64 32)
  %ok320 = icmp eq i32 %c320, 0
  %e320 = call i32 @report(i1 %ok320, ptr @avx2_psrai_d_0_name)
  %s320 = add i32 %s319, %e320
  call void @avx2_psrai_d(ptr %out, ptr @avx2_psrai_d_1_a, ptr @avx2_psrai_d_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c321 = call i32 @memcmp(ptr %out, ptr @avx2_psrai_d_1_r, i64 32)
  %ok321 = icmp eq i32 %c321, 0
  %e321 = call i32 @report(i1 %ok321, ptr @avx2_psrai_d_1_name)
  %s321 = add i32 %s320, %e321
  call void @avx2_psrai_d_3(ptr %out, ptr @avx2_psrai_d_3_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c322 = call i32 @memcmp(ptr %out, ptr @avx2_psrai_d_3_r, i64 32)
  %ok322 = icmp eq i32 %c322, 0
  %e322 = call i32 @report(i1 %ok322, ptr @avx2_psrai_d_3_name)
  %s322 = add i32 %s321, %e322
  call void @avx2_psrai_d_1000(ptr %out, ptr @avx2_psrai_d_1000_a, ptr null, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c323 = call i32 @memcmp(ptr %out, ptr @avx2_psrai_d_1000_r, i64 32)
  %ok323 = icmp eq i32 %c323, 0
  %e323 = call i32 @report(i1 %ok323, ptr @avx2_psrai_d_1000_name)
  %s323 = add i32 %s322, %e323
  call void @sse41_blendvps_avx(ptr %out, ptr @sse41_blendvps_avx_0_a, ptr @sse41_blendvps_avx_0_b, ptr @sse41_blendvps_avx_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c324 = call i32 @memcmp(ptr %out, ptr @sse41_blendvps_avx_0_r, i64 16)
  %ok324 = icmp eq i32 %c324, 0
  %e324 = call i32 @report(i1 %ok324, ptr @sse41_blendvps_avx_0_name)
  %s324 = add i32 %s323, %e324
  call void @avx_blendv_ps_256(ptr %out, ptr @avx_blendv_ps_256_0_a, ptr @avx_blendv_ps_256_0_b, ptr @avx_blendv_ps_256_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c325 = call i32 @memcmp(ptr %out, ptr @avx_blendv_ps_256_0_r, i64 32)
  %ok325 = icmp eq i32 %c325, 0
  %e325 = call i32 @report(i1 %ok325, ptr @avx_blendv_ps_256_0_name)
  %s325 = add i32 %s324, %e325
  call void @sse41_blendvpd_avx(ptr %out, ptr @sse41_blendvpd_avx_0_a, ptr @sse41_blendvpd_avx_0_b, ptr @sse41_blendvpd_avx_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c326 = call i32 @memcmp(ptr %out, ptr @sse41_blendvpd_avx_0_r, i64 16)
  %ok326 = icmp eq i32 %c326, 0
  %e326 = call i32 @report(i1 %ok326, ptr @sse41_blendvpd_avx_0_name)
  %s326 = add i32 %s325, %e326
  call void @avx_blendv_pd_256(ptr %out, ptr @avx_blendv_pd_256_0_a, ptr @avx_blendv_pd_256_0_b, ptr @avx_blendv_pd_256_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c327 = call i32 @memcmp(ptr %out, ptr @avx_blendv_pd_256_0_r, i64 32)
  %ok327 = icmp eq i32 %c327, 0
  %e327 = call i32 @report(i1 %ok327, ptr @avx_blendv_pd_256_0_name)
  %s327 = add i32 %s326, %e327
  call void @sse41_ptestz_avx(ptr %out, ptr @sse41_ptestz_avx_0_a, ptr @sse41_ptestz_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c328 = call i32 @memcmp(ptr %out, ptr @sse41_ptestz_avx_0_r, i64 4)
  %ok328 = icmp eq i32 %c328, 0
  %e328 = call i32 @report(i1 %ok328, ptr @sse41_ptestz_avx_0_name)
  %s328 = add i32 %s327, %e328
  call void @sse41_ptestz_avx(ptr %out, ptr @sse41_ptestz_avx_1_a, ptr @sse41_ptestz_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c329 = call i32 @memcmp(ptr %out, ptr @sse41_ptestz_avx_1_r, i64 4)
  %ok329 = icmp eq i32 %c329, 0
  %e329 = call i32 @report(i1 %ok329, ptr @sse41_ptestz_avx_1_name)
  %s329 = add i32 %s328, %e329
  call void @sse41_ptestz_avx(ptr %out, ptr @sse41_ptestz_avx_2_a, ptr @sse41_ptestz_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c330 = call i32 @memcmp(ptr %out, ptr @sse41_ptestz_avx_2_r, i64 4)
  %ok330 = icmp eq i32 %c330, 0
  %e330 = call i32 @report(i1 %ok330, ptr @sse41_ptestz_avx_2_name)
  %s330 = add i32 %s329, %e330
  call void @sse41_ptestz_avx(ptr %out, ptr @sse41_ptestz_avx_3_a, ptr @sse41_ptestz_avx_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c331 = call i32 @memcmp(ptr %out, ptr @sse41_ptestz_avx_3_r, i64 4)
  %ok331 = icmp eq i32 %c331, 0
  %e331 = call i32 @report(i1 %ok331, ptr @sse41_ptestz_avx_3_name)
  %s331 = add i32 %s330, %e331
  call void @avx_ptestz_256(ptr %out, ptr @avx_ptestz_256_0_a, ptr @avx_ptestz_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c332 = call i32 @memcmp(ptr %out, ptr @avx_ptestz_256_0_r, i64 4)
  %ok332 = icmp eq i32 %c332, 0
  %e332 = call i32 @report(i1 %ok332, ptr @avx_ptestz_256_0_name)
  %s332 = add i32 %s331, %e332
  call void @avx_ptestz_256(ptr %out, ptr @avx_ptestz_256_1_a, ptr @avx_ptestz_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c333 = call i32 @memcmp(ptr %out, ptr @avx_ptestz_256_1_r, i64 4)
  %ok333 = icmp eq i32 %c333, 0
  %e333 = call i32 @report(i1 %ok333, ptr @avx_ptestz_256_1_name)
  %s333 = add i32 %s332, %e333
  call void @avx_ptestz_256(ptr %out, ptr @avx_ptestz_256_2_a, ptr @avx_ptestz_256_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c334 = call i32 @memcmp(ptr %out, ptr @avx_ptestz_256_2_r, i64 4)
  %ok334 = icmp eq i32 %c334, 0
  %e334 = call i32 @report(i1 %ok334, ptr @avx_ptestz_256_2_name)
  %s334 = add i32 %s333, %e334
  call void @avx_ptestz_256(ptr %out, ptr @avx_ptestz_256_3_a, ptr @avx_ptestz_256_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c335 = call i32 @memcmp(ptr %out, ptr @avx_ptestz_256_3_r, i64 4)
  %ok335 = icmp eq i32 %c335, 0
  %e335 = call i32 @report(i1 %ok335, ptr @avx_ptestz_256_3_name)
  %s335 = add i32 %s334, %e335
  call void @avx_vtestz_ps(ptr %out, ptr @avx_vtestz_ps_0_a, ptr @avx_vtestz_ps_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c336 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_ps_0_r, i64 4)
  %ok336 = icmp eq i32 %c336, 0
  %e336 = call i32 @report(i1 %ok336, ptr @avx_vtestz_ps_0_name)
  %s336 = add i32 %s335, %e336
  call void @avx_vtestz_ps(ptr %out, ptr @avx_vtestz_ps_1_a, ptr @avx_vtestz_ps_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c337 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_ps_1_r, i64 4)
  %ok337 = icmp eq i32 %c337, 0
  %e337 = call i32 @report(i1 %ok337, ptr @avx_vtestz_ps_1_name)
  %s337 = add i32 %s336, %e337
  call void @avx_vtestz_ps(ptr %out, ptr @avx_vtestz_ps_2_a, ptr @avx_vtestz_ps_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c338 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_ps_2_r, i64 4)
  %ok338 = icmp eq i32 %c338, 0
  %e338 = call i32 @report(i1 %ok338, ptr @avx_vtestz_ps_2_name)
  %s338 = add i32 %s337, %e338
  call void @avx_vtestz_ps(ptr %out, ptr @avx_vtestz_ps_3_a, ptr @avx_vtestz_ps_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c339 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_ps_3_r, i64 4)
  %ok339 = icmp eq i32 %c339, 0
  %e339 = call i32 @report(i1 %ok339, ptr @avx_vtestz_ps_3_name)
  %s339 = add i32 %s338, %e339
  call void @avx_vtestz_ps_256(ptr %out, ptr @avx_vtestz_ps_256_0_a, ptr @avx_vtestz_ps_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c340 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_ps_256_0_r, i64 4)
  %ok340 = icmp eq i32 %c340, 0
  %e340 = call i32 @report(i1 %ok340, ptr @avx_vtestz_ps_256_0_name)
  %s340 = add i32 %s339, %e340
  call void @avx_vtestz_ps_256(ptr %out, ptr @avx_vtestz_ps_256_1_a, ptr @avx_vtestz_ps_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c341 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_ps_256_1_r, i64 4)
  %ok341 = icmp eq i32 %c341, 0
  %e341 = call i32 @report(i1 %ok341, ptr @avx_vtestz_ps_256_1_name)
  %s341 = add i32 %s340, %e341
  call void @avx_vtestz_ps_256(ptr %out, ptr @avx_vtestz_ps_256_2_a, ptr @avx_vtestz_ps_256_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c342 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_ps_256_2_r, i64 4)
  %ok342 = icmp eq i32 %c342, 0
  %e342 = call i32 @report(i1 %ok342, ptr @avx_vtestz_ps_256_2_name)
  %s342 = add i32 %s341, %e342
  call void @avx_vtestz_ps_256(ptr %out, ptr @avx_vtestz_ps_256_3_a, ptr @avx_vtestz_ps_256_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c343 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_ps_256_3_r, i64 4)
  %ok343 = icmp eq i32 %c343, 0
  %e343 = call i32 @report(i1 %ok343, ptr @avx_vtestz_ps_256_3_name)
  %s343 = add i32 %s342, %e343
  call void @avx_vtestz_pd(ptr %out, ptr @avx_vtestz_pd_0_a, ptr @avx_vtestz_pd_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c344 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_pd_0_r, i64 4)
  %ok344 = icmp eq i32 %c344, 0
  %e344 = call i32 @report(i1 %ok344, ptr @avx_vtestz_pd_0_name)
  %s344 = add i32 %s343, %e344
  call void @avx_vtestz_pd(ptr %out, ptr @avx_vtestz_pd_1_a, ptr @avx_vtestz_pd_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c345 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_pd_1_r, i64 4)
  %ok345 = icmp eq i32 %c345, 0
  %e345 = call i32 @report(i1 %ok345, ptr @avx_vtestz_pd_1_name)
  %s345 = add i32 %s344, %e345
  call void @avx_vtestz_pd(ptr %out, ptr @avx_vtestz_pd_2_a, ptr @avx_vtestz_pd_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c346 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_pd_2_r, i64 4)
  %ok346 = icmp eq i32 %c346, 0
  %e346 = call i32 @report(i1 %ok346, ptr @avx_vtestz_pd_2_name)
  %s346 = add i32 %s345, %e346
  call void @avx_vtestz_pd(ptr %out, ptr @avx_vtestz_pd_3_a, ptr @avx_vtestz_pd_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c347 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_pd_3_r, i64 4)
  %ok347 = icmp eq i32 %c347, 0
  %e347 = call i32 @report(i1 %ok347, ptr @avx_vtestz_pd_3_name)
  %s347 = add i32 %s346, %e347
  call void @avx_vtestz_pd_256(ptr %out, ptr @avx_vtestz_pd_256_0_a, ptr @avx_vtestz_pd_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c348 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_pd_256_0_r, i64 4)
  %ok348 = icmp eq i32 %c348, 0
  %e348 = call i32 @report(i1 %ok348, ptr @avx_vtestz_pd_256_0_name)
  %s348 = add i32 %s347, %e348
  call void @avx_vtestz_pd_256(ptr %out, ptr @avx_vtestz_pd_256_1_a, ptr @avx_vtestz_pd_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c349 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_pd_256_1_r, i64 4)
  %ok349 = icmp eq i32 %c349, 0
  %e349 = call i32 @report(i1 %ok349, ptr @avx_vtestz_pd_256_1_name)
  %s349 = add i32 %s348, %e349
  call void @avx_vtestz_pd_256(ptr %out, ptr @avx_vtestz_pd_256_2_a, ptr @avx_vtestz_pd_256_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c350 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_pd_256_2_r, i64 4)
  %ok350 = icmp eq i32 %c350, 0
  %e350 = call i32 @report(i1 %ok350, ptr @avx_vtestz_pd_256_2_name)
  %s350 = add i32 %s349, %e350
  call void @avx_vtestz_pd_256(ptr %out, ptr @avx_vtestz_pd_256_3_a, ptr @avx_vtestz_pd_256_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c351 = call i32 @memcmp(ptr %out, ptr @avx_vtestz_pd_256_3_r, i64 4)
  %ok351 = icmp eq i32 %c351, 0
  %e351 = call i32 @report(i1 %ok351, ptr @avx_vtestz_pd_256_3_name)
  %s351 = add i32 %s350, %e351
  call void @sse41_ptestc_avx(ptr %out, ptr @sse41_ptestc_avx_0_a, ptr @sse41_ptestc_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c352 = call i32 @memcmp(ptr %out, ptr @sse41_ptestc_avx_0_r, i64 4)
  %ok352 = icmp eq i32 %c352, 0
  %e352 = call i32 @report(i1 %ok352, ptr @sse41_ptestc_avx_0_name)
  %s352 = add i32 %s351, %e352
  call void @sse41_ptestc_avx(ptr %out, ptr @sse41_ptestc_avx_1_a, ptr @sse41_ptestc_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c353 = call i32 @memcmp(ptr %out, ptr @sse41_ptestc_avx_1_r, i64 4)
  %ok353 = icmp eq i32 %c353, 0
  %e353 = call i32 @report(i1 %ok353, ptr @sse41_ptestc_avx_1_name)
  %s353 = add i32 %s352, %e353
  call void @sse41_ptestc_avx(ptr %out, ptr @sse41_ptestc_avx_2_a, ptr @sse41_ptestc_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c354 = call i32 @memcmp(ptr %out, ptr @sse41_ptestc_avx_2_r, i64 4)
  %ok354 = icmp eq i32 %c354, 0
  %e354 = call i32 @report(i1 %ok354, ptr @sse41_ptestc_avx_2_name)
  %s354 = add i32 %s353, %e354
  call void @sse41_ptestc_avx(ptr %out, ptr @sse41_ptestc_avx_3_a, ptr @sse41_ptestc_avx_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c355 = call i32 @memcmp(ptr %out, ptr @sse41_ptestc_avx_3_r, i64 4)
  %ok355 = icmp eq i32 %c355, 0
  %e355 = call i32 @report(i1 %ok355, ptr @sse41_ptestc_avx_3_name)
  %s355 = add i32 %s354, %e355
  call void @avx_ptestc_256(ptr %out, ptr @avx_ptestc_256_0_a, ptr @avx_ptestc_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c356 = call i32 @memcmp(ptr %out, ptr @avx_ptestc_256_0_r, i64 4)
  %ok356 = icmp eq i32 %c356, 0
  %e356 = call i32 @report(i1 %ok356, ptr @avx_ptestc_256_0_name)
  %s356 = add i32 %s355, %e356
  call void @avx_ptestc_256(ptr %out, ptr @avx_ptestc_256_1_a, ptr @avx_ptestc_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c357 = call i32 @memcmp(ptr %out, ptr @avx_ptestc_256_1_r, i64 4)
  %ok357 = icmp eq i32 %c357, 0
  %e357 = call i32 @report(i1 %ok357, ptr @avx_ptestc_256_1_name)
  %s357 = add i32 %s356, %e357
  call void @avx_ptestc_256(ptr %out, ptr @avx_ptestc_256_2_a, ptr @avx_ptestc_256_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c358 = call i32 @memcmp(ptr %out, ptr @avx_ptestc_256_2_r, i64 4)
  %ok358 = icmp eq i32 %c358, 0
  %e358 = call i32 @report(i1 %ok358, ptr @avx_ptestc_256_2_name)
  %s358 = add i32 %s357, %e358
  call void @avx_ptestc_256(ptr %out, ptr @avx_ptestc_256_3_a, ptr @avx_ptestc_256_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c359 = call i32 @memcmp(ptr %out, ptr @avx_ptestc_256_3_r, i64 4)
  %ok359 = icmp eq i32 %c359, 0
  %e359 = call i32 @report(i1 %ok359, ptr @avx_ptestc_256_3_name)
  %s359 = add i32 %s358, %e359
  call void @avx_vtestc_ps(ptr %out, ptr @avx_vtestc_ps_0_a, ptr @avx_vtestc_ps_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c360 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_ps_0_r, i64 4)
  %ok360 = icmp eq i32 %c360, 0
  %e360 = call i32 @report(i1 %ok360, ptr @avx_vtestc_ps_0_name)
  %s360 = add i32 %s359, %e360
  call void @avx_vtestc_ps(ptr %out, ptr @avx_vtestc_ps_1_a, ptr @avx_vtestc_ps_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c361 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_ps_1_r, i64 4)
  %ok361 = icmp eq i32 %c361, 0
  %e361 = call i32 @report(i1 %ok361, ptr @avx_vtestc_ps_1_name)
  %s361 = add i32 %s360, %e361
  call void @avx_vtestc_ps(ptr %out, ptr @avx_vtestc_ps_2_a, ptr @avx_vtestc_ps_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c362 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_ps_2_r, i64 4)
  %ok362 = icmp eq i32 %c362, 0
  %e362 = call i32 @report(i1 %ok362, ptr @avx_vtestc_ps_2_name)
  %s362 = add i32 %s361, %e362
  call void @avx_vtestc_ps(ptr %out, ptr @avx_vtestc_ps_3_a, ptr @avx_vtestc_ps_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c363 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_ps_3_r, i64 4)
  %ok363 = icmp eq i32 %c363, 0
  %e363 = call i32 @report(i1 %ok363, ptr @avx_vtestc_ps_3_name)
  %s363 = add i32 %s362, %e363
  call void @avx_vtestc_ps_256(ptr %out, ptr @avx_vtestc_ps_256_0_a, ptr @avx_vtestc_ps_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c364 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_ps_256_0_r, i64 4)
  %ok364 = icmp eq i32 %c364, 0
  %e364 = call i32 @report(i1 %ok364, ptr @avx_vtestc_ps_256_0_name)
  %s364 = add i32 %s363, %e364
  call void @avx_vtestc_ps_256(ptr %out, ptr @avx_vtestc_ps_256_1_a, ptr @avx_vtestc_ps_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c365 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_ps_256_1_r, i64 4)
  %ok365 = icmp eq i32 %c365, 0
  %e365 = call i32 @report(i1 %ok365, ptr @avx_vtestc_ps_256_1_name)
  %s365 = add i32 %s364, %e365
  call void @avx_vtestc_ps_256(ptr %out, ptr @avx_vtestc_ps_256_2_a, ptr @avx_vtestc_ps_256_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c366 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_ps_256_2_r, i64 4)
  %ok366 = icmp eq i32 %c366, 0
  %e366 = call i32 @report(i1 %ok366, ptr @avx_vtestc_ps_256_2_name)
  %s366 = add i32 %s365, %e366
  call void @avx_vtestc_ps_256(ptr %out, ptr @avx_vtestc_ps_256_3_a, ptr @avx_vtestc_ps_256_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c367 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_ps_256_3_r, i64 4)
  %ok367 = icmp eq i32 %c367, 0
  %e367 = call i32 @report(i1 %ok367, ptr @avx_vtestc_ps_256_3_name)
  %s367 = add i32 %s366, %e367
  call void @avx_vtestc_pd(ptr %out, ptr @avx_vtestc_pd_0_a, ptr @avx_vtestc_pd_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c368 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_pd_0_r, i64 4)
  %ok368 = icmp eq i32 %c368, 0
  %e368 = call i32 @report(i1 %ok368, ptr @avx_vtestc_pd_0_name)
  %s368 = add i32 %s367, %e368
  call void @avx_vtestc_pd(ptr %out, ptr @avx_vtestc_pd_1_a, ptr @avx_vtestc_pd_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c369 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_pd_1_r, i64 4)
  %ok369 = icmp eq i32 %c369, 0
  %e369 = call i32 @report(i1 %ok369, ptr @avx_vtestc_pd_1_name)
  %s369 = add i32 %s368, %e369
  call void @avx_vtestc_pd(ptr %out, ptr @avx_vtestc_pd_2_a, ptr @avx_vtestc_pd_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c370 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_pd_2_r, i64 4)
  %ok370 = icmp eq i32 %c370, 0
  %e370 = call i32 @report(i1 %ok370, ptr @avx_vtestc_pd_2_name)
  %s370 = add i32 %s369, %e370
  call void @avx_vtestc_pd(ptr %out, ptr @avx_vtestc_pd_3_a, ptr @avx_vtestc_pd_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c371 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_pd_3_r, i64 4)
  %ok371 = icmp eq i32 %c371, 0
  %e371 = call i32 @report(i1 %ok371, ptr @avx_vtestc_pd_3_name)
  %s371 = add i32 %s370, %e371
  call void @avx_vtestc_pd_256(ptr %out, ptr @avx_vtestc_pd_256_0_a, ptr @avx_vtestc_pd_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c372 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_pd_256_0_r, i64 4)
  %ok372 = icmp eq i32 %c372, 0
  %e372 = call i32 @report(i1 %ok372, ptr @avx_vtestc_pd_256_0_name)
  %s372 = add i32 %s371, %e372
  call void @avx_vtestc_pd_256(ptr %out, ptr @avx_vtestc_pd_256_1_a, ptr @avx_vtestc_pd_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c373 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_pd_256_1_r, i64 4)
  %ok373 = icmp eq i32 %c373, 0
  %e373 = call i32 @report(i1 %ok373, ptr @avx_vtestc_pd_256_1_name)
  %s373 = add i32 %s372, %e373
  call void @avx_vtestc_pd_256(ptr %out, ptr @avx_vtestc_pd_256_2_a, ptr @avx_vtestc_pd_256_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c374 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_pd_256_2_r, i64 4)
  %ok374 = icmp eq i32 %c374, 0
  %e374 = call i32 @report(i1 %ok374, ptr @avx_vtestc_pd_256_2_name)
  %s374 = add i32 %s373, %e374
  call void @avx_vtestc_pd_256(ptr %out, ptr @avx_vtestc_pd_256_3_a, ptr @avx_vtestc_pd_256_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c375 = call i32 @memcmp(ptr %out, ptr @avx_vtestc_pd_256_3_r, i64 4)
  %ok375 = icmp eq i32 %c375, 0
  %e375 = call i32 @report(i1 %ok375, ptr @avx_vtestc_pd_256_3_name)
  %s375 = add i32 %s374, %e375
  call void @sse41_ptestnzc_avx(ptr %out, ptr @sse41_ptestnzc_avx_0_a, ptr @sse41_ptestnzc_avx_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c376 = call i32 @memcmp(ptr %out, ptr @sse41_ptestnzc_avx_0_r, i64 4)
  %ok376 = icmp eq i32 %c376, 0
  %e376 = call i32 @report(i1 %ok376, ptr @sse41_ptestnzc_avx_0_name)
  %s376 = add i32 %s375, %e376
  call void @sse41_ptestnzc_avx(ptr %out, ptr @sse41_ptestnzc_avx_1_a, ptr @sse41_ptestnzc_avx_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c377 = call i32 @memcmp(ptr %out, ptr @sse41_ptestnzc_avx_1_r, i64 4)
  %ok377 = icmp eq i32 %c377, 0
  %e377 = call i32 @report(i1 %ok377, ptr @sse41_ptestnzc_avx_1_name)
  %s377 = add i32 %s376, %e377
  call void @sse41_ptestnzc_avx(ptr %out, ptr @sse41_ptestnzc_avx_2_a, ptr @sse41_ptestnzc_avx_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c378 = call i32 @memcmp(ptr %out, ptr @sse41_ptestnzc_avx_2_r, i64 4)
  %ok378 = icmp eq i32 %c378, 0
  %e378 = call i32 @report(i1 %ok378, ptr @sse41_ptestnzc_avx_2_name)
  %s378 = add i32 %s377, %e378
  call void @sse41_ptestnzc_avx(ptr %out, ptr @sse41_ptestnzc_avx_3_a, ptr @sse41_ptestnzc_avx_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c379 = call i32 @memcmp(ptr %out, ptr @sse41_ptestnzc_avx_3_r, i64 4)
  %ok379 = icmp eq i32 %c379, 0
  %e379 = call i32 @report(i1 %ok379, ptr @sse41_ptestnzc_avx_3_name)
  %s379 = add i32 %s378, %e379
  call void @avx_ptestnzc_256(ptr %out, ptr @avx_ptestnzc_256_0_a, ptr @avx_ptestnzc_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c380 = call i32 @memcmp(ptr %out, ptr @avx_ptestnzc_256_0_r, i64 4)
  %ok380 = icmp eq i32 %c380, 0
  %e380 = call i32 @report(i1 %ok380, ptr @avx_ptestnzc_256_0_name)
  %s380 = add i32 %s379, %e380
  call void @avx_ptestnzc_256(ptr %out, ptr @avx_ptestnzc_256_1_a, ptr @avx_ptestnzc_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c381 = call i32 @memcmp(ptr %out, ptr @avx_ptestnzc_256_1_r, i64 4)
  %ok381 = icmp eq i32 %c381, 0
  %e381 = call i32 @report(i1 %ok381, ptr @avx_ptestnzc_256_1_name)
  %s381 = add i32 %s380, %e381
  call void @avx_ptestnzc_256(ptr %out, ptr @avx_ptestnzc_256_2_a, ptr @avx_ptestnzc_256_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c382 = call i32 @memcmp(ptr %out, ptr @avx_ptestnzc_256_2_r, i64 4)
  %ok382 = icmp eq i32 %c382, 0
  %e382 = call i32 @report(i1 %ok382, ptr @avx_ptestnzc_256_2_name)
  %s382 = add i32 %s381, %e382
  call void @avx_ptestnzc_256(ptr %out, ptr @avx_ptestnzc_256_3_a, ptr @avx_ptestnzc_256_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c383 = call i32 @memcmp(ptr %out, ptr @avx_ptestnzc_256_3_r, i64 4)
  %ok383 = icmp eq i32 %c383, 0
  %e383 = call i32 @report(i1 %ok383, ptr @avx_ptestnzc_256_3_name)
  %s383 = add i32 %s382, %e383
  call void @avx_vtestnzc_ps(ptr %out, ptr @avx_vtestnzc_ps_0_a, ptr @avx_vtestnzc_ps_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c384 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_ps_0_r, i64 4)
  %ok384 = icmp eq i32 %c384, 0
  %e384 = call i32 @report(i1 %ok384, ptr @avx_vtestnzc_ps_0_name)
  %s384 = add i32 %s383, %e384
  call void @avx_vtestnzc_ps(ptr %out, ptr @avx_vtestnzc_ps_1_a, ptr @avx_vtestnzc_ps_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c385 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_ps_1_r, i64 4)
  %ok385 = icmp eq i32 %c385, 0
  %e385 = call i32 @report(i1 %ok385, ptr @avx_vtestnzc_ps_1_name)
  %s385 = add i32 %s384, %e385
  call void @avx_vtestnzc_ps(ptr %out, ptr @avx_vtestnzc_ps_2_a, ptr @avx_vtestnzc_ps_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c386 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_ps_2_r, i64 4)
  %ok386 = icmp eq i32 %c386, 0
  %e386 = call i32 @report(i1 %ok386, ptr @avx_vtestnzc_ps_2_name)
  %s386 = add i32 %s385, %e386
  call void @avx_vtestnzc_ps(ptr %out, ptr @avx_vtestnzc_ps_3_a, ptr @avx_vtestnzc_ps_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c387 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_ps_3_r, i64 4)
  %ok387 = icmp eq i32 %c387, 0
  %e387 = call i32 @report(i1 %ok387, ptr @avx_vtestnzc_ps_3_name)
  %s387 = add i32 %s386, %e387
  call void @avx_vtestnzc_ps_256(ptr %out, ptr @avx_vtestnzc_ps_256_0_a, ptr @avx_vtestnzc_ps_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c388 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_ps_256_0_r, i64 4)
  %ok388 = icmp eq i32 %c388, 0
  %e388 = call i32 @report(i1 %ok388, ptr @avx_vtestnzc_ps_256_0_name)
  %s388 = add i32 %s387, %e388
  call void @avx_vtestnzc_ps_256(ptr %out, ptr @avx_vtestnzc_ps_256_1_a, ptr @avx_vtestnzc_ps_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c389 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_ps_256_1_r, i64 4)
  %ok389 = icmp eq i32 %c389, 0
  %e389 = call i32 @report(i1 %ok389, ptr @avx_vtestnzc_ps_256_1_name)
  %s389 = add i32 %s388, %e389
  call void @avx_vtestnzc_ps_256(ptr %out, ptr @avx_vtestnzc_ps_256_2_a, ptr @avx_vtestnzc_ps_256_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c390 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_ps_256_2_r, i64 4)
  %ok390 = icmp eq i32 %c390, 0
  %e390 = call i32 @report(i1 %ok390, ptr @avx_vtestnzc_ps_256_2_name)
  %s390 = add i32 %s389, %e390
  call void @avx_vtestnzc_ps_256(ptr %out, ptr @avx_vtestnzc_ps_256_3_a, ptr @avx_vtestnzc_ps_256_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c391 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_ps_256_3_r, i64 4)
  %ok391 = icmp eq i32 %c391, 0
  %e391 = call i32 @report(i1 %ok391, ptr @avx_vtestnzc_ps_256_3_name)
  %s391 = add i32 %s390, %e391
  call void @avx_vtestnzc_pd(ptr %out, ptr @avx_vtestnzc_pd_0_a, ptr @avx_vtestnzc_pd_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c392 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_pd_0_r, i64 4)
  %ok392 = icmp eq i32 %c392, 0
  %e392 = call i32 @report(i1 %ok392, ptr @avx_vtestnzc_pd_0_name)
  %s392 = add i32 %s391, %e392
  call void @avx_vtestnzc_pd(ptr %out, ptr @avx_vtestnzc_pd_1_a, ptr @avx_vtestnzc_pd_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c393 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_pd_1_r, i64 4)
  %ok393 = icmp eq i32 %c393, 0
  %e393 = call i32 @report(i1 %ok393, ptr @avx_vtestnzc_pd_1_name)
  %s393 = add i32 %s392, %e393
  call void @avx_vtestnzc_pd(ptr %out, ptr @avx_vtestnzc_pd_2_a, ptr @avx_vtestnzc_pd_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c394 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_pd_2_r, i64 4)
  %ok394 = icmp eq i32 %c394, 0
  %e394 = call i32 @report(i1 %ok394, ptr @avx_vtestnzc_pd_2_name)
  %s394 = add i32 %s393, %e394
  call void @avx_vtestnzc_pd(ptr %out, ptr @avx_vtestnzc_pd_3_a, ptr @avx_vtestnzc_pd_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c395 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_pd_3_r, i64 4)
  %ok395 = icmp eq i32 %c395, 0
  %e395 = call i32 @report(i1 %ok395, ptr @avx_vtestnzc_pd_3_name)
  %s395 = add i32 %s394, %e395
  call void @avx_vtestnzc_pd_256(ptr %out, ptr @avx_vtestnzc_pd_256_0_a, ptr @avx_vtestnzc_pd_256_0_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c396 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_pd_256_0_r, i64 4)
  %ok396 = icmp eq i32 %c396, 0
  %e396 = call i32 @report(i1 %ok396, ptr @avx_vtestnzc_pd_256_0_name)
  %s396 = add i32 %s395, %e396
  call void @avx_vtestnzc_pd_256(ptr %out, ptr @avx_vtestnzc_pd_256_1_a, ptr @avx_vtestnzc_pd_256_1_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c397 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_pd_256_1_r, i64 4)
  %ok397 = icmp eq i32 %c397, 0
  %e397 = call i32 @report(i1 %ok397, ptr @avx_vtestnzc_pd_256_1_name)
  %s397 = add i32 %s396, %e397
  call void @avx_vtestnzc_pd_256(ptr %out, ptr @avx_vtestnzc_pd_256_2_a, ptr @avx_vtestnzc_pd_256_2_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c398 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_pd_256_2_r, i64 4)
  %ok398 = icmp eq i32 %c398, 0
  %e398 = call i32 @report(i1 %ok398, ptr @avx_vtestnzc_pd_256_2_name)
  %s398 = add i32 %s397, %e398
  call void @avx_vtestnzc_pd_256(ptr %out, ptr @avx_vtestnzc_pd_256_3_a, ptr @avx_vtestnzc_pd_256_3_b, ptr null, ptr getelementptr (i8, ptr @table, i64 128))
  %c399 = call i32 @memcmp(ptr %out, ptr @avx_vtestnzc_pd_256_3_r, i64 4)
  %ok399 = icmp eq i32 %c399, 0
  %e399 = call i32 @report(i1 %ok399, ptr @avx_vtestnzc_pd_256_3_name)
  %s399 = add i32 %s398, %e399
  call void @avx2_gather_d_d(ptr %out, ptr @avx2_gather_d_d_0_a, ptr @avx2_gather_d_d_0_b, ptr @avx2_gather_d_d_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c400 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_d_0_r, i64 16)
  %ok400 = icmp eq i32 %c400, 0
  %e400 = call i32 @report(i1 %ok400, ptr @avx2_gather_d_d_0_name)
  %s400 = add i32 %s399, %e400
  call void @avx2_gather_d_d(ptr %out, ptr @avx2_gather_d_d_1_a, ptr @avx2_gather_d_d_1_b, ptr @avx2_gather_d_d_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c401 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_d_1_r, i64 16)
  %ok401 = icmp eq i32 %c401, 0
  %e401 = call i32 @report(i1 %ok401, ptr @avx2_gather_d_d_1_name)
  %s401 = add i32 %s400, %e401
  call void @avx2_gather_d_d_all(ptr %out, ptr @avx2_gather_d_d_all_0_a, ptr @avx2_gather_d_d_all_0_b, ptr @avx2_gather_d_d_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c402 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_d_all_0_r, i64 16)
  %ok402 = icmp eq i32 %c402, 0
  %e402 = call i32 @report(i1 %ok402, ptr @avx2_gather_d_d_all_0_name)
  %s402 = add i32 %s401, %e402
  call void @avx2_gather_d_d_all(ptr %out, ptr @avx2_gather_d_d_all_1_a, ptr @avx2_gather_d_d_all_1_b, ptr @avx2_gather_d_d_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c403 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_d_all_1_r, i64 16)
  %ok403 = icmp eq i32 %c403, 0
  %e403 = call i32 @report(i1 %ok403, ptr @avx2_gather_d_d_all_1_name)
  %s403 = add i32 %s402, %e403
  call void @avx2_gather_d_d_256(ptr %out, ptr @avx2_gather_d_d_256_0_a, ptr @avx2_gather_d_d_256_0_b, ptr @avx2_gather_d_d_256_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c404 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_d_256_0_r, i64 32)
  %ok404 = icmp eq i32 %c404, 0
  %e404 = call i32 @report(i1 %ok404, ptr @avx2_gather_d_d_256_0_name)
  %s404 = add i32 %s403, %e404
  call void @avx2_gather_d_d_256(ptr %out, ptr @avx2_gather_d_d_256_1_a, ptr @avx2_gather_d_d_256_1_b, ptr @avx2_gather_d_d_256_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c405 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_d_256_1_r, i64 32)
  %ok405 = icmp eq i32 %c405, 0
  %e405 = call i32 @report(i1 %ok405, ptr @avx2_gather_d_d_256_1_name)
  %s405 = add i32 %s404, %e405
  call void @avx2_gather_d_d_256_all(ptr %out, ptr @avx2_gather_d_d_256_all_0_a, ptr @avx2_gather_d_d_256_all_0_b, ptr @avx2_gather_d_d_256_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c406 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_d_256_all_0_r, i64 32)
  %ok406 = icmp eq i32 %c406, 0
  %e406 = call i32 @report(i1 %ok406, ptr @avx2_gather_d_d_256_all_0_name)
  %s406 = add i32 %s405, %e406
  call void @avx2_gather_d_d_256_all(ptr %out, ptr @avx2_gather_d_d_256_all_1_a, ptr @avx2_gather_d_d_256_all_1_b, ptr @avx2_gather_d_d_256_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c407 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_d_256_all_1_r, i64 32)
  %ok407 = icmp eq i32 %c407, 0
  %e407 = call i32 @report(i1 %ok407, ptr @avx2_gather_d_d_256_all_1_name)
  %s407 = add i32 %s406, %e407
  call void @avx2_gather_d_q(ptr %out, ptr @avx2_gather_d_q_0_a, ptr @avx2_gather_d_q_0_b, ptr @avx2_gather_d_q_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c408 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_q_0_r, i64 16)
  %ok408 = icmp eq i32 %c408, 0
  %e408 = call i32 @report(i1 %ok408, ptr @avx2_gather_d_q_0_name)
  %s408 = add i32 %s407, %e408
  call void @avx2_gather_d_q(ptr %out, ptr @avx2_gather_d_q_1_a, ptr @avx2_gather_d_q_1_b, ptr @avx2_gather_d_q_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c409 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_q_1_r, i64 16)
  %ok409 = icmp eq i32 %c409, 0
  %e409 = call i32 @report(i1 %ok409, ptr @avx2_gather_d_q_1_name)
  %s409 = add i32 %s408, %e409
  call void @avx2_gather_d_q_all(ptr %out, ptr @avx2_gather_d_q_all_0_a, ptr @avx2_gather_d_q_all_0_b, ptr @avx2_gather_d_q_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c410 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_q_all_0_r, i64 16)
  %ok410 = icmp eq i32 %c410, 0
  %e410 = call i32 @report(i1 %ok410, ptr @avx2_gather_d_q_all_0_name)
  %s410 = add i32 %s409, %e410
  call void @avx2_gather_d_q_all(ptr %out, ptr @avx2_gather_d_q_all_1_a, ptr @avx2_gather_d_q_all_1_b, ptr @avx2_gather_d_q_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c411 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_q_all_1_r, i64 16)
  %ok411 = icmp eq i32 %c411, 0
  %e411 = call i32 @report(i1 %ok411, ptr @avx2_gather_d_q_all_1_name)
  %s411 = add i32 %s410, %e411
  call void @avx2_gather_d_q_256(ptr %out, ptr @avx2_gather_d_q_256_0_a, ptr @avx2_gather_d_q_256_0_b, ptr @avx2_gather_d_q_256_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c412 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_q_256_0_r, i64 32)
  %ok412 = icmp eq i32 %c412, 0
  %e412 = call i32 @report(i1 %ok412, ptr @avx2_gather_d_q_256_0_name)
  %s412 = add i32 %s411, %e412
  call void @avx2_gather_d_q_256(ptr %out, ptr @avx2_gather_d_q_256_1_a, ptr @avx2_gather_d_q_256_1_b, ptr @avx2_gather_d_q_256_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c413 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_q_256_1_r, i64 32)
  %ok413 = icmp eq i32 %c413, 0
  %e413 = call i32 @report(i1 %ok413, ptr @avx2_gather_d_q_256_1_name)
  %s413 = add i32 %s412, %e413
  call void @avx2_gather_d_q_256_all(ptr %out, ptr @avx2_gather_d_q_256_all_0_a, ptr @avx2_gather_d_q_256_all_0_b, ptr @avx2_gather_d_q_256_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c414 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_q_256_all_0_r, i64 32)
  %ok414 = icmp eq i32 %c414, 0
  %e414 = call i32 @report(i1 %ok414, ptr @avx2_gather_d_q_256_all_0_name)
  %s414 = add i32 %s413, %e414
  call void @avx2_gather_d_q_256_all(ptr %out, ptr @avx2_gather_d_q_256_all_1_a, ptr @avx2_gather_d_q_256_all_1_b, ptr @avx2_gather_d_q_256_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c415 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_q_256_all_1_r, i64 32)
  %ok415 = icmp eq i32 %c415, 0
  %e415 = call i32 @report(i1 %ok415, ptr @avx2_gather_d_q_256_all_1_name)
  %s415 = add i32 %s414, %e415
  call void @avx2_gather_d_ps(ptr %out, ptr @avx2_gather_d_ps_0_a, ptr @avx2_gather_d_ps_0_b, ptr @avx2_gather_d_ps_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c416 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_ps_0_r, i64 16)
  %ok416 = icmp eq i32 %c416, 0
  %e416 = call i32 @report(i1 %ok416, ptr @avx2_gather_d_ps_0_name)
  %s416 = add i32 %s415, %e416
  call void @avx2_gather_d_ps(ptr %out, ptr @avx2_gather_d_ps_1_a, ptr @avx2_gather_d_ps_1_b, ptr @avx2_gather_d_ps_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c417 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_ps_1_r, i64 16)
  %ok417 = icmp eq i32 %c417, 0
  %e417 = call i32 @report(i1 %ok417, ptr @avx2_gather_d_ps_1_name)
  %s417 = add i32 %s416, %e417
  call void @avx2_gather_d_ps_all(ptr %out, ptr @avx2_gather_d_ps_all_0_a, ptr @avx2_gather_d_ps_all_0_b, ptr @avx2_gather_d_ps_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c418 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_ps_all_0_r, i64 16)
  %ok418 = icmp eq i32 %c418, 0
  %e418 = call i32 @report(i1 %ok418, ptr @avx2_gather_d_ps_all_0_name)
  %s418 = add i32 %s417, %e418
  call void @avx2_gather_d_ps_all(ptr %out, ptr @avx2_gather_d_ps_all_1_a, ptr @avx2_gather_d_ps_all_1_b, ptr @avx2_gather_d_ps_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c419 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_ps_all_1_r, i64 16)
  %ok419 = icmp eq i32 %c419, 0
  %e419 = call i32 @report(i1 %ok419, ptr @avx2_gather_d_ps_all_1_name)
  %s419 = add i32 %s418, %e419
  call void @avx2_gather_d_ps_256(ptr %out, ptr @avx2_gather_d_ps_256_0_a, ptr @avx2_gather_d_ps_256_0_b, ptr @avx2_gather_d_ps_256_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c420 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_ps_256_0_r, i64 32)
  %ok420 = icmp eq i32 %c420, 0
  %e420 = call i32 @report(i1 %ok420, ptr @avx2_gather_d_ps_256_0_name)
  %s420 = add i32 %s419, %e420
  call void @avx2_gather_d_ps_256(ptr %out, ptr @avx2_gather_d_ps_256_1_a, ptr @avx2_gather_d_ps_256_1_b, ptr @avx2_gather_d_ps_256_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c421 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_ps_256_1_r, i64 32)
  %ok421 = icmp eq i32 %c421, 0
  %e421 = call i32 @report(i1 %ok421, ptr @avx2_gather_d_ps_256_1_name)
  %s421 = add i32 %s420, %e421
  call void @avx2_gather_d_ps_256_all(ptr %out, ptr @avx2_gather_d_ps_256_all_0_a, ptr @avx2_gather_d_ps_256_all_0_b, ptr @avx2_gather_d_ps_256_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c422 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_ps_256_all_0_r, i64 32)
  %ok422 = icmp eq i32 %c422, 0
  %e422 = call i32 @report(i1 %ok422, ptr @avx2_gather_d_ps_256_all_0_name)
  %s422 = add i32 %s421, %e422
  call void @avx2_gather_d_ps_256_all(ptr %out, ptr @avx2_gather_d_ps_256_all_1_a, ptr @avx2_gather_d_ps_256_all_1_b, ptr @avx2_gather_d_ps_256_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c423 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_ps_256_all_1_r, i64 32)
  %ok423 = icmp eq i32 %c423, 0
  %e423 = call i32 @report(i1 %ok423, ptr @avx2_gather_d_ps_256_all_1_name)
  %s423 = add i32 %s422, %e423
  call void @avx2_gather_d_pd(ptr %out, ptr @avx2_gather_d_pd_0_a, ptr @avx2_gather_d_pd_0_b, ptr @avx2_gather_d_pd_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c424 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_pd_0_r, i64 16)
  %ok424 = icmp eq i32 %c424, 0
  %e424 = call i32 @report(i1 %ok424, ptr @avx2_gather_d_pd_0_name)
  %s424 = add i32 %s423, %e424
  call void @avx2_gather_d_pd(ptr %out, ptr @avx2_gather_d_pd_1_a, ptr @avx2_gather_d_pd_1_b, ptr @avx2_gather_d_pd_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c425 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_pd_1_r, i64 16)
  %ok425 = icmp eq i32 %c425, 0
  %e425 = call i32 @report(i1 %ok425, ptr @avx2_gather_d_pd_1_name)
  %s425 = add i32 %s424, %e425
  call void @avx2_gather_d_pd_all(ptr %out, ptr @avx2_gather_d_pd_all_0_a, ptr @avx2_gather_d_pd_all_0_b, ptr @avx2_gather_d_pd_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c426 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_pd_all_0_r, i64 16)
  %ok426 = icmp eq i32 %c426, 0
  %e426 = call i32 @report(i1 %ok426, ptr @avx2_gather_d_pd_all_0_name)
  %s426 = add i32 %s425, %e426
  call void @avx2_gather_d_pd_all(ptr %out, ptr @avx2_gather_d_pd_all_1_a, ptr @avx2_gather_d_pd_all_1_b, ptr @avx2_gather_d_pd_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c427 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_pd_all_1_r, i64 16)
  %ok427 = icmp eq i32 %c427, 0
  %e427 = call i32 @report(i1 %ok427, ptr @avx2_gather_d_pd_all_1_name)
  %s427 = add i32 %s426, %e427
  call void @avx2_gather_d_pd_256(ptr %out, ptr @avx2_gather_d_pd_256_0_a, ptr @avx2_gather_d_pd_256_0_b, ptr @avx2_gather_d_pd_256_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c428 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_pd_256_0_r, i64 32)
  %ok428 = icmp eq i32 %c428, 0
  %e428 = call i32 @report(i1 %ok428, ptr @avx2_gather_d_pd_256_0_name)
  %s428 = add i32 %s427, %e428
  call void @avx2_gather_d_pd_256(ptr %out, ptr @avx2_gather_d_pd_256_1_a, ptr @avx2_gather_d_pd_256_1_b, ptr @avx2_gather_d_pd_256_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c429 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_pd_256_1_r, i64 32)
  %ok429 = icmp eq i32 %c429, 0
  %e429 = call i32 @report(i1 %ok429, ptr @avx2_gather_d_pd_256_1_name)
  %s429 = add i32 %s428, %e429
  call void @avx2_gather_d_pd_256_all(ptr %out, ptr @avx2_gather_d_pd_256_all_0_a, ptr @avx2_gather_d_pd_256_all_0_b, ptr @avx2_gather_d_pd_256_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c430 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_pd_256_all_0_r, i64 32)
  %ok430 = icmp eq i32 %c430, 0
  %e430 = call i32 @report(i1 %ok430, ptr @avx2_gather_d_pd_256_all_0_name)
  %s430 = add i32 %s429, %e430
  call void @avx2_gather_d_pd_256_all(ptr %out, ptr @avx2_gather_d_pd_256_all_1_a, ptr @avx2_gather_d_pd_256_all_1_b, ptr @avx2_gather_d_pd_256_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c431 = call i32 @memcmp(ptr %out, ptr @avx2_gather_d_pd_256_all_1_r, i64 32)
  %ok431 = icmp eq i32 %c431, 0
  %e431 = call i32 @report(i1 %ok431, ptr @avx2_gather_d_pd_256_all_1_name)
  %s431 = add i32 %s430, %e431
  call void @avx2_gather_q_d(ptr %out, ptr @avx2_gather_q_d_0_a, ptr @avx2_gather_q_d_0_b, ptr @avx2_gather_q_d_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c432 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_d_0_r, i64 16)
  %ok432 = icmp eq i32 %c432, 0
  %e432 = call i32 @report(i1 %ok432, ptr @avx2_gather_q_d_0_name)
  %s432 = add i32 %s431, %e432
  call void @avx2_gather_q_d(ptr %out, ptr @avx2_gather_q_d_1_a, ptr @avx2_gather_q_d_1_b, ptr @avx2_gather_q_d_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c433 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_d_1_r, i64 16)
  %ok433 = icmp eq i32 %c433, 0
  %e433 = call i32 @report(i1 %ok433, ptr @avx2_gather_q_d_1_name)
  %s433 = add i32 %s432, %e433
  call void @avx2_gather_q_d_all(ptr %out, ptr @avx2_gather_q_d_all_0_a, ptr @avx2_gather_q_d_all_0_b, ptr @avx2_gather_q_d_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c434 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_d_all_0_r, i64 16)
  %ok434 = icmp eq i32 %c434, 0
  %e434 = call i32 @report(i1 %ok434, ptr @avx2_gather_q_d_all_0_name)
  %s434 = add i32 %s433, %e434
  call void @avx2_gather_q_d_all(ptr %out, ptr @avx2_gather_q_d_all_1_a, ptr @avx2_gather_q_d_all_1_b, ptr @avx2_gather_q_d_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c435 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_d_all_1_r, i64 16)
  %ok435 = icmp eq i32 %c435, 0
  %e435 = call i32 @report(i1 %ok435, ptr @avx2_gather_q_d_all_1_name)
  %s435 = add i32 %s434, %e435
  call void @avx2_gather_q_d_256(ptr %out, ptr @avx2_gather_q_d_256_0_a, ptr @avx2_gather_q_d_256_0_b, ptr @avx2_gather_q_d_256_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c436 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_d_256_0_r, i64 16)
  %ok436 = icmp eq i32 %c436, 0
  %e436 = call i32 @report(i1 %ok436, ptr @avx2_gather_q_d_256_0_name)
  %s436 = add i32 %s435, %e436
  call void @avx2_gather_q_d_256(ptr %out, ptr @avx2_gather_q_d_256_1_a, ptr @avx2_gather_q_d_256_1_b, ptr @avx2_gather_q_d_256_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c437 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_d_256_1_r, i64 16)
  %ok437 = icmp eq i32 %c437, 0
  %e437 = call i32 @report(i1 %ok437, ptr @avx2_gather_q_d_256_1_name)
  %s437 = add i32 %s436, %e437
  call void @avx2_gather_q_d_256_all(ptr %out, ptr @avx2_gather_q_d_256_all_0_a, ptr @avx2_gather_q_d_256_all_0_b, ptr @avx2_gather_q_d_256_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c438 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_d_256_all_0_r, i64 16)
  %ok438 = icmp eq i32 %c438, 0
  %e438 = call i32 @report(i1 %ok438, ptr @avx2_gather_q_d_256_all_0_name)
  %s438 = add i32 %s437, %e438
  call void @avx2_gather_q_d_256_all(ptr %out, ptr @avx2_gather_q_d_256_all_1_a, ptr @avx2_gather_q_d_256_all_1_b, ptr @avx2_gather_q_d_256_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c439 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_d_256_all_1_r, i64 16)
  %ok439 = icmp eq i32 %c439, 0
  %e439 = call i32 @report(i1 %ok439, ptr @avx2_gather_q_d_256_all_1_name)
  %s439 = add i32 %s438, %e439
  call void @avx2_gather_q_q(ptr %out, ptr @avx2_gather_q_q_0_a, ptr @avx2_gather_q_q_0_b, ptr @avx2_gather_q_q_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c440 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_q_0_r, i64 16)
  %ok440 = icmp eq i32 %c440, 0
  %e440 = call i32 @report(i1 %ok440, ptr @avx2_gather_q_q_0_name)
  %s440 = add i32 %s439, %e440
  call void @avx2_gather_q_q(ptr %out, ptr @avx2_gather_q_q_1_a, ptr @avx2_gather_q_q_1_b, ptr @avx2_gather_q_q_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c441 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_q_1_r, i64 16)
  %ok441 = icmp eq i32 %c441, 0
  %e441 = call i32 @report(i1 %ok441, ptr @avx2_gather_q_q_1_name)
  %s441 = add i32 %s440, %e441
  call void @avx2_gather_q_q_all(ptr %out, ptr @avx2_gather_q_q_all_0_a, ptr @avx2_gather_q_q_all_0_b, ptr @avx2_gather_q_q_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c442 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_q_all_0_r, i64 16)
  %ok442 = icmp eq i32 %c442, 0
  %e442 = call i32 @report(i1 %ok442, ptr @avx2_gather_q_q_all_0_name)
  %s442 = add i32 %s441, %e442
  call void @avx2_gather_q_q_all(ptr %out, ptr @avx2_gather_q_q_all_1_a, ptr @avx2_gather_q_q_all_1_b, ptr @avx2_gather_q_q_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c443 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_q_all_1_r, i64 16)
  %ok443 = icmp eq i32 %c443, 0
  %e443 = call i32 @report(i1 %ok443, ptr @avx2_gather_q_q_all_1_name)
  %s443 = add i32 %s442, %e443
  call void @avx2_gather_q_q_256(ptr %out, ptr @avx2_gather_q_q_256_0_a, ptr @avx2_gather_q_q_256_0_b, ptr @avx2_gather_q_q_256_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c444 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_q_256_0_r, i64 32)
  %ok444 = icmp eq i32 %c444, 0
  %e444 = call i32 @report(i1 %ok444, ptr @avx2_gather_q_q_256_0_name)
  %s444 = add i32 %s443, %e444
  call void @avx2_gather_q_q_256(ptr %out, ptr @avx2_gather_q_q_256_1_a, ptr @avx2_gather_q_q_256_1_b, ptr @avx2_gather_q_q_256_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c445 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_q_256_1_r, i64 32)
  %ok445 = icmp eq i32 %c445, 0
  %e445 = call i32 @report(i1 %ok445, ptr @avx2_gather_q_q_256_1_name)
  %s445 = add i32 %s444, %e445
  call void @avx2_gather_q_q_256_all(ptr %out, ptr @avx2_gather_q_q_256_all_0_a, ptr @avx2_gather_q_q_256_all_0_b, ptr @avx2_gather_q_q_256_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c446 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_q_256_all_0_r, i64 32)
  %ok446 = icmp eq i32 %c446, 0
  %e446 = call i32 @report(i1 %ok446, ptr @avx2_gather_q_q_256_all_0_name)
  %s446 = add i32 %s445, %e446
  call void @avx2_gather_q_q_256_all(ptr %out, ptr @avx2_gather_q_q_256_all_1_a, ptr @avx2_gather_q_q_256_all_1_b, ptr @avx2_gather_q_q_256_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c447 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_q_256_all_1_r, i64 32)
  %ok447 = icmp eq i32 %c447, 0
  %e447 = call i32 @report(i1 %ok447, ptr @avx2_gather_q_q_256_all_1_name)
  %s447 = add i32 %s446, %e447
  call void @avx2_gather_q_ps(ptr %out, ptr @avx2_gather_q_ps_0_a, ptr @avx2_gather_q_ps_0_b, ptr @avx2_gather_q_ps_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c448 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_ps_0_r, i64 16)
  %ok448 = icmp eq i32 %c448, 0
  %e448 = call i32 @report(i1 %ok448, ptr @avx2_gather_q_ps_0_name)
  %s448 = add i32 %s447, %e448
  call void @avx2_gather_q_ps(ptr %out, ptr @avx2_gather_q_ps_1_a, ptr @avx2_gather_q_ps_1_b, ptr @avx2_gather_q_ps_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c449 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_ps_1_r, i64 16)
  %ok449 = icmp eq i32 %c449, 0
  %e449 = call i32 @report(i1 %ok449, ptr @avx2_gather_q_ps_1_name)
  %s449 = add i32 %s448, %e449
  call void @avx2_gather_q_ps_all(ptr %out, ptr @avx2_gather_q_ps_all_0_a, ptr @avx2_gather_q_ps_all_0_b, ptr @avx2_gather_q_ps_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c450 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_ps_all_0_r, i64 16)
  %ok450 = icmp eq i32 %c450, 0
  %e450 = call i32 @report(i1 %ok450, ptr @avx2_gather_q_ps_all_0_name)
  %s450 = add i32 %s449, %e450
  call void @avx2_gather_q_ps_all(ptr %out, ptr @avx2_gather_q_ps_all_1_a, ptr @avx2_gather_q_ps_all_1_b, ptr @avx2_gather_q_ps_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c451 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_ps_all_1_r, i64 16)
  %ok451 = icmp eq i32 %c451, 0
  %e451 = call i32 @report(i1 %ok451, ptr @avx2_gather_q_ps_all_1_name)
  %s451 = add i32 %s450, %e451
  call void @avx2_gather_q_ps_256(ptr %out, ptr @avx2_gather_q_ps_256_0_a, ptr @avx2_gather_q_ps_256_0_b, ptr @avx2_gather_q_ps_256_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c452 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_ps_256_0_r, i64 16)
  %ok452 = icmp eq i32 %c452, 0
  %e452 = call i32 @report(i1 %ok452, ptr @avx2_gather_q_ps_256_0_name)
  %s452 = add i32 %s451, %e452
  call void @avx2_gather_q_ps_256(ptr %out, ptr @avx2_gather_q_ps_256_1_a, ptr @avx2_gather_q_ps_256_1_b, ptr @avx2_gather_q_ps_256_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c453 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_ps_256_1_r, i64 16)
  %ok453 = icmp eq i32 %c453, 0
  %e453 = call i32 @report(i1 %ok453, ptr @avx2_gather_q_ps_256_1_name)
  %s453 = add i32 %s452, %e453
  call void @avx2_gather_q_ps_256_all(ptr %out, ptr @avx2_gather_q_ps_256_all_0_a, ptr @avx2_gather_q_ps_256_all_0_b, ptr @avx2_gather_q_ps_256_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c454 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_ps_256_all_0_r, i64 16)
  %ok454 = icmp eq i32 %c454, 0
  %e454 = call i32 @report(i1 %ok454, ptr @avx2_gather_q_ps_256_all_0_name)
  %s454 = add i32 %s453, %e454
  call void @avx2_gather_q_ps_256_all(ptr %out, ptr @avx2_gather_q_ps_256_all_1_a, ptr @avx2_gather_q_ps_256_all_1_b, ptr @avx2_gather_q_ps_256_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c455 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_ps_256_all_1_r, i64 16)
  %ok455 = icmp eq i32 %c455, 0
  %e455 = call i32 @report(i1 %ok455, ptr @avx2_gather_q_ps_256_all_1_name)
  %s455 = add i32 %s454, %e455
  call void @avx2_gather_q_pd(ptr %out, ptr @avx2_gather_q_pd_0_a, ptr @avx2_gather_q_pd_0_b, ptr @avx2_gather_q_pd_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c456 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_pd_0_r, i64 16)
  %ok456 = icmp eq i32 %c456, 0
  %e456 = call i32 @report(i1 %ok456, ptr @avx2_gather_q_pd_0_name)
  %s456 = add i32 %s455, %e456
  call void @avx2_gather_q_pd(ptr %out, ptr @avx2_gather_q_pd_1_a, ptr @avx2_gather_q_pd_1_b, ptr @avx2_gather_q_pd_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c457 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_pd_1_r, i64 16)
  %ok457 = icmp eq i32 %c457, 0
  %e457 = call i32 @report(i1 %ok457, ptr @avx2_gather_q_pd_1_name)
  %s457 = add i32 %s456, %e457
  call void @avx2_gather_q_pd_all(ptr %out, ptr @avx2_gather_q_pd_all_0_a, ptr @avx2_gather_q_pd_all_0_b, ptr @avx2_gather_q_pd_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c458 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_pd_all_0_r, i64 16)
  %ok458 = icmp eq i32 %c458, 0
  %e458 = call i32 @report(i1 %ok458, ptr @avx2_gather_q_pd_all_0_name)
  %s458 = add i32 %s457, %e458
  call void @avx2_gather_q_pd_all(ptr %out, ptr @avx2_gather_q_pd_all_1_a, ptr @avx2_gather_q_pd_all_1_b, ptr @avx2_gather_q_pd_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c459 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_pd_all_1_r, i64 16)
  %ok459 = icmp eq i32 %c459, 0
  %e459 = call i32 @report(i1 %ok459, ptr @avx2_gather_q_pd_all_1_name)
  %s459 = add i32 %s458, %e459
  call void @avx2_gather_q_pd_256(ptr %out, ptr @avx2_gather_q_pd_256_0_a, ptr @avx2_gather_q_pd_256_0_b, ptr @avx2_gather_q_pd_256_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c460 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_pd_256_0_r, i64 32)
  %ok460 = icmp eq i32 %c460, 0
  %e460 = call i32 @report(i1 %ok460, ptr @avx2_gather_q_pd_256_0_name)
  %s460 = add i32 %s459, %e460
  call void @avx2_gather_q_pd_256(ptr %out, ptr @avx2_gather_q_pd_256_1_a, ptr @avx2_gather_q_pd_256_1_b, ptr @avx2_gather_q_pd_256_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c461 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_pd_256_1_r, i64 32)
  %ok461 = icmp eq i32 %c461, 0
  %e461 = call i32 @report(i1 %ok461, ptr @avx2_gather_q_pd_256_1_name)
  %s461 = add i32 %s460, %e461
  call void @avx2_gather_q_pd_256_all(ptr %out, ptr @avx2_gather_q_pd_256_all_0_a, ptr @avx2_gather_q_pd_256_all_0_b, ptr @avx2_gather_q_pd_256_all_0_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c462 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_pd_256_all_0_r, i64 32)
  %ok462 = icmp eq i32 %c462, 0
  %e462 = call i32 @report(i1 %ok462, ptr @avx2_gather_q_pd_256_all_0_name)
  %s462 = add i32 %s461, %e462
  call void @avx2_gather_q_pd_256_all(ptr %out, ptr @avx2_gather_q_pd_256_all_1_a, ptr @avx2_gather_q_pd_256_all_1_b, ptr @avx2_gather_q_pd_256_all_1_c, ptr getelementptr (i8, ptr @table, i64 128))
  %c463 = call i32 @memcmp(ptr %out, ptr @avx2_gather_q_pd_256_all_1_r, i64 32)
  %ok463 = icmp eq i32 %c463, 0
  %e463 = call i32 @report(i1 %ok463, ptr @avx2_gather_q_pd_256_all_1_name)
  %s463 = add i32 %s462, %e463
  br label %done
done:
  %t = phi i32 [ %s111, %entry ], [ %s463, %avx2 ]
  ret i32 %t
}
