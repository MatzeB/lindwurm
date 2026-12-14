; Runs each function of odd_integers.ll against llc's code for it, @o_*, on pairs
; of values, and returns the number of those that differ.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@n0 = private constant [3 x i8] c"i1\00"
@n1 = private constant [3 x i8] c"i2\00"
@n2 = private constant [3 x i8] c"i3\00"
@n3 = private constant [3 x i8] c"i4\00"
@n4 = private constant [3 x i8] c"i5\00"
@n5 = private constant [3 x i8] c"i6\00"
@n6 = private constant [3 x i8] c"i7\00"
@n7 = private constant [3 x i8] c"i9\00"
@n8 = private constant [4 x i8] c"i12\00"
@n9 = private constant [4 x i8] c"i15\00"
@n10 = private constant [4 x i8] c"i17\00"
@n11 = private constant [4 x i8] c"i20\00"
@n12 = private constant [4 x i8] c"i24\00"
@n13 = private constant [4 x i8] c"i31\00"
@n14 = private constant [4 x i8] c"i33\00"
@n15 = private constant [4 x i8] c"i40\00"
@n16 = private constant [4 x i8] c"i47\00"
@n17 = private constant [4 x i8] c"i48\00"
@n18 = private constant [4 x i8] c"i63\00"
@n19 = private constant [12 x i8] c"late_sgt_i7\00"
@n20 = private constant [12 x i8] c"late_sge_i7\00"
@n21 = private constant [12 x i8] c"late_slt_i7\00"
@n22 = private constant [12 x i8] c"late_ult_i7\00"
@n23 = private constant [13 x i8] c"late_sgt_i24\00"
@n24 = private constant [13 x i8] c"late_sge_i24\00"
@n25 = private constant [13 x i8] c"late_slt_i24\00"
@n26 = private constant [13 x i8] c"late_ult_i24\00"
@n27 = private constant [13 x i8] c"late_sgt_i31\00"
@n28 = private constant [13 x i8] c"late_sge_i31\00"
@n29 = private constant [13 x i8] c"late_slt_i31\00"
@n30 = private constant [13 x i8] c"late_ult_i31\00"
@n31 = private constant [13 x i8] c"late_divisor\00"
@names = private constant [32 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8, ptr @n9, ptr @n10, ptr @n11, ptr @n12, ptr @n13, ptr @n14, ptr @n15, ptr @n16, ptr @n17, ptr @n18, ptr @n19, ptr @n20, ptr @n21, ptr @n22, ptr @n23, ptr @n24, ptr @n25, ptr @n26, ptr @n27, ptr @n28, ptr @n29, ptr @n30, ptr @n31]
@ours = private constant [32 x ptr] [ptr @t_i1, ptr @t_i2, ptr @t_i3, ptr @t_i4, ptr @t_i5, ptr @t_i6, ptr @t_i7, ptr @t_i9, ptr @t_i12, ptr @t_i15, ptr @t_i17, ptr @t_i20, ptr @t_i24, ptr @t_i31, ptr @t_i33, ptr @t_i40, ptr @t_i47, ptr @t_i48, ptr @t_i63, ptr @t_late_sgt_i7, ptr @t_late_sge_i7, ptr @t_late_slt_i7, ptr @t_late_ult_i7, ptr @t_late_sgt_i24, ptr @t_late_sge_i24, ptr @t_late_slt_i24, ptr @t_late_ult_i24, ptr @t_late_sgt_i31, ptr @t_late_sge_i31, ptr @t_late_slt_i31, ptr @t_late_ult_i31, ptr @t_late_divisor]
@theirs = private constant [32 x ptr] [ptr @o_i1, ptr @o_i2, ptr @o_i3, ptr @o_i4, ptr @o_i5, ptr @o_i6, ptr @o_i7, ptr @o_i9, ptr @o_i12, ptr @o_i15, ptr @o_i17, ptr @o_i20, ptr @o_i24, ptr @o_i31, ptr @o_i33, ptr @o_i40, ptr @o_i47, ptr @o_i48, ptr @o_i63, ptr @o_late_sgt_i7, ptr @o_late_sge_i7, ptr @o_late_slt_i7, ptr @o_late_ult_i7, ptr @o_late_sgt_i24, ptr @o_late_sge_i24, ptr @o_late_slt_i24, ptr @o_late_ult_i24, ptr @o_late_sgt_i31, ptr @o_late_sge_i31, ptr @o_late_slt_i31, ptr @o_late_ult_i31, ptr @o_late_divisor]
@data = private constant [11 x i64] [i64 0, i64 -1, i64 1, i64 -2, i64 6148914691236517205, i64 -6148914691236517206, i64 9223372036854775807, i64 -9223372036854775808, i64 1311768467463790320, i64 1085225944308731693, i64 -81985529070935226]

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare ptr @memset(ptr, i32, i64)
declare void @t_i1(i64, i64, ptr)
declare void @o_i1(i64, i64, ptr)
declare void @t_i2(i64, i64, ptr)
declare void @o_i2(i64, i64, ptr)
declare void @t_i3(i64, i64, ptr)
declare void @o_i3(i64, i64, ptr)
declare void @t_i4(i64, i64, ptr)
declare void @o_i4(i64, i64, ptr)
declare void @t_i5(i64, i64, ptr)
declare void @o_i5(i64, i64, ptr)
declare void @t_i6(i64, i64, ptr)
declare void @o_i6(i64, i64, ptr)
declare void @t_i7(i64, i64, ptr)
declare void @o_i7(i64, i64, ptr)
declare void @t_i9(i64, i64, ptr)
declare void @o_i9(i64, i64, ptr)
declare void @t_i12(i64, i64, ptr)
declare void @o_i12(i64, i64, ptr)
declare void @t_i15(i64, i64, ptr)
declare void @o_i15(i64, i64, ptr)
declare void @t_i17(i64, i64, ptr)
declare void @o_i17(i64, i64, ptr)
declare void @t_i20(i64, i64, ptr)
declare void @o_i20(i64, i64, ptr)
declare void @t_i24(i64, i64, ptr)
declare void @o_i24(i64, i64, ptr)
declare void @t_i31(i64, i64, ptr)
declare void @o_i31(i64, i64, ptr)
declare void @t_i33(i64, i64, ptr)
declare void @o_i33(i64, i64, ptr)
declare void @t_i40(i64, i64, ptr)
declare void @o_i40(i64, i64, ptr)
declare void @t_i47(i64, i64, ptr)
declare void @o_i47(i64, i64, ptr)
declare void @t_i48(i64, i64, ptr)
declare void @o_i48(i64, i64, ptr)
declare void @t_i63(i64, i64, ptr)
declare void @o_i63(i64, i64, ptr)
declare void @t_late_sgt_i7(i64, i64, ptr)
declare void @o_late_sgt_i7(i64, i64, ptr)
declare void @t_late_sge_i7(i64, i64, ptr)
declare void @o_late_sge_i7(i64, i64, ptr)
declare void @t_late_slt_i7(i64, i64, ptr)
declare void @o_late_slt_i7(i64, i64, ptr)
declare void @t_late_ult_i7(i64, i64, ptr)
declare void @o_late_ult_i7(i64, i64, ptr)
declare void @t_late_sgt_i24(i64, i64, ptr)
declare void @o_late_sgt_i24(i64, i64, ptr)
declare void @t_late_sge_i24(i64, i64, ptr)
declare void @o_late_sge_i24(i64, i64, ptr)
declare void @t_late_slt_i24(i64, i64, ptr)
declare void @o_late_slt_i24(i64, i64, ptr)
declare void @t_late_ult_i24(i64, i64, ptr)
declare void @o_late_ult_i24(i64, i64, ptr)
declare void @t_late_sgt_i31(i64, i64, ptr)
declare void @o_late_sgt_i31(i64, i64, ptr)
declare void @t_late_sge_i31(i64, i64, ptr)
declare void @o_late_sge_i31(i64, i64, ptr)
declare void @t_late_slt_i31(i64, i64, ptr)
declare void @o_late_slt_i31(i64, i64, ptr)
declare void @t_late_ult_i31(i64, i64, ptr)
declare void @o_late_ult_i31(i64, i64, ptr)
declare void @t_late_divisor(i64, i64, ptr)
declare void @o_late_divisor(i64, i64, ptr)

define i1 @check(ptr %ours, ptr %theirs) {
entry:
  %x = alloca [256 x i8], align 16
  %y = alloca [256 x i8], align 16
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %row = udiv i64 %i, 11
  %column = urem i64 %i, 11
  %pa = getelementptr i64, ptr @data, i64 %row
  %pb = getelementptr i64, ptr @data, i64 %column
  %a = load i64, ptr %pa
  %b = load i64, ptr %pb
  %sx = call ptr @memset(ptr %x, i32 85, i64 256)
  %sy = call ptr @memset(ptr %y, i32 85, i64 256)
  call void %ours(i64 %a, i64 %b, ptr %x)
  call void %theirs(i64 %a, i64 %b, ptr %y)
  %d = call i32 @memcmp(ptr %x, ptr %y, i64 256)
  %bad = icmp ne i32 %d, 0
  br i1 %bad, label %exit, label %next
next:
  %i1 = add i64 %i, 1
  %done = icmp eq i64 %i1, 121
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %bad
}

define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %failures = phi i32 [ 0, %entry ], [ %total, %next ]
  %po = getelementptr ptr, ptr @ours, i64 %i
  %pt = getelementptr ptr, ptr @theirs, i64 %i
  %o = load ptr, ptr %po
  %t = load ptr, ptr %pt
  %bad = call i1 @check(ptr %o, ptr %t)
  br i1 %bad, label %report, label %next
report:
  %pn = getelementptr ptr, ptr @names, i64 %i
  %n = load ptr, ptr %pn
  %p = call i32 @puts(ptr %n)
  br label %next
next:
  %z = zext i1 %bad to i32
  %total = add i32 %failures, %z
  %i1 = add i64 %i, 1
  %done = icmp eq i64 %i1, 32
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %total
}
