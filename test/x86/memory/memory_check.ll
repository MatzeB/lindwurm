; Runs the functions of memory_sizes.ll and the C library's memcpy,
; memmove and memset, called with sizes they cannot know, on two copies of
; a 4096-byte buffer, and compares the whole buffers: copies between
; ranges at different alignments, moves between ranges that overlap by
; any amount from either side, fills with 0, 0x5a, 0x80 and 0xff. The
; x86-64-v3 functions run when the first argument is "v3".
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%case = type { ptr, i64, i32, i32, ptr }

@mine = internal global [4096 x i8] zeroinitializer, align 64
@theirs = internal global [4096 x i8] zeroinitializer, align 64
@failures = internal global i32 0
@s.v3 = private constant [3 x i8] c"v3\00"
@shifts = private constant [9 x i64] [i64 0, i64 1, i64 -1, i64 7, i64 -9, i64 33, i64 -31, i64 1000000, i64 -1000000]
@fills = private constant [4 x i8] [i8 0, i8 90, i8 -128, i8 -1]
@n.memcpy_v2_1 = private constant [12 x i8] c"memcpy_v2_1\00"
@n.memmove_v2_1 = private constant [13 x i8] c"memmove_v2_1\00"
@n.memcpy_v2_2 = private constant [12 x i8] c"memcpy_v2_2\00"
@n.memmove_v2_2 = private constant [13 x i8] c"memmove_v2_2\00"
@n.memcpy_v2_3 = private constant [12 x i8] c"memcpy_v2_3\00"
@n.memmove_v2_3 = private constant [13 x i8] c"memmove_v2_3\00"
@n.memcpy_v2_4 = private constant [12 x i8] c"memcpy_v2_4\00"
@n.memmove_v2_4 = private constant [13 x i8] c"memmove_v2_4\00"
@n.memcpy_v2_5 = private constant [12 x i8] c"memcpy_v2_5\00"
@n.memmove_v2_5 = private constant [13 x i8] c"memmove_v2_5\00"
@n.memcpy_v2_6 = private constant [12 x i8] c"memcpy_v2_6\00"
@n.memmove_v2_6 = private constant [13 x i8] c"memmove_v2_6\00"
@n.memcpy_v2_7 = private constant [12 x i8] c"memcpy_v2_7\00"
@n.memmove_v2_7 = private constant [13 x i8] c"memmove_v2_7\00"
@n.memcpy_v2_8 = private constant [12 x i8] c"memcpy_v2_8\00"
@n.memmove_v2_8 = private constant [13 x i8] c"memmove_v2_8\00"
@n.memcpy_v2_9 = private constant [12 x i8] c"memcpy_v2_9\00"
@n.memmove_v2_9 = private constant [13 x i8] c"memmove_v2_9\00"
@n.memcpy_v2_10 = private constant [13 x i8] c"memcpy_v2_10\00"
@n.memmove_v2_10 = private constant [14 x i8] c"memmove_v2_10\00"
@n.memcpy_v2_11 = private constant [13 x i8] c"memcpy_v2_11\00"
@n.memmove_v2_11 = private constant [14 x i8] c"memmove_v2_11\00"
@n.memcpy_v2_12 = private constant [13 x i8] c"memcpy_v2_12\00"
@n.memmove_v2_12 = private constant [14 x i8] c"memmove_v2_12\00"
@n.memcpy_v2_13 = private constant [13 x i8] c"memcpy_v2_13\00"
@n.memmove_v2_13 = private constant [14 x i8] c"memmove_v2_13\00"
@n.memcpy_v2_14 = private constant [13 x i8] c"memcpy_v2_14\00"
@n.memmove_v2_14 = private constant [14 x i8] c"memmove_v2_14\00"
@n.memcpy_v2_15 = private constant [13 x i8] c"memcpy_v2_15\00"
@n.memmove_v2_15 = private constant [14 x i8] c"memmove_v2_15\00"
@n.memcpy_v2_16 = private constant [13 x i8] c"memcpy_v2_16\00"
@n.memmove_v2_16 = private constant [14 x i8] c"memmove_v2_16\00"
@n.memcpy_v2_17 = private constant [13 x i8] c"memcpy_v2_17\00"
@n.memmove_v2_17 = private constant [14 x i8] c"memmove_v2_17\00"
@n.memcpy_v2_18 = private constant [13 x i8] c"memcpy_v2_18\00"
@n.memmove_v2_18 = private constant [14 x i8] c"memmove_v2_18\00"
@n.memcpy_v2_19 = private constant [13 x i8] c"memcpy_v2_19\00"
@n.memmove_v2_19 = private constant [14 x i8] c"memmove_v2_19\00"
@n.memcpy_v2_20 = private constant [13 x i8] c"memcpy_v2_20\00"
@n.memmove_v2_20 = private constant [14 x i8] c"memmove_v2_20\00"
@n.memcpy_v2_21 = private constant [13 x i8] c"memcpy_v2_21\00"
@n.memmove_v2_21 = private constant [14 x i8] c"memmove_v2_21\00"
@n.memcpy_v2_22 = private constant [13 x i8] c"memcpy_v2_22\00"
@n.memmove_v2_22 = private constant [14 x i8] c"memmove_v2_22\00"
@n.memcpy_v2_23 = private constant [13 x i8] c"memcpy_v2_23\00"
@n.memmove_v2_23 = private constant [14 x i8] c"memmove_v2_23\00"
@n.memcpy_v2_24 = private constant [13 x i8] c"memcpy_v2_24\00"
@n.memmove_v2_24 = private constant [14 x i8] c"memmove_v2_24\00"
@n.memcpy_v2_25 = private constant [13 x i8] c"memcpy_v2_25\00"
@n.memmove_v2_25 = private constant [14 x i8] c"memmove_v2_25\00"
@n.memcpy_v2_26 = private constant [13 x i8] c"memcpy_v2_26\00"
@n.memmove_v2_26 = private constant [14 x i8] c"memmove_v2_26\00"
@n.memcpy_v2_27 = private constant [13 x i8] c"memcpy_v2_27\00"
@n.memmove_v2_27 = private constant [14 x i8] c"memmove_v2_27\00"
@n.memcpy_v2_28 = private constant [13 x i8] c"memcpy_v2_28\00"
@n.memmove_v2_28 = private constant [14 x i8] c"memmove_v2_28\00"
@n.memcpy_v2_29 = private constant [13 x i8] c"memcpy_v2_29\00"
@n.memmove_v2_29 = private constant [14 x i8] c"memmove_v2_29\00"
@n.memcpy_v2_30 = private constant [13 x i8] c"memcpy_v2_30\00"
@n.memmove_v2_30 = private constant [14 x i8] c"memmove_v2_30\00"
@n.memcpy_v2_31 = private constant [13 x i8] c"memcpy_v2_31\00"
@n.memmove_v2_31 = private constant [14 x i8] c"memmove_v2_31\00"
@n.memcpy_v2_32 = private constant [13 x i8] c"memcpy_v2_32\00"
@n.memmove_v2_32 = private constant [14 x i8] c"memmove_v2_32\00"
@n.memcpy_v2_33 = private constant [13 x i8] c"memcpy_v2_33\00"
@n.memmove_v2_33 = private constant [14 x i8] c"memmove_v2_33\00"
@n.memcpy_v2_34 = private constant [13 x i8] c"memcpy_v2_34\00"
@n.memmove_v2_34 = private constant [14 x i8] c"memmove_v2_34\00"
@n.memcpy_v2_47 = private constant [13 x i8] c"memcpy_v2_47\00"
@n.memmove_v2_47 = private constant [14 x i8] c"memmove_v2_47\00"
@n.memcpy_v2_48 = private constant [13 x i8] c"memcpy_v2_48\00"
@n.memmove_v2_48 = private constant [14 x i8] c"memmove_v2_48\00"
@n.memcpy_v2_49 = private constant [13 x i8] c"memcpy_v2_49\00"
@n.memmove_v2_49 = private constant [14 x i8] c"memmove_v2_49\00"
@n.memcpy_v2_63 = private constant [13 x i8] c"memcpy_v2_63\00"
@n.memmove_v2_63 = private constant [14 x i8] c"memmove_v2_63\00"
@n.memcpy_v2_64 = private constant [13 x i8] c"memcpy_v2_64\00"
@n.memmove_v2_64 = private constant [14 x i8] c"memmove_v2_64\00"
@n.memcpy_v2_65 = private constant [13 x i8] c"memcpy_v2_65\00"
@n.memmove_v2_65 = private constant [14 x i8] c"memmove_v2_65\00"
@n.memcpy_v2_80 = private constant [13 x i8] c"memcpy_v2_80\00"
@n.memmove_v2_80 = private constant [14 x i8] c"memmove_v2_80\00"
@n.memcpy_v2_96 = private constant [13 x i8] c"memcpy_v2_96\00"
@n.memmove_v2_96 = private constant [14 x i8] c"memmove_v2_96\00"
@n.memcpy_v2_100 = private constant [14 x i8] c"memcpy_v2_100\00"
@n.memmove_v2_100 = private constant [15 x i8] c"memmove_v2_100\00"
@n.memcpy_v2_128 = private constant [14 x i8] c"memcpy_v2_128\00"
@n.memmove_v2_128 = private constant [15 x i8] c"memmove_v2_128\00"
@n.memcpy_v2_129 = private constant [14 x i8] c"memcpy_v2_129\00"
@n.memmove_v2_129 = private constant [15 x i8] c"memmove_v2_129\00"
@n.memcpy_v2_136 = private constant [14 x i8] c"memcpy_v2_136\00"
@n.memmove_v2_136 = private constant [15 x i8] c"memmove_v2_136\00"
@n.memcpy_v2_200 = private constant [14 x i8] c"memcpy_v2_200\00"
@n.memmove_v2_200 = private constant [15 x i8] c"memmove_v2_200\00"
@n.memcpy_v2_224 = private constant [14 x i8] c"memcpy_v2_224\00"
@n.memmove_v2_224 = private constant [15 x i8] c"memmove_v2_224\00"
@n.memcpy_v2_256 = private constant [14 x i8] c"memcpy_v2_256\00"
@n.memmove_v2_256 = private constant [15 x i8] c"memmove_v2_256\00"
@n.memset_v2_1 = private constant [12 x i8] c"memset_v2_1\00"
@n.memset_v2_2 = private constant [12 x i8] c"memset_v2_2\00"
@n.memset_v2_3 = private constant [12 x i8] c"memset_v2_3\00"
@n.memset_v2_4 = private constant [12 x i8] c"memset_v2_4\00"
@n.memset_v2_5 = private constant [12 x i8] c"memset_v2_5\00"
@n.memset_v2_6 = private constant [12 x i8] c"memset_v2_6\00"
@n.memset_v2_7 = private constant [12 x i8] c"memset_v2_7\00"
@n.memset_v2_8 = private constant [12 x i8] c"memset_v2_8\00"
@n.memset_v2_9 = private constant [12 x i8] c"memset_v2_9\00"
@n.memset_v2_10 = private constant [13 x i8] c"memset_v2_10\00"
@n.memset_v2_11 = private constant [13 x i8] c"memset_v2_11\00"
@n.memset_v2_12 = private constant [13 x i8] c"memset_v2_12\00"
@n.memset_v2_13 = private constant [13 x i8] c"memset_v2_13\00"
@n.memset_v2_14 = private constant [13 x i8] c"memset_v2_14\00"
@n.memset_v2_15 = private constant [13 x i8] c"memset_v2_15\00"
@n.memset_v2_16 = private constant [13 x i8] c"memset_v2_16\00"
@n.memset_v2_17 = private constant [13 x i8] c"memset_v2_17\00"
@n.memset_v2_18 = private constant [13 x i8] c"memset_v2_18\00"
@n.memset_v2_19 = private constant [13 x i8] c"memset_v2_19\00"
@n.memset_v2_20 = private constant [13 x i8] c"memset_v2_20\00"
@n.memset_v2_21 = private constant [13 x i8] c"memset_v2_21\00"
@n.memset_v2_22 = private constant [13 x i8] c"memset_v2_22\00"
@n.memset_v2_23 = private constant [13 x i8] c"memset_v2_23\00"
@n.memset_v2_24 = private constant [13 x i8] c"memset_v2_24\00"
@n.memset_v2_25 = private constant [13 x i8] c"memset_v2_25\00"
@n.memset_v2_26 = private constant [13 x i8] c"memset_v2_26\00"
@n.memset_v2_27 = private constant [13 x i8] c"memset_v2_27\00"
@n.memset_v2_28 = private constant [13 x i8] c"memset_v2_28\00"
@n.memset_v2_29 = private constant [13 x i8] c"memset_v2_29\00"
@n.memset_v2_30 = private constant [13 x i8] c"memset_v2_30\00"
@n.memset_v2_31 = private constant [13 x i8] c"memset_v2_31\00"
@n.memset_v2_32 = private constant [13 x i8] c"memset_v2_32\00"
@n.memset_v2_33 = private constant [13 x i8] c"memset_v2_33\00"
@n.memset_v2_34 = private constant [13 x i8] c"memset_v2_34\00"
@n.memset_v2_47 = private constant [13 x i8] c"memset_v2_47\00"
@n.memset_v2_48 = private constant [13 x i8] c"memset_v2_48\00"
@n.memset_v2_49 = private constant [13 x i8] c"memset_v2_49\00"
@n.memset_v2_63 = private constant [13 x i8] c"memset_v2_63\00"
@n.memset_v2_64 = private constant [13 x i8] c"memset_v2_64\00"
@n.memset_v2_65 = private constant [13 x i8] c"memset_v2_65\00"
@n.memset_v2_80 = private constant [13 x i8] c"memset_v2_80\00"
@n.memset_v2_96 = private constant [13 x i8] c"memset_v2_96\00"
@n.memset_v2_100 = private constant [14 x i8] c"memset_v2_100\00"
@n.memset_v2_128 = private constant [14 x i8] c"memset_v2_128\00"
@n.memset_v2_129 = private constant [14 x i8] c"memset_v2_129\00"
@n.memset_v2_136 = private constant [14 x i8] c"memset_v2_136\00"
@n.memset_v2_200 = private constant [14 x i8] c"memset_v2_200\00"
@n.memset_v2_224 = private constant [14 x i8] c"memset_v2_224\00"
@n.memset_v2_256 = private constant [14 x i8] c"memset_v2_256\00"
@n.memset_v2_300 = private constant [14 x i8] c"memset_v2_300\00"
@n.memset_v2_400 = private constant [14 x i8] c"memset_v2_400\00"
@n.memset_v2_511 = private constant [14 x i8] c"memset_v2_511\00"
@n.memset_v2_512 = private constant [14 x i8] c"memset_v2_512\00"
@n.memset_a5_v2_7 = private constant [15 x i8] c"memset_a5_v2_7\00"
@n.memset_zero_v2_7 = private constant [17 x i8] c"memset_zero_v2_7\00"
@n.memset_a5_v2_31 = private constant [16 x i8] c"memset_a5_v2_31\00"
@n.memset_zero_v2_31 = private constant [18 x i8] c"memset_zero_v2_31\00"
@n.memset_a5_v2_80 = private constant [16 x i8] c"memset_a5_v2_80\00"
@n.memset_zero_v2_80 = private constant [18 x i8] c"memset_zero_v2_80\00"
@n.memset_a5_v2_136 = private constant [17 x i8] c"memset_a5_v2_136\00"
@n.memset_zero_v2_136 = private constant [19 x i8] c"memset_zero_v2_136\00"
@n.memset_a5_v2_400 = private constant [17 x i8] c"memset_a5_v2_400\00"
@n.memset_zero_v2_400 = private constant [19 x i8] c"memset_zero_v2_400\00"
@n.memcpy_v3_1 = private constant [12 x i8] c"memcpy_v3_1\00"
@n.memmove_v3_1 = private constant [13 x i8] c"memmove_v3_1\00"
@n.memcpy_v3_2 = private constant [12 x i8] c"memcpy_v3_2\00"
@n.memmove_v3_2 = private constant [13 x i8] c"memmove_v3_2\00"
@n.memcpy_v3_3 = private constant [12 x i8] c"memcpy_v3_3\00"
@n.memmove_v3_3 = private constant [13 x i8] c"memmove_v3_3\00"
@n.memcpy_v3_4 = private constant [12 x i8] c"memcpy_v3_4\00"
@n.memmove_v3_4 = private constant [13 x i8] c"memmove_v3_4\00"
@n.memcpy_v3_5 = private constant [12 x i8] c"memcpy_v3_5\00"
@n.memmove_v3_5 = private constant [13 x i8] c"memmove_v3_5\00"
@n.memcpy_v3_6 = private constant [12 x i8] c"memcpy_v3_6\00"
@n.memmove_v3_6 = private constant [13 x i8] c"memmove_v3_6\00"
@n.memcpy_v3_7 = private constant [12 x i8] c"memcpy_v3_7\00"
@n.memmove_v3_7 = private constant [13 x i8] c"memmove_v3_7\00"
@n.memcpy_v3_8 = private constant [12 x i8] c"memcpy_v3_8\00"
@n.memmove_v3_8 = private constant [13 x i8] c"memmove_v3_8\00"
@n.memcpy_v3_9 = private constant [12 x i8] c"memcpy_v3_9\00"
@n.memmove_v3_9 = private constant [13 x i8] c"memmove_v3_9\00"
@n.memcpy_v3_10 = private constant [13 x i8] c"memcpy_v3_10\00"
@n.memmove_v3_10 = private constant [14 x i8] c"memmove_v3_10\00"
@n.memcpy_v3_11 = private constant [13 x i8] c"memcpy_v3_11\00"
@n.memmove_v3_11 = private constant [14 x i8] c"memmove_v3_11\00"
@n.memcpy_v3_12 = private constant [13 x i8] c"memcpy_v3_12\00"
@n.memmove_v3_12 = private constant [14 x i8] c"memmove_v3_12\00"
@n.memcpy_v3_13 = private constant [13 x i8] c"memcpy_v3_13\00"
@n.memmove_v3_13 = private constant [14 x i8] c"memmove_v3_13\00"
@n.memcpy_v3_14 = private constant [13 x i8] c"memcpy_v3_14\00"
@n.memmove_v3_14 = private constant [14 x i8] c"memmove_v3_14\00"
@n.memcpy_v3_15 = private constant [13 x i8] c"memcpy_v3_15\00"
@n.memmove_v3_15 = private constant [14 x i8] c"memmove_v3_15\00"
@n.memcpy_v3_16 = private constant [13 x i8] c"memcpy_v3_16\00"
@n.memmove_v3_16 = private constant [14 x i8] c"memmove_v3_16\00"
@n.memcpy_v3_17 = private constant [13 x i8] c"memcpy_v3_17\00"
@n.memmove_v3_17 = private constant [14 x i8] c"memmove_v3_17\00"
@n.memcpy_v3_18 = private constant [13 x i8] c"memcpy_v3_18\00"
@n.memmove_v3_18 = private constant [14 x i8] c"memmove_v3_18\00"
@n.memcpy_v3_19 = private constant [13 x i8] c"memcpy_v3_19\00"
@n.memmove_v3_19 = private constant [14 x i8] c"memmove_v3_19\00"
@n.memcpy_v3_20 = private constant [13 x i8] c"memcpy_v3_20\00"
@n.memmove_v3_20 = private constant [14 x i8] c"memmove_v3_20\00"
@n.memcpy_v3_21 = private constant [13 x i8] c"memcpy_v3_21\00"
@n.memmove_v3_21 = private constant [14 x i8] c"memmove_v3_21\00"
@n.memcpy_v3_22 = private constant [13 x i8] c"memcpy_v3_22\00"
@n.memmove_v3_22 = private constant [14 x i8] c"memmove_v3_22\00"
@n.memcpy_v3_23 = private constant [13 x i8] c"memcpy_v3_23\00"
@n.memmove_v3_23 = private constant [14 x i8] c"memmove_v3_23\00"
@n.memcpy_v3_24 = private constant [13 x i8] c"memcpy_v3_24\00"
@n.memmove_v3_24 = private constant [14 x i8] c"memmove_v3_24\00"
@n.memcpy_v3_25 = private constant [13 x i8] c"memcpy_v3_25\00"
@n.memmove_v3_25 = private constant [14 x i8] c"memmove_v3_25\00"
@n.memcpy_v3_26 = private constant [13 x i8] c"memcpy_v3_26\00"
@n.memmove_v3_26 = private constant [14 x i8] c"memmove_v3_26\00"
@n.memcpy_v3_27 = private constant [13 x i8] c"memcpy_v3_27\00"
@n.memmove_v3_27 = private constant [14 x i8] c"memmove_v3_27\00"
@n.memcpy_v3_28 = private constant [13 x i8] c"memcpy_v3_28\00"
@n.memmove_v3_28 = private constant [14 x i8] c"memmove_v3_28\00"
@n.memcpy_v3_29 = private constant [13 x i8] c"memcpy_v3_29\00"
@n.memmove_v3_29 = private constant [14 x i8] c"memmove_v3_29\00"
@n.memcpy_v3_30 = private constant [13 x i8] c"memcpy_v3_30\00"
@n.memmove_v3_30 = private constant [14 x i8] c"memmove_v3_30\00"
@n.memcpy_v3_31 = private constant [13 x i8] c"memcpy_v3_31\00"
@n.memmove_v3_31 = private constant [14 x i8] c"memmove_v3_31\00"
@n.memcpy_v3_32 = private constant [13 x i8] c"memcpy_v3_32\00"
@n.memmove_v3_32 = private constant [14 x i8] c"memmove_v3_32\00"
@n.memcpy_v3_33 = private constant [13 x i8] c"memcpy_v3_33\00"
@n.memmove_v3_33 = private constant [14 x i8] c"memmove_v3_33\00"
@n.memcpy_v3_34 = private constant [13 x i8] c"memcpy_v3_34\00"
@n.memmove_v3_34 = private constant [14 x i8] c"memmove_v3_34\00"
@n.memcpy_v3_47 = private constant [13 x i8] c"memcpy_v3_47\00"
@n.memmove_v3_47 = private constant [14 x i8] c"memmove_v3_47\00"
@n.memcpy_v3_48 = private constant [13 x i8] c"memcpy_v3_48\00"
@n.memmove_v3_48 = private constant [14 x i8] c"memmove_v3_48\00"
@n.memcpy_v3_49 = private constant [13 x i8] c"memcpy_v3_49\00"
@n.memmove_v3_49 = private constant [14 x i8] c"memmove_v3_49\00"
@n.memcpy_v3_63 = private constant [13 x i8] c"memcpy_v3_63\00"
@n.memmove_v3_63 = private constant [14 x i8] c"memmove_v3_63\00"
@n.memcpy_v3_64 = private constant [13 x i8] c"memcpy_v3_64\00"
@n.memmove_v3_64 = private constant [14 x i8] c"memmove_v3_64\00"
@n.memcpy_v3_65 = private constant [13 x i8] c"memcpy_v3_65\00"
@n.memmove_v3_65 = private constant [14 x i8] c"memmove_v3_65\00"
@n.memcpy_v3_80 = private constant [13 x i8] c"memcpy_v3_80\00"
@n.memmove_v3_80 = private constant [14 x i8] c"memmove_v3_80\00"
@n.memcpy_v3_96 = private constant [13 x i8] c"memcpy_v3_96\00"
@n.memmove_v3_96 = private constant [14 x i8] c"memmove_v3_96\00"
@n.memcpy_v3_100 = private constant [14 x i8] c"memcpy_v3_100\00"
@n.memmove_v3_100 = private constant [15 x i8] c"memmove_v3_100\00"
@n.memcpy_v3_128 = private constant [14 x i8] c"memcpy_v3_128\00"
@n.memmove_v3_128 = private constant [15 x i8] c"memmove_v3_128\00"
@n.memcpy_v3_129 = private constant [14 x i8] c"memcpy_v3_129\00"
@n.memmove_v3_129 = private constant [15 x i8] c"memmove_v3_129\00"
@n.memcpy_v3_136 = private constant [14 x i8] c"memcpy_v3_136\00"
@n.memmove_v3_136 = private constant [15 x i8] c"memmove_v3_136\00"
@n.memcpy_v3_200 = private constant [14 x i8] c"memcpy_v3_200\00"
@n.memmove_v3_200 = private constant [15 x i8] c"memmove_v3_200\00"
@n.memcpy_v3_224 = private constant [14 x i8] c"memcpy_v3_224\00"
@n.memmove_v3_224 = private constant [15 x i8] c"memmove_v3_224\00"
@n.memcpy_v3_256 = private constant [14 x i8] c"memcpy_v3_256\00"
@n.memmove_v3_256 = private constant [15 x i8] c"memmove_v3_256\00"
@n.memset_v3_1 = private constant [12 x i8] c"memset_v3_1\00"
@n.memset_v3_2 = private constant [12 x i8] c"memset_v3_2\00"
@n.memset_v3_3 = private constant [12 x i8] c"memset_v3_3\00"
@n.memset_v3_4 = private constant [12 x i8] c"memset_v3_4\00"
@n.memset_v3_5 = private constant [12 x i8] c"memset_v3_5\00"
@n.memset_v3_6 = private constant [12 x i8] c"memset_v3_6\00"
@n.memset_v3_7 = private constant [12 x i8] c"memset_v3_7\00"
@n.memset_v3_8 = private constant [12 x i8] c"memset_v3_8\00"
@n.memset_v3_9 = private constant [12 x i8] c"memset_v3_9\00"
@n.memset_v3_10 = private constant [13 x i8] c"memset_v3_10\00"
@n.memset_v3_11 = private constant [13 x i8] c"memset_v3_11\00"
@n.memset_v3_12 = private constant [13 x i8] c"memset_v3_12\00"
@n.memset_v3_13 = private constant [13 x i8] c"memset_v3_13\00"
@n.memset_v3_14 = private constant [13 x i8] c"memset_v3_14\00"
@n.memset_v3_15 = private constant [13 x i8] c"memset_v3_15\00"
@n.memset_v3_16 = private constant [13 x i8] c"memset_v3_16\00"
@n.memset_v3_17 = private constant [13 x i8] c"memset_v3_17\00"
@n.memset_v3_18 = private constant [13 x i8] c"memset_v3_18\00"
@n.memset_v3_19 = private constant [13 x i8] c"memset_v3_19\00"
@n.memset_v3_20 = private constant [13 x i8] c"memset_v3_20\00"
@n.memset_v3_21 = private constant [13 x i8] c"memset_v3_21\00"
@n.memset_v3_22 = private constant [13 x i8] c"memset_v3_22\00"
@n.memset_v3_23 = private constant [13 x i8] c"memset_v3_23\00"
@n.memset_v3_24 = private constant [13 x i8] c"memset_v3_24\00"
@n.memset_v3_25 = private constant [13 x i8] c"memset_v3_25\00"
@n.memset_v3_26 = private constant [13 x i8] c"memset_v3_26\00"
@n.memset_v3_27 = private constant [13 x i8] c"memset_v3_27\00"
@n.memset_v3_28 = private constant [13 x i8] c"memset_v3_28\00"
@n.memset_v3_29 = private constant [13 x i8] c"memset_v3_29\00"
@n.memset_v3_30 = private constant [13 x i8] c"memset_v3_30\00"
@n.memset_v3_31 = private constant [13 x i8] c"memset_v3_31\00"
@n.memset_v3_32 = private constant [13 x i8] c"memset_v3_32\00"
@n.memset_v3_33 = private constant [13 x i8] c"memset_v3_33\00"
@n.memset_v3_34 = private constant [13 x i8] c"memset_v3_34\00"
@n.memset_v3_47 = private constant [13 x i8] c"memset_v3_47\00"
@n.memset_v3_48 = private constant [13 x i8] c"memset_v3_48\00"
@n.memset_v3_49 = private constant [13 x i8] c"memset_v3_49\00"
@n.memset_v3_63 = private constant [13 x i8] c"memset_v3_63\00"
@n.memset_v3_64 = private constant [13 x i8] c"memset_v3_64\00"
@n.memset_v3_65 = private constant [13 x i8] c"memset_v3_65\00"
@n.memset_v3_80 = private constant [13 x i8] c"memset_v3_80\00"
@n.memset_v3_96 = private constant [13 x i8] c"memset_v3_96\00"
@n.memset_v3_100 = private constant [14 x i8] c"memset_v3_100\00"
@n.memset_v3_128 = private constant [14 x i8] c"memset_v3_128\00"
@n.memset_v3_129 = private constant [14 x i8] c"memset_v3_129\00"
@n.memset_v3_136 = private constant [14 x i8] c"memset_v3_136\00"
@n.memset_v3_200 = private constant [14 x i8] c"memset_v3_200\00"
@n.memset_v3_224 = private constant [14 x i8] c"memset_v3_224\00"
@n.memset_v3_256 = private constant [14 x i8] c"memset_v3_256\00"
@n.memset_v3_300 = private constant [14 x i8] c"memset_v3_300\00"
@n.memset_v3_400 = private constant [14 x i8] c"memset_v3_400\00"
@n.memset_v3_511 = private constant [14 x i8] c"memset_v3_511\00"
@n.memset_v3_512 = private constant [14 x i8] c"memset_v3_512\00"
@n.memset_a5_v3_7 = private constant [15 x i8] c"memset_a5_v3_7\00"
@n.memset_zero_v3_7 = private constant [17 x i8] c"memset_zero_v3_7\00"
@n.memset_a5_v3_31 = private constant [16 x i8] c"memset_a5_v3_31\00"
@n.memset_zero_v3_31 = private constant [18 x i8] c"memset_zero_v3_31\00"
@n.memset_a5_v3_80 = private constant [16 x i8] c"memset_a5_v3_80\00"
@n.memset_zero_v3_80 = private constant [18 x i8] c"memset_zero_v3_80\00"
@n.memset_a5_v3_136 = private constant [17 x i8] c"memset_a5_v3_136\00"
@n.memset_zero_v3_136 = private constant [19 x i8] c"memset_zero_v3_136\00"
@n.memset_a5_v3_400 = private constant [17 x i8] c"memset_a5_v3_400\00"
@n.memset_zero_v3_400 = private constant [19 x i8] c"memset_zero_v3_400\00"
@n.memcpy_inline_100 = private constant [18 x i8] c"memcpy_inline_100\00"
@n.memset_inline_100 = private constant [18 x i8] c"memset_inline_100\00"
@n.memcpy_inline_300 = private constant [18 x i8] c"memcpy_inline_300\00"
@n.memset_inline_300 = private constant [18 x i8] c"memset_inline_300\00"
@n.memcpy_inline_1000 = private constant [19 x i8] c"memcpy_inline_1000\00"
@n.memset_inline_1000 = private constant [19 x i8] c"memset_inline_1000\00"

declare i32 @puts(ptr)
declare i32 @strcmp(ptr, ptr)
declare ptr @memcpy(ptr, ptr, i64)
declare ptr @memmove(ptr, ptr, i64)
declare ptr @memset(ptr, i32, i64)
declare i32 @memcmp(ptr, ptr, i64)
declare void @memcpy_v2_1(ptr, ptr, i8)
declare void @memmove_v2_1(ptr, ptr, i8)
declare void @memcpy_v2_2(ptr, ptr, i8)
declare void @memmove_v2_2(ptr, ptr, i8)
declare void @memcpy_v2_3(ptr, ptr, i8)
declare void @memmove_v2_3(ptr, ptr, i8)
declare void @memcpy_v2_4(ptr, ptr, i8)
declare void @memmove_v2_4(ptr, ptr, i8)
declare void @memcpy_v2_5(ptr, ptr, i8)
declare void @memmove_v2_5(ptr, ptr, i8)
declare void @memcpy_v2_6(ptr, ptr, i8)
declare void @memmove_v2_6(ptr, ptr, i8)
declare void @memcpy_v2_7(ptr, ptr, i8)
declare void @memmove_v2_7(ptr, ptr, i8)
declare void @memcpy_v2_8(ptr, ptr, i8)
declare void @memmove_v2_8(ptr, ptr, i8)
declare void @memcpy_v2_9(ptr, ptr, i8)
declare void @memmove_v2_9(ptr, ptr, i8)
declare void @memcpy_v2_10(ptr, ptr, i8)
declare void @memmove_v2_10(ptr, ptr, i8)
declare void @memcpy_v2_11(ptr, ptr, i8)
declare void @memmove_v2_11(ptr, ptr, i8)
declare void @memcpy_v2_12(ptr, ptr, i8)
declare void @memmove_v2_12(ptr, ptr, i8)
declare void @memcpy_v2_13(ptr, ptr, i8)
declare void @memmove_v2_13(ptr, ptr, i8)
declare void @memcpy_v2_14(ptr, ptr, i8)
declare void @memmove_v2_14(ptr, ptr, i8)
declare void @memcpy_v2_15(ptr, ptr, i8)
declare void @memmove_v2_15(ptr, ptr, i8)
declare void @memcpy_v2_16(ptr, ptr, i8)
declare void @memmove_v2_16(ptr, ptr, i8)
declare void @memcpy_v2_17(ptr, ptr, i8)
declare void @memmove_v2_17(ptr, ptr, i8)
declare void @memcpy_v2_18(ptr, ptr, i8)
declare void @memmove_v2_18(ptr, ptr, i8)
declare void @memcpy_v2_19(ptr, ptr, i8)
declare void @memmove_v2_19(ptr, ptr, i8)
declare void @memcpy_v2_20(ptr, ptr, i8)
declare void @memmove_v2_20(ptr, ptr, i8)
declare void @memcpy_v2_21(ptr, ptr, i8)
declare void @memmove_v2_21(ptr, ptr, i8)
declare void @memcpy_v2_22(ptr, ptr, i8)
declare void @memmove_v2_22(ptr, ptr, i8)
declare void @memcpy_v2_23(ptr, ptr, i8)
declare void @memmove_v2_23(ptr, ptr, i8)
declare void @memcpy_v2_24(ptr, ptr, i8)
declare void @memmove_v2_24(ptr, ptr, i8)
declare void @memcpy_v2_25(ptr, ptr, i8)
declare void @memmove_v2_25(ptr, ptr, i8)
declare void @memcpy_v2_26(ptr, ptr, i8)
declare void @memmove_v2_26(ptr, ptr, i8)
declare void @memcpy_v2_27(ptr, ptr, i8)
declare void @memmove_v2_27(ptr, ptr, i8)
declare void @memcpy_v2_28(ptr, ptr, i8)
declare void @memmove_v2_28(ptr, ptr, i8)
declare void @memcpy_v2_29(ptr, ptr, i8)
declare void @memmove_v2_29(ptr, ptr, i8)
declare void @memcpy_v2_30(ptr, ptr, i8)
declare void @memmove_v2_30(ptr, ptr, i8)
declare void @memcpy_v2_31(ptr, ptr, i8)
declare void @memmove_v2_31(ptr, ptr, i8)
declare void @memcpy_v2_32(ptr, ptr, i8)
declare void @memmove_v2_32(ptr, ptr, i8)
declare void @memcpy_v2_33(ptr, ptr, i8)
declare void @memmove_v2_33(ptr, ptr, i8)
declare void @memcpy_v2_34(ptr, ptr, i8)
declare void @memmove_v2_34(ptr, ptr, i8)
declare void @memcpy_v2_47(ptr, ptr, i8)
declare void @memmove_v2_47(ptr, ptr, i8)
declare void @memcpy_v2_48(ptr, ptr, i8)
declare void @memmove_v2_48(ptr, ptr, i8)
declare void @memcpy_v2_49(ptr, ptr, i8)
declare void @memmove_v2_49(ptr, ptr, i8)
declare void @memcpy_v2_63(ptr, ptr, i8)
declare void @memmove_v2_63(ptr, ptr, i8)
declare void @memcpy_v2_64(ptr, ptr, i8)
declare void @memmove_v2_64(ptr, ptr, i8)
declare void @memcpy_v2_65(ptr, ptr, i8)
declare void @memmove_v2_65(ptr, ptr, i8)
declare void @memcpy_v2_80(ptr, ptr, i8)
declare void @memmove_v2_80(ptr, ptr, i8)
declare void @memcpy_v2_96(ptr, ptr, i8)
declare void @memmove_v2_96(ptr, ptr, i8)
declare void @memcpy_v2_100(ptr, ptr, i8)
declare void @memmove_v2_100(ptr, ptr, i8)
declare void @memcpy_v2_128(ptr, ptr, i8)
declare void @memmove_v2_128(ptr, ptr, i8)
declare void @memcpy_v2_129(ptr, ptr, i8)
declare void @memmove_v2_129(ptr, ptr, i8)
declare void @memcpy_v2_136(ptr, ptr, i8)
declare void @memmove_v2_136(ptr, ptr, i8)
declare void @memcpy_v2_200(ptr, ptr, i8)
declare void @memmove_v2_200(ptr, ptr, i8)
declare void @memcpy_v2_224(ptr, ptr, i8)
declare void @memmove_v2_224(ptr, ptr, i8)
declare void @memcpy_v2_256(ptr, ptr, i8)
declare void @memmove_v2_256(ptr, ptr, i8)
declare void @memset_v2_1(ptr, ptr, i8)
declare void @memset_v2_2(ptr, ptr, i8)
declare void @memset_v2_3(ptr, ptr, i8)
declare void @memset_v2_4(ptr, ptr, i8)
declare void @memset_v2_5(ptr, ptr, i8)
declare void @memset_v2_6(ptr, ptr, i8)
declare void @memset_v2_7(ptr, ptr, i8)
declare void @memset_v2_8(ptr, ptr, i8)
declare void @memset_v2_9(ptr, ptr, i8)
declare void @memset_v2_10(ptr, ptr, i8)
declare void @memset_v2_11(ptr, ptr, i8)
declare void @memset_v2_12(ptr, ptr, i8)
declare void @memset_v2_13(ptr, ptr, i8)
declare void @memset_v2_14(ptr, ptr, i8)
declare void @memset_v2_15(ptr, ptr, i8)
declare void @memset_v2_16(ptr, ptr, i8)
declare void @memset_v2_17(ptr, ptr, i8)
declare void @memset_v2_18(ptr, ptr, i8)
declare void @memset_v2_19(ptr, ptr, i8)
declare void @memset_v2_20(ptr, ptr, i8)
declare void @memset_v2_21(ptr, ptr, i8)
declare void @memset_v2_22(ptr, ptr, i8)
declare void @memset_v2_23(ptr, ptr, i8)
declare void @memset_v2_24(ptr, ptr, i8)
declare void @memset_v2_25(ptr, ptr, i8)
declare void @memset_v2_26(ptr, ptr, i8)
declare void @memset_v2_27(ptr, ptr, i8)
declare void @memset_v2_28(ptr, ptr, i8)
declare void @memset_v2_29(ptr, ptr, i8)
declare void @memset_v2_30(ptr, ptr, i8)
declare void @memset_v2_31(ptr, ptr, i8)
declare void @memset_v2_32(ptr, ptr, i8)
declare void @memset_v2_33(ptr, ptr, i8)
declare void @memset_v2_34(ptr, ptr, i8)
declare void @memset_v2_47(ptr, ptr, i8)
declare void @memset_v2_48(ptr, ptr, i8)
declare void @memset_v2_49(ptr, ptr, i8)
declare void @memset_v2_63(ptr, ptr, i8)
declare void @memset_v2_64(ptr, ptr, i8)
declare void @memset_v2_65(ptr, ptr, i8)
declare void @memset_v2_80(ptr, ptr, i8)
declare void @memset_v2_96(ptr, ptr, i8)
declare void @memset_v2_100(ptr, ptr, i8)
declare void @memset_v2_128(ptr, ptr, i8)
declare void @memset_v2_129(ptr, ptr, i8)
declare void @memset_v2_136(ptr, ptr, i8)
declare void @memset_v2_200(ptr, ptr, i8)
declare void @memset_v2_224(ptr, ptr, i8)
declare void @memset_v2_256(ptr, ptr, i8)
declare void @memset_v2_300(ptr, ptr, i8)
declare void @memset_v2_400(ptr, ptr, i8)
declare void @memset_v2_511(ptr, ptr, i8)
declare void @memset_v2_512(ptr, ptr, i8)
declare void @memset_a5_v2_7(ptr, ptr, i8)
declare void @memset_zero_v2_7(ptr, ptr, i8)
declare void @memset_a5_v2_31(ptr, ptr, i8)
declare void @memset_zero_v2_31(ptr, ptr, i8)
declare void @memset_a5_v2_80(ptr, ptr, i8)
declare void @memset_zero_v2_80(ptr, ptr, i8)
declare void @memset_a5_v2_136(ptr, ptr, i8)
declare void @memset_zero_v2_136(ptr, ptr, i8)
declare void @memset_a5_v2_400(ptr, ptr, i8)
declare void @memset_zero_v2_400(ptr, ptr, i8)
declare void @memcpy_v3_1(ptr, ptr, i8)
declare void @memmove_v3_1(ptr, ptr, i8)
declare void @memcpy_v3_2(ptr, ptr, i8)
declare void @memmove_v3_2(ptr, ptr, i8)
declare void @memcpy_v3_3(ptr, ptr, i8)
declare void @memmove_v3_3(ptr, ptr, i8)
declare void @memcpy_v3_4(ptr, ptr, i8)
declare void @memmove_v3_4(ptr, ptr, i8)
declare void @memcpy_v3_5(ptr, ptr, i8)
declare void @memmove_v3_5(ptr, ptr, i8)
declare void @memcpy_v3_6(ptr, ptr, i8)
declare void @memmove_v3_6(ptr, ptr, i8)
declare void @memcpy_v3_7(ptr, ptr, i8)
declare void @memmove_v3_7(ptr, ptr, i8)
declare void @memcpy_v3_8(ptr, ptr, i8)
declare void @memmove_v3_8(ptr, ptr, i8)
declare void @memcpy_v3_9(ptr, ptr, i8)
declare void @memmove_v3_9(ptr, ptr, i8)
declare void @memcpy_v3_10(ptr, ptr, i8)
declare void @memmove_v3_10(ptr, ptr, i8)
declare void @memcpy_v3_11(ptr, ptr, i8)
declare void @memmove_v3_11(ptr, ptr, i8)
declare void @memcpy_v3_12(ptr, ptr, i8)
declare void @memmove_v3_12(ptr, ptr, i8)
declare void @memcpy_v3_13(ptr, ptr, i8)
declare void @memmove_v3_13(ptr, ptr, i8)
declare void @memcpy_v3_14(ptr, ptr, i8)
declare void @memmove_v3_14(ptr, ptr, i8)
declare void @memcpy_v3_15(ptr, ptr, i8)
declare void @memmove_v3_15(ptr, ptr, i8)
declare void @memcpy_v3_16(ptr, ptr, i8)
declare void @memmove_v3_16(ptr, ptr, i8)
declare void @memcpy_v3_17(ptr, ptr, i8)
declare void @memmove_v3_17(ptr, ptr, i8)
declare void @memcpy_v3_18(ptr, ptr, i8)
declare void @memmove_v3_18(ptr, ptr, i8)
declare void @memcpy_v3_19(ptr, ptr, i8)
declare void @memmove_v3_19(ptr, ptr, i8)
declare void @memcpy_v3_20(ptr, ptr, i8)
declare void @memmove_v3_20(ptr, ptr, i8)
declare void @memcpy_v3_21(ptr, ptr, i8)
declare void @memmove_v3_21(ptr, ptr, i8)
declare void @memcpy_v3_22(ptr, ptr, i8)
declare void @memmove_v3_22(ptr, ptr, i8)
declare void @memcpy_v3_23(ptr, ptr, i8)
declare void @memmove_v3_23(ptr, ptr, i8)
declare void @memcpy_v3_24(ptr, ptr, i8)
declare void @memmove_v3_24(ptr, ptr, i8)
declare void @memcpy_v3_25(ptr, ptr, i8)
declare void @memmove_v3_25(ptr, ptr, i8)
declare void @memcpy_v3_26(ptr, ptr, i8)
declare void @memmove_v3_26(ptr, ptr, i8)
declare void @memcpy_v3_27(ptr, ptr, i8)
declare void @memmove_v3_27(ptr, ptr, i8)
declare void @memcpy_v3_28(ptr, ptr, i8)
declare void @memmove_v3_28(ptr, ptr, i8)
declare void @memcpy_v3_29(ptr, ptr, i8)
declare void @memmove_v3_29(ptr, ptr, i8)
declare void @memcpy_v3_30(ptr, ptr, i8)
declare void @memmove_v3_30(ptr, ptr, i8)
declare void @memcpy_v3_31(ptr, ptr, i8)
declare void @memmove_v3_31(ptr, ptr, i8)
declare void @memcpy_v3_32(ptr, ptr, i8)
declare void @memmove_v3_32(ptr, ptr, i8)
declare void @memcpy_v3_33(ptr, ptr, i8)
declare void @memmove_v3_33(ptr, ptr, i8)
declare void @memcpy_v3_34(ptr, ptr, i8)
declare void @memmove_v3_34(ptr, ptr, i8)
declare void @memcpy_v3_47(ptr, ptr, i8)
declare void @memmove_v3_47(ptr, ptr, i8)
declare void @memcpy_v3_48(ptr, ptr, i8)
declare void @memmove_v3_48(ptr, ptr, i8)
declare void @memcpy_v3_49(ptr, ptr, i8)
declare void @memmove_v3_49(ptr, ptr, i8)
declare void @memcpy_v3_63(ptr, ptr, i8)
declare void @memmove_v3_63(ptr, ptr, i8)
declare void @memcpy_v3_64(ptr, ptr, i8)
declare void @memmove_v3_64(ptr, ptr, i8)
declare void @memcpy_v3_65(ptr, ptr, i8)
declare void @memmove_v3_65(ptr, ptr, i8)
declare void @memcpy_v3_80(ptr, ptr, i8)
declare void @memmove_v3_80(ptr, ptr, i8)
declare void @memcpy_v3_96(ptr, ptr, i8)
declare void @memmove_v3_96(ptr, ptr, i8)
declare void @memcpy_v3_100(ptr, ptr, i8)
declare void @memmove_v3_100(ptr, ptr, i8)
declare void @memcpy_v3_128(ptr, ptr, i8)
declare void @memmove_v3_128(ptr, ptr, i8)
declare void @memcpy_v3_129(ptr, ptr, i8)
declare void @memmove_v3_129(ptr, ptr, i8)
declare void @memcpy_v3_136(ptr, ptr, i8)
declare void @memmove_v3_136(ptr, ptr, i8)
declare void @memcpy_v3_200(ptr, ptr, i8)
declare void @memmove_v3_200(ptr, ptr, i8)
declare void @memcpy_v3_224(ptr, ptr, i8)
declare void @memmove_v3_224(ptr, ptr, i8)
declare void @memcpy_v3_256(ptr, ptr, i8)
declare void @memmove_v3_256(ptr, ptr, i8)
declare void @memset_v3_1(ptr, ptr, i8)
declare void @memset_v3_2(ptr, ptr, i8)
declare void @memset_v3_3(ptr, ptr, i8)
declare void @memset_v3_4(ptr, ptr, i8)
declare void @memset_v3_5(ptr, ptr, i8)
declare void @memset_v3_6(ptr, ptr, i8)
declare void @memset_v3_7(ptr, ptr, i8)
declare void @memset_v3_8(ptr, ptr, i8)
declare void @memset_v3_9(ptr, ptr, i8)
declare void @memset_v3_10(ptr, ptr, i8)
declare void @memset_v3_11(ptr, ptr, i8)
declare void @memset_v3_12(ptr, ptr, i8)
declare void @memset_v3_13(ptr, ptr, i8)
declare void @memset_v3_14(ptr, ptr, i8)
declare void @memset_v3_15(ptr, ptr, i8)
declare void @memset_v3_16(ptr, ptr, i8)
declare void @memset_v3_17(ptr, ptr, i8)
declare void @memset_v3_18(ptr, ptr, i8)
declare void @memset_v3_19(ptr, ptr, i8)
declare void @memset_v3_20(ptr, ptr, i8)
declare void @memset_v3_21(ptr, ptr, i8)
declare void @memset_v3_22(ptr, ptr, i8)
declare void @memset_v3_23(ptr, ptr, i8)
declare void @memset_v3_24(ptr, ptr, i8)
declare void @memset_v3_25(ptr, ptr, i8)
declare void @memset_v3_26(ptr, ptr, i8)
declare void @memset_v3_27(ptr, ptr, i8)
declare void @memset_v3_28(ptr, ptr, i8)
declare void @memset_v3_29(ptr, ptr, i8)
declare void @memset_v3_30(ptr, ptr, i8)
declare void @memset_v3_31(ptr, ptr, i8)
declare void @memset_v3_32(ptr, ptr, i8)
declare void @memset_v3_33(ptr, ptr, i8)
declare void @memset_v3_34(ptr, ptr, i8)
declare void @memset_v3_47(ptr, ptr, i8)
declare void @memset_v3_48(ptr, ptr, i8)
declare void @memset_v3_49(ptr, ptr, i8)
declare void @memset_v3_63(ptr, ptr, i8)
declare void @memset_v3_64(ptr, ptr, i8)
declare void @memset_v3_65(ptr, ptr, i8)
declare void @memset_v3_80(ptr, ptr, i8)
declare void @memset_v3_96(ptr, ptr, i8)
declare void @memset_v3_100(ptr, ptr, i8)
declare void @memset_v3_128(ptr, ptr, i8)
declare void @memset_v3_129(ptr, ptr, i8)
declare void @memset_v3_136(ptr, ptr, i8)
declare void @memset_v3_200(ptr, ptr, i8)
declare void @memset_v3_224(ptr, ptr, i8)
declare void @memset_v3_256(ptr, ptr, i8)
declare void @memset_v3_300(ptr, ptr, i8)
declare void @memset_v3_400(ptr, ptr, i8)
declare void @memset_v3_511(ptr, ptr, i8)
declare void @memset_v3_512(ptr, ptr, i8)
declare void @memset_a5_v3_7(ptr, ptr, i8)
declare void @memset_zero_v3_7(ptr, ptr, i8)
declare void @memset_a5_v3_31(ptr, ptr, i8)
declare void @memset_zero_v3_31(ptr, ptr, i8)
declare void @memset_a5_v3_80(ptr, ptr, i8)
declare void @memset_zero_v3_80(ptr, ptr, i8)
declare void @memset_a5_v3_136(ptr, ptr, i8)
declare void @memset_zero_v3_136(ptr, ptr, i8)
declare void @memset_a5_v3_400(ptr, ptr, i8)
declare void @memset_zero_v3_400(ptr, ptr, i8)
declare void @memcpy_inline_100(ptr, ptr, i8)
declare void @memset_inline_100(ptr, ptr, i8)
declare void @memcpy_inline_300(ptr, ptr, i8)
declare void @memset_inline_300(ptr, ptr, i8)
declare void @memcpy_inline_1000(ptr, ptr, i8)
declare void @memset_inline_1000(ptr, ptr, i8)

@cases = private constant [328 x %case] [
  %case { ptr @memcpy_v2_1, i64 1, i32 0, i32 0, ptr @n.memcpy_v2_1 },
  %case { ptr @memmove_v2_1, i64 1, i32 1, i32 0, ptr @n.memmove_v2_1 },
  %case { ptr @memcpy_v2_2, i64 2, i32 0, i32 0, ptr @n.memcpy_v2_2 },
  %case { ptr @memmove_v2_2, i64 2, i32 1, i32 0, ptr @n.memmove_v2_2 },
  %case { ptr @memcpy_v2_3, i64 3, i32 0, i32 0, ptr @n.memcpy_v2_3 },
  %case { ptr @memmove_v2_3, i64 3, i32 1, i32 0, ptr @n.memmove_v2_3 },
  %case { ptr @memcpy_v2_4, i64 4, i32 0, i32 0, ptr @n.memcpy_v2_4 },
  %case { ptr @memmove_v2_4, i64 4, i32 1, i32 0, ptr @n.memmove_v2_4 },
  %case { ptr @memcpy_v2_5, i64 5, i32 0, i32 0, ptr @n.memcpy_v2_5 },
  %case { ptr @memmove_v2_5, i64 5, i32 1, i32 0, ptr @n.memmove_v2_5 },
  %case { ptr @memcpy_v2_6, i64 6, i32 0, i32 0, ptr @n.memcpy_v2_6 },
  %case { ptr @memmove_v2_6, i64 6, i32 1, i32 0, ptr @n.memmove_v2_6 },
  %case { ptr @memcpy_v2_7, i64 7, i32 0, i32 0, ptr @n.memcpy_v2_7 },
  %case { ptr @memmove_v2_7, i64 7, i32 1, i32 0, ptr @n.memmove_v2_7 },
  %case { ptr @memcpy_v2_8, i64 8, i32 0, i32 0, ptr @n.memcpy_v2_8 },
  %case { ptr @memmove_v2_8, i64 8, i32 1, i32 0, ptr @n.memmove_v2_8 },
  %case { ptr @memcpy_v2_9, i64 9, i32 0, i32 0, ptr @n.memcpy_v2_9 },
  %case { ptr @memmove_v2_9, i64 9, i32 1, i32 0, ptr @n.memmove_v2_9 },
  %case { ptr @memcpy_v2_10, i64 10, i32 0, i32 0, ptr @n.memcpy_v2_10 },
  %case { ptr @memmove_v2_10, i64 10, i32 1, i32 0, ptr @n.memmove_v2_10 },
  %case { ptr @memcpy_v2_11, i64 11, i32 0, i32 0, ptr @n.memcpy_v2_11 },
  %case { ptr @memmove_v2_11, i64 11, i32 1, i32 0, ptr @n.memmove_v2_11 },
  %case { ptr @memcpy_v2_12, i64 12, i32 0, i32 0, ptr @n.memcpy_v2_12 },
  %case { ptr @memmove_v2_12, i64 12, i32 1, i32 0, ptr @n.memmove_v2_12 },
  %case { ptr @memcpy_v2_13, i64 13, i32 0, i32 0, ptr @n.memcpy_v2_13 },
  %case { ptr @memmove_v2_13, i64 13, i32 1, i32 0, ptr @n.memmove_v2_13 },
  %case { ptr @memcpy_v2_14, i64 14, i32 0, i32 0, ptr @n.memcpy_v2_14 },
  %case { ptr @memmove_v2_14, i64 14, i32 1, i32 0, ptr @n.memmove_v2_14 },
  %case { ptr @memcpy_v2_15, i64 15, i32 0, i32 0, ptr @n.memcpy_v2_15 },
  %case { ptr @memmove_v2_15, i64 15, i32 1, i32 0, ptr @n.memmove_v2_15 },
  %case { ptr @memcpy_v2_16, i64 16, i32 0, i32 0, ptr @n.memcpy_v2_16 },
  %case { ptr @memmove_v2_16, i64 16, i32 1, i32 0, ptr @n.memmove_v2_16 },
  %case { ptr @memcpy_v2_17, i64 17, i32 0, i32 0, ptr @n.memcpy_v2_17 },
  %case { ptr @memmove_v2_17, i64 17, i32 1, i32 0, ptr @n.memmove_v2_17 },
  %case { ptr @memcpy_v2_18, i64 18, i32 0, i32 0, ptr @n.memcpy_v2_18 },
  %case { ptr @memmove_v2_18, i64 18, i32 1, i32 0, ptr @n.memmove_v2_18 },
  %case { ptr @memcpy_v2_19, i64 19, i32 0, i32 0, ptr @n.memcpy_v2_19 },
  %case { ptr @memmove_v2_19, i64 19, i32 1, i32 0, ptr @n.memmove_v2_19 },
  %case { ptr @memcpy_v2_20, i64 20, i32 0, i32 0, ptr @n.memcpy_v2_20 },
  %case { ptr @memmove_v2_20, i64 20, i32 1, i32 0, ptr @n.memmove_v2_20 },
  %case { ptr @memcpy_v2_21, i64 21, i32 0, i32 0, ptr @n.memcpy_v2_21 },
  %case { ptr @memmove_v2_21, i64 21, i32 1, i32 0, ptr @n.memmove_v2_21 },
  %case { ptr @memcpy_v2_22, i64 22, i32 0, i32 0, ptr @n.memcpy_v2_22 },
  %case { ptr @memmove_v2_22, i64 22, i32 1, i32 0, ptr @n.memmove_v2_22 },
  %case { ptr @memcpy_v2_23, i64 23, i32 0, i32 0, ptr @n.memcpy_v2_23 },
  %case { ptr @memmove_v2_23, i64 23, i32 1, i32 0, ptr @n.memmove_v2_23 },
  %case { ptr @memcpy_v2_24, i64 24, i32 0, i32 0, ptr @n.memcpy_v2_24 },
  %case { ptr @memmove_v2_24, i64 24, i32 1, i32 0, ptr @n.memmove_v2_24 },
  %case { ptr @memcpy_v2_25, i64 25, i32 0, i32 0, ptr @n.memcpy_v2_25 },
  %case { ptr @memmove_v2_25, i64 25, i32 1, i32 0, ptr @n.memmove_v2_25 },
  %case { ptr @memcpy_v2_26, i64 26, i32 0, i32 0, ptr @n.memcpy_v2_26 },
  %case { ptr @memmove_v2_26, i64 26, i32 1, i32 0, ptr @n.memmove_v2_26 },
  %case { ptr @memcpy_v2_27, i64 27, i32 0, i32 0, ptr @n.memcpy_v2_27 },
  %case { ptr @memmove_v2_27, i64 27, i32 1, i32 0, ptr @n.memmove_v2_27 },
  %case { ptr @memcpy_v2_28, i64 28, i32 0, i32 0, ptr @n.memcpy_v2_28 },
  %case { ptr @memmove_v2_28, i64 28, i32 1, i32 0, ptr @n.memmove_v2_28 },
  %case { ptr @memcpy_v2_29, i64 29, i32 0, i32 0, ptr @n.memcpy_v2_29 },
  %case { ptr @memmove_v2_29, i64 29, i32 1, i32 0, ptr @n.memmove_v2_29 },
  %case { ptr @memcpy_v2_30, i64 30, i32 0, i32 0, ptr @n.memcpy_v2_30 },
  %case { ptr @memmove_v2_30, i64 30, i32 1, i32 0, ptr @n.memmove_v2_30 },
  %case { ptr @memcpy_v2_31, i64 31, i32 0, i32 0, ptr @n.memcpy_v2_31 },
  %case { ptr @memmove_v2_31, i64 31, i32 1, i32 0, ptr @n.memmove_v2_31 },
  %case { ptr @memcpy_v2_32, i64 32, i32 0, i32 0, ptr @n.memcpy_v2_32 },
  %case { ptr @memmove_v2_32, i64 32, i32 1, i32 0, ptr @n.memmove_v2_32 },
  %case { ptr @memcpy_v2_33, i64 33, i32 0, i32 0, ptr @n.memcpy_v2_33 },
  %case { ptr @memmove_v2_33, i64 33, i32 1, i32 0, ptr @n.memmove_v2_33 },
  %case { ptr @memcpy_v2_34, i64 34, i32 0, i32 0, ptr @n.memcpy_v2_34 },
  %case { ptr @memmove_v2_34, i64 34, i32 1, i32 0, ptr @n.memmove_v2_34 },
  %case { ptr @memcpy_v2_47, i64 47, i32 0, i32 0, ptr @n.memcpy_v2_47 },
  %case { ptr @memmove_v2_47, i64 47, i32 1, i32 0, ptr @n.memmove_v2_47 },
  %case { ptr @memcpy_v2_48, i64 48, i32 0, i32 0, ptr @n.memcpy_v2_48 },
  %case { ptr @memmove_v2_48, i64 48, i32 1, i32 0, ptr @n.memmove_v2_48 },
  %case { ptr @memcpy_v2_49, i64 49, i32 0, i32 0, ptr @n.memcpy_v2_49 },
  %case { ptr @memmove_v2_49, i64 49, i32 1, i32 0, ptr @n.memmove_v2_49 },
  %case { ptr @memcpy_v2_63, i64 63, i32 0, i32 0, ptr @n.memcpy_v2_63 },
  %case { ptr @memmove_v2_63, i64 63, i32 1, i32 0, ptr @n.memmove_v2_63 },
  %case { ptr @memcpy_v2_64, i64 64, i32 0, i32 0, ptr @n.memcpy_v2_64 },
  %case { ptr @memmove_v2_64, i64 64, i32 1, i32 0, ptr @n.memmove_v2_64 },
  %case { ptr @memcpy_v2_65, i64 65, i32 0, i32 0, ptr @n.memcpy_v2_65 },
  %case { ptr @memmove_v2_65, i64 65, i32 1, i32 0, ptr @n.memmove_v2_65 },
  %case { ptr @memcpy_v2_80, i64 80, i32 0, i32 0, ptr @n.memcpy_v2_80 },
  %case { ptr @memmove_v2_80, i64 80, i32 1, i32 0, ptr @n.memmove_v2_80 },
  %case { ptr @memcpy_v2_96, i64 96, i32 0, i32 0, ptr @n.memcpy_v2_96 },
  %case { ptr @memmove_v2_96, i64 96, i32 1, i32 0, ptr @n.memmove_v2_96 },
  %case { ptr @memcpy_v2_100, i64 100, i32 0, i32 0, ptr @n.memcpy_v2_100 },
  %case { ptr @memmove_v2_100, i64 100, i32 1, i32 0, ptr @n.memmove_v2_100 },
  %case { ptr @memcpy_v2_128, i64 128, i32 0, i32 0, ptr @n.memcpy_v2_128 },
  %case { ptr @memmove_v2_128, i64 128, i32 1, i32 0, ptr @n.memmove_v2_128 },
  %case { ptr @memcpy_v2_129, i64 129, i32 0, i32 0, ptr @n.memcpy_v2_129 },
  %case { ptr @memmove_v2_129, i64 129, i32 1, i32 0, ptr @n.memmove_v2_129 },
  %case { ptr @memcpy_v2_136, i64 136, i32 0, i32 0, ptr @n.memcpy_v2_136 },
  %case { ptr @memmove_v2_136, i64 136, i32 1, i32 0, ptr @n.memmove_v2_136 },
  %case { ptr @memcpy_v2_200, i64 200, i32 0, i32 0, ptr @n.memcpy_v2_200 },
  %case { ptr @memmove_v2_200, i64 200, i32 1, i32 0, ptr @n.memmove_v2_200 },
  %case { ptr @memcpy_v2_224, i64 224, i32 0, i32 0, ptr @n.memcpy_v2_224 },
  %case { ptr @memmove_v2_224, i64 224, i32 1, i32 0, ptr @n.memmove_v2_224 },
  %case { ptr @memcpy_v2_256, i64 256, i32 0, i32 0, ptr @n.memcpy_v2_256 },
  %case { ptr @memmove_v2_256, i64 256, i32 1, i32 0, ptr @n.memmove_v2_256 },
  %case { ptr @memset_v2_1, i64 1, i32 2, i32 0, ptr @n.memset_v2_1 },
  %case { ptr @memset_v2_2, i64 2, i32 2, i32 0, ptr @n.memset_v2_2 },
  %case { ptr @memset_v2_3, i64 3, i32 2, i32 0, ptr @n.memset_v2_3 },
  %case { ptr @memset_v2_4, i64 4, i32 2, i32 0, ptr @n.memset_v2_4 },
  %case { ptr @memset_v2_5, i64 5, i32 2, i32 0, ptr @n.memset_v2_5 },
  %case { ptr @memset_v2_6, i64 6, i32 2, i32 0, ptr @n.memset_v2_6 },
  %case { ptr @memset_v2_7, i64 7, i32 2, i32 0, ptr @n.memset_v2_7 },
  %case { ptr @memset_v2_8, i64 8, i32 2, i32 0, ptr @n.memset_v2_8 },
  %case { ptr @memset_v2_9, i64 9, i32 2, i32 0, ptr @n.memset_v2_9 },
  %case { ptr @memset_v2_10, i64 10, i32 2, i32 0, ptr @n.memset_v2_10 },
  %case { ptr @memset_v2_11, i64 11, i32 2, i32 0, ptr @n.memset_v2_11 },
  %case { ptr @memset_v2_12, i64 12, i32 2, i32 0, ptr @n.memset_v2_12 },
  %case { ptr @memset_v2_13, i64 13, i32 2, i32 0, ptr @n.memset_v2_13 },
  %case { ptr @memset_v2_14, i64 14, i32 2, i32 0, ptr @n.memset_v2_14 },
  %case { ptr @memset_v2_15, i64 15, i32 2, i32 0, ptr @n.memset_v2_15 },
  %case { ptr @memset_v2_16, i64 16, i32 2, i32 0, ptr @n.memset_v2_16 },
  %case { ptr @memset_v2_17, i64 17, i32 2, i32 0, ptr @n.memset_v2_17 },
  %case { ptr @memset_v2_18, i64 18, i32 2, i32 0, ptr @n.memset_v2_18 },
  %case { ptr @memset_v2_19, i64 19, i32 2, i32 0, ptr @n.memset_v2_19 },
  %case { ptr @memset_v2_20, i64 20, i32 2, i32 0, ptr @n.memset_v2_20 },
  %case { ptr @memset_v2_21, i64 21, i32 2, i32 0, ptr @n.memset_v2_21 },
  %case { ptr @memset_v2_22, i64 22, i32 2, i32 0, ptr @n.memset_v2_22 },
  %case { ptr @memset_v2_23, i64 23, i32 2, i32 0, ptr @n.memset_v2_23 },
  %case { ptr @memset_v2_24, i64 24, i32 2, i32 0, ptr @n.memset_v2_24 },
  %case { ptr @memset_v2_25, i64 25, i32 2, i32 0, ptr @n.memset_v2_25 },
  %case { ptr @memset_v2_26, i64 26, i32 2, i32 0, ptr @n.memset_v2_26 },
  %case { ptr @memset_v2_27, i64 27, i32 2, i32 0, ptr @n.memset_v2_27 },
  %case { ptr @memset_v2_28, i64 28, i32 2, i32 0, ptr @n.memset_v2_28 },
  %case { ptr @memset_v2_29, i64 29, i32 2, i32 0, ptr @n.memset_v2_29 },
  %case { ptr @memset_v2_30, i64 30, i32 2, i32 0, ptr @n.memset_v2_30 },
  %case { ptr @memset_v2_31, i64 31, i32 2, i32 0, ptr @n.memset_v2_31 },
  %case { ptr @memset_v2_32, i64 32, i32 2, i32 0, ptr @n.memset_v2_32 },
  %case { ptr @memset_v2_33, i64 33, i32 2, i32 0, ptr @n.memset_v2_33 },
  %case { ptr @memset_v2_34, i64 34, i32 2, i32 0, ptr @n.memset_v2_34 },
  %case { ptr @memset_v2_47, i64 47, i32 2, i32 0, ptr @n.memset_v2_47 },
  %case { ptr @memset_v2_48, i64 48, i32 2, i32 0, ptr @n.memset_v2_48 },
  %case { ptr @memset_v2_49, i64 49, i32 2, i32 0, ptr @n.memset_v2_49 },
  %case { ptr @memset_v2_63, i64 63, i32 2, i32 0, ptr @n.memset_v2_63 },
  %case { ptr @memset_v2_64, i64 64, i32 2, i32 0, ptr @n.memset_v2_64 },
  %case { ptr @memset_v2_65, i64 65, i32 2, i32 0, ptr @n.memset_v2_65 },
  %case { ptr @memset_v2_80, i64 80, i32 2, i32 0, ptr @n.memset_v2_80 },
  %case { ptr @memset_v2_96, i64 96, i32 2, i32 0, ptr @n.memset_v2_96 },
  %case { ptr @memset_v2_100, i64 100, i32 2, i32 0, ptr @n.memset_v2_100 },
  %case { ptr @memset_v2_128, i64 128, i32 2, i32 0, ptr @n.memset_v2_128 },
  %case { ptr @memset_v2_129, i64 129, i32 2, i32 0, ptr @n.memset_v2_129 },
  %case { ptr @memset_v2_136, i64 136, i32 2, i32 0, ptr @n.memset_v2_136 },
  %case { ptr @memset_v2_200, i64 200, i32 2, i32 0, ptr @n.memset_v2_200 },
  %case { ptr @memset_v2_224, i64 224, i32 2, i32 0, ptr @n.memset_v2_224 },
  %case { ptr @memset_v2_256, i64 256, i32 2, i32 0, ptr @n.memset_v2_256 },
  %case { ptr @memset_v2_300, i64 300, i32 2, i32 0, ptr @n.memset_v2_300 },
  %case { ptr @memset_v2_400, i64 400, i32 2, i32 0, ptr @n.memset_v2_400 },
  %case { ptr @memset_v2_511, i64 511, i32 2, i32 0, ptr @n.memset_v2_511 },
  %case { ptr @memset_v2_512, i64 512, i32 2, i32 0, ptr @n.memset_v2_512 },
  %case { ptr @memset_a5_v2_7, i64 7, i32 3, i32 0, ptr @n.memset_a5_v2_7 },
  %case { ptr @memset_zero_v2_7, i64 7, i32 4, i32 0, ptr @n.memset_zero_v2_7 },
  %case { ptr @memset_a5_v2_31, i64 31, i32 3, i32 0, ptr @n.memset_a5_v2_31 },
  %case { ptr @memset_zero_v2_31, i64 31, i32 4, i32 0, ptr @n.memset_zero_v2_31 },
  %case { ptr @memset_a5_v2_80, i64 80, i32 3, i32 0, ptr @n.memset_a5_v2_80 },
  %case { ptr @memset_zero_v2_80, i64 80, i32 4, i32 0, ptr @n.memset_zero_v2_80 },
  %case { ptr @memset_a5_v2_136, i64 136, i32 3, i32 0, ptr @n.memset_a5_v2_136 },
  %case { ptr @memset_zero_v2_136, i64 136, i32 4, i32 0, ptr @n.memset_zero_v2_136 },
  %case { ptr @memset_a5_v2_400, i64 400, i32 3, i32 0, ptr @n.memset_a5_v2_400 },
  %case { ptr @memset_zero_v2_400, i64 400, i32 4, i32 0, ptr @n.memset_zero_v2_400 },
  %case { ptr @memcpy_v3_1, i64 1, i32 0, i32 1, ptr @n.memcpy_v3_1 },
  %case { ptr @memmove_v3_1, i64 1, i32 1, i32 1, ptr @n.memmove_v3_1 },
  %case { ptr @memcpy_v3_2, i64 2, i32 0, i32 1, ptr @n.memcpy_v3_2 },
  %case { ptr @memmove_v3_2, i64 2, i32 1, i32 1, ptr @n.memmove_v3_2 },
  %case { ptr @memcpy_v3_3, i64 3, i32 0, i32 1, ptr @n.memcpy_v3_3 },
  %case { ptr @memmove_v3_3, i64 3, i32 1, i32 1, ptr @n.memmove_v3_3 },
  %case { ptr @memcpy_v3_4, i64 4, i32 0, i32 1, ptr @n.memcpy_v3_4 },
  %case { ptr @memmove_v3_4, i64 4, i32 1, i32 1, ptr @n.memmove_v3_4 },
  %case { ptr @memcpy_v3_5, i64 5, i32 0, i32 1, ptr @n.memcpy_v3_5 },
  %case { ptr @memmove_v3_5, i64 5, i32 1, i32 1, ptr @n.memmove_v3_5 },
  %case { ptr @memcpy_v3_6, i64 6, i32 0, i32 1, ptr @n.memcpy_v3_6 },
  %case { ptr @memmove_v3_6, i64 6, i32 1, i32 1, ptr @n.memmove_v3_6 },
  %case { ptr @memcpy_v3_7, i64 7, i32 0, i32 1, ptr @n.memcpy_v3_7 },
  %case { ptr @memmove_v3_7, i64 7, i32 1, i32 1, ptr @n.memmove_v3_7 },
  %case { ptr @memcpy_v3_8, i64 8, i32 0, i32 1, ptr @n.memcpy_v3_8 },
  %case { ptr @memmove_v3_8, i64 8, i32 1, i32 1, ptr @n.memmove_v3_8 },
  %case { ptr @memcpy_v3_9, i64 9, i32 0, i32 1, ptr @n.memcpy_v3_9 },
  %case { ptr @memmove_v3_9, i64 9, i32 1, i32 1, ptr @n.memmove_v3_9 },
  %case { ptr @memcpy_v3_10, i64 10, i32 0, i32 1, ptr @n.memcpy_v3_10 },
  %case { ptr @memmove_v3_10, i64 10, i32 1, i32 1, ptr @n.memmove_v3_10 },
  %case { ptr @memcpy_v3_11, i64 11, i32 0, i32 1, ptr @n.memcpy_v3_11 },
  %case { ptr @memmove_v3_11, i64 11, i32 1, i32 1, ptr @n.memmove_v3_11 },
  %case { ptr @memcpy_v3_12, i64 12, i32 0, i32 1, ptr @n.memcpy_v3_12 },
  %case { ptr @memmove_v3_12, i64 12, i32 1, i32 1, ptr @n.memmove_v3_12 },
  %case { ptr @memcpy_v3_13, i64 13, i32 0, i32 1, ptr @n.memcpy_v3_13 },
  %case { ptr @memmove_v3_13, i64 13, i32 1, i32 1, ptr @n.memmove_v3_13 },
  %case { ptr @memcpy_v3_14, i64 14, i32 0, i32 1, ptr @n.memcpy_v3_14 },
  %case { ptr @memmove_v3_14, i64 14, i32 1, i32 1, ptr @n.memmove_v3_14 },
  %case { ptr @memcpy_v3_15, i64 15, i32 0, i32 1, ptr @n.memcpy_v3_15 },
  %case { ptr @memmove_v3_15, i64 15, i32 1, i32 1, ptr @n.memmove_v3_15 },
  %case { ptr @memcpy_v3_16, i64 16, i32 0, i32 1, ptr @n.memcpy_v3_16 },
  %case { ptr @memmove_v3_16, i64 16, i32 1, i32 1, ptr @n.memmove_v3_16 },
  %case { ptr @memcpy_v3_17, i64 17, i32 0, i32 1, ptr @n.memcpy_v3_17 },
  %case { ptr @memmove_v3_17, i64 17, i32 1, i32 1, ptr @n.memmove_v3_17 },
  %case { ptr @memcpy_v3_18, i64 18, i32 0, i32 1, ptr @n.memcpy_v3_18 },
  %case { ptr @memmove_v3_18, i64 18, i32 1, i32 1, ptr @n.memmove_v3_18 },
  %case { ptr @memcpy_v3_19, i64 19, i32 0, i32 1, ptr @n.memcpy_v3_19 },
  %case { ptr @memmove_v3_19, i64 19, i32 1, i32 1, ptr @n.memmove_v3_19 },
  %case { ptr @memcpy_v3_20, i64 20, i32 0, i32 1, ptr @n.memcpy_v3_20 },
  %case { ptr @memmove_v3_20, i64 20, i32 1, i32 1, ptr @n.memmove_v3_20 },
  %case { ptr @memcpy_v3_21, i64 21, i32 0, i32 1, ptr @n.memcpy_v3_21 },
  %case { ptr @memmove_v3_21, i64 21, i32 1, i32 1, ptr @n.memmove_v3_21 },
  %case { ptr @memcpy_v3_22, i64 22, i32 0, i32 1, ptr @n.memcpy_v3_22 },
  %case { ptr @memmove_v3_22, i64 22, i32 1, i32 1, ptr @n.memmove_v3_22 },
  %case { ptr @memcpy_v3_23, i64 23, i32 0, i32 1, ptr @n.memcpy_v3_23 },
  %case { ptr @memmove_v3_23, i64 23, i32 1, i32 1, ptr @n.memmove_v3_23 },
  %case { ptr @memcpy_v3_24, i64 24, i32 0, i32 1, ptr @n.memcpy_v3_24 },
  %case { ptr @memmove_v3_24, i64 24, i32 1, i32 1, ptr @n.memmove_v3_24 },
  %case { ptr @memcpy_v3_25, i64 25, i32 0, i32 1, ptr @n.memcpy_v3_25 },
  %case { ptr @memmove_v3_25, i64 25, i32 1, i32 1, ptr @n.memmove_v3_25 },
  %case { ptr @memcpy_v3_26, i64 26, i32 0, i32 1, ptr @n.memcpy_v3_26 },
  %case { ptr @memmove_v3_26, i64 26, i32 1, i32 1, ptr @n.memmove_v3_26 },
  %case { ptr @memcpy_v3_27, i64 27, i32 0, i32 1, ptr @n.memcpy_v3_27 },
  %case { ptr @memmove_v3_27, i64 27, i32 1, i32 1, ptr @n.memmove_v3_27 },
  %case { ptr @memcpy_v3_28, i64 28, i32 0, i32 1, ptr @n.memcpy_v3_28 },
  %case { ptr @memmove_v3_28, i64 28, i32 1, i32 1, ptr @n.memmove_v3_28 },
  %case { ptr @memcpy_v3_29, i64 29, i32 0, i32 1, ptr @n.memcpy_v3_29 },
  %case { ptr @memmove_v3_29, i64 29, i32 1, i32 1, ptr @n.memmove_v3_29 },
  %case { ptr @memcpy_v3_30, i64 30, i32 0, i32 1, ptr @n.memcpy_v3_30 },
  %case { ptr @memmove_v3_30, i64 30, i32 1, i32 1, ptr @n.memmove_v3_30 },
  %case { ptr @memcpy_v3_31, i64 31, i32 0, i32 1, ptr @n.memcpy_v3_31 },
  %case { ptr @memmove_v3_31, i64 31, i32 1, i32 1, ptr @n.memmove_v3_31 },
  %case { ptr @memcpy_v3_32, i64 32, i32 0, i32 1, ptr @n.memcpy_v3_32 },
  %case { ptr @memmove_v3_32, i64 32, i32 1, i32 1, ptr @n.memmove_v3_32 },
  %case { ptr @memcpy_v3_33, i64 33, i32 0, i32 1, ptr @n.memcpy_v3_33 },
  %case { ptr @memmove_v3_33, i64 33, i32 1, i32 1, ptr @n.memmove_v3_33 },
  %case { ptr @memcpy_v3_34, i64 34, i32 0, i32 1, ptr @n.memcpy_v3_34 },
  %case { ptr @memmove_v3_34, i64 34, i32 1, i32 1, ptr @n.memmove_v3_34 },
  %case { ptr @memcpy_v3_47, i64 47, i32 0, i32 1, ptr @n.memcpy_v3_47 },
  %case { ptr @memmove_v3_47, i64 47, i32 1, i32 1, ptr @n.memmove_v3_47 },
  %case { ptr @memcpy_v3_48, i64 48, i32 0, i32 1, ptr @n.memcpy_v3_48 },
  %case { ptr @memmove_v3_48, i64 48, i32 1, i32 1, ptr @n.memmove_v3_48 },
  %case { ptr @memcpy_v3_49, i64 49, i32 0, i32 1, ptr @n.memcpy_v3_49 },
  %case { ptr @memmove_v3_49, i64 49, i32 1, i32 1, ptr @n.memmove_v3_49 },
  %case { ptr @memcpy_v3_63, i64 63, i32 0, i32 1, ptr @n.memcpy_v3_63 },
  %case { ptr @memmove_v3_63, i64 63, i32 1, i32 1, ptr @n.memmove_v3_63 },
  %case { ptr @memcpy_v3_64, i64 64, i32 0, i32 1, ptr @n.memcpy_v3_64 },
  %case { ptr @memmove_v3_64, i64 64, i32 1, i32 1, ptr @n.memmove_v3_64 },
  %case { ptr @memcpy_v3_65, i64 65, i32 0, i32 1, ptr @n.memcpy_v3_65 },
  %case { ptr @memmove_v3_65, i64 65, i32 1, i32 1, ptr @n.memmove_v3_65 },
  %case { ptr @memcpy_v3_80, i64 80, i32 0, i32 1, ptr @n.memcpy_v3_80 },
  %case { ptr @memmove_v3_80, i64 80, i32 1, i32 1, ptr @n.memmove_v3_80 },
  %case { ptr @memcpy_v3_96, i64 96, i32 0, i32 1, ptr @n.memcpy_v3_96 },
  %case { ptr @memmove_v3_96, i64 96, i32 1, i32 1, ptr @n.memmove_v3_96 },
  %case { ptr @memcpy_v3_100, i64 100, i32 0, i32 1, ptr @n.memcpy_v3_100 },
  %case { ptr @memmove_v3_100, i64 100, i32 1, i32 1, ptr @n.memmove_v3_100 },
  %case { ptr @memcpy_v3_128, i64 128, i32 0, i32 1, ptr @n.memcpy_v3_128 },
  %case { ptr @memmove_v3_128, i64 128, i32 1, i32 1, ptr @n.memmove_v3_128 },
  %case { ptr @memcpy_v3_129, i64 129, i32 0, i32 1, ptr @n.memcpy_v3_129 },
  %case { ptr @memmove_v3_129, i64 129, i32 1, i32 1, ptr @n.memmove_v3_129 },
  %case { ptr @memcpy_v3_136, i64 136, i32 0, i32 1, ptr @n.memcpy_v3_136 },
  %case { ptr @memmove_v3_136, i64 136, i32 1, i32 1, ptr @n.memmove_v3_136 },
  %case { ptr @memcpy_v3_200, i64 200, i32 0, i32 1, ptr @n.memcpy_v3_200 },
  %case { ptr @memmove_v3_200, i64 200, i32 1, i32 1, ptr @n.memmove_v3_200 },
  %case { ptr @memcpy_v3_224, i64 224, i32 0, i32 1, ptr @n.memcpy_v3_224 },
  %case { ptr @memmove_v3_224, i64 224, i32 1, i32 1, ptr @n.memmove_v3_224 },
  %case { ptr @memcpy_v3_256, i64 256, i32 0, i32 1, ptr @n.memcpy_v3_256 },
  %case { ptr @memmove_v3_256, i64 256, i32 1, i32 1, ptr @n.memmove_v3_256 },
  %case { ptr @memset_v3_1, i64 1, i32 2, i32 1, ptr @n.memset_v3_1 },
  %case { ptr @memset_v3_2, i64 2, i32 2, i32 1, ptr @n.memset_v3_2 },
  %case { ptr @memset_v3_3, i64 3, i32 2, i32 1, ptr @n.memset_v3_3 },
  %case { ptr @memset_v3_4, i64 4, i32 2, i32 1, ptr @n.memset_v3_4 },
  %case { ptr @memset_v3_5, i64 5, i32 2, i32 1, ptr @n.memset_v3_5 },
  %case { ptr @memset_v3_6, i64 6, i32 2, i32 1, ptr @n.memset_v3_6 },
  %case { ptr @memset_v3_7, i64 7, i32 2, i32 1, ptr @n.memset_v3_7 },
  %case { ptr @memset_v3_8, i64 8, i32 2, i32 1, ptr @n.memset_v3_8 },
  %case { ptr @memset_v3_9, i64 9, i32 2, i32 1, ptr @n.memset_v3_9 },
  %case { ptr @memset_v3_10, i64 10, i32 2, i32 1, ptr @n.memset_v3_10 },
  %case { ptr @memset_v3_11, i64 11, i32 2, i32 1, ptr @n.memset_v3_11 },
  %case { ptr @memset_v3_12, i64 12, i32 2, i32 1, ptr @n.memset_v3_12 },
  %case { ptr @memset_v3_13, i64 13, i32 2, i32 1, ptr @n.memset_v3_13 },
  %case { ptr @memset_v3_14, i64 14, i32 2, i32 1, ptr @n.memset_v3_14 },
  %case { ptr @memset_v3_15, i64 15, i32 2, i32 1, ptr @n.memset_v3_15 },
  %case { ptr @memset_v3_16, i64 16, i32 2, i32 1, ptr @n.memset_v3_16 },
  %case { ptr @memset_v3_17, i64 17, i32 2, i32 1, ptr @n.memset_v3_17 },
  %case { ptr @memset_v3_18, i64 18, i32 2, i32 1, ptr @n.memset_v3_18 },
  %case { ptr @memset_v3_19, i64 19, i32 2, i32 1, ptr @n.memset_v3_19 },
  %case { ptr @memset_v3_20, i64 20, i32 2, i32 1, ptr @n.memset_v3_20 },
  %case { ptr @memset_v3_21, i64 21, i32 2, i32 1, ptr @n.memset_v3_21 },
  %case { ptr @memset_v3_22, i64 22, i32 2, i32 1, ptr @n.memset_v3_22 },
  %case { ptr @memset_v3_23, i64 23, i32 2, i32 1, ptr @n.memset_v3_23 },
  %case { ptr @memset_v3_24, i64 24, i32 2, i32 1, ptr @n.memset_v3_24 },
  %case { ptr @memset_v3_25, i64 25, i32 2, i32 1, ptr @n.memset_v3_25 },
  %case { ptr @memset_v3_26, i64 26, i32 2, i32 1, ptr @n.memset_v3_26 },
  %case { ptr @memset_v3_27, i64 27, i32 2, i32 1, ptr @n.memset_v3_27 },
  %case { ptr @memset_v3_28, i64 28, i32 2, i32 1, ptr @n.memset_v3_28 },
  %case { ptr @memset_v3_29, i64 29, i32 2, i32 1, ptr @n.memset_v3_29 },
  %case { ptr @memset_v3_30, i64 30, i32 2, i32 1, ptr @n.memset_v3_30 },
  %case { ptr @memset_v3_31, i64 31, i32 2, i32 1, ptr @n.memset_v3_31 },
  %case { ptr @memset_v3_32, i64 32, i32 2, i32 1, ptr @n.memset_v3_32 },
  %case { ptr @memset_v3_33, i64 33, i32 2, i32 1, ptr @n.memset_v3_33 },
  %case { ptr @memset_v3_34, i64 34, i32 2, i32 1, ptr @n.memset_v3_34 },
  %case { ptr @memset_v3_47, i64 47, i32 2, i32 1, ptr @n.memset_v3_47 },
  %case { ptr @memset_v3_48, i64 48, i32 2, i32 1, ptr @n.memset_v3_48 },
  %case { ptr @memset_v3_49, i64 49, i32 2, i32 1, ptr @n.memset_v3_49 },
  %case { ptr @memset_v3_63, i64 63, i32 2, i32 1, ptr @n.memset_v3_63 },
  %case { ptr @memset_v3_64, i64 64, i32 2, i32 1, ptr @n.memset_v3_64 },
  %case { ptr @memset_v3_65, i64 65, i32 2, i32 1, ptr @n.memset_v3_65 },
  %case { ptr @memset_v3_80, i64 80, i32 2, i32 1, ptr @n.memset_v3_80 },
  %case { ptr @memset_v3_96, i64 96, i32 2, i32 1, ptr @n.memset_v3_96 },
  %case { ptr @memset_v3_100, i64 100, i32 2, i32 1, ptr @n.memset_v3_100 },
  %case { ptr @memset_v3_128, i64 128, i32 2, i32 1, ptr @n.memset_v3_128 },
  %case { ptr @memset_v3_129, i64 129, i32 2, i32 1, ptr @n.memset_v3_129 },
  %case { ptr @memset_v3_136, i64 136, i32 2, i32 1, ptr @n.memset_v3_136 },
  %case { ptr @memset_v3_200, i64 200, i32 2, i32 1, ptr @n.memset_v3_200 },
  %case { ptr @memset_v3_224, i64 224, i32 2, i32 1, ptr @n.memset_v3_224 },
  %case { ptr @memset_v3_256, i64 256, i32 2, i32 1, ptr @n.memset_v3_256 },
  %case { ptr @memset_v3_300, i64 300, i32 2, i32 1, ptr @n.memset_v3_300 },
  %case { ptr @memset_v3_400, i64 400, i32 2, i32 1, ptr @n.memset_v3_400 },
  %case { ptr @memset_v3_511, i64 511, i32 2, i32 1, ptr @n.memset_v3_511 },
  %case { ptr @memset_v3_512, i64 512, i32 2, i32 1, ptr @n.memset_v3_512 },
  %case { ptr @memset_a5_v3_7, i64 7, i32 3, i32 1, ptr @n.memset_a5_v3_7 },
  %case { ptr @memset_zero_v3_7, i64 7, i32 4, i32 1, ptr @n.memset_zero_v3_7 },
  %case { ptr @memset_a5_v3_31, i64 31, i32 3, i32 1, ptr @n.memset_a5_v3_31 },
  %case { ptr @memset_zero_v3_31, i64 31, i32 4, i32 1, ptr @n.memset_zero_v3_31 },
  %case { ptr @memset_a5_v3_80, i64 80, i32 3, i32 1, ptr @n.memset_a5_v3_80 },
  %case { ptr @memset_zero_v3_80, i64 80, i32 4, i32 1, ptr @n.memset_zero_v3_80 },
  %case { ptr @memset_a5_v3_136, i64 136, i32 3, i32 1, ptr @n.memset_a5_v3_136 },
  %case { ptr @memset_zero_v3_136, i64 136, i32 4, i32 1, ptr @n.memset_zero_v3_136 },
  %case { ptr @memset_a5_v3_400, i64 400, i32 3, i32 1, ptr @n.memset_a5_v3_400 },
  %case { ptr @memset_zero_v3_400, i64 400, i32 4, i32 1, ptr @n.memset_zero_v3_400 },
  %case { ptr @memcpy_inline_100, i64 100, i32 0, i32 1, ptr @n.memcpy_inline_100 },
  %case { ptr @memset_inline_100, i64 100, i32 2, i32 1, ptr @n.memset_inline_100 },
  %case { ptr @memcpy_inline_300, i64 300, i32 0, i32 1, ptr @n.memcpy_inline_300 },
  %case { ptr @memset_inline_300, i64 300, i32 2, i32 1, ptr @n.memset_inline_300 },
  %case { ptr @memcpy_inline_1000, i64 1000, i32 0, i32 1, ptr @n.memcpy_inline_1000 },
  %case { ptr @memset_inline_1000, i64 1000, i32 2, i32 1, ptr @n.memset_inline_1000 }
]

define internal void @reset() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %x = mul i64 %i, 167
  %y = add i64 %x, 29
  %b = trunc i64 %y to i8
  %p = getelementptr i8, ptr @mine, i64 %i
  store i8 %b, ptr %p
  %q = getelementptr i8, ptr @theirs, i64 %i
  store i8 %b, ptr %q
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 4096
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; One call of the case's function at `destination` and `source` offsets
; of @mine, and of the C library's at the same offsets of @theirs.
define internal void @trial(ptr %case, i64 %destination, i64 %source, i8 %fill) {
entry:
  call void @reset()
  %fp = getelementptr %case, ptr %case, i64 0, i32 0
  %f = load ptr, ptr %fp
  %np = getelementptr %case, ptr %case, i64 0, i32 1
  %n = load i64, ptr %np
  %kp = getelementptr %case, ptr %case, i64 0, i32 2
  %kind = load i32, ptr %kp
  %namep = getelementptr %case, ptr %case, i64 0, i32 4
  %name = load ptr, ptr %namep
  %md = getelementptr i8, ptr @mine, i64 %destination
  %ms = getelementptr i8, ptr @mine, i64 %source
  %td = getelementptr i8, ptr @theirs, i64 %destination
  %ts = getelementptr i8, ptr @theirs, i64 %source
  call void %f(ptr %md, ptr %ms, i8 %fill)
  %is.set = icmp uge i32 %kind, 2
  br i1 %is.set, label %set, label %copy
copy:
  %is.move = icmp eq i32 %kind, 1
  br i1 %is.move, label %move, label %plain
plain:
  %r1 = call ptr @memcpy(ptr %td, ptr %ts, i64 %n)
  br label %compare
move:
  %r2 = call ptr @memmove(ptr %td, ptr %ts, i64 %n)
  br label %compare
set:
  %is.a5 = icmp eq i32 %kind, 3
  %is.zero = icmp eq i32 %kind, 4
  %f32 = zext i8 %fill to i32
  %c1 = select i1 %is.a5, i32 165, i32 %f32
  %c2 = select i1 %is.zero, i32 0, i32 %c1
  %r3 = call ptr @memset(ptr %td, i32 %c2, i64 %n)
  br label %compare
compare:
  %size = add i64 4096, 0
  %d = call i32 @memcmp(ptr @mine, ptr @theirs, i64 %size)
  %ok = icmp eq i32 %d, 0
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done
done:
  ret void
}

define internal void @run(ptr %case) {
entry:
  %np = getelementptr %case, ptr %case, i64 0, i32 1
  %n = load i64, ptr %np
  %kp = getelementptr %case, ptr %case, i64 0, i32 2
  %kind = load i32, ptr %kp
  %is.move = icmp eq i32 %kind, 1
  %is.set = icmp uge i32 %kind, 2
  br i1 %is.move, label %moves, label %others
moves:
  %s = phi i64 [ 0, %entry ], [ %s.next, %moves ]
  %sp = getelementptr i64, ptr @shifts, i64 %s
  %raw = load i64, ptr %sp
  %is.size = icmp eq i64 %raw, 1000000
  %is.minus = icmp eq i64 %raw, -1000000
  %minus = sub i64 0, %n
  %t1 = select i1 %is.size, i64 %n, i64 %raw
  %shift = select i1 %is.minus, i64 %minus, i64 %t1
  %destination = add i64 1024, %shift
  call void @trial(ptr %case, i64 %destination, i64 1024, i8 0)
  %s.next = add i64 %s, 1
  %s.done = icmp eq i64 %s.next, 9
  br i1 %s.done, label %exit, label %moves
others:
  br i1 %is.set, label %sets, label %copies
copies:
  call void @trial(ptr %case, i64 64, i64 1100, i8 0)
  call void @trial(ptr %case, i64 3, i64 1201, i8 0)
  call void @trial(ptr %case, i64 1029, i64 18, i8 0)
  br label %exit
sets:
  %fi = phi i64 [ 0, %others ], [ %fi.next, %sets ]
  %fp = getelementptr i8, ptr @fills, i64 %fi
  %fill = load i8, ptr %fp
  call void @trial(ptr %case, i64 64, i64 0, i8 %fill)
  call void @trial(ptr %case, i64 1027, i64 0, i8 %fill)
  %fi.next = add i64 %fi, 1
  %fi.done = icmp eq i64 %fi.next, 4
  br i1 %fi.done, label %exit, label %sets
exit:
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %has = icmp sgt i32 %argc, 1
  br i1 %has, label %argument, label %start
argument:
  %ap = getelementptr ptr, ptr %argv, i64 1
  %arg = load ptr, ptr %ap
  %c = call i32 @strcmp(ptr %arg, ptr @s.v3)
  %is = icmp eq i32 %c, 0
  %l = zext i1 %is to i32
  br label %start
start:
  %level = phi i32 [ 0, %entry ], [ %l, %argument ]
  br label %loop
loop:
  %i = phi i64 [ 0, %start ], [ %i.next, %loop.next ]
  %case = getelementptr %case, ptr @cases, i64 %i
  %needp = getelementptr %case, ptr %case, i64 0, i32 3
  %need = load i32, ptr %needp
  %runs = icmp sle i32 %need, %level
  br i1 %runs, label %go, label %loop.next
go:
  call void @run(ptr %case)
  br label %loop.next
loop.next:
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, 328
  br i1 %i.done, label %end, label %loop
end:
  %f = load i32, ptr @failures
  ret i32 %f
}
