; Runs the functions of odd_casts_lanes.ll on 256 fillings of their
; lanes, pseudo-random bytes, against a scalar truncation or extension
; of each lane. The source and the result end right in front of a page
; without access, so that a load or store past either faults. The
; x86-64-v3 functions run when the first argument is "avx2".
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%case = type { ptr, i32, i64, i64, i64, i32, ptr }

@failures = internal global i32 0
@s.avx2 = private constant [5 x i8] c"avx2\00"
@n.trunc_3xi32_i16_sse2 = private constant [21 x i8] c"trunc_3xi32_i16_sse2\00"
@n.trunc_5xi32_i16_sse2 = private constant [21 x i8] c"trunc_5xi32_i16_sse2\00"
@n.trunc_6xi32_i16_sse2 = private constant [21 x i8] c"trunc_6xi32_i16_sse2\00"
@n.trunc_7xi32_i16_sse2 = private constant [21 x i8] c"trunc_7xi32_i16_sse2\00"
@n.trunc_9xi32_i16_sse2 = private constant [21 x i8] c"trunc_9xi32_i16_sse2\00"
@n.trunc_11xi32_i16_sse2 = private constant [22 x i8] c"trunc_11xi32_i16_sse2\00"
@n.trunc_13xi32_i16_sse2 = private constant [22 x i8] c"trunc_13xi32_i16_sse2\00"
@n.trunc_15xi32_i16_sse2 = private constant [22 x i8] c"trunc_15xi32_i16_sse2\00"
@n.trunc_3xi32_i8_sse2 = private constant [20 x i8] c"trunc_3xi32_i8_sse2\00"
@n.trunc_5xi32_i8_sse2 = private constant [20 x i8] c"trunc_5xi32_i8_sse2\00"
@n.trunc_6xi32_i8_sse2 = private constant [20 x i8] c"trunc_6xi32_i8_sse2\00"
@n.trunc_7xi32_i8_sse2 = private constant [20 x i8] c"trunc_7xi32_i8_sse2\00"
@n.trunc_9xi32_i8_sse2 = private constant [20 x i8] c"trunc_9xi32_i8_sse2\00"
@n.trunc_11xi32_i8_sse2 = private constant [21 x i8] c"trunc_11xi32_i8_sse2\00"
@n.trunc_13xi32_i8_sse2 = private constant [21 x i8] c"trunc_13xi32_i8_sse2\00"
@n.trunc_15xi32_i8_sse2 = private constant [21 x i8] c"trunc_15xi32_i8_sse2\00"
@n.trunc_3xi16_i8_sse2 = private constant [20 x i8] c"trunc_3xi16_i8_sse2\00"
@n.trunc_5xi16_i8_sse2 = private constant [20 x i8] c"trunc_5xi16_i8_sse2\00"
@n.trunc_6xi16_i8_sse2 = private constant [20 x i8] c"trunc_6xi16_i8_sse2\00"
@n.trunc_7xi16_i8_sse2 = private constant [20 x i8] c"trunc_7xi16_i8_sse2\00"
@n.trunc_9xi16_i8_sse2 = private constant [20 x i8] c"trunc_9xi16_i8_sse2\00"
@n.trunc_11xi16_i8_sse2 = private constant [21 x i8] c"trunc_11xi16_i8_sse2\00"
@n.trunc_13xi16_i8_sse2 = private constant [21 x i8] c"trunc_13xi16_i8_sse2\00"
@n.trunc_15xi16_i8_sse2 = private constant [21 x i8] c"trunc_15xi16_i8_sse2\00"
@n.trunc_3xi64_i32_sse2 = private constant [21 x i8] c"trunc_3xi64_i32_sse2\00"
@n.trunc_5xi64_i32_sse2 = private constant [21 x i8] c"trunc_5xi64_i32_sse2\00"
@n.trunc_6xi64_i32_sse2 = private constant [21 x i8] c"trunc_6xi64_i32_sse2\00"
@n.trunc_7xi64_i32_sse2 = private constant [21 x i8] c"trunc_7xi64_i32_sse2\00"
@n.trunc_9xi64_i32_sse2 = private constant [21 x i8] c"trunc_9xi64_i32_sse2\00"
@n.trunc_11xi64_i32_sse2 = private constant [22 x i8] c"trunc_11xi64_i32_sse2\00"
@n.trunc_13xi64_i32_sse2 = private constant [22 x i8] c"trunc_13xi64_i32_sse2\00"
@n.trunc_15xi64_i32_sse2 = private constant [22 x i8] c"trunc_15xi64_i32_sse2\00"
@n.trunc_3xi64_i16_sse2 = private constant [21 x i8] c"trunc_3xi64_i16_sse2\00"
@n.trunc_5xi64_i16_sse2 = private constant [21 x i8] c"trunc_5xi64_i16_sse2\00"
@n.trunc_6xi64_i16_sse2 = private constant [21 x i8] c"trunc_6xi64_i16_sse2\00"
@n.trunc_7xi64_i16_sse2 = private constant [21 x i8] c"trunc_7xi64_i16_sse2\00"
@n.trunc_9xi64_i16_sse2 = private constant [21 x i8] c"trunc_9xi64_i16_sse2\00"
@n.trunc_11xi64_i16_sse2 = private constant [22 x i8] c"trunc_11xi64_i16_sse2\00"
@n.trunc_13xi64_i16_sse2 = private constant [22 x i8] c"trunc_13xi64_i16_sse2\00"
@n.trunc_15xi64_i16_sse2 = private constant [22 x i8] c"trunc_15xi64_i16_sse2\00"
@n.sext_3xi8_i32_sse2 = private constant [19 x i8] c"sext_3xi8_i32_sse2\00"
@n.sext_5xi8_i32_sse2 = private constant [19 x i8] c"sext_5xi8_i32_sse2\00"
@n.sext_6xi8_i32_sse2 = private constant [19 x i8] c"sext_6xi8_i32_sse2\00"
@n.sext_7xi8_i32_sse2 = private constant [19 x i8] c"sext_7xi8_i32_sse2\00"
@n.sext_9xi8_i32_sse2 = private constant [19 x i8] c"sext_9xi8_i32_sse2\00"
@n.sext_11xi8_i32_sse2 = private constant [20 x i8] c"sext_11xi8_i32_sse2\00"
@n.sext_13xi8_i32_sse2 = private constant [20 x i8] c"sext_13xi8_i32_sse2\00"
@n.sext_15xi8_i32_sse2 = private constant [20 x i8] c"sext_15xi8_i32_sse2\00"
@n.zext_3xi16_i32_sse2 = private constant [20 x i8] c"zext_3xi16_i32_sse2\00"
@n.zext_5xi16_i32_sse2 = private constant [20 x i8] c"zext_5xi16_i32_sse2\00"
@n.zext_6xi16_i32_sse2 = private constant [20 x i8] c"zext_6xi16_i32_sse2\00"
@n.zext_7xi16_i32_sse2 = private constant [20 x i8] c"zext_7xi16_i32_sse2\00"
@n.zext_9xi16_i32_sse2 = private constant [20 x i8] c"zext_9xi16_i32_sse2\00"
@n.zext_11xi16_i32_sse2 = private constant [21 x i8] c"zext_11xi16_i32_sse2\00"
@n.zext_13xi16_i32_sse2 = private constant [21 x i8] c"zext_13xi16_i32_sse2\00"
@n.zext_15xi16_i32_sse2 = private constant [21 x i8] c"zext_15xi16_i32_sse2\00"
@n.sext_3xi8_i16_sse2 = private constant [19 x i8] c"sext_3xi8_i16_sse2\00"
@n.sext_5xi8_i16_sse2 = private constant [19 x i8] c"sext_5xi8_i16_sse2\00"
@n.sext_6xi8_i16_sse2 = private constant [19 x i8] c"sext_6xi8_i16_sse2\00"
@n.sext_7xi8_i16_sse2 = private constant [19 x i8] c"sext_7xi8_i16_sse2\00"
@n.sext_9xi8_i16_sse2 = private constant [19 x i8] c"sext_9xi8_i16_sse2\00"
@n.sext_11xi8_i16_sse2 = private constant [20 x i8] c"sext_11xi8_i16_sse2\00"
@n.sext_13xi8_i16_sse2 = private constant [20 x i8] c"sext_13xi8_i16_sse2\00"
@n.sext_15xi8_i16_sse2 = private constant [20 x i8] c"sext_15xi8_i16_sse2\00"
@n.zext_3xi8_i64_sse2 = private constant [19 x i8] c"zext_3xi8_i64_sse2\00"
@n.zext_5xi8_i64_sse2 = private constant [19 x i8] c"zext_5xi8_i64_sse2\00"
@n.zext_6xi8_i64_sse2 = private constant [19 x i8] c"zext_6xi8_i64_sse2\00"
@n.zext_7xi8_i64_sse2 = private constant [19 x i8] c"zext_7xi8_i64_sse2\00"
@n.zext_9xi8_i64_sse2 = private constant [19 x i8] c"zext_9xi8_i64_sse2\00"
@n.zext_11xi8_i64_sse2 = private constant [20 x i8] c"zext_11xi8_i64_sse2\00"
@n.zext_13xi8_i64_sse2 = private constant [20 x i8] c"zext_13xi8_i64_sse2\00"
@n.zext_15xi8_i64_sse2 = private constant [20 x i8] c"zext_15xi8_i64_sse2\00"
@n.trunc_3xi32_i16_avx2 = private constant [21 x i8] c"trunc_3xi32_i16_avx2\00"
@n.trunc_5xi32_i16_avx2 = private constant [21 x i8] c"trunc_5xi32_i16_avx2\00"
@n.trunc_6xi32_i16_avx2 = private constant [21 x i8] c"trunc_6xi32_i16_avx2\00"
@n.trunc_7xi32_i16_avx2 = private constant [21 x i8] c"trunc_7xi32_i16_avx2\00"
@n.trunc_9xi32_i16_avx2 = private constant [21 x i8] c"trunc_9xi32_i16_avx2\00"
@n.trunc_11xi32_i16_avx2 = private constant [22 x i8] c"trunc_11xi32_i16_avx2\00"
@n.trunc_13xi32_i16_avx2 = private constant [22 x i8] c"trunc_13xi32_i16_avx2\00"
@n.trunc_15xi32_i16_avx2 = private constant [22 x i8] c"trunc_15xi32_i16_avx2\00"
@n.trunc_3xi32_i8_avx2 = private constant [20 x i8] c"trunc_3xi32_i8_avx2\00"
@n.trunc_5xi32_i8_avx2 = private constant [20 x i8] c"trunc_5xi32_i8_avx2\00"
@n.trunc_6xi32_i8_avx2 = private constant [20 x i8] c"trunc_6xi32_i8_avx2\00"
@n.trunc_7xi32_i8_avx2 = private constant [20 x i8] c"trunc_7xi32_i8_avx2\00"
@n.trunc_9xi32_i8_avx2 = private constant [20 x i8] c"trunc_9xi32_i8_avx2\00"
@n.trunc_11xi32_i8_avx2 = private constant [21 x i8] c"trunc_11xi32_i8_avx2\00"
@n.trunc_13xi32_i8_avx2 = private constant [21 x i8] c"trunc_13xi32_i8_avx2\00"
@n.trunc_15xi32_i8_avx2 = private constant [21 x i8] c"trunc_15xi32_i8_avx2\00"
@n.trunc_3xi16_i8_avx2 = private constant [20 x i8] c"trunc_3xi16_i8_avx2\00"
@n.trunc_5xi16_i8_avx2 = private constant [20 x i8] c"trunc_5xi16_i8_avx2\00"
@n.trunc_6xi16_i8_avx2 = private constant [20 x i8] c"trunc_6xi16_i8_avx2\00"
@n.trunc_7xi16_i8_avx2 = private constant [20 x i8] c"trunc_7xi16_i8_avx2\00"
@n.trunc_9xi16_i8_avx2 = private constant [20 x i8] c"trunc_9xi16_i8_avx2\00"
@n.trunc_11xi16_i8_avx2 = private constant [21 x i8] c"trunc_11xi16_i8_avx2\00"
@n.trunc_13xi16_i8_avx2 = private constant [21 x i8] c"trunc_13xi16_i8_avx2\00"
@n.trunc_15xi16_i8_avx2 = private constant [21 x i8] c"trunc_15xi16_i8_avx2\00"
@n.trunc_3xi64_i32_avx2 = private constant [21 x i8] c"trunc_3xi64_i32_avx2\00"
@n.trunc_5xi64_i32_avx2 = private constant [21 x i8] c"trunc_5xi64_i32_avx2\00"
@n.trunc_6xi64_i32_avx2 = private constant [21 x i8] c"trunc_6xi64_i32_avx2\00"
@n.trunc_7xi64_i32_avx2 = private constant [21 x i8] c"trunc_7xi64_i32_avx2\00"
@n.trunc_9xi64_i32_avx2 = private constant [21 x i8] c"trunc_9xi64_i32_avx2\00"
@n.trunc_11xi64_i32_avx2 = private constant [22 x i8] c"trunc_11xi64_i32_avx2\00"
@n.trunc_13xi64_i32_avx2 = private constant [22 x i8] c"trunc_13xi64_i32_avx2\00"
@n.trunc_15xi64_i32_avx2 = private constant [22 x i8] c"trunc_15xi64_i32_avx2\00"
@n.trunc_3xi64_i16_avx2 = private constant [21 x i8] c"trunc_3xi64_i16_avx2\00"
@n.trunc_5xi64_i16_avx2 = private constant [21 x i8] c"trunc_5xi64_i16_avx2\00"
@n.trunc_6xi64_i16_avx2 = private constant [21 x i8] c"trunc_6xi64_i16_avx2\00"
@n.trunc_7xi64_i16_avx2 = private constant [21 x i8] c"trunc_7xi64_i16_avx2\00"
@n.trunc_9xi64_i16_avx2 = private constant [21 x i8] c"trunc_9xi64_i16_avx2\00"
@n.trunc_11xi64_i16_avx2 = private constant [22 x i8] c"trunc_11xi64_i16_avx2\00"
@n.trunc_13xi64_i16_avx2 = private constant [22 x i8] c"trunc_13xi64_i16_avx2\00"
@n.trunc_15xi64_i16_avx2 = private constant [22 x i8] c"trunc_15xi64_i16_avx2\00"
@n.sext_3xi8_i32_avx2 = private constant [19 x i8] c"sext_3xi8_i32_avx2\00"
@n.sext_5xi8_i32_avx2 = private constant [19 x i8] c"sext_5xi8_i32_avx2\00"
@n.sext_6xi8_i32_avx2 = private constant [19 x i8] c"sext_6xi8_i32_avx2\00"
@n.sext_7xi8_i32_avx2 = private constant [19 x i8] c"sext_7xi8_i32_avx2\00"
@n.sext_9xi8_i32_avx2 = private constant [19 x i8] c"sext_9xi8_i32_avx2\00"
@n.sext_11xi8_i32_avx2 = private constant [20 x i8] c"sext_11xi8_i32_avx2\00"
@n.sext_13xi8_i32_avx2 = private constant [20 x i8] c"sext_13xi8_i32_avx2\00"
@n.sext_15xi8_i32_avx2 = private constant [20 x i8] c"sext_15xi8_i32_avx2\00"
@n.zext_3xi16_i32_avx2 = private constant [20 x i8] c"zext_3xi16_i32_avx2\00"
@n.zext_5xi16_i32_avx2 = private constant [20 x i8] c"zext_5xi16_i32_avx2\00"
@n.zext_6xi16_i32_avx2 = private constant [20 x i8] c"zext_6xi16_i32_avx2\00"
@n.zext_7xi16_i32_avx2 = private constant [20 x i8] c"zext_7xi16_i32_avx2\00"
@n.zext_9xi16_i32_avx2 = private constant [20 x i8] c"zext_9xi16_i32_avx2\00"
@n.zext_11xi16_i32_avx2 = private constant [21 x i8] c"zext_11xi16_i32_avx2\00"
@n.zext_13xi16_i32_avx2 = private constant [21 x i8] c"zext_13xi16_i32_avx2\00"
@n.zext_15xi16_i32_avx2 = private constant [21 x i8] c"zext_15xi16_i32_avx2\00"
@n.sext_3xi8_i16_avx2 = private constant [19 x i8] c"sext_3xi8_i16_avx2\00"
@n.sext_5xi8_i16_avx2 = private constant [19 x i8] c"sext_5xi8_i16_avx2\00"
@n.sext_6xi8_i16_avx2 = private constant [19 x i8] c"sext_6xi8_i16_avx2\00"
@n.sext_7xi8_i16_avx2 = private constant [19 x i8] c"sext_7xi8_i16_avx2\00"
@n.sext_9xi8_i16_avx2 = private constant [19 x i8] c"sext_9xi8_i16_avx2\00"
@n.sext_11xi8_i16_avx2 = private constant [20 x i8] c"sext_11xi8_i16_avx2\00"
@n.sext_13xi8_i16_avx2 = private constant [20 x i8] c"sext_13xi8_i16_avx2\00"
@n.sext_15xi8_i16_avx2 = private constant [20 x i8] c"sext_15xi8_i16_avx2\00"
@n.zext_3xi8_i64_avx2 = private constant [19 x i8] c"zext_3xi8_i64_avx2\00"
@n.zext_5xi8_i64_avx2 = private constant [19 x i8] c"zext_5xi8_i64_avx2\00"
@n.zext_6xi8_i64_avx2 = private constant [19 x i8] c"zext_6xi8_i64_avx2\00"
@n.zext_7xi8_i64_avx2 = private constant [19 x i8] c"zext_7xi8_i64_avx2\00"
@n.zext_9xi8_i64_avx2 = private constant [19 x i8] c"zext_9xi8_i64_avx2\00"
@n.zext_11xi8_i64_avx2 = private constant [20 x i8] c"zext_11xi8_i64_avx2\00"
@n.zext_13xi8_i64_avx2 = private constant [20 x i8] c"zext_13xi8_i64_avx2\00"
@n.zext_15xi8_i64_avx2 = private constant [20 x i8] c"zext_15xi8_i64_avx2\00"

declare i32 @puts(ptr)
declare i32 @strcmp(ptr, ptr)
declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
declare i32 @mprotect(ptr, i64, i32)
declare void @trunc_3xi32_i16_sse2(ptr, ptr)
declare void @trunc_5xi32_i16_sse2(ptr, ptr)
declare void @trunc_6xi32_i16_sse2(ptr, ptr)
declare void @trunc_7xi32_i16_sse2(ptr, ptr)
declare void @trunc_9xi32_i16_sse2(ptr, ptr)
declare void @trunc_11xi32_i16_sse2(ptr, ptr)
declare void @trunc_13xi32_i16_sse2(ptr, ptr)
declare void @trunc_15xi32_i16_sse2(ptr, ptr)
declare void @trunc_3xi32_i8_sse2(ptr, ptr)
declare void @trunc_5xi32_i8_sse2(ptr, ptr)
declare void @trunc_6xi32_i8_sse2(ptr, ptr)
declare void @trunc_7xi32_i8_sse2(ptr, ptr)
declare void @trunc_9xi32_i8_sse2(ptr, ptr)
declare void @trunc_11xi32_i8_sse2(ptr, ptr)
declare void @trunc_13xi32_i8_sse2(ptr, ptr)
declare void @trunc_15xi32_i8_sse2(ptr, ptr)
declare void @trunc_3xi16_i8_sse2(ptr, ptr)
declare void @trunc_5xi16_i8_sse2(ptr, ptr)
declare void @trunc_6xi16_i8_sse2(ptr, ptr)
declare void @trunc_7xi16_i8_sse2(ptr, ptr)
declare void @trunc_9xi16_i8_sse2(ptr, ptr)
declare void @trunc_11xi16_i8_sse2(ptr, ptr)
declare void @trunc_13xi16_i8_sse2(ptr, ptr)
declare void @trunc_15xi16_i8_sse2(ptr, ptr)
declare void @trunc_3xi64_i32_sse2(ptr, ptr)
declare void @trunc_5xi64_i32_sse2(ptr, ptr)
declare void @trunc_6xi64_i32_sse2(ptr, ptr)
declare void @trunc_7xi64_i32_sse2(ptr, ptr)
declare void @trunc_9xi64_i32_sse2(ptr, ptr)
declare void @trunc_11xi64_i32_sse2(ptr, ptr)
declare void @trunc_13xi64_i32_sse2(ptr, ptr)
declare void @trunc_15xi64_i32_sse2(ptr, ptr)
declare void @trunc_3xi64_i16_sse2(ptr, ptr)
declare void @trunc_5xi64_i16_sse2(ptr, ptr)
declare void @trunc_6xi64_i16_sse2(ptr, ptr)
declare void @trunc_7xi64_i16_sse2(ptr, ptr)
declare void @trunc_9xi64_i16_sse2(ptr, ptr)
declare void @trunc_11xi64_i16_sse2(ptr, ptr)
declare void @trunc_13xi64_i16_sse2(ptr, ptr)
declare void @trunc_15xi64_i16_sse2(ptr, ptr)
declare void @sext_3xi8_i32_sse2(ptr, ptr)
declare void @sext_5xi8_i32_sse2(ptr, ptr)
declare void @sext_6xi8_i32_sse2(ptr, ptr)
declare void @sext_7xi8_i32_sse2(ptr, ptr)
declare void @sext_9xi8_i32_sse2(ptr, ptr)
declare void @sext_11xi8_i32_sse2(ptr, ptr)
declare void @sext_13xi8_i32_sse2(ptr, ptr)
declare void @sext_15xi8_i32_sse2(ptr, ptr)
declare void @zext_3xi16_i32_sse2(ptr, ptr)
declare void @zext_5xi16_i32_sse2(ptr, ptr)
declare void @zext_6xi16_i32_sse2(ptr, ptr)
declare void @zext_7xi16_i32_sse2(ptr, ptr)
declare void @zext_9xi16_i32_sse2(ptr, ptr)
declare void @zext_11xi16_i32_sse2(ptr, ptr)
declare void @zext_13xi16_i32_sse2(ptr, ptr)
declare void @zext_15xi16_i32_sse2(ptr, ptr)
declare void @sext_3xi8_i16_sse2(ptr, ptr)
declare void @sext_5xi8_i16_sse2(ptr, ptr)
declare void @sext_6xi8_i16_sse2(ptr, ptr)
declare void @sext_7xi8_i16_sse2(ptr, ptr)
declare void @sext_9xi8_i16_sse2(ptr, ptr)
declare void @sext_11xi8_i16_sse2(ptr, ptr)
declare void @sext_13xi8_i16_sse2(ptr, ptr)
declare void @sext_15xi8_i16_sse2(ptr, ptr)
declare void @zext_3xi8_i64_sse2(ptr, ptr)
declare void @zext_5xi8_i64_sse2(ptr, ptr)
declare void @zext_6xi8_i64_sse2(ptr, ptr)
declare void @zext_7xi8_i64_sse2(ptr, ptr)
declare void @zext_9xi8_i64_sse2(ptr, ptr)
declare void @zext_11xi8_i64_sse2(ptr, ptr)
declare void @zext_13xi8_i64_sse2(ptr, ptr)
declare void @zext_15xi8_i64_sse2(ptr, ptr)
declare void @trunc_3xi32_i16_avx2(ptr, ptr)
declare void @trunc_5xi32_i16_avx2(ptr, ptr)
declare void @trunc_6xi32_i16_avx2(ptr, ptr)
declare void @trunc_7xi32_i16_avx2(ptr, ptr)
declare void @trunc_9xi32_i16_avx2(ptr, ptr)
declare void @trunc_11xi32_i16_avx2(ptr, ptr)
declare void @trunc_13xi32_i16_avx2(ptr, ptr)
declare void @trunc_15xi32_i16_avx2(ptr, ptr)
declare void @trunc_3xi32_i8_avx2(ptr, ptr)
declare void @trunc_5xi32_i8_avx2(ptr, ptr)
declare void @trunc_6xi32_i8_avx2(ptr, ptr)
declare void @trunc_7xi32_i8_avx2(ptr, ptr)
declare void @trunc_9xi32_i8_avx2(ptr, ptr)
declare void @trunc_11xi32_i8_avx2(ptr, ptr)
declare void @trunc_13xi32_i8_avx2(ptr, ptr)
declare void @trunc_15xi32_i8_avx2(ptr, ptr)
declare void @trunc_3xi16_i8_avx2(ptr, ptr)
declare void @trunc_5xi16_i8_avx2(ptr, ptr)
declare void @trunc_6xi16_i8_avx2(ptr, ptr)
declare void @trunc_7xi16_i8_avx2(ptr, ptr)
declare void @trunc_9xi16_i8_avx2(ptr, ptr)
declare void @trunc_11xi16_i8_avx2(ptr, ptr)
declare void @trunc_13xi16_i8_avx2(ptr, ptr)
declare void @trunc_15xi16_i8_avx2(ptr, ptr)
declare void @trunc_3xi64_i32_avx2(ptr, ptr)
declare void @trunc_5xi64_i32_avx2(ptr, ptr)
declare void @trunc_6xi64_i32_avx2(ptr, ptr)
declare void @trunc_7xi64_i32_avx2(ptr, ptr)
declare void @trunc_9xi64_i32_avx2(ptr, ptr)
declare void @trunc_11xi64_i32_avx2(ptr, ptr)
declare void @trunc_13xi64_i32_avx2(ptr, ptr)
declare void @trunc_15xi64_i32_avx2(ptr, ptr)
declare void @trunc_3xi64_i16_avx2(ptr, ptr)
declare void @trunc_5xi64_i16_avx2(ptr, ptr)
declare void @trunc_6xi64_i16_avx2(ptr, ptr)
declare void @trunc_7xi64_i16_avx2(ptr, ptr)
declare void @trunc_9xi64_i16_avx2(ptr, ptr)
declare void @trunc_11xi64_i16_avx2(ptr, ptr)
declare void @trunc_13xi64_i16_avx2(ptr, ptr)
declare void @trunc_15xi64_i16_avx2(ptr, ptr)
declare void @sext_3xi8_i32_avx2(ptr, ptr)
declare void @sext_5xi8_i32_avx2(ptr, ptr)
declare void @sext_6xi8_i32_avx2(ptr, ptr)
declare void @sext_7xi8_i32_avx2(ptr, ptr)
declare void @sext_9xi8_i32_avx2(ptr, ptr)
declare void @sext_11xi8_i32_avx2(ptr, ptr)
declare void @sext_13xi8_i32_avx2(ptr, ptr)
declare void @sext_15xi8_i32_avx2(ptr, ptr)
declare void @zext_3xi16_i32_avx2(ptr, ptr)
declare void @zext_5xi16_i32_avx2(ptr, ptr)
declare void @zext_6xi16_i32_avx2(ptr, ptr)
declare void @zext_7xi16_i32_avx2(ptr, ptr)
declare void @zext_9xi16_i32_avx2(ptr, ptr)
declare void @zext_11xi16_i32_avx2(ptr, ptr)
declare void @zext_13xi16_i32_avx2(ptr, ptr)
declare void @zext_15xi16_i32_avx2(ptr, ptr)
declare void @sext_3xi8_i16_avx2(ptr, ptr)
declare void @sext_5xi8_i16_avx2(ptr, ptr)
declare void @sext_6xi8_i16_avx2(ptr, ptr)
declare void @sext_7xi8_i16_avx2(ptr, ptr)
declare void @sext_9xi8_i16_avx2(ptr, ptr)
declare void @sext_11xi8_i16_avx2(ptr, ptr)
declare void @sext_13xi8_i16_avx2(ptr, ptr)
declare void @sext_15xi8_i16_avx2(ptr, ptr)
declare void @zext_3xi8_i64_avx2(ptr, ptr)
declare void @zext_5xi8_i64_avx2(ptr, ptr)
declare void @zext_6xi8_i64_avx2(ptr, ptr)
declare void @zext_7xi8_i64_avx2(ptr, ptr)
declare void @zext_9xi8_i64_avx2(ptr, ptr)
declare void @zext_11xi8_i64_avx2(ptr, ptr)
declare void @zext_13xi8_i64_avx2(ptr, ptr)
declare void @zext_15xi8_i64_avx2(ptr, ptr)

@cases = private constant [144 x %case] [
  %case { ptr @trunc_3xi32_i16_sse2, i32 0, i64 4, i64 2, i64 3, i32 0, ptr @n.trunc_3xi32_i16_sse2 },
  %case { ptr @trunc_5xi32_i16_sse2, i32 0, i64 4, i64 2, i64 5, i32 0, ptr @n.trunc_5xi32_i16_sse2 },
  %case { ptr @trunc_6xi32_i16_sse2, i32 0, i64 4, i64 2, i64 6, i32 0, ptr @n.trunc_6xi32_i16_sse2 },
  %case { ptr @trunc_7xi32_i16_sse2, i32 0, i64 4, i64 2, i64 7, i32 0, ptr @n.trunc_7xi32_i16_sse2 },
  %case { ptr @trunc_9xi32_i16_sse2, i32 0, i64 4, i64 2, i64 9, i32 0, ptr @n.trunc_9xi32_i16_sse2 },
  %case { ptr @trunc_11xi32_i16_sse2, i32 0, i64 4, i64 2, i64 11, i32 0, ptr @n.trunc_11xi32_i16_sse2 },
  %case { ptr @trunc_13xi32_i16_sse2, i32 0, i64 4, i64 2, i64 13, i32 0, ptr @n.trunc_13xi32_i16_sse2 },
  %case { ptr @trunc_15xi32_i16_sse2, i32 0, i64 4, i64 2, i64 15, i32 0, ptr @n.trunc_15xi32_i16_sse2 },
  %case { ptr @trunc_3xi32_i8_sse2, i32 1, i64 4, i64 1, i64 3, i32 0, ptr @n.trunc_3xi32_i8_sse2 },
  %case { ptr @trunc_5xi32_i8_sse2, i32 1, i64 4, i64 1, i64 5, i32 0, ptr @n.trunc_5xi32_i8_sse2 },
  %case { ptr @trunc_6xi32_i8_sse2, i32 1, i64 4, i64 1, i64 6, i32 0, ptr @n.trunc_6xi32_i8_sse2 },
  %case { ptr @trunc_7xi32_i8_sse2, i32 1, i64 4, i64 1, i64 7, i32 0, ptr @n.trunc_7xi32_i8_sse2 },
  %case { ptr @trunc_9xi32_i8_sse2, i32 1, i64 4, i64 1, i64 9, i32 0, ptr @n.trunc_9xi32_i8_sse2 },
  %case { ptr @trunc_11xi32_i8_sse2, i32 1, i64 4, i64 1, i64 11, i32 0, ptr @n.trunc_11xi32_i8_sse2 },
  %case { ptr @trunc_13xi32_i8_sse2, i32 1, i64 4, i64 1, i64 13, i32 0, ptr @n.trunc_13xi32_i8_sse2 },
  %case { ptr @trunc_15xi32_i8_sse2, i32 1, i64 4, i64 1, i64 15, i32 0, ptr @n.trunc_15xi32_i8_sse2 },
  %case { ptr @trunc_3xi16_i8_sse2, i32 2, i64 2, i64 1, i64 3, i32 0, ptr @n.trunc_3xi16_i8_sse2 },
  %case { ptr @trunc_5xi16_i8_sse2, i32 2, i64 2, i64 1, i64 5, i32 0, ptr @n.trunc_5xi16_i8_sse2 },
  %case { ptr @trunc_6xi16_i8_sse2, i32 2, i64 2, i64 1, i64 6, i32 0, ptr @n.trunc_6xi16_i8_sse2 },
  %case { ptr @trunc_7xi16_i8_sse2, i32 2, i64 2, i64 1, i64 7, i32 0, ptr @n.trunc_7xi16_i8_sse2 },
  %case { ptr @trunc_9xi16_i8_sse2, i32 2, i64 2, i64 1, i64 9, i32 0, ptr @n.trunc_9xi16_i8_sse2 },
  %case { ptr @trunc_11xi16_i8_sse2, i32 2, i64 2, i64 1, i64 11, i32 0, ptr @n.trunc_11xi16_i8_sse2 },
  %case { ptr @trunc_13xi16_i8_sse2, i32 2, i64 2, i64 1, i64 13, i32 0, ptr @n.trunc_13xi16_i8_sse2 },
  %case { ptr @trunc_15xi16_i8_sse2, i32 2, i64 2, i64 1, i64 15, i32 0, ptr @n.trunc_15xi16_i8_sse2 },
  %case { ptr @trunc_3xi64_i32_sse2, i32 3, i64 8, i64 4, i64 3, i32 0, ptr @n.trunc_3xi64_i32_sse2 },
  %case { ptr @trunc_5xi64_i32_sse2, i32 3, i64 8, i64 4, i64 5, i32 0, ptr @n.trunc_5xi64_i32_sse2 },
  %case { ptr @trunc_6xi64_i32_sse2, i32 3, i64 8, i64 4, i64 6, i32 0, ptr @n.trunc_6xi64_i32_sse2 },
  %case { ptr @trunc_7xi64_i32_sse2, i32 3, i64 8, i64 4, i64 7, i32 0, ptr @n.trunc_7xi64_i32_sse2 },
  %case { ptr @trunc_9xi64_i32_sse2, i32 3, i64 8, i64 4, i64 9, i32 0, ptr @n.trunc_9xi64_i32_sse2 },
  %case { ptr @trunc_11xi64_i32_sse2, i32 3, i64 8, i64 4, i64 11, i32 0, ptr @n.trunc_11xi64_i32_sse2 },
  %case { ptr @trunc_13xi64_i32_sse2, i32 3, i64 8, i64 4, i64 13, i32 0, ptr @n.trunc_13xi64_i32_sse2 },
  %case { ptr @trunc_15xi64_i32_sse2, i32 3, i64 8, i64 4, i64 15, i32 0, ptr @n.trunc_15xi64_i32_sse2 },
  %case { ptr @trunc_3xi64_i16_sse2, i32 4, i64 8, i64 2, i64 3, i32 0, ptr @n.trunc_3xi64_i16_sse2 },
  %case { ptr @trunc_5xi64_i16_sse2, i32 4, i64 8, i64 2, i64 5, i32 0, ptr @n.trunc_5xi64_i16_sse2 },
  %case { ptr @trunc_6xi64_i16_sse2, i32 4, i64 8, i64 2, i64 6, i32 0, ptr @n.trunc_6xi64_i16_sse2 },
  %case { ptr @trunc_7xi64_i16_sse2, i32 4, i64 8, i64 2, i64 7, i32 0, ptr @n.trunc_7xi64_i16_sse2 },
  %case { ptr @trunc_9xi64_i16_sse2, i32 4, i64 8, i64 2, i64 9, i32 0, ptr @n.trunc_9xi64_i16_sse2 },
  %case { ptr @trunc_11xi64_i16_sse2, i32 4, i64 8, i64 2, i64 11, i32 0, ptr @n.trunc_11xi64_i16_sse2 },
  %case { ptr @trunc_13xi64_i16_sse2, i32 4, i64 8, i64 2, i64 13, i32 0, ptr @n.trunc_13xi64_i16_sse2 },
  %case { ptr @trunc_15xi64_i16_sse2, i32 4, i64 8, i64 2, i64 15, i32 0, ptr @n.trunc_15xi64_i16_sse2 },
  %case { ptr @sext_3xi8_i32_sse2, i32 5, i64 1, i64 4, i64 3, i32 0, ptr @n.sext_3xi8_i32_sse2 },
  %case { ptr @sext_5xi8_i32_sse2, i32 5, i64 1, i64 4, i64 5, i32 0, ptr @n.sext_5xi8_i32_sse2 },
  %case { ptr @sext_6xi8_i32_sse2, i32 5, i64 1, i64 4, i64 6, i32 0, ptr @n.sext_6xi8_i32_sse2 },
  %case { ptr @sext_7xi8_i32_sse2, i32 5, i64 1, i64 4, i64 7, i32 0, ptr @n.sext_7xi8_i32_sse2 },
  %case { ptr @sext_9xi8_i32_sse2, i32 5, i64 1, i64 4, i64 9, i32 0, ptr @n.sext_9xi8_i32_sse2 },
  %case { ptr @sext_11xi8_i32_sse2, i32 5, i64 1, i64 4, i64 11, i32 0, ptr @n.sext_11xi8_i32_sse2 },
  %case { ptr @sext_13xi8_i32_sse2, i32 5, i64 1, i64 4, i64 13, i32 0, ptr @n.sext_13xi8_i32_sse2 },
  %case { ptr @sext_15xi8_i32_sse2, i32 5, i64 1, i64 4, i64 15, i32 0, ptr @n.sext_15xi8_i32_sse2 },
  %case { ptr @zext_3xi16_i32_sse2, i32 6, i64 2, i64 4, i64 3, i32 0, ptr @n.zext_3xi16_i32_sse2 },
  %case { ptr @zext_5xi16_i32_sse2, i32 6, i64 2, i64 4, i64 5, i32 0, ptr @n.zext_5xi16_i32_sse2 },
  %case { ptr @zext_6xi16_i32_sse2, i32 6, i64 2, i64 4, i64 6, i32 0, ptr @n.zext_6xi16_i32_sse2 },
  %case { ptr @zext_7xi16_i32_sse2, i32 6, i64 2, i64 4, i64 7, i32 0, ptr @n.zext_7xi16_i32_sse2 },
  %case { ptr @zext_9xi16_i32_sse2, i32 6, i64 2, i64 4, i64 9, i32 0, ptr @n.zext_9xi16_i32_sse2 },
  %case { ptr @zext_11xi16_i32_sse2, i32 6, i64 2, i64 4, i64 11, i32 0, ptr @n.zext_11xi16_i32_sse2 },
  %case { ptr @zext_13xi16_i32_sse2, i32 6, i64 2, i64 4, i64 13, i32 0, ptr @n.zext_13xi16_i32_sse2 },
  %case { ptr @zext_15xi16_i32_sse2, i32 6, i64 2, i64 4, i64 15, i32 0, ptr @n.zext_15xi16_i32_sse2 },
  %case { ptr @sext_3xi8_i16_sse2, i32 7, i64 1, i64 2, i64 3, i32 0, ptr @n.sext_3xi8_i16_sse2 },
  %case { ptr @sext_5xi8_i16_sse2, i32 7, i64 1, i64 2, i64 5, i32 0, ptr @n.sext_5xi8_i16_sse2 },
  %case { ptr @sext_6xi8_i16_sse2, i32 7, i64 1, i64 2, i64 6, i32 0, ptr @n.sext_6xi8_i16_sse2 },
  %case { ptr @sext_7xi8_i16_sse2, i32 7, i64 1, i64 2, i64 7, i32 0, ptr @n.sext_7xi8_i16_sse2 },
  %case { ptr @sext_9xi8_i16_sse2, i32 7, i64 1, i64 2, i64 9, i32 0, ptr @n.sext_9xi8_i16_sse2 },
  %case { ptr @sext_11xi8_i16_sse2, i32 7, i64 1, i64 2, i64 11, i32 0, ptr @n.sext_11xi8_i16_sse2 },
  %case { ptr @sext_13xi8_i16_sse2, i32 7, i64 1, i64 2, i64 13, i32 0, ptr @n.sext_13xi8_i16_sse2 },
  %case { ptr @sext_15xi8_i16_sse2, i32 7, i64 1, i64 2, i64 15, i32 0, ptr @n.sext_15xi8_i16_sse2 },
  %case { ptr @zext_3xi8_i64_sse2, i32 8, i64 1, i64 8, i64 3, i32 0, ptr @n.zext_3xi8_i64_sse2 },
  %case { ptr @zext_5xi8_i64_sse2, i32 8, i64 1, i64 8, i64 5, i32 0, ptr @n.zext_5xi8_i64_sse2 },
  %case { ptr @zext_6xi8_i64_sse2, i32 8, i64 1, i64 8, i64 6, i32 0, ptr @n.zext_6xi8_i64_sse2 },
  %case { ptr @zext_7xi8_i64_sse2, i32 8, i64 1, i64 8, i64 7, i32 0, ptr @n.zext_7xi8_i64_sse2 },
  %case { ptr @zext_9xi8_i64_sse2, i32 8, i64 1, i64 8, i64 9, i32 0, ptr @n.zext_9xi8_i64_sse2 },
  %case { ptr @zext_11xi8_i64_sse2, i32 8, i64 1, i64 8, i64 11, i32 0, ptr @n.zext_11xi8_i64_sse2 },
  %case { ptr @zext_13xi8_i64_sse2, i32 8, i64 1, i64 8, i64 13, i32 0, ptr @n.zext_13xi8_i64_sse2 },
  %case { ptr @zext_15xi8_i64_sse2, i32 8, i64 1, i64 8, i64 15, i32 0, ptr @n.zext_15xi8_i64_sse2 },
  %case { ptr @trunc_3xi32_i16_avx2, i32 0, i64 4, i64 2, i64 3, i32 1, ptr @n.trunc_3xi32_i16_avx2 },
  %case { ptr @trunc_5xi32_i16_avx2, i32 0, i64 4, i64 2, i64 5, i32 1, ptr @n.trunc_5xi32_i16_avx2 },
  %case { ptr @trunc_6xi32_i16_avx2, i32 0, i64 4, i64 2, i64 6, i32 1, ptr @n.trunc_6xi32_i16_avx2 },
  %case { ptr @trunc_7xi32_i16_avx2, i32 0, i64 4, i64 2, i64 7, i32 1, ptr @n.trunc_7xi32_i16_avx2 },
  %case { ptr @trunc_9xi32_i16_avx2, i32 0, i64 4, i64 2, i64 9, i32 1, ptr @n.trunc_9xi32_i16_avx2 },
  %case { ptr @trunc_11xi32_i16_avx2, i32 0, i64 4, i64 2, i64 11, i32 1, ptr @n.trunc_11xi32_i16_avx2 },
  %case { ptr @trunc_13xi32_i16_avx2, i32 0, i64 4, i64 2, i64 13, i32 1, ptr @n.trunc_13xi32_i16_avx2 },
  %case { ptr @trunc_15xi32_i16_avx2, i32 0, i64 4, i64 2, i64 15, i32 1, ptr @n.trunc_15xi32_i16_avx2 },
  %case { ptr @trunc_3xi32_i8_avx2, i32 1, i64 4, i64 1, i64 3, i32 1, ptr @n.trunc_3xi32_i8_avx2 },
  %case { ptr @trunc_5xi32_i8_avx2, i32 1, i64 4, i64 1, i64 5, i32 1, ptr @n.trunc_5xi32_i8_avx2 },
  %case { ptr @trunc_6xi32_i8_avx2, i32 1, i64 4, i64 1, i64 6, i32 1, ptr @n.trunc_6xi32_i8_avx2 },
  %case { ptr @trunc_7xi32_i8_avx2, i32 1, i64 4, i64 1, i64 7, i32 1, ptr @n.trunc_7xi32_i8_avx2 },
  %case { ptr @trunc_9xi32_i8_avx2, i32 1, i64 4, i64 1, i64 9, i32 1, ptr @n.trunc_9xi32_i8_avx2 },
  %case { ptr @trunc_11xi32_i8_avx2, i32 1, i64 4, i64 1, i64 11, i32 1, ptr @n.trunc_11xi32_i8_avx2 },
  %case { ptr @trunc_13xi32_i8_avx2, i32 1, i64 4, i64 1, i64 13, i32 1, ptr @n.trunc_13xi32_i8_avx2 },
  %case { ptr @trunc_15xi32_i8_avx2, i32 1, i64 4, i64 1, i64 15, i32 1, ptr @n.trunc_15xi32_i8_avx2 },
  %case { ptr @trunc_3xi16_i8_avx2, i32 2, i64 2, i64 1, i64 3, i32 1, ptr @n.trunc_3xi16_i8_avx2 },
  %case { ptr @trunc_5xi16_i8_avx2, i32 2, i64 2, i64 1, i64 5, i32 1, ptr @n.trunc_5xi16_i8_avx2 },
  %case { ptr @trunc_6xi16_i8_avx2, i32 2, i64 2, i64 1, i64 6, i32 1, ptr @n.trunc_6xi16_i8_avx2 },
  %case { ptr @trunc_7xi16_i8_avx2, i32 2, i64 2, i64 1, i64 7, i32 1, ptr @n.trunc_7xi16_i8_avx2 },
  %case { ptr @trunc_9xi16_i8_avx2, i32 2, i64 2, i64 1, i64 9, i32 1, ptr @n.trunc_9xi16_i8_avx2 },
  %case { ptr @trunc_11xi16_i8_avx2, i32 2, i64 2, i64 1, i64 11, i32 1, ptr @n.trunc_11xi16_i8_avx2 },
  %case { ptr @trunc_13xi16_i8_avx2, i32 2, i64 2, i64 1, i64 13, i32 1, ptr @n.trunc_13xi16_i8_avx2 },
  %case { ptr @trunc_15xi16_i8_avx2, i32 2, i64 2, i64 1, i64 15, i32 1, ptr @n.trunc_15xi16_i8_avx2 },
  %case { ptr @trunc_3xi64_i32_avx2, i32 3, i64 8, i64 4, i64 3, i32 1, ptr @n.trunc_3xi64_i32_avx2 },
  %case { ptr @trunc_5xi64_i32_avx2, i32 3, i64 8, i64 4, i64 5, i32 1, ptr @n.trunc_5xi64_i32_avx2 },
  %case { ptr @trunc_6xi64_i32_avx2, i32 3, i64 8, i64 4, i64 6, i32 1, ptr @n.trunc_6xi64_i32_avx2 },
  %case { ptr @trunc_7xi64_i32_avx2, i32 3, i64 8, i64 4, i64 7, i32 1, ptr @n.trunc_7xi64_i32_avx2 },
  %case { ptr @trunc_9xi64_i32_avx2, i32 3, i64 8, i64 4, i64 9, i32 1, ptr @n.trunc_9xi64_i32_avx2 },
  %case { ptr @trunc_11xi64_i32_avx2, i32 3, i64 8, i64 4, i64 11, i32 1, ptr @n.trunc_11xi64_i32_avx2 },
  %case { ptr @trunc_13xi64_i32_avx2, i32 3, i64 8, i64 4, i64 13, i32 1, ptr @n.trunc_13xi64_i32_avx2 },
  %case { ptr @trunc_15xi64_i32_avx2, i32 3, i64 8, i64 4, i64 15, i32 1, ptr @n.trunc_15xi64_i32_avx2 },
  %case { ptr @trunc_3xi64_i16_avx2, i32 4, i64 8, i64 2, i64 3, i32 1, ptr @n.trunc_3xi64_i16_avx2 },
  %case { ptr @trunc_5xi64_i16_avx2, i32 4, i64 8, i64 2, i64 5, i32 1, ptr @n.trunc_5xi64_i16_avx2 },
  %case { ptr @trunc_6xi64_i16_avx2, i32 4, i64 8, i64 2, i64 6, i32 1, ptr @n.trunc_6xi64_i16_avx2 },
  %case { ptr @trunc_7xi64_i16_avx2, i32 4, i64 8, i64 2, i64 7, i32 1, ptr @n.trunc_7xi64_i16_avx2 },
  %case { ptr @trunc_9xi64_i16_avx2, i32 4, i64 8, i64 2, i64 9, i32 1, ptr @n.trunc_9xi64_i16_avx2 },
  %case { ptr @trunc_11xi64_i16_avx2, i32 4, i64 8, i64 2, i64 11, i32 1, ptr @n.trunc_11xi64_i16_avx2 },
  %case { ptr @trunc_13xi64_i16_avx2, i32 4, i64 8, i64 2, i64 13, i32 1, ptr @n.trunc_13xi64_i16_avx2 },
  %case { ptr @trunc_15xi64_i16_avx2, i32 4, i64 8, i64 2, i64 15, i32 1, ptr @n.trunc_15xi64_i16_avx2 },
  %case { ptr @sext_3xi8_i32_avx2, i32 5, i64 1, i64 4, i64 3, i32 1, ptr @n.sext_3xi8_i32_avx2 },
  %case { ptr @sext_5xi8_i32_avx2, i32 5, i64 1, i64 4, i64 5, i32 1, ptr @n.sext_5xi8_i32_avx2 },
  %case { ptr @sext_6xi8_i32_avx2, i32 5, i64 1, i64 4, i64 6, i32 1, ptr @n.sext_6xi8_i32_avx2 },
  %case { ptr @sext_7xi8_i32_avx2, i32 5, i64 1, i64 4, i64 7, i32 1, ptr @n.sext_7xi8_i32_avx2 },
  %case { ptr @sext_9xi8_i32_avx2, i32 5, i64 1, i64 4, i64 9, i32 1, ptr @n.sext_9xi8_i32_avx2 },
  %case { ptr @sext_11xi8_i32_avx2, i32 5, i64 1, i64 4, i64 11, i32 1, ptr @n.sext_11xi8_i32_avx2 },
  %case { ptr @sext_13xi8_i32_avx2, i32 5, i64 1, i64 4, i64 13, i32 1, ptr @n.sext_13xi8_i32_avx2 },
  %case { ptr @sext_15xi8_i32_avx2, i32 5, i64 1, i64 4, i64 15, i32 1, ptr @n.sext_15xi8_i32_avx2 },
  %case { ptr @zext_3xi16_i32_avx2, i32 6, i64 2, i64 4, i64 3, i32 1, ptr @n.zext_3xi16_i32_avx2 },
  %case { ptr @zext_5xi16_i32_avx2, i32 6, i64 2, i64 4, i64 5, i32 1, ptr @n.zext_5xi16_i32_avx2 },
  %case { ptr @zext_6xi16_i32_avx2, i32 6, i64 2, i64 4, i64 6, i32 1, ptr @n.zext_6xi16_i32_avx2 },
  %case { ptr @zext_7xi16_i32_avx2, i32 6, i64 2, i64 4, i64 7, i32 1, ptr @n.zext_7xi16_i32_avx2 },
  %case { ptr @zext_9xi16_i32_avx2, i32 6, i64 2, i64 4, i64 9, i32 1, ptr @n.zext_9xi16_i32_avx2 },
  %case { ptr @zext_11xi16_i32_avx2, i32 6, i64 2, i64 4, i64 11, i32 1, ptr @n.zext_11xi16_i32_avx2 },
  %case { ptr @zext_13xi16_i32_avx2, i32 6, i64 2, i64 4, i64 13, i32 1, ptr @n.zext_13xi16_i32_avx2 },
  %case { ptr @zext_15xi16_i32_avx2, i32 6, i64 2, i64 4, i64 15, i32 1, ptr @n.zext_15xi16_i32_avx2 },
  %case { ptr @sext_3xi8_i16_avx2, i32 7, i64 1, i64 2, i64 3, i32 1, ptr @n.sext_3xi8_i16_avx2 },
  %case { ptr @sext_5xi8_i16_avx2, i32 7, i64 1, i64 2, i64 5, i32 1, ptr @n.sext_5xi8_i16_avx2 },
  %case { ptr @sext_6xi8_i16_avx2, i32 7, i64 1, i64 2, i64 6, i32 1, ptr @n.sext_6xi8_i16_avx2 },
  %case { ptr @sext_7xi8_i16_avx2, i32 7, i64 1, i64 2, i64 7, i32 1, ptr @n.sext_7xi8_i16_avx2 },
  %case { ptr @sext_9xi8_i16_avx2, i32 7, i64 1, i64 2, i64 9, i32 1, ptr @n.sext_9xi8_i16_avx2 },
  %case { ptr @sext_11xi8_i16_avx2, i32 7, i64 1, i64 2, i64 11, i32 1, ptr @n.sext_11xi8_i16_avx2 },
  %case { ptr @sext_13xi8_i16_avx2, i32 7, i64 1, i64 2, i64 13, i32 1, ptr @n.sext_13xi8_i16_avx2 },
  %case { ptr @sext_15xi8_i16_avx2, i32 7, i64 1, i64 2, i64 15, i32 1, ptr @n.sext_15xi8_i16_avx2 },
  %case { ptr @zext_3xi8_i64_avx2, i32 8, i64 1, i64 8, i64 3, i32 1, ptr @n.zext_3xi8_i64_avx2 },
  %case { ptr @zext_5xi8_i64_avx2, i32 8, i64 1, i64 8, i64 5, i32 1, ptr @n.zext_5xi8_i64_avx2 },
  %case { ptr @zext_6xi8_i64_avx2, i32 8, i64 1, i64 8, i64 6, i32 1, ptr @n.zext_6xi8_i64_avx2 },
  %case { ptr @zext_7xi8_i64_avx2, i32 8, i64 1, i64 8, i64 7, i32 1, ptr @n.zext_7xi8_i64_avx2 },
  %case { ptr @zext_9xi8_i64_avx2, i32 8, i64 1, i64 8, i64 9, i32 1, ptr @n.zext_9xi8_i64_avx2 },
  %case { ptr @zext_11xi8_i64_avx2, i32 8, i64 1, i64 8, i64 11, i32 1, ptr @n.zext_11xi8_i64_avx2 },
  %case { ptr @zext_13xi8_i64_avx2, i32 8, i64 1, i64 8, i64 13, i32 1, ptr @n.zext_13xi8_i64_avx2 },
  %case { ptr @zext_15xi8_i64_avx2, i32 8, i64 1, i64 8, i64 15, i32 1, ptr @n.zext_15xi8_i64_avx2 }
]

define internal i1 @expect_trunc_32_16(ptr %src, ptr %dst, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %all.next, %loop ]
  %ps = getelementptr i32, ptr %src, i64 %k
  %v = load i32, ptr %ps
  %c = trunc i32 %v to i16
  %pd = getelementptr i16, ptr %dst, i64 %k
  %r = load i16, ptr %pd
  %ok = icmp eq i16 %r, %c
  %all.next = and i1 %all, %ok
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %all.next
}

define internal i1 @expect_trunc_32_8(ptr %src, ptr %dst, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %all.next, %loop ]
  %ps = getelementptr i32, ptr %src, i64 %k
  %v = load i32, ptr %ps
  %c = trunc i32 %v to i8
  %pd = getelementptr i8, ptr %dst, i64 %k
  %r = load i8, ptr %pd
  %ok = icmp eq i8 %r, %c
  %all.next = and i1 %all, %ok
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %all.next
}

define internal i1 @expect_trunc_16_8(ptr %src, ptr %dst, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %all.next, %loop ]
  %ps = getelementptr i16, ptr %src, i64 %k
  %v = load i16, ptr %ps
  %c = trunc i16 %v to i8
  %pd = getelementptr i8, ptr %dst, i64 %k
  %r = load i8, ptr %pd
  %ok = icmp eq i8 %r, %c
  %all.next = and i1 %all, %ok
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %all.next
}

define internal i1 @expect_trunc_64_32(ptr %src, ptr %dst, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %all.next, %loop ]
  %ps = getelementptr i64, ptr %src, i64 %k
  %v = load i64, ptr %ps
  %c = trunc i64 %v to i32
  %pd = getelementptr i32, ptr %dst, i64 %k
  %r = load i32, ptr %pd
  %ok = icmp eq i32 %r, %c
  %all.next = and i1 %all, %ok
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %all.next
}

define internal i1 @expect_trunc_64_16(ptr %src, ptr %dst, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %all.next, %loop ]
  %ps = getelementptr i64, ptr %src, i64 %k
  %v = load i64, ptr %ps
  %c = trunc i64 %v to i16
  %pd = getelementptr i16, ptr %dst, i64 %k
  %r = load i16, ptr %pd
  %ok = icmp eq i16 %r, %c
  %all.next = and i1 %all, %ok
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %all.next
}

define internal i1 @expect_sext_8_32(ptr %src, ptr %dst, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %all.next, %loop ]
  %ps = getelementptr i8, ptr %src, i64 %k
  %v = load i8, ptr %ps
  %c = sext i8 %v to i32
  %pd = getelementptr i32, ptr %dst, i64 %k
  %r = load i32, ptr %pd
  %ok = icmp eq i32 %r, %c
  %all.next = and i1 %all, %ok
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %all.next
}

define internal i1 @expect_zext_16_32(ptr %src, ptr %dst, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %all.next, %loop ]
  %ps = getelementptr i16, ptr %src, i64 %k
  %v = load i16, ptr %ps
  %c = zext i16 %v to i32
  %pd = getelementptr i32, ptr %dst, i64 %k
  %r = load i32, ptr %pd
  %ok = icmp eq i32 %r, %c
  %all.next = and i1 %all, %ok
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %all.next
}

define internal i1 @expect_sext_8_16(ptr %src, ptr %dst, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %all.next, %loop ]
  %ps = getelementptr i8, ptr %src, i64 %k
  %v = load i8, ptr %ps
  %c = sext i8 %v to i16
  %pd = getelementptr i16, ptr %dst, i64 %k
  %r = load i16, ptr %pd
  %ok = icmp eq i16 %r, %c
  %all.next = and i1 %all, %ok
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %all.next
}

define internal i1 @expect_zext_8_64(ptr %src, ptr %dst, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %all.next, %loop ]
  %ps = getelementptr i8, ptr %src, i64 %k
  %v = load i8, ptr %ps
  %c = zext i8 %v to i64
  %pd = getelementptr i64, ptr %dst, i64 %k
  %r = load i64, ptr %pd
  %ok = icmp eq i64 %r, %c
  %all.next = and i1 %all, %ok
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %all.next
}

define internal i1 @expect(i32 %op, ptr %src, ptr %dst, i64 %n) {
entry:
  switch i32 %op, label %op0 [
    i32 0, label %op0
    i32 1, label %op1
    i32 2, label %op2
    i32 3, label %op3
    i32 4, label %op4
    i32 5, label %op5
    i32 6, label %op6
    i32 7, label %op7
    i32 8, label %op8
  ]
op0:
  %r0 = call i1 @expect_trunc_32_16(ptr %src, ptr %dst, i64 %n)
  ret i1 %r0
op1:
  %r1 = call i1 @expect_trunc_32_8(ptr %src, ptr %dst, i64 %n)
  ret i1 %r1
op2:
  %r2 = call i1 @expect_trunc_16_8(ptr %src, ptr %dst, i64 %n)
  ret i1 %r2
op3:
  %r3 = call i1 @expect_trunc_64_32(ptr %src, ptr %dst, i64 %n)
  ret i1 %r3
op4:
  %r4 = call i1 @expect_trunc_64_16(ptr %src, ptr %dst, i64 %n)
  ret i1 %r4
op5:
  %r5 = call i1 @expect_sext_8_32(ptr %src, ptr %dst, i64 %n)
  ret i1 %r5
op6:
  %r6 = call i1 @expect_zext_16_32(ptr %src, ptr %dst, i64 %n)
  ret i1 %r6
op7:
  %r7 = call i1 @expect_sext_8_16(ptr %src, ptr %dst, i64 %n)
  ret i1 %r7
op8:
  %r8 = call i1 @expect_zext_8_64(ptr %src, ptr %dst, i64 %n)
  ret i1 %r8
}

; Two pages, the second without access: the address `bytes` before it.
define internal ptr @guarded(i64 %bytes) {
entry:
  %p = call ptr @mmap(ptr null, i64 8192, i32 3, i32 34, i32 -1, i64 0)
  %second = getelementptr i8, ptr %p, i64 4096
  %ignored = call i32 @mprotect(ptr %second, i64 4096, i32 0)
  %start = sub i64 0, %bytes
  %q = getelementptr i8, ptr %second, i64 %start
  ret ptr %q
}

define internal void @run(ptr %case, ptr %src.page, ptr %dst.page) {
entry:
  %fp = getelementptr %case, ptr %case, i64 0, i32 0
  %f = load ptr, ptr %fp
  %opp = getelementptr %case, ptr %case, i64 0, i32 1
  %op = load i32, ptr %opp
  %ap = getelementptr %case, ptr %case, i64 0, i32 2
  %a = load i64, ptr %ap
  %bp = getelementptr %case, ptr %case, i64 0, i32 3
  %b = load i64, ptr %bp
  %np = getelementptr %case, ptr %case, i64 0, i32 4
  %n = load i64, ptr %np
  %namep = getelementptr %case, ptr %case, i64 0, i32 6
  %name = load ptr, ptr %namep
  %src.bytes = mul i64 %a, %n
  %dst.bytes = mul i64 %b, %n
  %src.start = sub i64 0, %src.bytes
  %dst.start = sub i64 0, %dst.bytes
  %src = getelementptr i8, ptr %src.page, i64 %src.start
  %dst = getelementptr i8, ptr %dst.page, i64 %dst.start
  br label %trial
trial:
  %t = phi i64 [ 0, %entry ], [ %t.next, %next ]
  br label %fill
fill:
  %i = phi i64 [ 0, %trial ], [ %i.next, %fill ]
  %x0 = mul i64 %i, 2654435761
  %x1 = mul i64 %t, 40503
  %x2 = add i64 %x0, %x1
  %x3 = lshr i64 %x2, 13
  %x4 = xor i64 %x3, %x2
  %byte = trunc i64 %x4 to i8
  %ps = getelementptr i8, ptr %src, i64 %i
  store i8 %byte, ptr %ps
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, %src.bytes
  br i1 %i.done, label %call, label %fill
call:
  call void %f(ptr %src, ptr %dst)
  %ok = call i1 @expect(i32 %op, ptr %src, ptr %dst, i64 %n)
  br i1 %ok, label %next, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %next
next:
  %t.next = add i64 %t, 1
  %t.done = icmp eq i64 %t.next, 256
  br i1 %t.done, label %exit, label %trial
exit:
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %src.page = call ptr @guarded(i64 0)
  %dst.page = call ptr @guarded(i64 0)
  %has = icmp sgt i32 %argc, 1
  br i1 %has, label %argument, label %start
argument:
  %ap = getelementptr ptr, ptr %argv, i64 1
  %arg = load ptr, ptr %ap
  %c = call i32 @strcmp(ptr %arg, ptr @s.avx2)
  %is = icmp eq i32 %c, 0
  %l = zext i1 %is to i32
  br label %start
start:
  %level = phi i32 [ 0, %entry ], [ %l, %argument ]
  br label %loop
loop:
  %i = phi i64 [ 0, %start ], [ %i.next, %loop.next ]
  %case = getelementptr %case, ptr @cases, i64 %i
  %needp = getelementptr %case, ptr %case, i64 0, i32 5
  %need = load i32, ptr %needp
  %runs = icmp sle i32 %need, %level
  br i1 %runs, label %go, label %loop.next
go:
  call void @run(ptr %case, ptr %src.page, ptr %dst.page)
  br label %loop.next
loop.next:
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, 144
  br i1 %i.done, label %end, label %loop
end:
  %f = load i32, ptr @failures
  ret i32 %f
}
