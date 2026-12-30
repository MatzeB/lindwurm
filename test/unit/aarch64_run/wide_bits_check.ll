target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of wide_bits.ll and its llc copy (`ref_`) on
; every pair of edge values and reports the first that differ.

declare i32 @puts(ptr)
declare i64 @sdiv_128(i64, i64)
declare i64 @ref_sdiv_128(i64, i64)
declare i64 @udiv_128(i64, i64)
declare i64 @ref_udiv_128(i64, i64)
declare i64 @srem_128(i64, i64)
declare i64 @ref_srem_128(i64, i64)
declare i64 @urem_128(i64, i64)
declare i64 @ref_urem_128(i64, i64)
declare i64 @ctlz_128(i64, i64)
declare i64 @ref_ctlz_128(i64, i64)
declare i64 @cttz_128(i64, i64)
declare i64 @ref_cttz_128(i64, i64)
declare i64 @bswap_128(i64, i64)
declare i64 @ref_bswap_128(i64, i64)
declare i64 @bitreverse_128(i64, i64)
declare i64 @ref_bitreverse_128(i64, i64)
declare i64 @ctpop_128(i64, i64)
declare i64 @ref_ctpop_128(i64, i64)
declare i64 @abs_128(i64, i64)
declare i64 @ref_abs_128(i64, i64)
declare i64 @uadd_sat_128(i64, i64)
declare i64 @ref_uadd_sat_128(i64, i64)
declare i64 @usub_sat_128(i64, i64)
declare i64 @ref_usub_sat_128(i64, i64)
declare i64 @sadd_sat_128(i64, i64)
declare i64 @ref_sadd_sat_128(i64, i64)
declare i64 @ssub_sat_128(i64, i64)
declare i64 @ref_ssub_sat_128(i64, i64)
declare i64 @fshl_128(i64, i64)
declare i64 @ref_fshl_128(i64, i64)
declare i64 @fshr_128(i64, i64)
declare i64 @ref_fshr_128(i64, i64)

@n0 = private constant [9 x i8] c"sdiv_128\00"
@n1 = private constant [9 x i8] c"udiv_128\00"
@n2 = private constant [9 x i8] c"srem_128\00"
@n3 = private constant [9 x i8] c"urem_128\00"
@n4 = private constant [9 x i8] c"ctlz_128\00"
@n5 = private constant [9 x i8] c"cttz_128\00"
@n6 = private constant [10 x i8] c"bswap_128\00"
@n7 = private constant [15 x i8] c"bitreverse_128\00"
@n8 = private constant [10 x i8] c"ctpop_128\00"
@n9 = private constant [8 x i8] c"abs_128\00"
@n10 = private constant [13 x i8] c"uadd_sat_128\00"
@n11 = private constant [13 x i8] c"usub_sat_128\00"
@n12 = private constant [13 x i8] c"sadd_sat_128\00"
@n13 = private constant [13 x i8] c"ssub_sat_128\00"
@n14 = private constant [9 x i8] c"fshl_128\00"
@n15 = private constant [9 x i8] c"fshr_128\00"

@ours = private constant [16 x ptr] [ptr @sdiv_128, ptr @udiv_128, ptr @srem_128, ptr @urem_128, ptr @ctlz_128, ptr @cttz_128, ptr @bswap_128, ptr @bitreverse_128, ptr @ctpop_128, ptr @abs_128, ptr @uadd_sat_128, ptr @usub_sat_128, ptr @sadd_sat_128, ptr @ssub_sat_128, ptr @fshl_128, ptr @fshr_128]
@refs = private constant [16 x ptr] [ptr @ref_sdiv_128, ptr @ref_udiv_128, ptr @ref_srem_128, ptr @ref_urem_128, ptr @ref_ctlz_128, ptr @ref_cttz_128, ptr @ref_bswap_128, ptr @ref_bitreverse_128, ptr @ref_ctpop_128, ptr @ref_abs_128, ptr @ref_uadd_sat_128, ptr @ref_usub_sat_128, ptr @ref_sadd_sat_128, ptr @ref_ssub_sat_128, ptr @ref_fshl_128, ptr @ref_fshr_128]
@names = private constant [16 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8, ptr @n9, ptr @n10, ptr @n11, ptr @n12, ptr @n13, ptr @n14, ptr @n15]

@values = private constant [12 x i64] [i64 0, i64 1, i64 -1, i64 2, i64 127, i64 128, i64 65535, i64 2147483647, i64 4294967295, i64 4294967296, i64 -9223372036854775808, i64 9223372036854775807]

define i32 @main() {
entry:
  br label %function
function:
  %f = phi i64 [ 0, %entry ], [ %f.next, %function.next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %function.next ]
  %pours = getelementptr [16 x ptr], ptr @ours, i64 0, i64 %f
  %our = load ptr, ptr %pours
  %prefs = getelementptr [16 x ptr], ptr @refs, i64 0, i64 %f
  %ref = load ptr, ptr %prefs
  br label %pair
pair:
  %k = phi i64 [ 0, %function ], [ %k.next, %pair.next ]
  %i = udiv i64 %k, 12
  %j = urem i64 %k, 12
  %pa = getelementptr [12 x i64], ptr @values, i64 0, i64 %i
  %a = load i64, ptr %pa
  %pb = getelementptr [12 x i64], ptr @values, i64 0, i64 %j
  %b = load i64, ptr %pb
  %got = call i64 %our(i64 %a, i64 %b)
  %want = call i64 %ref(i64 %a, i64 %b)
  %same = icmp eq i64 %got, %want
  br i1 %same, label %pair.next, label %fail
pair.next:
  %k.next = add i64 %k, 1
  %more = icmp ult i64 %k.next, 144
  br i1 %more, label %pair, label %function.next
fail:
  %pname = getelementptr [16 x ptr], ptr @names, i64 0, i64 %f
  %name = load ptr, ptr %pname
  call i32 @puts(ptr %name)
  br label %function.next
function.next:
  %failed = phi i32 [ 0, %pair.next ], [ 1, %fail ]
  %bad.next = add i32 %bad, %failed
  %f.next = add i64 %f, 1
  %done = icmp eq i64 %f.next, 16
  br i1 %done, label %exit, label %function
exit:
  ret i32 %bad.next
}
