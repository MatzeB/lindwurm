target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of compare_shift.ll and its llc copy (`ref_`) on
; every pair of edge values and reports the first that differ.

declare i32 @puts(ptr)
declare i64 @scmp_8(i64, i64)
declare i64 @ref_scmp_8(i64, i64)
declare i64 @scmp_33(i64, i64)
declare i64 @ref_scmp_33(i64, i64)
declare i64 @scmp_64(i64, i64)
declare i64 @ref_scmp_64(i64, i64)
declare i64 @scmp_128(i64, i64)
declare i64 @ref_scmp_128(i64, i64)
declare i64 @ucmp_8(i64, i64)
declare i64 @ref_ucmp_8(i64, i64)
declare i64 @ucmp_33(i64, i64)
declare i64 @ref_ucmp_33(i64, i64)
declare i64 @ucmp_64(i64, i64)
declare i64 @ref_ucmp_64(i64, i64)
declare i64 @ucmp_128(i64, i64)
declare i64 @ref_ucmp_128(i64, i64)
declare i64 @ushl_sat_8(i64, i64)
declare i64 @ref_ushl_sat_8(i64, i64)
declare i64 @ushl_sat_32(i64, i64)
declare i64 @ref_ushl_sat_32(i64, i64)
declare i64 @ushl_sat_64(i64, i64)
declare i64 @ref_ushl_sat_64(i64, i64)
declare i64 @ushl_sat_128(i64, i64)
declare i64 @ref_ushl_sat_128(i64, i64)
declare i64 @sshl_sat_8(i64, i64)
declare i64 @ref_sshl_sat_8(i64, i64)
declare i64 @sshl_sat_32(i64, i64)
declare i64 @ref_sshl_sat_32(i64, i64)
declare i64 @sshl_sat_64(i64, i64)
declare i64 @ref_sshl_sat_64(i64, i64)
declare i64 @sshl_sat_128(i64, i64)
declare i64 @ref_sshl_sat_128(i64, i64)

@n0 = private constant [7 x i8] c"scmp_8\00"
@n1 = private constant [8 x i8] c"scmp_33\00"
@n2 = private constant [8 x i8] c"scmp_64\00"
@n3 = private constant [9 x i8] c"scmp_128\00"
@n4 = private constant [7 x i8] c"ucmp_8\00"
@n5 = private constant [8 x i8] c"ucmp_33\00"
@n6 = private constant [8 x i8] c"ucmp_64\00"
@n7 = private constant [9 x i8] c"ucmp_128\00"
@n8 = private constant [11 x i8] c"ushl_sat_8\00"
@n9 = private constant [12 x i8] c"ushl_sat_32\00"
@n10 = private constant [12 x i8] c"ushl_sat_64\00"
@n11 = private constant [13 x i8] c"ushl_sat_128\00"
@n12 = private constant [11 x i8] c"sshl_sat_8\00"
@n13 = private constant [12 x i8] c"sshl_sat_32\00"
@n14 = private constant [12 x i8] c"sshl_sat_64\00"
@n15 = private constant [13 x i8] c"sshl_sat_128\00"

@ours = private constant [16 x ptr] [ptr @scmp_8, ptr @scmp_33, ptr @scmp_64, ptr @scmp_128, ptr @ucmp_8, ptr @ucmp_33, ptr @ucmp_64, ptr @ucmp_128, ptr @ushl_sat_8, ptr @ushl_sat_32, ptr @ushl_sat_64, ptr @ushl_sat_128, ptr @sshl_sat_8, ptr @sshl_sat_32, ptr @sshl_sat_64, ptr @sshl_sat_128]
@refs = private constant [16 x ptr] [ptr @ref_scmp_8, ptr @ref_scmp_33, ptr @ref_scmp_64, ptr @ref_scmp_128, ptr @ref_ucmp_8, ptr @ref_ucmp_33, ptr @ref_ucmp_64, ptr @ref_ucmp_128, ptr @ref_ushl_sat_8, ptr @ref_ushl_sat_32, ptr @ref_ushl_sat_64, ptr @ref_ushl_sat_128, ptr @ref_sshl_sat_8, ptr @ref_sshl_sat_32, ptr @ref_sshl_sat_64, ptr @ref_sshl_sat_128]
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
