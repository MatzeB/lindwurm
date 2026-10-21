; Runs the functions of memcmp_sizes.ll against the C library's memcmp,
; called with a size it cannot know: on equal ranges; after flipping bit 0
; or bit 7 of each byte of the first range, alone and with the last byte;
; with each byte one more and the last one less, and the other way round
; (no byte is 0 or 255), so that only a big-endian order gives the sign;
; and with the bytes just outside both ranges changed; at several
; alignments of each range. The SSE4.1 and x86-64-v3 functions run
; when the first argument says the CPU has them ("sse41", "v3").
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%case = type { ptr, i64, i32, i32, ptr, i1 }

@k = external constant [112 x i8]
@space.a = internal global [128 x i8] zeroinitializer, align 64
@space.b = internal global [128 x i8] zeroinitializer, align 64
@failures = internal global i32 0
@s.sse41 = private constant [6 x i8] c"sse41\00"
@s.v3 = private constant [3 x i8] c"v3\00"
@offsets.a = private constant [4 x i64] [i64 0, i64 1, i64 7, i64 13]
@offsets.b = private constant [4 x i64] [i64 0, i64 6, i64 3, i64 9]
@n.bcmp_sse2_1 = private constant [12 x i8] c"bcmp_sse2_1\00"
@n.bcmp_sse2_2 = private constant [12 x i8] c"bcmp_sse2_2\00"
@n.bcmp_sse2_3 = private constant [12 x i8] c"bcmp_sse2_3\00"
@n.bcmp_sse2_4 = private constant [12 x i8] c"bcmp_sse2_4\00"
@n.bcmp_sse2_5 = private constant [12 x i8] c"bcmp_sse2_5\00"
@n.bcmp_sse2_6 = private constant [12 x i8] c"bcmp_sse2_6\00"
@n.bcmp_sse2_7 = private constant [12 x i8] c"bcmp_sse2_7\00"
@n.bcmp_sse2_8 = private constant [12 x i8] c"bcmp_sse2_8\00"
@n.bcmp_sse2_9 = private constant [12 x i8] c"bcmp_sse2_9\00"
@n.bcmp_sse2_10 = private constant [13 x i8] c"bcmp_sse2_10\00"
@n.bcmp_sse2_11 = private constant [13 x i8] c"bcmp_sse2_11\00"
@n.bcmp_sse2_12 = private constant [13 x i8] c"bcmp_sse2_12\00"
@n.bcmp_sse2_13 = private constant [13 x i8] c"bcmp_sse2_13\00"
@n.bcmp_sse2_14 = private constant [13 x i8] c"bcmp_sse2_14\00"
@n.bcmp_sse2_15 = private constant [13 x i8] c"bcmp_sse2_15\00"
@n.bcmp_sse2_16 = private constant [13 x i8] c"bcmp_sse2_16\00"
@n.bcmp_sse2_17 = private constant [13 x i8] c"bcmp_sse2_17\00"
@n.bcmp_sse2_18 = private constant [13 x i8] c"bcmp_sse2_18\00"
@n.bcmp_sse2_19 = private constant [13 x i8] c"bcmp_sse2_19\00"
@n.bcmp_sse2_20 = private constant [13 x i8] c"bcmp_sse2_20\00"
@n.bcmp_sse2_21 = private constant [13 x i8] c"bcmp_sse2_21\00"
@n.bcmp_sse2_22 = private constant [13 x i8] c"bcmp_sse2_22\00"
@n.bcmp_sse2_23 = private constant [13 x i8] c"bcmp_sse2_23\00"
@n.bcmp_sse2_24 = private constant [13 x i8] c"bcmp_sse2_24\00"
@n.bcmp_sse2_25 = private constant [13 x i8] c"bcmp_sse2_25\00"
@n.bcmp_sse2_26 = private constant [13 x i8] c"bcmp_sse2_26\00"
@n.bcmp_sse2_27 = private constant [13 x i8] c"bcmp_sse2_27\00"
@n.bcmp_sse2_28 = private constant [13 x i8] c"bcmp_sse2_28\00"
@n.bcmp_sse2_29 = private constant [13 x i8] c"bcmp_sse2_29\00"
@n.bcmp_sse2_30 = private constant [13 x i8] c"bcmp_sse2_30\00"
@n.bcmp_sse2_31 = private constant [13 x i8] c"bcmp_sse2_31\00"
@n.bcmp_sse2_32 = private constant [13 x i8] c"bcmp_sse2_32\00"
@n.bcmp_sse2_33 = private constant [13 x i8] c"bcmp_sse2_33\00"
@n.bcmp_sse2_34 = private constant [13 x i8] c"bcmp_sse2_34\00"
@n.bcmp_sse2_47 = private constant [13 x i8] c"bcmp_sse2_47\00"
@n.bcmp_sse2_48 = private constant [13 x i8] c"bcmp_sse2_48\00"
@n.bcmp_sse2_49 = private constant [13 x i8] c"bcmp_sse2_49\00"
@n.bcmp_sse2_63 = private constant [13 x i8] c"bcmp_sse2_63\00"
@n.bcmp_sse2_64 = private constant [13 x i8] c"bcmp_sse2_64\00"
@n.bcmp_sse2_65 = private constant [13 x i8] c"bcmp_sse2_65\00"
@n.bcmp_sse41_1 = private constant [13 x i8] c"bcmp_sse41_1\00"
@n.bcmp_sse41_2 = private constant [13 x i8] c"bcmp_sse41_2\00"
@n.bcmp_sse41_3 = private constant [13 x i8] c"bcmp_sse41_3\00"
@n.bcmp_sse41_4 = private constant [13 x i8] c"bcmp_sse41_4\00"
@n.bcmp_sse41_5 = private constant [13 x i8] c"bcmp_sse41_5\00"
@n.bcmp_sse41_6 = private constant [13 x i8] c"bcmp_sse41_6\00"
@n.bcmp_sse41_7 = private constant [13 x i8] c"bcmp_sse41_7\00"
@n.bcmp_sse41_8 = private constant [13 x i8] c"bcmp_sse41_8\00"
@n.bcmp_sse41_9 = private constant [13 x i8] c"bcmp_sse41_9\00"
@n.bcmp_sse41_10 = private constant [14 x i8] c"bcmp_sse41_10\00"
@n.bcmp_sse41_11 = private constant [14 x i8] c"bcmp_sse41_11\00"
@n.bcmp_sse41_12 = private constant [14 x i8] c"bcmp_sse41_12\00"
@n.bcmp_sse41_13 = private constant [14 x i8] c"bcmp_sse41_13\00"
@n.bcmp_sse41_14 = private constant [14 x i8] c"bcmp_sse41_14\00"
@n.bcmp_sse41_15 = private constant [14 x i8] c"bcmp_sse41_15\00"
@n.bcmp_sse41_16 = private constant [14 x i8] c"bcmp_sse41_16\00"
@n.bcmp_sse41_17 = private constant [14 x i8] c"bcmp_sse41_17\00"
@n.bcmp_sse41_18 = private constant [14 x i8] c"bcmp_sse41_18\00"
@n.bcmp_sse41_19 = private constant [14 x i8] c"bcmp_sse41_19\00"
@n.bcmp_sse41_20 = private constant [14 x i8] c"bcmp_sse41_20\00"
@n.bcmp_sse41_21 = private constant [14 x i8] c"bcmp_sse41_21\00"
@n.bcmp_sse41_22 = private constant [14 x i8] c"bcmp_sse41_22\00"
@n.bcmp_sse41_23 = private constant [14 x i8] c"bcmp_sse41_23\00"
@n.bcmp_sse41_24 = private constant [14 x i8] c"bcmp_sse41_24\00"
@n.bcmp_sse41_25 = private constant [14 x i8] c"bcmp_sse41_25\00"
@n.bcmp_sse41_26 = private constant [14 x i8] c"bcmp_sse41_26\00"
@n.bcmp_sse41_27 = private constant [14 x i8] c"bcmp_sse41_27\00"
@n.bcmp_sse41_28 = private constant [14 x i8] c"bcmp_sse41_28\00"
@n.bcmp_sse41_29 = private constant [14 x i8] c"bcmp_sse41_29\00"
@n.bcmp_sse41_30 = private constant [14 x i8] c"bcmp_sse41_30\00"
@n.bcmp_sse41_31 = private constant [14 x i8] c"bcmp_sse41_31\00"
@n.bcmp_sse41_32 = private constant [14 x i8] c"bcmp_sse41_32\00"
@n.bcmp_sse41_33 = private constant [14 x i8] c"bcmp_sse41_33\00"
@n.bcmp_sse41_34 = private constant [14 x i8] c"bcmp_sse41_34\00"
@n.bcmp_sse41_47 = private constant [14 x i8] c"bcmp_sse41_47\00"
@n.bcmp_sse41_48 = private constant [14 x i8] c"bcmp_sse41_48\00"
@n.bcmp_sse41_49 = private constant [14 x i8] c"bcmp_sse41_49\00"
@n.bcmp_sse41_63 = private constant [14 x i8] c"bcmp_sse41_63\00"
@n.bcmp_sse41_64 = private constant [14 x i8] c"bcmp_sse41_64\00"
@n.bcmp_sse41_65 = private constant [14 x i8] c"bcmp_sse41_65\00"
@n.bcmp_v3_1 = private constant [10 x i8] c"bcmp_v3_1\00"
@n.bcmp_v3_2 = private constant [10 x i8] c"bcmp_v3_2\00"
@n.bcmp_v3_3 = private constant [10 x i8] c"bcmp_v3_3\00"
@n.bcmp_v3_4 = private constant [10 x i8] c"bcmp_v3_4\00"
@n.bcmp_v3_5 = private constant [10 x i8] c"bcmp_v3_5\00"
@n.bcmp_v3_6 = private constant [10 x i8] c"bcmp_v3_6\00"
@n.bcmp_v3_7 = private constant [10 x i8] c"bcmp_v3_7\00"
@n.bcmp_v3_8 = private constant [10 x i8] c"bcmp_v3_8\00"
@n.bcmp_v3_9 = private constant [10 x i8] c"bcmp_v3_9\00"
@n.bcmp_v3_10 = private constant [11 x i8] c"bcmp_v3_10\00"
@n.bcmp_v3_11 = private constant [11 x i8] c"bcmp_v3_11\00"
@n.bcmp_v3_12 = private constant [11 x i8] c"bcmp_v3_12\00"
@n.bcmp_v3_13 = private constant [11 x i8] c"bcmp_v3_13\00"
@n.bcmp_v3_14 = private constant [11 x i8] c"bcmp_v3_14\00"
@n.bcmp_v3_15 = private constant [11 x i8] c"bcmp_v3_15\00"
@n.bcmp_v3_16 = private constant [11 x i8] c"bcmp_v3_16\00"
@n.bcmp_v3_17 = private constant [11 x i8] c"bcmp_v3_17\00"
@n.bcmp_v3_18 = private constant [11 x i8] c"bcmp_v3_18\00"
@n.bcmp_v3_19 = private constant [11 x i8] c"bcmp_v3_19\00"
@n.bcmp_v3_20 = private constant [11 x i8] c"bcmp_v3_20\00"
@n.bcmp_v3_21 = private constant [11 x i8] c"bcmp_v3_21\00"
@n.bcmp_v3_22 = private constant [11 x i8] c"bcmp_v3_22\00"
@n.bcmp_v3_23 = private constant [11 x i8] c"bcmp_v3_23\00"
@n.bcmp_v3_24 = private constant [11 x i8] c"bcmp_v3_24\00"
@n.bcmp_v3_25 = private constant [11 x i8] c"bcmp_v3_25\00"
@n.bcmp_v3_26 = private constant [11 x i8] c"bcmp_v3_26\00"
@n.bcmp_v3_27 = private constant [11 x i8] c"bcmp_v3_27\00"
@n.bcmp_v3_28 = private constant [11 x i8] c"bcmp_v3_28\00"
@n.bcmp_v3_29 = private constant [11 x i8] c"bcmp_v3_29\00"
@n.bcmp_v3_30 = private constant [11 x i8] c"bcmp_v3_30\00"
@n.bcmp_v3_31 = private constant [11 x i8] c"bcmp_v3_31\00"
@n.bcmp_v3_32 = private constant [11 x i8] c"bcmp_v3_32\00"
@n.bcmp_v3_33 = private constant [11 x i8] c"bcmp_v3_33\00"
@n.bcmp_v3_34 = private constant [11 x i8] c"bcmp_v3_34\00"
@n.bcmp_v3_47 = private constant [11 x i8] c"bcmp_v3_47\00"
@n.bcmp_v3_48 = private constant [11 x i8] c"bcmp_v3_48\00"
@n.bcmp_v3_49 = private constant [11 x i8] c"bcmp_v3_49\00"
@n.bcmp_v3_63 = private constant [11 x i8] c"bcmp_v3_63\00"
@n.bcmp_v3_64 = private constant [11 x i8] c"bcmp_v3_64\00"
@n.bcmp_v3_65 = private constant [11 x i8] c"bcmp_v3_65\00"
@n.memcmp_eq_1 = private constant [12 x i8] c"memcmp_eq_1\00"
@n.memcmp_eq_2 = private constant [12 x i8] c"memcmp_eq_2\00"
@n.memcmp_eq_3 = private constant [12 x i8] c"memcmp_eq_3\00"
@n.memcmp_eq_5 = private constant [12 x i8] c"memcmp_eq_5\00"
@n.memcmp_eq_8 = private constant [12 x i8] c"memcmp_eq_8\00"
@n.memcmp_eq_16 = private constant [13 x i8] c"memcmp_eq_16\00"
@n.memcmp_eq_17 = private constant [13 x i8] c"memcmp_eq_17\00"
@n.memcmp_eq_24 = private constant [13 x i8] c"memcmp_eq_24\00"
@n.memcmp_eq_32 = private constant [13 x i8] c"memcmp_eq_32\00"
@n.memcmp_eq_33 = private constant [13 x i8] c"memcmp_eq_33\00"
@n.bcmp_raw_1 = private constant [11 x i8] c"bcmp_raw_1\00"
@n.bcmp_raw_5 = private constant [11 x i8] c"bcmp_raw_5\00"
@n.bcmp_raw_16 = private constant [12 x i8] c"bcmp_raw_16\00"
@n.bcmp_raw_24 = private constant [12 x i8] c"bcmp_raw_24\00"
@n.memcmp_sse2_1 = private constant [14 x i8] c"memcmp_sse2_1\00"
@n.memcmp_sse2_2 = private constant [14 x i8] c"memcmp_sse2_2\00"
@n.memcmp_sse2_3 = private constant [14 x i8] c"memcmp_sse2_3\00"
@n.memcmp_sse2_4 = private constant [14 x i8] c"memcmp_sse2_4\00"
@n.memcmp_sse2_5 = private constant [14 x i8] c"memcmp_sse2_5\00"
@n.memcmp_sse2_6 = private constant [14 x i8] c"memcmp_sse2_6\00"
@n.memcmp_sse2_7 = private constant [14 x i8] c"memcmp_sse2_7\00"
@n.memcmp_sse2_8 = private constant [14 x i8] c"memcmp_sse2_8\00"
@n.memcmp_sse2_9 = private constant [14 x i8] c"memcmp_sse2_9\00"
@n.memcmp_sse2_10 = private constant [15 x i8] c"memcmp_sse2_10\00"
@n.memcmp_sse2_11 = private constant [15 x i8] c"memcmp_sse2_11\00"
@n.memcmp_sse2_12 = private constant [15 x i8] c"memcmp_sse2_12\00"
@n.memcmp_sse2_13 = private constant [15 x i8] c"memcmp_sse2_13\00"
@n.memcmp_sse2_14 = private constant [15 x i8] c"memcmp_sse2_14\00"
@n.memcmp_sse2_15 = private constant [15 x i8] c"memcmp_sse2_15\00"
@n.memcmp_sse2_16 = private constant [15 x i8] c"memcmp_sse2_16\00"
@n.memcmp_sse2_17 = private constant [15 x i8] c"memcmp_sse2_17\00"
@n.memcmp_v3_1 = private constant [12 x i8] c"memcmp_v3_1\00"
@n.memcmp_v3_2 = private constant [12 x i8] c"memcmp_v3_2\00"
@n.memcmp_v3_3 = private constant [12 x i8] c"memcmp_v3_3\00"
@n.memcmp_v3_4 = private constant [12 x i8] c"memcmp_v3_4\00"
@n.memcmp_v3_5 = private constant [12 x i8] c"memcmp_v3_5\00"
@n.memcmp_v3_6 = private constant [12 x i8] c"memcmp_v3_6\00"
@n.memcmp_v3_7 = private constant [12 x i8] c"memcmp_v3_7\00"
@n.memcmp_v3_8 = private constant [12 x i8] c"memcmp_v3_8\00"
@n.memcmp_v3_9 = private constant [12 x i8] c"memcmp_v3_9\00"
@n.memcmp_v3_10 = private constant [13 x i8] c"memcmp_v3_10\00"
@n.memcmp_v3_11 = private constant [13 x i8] c"memcmp_v3_11\00"
@n.memcmp_v3_12 = private constant [13 x i8] c"memcmp_v3_12\00"
@n.memcmp_v3_13 = private constant [13 x i8] c"memcmp_v3_13\00"
@n.memcmp_v3_14 = private constant [13 x i8] c"memcmp_v3_14\00"
@n.memcmp_v3_15 = private constant [13 x i8] c"memcmp_v3_15\00"
@n.memcmp_v3_16 = private constant [13 x i8] c"memcmp_v3_16\00"
@n.memcmp_v3_17 = private constant [13 x i8] c"memcmp_v3_17\00"
@n.memcmp_lt_1 = private constant [12 x i8] c"memcmp_lt_1\00"
@n.memcmp_lt_2 = private constant [12 x i8] c"memcmp_lt_2\00"
@n.memcmp_lt_3 = private constant [12 x i8] c"memcmp_lt_3\00"
@n.memcmp_lt_4 = private constant [12 x i8] c"memcmp_lt_4\00"
@n.memcmp_lt_8 = private constant [12 x i8] c"memcmp_lt_8\00"
@n.memcmp_lt_12 = private constant [13 x i8] c"memcmp_lt_12\00"
@n.memcmp_lt_16 = private constant [13 x i8] c"memcmp_lt_16\00"
@n.memcmp_gt_1 = private constant [12 x i8] c"memcmp_gt_1\00"
@n.memcmp_gt_2 = private constant [12 x i8] c"memcmp_gt_2\00"
@n.memcmp_gt_3 = private constant [12 x i8] c"memcmp_gt_3\00"
@n.memcmp_gt_4 = private constant [12 x i8] c"memcmp_gt_4\00"
@n.memcmp_gt_8 = private constant [12 x i8] c"memcmp_gt_8\00"
@n.memcmp_gt_12 = private constant [13 x i8] c"memcmp_gt_12\00"
@n.memcmp_gt_16 = private constant [13 x i8] c"memcmp_gt_16\00"
@n.memcmp_le_1 = private constant [12 x i8] c"memcmp_le_1\00"
@n.memcmp_le_2 = private constant [12 x i8] c"memcmp_le_2\00"
@n.memcmp_le_3 = private constant [12 x i8] c"memcmp_le_3\00"
@n.memcmp_le_4 = private constant [12 x i8] c"memcmp_le_4\00"
@n.memcmp_le_8 = private constant [12 x i8] c"memcmp_le_8\00"
@n.memcmp_le_12 = private constant [13 x i8] c"memcmp_le_12\00"
@n.memcmp_le_16 = private constant [13 x i8] c"memcmp_le_16\00"
@n.memcmp_ge_1 = private constant [12 x i8] c"memcmp_ge_1\00"
@n.memcmp_ge_2 = private constant [12 x i8] c"memcmp_ge_2\00"
@n.memcmp_ge_3 = private constant [12 x i8] c"memcmp_ge_3\00"
@n.memcmp_ge_4 = private constant [12 x i8] c"memcmp_ge_4\00"
@n.memcmp_ge_8 = private constant [12 x i8] c"memcmp_ge_8\00"
@n.memcmp_ge_12 = private constant [13 x i8] c"memcmp_ge_12\00"
@n.memcmp_ge_16 = private constant [13 x i8] c"memcmp_ge_16\00"
@n.memcmp_sign_1 = private constant [14 x i8] c"memcmp_sign_1\00"
@n.memcmp_sign_2 = private constant [14 x i8] c"memcmp_sign_2\00"
@n.memcmp_sign_3 = private constant [14 x i8] c"memcmp_sign_3\00"
@n.memcmp_sign_4 = private constant [14 x i8] c"memcmp_sign_4\00"
@n.memcmp_sign_8 = private constant [14 x i8] c"memcmp_sign_8\00"
@n.memcmp_sign_12 = private constant [15 x i8] c"memcmp_sign_12\00"
@n.memcmp_sign_16 = private constant [15 x i8] c"memcmp_sign_16\00"
@n.bcmp_k_3 = private constant [9 x i8] c"bcmp_k_3\00"
@n.memcmp_k_3 = private constant [11 x i8] c"memcmp_k_3\00"
@n.bcmp_k_5 = private constant [9 x i8] c"bcmp_k_5\00"
@n.memcmp_k_5 = private constant [11 x i8] c"memcmp_k_5\00"
@n.bcmp_k_8 = private constant [9 x i8] c"bcmp_k_8\00"
@n.memcmp_k_8 = private constant [11 x i8] c"memcmp_k_8\00"
@n.bcmp_k_12 = private constant [10 x i8] c"bcmp_k_12\00"
@n.memcmp_k_12 = private constant [12 x i8] c"memcmp_k_12\00"
@n.bcmp_k_16 = private constant [10 x i8] c"bcmp_k_16\00"
@n.memcmp_k_16 = private constant [12 x i8] c"memcmp_k_16\00"
@n.bcmp_k_24 = private constant [10 x i8] c"bcmp_k_24\00"
@n.bcmp_k_32 = private constant [10 x i8] c"bcmp_k_32\00"
@n.bcmp_k_33 = private constant [10 x i8] c"bcmp_k_33\00"

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @strcmp(ptr, ptr)
declare i32 @bcmp_sse2_1(ptr, ptr)
declare i32 @bcmp_sse2_2(ptr, ptr)
declare i32 @bcmp_sse2_3(ptr, ptr)
declare i32 @bcmp_sse2_4(ptr, ptr)
declare i32 @bcmp_sse2_5(ptr, ptr)
declare i32 @bcmp_sse2_6(ptr, ptr)
declare i32 @bcmp_sse2_7(ptr, ptr)
declare i32 @bcmp_sse2_8(ptr, ptr)
declare i32 @bcmp_sse2_9(ptr, ptr)
declare i32 @bcmp_sse2_10(ptr, ptr)
declare i32 @bcmp_sse2_11(ptr, ptr)
declare i32 @bcmp_sse2_12(ptr, ptr)
declare i32 @bcmp_sse2_13(ptr, ptr)
declare i32 @bcmp_sse2_14(ptr, ptr)
declare i32 @bcmp_sse2_15(ptr, ptr)
declare i32 @bcmp_sse2_16(ptr, ptr)
declare i32 @bcmp_sse2_17(ptr, ptr)
declare i32 @bcmp_sse2_18(ptr, ptr)
declare i32 @bcmp_sse2_19(ptr, ptr)
declare i32 @bcmp_sse2_20(ptr, ptr)
declare i32 @bcmp_sse2_21(ptr, ptr)
declare i32 @bcmp_sse2_22(ptr, ptr)
declare i32 @bcmp_sse2_23(ptr, ptr)
declare i32 @bcmp_sse2_24(ptr, ptr)
declare i32 @bcmp_sse2_25(ptr, ptr)
declare i32 @bcmp_sse2_26(ptr, ptr)
declare i32 @bcmp_sse2_27(ptr, ptr)
declare i32 @bcmp_sse2_28(ptr, ptr)
declare i32 @bcmp_sse2_29(ptr, ptr)
declare i32 @bcmp_sse2_30(ptr, ptr)
declare i32 @bcmp_sse2_31(ptr, ptr)
declare i32 @bcmp_sse2_32(ptr, ptr)
declare i32 @bcmp_sse2_33(ptr, ptr)
declare i32 @bcmp_sse2_34(ptr, ptr)
declare i32 @bcmp_sse2_47(ptr, ptr)
declare i32 @bcmp_sse2_48(ptr, ptr)
declare i32 @bcmp_sse2_49(ptr, ptr)
declare i32 @bcmp_sse2_63(ptr, ptr)
declare i32 @bcmp_sse2_64(ptr, ptr)
declare i32 @bcmp_sse2_65(ptr, ptr)
declare i32 @bcmp_sse41_1(ptr, ptr)
declare i32 @bcmp_sse41_2(ptr, ptr)
declare i32 @bcmp_sse41_3(ptr, ptr)
declare i32 @bcmp_sse41_4(ptr, ptr)
declare i32 @bcmp_sse41_5(ptr, ptr)
declare i32 @bcmp_sse41_6(ptr, ptr)
declare i32 @bcmp_sse41_7(ptr, ptr)
declare i32 @bcmp_sse41_8(ptr, ptr)
declare i32 @bcmp_sse41_9(ptr, ptr)
declare i32 @bcmp_sse41_10(ptr, ptr)
declare i32 @bcmp_sse41_11(ptr, ptr)
declare i32 @bcmp_sse41_12(ptr, ptr)
declare i32 @bcmp_sse41_13(ptr, ptr)
declare i32 @bcmp_sse41_14(ptr, ptr)
declare i32 @bcmp_sse41_15(ptr, ptr)
declare i32 @bcmp_sse41_16(ptr, ptr)
declare i32 @bcmp_sse41_17(ptr, ptr)
declare i32 @bcmp_sse41_18(ptr, ptr)
declare i32 @bcmp_sse41_19(ptr, ptr)
declare i32 @bcmp_sse41_20(ptr, ptr)
declare i32 @bcmp_sse41_21(ptr, ptr)
declare i32 @bcmp_sse41_22(ptr, ptr)
declare i32 @bcmp_sse41_23(ptr, ptr)
declare i32 @bcmp_sse41_24(ptr, ptr)
declare i32 @bcmp_sse41_25(ptr, ptr)
declare i32 @bcmp_sse41_26(ptr, ptr)
declare i32 @bcmp_sse41_27(ptr, ptr)
declare i32 @bcmp_sse41_28(ptr, ptr)
declare i32 @bcmp_sse41_29(ptr, ptr)
declare i32 @bcmp_sse41_30(ptr, ptr)
declare i32 @bcmp_sse41_31(ptr, ptr)
declare i32 @bcmp_sse41_32(ptr, ptr)
declare i32 @bcmp_sse41_33(ptr, ptr)
declare i32 @bcmp_sse41_34(ptr, ptr)
declare i32 @bcmp_sse41_47(ptr, ptr)
declare i32 @bcmp_sse41_48(ptr, ptr)
declare i32 @bcmp_sse41_49(ptr, ptr)
declare i32 @bcmp_sse41_63(ptr, ptr)
declare i32 @bcmp_sse41_64(ptr, ptr)
declare i32 @bcmp_sse41_65(ptr, ptr)
declare i32 @bcmp_v3_1(ptr, ptr)
declare i32 @bcmp_v3_2(ptr, ptr)
declare i32 @bcmp_v3_3(ptr, ptr)
declare i32 @bcmp_v3_4(ptr, ptr)
declare i32 @bcmp_v3_5(ptr, ptr)
declare i32 @bcmp_v3_6(ptr, ptr)
declare i32 @bcmp_v3_7(ptr, ptr)
declare i32 @bcmp_v3_8(ptr, ptr)
declare i32 @bcmp_v3_9(ptr, ptr)
declare i32 @bcmp_v3_10(ptr, ptr)
declare i32 @bcmp_v3_11(ptr, ptr)
declare i32 @bcmp_v3_12(ptr, ptr)
declare i32 @bcmp_v3_13(ptr, ptr)
declare i32 @bcmp_v3_14(ptr, ptr)
declare i32 @bcmp_v3_15(ptr, ptr)
declare i32 @bcmp_v3_16(ptr, ptr)
declare i32 @bcmp_v3_17(ptr, ptr)
declare i32 @bcmp_v3_18(ptr, ptr)
declare i32 @bcmp_v3_19(ptr, ptr)
declare i32 @bcmp_v3_20(ptr, ptr)
declare i32 @bcmp_v3_21(ptr, ptr)
declare i32 @bcmp_v3_22(ptr, ptr)
declare i32 @bcmp_v3_23(ptr, ptr)
declare i32 @bcmp_v3_24(ptr, ptr)
declare i32 @bcmp_v3_25(ptr, ptr)
declare i32 @bcmp_v3_26(ptr, ptr)
declare i32 @bcmp_v3_27(ptr, ptr)
declare i32 @bcmp_v3_28(ptr, ptr)
declare i32 @bcmp_v3_29(ptr, ptr)
declare i32 @bcmp_v3_30(ptr, ptr)
declare i32 @bcmp_v3_31(ptr, ptr)
declare i32 @bcmp_v3_32(ptr, ptr)
declare i32 @bcmp_v3_33(ptr, ptr)
declare i32 @bcmp_v3_34(ptr, ptr)
declare i32 @bcmp_v3_47(ptr, ptr)
declare i32 @bcmp_v3_48(ptr, ptr)
declare i32 @bcmp_v3_49(ptr, ptr)
declare i32 @bcmp_v3_63(ptr, ptr)
declare i32 @bcmp_v3_64(ptr, ptr)
declare i32 @bcmp_v3_65(ptr, ptr)
declare i32 @memcmp_eq_1(ptr, ptr)
declare i32 @memcmp_eq_2(ptr, ptr)
declare i32 @memcmp_eq_3(ptr, ptr)
declare i32 @memcmp_eq_5(ptr, ptr)
declare i32 @memcmp_eq_8(ptr, ptr)
declare i32 @memcmp_eq_16(ptr, ptr)
declare i32 @memcmp_eq_17(ptr, ptr)
declare i32 @memcmp_eq_24(ptr, ptr)
declare i32 @memcmp_eq_32(ptr, ptr)
declare i32 @memcmp_eq_33(ptr, ptr)
declare i32 @bcmp_raw_1(ptr, ptr)
declare i32 @bcmp_raw_5(ptr, ptr)
declare i32 @bcmp_raw_16(ptr, ptr)
declare i32 @bcmp_raw_24(ptr, ptr)
declare i32 @memcmp_sse2_1(ptr, ptr)
declare i32 @memcmp_sse2_2(ptr, ptr)
declare i32 @memcmp_sse2_3(ptr, ptr)
declare i32 @memcmp_sse2_4(ptr, ptr)
declare i32 @memcmp_sse2_5(ptr, ptr)
declare i32 @memcmp_sse2_6(ptr, ptr)
declare i32 @memcmp_sse2_7(ptr, ptr)
declare i32 @memcmp_sse2_8(ptr, ptr)
declare i32 @memcmp_sse2_9(ptr, ptr)
declare i32 @memcmp_sse2_10(ptr, ptr)
declare i32 @memcmp_sse2_11(ptr, ptr)
declare i32 @memcmp_sse2_12(ptr, ptr)
declare i32 @memcmp_sse2_13(ptr, ptr)
declare i32 @memcmp_sse2_14(ptr, ptr)
declare i32 @memcmp_sse2_15(ptr, ptr)
declare i32 @memcmp_sse2_16(ptr, ptr)
declare i32 @memcmp_sse2_17(ptr, ptr)
declare i32 @memcmp_v3_1(ptr, ptr)
declare i32 @memcmp_v3_2(ptr, ptr)
declare i32 @memcmp_v3_3(ptr, ptr)
declare i32 @memcmp_v3_4(ptr, ptr)
declare i32 @memcmp_v3_5(ptr, ptr)
declare i32 @memcmp_v3_6(ptr, ptr)
declare i32 @memcmp_v3_7(ptr, ptr)
declare i32 @memcmp_v3_8(ptr, ptr)
declare i32 @memcmp_v3_9(ptr, ptr)
declare i32 @memcmp_v3_10(ptr, ptr)
declare i32 @memcmp_v3_11(ptr, ptr)
declare i32 @memcmp_v3_12(ptr, ptr)
declare i32 @memcmp_v3_13(ptr, ptr)
declare i32 @memcmp_v3_14(ptr, ptr)
declare i32 @memcmp_v3_15(ptr, ptr)
declare i32 @memcmp_v3_16(ptr, ptr)
declare i32 @memcmp_v3_17(ptr, ptr)
declare i32 @memcmp_lt_1(ptr, ptr)
declare i32 @memcmp_lt_2(ptr, ptr)
declare i32 @memcmp_lt_3(ptr, ptr)
declare i32 @memcmp_lt_4(ptr, ptr)
declare i32 @memcmp_lt_8(ptr, ptr)
declare i32 @memcmp_lt_12(ptr, ptr)
declare i32 @memcmp_lt_16(ptr, ptr)
declare i32 @memcmp_gt_1(ptr, ptr)
declare i32 @memcmp_gt_2(ptr, ptr)
declare i32 @memcmp_gt_3(ptr, ptr)
declare i32 @memcmp_gt_4(ptr, ptr)
declare i32 @memcmp_gt_8(ptr, ptr)
declare i32 @memcmp_gt_12(ptr, ptr)
declare i32 @memcmp_gt_16(ptr, ptr)
declare i32 @memcmp_le_1(ptr, ptr)
declare i32 @memcmp_le_2(ptr, ptr)
declare i32 @memcmp_le_3(ptr, ptr)
declare i32 @memcmp_le_4(ptr, ptr)
declare i32 @memcmp_le_8(ptr, ptr)
declare i32 @memcmp_le_12(ptr, ptr)
declare i32 @memcmp_le_16(ptr, ptr)
declare i32 @memcmp_ge_1(ptr, ptr)
declare i32 @memcmp_ge_2(ptr, ptr)
declare i32 @memcmp_ge_3(ptr, ptr)
declare i32 @memcmp_ge_4(ptr, ptr)
declare i32 @memcmp_ge_8(ptr, ptr)
declare i32 @memcmp_ge_12(ptr, ptr)
declare i32 @memcmp_ge_16(ptr, ptr)
declare i32 @memcmp_sign_1(ptr, ptr)
declare i32 @memcmp_sign_2(ptr, ptr)
declare i32 @memcmp_sign_3(ptr, ptr)
declare i32 @memcmp_sign_4(ptr, ptr)
declare i32 @memcmp_sign_8(ptr, ptr)
declare i32 @memcmp_sign_12(ptr, ptr)
declare i32 @memcmp_sign_16(ptr, ptr)
declare i32 @bcmp_k_3(ptr, ptr)
declare i32 @memcmp_k_3(ptr, ptr)
declare i32 @bcmp_k_5(ptr, ptr)
declare i32 @memcmp_k_5(ptr, ptr)
declare i32 @bcmp_k_8(ptr, ptr)
declare i32 @memcmp_k_8(ptr, ptr)
declare i32 @bcmp_k_12(ptr, ptr)
declare i32 @memcmp_k_12(ptr, ptr)
declare i32 @bcmp_k_16(ptr, ptr)
declare i32 @memcmp_k_16(ptr, ptr)
declare i32 @bcmp_k_24(ptr, ptr)
declare i32 @bcmp_k_32(ptr, ptr)
declare i32 @bcmp_k_33(ptr, ptr)

@cases = private constant [216 x %case] [
  %case { ptr @bcmp_sse2_1, i64 1, i32 0, i32 0, ptr @n.bcmp_sse2_1, i1 false },
  %case { ptr @bcmp_sse2_2, i64 2, i32 0, i32 0, ptr @n.bcmp_sse2_2, i1 false },
  %case { ptr @bcmp_sse2_3, i64 3, i32 0, i32 0, ptr @n.bcmp_sse2_3, i1 false },
  %case { ptr @bcmp_sse2_4, i64 4, i32 0, i32 0, ptr @n.bcmp_sse2_4, i1 false },
  %case { ptr @bcmp_sse2_5, i64 5, i32 0, i32 0, ptr @n.bcmp_sse2_5, i1 false },
  %case { ptr @bcmp_sse2_6, i64 6, i32 0, i32 0, ptr @n.bcmp_sse2_6, i1 false },
  %case { ptr @bcmp_sse2_7, i64 7, i32 0, i32 0, ptr @n.bcmp_sse2_7, i1 false },
  %case { ptr @bcmp_sse2_8, i64 8, i32 0, i32 0, ptr @n.bcmp_sse2_8, i1 false },
  %case { ptr @bcmp_sse2_9, i64 9, i32 0, i32 0, ptr @n.bcmp_sse2_9, i1 false },
  %case { ptr @bcmp_sse2_10, i64 10, i32 0, i32 0, ptr @n.bcmp_sse2_10, i1 false },
  %case { ptr @bcmp_sse2_11, i64 11, i32 0, i32 0, ptr @n.bcmp_sse2_11, i1 false },
  %case { ptr @bcmp_sse2_12, i64 12, i32 0, i32 0, ptr @n.bcmp_sse2_12, i1 false },
  %case { ptr @bcmp_sse2_13, i64 13, i32 0, i32 0, ptr @n.bcmp_sse2_13, i1 false },
  %case { ptr @bcmp_sse2_14, i64 14, i32 0, i32 0, ptr @n.bcmp_sse2_14, i1 false },
  %case { ptr @bcmp_sse2_15, i64 15, i32 0, i32 0, ptr @n.bcmp_sse2_15, i1 false },
  %case { ptr @bcmp_sse2_16, i64 16, i32 0, i32 0, ptr @n.bcmp_sse2_16, i1 false },
  %case { ptr @bcmp_sse2_17, i64 17, i32 0, i32 0, ptr @n.bcmp_sse2_17, i1 false },
  %case { ptr @bcmp_sse2_18, i64 18, i32 0, i32 0, ptr @n.bcmp_sse2_18, i1 false },
  %case { ptr @bcmp_sse2_19, i64 19, i32 0, i32 0, ptr @n.bcmp_sse2_19, i1 false },
  %case { ptr @bcmp_sse2_20, i64 20, i32 0, i32 0, ptr @n.bcmp_sse2_20, i1 false },
  %case { ptr @bcmp_sse2_21, i64 21, i32 0, i32 0, ptr @n.bcmp_sse2_21, i1 false },
  %case { ptr @bcmp_sse2_22, i64 22, i32 0, i32 0, ptr @n.bcmp_sse2_22, i1 false },
  %case { ptr @bcmp_sse2_23, i64 23, i32 0, i32 0, ptr @n.bcmp_sse2_23, i1 false },
  %case { ptr @bcmp_sse2_24, i64 24, i32 0, i32 0, ptr @n.bcmp_sse2_24, i1 false },
  %case { ptr @bcmp_sse2_25, i64 25, i32 0, i32 0, ptr @n.bcmp_sse2_25, i1 false },
  %case { ptr @bcmp_sse2_26, i64 26, i32 0, i32 0, ptr @n.bcmp_sse2_26, i1 false },
  %case { ptr @bcmp_sse2_27, i64 27, i32 0, i32 0, ptr @n.bcmp_sse2_27, i1 false },
  %case { ptr @bcmp_sse2_28, i64 28, i32 0, i32 0, ptr @n.bcmp_sse2_28, i1 false },
  %case { ptr @bcmp_sse2_29, i64 29, i32 0, i32 0, ptr @n.bcmp_sse2_29, i1 false },
  %case { ptr @bcmp_sse2_30, i64 30, i32 0, i32 0, ptr @n.bcmp_sse2_30, i1 false },
  %case { ptr @bcmp_sse2_31, i64 31, i32 0, i32 0, ptr @n.bcmp_sse2_31, i1 false },
  %case { ptr @bcmp_sse2_32, i64 32, i32 0, i32 0, ptr @n.bcmp_sse2_32, i1 false },
  %case { ptr @bcmp_sse2_33, i64 33, i32 0, i32 0, ptr @n.bcmp_sse2_33, i1 false },
  %case { ptr @bcmp_sse2_34, i64 34, i32 0, i32 0, ptr @n.bcmp_sse2_34, i1 false },
  %case { ptr @bcmp_sse2_47, i64 47, i32 0, i32 0, ptr @n.bcmp_sse2_47, i1 false },
  %case { ptr @bcmp_sse2_48, i64 48, i32 0, i32 0, ptr @n.bcmp_sse2_48, i1 false },
  %case { ptr @bcmp_sse2_49, i64 49, i32 0, i32 0, ptr @n.bcmp_sse2_49, i1 false },
  %case { ptr @bcmp_sse2_63, i64 63, i32 0, i32 0, ptr @n.bcmp_sse2_63, i1 false },
  %case { ptr @bcmp_sse2_64, i64 64, i32 0, i32 0, ptr @n.bcmp_sse2_64, i1 false },
  %case { ptr @bcmp_sse2_65, i64 65, i32 0, i32 0, ptr @n.bcmp_sse2_65, i1 false },
  %case { ptr @bcmp_sse41_1, i64 1, i32 0, i32 1, ptr @n.bcmp_sse41_1, i1 false },
  %case { ptr @bcmp_sse41_2, i64 2, i32 0, i32 1, ptr @n.bcmp_sse41_2, i1 false },
  %case { ptr @bcmp_sse41_3, i64 3, i32 0, i32 1, ptr @n.bcmp_sse41_3, i1 false },
  %case { ptr @bcmp_sse41_4, i64 4, i32 0, i32 1, ptr @n.bcmp_sse41_4, i1 false },
  %case { ptr @bcmp_sse41_5, i64 5, i32 0, i32 1, ptr @n.bcmp_sse41_5, i1 false },
  %case { ptr @bcmp_sse41_6, i64 6, i32 0, i32 1, ptr @n.bcmp_sse41_6, i1 false },
  %case { ptr @bcmp_sse41_7, i64 7, i32 0, i32 1, ptr @n.bcmp_sse41_7, i1 false },
  %case { ptr @bcmp_sse41_8, i64 8, i32 0, i32 1, ptr @n.bcmp_sse41_8, i1 false },
  %case { ptr @bcmp_sse41_9, i64 9, i32 0, i32 1, ptr @n.bcmp_sse41_9, i1 false },
  %case { ptr @bcmp_sse41_10, i64 10, i32 0, i32 1, ptr @n.bcmp_sse41_10, i1 false },
  %case { ptr @bcmp_sse41_11, i64 11, i32 0, i32 1, ptr @n.bcmp_sse41_11, i1 false },
  %case { ptr @bcmp_sse41_12, i64 12, i32 0, i32 1, ptr @n.bcmp_sse41_12, i1 false },
  %case { ptr @bcmp_sse41_13, i64 13, i32 0, i32 1, ptr @n.bcmp_sse41_13, i1 false },
  %case { ptr @bcmp_sse41_14, i64 14, i32 0, i32 1, ptr @n.bcmp_sse41_14, i1 false },
  %case { ptr @bcmp_sse41_15, i64 15, i32 0, i32 1, ptr @n.bcmp_sse41_15, i1 false },
  %case { ptr @bcmp_sse41_16, i64 16, i32 0, i32 1, ptr @n.bcmp_sse41_16, i1 false },
  %case { ptr @bcmp_sse41_17, i64 17, i32 0, i32 1, ptr @n.bcmp_sse41_17, i1 false },
  %case { ptr @bcmp_sse41_18, i64 18, i32 0, i32 1, ptr @n.bcmp_sse41_18, i1 false },
  %case { ptr @bcmp_sse41_19, i64 19, i32 0, i32 1, ptr @n.bcmp_sse41_19, i1 false },
  %case { ptr @bcmp_sse41_20, i64 20, i32 0, i32 1, ptr @n.bcmp_sse41_20, i1 false },
  %case { ptr @bcmp_sse41_21, i64 21, i32 0, i32 1, ptr @n.bcmp_sse41_21, i1 false },
  %case { ptr @bcmp_sse41_22, i64 22, i32 0, i32 1, ptr @n.bcmp_sse41_22, i1 false },
  %case { ptr @bcmp_sse41_23, i64 23, i32 0, i32 1, ptr @n.bcmp_sse41_23, i1 false },
  %case { ptr @bcmp_sse41_24, i64 24, i32 0, i32 1, ptr @n.bcmp_sse41_24, i1 false },
  %case { ptr @bcmp_sse41_25, i64 25, i32 0, i32 1, ptr @n.bcmp_sse41_25, i1 false },
  %case { ptr @bcmp_sse41_26, i64 26, i32 0, i32 1, ptr @n.bcmp_sse41_26, i1 false },
  %case { ptr @bcmp_sse41_27, i64 27, i32 0, i32 1, ptr @n.bcmp_sse41_27, i1 false },
  %case { ptr @bcmp_sse41_28, i64 28, i32 0, i32 1, ptr @n.bcmp_sse41_28, i1 false },
  %case { ptr @bcmp_sse41_29, i64 29, i32 0, i32 1, ptr @n.bcmp_sse41_29, i1 false },
  %case { ptr @bcmp_sse41_30, i64 30, i32 0, i32 1, ptr @n.bcmp_sse41_30, i1 false },
  %case { ptr @bcmp_sse41_31, i64 31, i32 0, i32 1, ptr @n.bcmp_sse41_31, i1 false },
  %case { ptr @bcmp_sse41_32, i64 32, i32 0, i32 1, ptr @n.bcmp_sse41_32, i1 false },
  %case { ptr @bcmp_sse41_33, i64 33, i32 0, i32 1, ptr @n.bcmp_sse41_33, i1 false },
  %case { ptr @bcmp_sse41_34, i64 34, i32 0, i32 1, ptr @n.bcmp_sse41_34, i1 false },
  %case { ptr @bcmp_sse41_47, i64 47, i32 0, i32 1, ptr @n.bcmp_sse41_47, i1 false },
  %case { ptr @bcmp_sse41_48, i64 48, i32 0, i32 1, ptr @n.bcmp_sse41_48, i1 false },
  %case { ptr @bcmp_sse41_49, i64 49, i32 0, i32 1, ptr @n.bcmp_sse41_49, i1 false },
  %case { ptr @bcmp_sse41_63, i64 63, i32 0, i32 1, ptr @n.bcmp_sse41_63, i1 false },
  %case { ptr @bcmp_sse41_64, i64 64, i32 0, i32 1, ptr @n.bcmp_sse41_64, i1 false },
  %case { ptr @bcmp_sse41_65, i64 65, i32 0, i32 1, ptr @n.bcmp_sse41_65, i1 false },
  %case { ptr @bcmp_v3_1, i64 1, i32 0, i32 2, ptr @n.bcmp_v3_1, i1 false },
  %case { ptr @bcmp_v3_2, i64 2, i32 0, i32 2, ptr @n.bcmp_v3_2, i1 false },
  %case { ptr @bcmp_v3_3, i64 3, i32 0, i32 2, ptr @n.bcmp_v3_3, i1 false },
  %case { ptr @bcmp_v3_4, i64 4, i32 0, i32 2, ptr @n.bcmp_v3_4, i1 false },
  %case { ptr @bcmp_v3_5, i64 5, i32 0, i32 2, ptr @n.bcmp_v3_5, i1 false },
  %case { ptr @bcmp_v3_6, i64 6, i32 0, i32 2, ptr @n.bcmp_v3_6, i1 false },
  %case { ptr @bcmp_v3_7, i64 7, i32 0, i32 2, ptr @n.bcmp_v3_7, i1 false },
  %case { ptr @bcmp_v3_8, i64 8, i32 0, i32 2, ptr @n.bcmp_v3_8, i1 false },
  %case { ptr @bcmp_v3_9, i64 9, i32 0, i32 2, ptr @n.bcmp_v3_9, i1 false },
  %case { ptr @bcmp_v3_10, i64 10, i32 0, i32 2, ptr @n.bcmp_v3_10, i1 false },
  %case { ptr @bcmp_v3_11, i64 11, i32 0, i32 2, ptr @n.bcmp_v3_11, i1 false },
  %case { ptr @bcmp_v3_12, i64 12, i32 0, i32 2, ptr @n.bcmp_v3_12, i1 false },
  %case { ptr @bcmp_v3_13, i64 13, i32 0, i32 2, ptr @n.bcmp_v3_13, i1 false },
  %case { ptr @bcmp_v3_14, i64 14, i32 0, i32 2, ptr @n.bcmp_v3_14, i1 false },
  %case { ptr @bcmp_v3_15, i64 15, i32 0, i32 2, ptr @n.bcmp_v3_15, i1 false },
  %case { ptr @bcmp_v3_16, i64 16, i32 0, i32 2, ptr @n.bcmp_v3_16, i1 false },
  %case { ptr @bcmp_v3_17, i64 17, i32 0, i32 2, ptr @n.bcmp_v3_17, i1 false },
  %case { ptr @bcmp_v3_18, i64 18, i32 0, i32 2, ptr @n.bcmp_v3_18, i1 false },
  %case { ptr @bcmp_v3_19, i64 19, i32 0, i32 2, ptr @n.bcmp_v3_19, i1 false },
  %case { ptr @bcmp_v3_20, i64 20, i32 0, i32 2, ptr @n.bcmp_v3_20, i1 false },
  %case { ptr @bcmp_v3_21, i64 21, i32 0, i32 2, ptr @n.bcmp_v3_21, i1 false },
  %case { ptr @bcmp_v3_22, i64 22, i32 0, i32 2, ptr @n.bcmp_v3_22, i1 false },
  %case { ptr @bcmp_v3_23, i64 23, i32 0, i32 2, ptr @n.bcmp_v3_23, i1 false },
  %case { ptr @bcmp_v3_24, i64 24, i32 0, i32 2, ptr @n.bcmp_v3_24, i1 false },
  %case { ptr @bcmp_v3_25, i64 25, i32 0, i32 2, ptr @n.bcmp_v3_25, i1 false },
  %case { ptr @bcmp_v3_26, i64 26, i32 0, i32 2, ptr @n.bcmp_v3_26, i1 false },
  %case { ptr @bcmp_v3_27, i64 27, i32 0, i32 2, ptr @n.bcmp_v3_27, i1 false },
  %case { ptr @bcmp_v3_28, i64 28, i32 0, i32 2, ptr @n.bcmp_v3_28, i1 false },
  %case { ptr @bcmp_v3_29, i64 29, i32 0, i32 2, ptr @n.bcmp_v3_29, i1 false },
  %case { ptr @bcmp_v3_30, i64 30, i32 0, i32 2, ptr @n.bcmp_v3_30, i1 false },
  %case { ptr @bcmp_v3_31, i64 31, i32 0, i32 2, ptr @n.bcmp_v3_31, i1 false },
  %case { ptr @bcmp_v3_32, i64 32, i32 0, i32 2, ptr @n.bcmp_v3_32, i1 false },
  %case { ptr @bcmp_v3_33, i64 33, i32 0, i32 2, ptr @n.bcmp_v3_33, i1 false },
  %case { ptr @bcmp_v3_34, i64 34, i32 0, i32 2, ptr @n.bcmp_v3_34, i1 false },
  %case { ptr @bcmp_v3_47, i64 47, i32 0, i32 2, ptr @n.bcmp_v3_47, i1 false },
  %case { ptr @bcmp_v3_48, i64 48, i32 0, i32 2, ptr @n.bcmp_v3_48, i1 false },
  %case { ptr @bcmp_v3_49, i64 49, i32 0, i32 2, ptr @n.bcmp_v3_49, i1 false },
  %case { ptr @bcmp_v3_63, i64 63, i32 0, i32 2, ptr @n.bcmp_v3_63, i1 false },
  %case { ptr @bcmp_v3_64, i64 64, i32 0, i32 2, ptr @n.bcmp_v3_64, i1 false },
  %case { ptr @bcmp_v3_65, i64 65, i32 0, i32 2, ptr @n.bcmp_v3_65, i1 false },
  %case { ptr @memcmp_eq_1, i64 1, i32 2, i32 0, ptr @n.memcmp_eq_1, i1 false },
  %case { ptr @memcmp_eq_2, i64 2, i32 2, i32 0, ptr @n.memcmp_eq_2, i1 false },
  %case { ptr @memcmp_eq_3, i64 3, i32 2, i32 0, ptr @n.memcmp_eq_3, i1 false },
  %case { ptr @memcmp_eq_5, i64 5, i32 2, i32 0, ptr @n.memcmp_eq_5, i1 false },
  %case { ptr @memcmp_eq_8, i64 8, i32 2, i32 0, ptr @n.memcmp_eq_8, i1 false },
  %case { ptr @memcmp_eq_16, i64 16, i32 2, i32 0, ptr @n.memcmp_eq_16, i1 false },
  %case { ptr @memcmp_eq_17, i64 17, i32 2, i32 0, ptr @n.memcmp_eq_17, i1 false },
  %case { ptr @memcmp_eq_24, i64 24, i32 2, i32 0, ptr @n.memcmp_eq_24, i1 false },
  %case { ptr @memcmp_eq_32, i64 32, i32 2, i32 0, ptr @n.memcmp_eq_32, i1 false },
  %case { ptr @memcmp_eq_33, i64 33, i32 2, i32 0, ptr @n.memcmp_eq_33, i1 false },
  %case { ptr @bcmp_raw_1, i64 1, i32 0, i32 0, ptr @n.bcmp_raw_1, i1 false },
  %case { ptr @bcmp_raw_5, i64 5, i32 0, i32 0, ptr @n.bcmp_raw_5, i1 false },
  %case { ptr @bcmp_raw_16, i64 16, i32 0, i32 0, ptr @n.bcmp_raw_16, i1 false },
  %case { ptr @bcmp_raw_24, i64 24, i32 0, i32 0, ptr @n.bcmp_raw_24, i1 false },
  %case { ptr @memcmp_sse2_1, i64 1, i32 1, i32 0, ptr @n.memcmp_sse2_1, i1 false },
  %case { ptr @memcmp_sse2_2, i64 2, i32 1, i32 0, ptr @n.memcmp_sse2_2, i1 false },
  %case { ptr @memcmp_sse2_3, i64 3, i32 1, i32 0, ptr @n.memcmp_sse2_3, i1 false },
  %case { ptr @memcmp_sse2_4, i64 4, i32 1, i32 0, ptr @n.memcmp_sse2_4, i1 false },
  %case { ptr @memcmp_sse2_5, i64 5, i32 1, i32 0, ptr @n.memcmp_sse2_5, i1 false },
  %case { ptr @memcmp_sse2_6, i64 6, i32 1, i32 0, ptr @n.memcmp_sse2_6, i1 false },
  %case { ptr @memcmp_sse2_7, i64 7, i32 1, i32 0, ptr @n.memcmp_sse2_7, i1 false },
  %case { ptr @memcmp_sse2_8, i64 8, i32 1, i32 0, ptr @n.memcmp_sse2_8, i1 false },
  %case { ptr @memcmp_sse2_9, i64 9, i32 1, i32 0, ptr @n.memcmp_sse2_9, i1 false },
  %case { ptr @memcmp_sse2_10, i64 10, i32 1, i32 0, ptr @n.memcmp_sse2_10, i1 false },
  %case { ptr @memcmp_sse2_11, i64 11, i32 1, i32 0, ptr @n.memcmp_sse2_11, i1 false },
  %case { ptr @memcmp_sse2_12, i64 12, i32 1, i32 0, ptr @n.memcmp_sse2_12, i1 false },
  %case { ptr @memcmp_sse2_13, i64 13, i32 1, i32 0, ptr @n.memcmp_sse2_13, i1 false },
  %case { ptr @memcmp_sse2_14, i64 14, i32 1, i32 0, ptr @n.memcmp_sse2_14, i1 false },
  %case { ptr @memcmp_sse2_15, i64 15, i32 1, i32 0, ptr @n.memcmp_sse2_15, i1 false },
  %case { ptr @memcmp_sse2_16, i64 16, i32 1, i32 0, ptr @n.memcmp_sse2_16, i1 false },
  %case { ptr @memcmp_sse2_17, i64 17, i32 1, i32 0, ptr @n.memcmp_sse2_17, i1 false },
  %case { ptr @memcmp_v3_1, i64 1, i32 1, i32 2, ptr @n.memcmp_v3_1, i1 false },
  %case { ptr @memcmp_v3_2, i64 2, i32 1, i32 2, ptr @n.memcmp_v3_2, i1 false },
  %case { ptr @memcmp_v3_3, i64 3, i32 1, i32 2, ptr @n.memcmp_v3_3, i1 false },
  %case { ptr @memcmp_v3_4, i64 4, i32 1, i32 2, ptr @n.memcmp_v3_4, i1 false },
  %case { ptr @memcmp_v3_5, i64 5, i32 1, i32 2, ptr @n.memcmp_v3_5, i1 false },
  %case { ptr @memcmp_v3_6, i64 6, i32 1, i32 2, ptr @n.memcmp_v3_6, i1 false },
  %case { ptr @memcmp_v3_7, i64 7, i32 1, i32 2, ptr @n.memcmp_v3_7, i1 false },
  %case { ptr @memcmp_v3_8, i64 8, i32 1, i32 2, ptr @n.memcmp_v3_8, i1 false },
  %case { ptr @memcmp_v3_9, i64 9, i32 1, i32 2, ptr @n.memcmp_v3_9, i1 false },
  %case { ptr @memcmp_v3_10, i64 10, i32 1, i32 2, ptr @n.memcmp_v3_10, i1 false },
  %case { ptr @memcmp_v3_11, i64 11, i32 1, i32 2, ptr @n.memcmp_v3_11, i1 false },
  %case { ptr @memcmp_v3_12, i64 12, i32 1, i32 2, ptr @n.memcmp_v3_12, i1 false },
  %case { ptr @memcmp_v3_13, i64 13, i32 1, i32 2, ptr @n.memcmp_v3_13, i1 false },
  %case { ptr @memcmp_v3_14, i64 14, i32 1, i32 2, ptr @n.memcmp_v3_14, i1 false },
  %case { ptr @memcmp_v3_15, i64 15, i32 1, i32 2, ptr @n.memcmp_v3_15, i1 false },
  %case { ptr @memcmp_v3_16, i64 16, i32 1, i32 2, ptr @n.memcmp_v3_16, i1 false },
  %case { ptr @memcmp_v3_17, i64 17, i32 1, i32 2, ptr @n.memcmp_v3_17, i1 false },
  %case { ptr @memcmp_lt_1, i64 1, i32 3, i32 0, ptr @n.memcmp_lt_1, i1 false },
  %case { ptr @memcmp_lt_2, i64 2, i32 3, i32 0, ptr @n.memcmp_lt_2, i1 false },
  %case { ptr @memcmp_lt_3, i64 3, i32 3, i32 0, ptr @n.memcmp_lt_3, i1 false },
  %case { ptr @memcmp_lt_4, i64 4, i32 3, i32 0, ptr @n.memcmp_lt_4, i1 false },
  %case { ptr @memcmp_lt_8, i64 8, i32 3, i32 0, ptr @n.memcmp_lt_8, i1 false },
  %case { ptr @memcmp_lt_12, i64 12, i32 3, i32 0, ptr @n.memcmp_lt_12, i1 false },
  %case { ptr @memcmp_lt_16, i64 16, i32 3, i32 0, ptr @n.memcmp_lt_16, i1 false },
  %case { ptr @memcmp_gt_1, i64 1, i32 4, i32 0, ptr @n.memcmp_gt_1, i1 false },
  %case { ptr @memcmp_gt_2, i64 2, i32 4, i32 0, ptr @n.memcmp_gt_2, i1 false },
  %case { ptr @memcmp_gt_3, i64 3, i32 4, i32 0, ptr @n.memcmp_gt_3, i1 false },
  %case { ptr @memcmp_gt_4, i64 4, i32 4, i32 0, ptr @n.memcmp_gt_4, i1 false },
  %case { ptr @memcmp_gt_8, i64 8, i32 4, i32 0, ptr @n.memcmp_gt_8, i1 false },
  %case { ptr @memcmp_gt_12, i64 12, i32 4, i32 0, ptr @n.memcmp_gt_12, i1 false },
  %case { ptr @memcmp_gt_16, i64 16, i32 4, i32 0, ptr @n.memcmp_gt_16, i1 false },
  %case { ptr @memcmp_le_1, i64 1, i32 5, i32 0, ptr @n.memcmp_le_1, i1 false },
  %case { ptr @memcmp_le_2, i64 2, i32 5, i32 0, ptr @n.memcmp_le_2, i1 false },
  %case { ptr @memcmp_le_3, i64 3, i32 5, i32 0, ptr @n.memcmp_le_3, i1 false },
  %case { ptr @memcmp_le_4, i64 4, i32 5, i32 0, ptr @n.memcmp_le_4, i1 false },
  %case { ptr @memcmp_le_8, i64 8, i32 5, i32 0, ptr @n.memcmp_le_8, i1 false },
  %case { ptr @memcmp_le_12, i64 12, i32 5, i32 0, ptr @n.memcmp_le_12, i1 false },
  %case { ptr @memcmp_le_16, i64 16, i32 5, i32 0, ptr @n.memcmp_le_16, i1 false },
  %case { ptr @memcmp_ge_1, i64 1, i32 6, i32 0, ptr @n.memcmp_ge_1, i1 false },
  %case { ptr @memcmp_ge_2, i64 2, i32 6, i32 0, ptr @n.memcmp_ge_2, i1 false },
  %case { ptr @memcmp_ge_3, i64 3, i32 6, i32 0, ptr @n.memcmp_ge_3, i1 false },
  %case { ptr @memcmp_ge_4, i64 4, i32 6, i32 0, ptr @n.memcmp_ge_4, i1 false },
  %case { ptr @memcmp_ge_8, i64 8, i32 6, i32 0, ptr @n.memcmp_ge_8, i1 false },
  %case { ptr @memcmp_ge_12, i64 12, i32 6, i32 0, ptr @n.memcmp_ge_12, i1 false },
  %case { ptr @memcmp_ge_16, i64 16, i32 6, i32 0, ptr @n.memcmp_ge_16, i1 false },
  %case { ptr @memcmp_sign_1, i64 1, i32 7, i32 0, ptr @n.memcmp_sign_1, i1 false },
  %case { ptr @memcmp_sign_2, i64 2, i32 7, i32 0, ptr @n.memcmp_sign_2, i1 false },
  %case { ptr @memcmp_sign_3, i64 3, i32 7, i32 0, ptr @n.memcmp_sign_3, i1 false },
  %case { ptr @memcmp_sign_4, i64 4, i32 7, i32 0, ptr @n.memcmp_sign_4, i1 false },
  %case { ptr @memcmp_sign_8, i64 8, i32 7, i32 0, ptr @n.memcmp_sign_8, i1 false },
  %case { ptr @memcmp_sign_12, i64 12, i32 7, i32 0, ptr @n.memcmp_sign_12, i1 false },
  %case { ptr @memcmp_sign_16, i64 16, i32 7, i32 0, ptr @n.memcmp_sign_16, i1 false },
  %case { ptr @bcmp_k_3, i64 3, i32 0, i32 0, ptr @n.bcmp_k_3, i1 true },
  %case { ptr @memcmp_k_3, i64 3, i32 1, i32 0, ptr @n.memcmp_k_3, i1 true },
  %case { ptr @bcmp_k_5, i64 5, i32 0, i32 0, ptr @n.bcmp_k_5, i1 true },
  %case { ptr @memcmp_k_5, i64 5, i32 1, i32 0, ptr @n.memcmp_k_5, i1 true },
  %case { ptr @bcmp_k_8, i64 8, i32 0, i32 0, ptr @n.bcmp_k_8, i1 true },
  %case { ptr @memcmp_k_8, i64 8, i32 1, i32 0, ptr @n.memcmp_k_8, i1 true },
  %case { ptr @bcmp_k_12, i64 12, i32 0, i32 0, ptr @n.bcmp_k_12, i1 true },
  %case { ptr @memcmp_k_12, i64 12, i32 1, i32 0, ptr @n.memcmp_k_12, i1 true },
  %case { ptr @bcmp_k_16, i64 16, i32 0, i32 0, ptr @n.bcmp_k_16, i1 true },
  %case { ptr @memcmp_k_16, i64 16, i32 1, i32 0, ptr @n.memcmp_k_16, i1 true },
  %case { ptr @bcmp_k_24, i64 24, i32 0, i32 2, ptr @n.bcmp_k_24, i1 true },
  %case { ptr @bcmp_k_32, i64 32, i32 0, i32 2, ptr @n.bcmp_k_32, i1 true },
  %case { ptr @bcmp_k_33, i64 33, i32 0, i32 2, ptr @n.bcmp_k_33, i1 true }
]

define internal void @check(i32 %actual, i32 %expected, ptr %name) {
entry:
  %ok = icmp eq i32 %actual, %expected
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define internal i32 @sign(i32 %x) {
  %p = icmp sgt i32 %x, 0
  %n = icmp slt i32 %x, 0
  %pp = zext i1 %p to i32
  %nn = zext i1 %n to i32
  %s = sub i32 %pp, %nn
  ret i32 %s
}

; One comparison: the function's answer against the one from the C
; library's memcmp of the same ranges.
define internal void @trial(ptr %case, ptr %a, ptr %b) {
entry:
  %fp = getelementptr %case, ptr %case, i64 0, i32 0
  %f = load ptr, ptr %fp
  %np = getelementptr %case, ptr %case, i64 0, i32 1
  %n = load i64, ptr %np
  %kp = getelementptr %case, ptr %case, i64 0, i32 2
  %kind = load i32, ptr %kp
  %namep = getelementptr %case, ptr %case, i64 0, i32 4
  %name = load ptr, ptr %namep
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 %n)
  %x = call i32 %f(ptr %a, ptr %b)
  %rs = call i32 @sign(i32 %r)
  %xs = call i32 @sign(i32 %x)
  %differs = icmp ne i32 %r, 0
  %equal = icmp eq i32 %r, 0
  %lt = icmp slt i32 %r, 0
  %gt = icmp sgt i32 %r, 0
  %le = icmp sle i32 %r, 0
  %ge = icmp sge i32 %r, 0
  %e0 = zext i1 %differs to i32
  %e2 = zext i1 %equal to i32
  %e3 = zext i1 %lt to i32
  %e4 = zext i1 %gt to i32
  %e5 = zext i1 %le to i32
  %e6 = zext i1 %ge to i32
  %xnz = icmp ne i32 %x, 0
  %a0 = zext i1 %xnz to i32
  switch i32 %kind, label %direct [
    i32 0, label %k0
    i32 1, label %k1
  ]
k0:
  call void @check(i32 %a0, i32 %e0, ptr %name)
  ret void
k1:
  call void @check(i32 %xs, i32 %rs, ptr %name)
  ret void
direct:
  %i2 = icmp eq i32 %kind, 2
  %i3 = icmp eq i32 %kind, 3
  %i4 = icmp eq i32 %kind, 4
  %i5 = icmp eq i32 %kind, 5
  %i6 = icmp eq i32 %kind, 6
  %s7 = select i1 %i6, i32 %e6, i32 %e3
  %s6 = select i1 %i5, i32 %e5, i32 %s7
  %s5 = select i1 %i4, i32 %e4, i32 %s6
  %s4 = select i1 %i3, i32 %e3, i32 %s5
  %expected = select i1 %i2, i32 %e2, i32 %s4
  call void @check(i32 %x, i32 %expected, ptr %name)
  ret void
}

define internal void @flip(ptr %p, i64 %i, i8 %bits) {
  %q = getelementptr i8, ptr %p, i64 %i
  %v = load i8, ptr %q
  %w = xor i8 %v, %bits
  store i8 %w, ptr %q
  ret void
}

define internal void @add(ptr %p, i64 %i, i8 %delta) {
  %q = getelementptr i8, ptr %p, i64 %i
  %v = load i8, ptr %q
  %w = add i8 %v, %delta
  store i8 %w, ptr %q
  ret void
}

; Every trial of one case with the ranges at `a` and `b` (or @k).
define internal void @run(ptr %case, i64 %offset.a, i64 %offset.b) {
entry:
  %np = getelementptr %case, ptr %case, i64 0, i32 1
  %n = load i64, ptr %np
  %cp = getelementptr %case, ptr %case, i64 0, i32 5
  %constant = load i1, ptr %cp
  %a.base = getelementptr i8, ptr @space.a, i64 16
  %a = getelementptr i8, ptr %a.base, i64 %offset.a
  %b.base = getelementptr i8, ptr @space.b, i64 16
  %b.space = getelementptr i8, ptr %b.base, i64 %offset.b
  %b = select i1 %constant, ptr @k, ptr %b.space
  br label %fill
fill:
  %j = phi i64 [ -16, %entry ], [ %j.next, %fill ]
  %jk = add i64 %j, 16
  %kq = getelementptr i8, ptr @k, i64 %jk
  %kv = load i8, ptr %kq
  %ja = getelementptr i8, ptr %a, i64 %j
  %jb = getelementptr i8, ptr %b.space, i64 %j
  %inside = icmp sge i64 %j, 0
  %kin = getelementptr i8, ptr @k, i64 %j
  %kc = select i1 %inside, ptr %kin, ptr %kq
  %kc.v = load i8, ptr %kc
  %av = select i1 %constant, i8 %kc.v, i8 %kv
  store i8 %av, ptr %ja
  store i8 %kv, ptr %jb
  %j.next = add i64 %j, 1
  %j.done = icmp eq i64 %j.next, 80
  br i1 %j.done, label %equal, label %fill
equal:
  call void @trial(ptr %case, ptr %a, ptr %b)
  br label %byte
byte:
  %i = phi i64 [ 0, %equal ], [ %i.next, %byte.next ]
  call void @flip(ptr %a, i64 %i, i8 1)
  call void @trial(ptr %case, ptr %a, ptr %b)
  call void @flip(ptr %a, i64 %i, i8 1)
  call void @flip(ptr %a, i64 %i, i8 -128)
  call void @trial(ptr %case, ptr %a, ptr %b)
  %last = sub i64 %n, 1
  call void @flip(ptr %a, i64 %last, i8 64)
  call void @trial(ptr %case, ptr %a, ptr %b)
  call void @flip(ptr %a, i64 %last, i8 64)
  call void @flip(ptr %a, i64 %i, i8 -128)
  call void @add(ptr %a, i64 %i, i8 1)
  call void @add(ptr %a, i64 %last, i8 -1)
  call void @trial(ptr %case, ptr %a, ptr %b)
  call void @add(ptr %a, i64 %i, i8 -2)
  call void @add(ptr %a, i64 %last, i8 2)
  call void @trial(ptr %case, ptr %a, ptr %b)
  call void @add(ptr %a, i64 %i, i8 1)
  call void @add(ptr %a, i64 %last, i8 -1)
  br label %byte.next
byte.next:
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, %n
  br i1 %i.done, label %outside, label %byte
outside:
  call void @flip(ptr %a, i64 %n, i8 -1)
  call void @flip(ptr %a, i64 -1, i8 -1)
  call void @flip(ptr %b.space, i64 %n, i8 -1)
  call void @flip(ptr %b.space, i64 -1, i8 -1)
  call void @trial(ptr %case, ptr %a, ptr %b)
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %has = icmp sgt i32 %argc, 1
  br i1 %has, label %argument, label %start
argument:
  %ap = getelementptr ptr, ptr %argv, i64 1
  %arg = load ptr, ptr %ap
  %c1 = call i32 @strcmp(ptr %arg, ptr @s.sse41)
  %is1 = icmp eq i32 %c1, 0
  %c2 = call i32 @strcmp(ptr %arg, ptr @s.v3)
  %is2 = icmp eq i32 %c2, 0
  %l1 = select i1 %is1, i32 1, i32 0
  %l2 = select i1 %is2, i32 2, i32 %l1
  br label %start
start:
  %level = phi i32 [ 0, %entry ], [ %l2, %argument ]
  br label %loop
loop:
  %c = phi i64 [ 0, %start ], [ %c.next, %loop.next ]
  %case = getelementptr %case, ptr @cases, i64 %c
  %needp = getelementptr %case, ptr %case, i64 0, i32 3
  %need = load i32, ptr %needp
  %runs = icmp sle i32 %need, %level
  br i1 %runs, label %offsets, label %loop.next
offsets:
  %o = phi i64 [ 0, %loop ], [ %o.next, %offsets ]
  %oap = getelementptr i64, ptr @offsets.a, i64 %o
  %oa = load i64, ptr %oap
  %obp = getelementptr i64, ptr @offsets.b, i64 %o
  %ob = load i64, ptr %obp
  call void @run(ptr %case, i64 %oa, i64 %ob)
  %o.next = add i64 %o, 1
  %o.done = icmp eq i64 %o.next, 4
  br i1 %o.done, label %loop.next, label %offsets
loop.next:
  %c.next = add i64 %c, 1
  %c.done = icmp eq i64 %c.next, 216
  br i1 %c.done, label %end, label %loop
end:
  %f = load i32, ptr @failures
  ret i32 %f
}
