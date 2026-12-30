target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of with_overflow.ll and its llc copy (`ref_`) on
; every pair of edge values and reports the first that differ.

declare i32 @puts(ptr)
declare i64 @add_branch(i64, i64)
declare i64 @sub_branch(i64, i64)
declare i64 @clamped_sub(i64, i64)
declare i64 @stored_flag(i64, i64)
declare i64 @umul_branch(i64, i64)
declare i64 @smul_select(i64, i64)
declare i64 @smul32_branch(i64, i64)
declare i64 @umul32_flag(i64, i64)
declare i64 @narrow(i64, i64)
declare i64 @ref_add_branch(i64, i64)
declare i64 @ref_sub_branch(i64, i64)
declare i64 @ref_clamped_sub(i64, i64)
declare i64 @ref_stored_flag(i64, i64)
declare i64 @ref_umul_branch(i64, i64)
declare i64 @ref_smul_select(i64, i64)
declare i64 @ref_smul32_branch(i64, i64)
declare i64 @ref_umul32_flag(i64, i64)
declare i64 @ref_narrow(i64, i64)

@n0 = private constant [11 x i8] c"add_branch\00"
@n1 = private constant [11 x i8] c"sub_branch\00"
@n2 = private constant [12 x i8] c"clamped_sub\00"
@n3 = private constant [12 x i8] c"stored_flag\00"
@n4 = private constant [12 x i8] c"umul_branch\00"
@n5 = private constant [12 x i8] c"smul_select\00"
@n6 = private constant [14 x i8] c"smul32_branch\00"
@n7 = private constant [12 x i8] c"umul32_flag\00"
@n8 = private constant [7 x i8] c"narrow\00"

@ours = private constant [9 x ptr] [ptr @add_branch, ptr @sub_branch, ptr @clamped_sub, ptr @stored_flag, ptr @umul_branch, ptr @smul_select, ptr @smul32_branch, ptr @umul32_flag, ptr @narrow]
@refs = private constant [9 x ptr] [ptr @ref_add_branch, ptr @ref_sub_branch, ptr @ref_clamped_sub, ptr @ref_stored_flag, ptr @ref_umul_branch, ptr @ref_smul_select, ptr @ref_smul32_branch, ptr @ref_umul32_flag, ptr @ref_narrow]
@names = private constant [9 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8]

@values = private constant [12 x i64] [i64 0, i64 1, i64 -1, i64 2, i64 127, i64 128, i64 65535, i64 2147483647, i64 4294967295, i64 4294967296, i64 -9223372036854775808, i64 9223372036854775807]

define i32 @main() {
entry:
  br label %function
function:
  %f = phi i64 [ 0, %entry ], [ %f.next, %function.next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %function.next ]
  %pours = getelementptr [9 x ptr], ptr @ours, i64 0, i64 %f
  %our = load ptr, ptr %pours
  %prefs = getelementptr [9 x ptr], ptr @refs, i64 0, i64 %f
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
  %pname = getelementptr [9 x ptr], ptr @names, i64 0, i64 %f
  %name = load ptr, ptr %pname
  call i32 @puts(ptr %name)
  br label %function.next
function.next:
  %failed = phi i32 [ 0, %pair.next ], [ 1, %fail ]
  %bad.next = add i32 %bad, %failed
  %f.next = add i64 %f, 1
  %done = icmp eq i64 %f.next, 9
  br i1 %done, label %exit, label %function
exit:
  ret i32 %bad.next
}
