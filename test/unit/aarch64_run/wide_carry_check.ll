target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of wide_carry.ll and its llc copy (`ref_`) on
; every pair of edge values and reports the first that differ.

declare i32 @puts(ptr)
declare i64 @add128(i64, i64)
declare i64 @ref_add128(i64, i64)
declare i64 @sub128(i64, i64)
declare i64 @ref_sub128(i64, i64)
declare i64 @cmp_ult(i64, i64)
declare i64 @ref_cmp_ult(i64, i64)
declare i64 @cmp_uge(i64, i64)
declare i64 @ref_cmp_uge(i64, i64)
declare i64 @cmp_slt(i64, i64)
declare i64 @ref_cmp_slt(i64, i64)
declare i64 @cmp_sge(i64, i64)
declare i64 @ref_cmp_sge(i64, i64)
declare i64 @cmp_ugt(i64, i64)
declare i64 @ref_cmp_ugt(i64, i64)
declare i64 @cmp_sle(i64, i64)
declare i64 @ref_cmp_sle(i64, i64)
declare i64 @count_ult(i64, i64)
declare i64 @ref_count_ult(i64, i64)
declare i64 @count_uge(i64, i64)
declare i64 @ref_count_uge(i64, i64)
declare i64 @uadd_128(i64, i64)
declare i64 @ref_uadd_128(i64, i64)
declare i64 @usub_128(i64, i64)
declare i64 @ref_usub_128(i64, i64)
declare i64 @sadd_128(i64, i64)
declare i64 @ref_sadd_128(i64, i64)
declare i64 @ssub_128(i64, i64)
declare i64 @ref_ssub_128(i64, i64)
declare i64 @umul_128(i64, i64)
declare i64 @ref_umul_128(i64, i64)
declare i64 @smul_128(i64, i64)
declare i64 @ref_smul_128(i64, i64)

@n0 = private constant [7 x i8] c"add128\00"
@n1 = private constant [7 x i8] c"sub128\00"
@n2 = private constant [8 x i8] c"cmp_ult\00"
@n3 = private constant [8 x i8] c"cmp_uge\00"
@n4 = private constant [8 x i8] c"cmp_slt\00"
@n5 = private constant [8 x i8] c"cmp_sge\00"
@n6 = private constant [8 x i8] c"cmp_ugt\00"
@n7 = private constant [8 x i8] c"cmp_sle\00"
@n8 = private constant [10 x i8] c"count_ult\00"
@n9 = private constant [10 x i8] c"count_uge\00"
@n10 = private constant [9 x i8] c"uadd_128\00"
@n11 = private constant [9 x i8] c"usub_128\00"
@n12 = private constant [9 x i8] c"sadd_128\00"
@n13 = private constant [9 x i8] c"ssub_128\00"
@n14 = private constant [9 x i8] c"umul_128\00"
@n15 = private constant [9 x i8] c"smul_128\00"

@ours = private constant [16 x ptr] [ptr @add128, ptr @sub128, ptr @cmp_ult, ptr @cmp_uge, ptr @cmp_slt, ptr @cmp_sge, ptr @cmp_ugt, ptr @cmp_sle, ptr @count_ult, ptr @count_uge, ptr @uadd_128, ptr @usub_128, ptr @sadd_128, ptr @ssub_128, ptr @umul_128, ptr @smul_128]
@refs = private constant [16 x ptr] [ptr @ref_add128, ptr @ref_sub128, ptr @ref_cmp_ult, ptr @ref_cmp_uge, ptr @ref_cmp_slt, ptr @ref_cmp_sge, ptr @ref_cmp_ugt, ptr @ref_cmp_sle, ptr @ref_count_ult, ptr @ref_count_uge, ptr @ref_uadd_128, ptr @ref_usub_128, ptr @ref_sadd_128, ptr @ref_ssub_128, ptr @ref_umul_128, ptr @ref_smul_128]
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
