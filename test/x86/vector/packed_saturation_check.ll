target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@sadd_sat_16i8_0_a = private constant [16 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@sadd_sat_16i8_0_b = private constant [16 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@sadd_sat_16i8_0_expected = private constant [16 x i8] [i8 127, i8 129, i8 254, i8 1, i8 128, i8 126, i8 22, i8 22, i8 128, i8 127, i8 0, i8 0, i8 0, i8 127, i8 130, i8 2]
@sadd_sat_16i8_0_name = private constant [16 x i8] c"sadd_sat_16i8_0\00"
declare void @sadd_sat_16i8_0(ptr, ptr, ptr)
@ssub_sat_16i8_0_a = private constant [16 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@ssub_sat_16i8_0_b = private constant [16 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@ssub_sat_16i8_0_expected = private constant [16 x i8] [i8 126, i8 128, i8 0, i8 255, i8 129, i8 127, i8 12, i8 244, i8 0, i8 0, i8 0, i8 254, i8 2, i8 125, i8 128, i8 0]
@ssub_sat_16i8_0_name = private constant [16 x i8] c"ssub_sat_16i8_0\00"
declare void @ssub_sat_16i8_0(ptr, ptr, ptr)
@uadd_sat_16i8_0_a = private constant [16 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@uadd_sat_16i8_0_b = private constant [16 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@uadd_sat_16i8_0_expected = private constant [16 x i8] [i8 128, i8 129, i8 255, i8 1, i8 255, i8 255, i8 22, i8 22, i8 255, i8 254, i8 0, i8 255, i8 255, i8 127, i8 130, i8 2]
@uadd_sat_16i8_0_name = private constant [16 x i8] c"uadd_sat_16i8_0\00"
declare void @uadd_sat_16i8_0(ptr, ptr, ptr)
@usub_sat_16i8_0_a = private constant [16 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@usub_sat_16i8_0_b = private constant [16 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@usub_sat_16i8_0_expected = private constant [16 x i8] [i8 126, i8 127, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 254, i8 0, i8 125, i8 128, i8 0]
@usub_sat_16i8_0_name = private constant [16 x i8] c"usub_sat_16i8_0\00"
declare void @usub_sat_16i8_0(ptr, ptr, ptr)
@sadd_sat_8i16_0_a = private constant [8 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5]
@sadd_sat_8i16_0_b = private constant [8 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17]
@sadd_sat_8i16_0_expected = private constant [8 x i16] [i16 32767, i16 32769, i16 65534, i16 1, i16 32768, i16 32766, i16 22, i16 22]
@sadd_sat_8i16_0_name = private constant [16 x i8] c"sadd_sat_8i16_0\00"
declare void @sadd_sat_8i16_0(ptr, ptr, ptr)
@ssub_sat_8i16_0_a = private constant [8 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5]
@ssub_sat_8i16_0_b = private constant [8 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17]
@ssub_sat_8i16_0_expected = private constant [8 x i16] [i16 32766, i16 32768, i16 0, i16 65535, i16 32769, i16 32767, i16 12, i16 65524]
@ssub_sat_8i16_0_name = private constant [16 x i8] c"ssub_sat_8i16_0\00"
declare void @ssub_sat_8i16_0(ptr, ptr, ptr)
@uadd_sat_8i16_0_a = private constant [8 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5]
@uadd_sat_8i16_0_b = private constant [8 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17]
@uadd_sat_8i16_0_expected = private constant [8 x i16] [i16 32768, i16 32769, i16 65535, i16 1, i16 65535, i16 65535, i16 22, i16 22]
@uadd_sat_8i16_0_name = private constant [16 x i8] c"uadd_sat_8i16_0\00"
declare void @uadd_sat_8i16_0(ptr, ptr, ptr)
@usub_sat_8i16_0_a = private constant [8 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5]
@usub_sat_8i16_0_b = private constant [8 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17]
@usub_sat_8i16_0_expected = private constant [8 x i16] [i16 32766, i16 32767, i16 0, i16 0, i16 0, i16 0, i16 12, i16 0]
@usub_sat_8i16_0_name = private constant [16 x i8] c"usub_sat_8i16_0\00"
declare void @usub_sat_8i16_0(ptr, ptr, ptr)
@sadd_sat_16i8_1_a = private constant [16 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@sadd_sat_16i8_1_b = private constant [16 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@sadd_sat_16i8_1_expected = private constant [16 x i8] [i8 127, i8 129, i8 254, i8 1, i8 128, i8 126, i8 22, i8 22, i8 128, i8 127, i8 0, i8 0, i8 0, i8 127, i8 130, i8 2]
@sadd_sat_16i8_1_name = private constant [16 x i8] c"sadd_sat_16i8_1\00"
declare void @sadd_sat_16i8_1(ptr, ptr, ptr)
@ssub_sat_16i8_1_a = private constant [16 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@ssub_sat_16i8_1_b = private constant [16 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@ssub_sat_16i8_1_expected = private constant [16 x i8] [i8 126, i8 128, i8 0, i8 255, i8 129, i8 127, i8 12, i8 244, i8 0, i8 0, i8 0, i8 254, i8 2, i8 125, i8 128, i8 0]
@ssub_sat_16i8_1_name = private constant [16 x i8] c"ssub_sat_16i8_1\00"
declare void @ssub_sat_16i8_1(ptr, ptr, ptr)
@uadd_sat_16i8_1_a = private constant [16 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@uadd_sat_16i8_1_b = private constant [16 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@uadd_sat_16i8_1_expected = private constant [16 x i8] [i8 128, i8 129, i8 255, i8 1, i8 255, i8 255, i8 22, i8 22, i8 255, i8 254, i8 0, i8 255, i8 255, i8 127, i8 130, i8 2]
@uadd_sat_16i8_1_name = private constant [16 x i8] c"uadd_sat_16i8_1\00"
declare void @uadd_sat_16i8_1(ptr, ptr, ptr)
@usub_sat_16i8_1_a = private constant [16 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@usub_sat_16i8_1_b = private constant [16 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@usub_sat_16i8_1_expected = private constant [16 x i8] [i8 126, i8 127, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 254, i8 0, i8 125, i8 128, i8 0]
@usub_sat_16i8_1_name = private constant [16 x i8] c"usub_sat_16i8_1\00"
declare void @usub_sat_16i8_1(ptr, ptr, ptr)
@sadd_sat_8i16_1_a = private constant [8 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5]
@sadd_sat_8i16_1_b = private constant [8 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17]
@sadd_sat_8i16_1_expected = private constant [8 x i16] [i16 32767, i16 32769, i16 65534, i16 1, i16 32768, i16 32766, i16 22, i16 22]
@sadd_sat_8i16_1_name = private constant [16 x i8] c"sadd_sat_8i16_1\00"
declare void @sadd_sat_8i16_1(ptr, ptr, ptr)
@ssub_sat_8i16_1_a = private constant [8 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5]
@ssub_sat_8i16_1_b = private constant [8 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17]
@ssub_sat_8i16_1_expected = private constant [8 x i16] [i16 32766, i16 32768, i16 0, i16 65535, i16 32769, i16 32767, i16 12, i16 65524]
@ssub_sat_8i16_1_name = private constant [16 x i8] c"ssub_sat_8i16_1\00"
declare void @ssub_sat_8i16_1(ptr, ptr, ptr)
@uadd_sat_8i16_1_a = private constant [8 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5]
@uadd_sat_8i16_1_b = private constant [8 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17]
@uadd_sat_8i16_1_expected = private constant [8 x i16] [i16 32768, i16 32769, i16 65535, i16 1, i16 65535, i16 65535, i16 22, i16 22]
@uadd_sat_8i16_1_name = private constant [16 x i8] c"uadd_sat_8i16_1\00"
declare void @uadd_sat_8i16_1(ptr, ptr, ptr)
@usub_sat_8i16_1_a = private constant [8 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5]
@usub_sat_8i16_1_b = private constant [8 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17]
@usub_sat_8i16_1_expected = private constant [8 x i16] [i16 32766, i16 32767, i16 0, i16 0, i16 0, i16 0, i16 12, i16 0]
@usub_sat_8i16_1_name = private constant [16 x i8] c"usub_sat_8i16_1\00"
declare void @usub_sat_8i16_1(ptr, ptr, ptr)
@sadd_sat_32i8_1_a = private constant [32 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@sadd_sat_32i8_1_b = private constant [32 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@sadd_sat_32i8_1_expected = private constant [32 x i8] [i8 127, i8 129, i8 254, i8 1, i8 128, i8 126, i8 22, i8 22, i8 128, i8 127, i8 0, i8 0, i8 0, i8 127, i8 130, i8 2, i8 127, i8 129, i8 254, i8 1, i8 128, i8 126, i8 22, i8 22, i8 128, i8 127, i8 0, i8 0, i8 0, i8 127, i8 130, i8 2]
@sadd_sat_32i8_1_name = private constant [16 x i8] c"sadd_sat_32i8_1\00"
declare void @sadd_sat_32i8_1(ptr, ptr, ptr)
@ssub_sat_32i8_1_a = private constant [32 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@ssub_sat_32i8_1_b = private constant [32 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@ssub_sat_32i8_1_expected = private constant [32 x i8] [i8 126, i8 128, i8 0, i8 255, i8 129, i8 127, i8 12, i8 244, i8 0, i8 0, i8 0, i8 254, i8 2, i8 125, i8 128, i8 0, i8 126, i8 128, i8 0, i8 255, i8 129, i8 127, i8 12, i8 244, i8 0, i8 0, i8 0, i8 254, i8 2, i8 125, i8 128, i8 0]
@ssub_sat_32i8_1_name = private constant [16 x i8] c"ssub_sat_32i8_1\00"
declare void @ssub_sat_32i8_1(ptr, ptr, ptr)
@uadd_sat_32i8_1_a = private constant [32 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@uadd_sat_32i8_1_b = private constant [32 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@uadd_sat_32i8_1_expected = private constant [32 x i8] [i8 128, i8 129, i8 255, i8 1, i8 255, i8 255, i8 22, i8 22, i8 255, i8 254, i8 0, i8 255, i8 255, i8 127, i8 130, i8 2, i8 128, i8 129, i8 255, i8 1, i8 255, i8 255, i8 22, i8 22, i8 255, i8 254, i8 0, i8 255, i8 255, i8 127, i8 130, i8 2]
@uadd_sat_32i8_1_name = private constant [16 x i8] c"uadd_sat_32i8_1\00"
declare void @uadd_sat_32i8_1(ptr, ptr, ptr)
@usub_sat_32i8_1_a = private constant [32 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@usub_sat_32i8_1_b = private constant [32 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@usub_sat_32i8_1_expected = private constant [32 x i8] [i8 126, i8 127, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 254, i8 0, i8 125, i8 128, i8 0, i8 126, i8 127, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 254, i8 0, i8 125, i8 128, i8 0]
@usub_sat_32i8_1_name = private constant [16 x i8] c"usub_sat_32i8_1\00"
declare void @usub_sat_32i8_1(ptr, ptr, ptr)
@sadd_sat_16i16_1_a = private constant [16 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5, i16 32768, i16 32767, i16 0, i16 65535, i16 1, i16 32766, i16 32769, i16 1]
@sadd_sat_16i16_1_b = private constant [16 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17, i16 32768, i16 32767, i16 0, i16 1, i16 65535, i16 1, i16 1, i16 1]
@sadd_sat_16i16_1_expected = private constant [16 x i16] [i16 32767, i16 32769, i16 65534, i16 1, i16 32768, i16 32766, i16 22, i16 22, i16 32768, i16 32767, i16 0, i16 0, i16 0, i16 32767, i16 32770, i16 2]
@sadd_sat_16i16_1_name = private constant [17 x i8] c"sadd_sat_16i16_1\00"
declare void @sadd_sat_16i16_1(ptr, ptr, ptr)
@ssub_sat_16i16_1_a = private constant [16 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5, i16 32768, i16 32767, i16 0, i16 65535, i16 1, i16 32766, i16 32769, i16 1]
@ssub_sat_16i16_1_b = private constant [16 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17, i16 32768, i16 32767, i16 0, i16 1, i16 65535, i16 1, i16 1, i16 1]
@ssub_sat_16i16_1_expected = private constant [16 x i16] [i16 32766, i16 32768, i16 0, i16 65535, i16 32769, i16 32767, i16 12, i16 65524, i16 0, i16 0, i16 0, i16 65534, i16 2, i16 32765, i16 32768, i16 0]
@ssub_sat_16i16_1_name = private constant [17 x i8] c"ssub_sat_16i16_1\00"
declare void @ssub_sat_16i16_1(ptr, ptr, ptr)
@uadd_sat_16i16_1_a = private constant [16 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5, i16 32768, i16 32767, i16 0, i16 65535, i16 1, i16 32766, i16 32769, i16 1]
@uadd_sat_16i16_1_b = private constant [16 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17, i16 32768, i16 32767, i16 0, i16 1, i16 65535, i16 1, i16 1, i16 1]
@uadd_sat_16i16_1_expected = private constant [16 x i16] [i16 32768, i16 32769, i16 65535, i16 1, i16 65535, i16 65535, i16 22, i16 22, i16 65535, i16 65534, i16 0, i16 65535, i16 65535, i16 32767, i16 32770, i16 2]
@uadd_sat_16i16_1_name = private constant [17 x i8] c"uadd_sat_16i16_1\00"
declare void @uadd_sat_16i16_1(ptr, ptr, ptr)
@usub_sat_16i16_1_a = private constant [16 x i16] [i16 32767, i16 32768, i16 65535, i16 0, i16 32768, i16 32767, i16 17, i16 5, i16 32768, i16 32767, i16 0, i16 65535, i16 1, i16 32766, i16 32769, i16 1]
@usub_sat_16i16_1_b = private constant [16 x i16] [i16 1, i16 1, i16 65535, i16 1, i16 65535, i16 65535, i16 5, i16 17, i16 32768, i16 32767, i16 0, i16 1, i16 65535, i16 1, i16 1, i16 1]
@usub_sat_16i16_1_expected = private constant [16 x i16] [i16 32766, i16 32767, i16 0, i16 0, i16 0, i16 0, i16 12, i16 0, i16 0, i16 0, i16 0, i16 65534, i16 0, i16 32765, i16 32768, i16 0]
@usub_sat_16i16_1_name = private constant [17 x i8] c"usub_sat_16i16_1\00"
declare void @usub_sat_16i16_1(ptr, ptr, ptr)
@sadd_sat_3i16_0_a = private constant [3 x i16] [i16 32767, i16 32768, i16 65535]
@sadd_sat_3i16_0_b = private constant [3 x i16] [i16 1, i16 1, i16 65535]
@sadd_sat_3i16_0_expected = private constant [3 x i16] [i16 32767, i16 32769, i16 65534]
@sadd_sat_3i16_0_name = private constant [16 x i8] c"sadd_sat_3i16_0\00"
declare void @sadd_sat_3i16_0(ptr, ptr, ptr)
@ssub_sat_3i16_0_a = private constant [3 x i16] [i16 32767, i16 32768, i16 65535]
@ssub_sat_3i16_0_b = private constant [3 x i16] [i16 1, i16 1, i16 65535]
@ssub_sat_3i16_0_expected = private constant [3 x i16] [i16 32766, i16 32768, i16 0]
@ssub_sat_3i16_0_name = private constant [16 x i8] c"ssub_sat_3i16_0\00"
declare void @ssub_sat_3i16_0(ptr, ptr, ptr)
@uadd_sat_3i16_0_a = private constant [3 x i16] [i16 32767, i16 32768, i16 65535]
@uadd_sat_3i16_0_b = private constant [3 x i16] [i16 1, i16 1, i16 65535]
@uadd_sat_3i16_0_expected = private constant [3 x i16] [i16 32768, i16 32769, i16 65535]
@uadd_sat_3i16_0_name = private constant [16 x i8] c"uadd_sat_3i16_0\00"
declare void @uadd_sat_3i16_0(ptr, ptr, ptr)
@usub_sat_3i16_0_a = private constant [3 x i16] [i16 32767, i16 32768, i16 65535]
@usub_sat_3i16_0_b = private constant [3 x i16] [i16 1, i16 1, i16 65535]
@usub_sat_3i16_0_expected = private constant [3 x i16] [i16 32766, i16 32767, i16 0]
@usub_sat_3i16_0_name = private constant [16 x i8] c"usub_sat_3i16_0\00"
declare void @usub_sat_3i16_0(ptr, ptr, ptr)
@sadd_sat_64i8_1_a = private constant [64 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@sadd_sat_64i8_1_b = private constant [64 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@sadd_sat_64i8_1_expected = private constant [64 x i8] [i8 127, i8 129, i8 254, i8 1, i8 128, i8 126, i8 22, i8 22, i8 128, i8 127, i8 0, i8 0, i8 0, i8 127, i8 130, i8 2, i8 127, i8 129, i8 254, i8 1, i8 128, i8 126, i8 22, i8 22, i8 128, i8 127, i8 0, i8 0, i8 0, i8 127, i8 130, i8 2, i8 127, i8 129, i8 254, i8 1, i8 128, i8 126, i8 22, i8 22, i8 128, i8 127, i8 0, i8 0, i8 0, i8 127, i8 130, i8 2, i8 127, i8 129, i8 254, i8 1, i8 128, i8 126, i8 22, i8 22, i8 128, i8 127, i8 0, i8 0, i8 0, i8 127, i8 130, i8 2]
@sadd_sat_64i8_1_name = private constant [16 x i8] c"sadd_sat_64i8_1\00"
declare void @sadd_sat_64i8_1(ptr, ptr, ptr)
@ssub_sat_64i8_1_a = private constant [64 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@ssub_sat_64i8_1_b = private constant [64 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@ssub_sat_64i8_1_expected = private constant [64 x i8] [i8 126, i8 128, i8 0, i8 255, i8 129, i8 127, i8 12, i8 244, i8 0, i8 0, i8 0, i8 254, i8 2, i8 125, i8 128, i8 0, i8 126, i8 128, i8 0, i8 255, i8 129, i8 127, i8 12, i8 244, i8 0, i8 0, i8 0, i8 254, i8 2, i8 125, i8 128, i8 0, i8 126, i8 128, i8 0, i8 255, i8 129, i8 127, i8 12, i8 244, i8 0, i8 0, i8 0, i8 254, i8 2, i8 125, i8 128, i8 0, i8 126, i8 128, i8 0, i8 255, i8 129, i8 127, i8 12, i8 244, i8 0, i8 0, i8 0, i8 254, i8 2, i8 125, i8 128, i8 0]
@ssub_sat_64i8_1_name = private constant [16 x i8] c"ssub_sat_64i8_1\00"
declare void @ssub_sat_64i8_1(ptr, ptr, ptr)
@uadd_sat_64i8_1_a = private constant [64 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@uadd_sat_64i8_1_b = private constant [64 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@uadd_sat_64i8_1_expected = private constant [64 x i8] [i8 128, i8 129, i8 255, i8 1, i8 255, i8 255, i8 22, i8 22, i8 255, i8 254, i8 0, i8 255, i8 255, i8 127, i8 130, i8 2, i8 128, i8 129, i8 255, i8 1, i8 255, i8 255, i8 22, i8 22, i8 255, i8 254, i8 0, i8 255, i8 255, i8 127, i8 130, i8 2, i8 128, i8 129, i8 255, i8 1, i8 255, i8 255, i8 22, i8 22, i8 255, i8 254, i8 0, i8 255, i8 255, i8 127, i8 130, i8 2, i8 128, i8 129, i8 255, i8 1, i8 255, i8 255, i8 22, i8 22, i8 255, i8 254, i8 0, i8 255, i8 255, i8 127, i8 130, i8 2]
@uadd_sat_64i8_1_name = private constant [16 x i8] c"uadd_sat_64i8_1\00"
declare void @uadd_sat_64i8_1(ptr, ptr, ptr)
@usub_sat_64i8_1_a = private constant [64 x i8] [i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1, i8 127, i8 128, i8 255, i8 0, i8 128, i8 127, i8 17, i8 5, i8 128, i8 127, i8 0, i8 255, i8 1, i8 126, i8 129, i8 1]
@usub_sat_64i8_1_b = private constant [64 x i8] [i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1, i8 1, i8 1, i8 255, i8 1, i8 255, i8 255, i8 5, i8 17, i8 128, i8 127, i8 0, i8 1, i8 255, i8 1, i8 1, i8 1]
@usub_sat_64i8_1_expected = private constant [64 x i8] [i8 126, i8 127, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 254, i8 0, i8 125, i8 128, i8 0, i8 126, i8 127, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 254, i8 0, i8 125, i8 128, i8 0, i8 126, i8 127, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 254, i8 0, i8 125, i8 128, i8 0, i8 126, i8 127, i8 0, i8 0, i8 0, i8 0, i8 12, i8 0, i8 0, i8 0, i8 0, i8 254, i8 0, i8 125, i8 128, i8 0]
@usub_sat_64i8_1_name = private constant [16 x i8] c"usub_sat_64i8_1\00"
declare void @usub_sat_64i8_1(ptr, ptr, ptr)
@sadd_sat_4i32_0_a = private constant [4 x i32] [i32 2147483647, i32 2147483648, i32 4294967295, i32 0]
@sadd_sat_4i32_0_b = private constant [4 x i32] [i32 1, i32 1, i32 4294967295, i32 1]
@sadd_sat_4i32_0_expected = private constant [4 x i32] [i32 2147483647, i32 2147483649, i32 4294967294, i32 1]
@sadd_sat_4i32_0_name = private constant [16 x i8] c"sadd_sat_4i32_0\00"
declare void @sadd_sat_4i32_0(ptr, ptr, ptr)
@ssub_sat_4i32_0_a = private constant [4 x i32] [i32 2147483647, i32 2147483648, i32 4294967295, i32 0]
@ssub_sat_4i32_0_b = private constant [4 x i32] [i32 1, i32 1, i32 4294967295, i32 1]
@ssub_sat_4i32_0_expected = private constant [4 x i32] [i32 2147483646, i32 2147483648, i32 0, i32 4294967295]
@ssub_sat_4i32_0_name = private constant [16 x i8] c"ssub_sat_4i32_0\00"
declare void @ssub_sat_4i32_0(ptr, ptr, ptr)
@uadd_sat_4i32_0_a = private constant [4 x i32] [i32 2147483647, i32 2147483648, i32 4294967295, i32 0]
@uadd_sat_4i32_0_b = private constant [4 x i32] [i32 1, i32 1, i32 4294967295, i32 1]
@uadd_sat_4i32_0_expected = private constant [4 x i32] [i32 2147483648, i32 2147483649, i32 4294967295, i32 1]
@uadd_sat_4i32_0_name = private constant [16 x i8] c"uadd_sat_4i32_0\00"
declare void @uadd_sat_4i32_0(ptr, ptr, ptr)
@usub_sat_4i32_0_a = private constant [4 x i32] [i32 2147483647, i32 2147483648, i32 4294967295, i32 0]
@usub_sat_4i32_0_b = private constant [4 x i32] [i32 1, i32 1, i32 4294967295, i32 1]
@usub_sat_4i32_0_expected = private constant [4 x i32] [i32 2147483646, i32 2147483647, i32 0, i32 0]
@usub_sat_4i32_0_name = private constant [16 x i8] c"usub_sat_4i32_0\00"
declare void @usub_sat_4i32_0(ptr, ptr, ptr)

declare i32 @puts(ptr)

define i32 @check(ptr %actual, ptr %expected, i64 %size, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %match]
  %ap = getelementptr i8, ptr %actual, i64 %i
  %ep = getelementptr i8, ptr %expected, i64 %i
  %a = load i8, ptr %ap
  %e = load i8, ptr %ep
  %equal = icmp eq i8 %a, %e
  br i1 %equal, label %match, label %fail
match:
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %size
  br i1 %done, label %pass, label %loop
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %out = alloca [64 x i8], align 1
  call void @sadd_sat_16i8_0(ptr @sadd_sat_16i8_0_a, ptr @sadd_sat_16i8_0_b, ptr %out)
  %sadd_sat_16i8_0_error = call i32 @check(ptr %out, ptr @sadd_sat_16i8_0_expected, i64 16, ptr @sadd_sat_16i8_0_name)
  %sadd_sat_16i8_0_sum = add i32 0, %sadd_sat_16i8_0_error
  call void @ssub_sat_16i8_0(ptr @ssub_sat_16i8_0_a, ptr @ssub_sat_16i8_0_b, ptr %out)
  %ssub_sat_16i8_0_error = call i32 @check(ptr %out, ptr @ssub_sat_16i8_0_expected, i64 16, ptr @ssub_sat_16i8_0_name)
  %ssub_sat_16i8_0_sum = add i32 %sadd_sat_16i8_0_sum, %ssub_sat_16i8_0_error
  call void @uadd_sat_16i8_0(ptr @uadd_sat_16i8_0_a, ptr @uadd_sat_16i8_0_b, ptr %out)
  %uadd_sat_16i8_0_error = call i32 @check(ptr %out, ptr @uadd_sat_16i8_0_expected, i64 16, ptr @uadd_sat_16i8_0_name)
  %uadd_sat_16i8_0_sum = add i32 %ssub_sat_16i8_0_sum, %uadd_sat_16i8_0_error
  call void @usub_sat_16i8_0(ptr @usub_sat_16i8_0_a, ptr @usub_sat_16i8_0_b, ptr %out)
  %usub_sat_16i8_0_error = call i32 @check(ptr %out, ptr @usub_sat_16i8_0_expected, i64 16, ptr @usub_sat_16i8_0_name)
  %usub_sat_16i8_0_sum = add i32 %uadd_sat_16i8_0_sum, %usub_sat_16i8_0_error
  call void @sadd_sat_8i16_0(ptr @sadd_sat_8i16_0_a, ptr @sadd_sat_8i16_0_b, ptr %out)
  %sadd_sat_8i16_0_error = call i32 @check(ptr %out, ptr @sadd_sat_8i16_0_expected, i64 16, ptr @sadd_sat_8i16_0_name)
  %sadd_sat_8i16_0_sum = add i32 %usub_sat_16i8_0_sum, %sadd_sat_8i16_0_error
  call void @ssub_sat_8i16_0(ptr @ssub_sat_8i16_0_a, ptr @ssub_sat_8i16_0_b, ptr %out)
  %ssub_sat_8i16_0_error = call i32 @check(ptr %out, ptr @ssub_sat_8i16_0_expected, i64 16, ptr @ssub_sat_8i16_0_name)
  %ssub_sat_8i16_0_sum = add i32 %sadd_sat_8i16_0_sum, %ssub_sat_8i16_0_error
  call void @uadd_sat_8i16_0(ptr @uadd_sat_8i16_0_a, ptr @uadd_sat_8i16_0_b, ptr %out)
  %uadd_sat_8i16_0_error = call i32 @check(ptr %out, ptr @uadd_sat_8i16_0_expected, i64 16, ptr @uadd_sat_8i16_0_name)
  %uadd_sat_8i16_0_sum = add i32 %ssub_sat_8i16_0_sum, %uadd_sat_8i16_0_error
  call void @usub_sat_8i16_0(ptr @usub_sat_8i16_0_a, ptr @usub_sat_8i16_0_b, ptr %out)
  %usub_sat_8i16_0_error = call i32 @check(ptr %out, ptr @usub_sat_8i16_0_expected, i64 16, ptr @usub_sat_8i16_0_name)
  %usub_sat_8i16_0_sum = add i32 %uadd_sat_8i16_0_sum, %usub_sat_8i16_0_error
  call void @sadd_sat_3i16_0(ptr @sadd_sat_3i16_0_a, ptr @sadd_sat_3i16_0_b, ptr %out)
  %sadd_sat_3i16_0_error = call i32 @check(ptr %out, ptr @sadd_sat_3i16_0_expected, i64 6, ptr @sadd_sat_3i16_0_name)
  %sadd_sat_3i16_0_sum = add i32 %usub_sat_8i16_0_sum, %sadd_sat_3i16_0_error
  call void @ssub_sat_3i16_0(ptr @ssub_sat_3i16_0_a, ptr @ssub_sat_3i16_0_b, ptr %out)
  %ssub_sat_3i16_0_error = call i32 @check(ptr %out, ptr @ssub_sat_3i16_0_expected, i64 6, ptr @ssub_sat_3i16_0_name)
  %ssub_sat_3i16_0_sum = add i32 %sadd_sat_3i16_0_sum, %ssub_sat_3i16_0_error
  call void @uadd_sat_3i16_0(ptr @uadd_sat_3i16_0_a, ptr @uadd_sat_3i16_0_b, ptr %out)
  %uadd_sat_3i16_0_error = call i32 @check(ptr %out, ptr @uadd_sat_3i16_0_expected, i64 6, ptr @uadd_sat_3i16_0_name)
  %uadd_sat_3i16_0_sum = add i32 %ssub_sat_3i16_0_sum, %uadd_sat_3i16_0_error
  call void @usub_sat_3i16_0(ptr @usub_sat_3i16_0_a, ptr @usub_sat_3i16_0_b, ptr %out)
  %usub_sat_3i16_0_error = call i32 @check(ptr %out, ptr @usub_sat_3i16_0_expected, i64 6, ptr @usub_sat_3i16_0_name)
  %usub_sat_3i16_0_sum = add i32 %uadd_sat_3i16_0_sum, %usub_sat_3i16_0_error
  call void @sadd_sat_4i32_0(ptr @sadd_sat_4i32_0_a, ptr @sadd_sat_4i32_0_b, ptr %out)
  %sadd_sat_4i32_0_error = call i32 @check(ptr %out, ptr @sadd_sat_4i32_0_expected, i64 16, ptr @sadd_sat_4i32_0_name)
  %sadd_sat_4i32_0_sum = add i32 %usub_sat_3i16_0_sum, %sadd_sat_4i32_0_error
  call void @ssub_sat_4i32_0(ptr @ssub_sat_4i32_0_a, ptr @ssub_sat_4i32_0_b, ptr %out)
  %ssub_sat_4i32_0_error = call i32 @check(ptr %out, ptr @ssub_sat_4i32_0_expected, i64 16, ptr @ssub_sat_4i32_0_name)
  %ssub_sat_4i32_0_sum = add i32 %sadd_sat_4i32_0_sum, %ssub_sat_4i32_0_error
  call void @uadd_sat_4i32_0(ptr @uadd_sat_4i32_0_a, ptr @uadd_sat_4i32_0_b, ptr %out)
  %uadd_sat_4i32_0_error = call i32 @check(ptr %out, ptr @uadd_sat_4i32_0_expected, i64 16, ptr @uadd_sat_4i32_0_name)
  %uadd_sat_4i32_0_sum = add i32 %ssub_sat_4i32_0_sum, %uadd_sat_4i32_0_error
  call void @usub_sat_4i32_0(ptr @usub_sat_4i32_0_a, ptr @usub_sat_4i32_0_b, ptr %out)
  %usub_sat_4i32_0_error = call i32 @check(ptr %out, ptr @usub_sat_4i32_0_expected, i64 16, ptr @usub_sat_4i32_0_name)
  %usub_sat_4i32_0_sum = add i32 %uadd_sat_4i32_0_sum, %usub_sat_4i32_0_error
  %run_avx = icmp sgt i32 %argc, 1
  br i1 %run_avx, label %avx, label %sse_done
sse_done:
  ret i32 %usub_sat_4i32_0_sum
avx:
  call void @sadd_sat_16i8_1(ptr @sadd_sat_16i8_1_a, ptr @sadd_sat_16i8_1_b, ptr %out)
  %sadd_sat_16i8_1_error = call i32 @check(ptr %out, ptr @sadd_sat_16i8_1_expected, i64 16, ptr @sadd_sat_16i8_1_name)
  %sadd_sat_16i8_1_sum = add i32 %usub_sat_4i32_0_sum, %sadd_sat_16i8_1_error
  call void @ssub_sat_16i8_1(ptr @ssub_sat_16i8_1_a, ptr @ssub_sat_16i8_1_b, ptr %out)
  %ssub_sat_16i8_1_error = call i32 @check(ptr %out, ptr @ssub_sat_16i8_1_expected, i64 16, ptr @ssub_sat_16i8_1_name)
  %ssub_sat_16i8_1_sum = add i32 %sadd_sat_16i8_1_sum, %ssub_sat_16i8_1_error
  call void @uadd_sat_16i8_1(ptr @uadd_sat_16i8_1_a, ptr @uadd_sat_16i8_1_b, ptr %out)
  %uadd_sat_16i8_1_error = call i32 @check(ptr %out, ptr @uadd_sat_16i8_1_expected, i64 16, ptr @uadd_sat_16i8_1_name)
  %uadd_sat_16i8_1_sum = add i32 %ssub_sat_16i8_1_sum, %uadd_sat_16i8_1_error
  call void @usub_sat_16i8_1(ptr @usub_sat_16i8_1_a, ptr @usub_sat_16i8_1_b, ptr %out)
  %usub_sat_16i8_1_error = call i32 @check(ptr %out, ptr @usub_sat_16i8_1_expected, i64 16, ptr @usub_sat_16i8_1_name)
  %usub_sat_16i8_1_sum = add i32 %uadd_sat_16i8_1_sum, %usub_sat_16i8_1_error
  call void @sadd_sat_8i16_1(ptr @sadd_sat_8i16_1_a, ptr @sadd_sat_8i16_1_b, ptr %out)
  %sadd_sat_8i16_1_error = call i32 @check(ptr %out, ptr @sadd_sat_8i16_1_expected, i64 16, ptr @sadd_sat_8i16_1_name)
  %sadd_sat_8i16_1_sum = add i32 %usub_sat_16i8_1_sum, %sadd_sat_8i16_1_error
  call void @ssub_sat_8i16_1(ptr @ssub_sat_8i16_1_a, ptr @ssub_sat_8i16_1_b, ptr %out)
  %ssub_sat_8i16_1_error = call i32 @check(ptr %out, ptr @ssub_sat_8i16_1_expected, i64 16, ptr @ssub_sat_8i16_1_name)
  %ssub_sat_8i16_1_sum = add i32 %sadd_sat_8i16_1_sum, %ssub_sat_8i16_1_error
  call void @uadd_sat_8i16_1(ptr @uadd_sat_8i16_1_a, ptr @uadd_sat_8i16_1_b, ptr %out)
  %uadd_sat_8i16_1_error = call i32 @check(ptr %out, ptr @uadd_sat_8i16_1_expected, i64 16, ptr @uadd_sat_8i16_1_name)
  %uadd_sat_8i16_1_sum = add i32 %ssub_sat_8i16_1_sum, %uadd_sat_8i16_1_error
  call void @usub_sat_8i16_1(ptr @usub_sat_8i16_1_a, ptr @usub_sat_8i16_1_b, ptr %out)
  %usub_sat_8i16_1_error = call i32 @check(ptr %out, ptr @usub_sat_8i16_1_expected, i64 16, ptr @usub_sat_8i16_1_name)
  %usub_sat_8i16_1_sum = add i32 %uadd_sat_8i16_1_sum, %usub_sat_8i16_1_error
  call void @sadd_sat_32i8_1(ptr @sadd_sat_32i8_1_a, ptr @sadd_sat_32i8_1_b, ptr %out)
  %sadd_sat_32i8_1_error = call i32 @check(ptr %out, ptr @sadd_sat_32i8_1_expected, i64 32, ptr @sadd_sat_32i8_1_name)
  %sadd_sat_32i8_1_sum = add i32 %usub_sat_8i16_1_sum, %sadd_sat_32i8_1_error
  call void @ssub_sat_32i8_1(ptr @ssub_sat_32i8_1_a, ptr @ssub_sat_32i8_1_b, ptr %out)
  %ssub_sat_32i8_1_error = call i32 @check(ptr %out, ptr @ssub_sat_32i8_1_expected, i64 32, ptr @ssub_sat_32i8_1_name)
  %ssub_sat_32i8_1_sum = add i32 %sadd_sat_32i8_1_sum, %ssub_sat_32i8_1_error
  call void @uadd_sat_32i8_1(ptr @uadd_sat_32i8_1_a, ptr @uadd_sat_32i8_1_b, ptr %out)
  %uadd_sat_32i8_1_error = call i32 @check(ptr %out, ptr @uadd_sat_32i8_1_expected, i64 32, ptr @uadd_sat_32i8_1_name)
  %uadd_sat_32i8_1_sum = add i32 %ssub_sat_32i8_1_sum, %uadd_sat_32i8_1_error
  call void @usub_sat_32i8_1(ptr @usub_sat_32i8_1_a, ptr @usub_sat_32i8_1_b, ptr %out)
  %usub_sat_32i8_1_error = call i32 @check(ptr %out, ptr @usub_sat_32i8_1_expected, i64 32, ptr @usub_sat_32i8_1_name)
  %usub_sat_32i8_1_sum = add i32 %uadd_sat_32i8_1_sum, %usub_sat_32i8_1_error
  call void @sadd_sat_16i16_1(ptr @sadd_sat_16i16_1_a, ptr @sadd_sat_16i16_1_b, ptr %out)
  %sadd_sat_16i16_1_error = call i32 @check(ptr %out, ptr @sadd_sat_16i16_1_expected, i64 32, ptr @sadd_sat_16i16_1_name)
  %sadd_sat_16i16_1_sum = add i32 %usub_sat_32i8_1_sum, %sadd_sat_16i16_1_error
  call void @ssub_sat_16i16_1(ptr @ssub_sat_16i16_1_a, ptr @ssub_sat_16i16_1_b, ptr %out)
  %ssub_sat_16i16_1_error = call i32 @check(ptr %out, ptr @ssub_sat_16i16_1_expected, i64 32, ptr @ssub_sat_16i16_1_name)
  %ssub_sat_16i16_1_sum = add i32 %sadd_sat_16i16_1_sum, %ssub_sat_16i16_1_error
  call void @uadd_sat_16i16_1(ptr @uadd_sat_16i16_1_a, ptr @uadd_sat_16i16_1_b, ptr %out)
  %uadd_sat_16i16_1_error = call i32 @check(ptr %out, ptr @uadd_sat_16i16_1_expected, i64 32, ptr @uadd_sat_16i16_1_name)
  %uadd_sat_16i16_1_sum = add i32 %ssub_sat_16i16_1_sum, %uadd_sat_16i16_1_error
  call void @usub_sat_16i16_1(ptr @usub_sat_16i16_1_a, ptr @usub_sat_16i16_1_b, ptr %out)
  %usub_sat_16i16_1_error = call i32 @check(ptr %out, ptr @usub_sat_16i16_1_expected, i64 32, ptr @usub_sat_16i16_1_name)
  %usub_sat_16i16_1_sum = add i32 %uadd_sat_16i16_1_sum, %usub_sat_16i16_1_error
  call void @sadd_sat_64i8_1(ptr @sadd_sat_64i8_1_a, ptr @sadd_sat_64i8_1_b, ptr %out)
  %sadd_sat_64i8_1_error = call i32 @check(ptr %out, ptr @sadd_sat_64i8_1_expected, i64 64, ptr @sadd_sat_64i8_1_name)
  %sadd_sat_64i8_1_sum = add i32 %usub_sat_16i16_1_sum, %sadd_sat_64i8_1_error
  call void @ssub_sat_64i8_1(ptr @ssub_sat_64i8_1_a, ptr @ssub_sat_64i8_1_b, ptr %out)
  %ssub_sat_64i8_1_error = call i32 @check(ptr %out, ptr @ssub_sat_64i8_1_expected, i64 64, ptr @ssub_sat_64i8_1_name)
  %ssub_sat_64i8_1_sum = add i32 %sadd_sat_64i8_1_sum, %ssub_sat_64i8_1_error
  call void @uadd_sat_64i8_1(ptr @uadd_sat_64i8_1_a, ptr @uadd_sat_64i8_1_b, ptr %out)
  %uadd_sat_64i8_1_error = call i32 @check(ptr %out, ptr @uadd_sat_64i8_1_expected, i64 64, ptr @uadd_sat_64i8_1_name)
  %uadd_sat_64i8_1_sum = add i32 %ssub_sat_64i8_1_sum, %uadd_sat_64i8_1_error
  call void @usub_sat_64i8_1(ptr @usub_sat_64i8_1_a, ptr @usub_sat_64i8_1_b, ptr %out)
  %usub_sat_64i8_1_error = call i32 @check(ptr %out, ptr @usub_sat_64i8_1_expected, i64 64, ptr @usub_sat_64i8_1_name)
  %usub_sat_64i8_1_sum = add i32 %uadd_sat_64i8_1_sum, %usub_sat_64i8_1_error
  ret i32 %usub_sat_64i8_1_sum
}
