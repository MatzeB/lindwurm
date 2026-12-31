target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of narrow_loads.ll and its llc copy (`ref_`) with a
; fresh 16-byte buffer on pairs of edge and pseudo-random values, and
; reports each function whose result or buffer differs.

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare i64 @s8_s8at0_l32_zb(ptr, i64, i64)
declare i64 @ref_s8_s8at0_l32_zb(ptr, i64, i64)
declare i64 @s8_s8at0_l32_ch(ptr, i64, i64)
declare i64 @ref_s8_s8at0_l32_ch(ptr, i64, i64)
declare i64 @s8_s8at0_l64_cb(ptr, i64, i64)
declare i64 @ref_s8_s8at0_l64_cb(ptr, i64, i64)
declare i64 @s8_s8at1_l32_m7(ptr, i64, i64)
declare i64 @ref_s8_s8at1_l32_m7(ptr, i64, i64)
declare i64 @s8_s8at1_l64_mh(ptr, i64, i64)
declare i64 @ref_s8_s8at1_l64_mh(ptr, i64, i64)
declare i64 @s8_s8at2_l32_mb(ptr, i64, i64)
declare i64 @ref_s8_s8at2_l32_mb(ptr, i64, i64)
declare i64 @s8_s8at2_l64_sh(ptr, i64, i64)
declare i64 @ref_s8_s8at2_l64_sh(ptr, i64, i64)
declare i64 @s8_s8at3_l32_sb(ptr, i64, i64)
declare i64 @ref_s8_s8at3_l32_sb(ptr, i64, i64)
declare i64 @s8_s8at3_l64_zb(ptr, i64, i64)
declare i64 @ref_s8_s8at3_l64_zb(ptr, i64, i64)
declare i64 @s8_s8at3_l64_ch(ptr, i64, i64)
declare i64 @ref_s8_s8at3_l64_ch(ptr, i64, i64)
declare i64 @s8_s16at0_l32_cb(ptr, i64, i64)
declare i64 @ref_s8_s16at0_l32_cb(ptr, i64, i64)
declare i64 @s8_s16at0_l64_m7(ptr, i64, i64)
declare i64 @ref_s8_s16at0_l64_m7(ptr, i64, i64)
declare i64 @s8_s16at1_l32_mh(ptr, i64, i64)
declare i64 @ref_s8_s16at1_l32_mh(ptr, i64, i64)
declare i64 @s8_s16at0_l64_mb(ptr, i64, i64)
declare i64 @ref_s8_s16at0_l64_mb(ptr, i64, i64)
declare i64 @s8_s16at2_l32_sh(ptr, i64, i64)
declare i64 @ref_s8_s16at2_l32_sh(ptr, i64, i64)
declare i64 @s8_s16at2_l64_sb(ptr, i64, i64)
declare i64 @ref_s8_s16at2_l64_sb(ptr, i64, i64)
declare i64 @s8_s16at3_l32_zb(ptr, i64, i64)
declare i64 @ref_s8_s16at3_l32_zb(ptr, i64, i64)
declare i64 @s8_s16at0_l32_ch(ptr, i64, i64)
declare i64 @ref_s8_s16at0_l32_ch(ptr, i64, i64)
declare i64 @s8_s16at3_l64_cb(ptr, i64, i64)
declare i64 @ref_s8_s16at3_l64_cb(ptr, i64, i64)
declare i64 @s8_s32at0_l32_m7(ptr, i64, i64)
declare i64 @ref_s8_s32at0_l32_m7(ptr, i64, i64)
declare i64 @s8_s32at0_l64_mh(ptr, i64, i64)
declare i64 @ref_s8_s32at0_l64_mh(ptr, i64, i64)
declare i64 @s8_s32at0_l32_mb(ptr, i64, i64)
declare i64 @ref_s8_s32at0_l32_mb(ptr, i64, i64)
declare i64 @s8_s32at1_l64_sh(ptr, i64, i64)
declare i64 @ref_s8_s32at1_l64_sh(ptr, i64, i64)
declare i64 @s8_s32at0_l32_sb(ptr, i64, i64)
declare i64 @ref_s8_s32at0_l32_sb(ptr, i64, i64)
declare i64 @s8_s32at2_l64_zb(ptr, i64, i64)
declare i64 @ref_s8_s32at2_l64_zb(ptr, i64, i64)
declare i64 @s8_s32at0_l64_ch(ptr, i64, i64)
declare i64 @ref_s8_s32at0_l64_ch(ptr, i64, i64)
declare i64 @s8_s32at3_l32_cb(ptr, i64, i64)
declare i64 @ref_s8_s32at3_l32_cb(ptr, i64, i64)
declare i64 @s8_s32at0_l64_m7(ptr, i64, i64)
declare i64 @ref_s8_s32at0_l64_m7(ptr, i64, i64)
declare i64 @s16_s8at0_l32_mh(ptr, i64, i64)
declare i64 @ref_s16_s8at0_l32_mh(ptr, i64, i64)
declare i64 @s16_s8at0_l64_mb(ptr, i64, i64)
declare i64 @ref_s16_s8at0_l64_mb(ptr, i64, i64)
declare i64 @s16_s8at1_l32_sh(ptr, i64, i64)
declare i64 @ref_s16_s8at1_l32_sh(ptr, i64, i64)
declare i64 @s16_s8at1_l64_sb(ptr, i64, i64)
declare i64 @ref_s16_s8at1_l64_sb(ptr, i64, i64)
declare i64 @s16_s8at2_l32_zb(ptr, i64, i64)
declare i64 @ref_s16_s8at2_l32_zb(ptr, i64, i64)
declare i64 @s16_s8at2_l32_ch(ptr, i64, i64)
declare i64 @ref_s16_s8at2_l32_ch(ptr, i64, i64)
declare i64 @s16_s8at2_l64_cb(ptr, i64, i64)
declare i64 @ref_s16_s8at2_l64_cb(ptr, i64, i64)
declare i64 @s16_s8at3_l32_m7(ptr, i64, i64)
declare i64 @ref_s16_s8at3_l32_m7(ptr, i64, i64)
declare i64 @s16_s8at3_l64_mh(ptr, i64, i64)
declare i64 @ref_s16_s8at3_l64_mh(ptr, i64, i64)
declare i64 @s16_s16at0_l32_mb(ptr, i64, i64)
declare i64 @ref_s16_s16at0_l32_mb(ptr, i64, i64)
declare i64 @s16_s16at0_l64_sh(ptr, i64, i64)
declare i64 @ref_s16_s16at0_l64_sh(ptr, i64, i64)
declare i64 @s16_s16at0_l32_sb(ptr, i64, i64)
declare i64 @ref_s16_s16at0_l32_sb(ptr, i64, i64)
declare i64 @s16_s16at1_l64_zb(ptr, i64, i64)
declare i64 @ref_s16_s16at1_l64_zb(ptr, i64, i64)
declare i64 @s16_s16at0_l64_ch(ptr, i64, i64)
declare i64 @ref_s16_s16at0_l64_ch(ptr, i64, i64)
declare i64 @s16_s16at2_l32_cb(ptr, i64, i64)
declare i64 @ref_s16_s16at2_l32_cb(ptr, i64, i64)
declare i64 @s16_s16at2_l64_m7(ptr, i64, i64)
declare i64 @ref_s16_s16at2_l64_m7(ptr, i64, i64)
declare i64 @s16_s16at3_l32_mh(ptr, i64, i64)
declare i64 @ref_s16_s16at3_l32_mh(ptr, i64, i64)
declare i64 @s16_s16at0_l64_mb(ptr, i64, i64)
declare i64 @ref_s16_s16at0_l64_mb(ptr, i64, i64)
declare i64 @s16_s32at0_l32_sh(ptr, i64, i64)
declare i64 @ref_s16_s32at0_l32_sh(ptr, i64, i64)
declare i64 @s16_s32at0_l64_sb(ptr, i64, i64)
declare i64 @ref_s16_s32at0_l64_sb(ptr, i64, i64)
declare i64 @s16_s32at1_l32_zb(ptr, i64, i64)
declare i64 @ref_s16_s32at1_l32_zb(ptr, i64, i64)
declare i64 @s16_s32at0_l32_ch(ptr, i64, i64)
declare i64 @ref_s16_s32at0_l32_ch(ptr, i64, i64)
declare i64 @s16_s32at1_l64_cb(ptr, i64, i64)
declare i64 @ref_s16_s32at1_l64_cb(ptr, i64, i64)
declare i64 @s16_s32at0_l32_m7(ptr, i64, i64)
declare i64 @ref_s16_s32at0_l32_m7(ptr, i64, i64)
declare i64 @s16_s32at2_l64_mh(ptr, i64, i64)
declare i64 @ref_s16_s32at2_l64_mh(ptr, i64, i64)
declare i64 @s16_s32at0_l32_mb(ptr, i64, i64)
declare i64 @ref_s16_s32at0_l32_mb(ptr, i64, i64)
declare i64 @s16_s32at3_l64_sh(ptr, i64, i64)
declare i64 @ref_s16_s32at3_l64_sh(ptr, i64, i64)
declare i64 @s32_s8at0_l32_sb(ptr, i64, i64)
declare i64 @ref_s32_s8at0_l32_sb(ptr, i64, i64)
declare i64 @s32_s8at0_l64_zb(ptr, i64, i64)
declare i64 @ref_s32_s8at0_l64_zb(ptr, i64, i64)
declare i64 @s32_s8at0_l64_ch(ptr, i64, i64)
declare i64 @ref_s32_s8at0_l64_ch(ptr, i64, i64)
declare i64 @s32_s8at1_l32_cb(ptr, i64, i64)
declare i64 @ref_s32_s8at1_l32_cb(ptr, i64, i64)
declare i64 @s32_s8at1_l64_m7(ptr, i64, i64)
declare i64 @ref_s32_s8at1_l64_m7(ptr, i64, i64)
declare i64 @s32_s8at2_l32_mh(ptr, i64, i64)
declare i64 @ref_s32_s8at2_l32_mh(ptr, i64, i64)
declare i64 @s32_s8at2_l64_mb(ptr, i64, i64)
declare i64 @ref_s32_s8at2_l64_mb(ptr, i64, i64)
declare i64 @s32_s8at3_l32_sh(ptr, i64, i64)
declare i64 @ref_s32_s8at3_l32_sh(ptr, i64, i64)
declare i64 @s32_s8at3_l64_sb(ptr, i64, i64)
declare i64 @ref_s32_s8at3_l64_sb(ptr, i64, i64)
declare i64 @s32_s16at0_l32_zb(ptr, i64, i64)
declare i64 @ref_s32_s16at0_l32_zb(ptr, i64, i64)
declare i64 @s32_s16at0_l32_ch(ptr, i64, i64)
declare i64 @ref_s32_s16at0_l32_ch(ptr, i64, i64)
declare i64 @s32_s16at0_l64_cb(ptr, i64, i64)
declare i64 @ref_s32_s16at0_l64_cb(ptr, i64, i64)
declare i64 @s32_s16at0_l32_m7(ptr, i64, i64)
declare i64 @ref_s32_s16at0_l32_m7(ptr, i64, i64)
declare i64 @s32_s16at1_l64_mh(ptr, i64, i64)
declare i64 @ref_s32_s16at1_l64_mh(ptr, i64, i64)
declare i64 @s32_s16at2_l32_mb(ptr, i64, i64)
declare i64 @ref_s32_s16at2_l32_mb(ptr, i64, i64)
declare i64 @s32_s16at2_l64_sh(ptr, i64, i64)
declare i64 @ref_s32_s16at2_l64_sh(ptr, i64, i64)
declare i64 @s32_s16at0_l32_sb(ptr, i64, i64)
declare i64 @ref_s32_s16at0_l32_sb(ptr, i64, i64)
declare i64 @s32_s16at3_l64_zb(ptr, i64, i64)
declare i64 @ref_s32_s16at3_l64_zb(ptr, i64, i64)
declare i64 @s32_s16at0_l64_ch(ptr, i64, i64)
declare i64 @ref_s32_s16at0_l64_ch(ptr, i64, i64)
declare i64 @s32_s32at0_l32_cb(ptr, i64, i64)
declare i64 @ref_s32_s32at0_l32_cb(ptr, i64, i64)
declare i64 @s32_s32at0_l64_m7(ptr, i64, i64)
declare i64 @ref_s32_s32at0_l64_m7(ptr, i64, i64)
declare i64 @s32_s32at1_l32_mh(ptr, i64, i64)
declare i64 @ref_s32_s32at1_l32_mh(ptr, i64, i64)
declare i64 @s32_s32at0_l64_mb(ptr, i64, i64)
declare i64 @ref_s32_s32at0_l64_mb(ptr, i64, i64)
declare i64 @s32_s32at2_l32_sh(ptr, i64, i64)
declare i64 @ref_s32_s32at2_l32_sh(ptr, i64, i64)
declare i64 @s32_s32at0_l64_sb(ptr, i64, i64)
declare i64 @ref_s32_s32at0_l64_sb(ptr, i64, i64)
declare i64 @s32_s32at3_l32_zb(ptr, i64, i64)
declare i64 @ref_s32_s32at3_l32_zb(ptr, i64, i64)
declare i64 @s32_s32at0_l32_ch(ptr, i64, i64)
declare i64 @ref_s32_s32at0_l32_ch(ptr, i64, i64)
declare i64 @s32_s32at3_l64_cb(ptr, i64, i64)
declare i64 @ref_s32_s32at3_l64_cb(ptr, i64, i64)
declare i64 @s64_s8at0_l32_m7(ptr, i64, i64)
declare i64 @ref_s64_s8at0_l32_m7(ptr, i64, i64)
declare i64 @s64_s8at0_l64_mh(ptr, i64, i64)
declare i64 @ref_s64_s8at0_l64_mh(ptr, i64, i64)
declare i64 @s64_s8at1_l32_mb(ptr, i64, i64)
declare i64 @ref_s64_s8at1_l32_mb(ptr, i64, i64)
declare i64 @s64_s8at1_l64_sh(ptr, i64, i64)
declare i64 @ref_s64_s8at1_l64_sh(ptr, i64, i64)
declare i64 @s64_s8at2_l32_sb(ptr, i64, i64)
declare i64 @ref_s64_s8at2_l32_sb(ptr, i64, i64)
declare i64 @s64_s8at2_l64_zb(ptr, i64, i64)
declare i64 @ref_s64_s8at2_l64_zb(ptr, i64, i64)
declare i64 @s64_s8at2_l64_ch(ptr, i64, i64)
declare i64 @ref_s64_s8at2_l64_ch(ptr, i64, i64)
declare i64 @s64_s8at3_l32_cb(ptr, i64, i64)
declare i64 @ref_s64_s8at3_l32_cb(ptr, i64, i64)
declare i64 @s64_s8at3_l64_m7(ptr, i64, i64)
declare i64 @ref_s64_s8at3_l64_m7(ptr, i64, i64)
declare i64 @s64_s16at0_l32_mh(ptr, i64, i64)
declare i64 @ref_s64_s16at0_l32_mh(ptr, i64, i64)
declare i64 @s64_s16at0_l64_mb(ptr, i64, i64)
declare i64 @ref_s64_s16at0_l64_mb(ptr, i64, i64)
declare i64 @s64_s16at1_l32_sh(ptr, i64, i64)
declare i64 @ref_s64_s16at1_l32_sh(ptr, i64, i64)
declare i64 @s64_s16at0_l64_sb(ptr, i64, i64)
declare i64 @ref_s64_s16at0_l64_sb(ptr, i64, i64)
declare i64 @s64_s16at2_l32_zb(ptr, i64, i64)
declare i64 @ref_s64_s16at2_l32_zb(ptr, i64, i64)
declare i64 @s64_s16at2_l32_ch(ptr, i64, i64)
declare i64 @ref_s64_s16at2_l32_ch(ptr, i64, i64)
declare i64 @s64_s16at2_l64_cb(ptr, i64, i64)
declare i64 @ref_s64_s16at2_l64_cb(ptr, i64, i64)
declare i64 @s64_s16at0_l32_m7(ptr, i64, i64)
declare i64 @ref_s64_s16at0_l32_m7(ptr, i64, i64)
declare i64 @s64_s16at3_l64_mh(ptr, i64, i64)
declare i64 @ref_s64_s16at3_l64_mh(ptr, i64, i64)
declare i64 @s64_s32at0_l32_mb(ptr, i64, i64)
declare i64 @ref_s64_s32at0_l32_mb(ptr, i64, i64)
declare i64 @s64_s32at0_l64_sh(ptr, i64, i64)
declare i64 @ref_s64_s32at0_l64_sh(ptr, i64, i64)
declare i64 @s64_s32at0_l32_sb(ptr, i64, i64)
declare i64 @ref_s64_s32at0_l32_sb(ptr, i64, i64)
declare i64 @s64_s32at1_l64_zb(ptr, i64, i64)
declare i64 @ref_s64_s32at1_l64_zb(ptr, i64, i64)
declare i64 @s64_s32at0_l64_ch(ptr, i64, i64)
declare i64 @ref_s64_s32at0_l64_ch(ptr, i64, i64)
declare i64 @s64_s32at2_l32_cb(ptr, i64, i64)
declare i64 @ref_s64_s32at2_l32_cb(ptr, i64, i64)
declare i64 @s64_s32at0_l64_m7(ptr, i64, i64)
declare i64 @ref_s64_s32at0_l64_m7(ptr, i64, i64)
declare i64 @s64_s32at3_l32_mh(ptr, i64, i64)
declare i64 @ref_s64_s32at3_l32_mh(ptr, i64, i64)
declare i64 @s64_s32at0_l64_mb(ptr, i64, i64)
declare i64 @ref_s64_s32at0_l64_mb(ptr, i64, i64)
declare i64 @volatile_byte(ptr, i64, i64)
declare i64 @ref_volatile_byte(ptr, i64, i64)
declare i64 @atomic_half(ptr, i64, i64)
declare i64 @ref_atomic_half(ptr, i64, i64)
declare i64 @switch_byte(ptr, i64, i64)
declare i64 @ref_switch_byte(ptr, i64, i64)

@n0 = private constant [16 x i8] c"s8_s8at0_l32_zb\00"
@n1 = private constant [16 x i8] c"s8_s8at0_l32_ch\00"
@n2 = private constant [16 x i8] c"s8_s8at0_l64_cb\00"
@n3 = private constant [16 x i8] c"s8_s8at1_l32_m7\00"
@n4 = private constant [16 x i8] c"s8_s8at1_l64_mh\00"
@n5 = private constant [16 x i8] c"s8_s8at2_l32_mb\00"
@n6 = private constant [16 x i8] c"s8_s8at2_l64_sh\00"
@n7 = private constant [16 x i8] c"s8_s8at3_l32_sb\00"
@n8 = private constant [16 x i8] c"s8_s8at3_l64_zb\00"
@n9 = private constant [16 x i8] c"s8_s8at3_l64_ch\00"
@n10 = private constant [17 x i8] c"s8_s16at0_l32_cb\00"
@n11 = private constant [17 x i8] c"s8_s16at0_l64_m7\00"
@n12 = private constant [17 x i8] c"s8_s16at1_l32_mh\00"
@n13 = private constant [17 x i8] c"s8_s16at0_l64_mb\00"
@n14 = private constant [17 x i8] c"s8_s16at2_l32_sh\00"
@n15 = private constant [17 x i8] c"s8_s16at2_l64_sb\00"
@n16 = private constant [17 x i8] c"s8_s16at3_l32_zb\00"
@n17 = private constant [17 x i8] c"s8_s16at0_l32_ch\00"
@n18 = private constant [17 x i8] c"s8_s16at3_l64_cb\00"
@n19 = private constant [17 x i8] c"s8_s32at0_l32_m7\00"
@n20 = private constant [17 x i8] c"s8_s32at0_l64_mh\00"
@n21 = private constant [17 x i8] c"s8_s32at0_l32_mb\00"
@n22 = private constant [17 x i8] c"s8_s32at1_l64_sh\00"
@n23 = private constant [17 x i8] c"s8_s32at0_l32_sb\00"
@n24 = private constant [17 x i8] c"s8_s32at2_l64_zb\00"
@n25 = private constant [17 x i8] c"s8_s32at0_l64_ch\00"
@n26 = private constant [17 x i8] c"s8_s32at3_l32_cb\00"
@n27 = private constant [17 x i8] c"s8_s32at0_l64_m7\00"
@n28 = private constant [17 x i8] c"s16_s8at0_l32_mh\00"
@n29 = private constant [17 x i8] c"s16_s8at0_l64_mb\00"
@n30 = private constant [17 x i8] c"s16_s8at1_l32_sh\00"
@n31 = private constant [17 x i8] c"s16_s8at1_l64_sb\00"
@n32 = private constant [17 x i8] c"s16_s8at2_l32_zb\00"
@n33 = private constant [17 x i8] c"s16_s8at2_l32_ch\00"
@n34 = private constant [17 x i8] c"s16_s8at2_l64_cb\00"
@n35 = private constant [17 x i8] c"s16_s8at3_l32_m7\00"
@n36 = private constant [17 x i8] c"s16_s8at3_l64_mh\00"
@n37 = private constant [18 x i8] c"s16_s16at0_l32_mb\00"
@n38 = private constant [18 x i8] c"s16_s16at0_l64_sh\00"
@n39 = private constant [18 x i8] c"s16_s16at0_l32_sb\00"
@n40 = private constant [18 x i8] c"s16_s16at1_l64_zb\00"
@n41 = private constant [18 x i8] c"s16_s16at0_l64_ch\00"
@n42 = private constant [18 x i8] c"s16_s16at2_l32_cb\00"
@n43 = private constant [18 x i8] c"s16_s16at2_l64_m7\00"
@n44 = private constant [18 x i8] c"s16_s16at3_l32_mh\00"
@n45 = private constant [18 x i8] c"s16_s16at0_l64_mb\00"
@n46 = private constant [18 x i8] c"s16_s32at0_l32_sh\00"
@n47 = private constant [18 x i8] c"s16_s32at0_l64_sb\00"
@n48 = private constant [18 x i8] c"s16_s32at1_l32_zb\00"
@n49 = private constant [18 x i8] c"s16_s32at0_l32_ch\00"
@n50 = private constant [18 x i8] c"s16_s32at1_l64_cb\00"
@n51 = private constant [18 x i8] c"s16_s32at0_l32_m7\00"
@n52 = private constant [18 x i8] c"s16_s32at2_l64_mh\00"
@n53 = private constant [18 x i8] c"s16_s32at0_l32_mb\00"
@n54 = private constant [18 x i8] c"s16_s32at3_l64_sh\00"
@n55 = private constant [17 x i8] c"s32_s8at0_l32_sb\00"
@n56 = private constant [17 x i8] c"s32_s8at0_l64_zb\00"
@n57 = private constant [17 x i8] c"s32_s8at0_l64_ch\00"
@n58 = private constant [17 x i8] c"s32_s8at1_l32_cb\00"
@n59 = private constant [17 x i8] c"s32_s8at1_l64_m7\00"
@n60 = private constant [17 x i8] c"s32_s8at2_l32_mh\00"
@n61 = private constant [17 x i8] c"s32_s8at2_l64_mb\00"
@n62 = private constant [17 x i8] c"s32_s8at3_l32_sh\00"
@n63 = private constant [17 x i8] c"s32_s8at3_l64_sb\00"
@n64 = private constant [18 x i8] c"s32_s16at0_l32_zb\00"
@n65 = private constant [18 x i8] c"s32_s16at0_l32_ch\00"
@n66 = private constant [18 x i8] c"s32_s16at0_l64_cb\00"
@n67 = private constant [18 x i8] c"s32_s16at0_l32_m7\00"
@n68 = private constant [18 x i8] c"s32_s16at1_l64_mh\00"
@n69 = private constant [18 x i8] c"s32_s16at2_l32_mb\00"
@n70 = private constant [18 x i8] c"s32_s16at2_l64_sh\00"
@n71 = private constant [18 x i8] c"s32_s16at0_l32_sb\00"
@n72 = private constant [18 x i8] c"s32_s16at3_l64_zb\00"
@n73 = private constant [18 x i8] c"s32_s16at0_l64_ch\00"
@n74 = private constant [18 x i8] c"s32_s32at0_l32_cb\00"
@n75 = private constant [18 x i8] c"s32_s32at0_l64_m7\00"
@n76 = private constant [18 x i8] c"s32_s32at1_l32_mh\00"
@n77 = private constant [18 x i8] c"s32_s32at0_l64_mb\00"
@n78 = private constant [18 x i8] c"s32_s32at2_l32_sh\00"
@n79 = private constant [18 x i8] c"s32_s32at0_l64_sb\00"
@n80 = private constant [18 x i8] c"s32_s32at3_l32_zb\00"
@n81 = private constant [18 x i8] c"s32_s32at0_l32_ch\00"
@n82 = private constant [18 x i8] c"s32_s32at3_l64_cb\00"
@n83 = private constant [17 x i8] c"s64_s8at0_l32_m7\00"
@n84 = private constant [17 x i8] c"s64_s8at0_l64_mh\00"
@n85 = private constant [17 x i8] c"s64_s8at1_l32_mb\00"
@n86 = private constant [17 x i8] c"s64_s8at1_l64_sh\00"
@n87 = private constant [17 x i8] c"s64_s8at2_l32_sb\00"
@n88 = private constant [17 x i8] c"s64_s8at2_l64_zb\00"
@n89 = private constant [17 x i8] c"s64_s8at2_l64_ch\00"
@n90 = private constant [17 x i8] c"s64_s8at3_l32_cb\00"
@n91 = private constant [17 x i8] c"s64_s8at3_l64_m7\00"
@n92 = private constant [18 x i8] c"s64_s16at0_l32_mh\00"
@n93 = private constant [18 x i8] c"s64_s16at0_l64_mb\00"
@n94 = private constant [18 x i8] c"s64_s16at1_l32_sh\00"
@n95 = private constant [18 x i8] c"s64_s16at0_l64_sb\00"
@n96 = private constant [18 x i8] c"s64_s16at2_l32_zb\00"
@n97 = private constant [18 x i8] c"s64_s16at2_l32_ch\00"
@n98 = private constant [18 x i8] c"s64_s16at2_l64_cb\00"
@n99 = private constant [18 x i8] c"s64_s16at0_l32_m7\00"
@n100 = private constant [18 x i8] c"s64_s16at3_l64_mh\00"
@n101 = private constant [18 x i8] c"s64_s32at0_l32_mb\00"
@n102 = private constant [18 x i8] c"s64_s32at0_l64_sh\00"
@n103 = private constant [18 x i8] c"s64_s32at0_l32_sb\00"
@n104 = private constant [18 x i8] c"s64_s32at1_l64_zb\00"
@n105 = private constant [18 x i8] c"s64_s32at0_l64_ch\00"
@n106 = private constant [18 x i8] c"s64_s32at2_l32_cb\00"
@n107 = private constant [18 x i8] c"s64_s32at0_l64_m7\00"
@n108 = private constant [18 x i8] c"s64_s32at3_l32_mh\00"
@n109 = private constant [18 x i8] c"s64_s32at0_l64_mb\00"
@n110 = private constant [14 x i8] c"volatile_byte\00"
@n111 = private constant [12 x i8] c"atomic_half\00"
@n112 = private constant [12 x i8] c"switch_byte\00"

@ours = private constant [113 x ptr] [ptr @s8_s8at0_l32_zb, ptr @s8_s8at0_l32_ch, ptr @s8_s8at0_l64_cb, ptr @s8_s8at1_l32_m7, ptr @s8_s8at1_l64_mh, ptr @s8_s8at2_l32_mb, ptr @s8_s8at2_l64_sh, ptr @s8_s8at3_l32_sb, ptr @s8_s8at3_l64_zb, ptr @s8_s8at3_l64_ch, ptr @s8_s16at0_l32_cb, ptr @s8_s16at0_l64_m7, ptr @s8_s16at1_l32_mh, ptr @s8_s16at0_l64_mb, ptr @s8_s16at2_l32_sh, ptr @s8_s16at2_l64_sb, ptr @s8_s16at3_l32_zb, ptr @s8_s16at0_l32_ch, ptr @s8_s16at3_l64_cb, ptr @s8_s32at0_l32_m7, ptr @s8_s32at0_l64_mh, ptr @s8_s32at0_l32_mb, ptr @s8_s32at1_l64_sh, ptr @s8_s32at0_l32_sb, ptr @s8_s32at2_l64_zb, ptr @s8_s32at0_l64_ch, ptr @s8_s32at3_l32_cb, ptr @s8_s32at0_l64_m7, ptr @s16_s8at0_l32_mh, ptr @s16_s8at0_l64_mb, ptr @s16_s8at1_l32_sh, ptr @s16_s8at1_l64_sb, ptr @s16_s8at2_l32_zb, ptr @s16_s8at2_l32_ch, ptr @s16_s8at2_l64_cb, ptr @s16_s8at3_l32_m7, ptr @s16_s8at3_l64_mh, ptr @s16_s16at0_l32_mb, ptr @s16_s16at0_l64_sh, ptr @s16_s16at0_l32_sb, ptr @s16_s16at1_l64_zb, ptr @s16_s16at0_l64_ch, ptr @s16_s16at2_l32_cb, ptr @s16_s16at2_l64_m7, ptr @s16_s16at3_l32_mh, ptr @s16_s16at0_l64_mb, ptr @s16_s32at0_l32_sh, ptr @s16_s32at0_l64_sb, ptr @s16_s32at1_l32_zb, ptr @s16_s32at0_l32_ch, ptr @s16_s32at1_l64_cb, ptr @s16_s32at0_l32_m7, ptr @s16_s32at2_l64_mh, ptr @s16_s32at0_l32_mb, ptr @s16_s32at3_l64_sh, ptr @s32_s8at0_l32_sb, ptr @s32_s8at0_l64_zb, ptr @s32_s8at0_l64_ch, ptr @s32_s8at1_l32_cb, ptr @s32_s8at1_l64_m7, ptr @s32_s8at2_l32_mh, ptr @s32_s8at2_l64_mb, ptr @s32_s8at3_l32_sh, ptr @s32_s8at3_l64_sb, ptr @s32_s16at0_l32_zb, ptr @s32_s16at0_l32_ch, ptr @s32_s16at0_l64_cb, ptr @s32_s16at0_l32_m7, ptr @s32_s16at1_l64_mh, ptr @s32_s16at2_l32_mb, ptr @s32_s16at2_l64_sh, ptr @s32_s16at0_l32_sb, ptr @s32_s16at3_l64_zb, ptr @s32_s16at0_l64_ch, ptr @s32_s32at0_l32_cb, ptr @s32_s32at0_l64_m7, ptr @s32_s32at1_l32_mh, ptr @s32_s32at0_l64_mb, ptr @s32_s32at2_l32_sh, ptr @s32_s32at0_l64_sb, ptr @s32_s32at3_l32_zb, ptr @s32_s32at0_l32_ch, ptr @s32_s32at3_l64_cb, ptr @s64_s8at0_l32_m7, ptr @s64_s8at0_l64_mh, ptr @s64_s8at1_l32_mb, ptr @s64_s8at1_l64_sh, ptr @s64_s8at2_l32_sb, ptr @s64_s8at2_l64_zb, ptr @s64_s8at2_l64_ch, ptr @s64_s8at3_l32_cb, ptr @s64_s8at3_l64_m7, ptr @s64_s16at0_l32_mh, ptr @s64_s16at0_l64_mb, ptr @s64_s16at1_l32_sh, ptr @s64_s16at0_l64_sb, ptr @s64_s16at2_l32_zb, ptr @s64_s16at2_l32_ch, ptr @s64_s16at2_l64_cb, ptr @s64_s16at0_l32_m7, ptr @s64_s16at3_l64_mh, ptr @s64_s32at0_l32_mb, ptr @s64_s32at0_l64_sh, ptr @s64_s32at0_l32_sb, ptr @s64_s32at1_l64_zb, ptr @s64_s32at0_l64_ch, ptr @s64_s32at2_l32_cb, ptr @s64_s32at0_l64_m7, ptr @s64_s32at3_l32_mh, ptr @s64_s32at0_l64_mb, ptr @volatile_byte, ptr @atomic_half, ptr @switch_byte]
@refs = private constant [113 x ptr] [ptr @ref_s8_s8at0_l32_zb, ptr @ref_s8_s8at0_l32_ch, ptr @ref_s8_s8at0_l64_cb, ptr @ref_s8_s8at1_l32_m7, ptr @ref_s8_s8at1_l64_mh, ptr @ref_s8_s8at2_l32_mb, ptr @ref_s8_s8at2_l64_sh, ptr @ref_s8_s8at3_l32_sb, ptr @ref_s8_s8at3_l64_zb, ptr @ref_s8_s8at3_l64_ch, ptr @ref_s8_s16at0_l32_cb, ptr @ref_s8_s16at0_l64_m7, ptr @ref_s8_s16at1_l32_mh, ptr @ref_s8_s16at0_l64_mb, ptr @ref_s8_s16at2_l32_sh, ptr @ref_s8_s16at2_l64_sb, ptr @ref_s8_s16at3_l32_zb, ptr @ref_s8_s16at0_l32_ch, ptr @ref_s8_s16at3_l64_cb, ptr @ref_s8_s32at0_l32_m7, ptr @ref_s8_s32at0_l64_mh, ptr @ref_s8_s32at0_l32_mb, ptr @ref_s8_s32at1_l64_sh, ptr @ref_s8_s32at0_l32_sb, ptr @ref_s8_s32at2_l64_zb, ptr @ref_s8_s32at0_l64_ch, ptr @ref_s8_s32at3_l32_cb, ptr @ref_s8_s32at0_l64_m7, ptr @ref_s16_s8at0_l32_mh, ptr @ref_s16_s8at0_l64_mb, ptr @ref_s16_s8at1_l32_sh, ptr @ref_s16_s8at1_l64_sb, ptr @ref_s16_s8at2_l32_zb, ptr @ref_s16_s8at2_l32_ch, ptr @ref_s16_s8at2_l64_cb, ptr @ref_s16_s8at3_l32_m7, ptr @ref_s16_s8at3_l64_mh, ptr @ref_s16_s16at0_l32_mb, ptr @ref_s16_s16at0_l64_sh, ptr @ref_s16_s16at0_l32_sb, ptr @ref_s16_s16at1_l64_zb, ptr @ref_s16_s16at0_l64_ch, ptr @ref_s16_s16at2_l32_cb, ptr @ref_s16_s16at2_l64_m7, ptr @ref_s16_s16at3_l32_mh, ptr @ref_s16_s16at0_l64_mb, ptr @ref_s16_s32at0_l32_sh, ptr @ref_s16_s32at0_l64_sb, ptr @ref_s16_s32at1_l32_zb, ptr @ref_s16_s32at0_l32_ch, ptr @ref_s16_s32at1_l64_cb, ptr @ref_s16_s32at0_l32_m7, ptr @ref_s16_s32at2_l64_mh, ptr @ref_s16_s32at0_l32_mb, ptr @ref_s16_s32at3_l64_sh, ptr @ref_s32_s8at0_l32_sb, ptr @ref_s32_s8at0_l64_zb, ptr @ref_s32_s8at0_l64_ch, ptr @ref_s32_s8at1_l32_cb, ptr @ref_s32_s8at1_l64_m7, ptr @ref_s32_s8at2_l32_mh, ptr @ref_s32_s8at2_l64_mb, ptr @ref_s32_s8at3_l32_sh, ptr @ref_s32_s8at3_l64_sb, ptr @ref_s32_s16at0_l32_zb, ptr @ref_s32_s16at0_l32_ch, ptr @ref_s32_s16at0_l64_cb, ptr @ref_s32_s16at0_l32_m7, ptr @ref_s32_s16at1_l64_mh, ptr @ref_s32_s16at2_l32_mb, ptr @ref_s32_s16at2_l64_sh, ptr @ref_s32_s16at0_l32_sb, ptr @ref_s32_s16at3_l64_zb, ptr @ref_s32_s16at0_l64_ch, ptr @ref_s32_s32at0_l32_cb, ptr @ref_s32_s32at0_l64_m7, ptr @ref_s32_s32at1_l32_mh, ptr @ref_s32_s32at0_l64_mb, ptr @ref_s32_s32at2_l32_sh, ptr @ref_s32_s32at0_l64_sb, ptr @ref_s32_s32at3_l32_zb, ptr @ref_s32_s32at0_l32_ch, ptr @ref_s32_s32at3_l64_cb, ptr @ref_s64_s8at0_l32_m7, ptr @ref_s64_s8at0_l64_mh, ptr @ref_s64_s8at1_l32_mb, ptr @ref_s64_s8at1_l64_sh, ptr @ref_s64_s8at2_l32_sb, ptr @ref_s64_s8at2_l64_zb, ptr @ref_s64_s8at2_l64_ch, ptr @ref_s64_s8at3_l32_cb, ptr @ref_s64_s8at3_l64_m7, ptr @ref_s64_s16at0_l32_mh, ptr @ref_s64_s16at0_l64_mb, ptr @ref_s64_s16at1_l32_sh, ptr @ref_s64_s16at0_l64_sb, ptr @ref_s64_s16at2_l32_zb, ptr @ref_s64_s16at2_l32_ch, ptr @ref_s64_s16at2_l64_cb, ptr @ref_s64_s16at0_l32_m7, ptr @ref_s64_s16at3_l64_mh, ptr @ref_s64_s32at0_l32_mb, ptr @ref_s64_s32at0_l64_sh, ptr @ref_s64_s32at0_l32_sb, ptr @ref_s64_s32at1_l64_zb, ptr @ref_s64_s32at0_l64_ch, ptr @ref_s64_s32at2_l32_cb, ptr @ref_s64_s32at0_l64_m7, ptr @ref_s64_s32at3_l32_mh, ptr @ref_s64_s32at0_l64_mb, ptr @ref_volatile_byte, ptr @ref_atomic_half, ptr @ref_switch_byte]
@names = private constant [113 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8, ptr @n9, ptr @n10, ptr @n11, ptr @n12, ptr @n13, ptr @n14, ptr @n15, ptr @n16, ptr @n17, ptr @n18, ptr @n19, ptr @n20, ptr @n21, ptr @n22, ptr @n23, ptr @n24, ptr @n25, ptr @n26, ptr @n27, ptr @n28, ptr @n29, ptr @n30, ptr @n31, ptr @n32, ptr @n33, ptr @n34, ptr @n35, ptr @n36, ptr @n37, ptr @n38, ptr @n39, ptr @n40, ptr @n41, ptr @n42, ptr @n43, ptr @n44, ptr @n45, ptr @n46, ptr @n47, ptr @n48, ptr @n49, ptr @n50, ptr @n51, ptr @n52, ptr @n53, ptr @n54, ptr @n55, ptr @n56, ptr @n57, ptr @n58, ptr @n59, ptr @n60, ptr @n61, ptr @n62, ptr @n63, ptr @n64, ptr @n65, ptr @n66, ptr @n67, ptr @n68, ptr @n69, ptr @n70, ptr @n71, ptr @n72, ptr @n73, ptr @n74, ptr @n75, ptr @n76, ptr @n77, ptr @n78, ptr @n79, ptr @n80, ptr @n81, ptr @n82, ptr @n83, ptr @n84, ptr @n85, ptr @n86, ptr @n87, ptr @n88, ptr @n89, ptr @n90, ptr @n91, ptr @n92, ptr @n93, ptr @n94, ptr @n95, ptr @n96, ptr @n97, ptr @n98, ptr @n99, ptr @n100, ptr @n101, ptr @n102, ptr @n103, ptr @n104, ptr @n105, ptr @n106, ptr @n107, ptr @n108, ptr @n109, ptr @n110, ptr @n111, ptr @n112]
@values = private constant [16 x i64] [i64 0, i64 1, i64 -1, i64 43, i64 127, i64 128, i64 255, i64 256, i64 -128, i64 32767, i64 32768, i64 65535, i64 -32768, i64 4294967295, i64 -9223372036854775808, i64 81985529216486895]

; Edge pairs first, then pseudo-random ones.
define i64 @operand(i64 %k, i1 %second) {
  %edge = icmp ult i64 %k, 256
  br i1 %edge, label %table, label %random
table:
  %i = udiv i64 %k, 16
  %j = urem i64 %k, 16
  %index = select i1 %second, i64 %j, i64 %i
  %p = getelementptr [16 x i64], ptr @values, i64 0, i64 %index
  %v = load i64, ptr %p
  ret i64 %v
random:
  %salt = select i1 %second, i64 7046029254386353131, i64 0
  %s = xor i64 %k, %salt
  %m = mul i64 %s, 6364136223846793005
  %x = add i64 %m, 1442695040888963407
  %h = lshr i64 %x, 29
  %y = xor i64 %x, %h
  %z = mul i64 %y, -7723592293110705685
  ret i64 %z
}

; A buffer of bytes that differ from each other and from the stored values.
define void @fill(ptr %p) {
  store i64 -6067470629012342544, ptr %p, align 8
  %q = getelementptr i8, ptr %p, i64 8
  store i64 -1157442765409226768, ptr %q, align 8
  ret void
}

define i32 @main() {
entry:
  %mine = alloca [16 x i8], align 16
  %theirs = alloca [16 x i8], align 16
  br label %function
function:
  %f = phi i64 [ 0, %entry ], [ %f.next, %function.next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %function.next ]
  %pours = getelementptr [113 x ptr], ptr @ours, i64 0, i64 %f
  %our = load ptr, ptr %pours
  %prefs = getelementptr [113 x ptr], ptr @refs, i64 0, i64 %f
  %ref = load ptr, ptr %prefs
  br label %pair
pair:
  %k = phi i64 [ 0, %function ], [ %k.next, %pair.next ]
  %a = call i64 @operand(i64 %k, i1 false)
  %b = call i64 @operand(i64 %k, i1 true)
  call void @fill(ptr %mine)
  call void @fill(ptr %theirs)
  %got = call i64 %our(ptr %mine, i64 %a, i64 %b)
  %want = call i64 %ref(ptr %theirs, i64 %a, i64 %b)
  %same = icmp eq i64 %got, %want
  %d = call i32 @memcmp(ptr %mine, ptr %theirs, i64 16)
  %equal = icmp eq i32 %d, 0
  %ok = and i1 %same, %equal
  br i1 %ok, label %pair.next, label %fail
pair.next:
  %k.next = add i64 %k, 1
  %more = icmp ult i64 %k.next, 4352
  br i1 %more, label %pair, label %function.next
fail:
  %pname = getelementptr [113 x ptr], ptr @names, i64 0, i64 %f
  %name = load ptr, ptr %pname
  call i32 @puts(ptr %name)
  br label %function.next
function.next:
  %failed = phi i32 [ 0, %pair.next ], [ 1, %fail ]
  %bad.next = add i32 %bad, %failed
  %f.next = add i64 %f, 1
  %done = icmp eq i64 %f.next, 113
  br i1 %done, label %exit, label %function
exit:
  ret i32 %bad.next
}
