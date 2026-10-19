; Runs the shuffles of ymm_shuffle.ll (cg.ymm_shuffle.t) on fixed inputs and
; compares each result with the one computed beforehand. A failed check
; prints its number; the exit status counts the failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @memcmp(ptr, ptr, i64)
declare i32 @printf(ptr, ...)

@format = private constant [11 x i8] c"failed %d\0A\00"
@out = internal global [64 x i8] zeroinitializer, align 32

@even_v4f64.in = private constant [64 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -16, i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 16, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 20, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 28, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 64], align 32
@even_v4f64.expected = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -16, i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 20, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 28, i8 64], align 32
@odd_v4f64.in = private constant [64 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -16, i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 16, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 20, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 28, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 64], align 32
@odd_v4f64.expected = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 16, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 64], align 32
@even_v8i32.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 14, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0, i8 16, i8 0, i8 0, i8 0], align 32
@even_v8i32.expected = private constant [32 x i8] [i8 1, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0], align 32
@odd_v8i32.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 14, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0, i8 16, i8 0, i8 0, i8 0], align 32
@odd_v8i32.expected = private constant [32 x i8] [i8 4, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 16, i8 0, i8 0, i8 0, i8 20, i8 0, i8 0, i8 0, i8 24, i8 0, i8 0, i8 0, i8 28, i8 0, i8 0, i8 0, i8 32, i8 0, i8 0, i8 0], align 32
@odd_v8f32.in = private constant [64 x i8] [i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 64, i8 64, i8 0, i8 0, i8 -128, i8 64, i8 0, i8 0, i8 -96, i8 64, i8 0, i8 0, i8 -64, i8 64, i8 0, i8 0, i8 -32, i8 64, i8 0, i8 0, i8 0, i8 65, i8 0, i8 0, i8 16, i8 65, i8 0, i8 0, i8 32, i8 65, i8 0, i8 0, i8 48, i8 65, i8 0, i8 0, i8 64, i8 65, i8 0, i8 0, i8 80, i8 65, i8 0, i8 0, i8 96, i8 65, i8 0, i8 0, i8 112, i8 65, i8 0, i8 0, i8 -128, i8 65], align 32
@odd_v8f32.expected = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 -128, i8 64, i8 0, i8 0, i8 -64, i8 64, i8 0, i8 0, i8 0, i8 65, i8 0, i8 0, i8 32, i8 65, i8 0, i8 0, i8 64, i8 65, i8 0, i8 0, i8 96, i8 65, i8 0, i8 0, i8 -128, i8 65], align 32
@funnel_v4f64.in = private constant [64 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -16, i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 16, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 20, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 28, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 64], align 32
@funnel_v4f64.expected = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 34, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 38, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 42, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 46, i8 64], align 32
@funnel_v8i32.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 14, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0, i8 16, i8 0, i8 0, i8 0], align 32
@funnel_v8i32.expected = private constant [32 x i8] [i8 17, i8 0, i8 0, i8 0, i8 19, i8 0, i8 0, i8 0, i8 21, i8 0, i8 0, i8 0, i8 23, i8 0, i8 0, i8 0, i8 25, i8 0, i8 0, i8 0, i8 27, i8 0, i8 0, i8 0, i8 29, i8 0, i8 0, i8 0, i8 31, i8 0, i8 0, i8 0], align 32
@shift_v4f64.in = private constant [64 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -16, i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 16, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 20, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 28, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 64], align 32
@shift_v4f64.expected = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 36, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 40, i8 64], align 32
@reverse_v8i32.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 14, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0, i8 16, i8 0, i8 0, i8 0], align 32
@reverse_v8i32.expected = private constant [32 x i8] [i8 9, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0], align 32
@reverse_v4i64.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0], align 32
@reverse_v4i64.expected = private constant [32 x i8] [i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0], align 32
@swap_halves_v8f32.in = private constant [64 x i8] [i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 64, i8 64, i8 0, i8 0, i8 -128, i8 64, i8 0, i8 0, i8 -96, i8 64, i8 0, i8 0, i8 -64, i8 64, i8 0, i8 0, i8 -32, i8 64, i8 0, i8 0, i8 0, i8 65, i8 0, i8 0, i8 16, i8 65, i8 0, i8 0, i8 32, i8 65, i8 0, i8 0, i8 48, i8 65, i8 0, i8 0, i8 64, i8 65, i8 0, i8 0, i8 80, i8 65, i8 0, i8 0, i8 96, i8 65, i8 0, i8 0, i8 112, i8 65, i8 0, i8 0, i8 -128, i8 65], align 32
@swap_halves_v8f32.expected = private constant [32 x i8] [i8 0, i8 0, i8 -64, i8 64, i8 0, i8 0, i8 0, i8 65, i8 0, i8 0, i8 32, i8 65, i8 0, i8 0, i8 64, i8 65, i8 0, i8 0, i8 -64, i8 64, i8 0, i8 0, i8 0, i8 65, i8 0, i8 0, i8 32, i8 65, i8 0, i8 0, i8 64, i8 65], align 32
@low_halves_v4i64.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0], align 32
@low_halves_v4i64.expected = private constant [32 x i8] [i8 6, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 14, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0], align 32
@interleave_v4f64.in = private constant [64 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -16, i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 16, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 20, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 28, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 64], align 32
@interleave_v4f64.expected = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 38, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 34, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 44, i8 64], align 32
@in_lane_v8i32.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 14, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0, i8 16, i8 0, i8 0, i8 0], align 32
@in_lane_v8i32.expected = private constant [32 x i8] [i8 3, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0, i8 15, i8 0, i8 0, i8 0], align 32
@trunc_v8i64.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 14, i8 0, i8 0, i8 0], align 32
@trunc_v8i64.expected = private constant [32 x i8] [i8 2, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0], align 32
@trunc_v4i64.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 14, i8 0, i8 0, i8 0], align 32
@trunc_v4i64.expected = private constant [16 x i8] [i8 1, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0], align 32
@trunc_sum_v8i64.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 10, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 11, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 13, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 14, i8 0, i8 0, i8 0], align 32
@trunc_sum_v8i64.expected = private constant [32 x i8] [i8 4, i8 0, i8 0, i8 0, i8 9, i8 0, i8 0, i8 0, i8 16, i8 0, i8 0, i8 0, i8 25, i8 0, i8 0, i8 0, i8 36, i8 0, i8 0, i8 0, i8 49, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 81, i8 0, i8 0, i8 0], align 32
@lanes_v4f64.in = private constant [64 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -16, i8 63, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 16, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 20, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 28, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 64], align 32
@lanes_v4f64.expected = private constant [32 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 32, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 24, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 16, i8 64, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 64], align 32
@lane_v2i64.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0], align 32
@lane_v2i64.expected = private constant [8 x i8] [i8 4, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0], align 32
@splat_v8f32.in = private constant [64 x i8] [i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 0, i8 64, i8 0, i8 0, i8 64, i8 64, i8 0, i8 0, i8 -128, i8 64, i8 0, i8 0, i8 -96, i8 64, i8 0, i8 0, i8 -64, i8 64, i8 0, i8 0, i8 -32, i8 64, i8 0, i8 0, i8 0, i8 65, i8 0, i8 0, i8 16, i8 65, i8 0, i8 0, i8 32, i8 65, i8 0, i8 0, i8 48, i8 65, i8 0, i8 0, i8 64, i8 65, i8 0, i8 0, i8 80, i8 65, i8 0, i8 0, i8 96, i8 65, i8 0, i8 0, i8 112, i8 65, i8 0, i8 0, i8 -128, i8 65], align 32
@splat_v8f32.expected = private constant [64 x i8] [i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63, i8 0, i8 0, i8 -128, i8 63], align 32
@splat_after_insert_v4i64.in = private constant [64 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 5, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 6, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 7, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0], align 32
@splat_after_insert_v4i64.expected = private constant [32 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0], align 32

declare void @even_v4f64(ptr, ptr)
declare void @odd_v4f64(ptr, ptr)
declare void @even_v8i32(ptr, ptr)
declare void @odd_v8i32(ptr, ptr)
declare void @odd_v8f32(ptr, ptr)
declare void @funnel_v4f64(ptr, ptr)
declare void @funnel_v8i32(ptr, ptr)
declare void @shift_v4f64(ptr, ptr, double)
declare void @reverse_v8i32(ptr, ptr)
declare void @reverse_v4i64(ptr, ptr)
declare void @swap_halves_v8f32(ptr, ptr)
declare void @low_halves_v4i64(ptr, ptr)
declare void @interleave_v4f64(ptr, ptr)
declare void @in_lane_v8i32(ptr, ptr)
declare void @trunc_v8i64(ptr, ptr)
declare void @trunc_v4i64(ptr, ptr)
declare void @trunc_sum_v8i64(ptr, ptr)
declare void @lanes_v4f64(ptr, ptr)
declare void @lane_v2i64(ptr, ptr)
declare void @splat_v8f32(ptr, ptr)
declare void @splat_after_insert_v4i64(ptr, ptr)

define internal i32 @check(i32 %number, ptr %expected, i64 %size) {
  %c = call i32 @memcmp(ptr @out, ptr %expected, i64 %size)
  %bad = icmp ne i32 %c, 0
  br i1 %bad, label %fail, label %pass
fail:
  call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @even_v4f64(ptr @even_v4f64.in, ptr @out)
  %r0 = call i32 @check(i32 0, ptr @even_v4f64.expected, i64 32)
  %s0 = add i32 0, %r0
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @odd_v4f64(ptr @odd_v4f64.in, ptr @out)
  %r1 = call i32 @check(i32 1, ptr @odd_v4f64.expected, i64 32)
  %s1 = add i32 %s0, %r1
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @even_v8i32(ptr @even_v8i32.in, ptr @out)
  %r2 = call i32 @check(i32 2, ptr @even_v8i32.expected, i64 32)
  %s2 = add i32 %s1, %r2
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @odd_v8i32(ptr @odd_v8i32.in, ptr @out)
  %r3 = call i32 @check(i32 3, ptr @odd_v8i32.expected, i64 32)
  %s3 = add i32 %s2, %r3
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @odd_v8f32(ptr @odd_v8f32.in, ptr @out)
  %r4 = call i32 @check(i32 4, ptr @odd_v8f32.expected, i64 32)
  %s4 = add i32 %s3, %r4
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @funnel_v4f64(ptr @funnel_v4f64.in, ptr @out)
  %r5 = call i32 @check(i32 5, ptr @funnel_v4f64.expected, i64 32)
  %s5 = add i32 %s4, %r5
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @funnel_v8i32(ptr @funnel_v8i32.in, ptr @out)
  %r6 = call i32 @check(i32 6, ptr @funnel_v8i32.expected, i64 32)
  %s6 = add i32 %s5, %r6
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @shift_v4f64(ptr @shift_v4f64.in, ptr @out, double 10.0)
  %r7 = call i32 @check(i32 7, ptr @shift_v4f64.expected, i64 32)
  %s7 = add i32 %s6, %r7
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @reverse_v8i32(ptr @reverse_v8i32.in, ptr @out)
  %r8 = call i32 @check(i32 8, ptr @reverse_v8i32.expected, i64 32)
  %s8 = add i32 %s7, %r8
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @reverse_v4i64(ptr @reverse_v4i64.in, ptr @out)
  %r9 = call i32 @check(i32 9, ptr @reverse_v4i64.expected, i64 32)
  %s9 = add i32 %s8, %r9
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @swap_halves_v8f32(ptr @swap_halves_v8f32.in, ptr @out)
  %r10 = call i32 @check(i32 10, ptr @swap_halves_v8f32.expected, i64 32)
  %s10 = add i32 %s9, %r10
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @low_halves_v4i64(ptr @low_halves_v4i64.in, ptr @out)
  %r11 = call i32 @check(i32 11, ptr @low_halves_v4i64.expected, i64 32)
  %s11 = add i32 %s10, %r11
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @interleave_v4f64(ptr @interleave_v4f64.in, ptr @out)
  %r12 = call i32 @check(i32 12, ptr @interleave_v4f64.expected, i64 32)
  %s12 = add i32 %s11, %r12
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @in_lane_v8i32(ptr @in_lane_v8i32.in, ptr @out)
  %r13 = call i32 @check(i32 13, ptr @in_lane_v8i32.expected, i64 32)
  %s13 = add i32 %s12, %r13
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @trunc_v8i64(ptr @trunc_v8i64.in, ptr @out)
  %r14 = call i32 @check(i32 14, ptr @trunc_v8i64.expected, i64 32)
  %s14 = add i32 %s13, %r14
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @trunc_v4i64(ptr @trunc_v4i64.in, ptr @out)
  %r15 = call i32 @check(i32 15, ptr @trunc_v4i64.expected, i64 16)
  %s15 = add i32 %s14, %r15
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @trunc_sum_v8i64(ptr @trunc_sum_v8i64.in, ptr @out)
  %r16 = call i32 @check(i32 16, ptr @trunc_sum_v8i64.expected, i64 32)
  %s16 = add i32 %s15, %r16
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @lanes_v4f64(ptr @lanes_v4f64.in, ptr @out)
  %r17 = call i32 @check(i32 17, ptr @lanes_v4f64.expected, i64 32)
  %s17 = add i32 %s16, %r17
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @lane_v2i64(ptr @lane_v2i64.in, ptr @out)
  %r18 = call i32 @check(i32 18, ptr @lane_v2i64.expected, i64 8)
  %s18 = add i32 %s17, %r18
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @splat_v8f32(ptr @splat_v8f32.in, ptr @out)
  %r19 = call i32 @check(i32 19, ptr @splat_v8f32.expected, i64 64)
  %s19 = add i32 %s18, %r19
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  call void @splat_after_insert_v4i64(ptr @splat_after_insert_v4i64.in, ptr @out)
  %r20 = call i32 @check(i32 20, ptr @splat_after_insert_v4i64.expected, i64 32)
  %s20 = add i32 %s19, %r20
  ret i32 %s20
}

declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
