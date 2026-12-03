; Execution checker for atomic_flag_tests.ll: each function on memory
; values and operands, against results computed beforehand. A failed
; case prints the function's name; main returns the failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %name) {
entry:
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
@cell_i8 = internal global i8 0
@cell_i16 = internal global i16 0
@cell_i32 = internal global i32 0
@cell_i64 = internal global i64 0
declare i1 @add_new_eq_i8(ptr, i8)
@add_new_eq_i8_name = private constant [14 x i8] c"add_new_eq_i8\00"
declare i1 @add_new_ne_i16(ptr, i16)
@add_new_ne_i16_name = private constant [15 x i8] c"add_new_ne_i16\00"
declare i1 @add_new_slt_i32(ptr, i32)
@add_new_slt_i32_name = private constant [16 x i8] c"add_new_slt_i32\00"
declare i1 @add_new_sgt_i64(ptr, i64)
@add_new_sgt_i64_name = private constant [16 x i8] c"add_new_sgt_i64\00"
declare i1 @add_new_sge_i8(ptr, i8)
@add_new_sge_i8_name = private constant [15 x i8] c"add_new_sge_i8\00"
declare i1 @add_new_sle_i16(ptr, i16)
@add_new_sle_i16_name = private constant [16 x i8] c"add_new_sle_i16\00"
declare i1 @sub_new_eq_i16(ptr, i16)
@sub_new_eq_i16_name = private constant [15 x i8] c"sub_new_eq_i16\00"
declare i1 @sub_new_ne_i32(ptr, i32)
@sub_new_ne_i32_name = private constant [15 x i8] c"sub_new_ne_i32\00"
declare i1 @sub_new_slt_i64(ptr, i64)
@sub_new_slt_i64_name = private constant [16 x i8] c"sub_new_slt_i64\00"
declare i1 @sub_new_sgt_i8(ptr, i8)
@sub_new_sgt_i8_name = private constant [15 x i8] c"sub_new_sgt_i8\00"
declare i1 @sub_new_sge_i16(ptr, i16)
@sub_new_sge_i16_name = private constant [16 x i8] c"sub_new_sge_i16\00"
declare i1 @sub_new_sle_i32(ptr, i32)
@sub_new_sle_i32_name = private constant [16 x i8] c"sub_new_sle_i32\00"
declare i1 @and_new_eq_i32(ptr, i32)
@and_new_eq_i32_name = private constant [15 x i8] c"and_new_eq_i32\00"
declare i1 @and_new_ne_i64(ptr, i64)
@and_new_ne_i64_name = private constant [15 x i8] c"and_new_ne_i64\00"
declare i1 @and_new_slt_i8(ptr, i8)
@and_new_slt_i8_name = private constant [15 x i8] c"and_new_slt_i8\00"
declare i1 @and_new_sgt_i16(ptr, i16)
@and_new_sgt_i16_name = private constant [16 x i8] c"and_new_sgt_i16\00"
declare i1 @and_new_sge_i32(ptr, i32)
@and_new_sge_i32_name = private constant [16 x i8] c"and_new_sge_i32\00"
declare i1 @and_new_sle_i64(ptr, i64)
@and_new_sle_i64_name = private constant [16 x i8] c"and_new_sle_i64\00"
declare i1 @or_new_eq_i64(ptr, i64)
@or_new_eq_i64_name = private constant [14 x i8] c"or_new_eq_i64\00"
declare i1 @or_new_ne_i8(ptr, i8)
@or_new_ne_i8_name = private constant [13 x i8] c"or_new_ne_i8\00"
declare i1 @or_new_slt_i16(ptr, i16)
@or_new_slt_i16_name = private constant [15 x i8] c"or_new_slt_i16\00"
declare i1 @or_new_sgt_i32(ptr, i32)
@or_new_sgt_i32_name = private constant [15 x i8] c"or_new_sgt_i32\00"
declare i1 @or_new_sge_i64(ptr, i64)
@or_new_sge_i64_name = private constant [15 x i8] c"or_new_sge_i64\00"
declare i1 @or_new_sle_i8(ptr, i8)
@or_new_sle_i8_name = private constant [14 x i8] c"or_new_sle_i8\00"
declare i1 @xor_new_eq_i8(ptr, i8)
@xor_new_eq_i8_name = private constant [14 x i8] c"xor_new_eq_i8\00"
declare i1 @xor_new_ne_i16(ptr, i16)
@xor_new_ne_i16_name = private constant [15 x i8] c"xor_new_ne_i16\00"
declare i1 @xor_new_slt_i32(ptr, i32)
@xor_new_slt_i32_name = private constant [16 x i8] c"xor_new_slt_i32\00"
declare i1 @xor_new_sgt_i64(ptr, i64)
@xor_new_sgt_i64_name = private constant [16 x i8] c"xor_new_sgt_i64\00"
declare i1 @xor_new_sge_i8(ptr, i8)
@xor_new_sge_i8_name = private constant [15 x i8] c"xor_new_sge_i8\00"
declare i1 @xor_new_sle_i16(ptr, i16)
@xor_new_sle_i16_name = private constant [16 x i8] c"xor_new_sle_i16\00"
declare i1 @sub_old_eq_i16(ptr, i16)
@sub_old_eq_i16_name = private constant [15 x i8] c"sub_old_eq_i16\00"
declare i1 @xor_old_ne_i16(ptr, i16)
@xor_old_ne_i16_name = private constant [15 x i8] c"xor_old_ne_i16\00"
declare i1 @add_old_neg_i16(ptr, i16)
@add_old_neg_i16_name = private constant [16 x i8] c"add_old_neg_i16\00"
declare i1 @sub_old_eq_i32(ptr, i32)
@sub_old_eq_i32_name = private constant [15 x i8] c"sub_old_eq_i32\00"
declare i1 @xor_old_ne_i32(ptr, i32)
@xor_old_ne_i32_name = private constant [15 x i8] c"xor_old_ne_i32\00"
declare i1 @add_old_neg_i32(ptr, i32)
@add_old_neg_i32_name = private constant [16 x i8] c"add_old_neg_i32\00"
declare i1 @sub_old_eq_i64(ptr, i64)
@sub_old_eq_i64_name = private constant [15 x i8] c"sub_old_eq_i64\00"
declare i1 @xor_old_ne_i64(ptr, i64)
@xor_old_ne_i64_name = private constant [15 x i8] c"xor_old_ne_i64\00"
declare i1 @add_old_neg_i64(ptr, i64)
@add_old_neg_i64_name = private constant [16 x i8] c"add_old_neg_i64\00"
declare i1 @sub_old_ult_i32(ptr, i32)
@sub_old_ult_i32_name = private constant [16 x i8] c"sub_old_ult_i32\00"
declare i1 @sub_old_ugt_i32(ptr, i32)
@sub_old_ugt_i32_name = private constant [16 x i8] c"sub_old_ugt_i32\00"
declare i1 @sub_old_ule_i32(ptr, i32)
@sub_old_ule_i32_name = private constant [16 x i8] c"sub_old_ule_i32\00"
declare i1 @sub_old_uge_i32(ptr, i32)
@sub_old_uge_i32_name = private constant [16 x i8] c"sub_old_uge_i32\00"
declare i1 @sub_old_slt_i32(ptr, i32)
@sub_old_slt_i32_name = private constant [16 x i8] c"sub_old_slt_i32\00"
declare i1 @sub_old_sgt_i32(ptr, i32)
@sub_old_sgt_i32_name = private constant [16 x i8] c"sub_old_sgt_i32\00"
declare i1 @sub_old_sle_i32(ptr, i32)
@sub_old_sle_i32_name = private constant [16 x i8] c"sub_old_sle_i32\00"
declare i1 @sub_old_sge_i32(ptr, i32)
@sub_old_sge_i32_name = private constant [16 x i8] c"sub_old_sge_i32\00"
declare i1 @sub_one_last_i64(ptr)
@sub_one_last_i64_name = private constant [17 x i8] c"sub_one_last_i64\00"
declare i1 @add_minus_one_i16(ptr)
@add_minus_one_i16_name = private constant [18 x i8] c"add_minus_one_i16\00"
declare i1 @add_one_sign_i8(ptr)
@add_one_sign_i8_name = private constant [16 x i8] c"add_one_sign_i8\00"
declare i1 @sub_one_below_i32(ptr)
@sub_one_below_i32_name = private constant [18 x i8] c"sub_one_below_i32\00"
declare i1 @and_constant_i32(ptr)
@and_constant_i32_name = private constant [17 x i8] c"and_constant_i32\00"
declare i32 @or_both_i32(ptr, i32)
@or_both_i32_name = private constant [12 x i8] c"or_both_i32\00"
declare i32 @add_branch_i64(ptr, i64)
@add_branch_i64_name = private constant [15 x i8] c"add_branch_i64\00"
declare i32 @add_eq_clobbered_i32(ptr, i32)
@add_eq_clobbered_i32_name = private constant [21 x i8] c"add_eq_clobbered_i32\00"
declare i32 @add_ne_clobbered_i32(ptr, i32)
@add_ne_clobbered_i32_name = private constant [21 x i8] c"add_ne_clobbered_i32\00"
declare i32 @add_slt_clobbered_i32(ptr, i32)
@add_slt_clobbered_i32_name = private constant [22 x i8] c"add_slt_clobbered_i32\00"
declare i32 @add_sgt_clobbered_i32(ptr, i32)
@add_sgt_clobbered_i32_name = private constant [22 x i8] c"add_sgt_clobbered_i32\00"
declare i32 @add_two_conditions_i32(ptr, i32)
@add_two_conditions_i32_name = private constant [23 x i8] c"add_two_conditions_i32\00"
declare i32 @sub_value_read_i32(ptr, i32)
@sub_value_read_i32_name = private constant [19 x i8] c"sub_value_read_i32\00"
declare i1 @and_old_ne_i32(ptr, i32)
@and_old_ne_i32_name = private constant [15 x i8] c"and_old_ne_i32\00"

define i32 @main() {
  store i8 0, ptr @cell_i8
  %r1 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 0)
  %m1 = load i8, ptr @cell_i8
  %rok1 = icmp eq i1 %r1, true
  %mok1 = icmp eq i8 %m1, 0
  %ok1 = and i1 %rok1, %mok1
  call void @check(i1 %ok1, ptr @add_new_eq_i8_name)
  store i8 0, ptr @cell_i8
  %r2 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 1)
  %m2 = load i8, ptr @cell_i8
  %rok2 = icmp eq i1 %r2, false
  %mok2 = icmp eq i8 %m2, 1
  %ok2 = and i1 %rok2, %mok2
  call void @check(i1 %ok2, ptr @add_new_eq_i8_name)
  store i8 0, ptr @cell_i8
  %r3 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -1)
  %m3 = load i8, ptr @cell_i8
  %rok3 = icmp eq i1 %r3, false
  %mok3 = icmp eq i8 %m3, -1
  %ok3 = and i1 %rok3, %mok3
  call void @check(i1 %ok3, ptr @add_new_eq_i8_name)
  store i8 0, ptr @cell_i8
  %r4 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -128)
  %m4 = load i8, ptr @cell_i8
  %rok4 = icmp eq i1 %r4, false
  %mok4 = icmp eq i8 %m4, -128
  %ok4 = and i1 %rok4, %mok4
  call void @check(i1 %ok4, ptr @add_new_eq_i8_name)
  store i8 0, ptr @cell_i8
  %r5 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 15)
  %m5 = load i8, ptr @cell_i8
  %rok5 = icmp eq i1 %r5, false
  %mok5 = icmp eq i8 %m5, 15
  %ok5 = and i1 %rok5, %mok5
  call void @check(i1 %ok5, ptr @add_new_eq_i8_name)
  store i8 1, ptr @cell_i8
  %r6 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 0)
  %m6 = load i8, ptr @cell_i8
  %rok6 = icmp eq i1 %r6, false
  %mok6 = icmp eq i8 %m6, 1
  %ok6 = and i1 %rok6, %mok6
  call void @check(i1 %ok6, ptr @add_new_eq_i8_name)
  store i8 1, ptr @cell_i8
  %r7 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 1)
  %m7 = load i8, ptr @cell_i8
  %rok7 = icmp eq i1 %r7, false
  %mok7 = icmp eq i8 %m7, 2
  %ok7 = and i1 %rok7, %mok7
  call void @check(i1 %ok7, ptr @add_new_eq_i8_name)
  store i8 1, ptr @cell_i8
  %r8 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -1)
  %m8 = load i8, ptr @cell_i8
  %rok8 = icmp eq i1 %r8, true
  %mok8 = icmp eq i8 %m8, 0
  %ok8 = and i1 %rok8, %mok8
  call void @check(i1 %ok8, ptr @add_new_eq_i8_name)
  store i8 1, ptr @cell_i8
  %r9 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -128)
  %m9 = load i8, ptr @cell_i8
  %rok9 = icmp eq i1 %r9, false
  %mok9 = icmp eq i8 %m9, -127
  %ok9 = and i1 %rok9, %mok9
  call void @check(i1 %ok9, ptr @add_new_eq_i8_name)
  store i8 1, ptr @cell_i8
  %r10 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 15)
  %m10 = load i8, ptr @cell_i8
  %rok10 = icmp eq i1 %r10, false
  %mok10 = icmp eq i8 %m10, 16
  %ok10 = and i1 %rok10, %mok10
  call void @check(i1 %ok10, ptr @add_new_eq_i8_name)
  store i8 -1, ptr @cell_i8
  %r11 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 0)
  %m11 = load i8, ptr @cell_i8
  %rok11 = icmp eq i1 %r11, false
  %mok11 = icmp eq i8 %m11, -1
  %ok11 = and i1 %rok11, %mok11
  call void @check(i1 %ok11, ptr @add_new_eq_i8_name)
  store i8 -1, ptr @cell_i8
  %r12 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 1)
  %m12 = load i8, ptr @cell_i8
  %rok12 = icmp eq i1 %r12, true
  %mok12 = icmp eq i8 %m12, 0
  %ok12 = and i1 %rok12, %mok12
  call void @check(i1 %ok12, ptr @add_new_eq_i8_name)
  store i8 -1, ptr @cell_i8
  %r13 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -1)
  %m13 = load i8, ptr @cell_i8
  %rok13 = icmp eq i1 %r13, false
  %mok13 = icmp eq i8 %m13, -2
  %ok13 = and i1 %rok13, %mok13
  call void @check(i1 %ok13, ptr @add_new_eq_i8_name)
  store i8 -1, ptr @cell_i8
  %r14 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -128)
  %m14 = load i8, ptr @cell_i8
  %rok14 = icmp eq i1 %r14, false
  %mok14 = icmp eq i8 %m14, 127
  %ok14 = and i1 %rok14, %mok14
  call void @check(i1 %ok14, ptr @add_new_eq_i8_name)
  store i8 -1, ptr @cell_i8
  %r15 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 15)
  %m15 = load i8, ptr @cell_i8
  %rok15 = icmp eq i1 %r15, false
  %mok15 = icmp eq i8 %m15, 14
  %ok15 = and i1 %rok15, %mok15
  call void @check(i1 %ok15, ptr @add_new_eq_i8_name)
  store i8 -128, ptr @cell_i8
  %r16 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 0)
  %m16 = load i8, ptr @cell_i8
  %rok16 = icmp eq i1 %r16, false
  %mok16 = icmp eq i8 %m16, -128
  %ok16 = and i1 %rok16, %mok16
  call void @check(i1 %ok16, ptr @add_new_eq_i8_name)
  store i8 -128, ptr @cell_i8
  %r17 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 1)
  %m17 = load i8, ptr @cell_i8
  %rok17 = icmp eq i1 %r17, false
  %mok17 = icmp eq i8 %m17, -127
  %ok17 = and i1 %rok17, %mok17
  call void @check(i1 %ok17, ptr @add_new_eq_i8_name)
  store i8 -128, ptr @cell_i8
  %r18 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -1)
  %m18 = load i8, ptr @cell_i8
  %rok18 = icmp eq i1 %r18, false
  %mok18 = icmp eq i8 %m18, 127
  %ok18 = and i1 %rok18, %mok18
  call void @check(i1 %ok18, ptr @add_new_eq_i8_name)
  store i8 -128, ptr @cell_i8
  %r19 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -128)
  %m19 = load i8, ptr @cell_i8
  %rok19 = icmp eq i1 %r19, true
  %mok19 = icmp eq i8 %m19, 0
  %ok19 = and i1 %rok19, %mok19
  call void @check(i1 %ok19, ptr @add_new_eq_i8_name)
  store i8 -128, ptr @cell_i8
  %r20 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 15)
  %m20 = load i8, ptr @cell_i8
  %rok20 = icmp eq i1 %r20, false
  %mok20 = icmp eq i8 %m20, -113
  %ok20 = and i1 %rok20, %mok20
  call void @check(i1 %ok20, ptr @add_new_eq_i8_name)
  store i8 127, ptr @cell_i8
  %r21 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 0)
  %m21 = load i8, ptr @cell_i8
  %rok21 = icmp eq i1 %r21, false
  %mok21 = icmp eq i8 %m21, 127
  %ok21 = and i1 %rok21, %mok21
  call void @check(i1 %ok21, ptr @add_new_eq_i8_name)
  store i8 127, ptr @cell_i8
  %r22 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 1)
  %m22 = load i8, ptr @cell_i8
  %rok22 = icmp eq i1 %r22, false
  %mok22 = icmp eq i8 %m22, -128
  %ok22 = and i1 %rok22, %mok22
  call void @check(i1 %ok22, ptr @add_new_eq_i8_name)
  store i8 127, ptr @cell_i8
  %r23 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -1)
  %m23 = load i8, ptr @cell_i8
  %rok23 = icmp eq i1 %r23, false
  %mok23 = icmp eq i8 %m23, 126
  %ok23 = and i1 %rok23, %mok23
  call void @check(i1 %ok23, ptr @add_new_eq_i8_name)
  store i8 127, ptr @cell_i8
  %r24 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -128)
  %m24 = load i8, ptr @cell_i8
  %rok24 = icmp eq i1 %r24, false
  %mok24 = icmp eq i8 %m24, -1
  %ok24 = and i1 %rok24, %mok24
  call void @check(i1 %ok24, ptr @add_new_eq_i8_name)
  store i8 127, ptr @cell_i8
  %r25 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 15)
  %m25 = load i8, ptr @cell_i8
  %rok25 = icmp eq i1 %r25, false
  %mok25 = icmp eq i8 %m25, -114
  %ok25 = and i1 %rok25, %mok25
  call void @check(i1 %ok25, ptr @add_new_eq_i8_name)
  store i8 90, ptr @cell_i8
  %r26 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 0)
  %m26 = load i8, ptr @cell_i8
  %rok26 = icmp eq i1 %r26, false
  %mok26 = icmp eq i8 %m26, 90
  %ok26 = and i1 %rok26, %mok26
  call void @check(i1 %ok26, ptr @add_new_eq_i8_name)
  store i8 90, ptr @cell_i8
  %r27 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 1)
  %m27 = load i8, ptr @cell_i8
  %rok27 = icmp eq i1 %r27, false
  %mok27 = icmp eq i8 %m27, 91
  %ok27 = and i1 %rok27, %mok27
  call void @check(i1 %ok27, ptr @add_new_eq_i8_name)
  store i8 90, ptr @cell_i8
  %r28 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -1)
  %m28 = load i8, ptr @cell_i8
  %rok28 = icmp eq i1 %r28, false
  %mok28 = icmp eq i8 %m28, 89
  %ok28 = and i1 %rok28, %mok28
  call void @check(i1 %ok28, ptr @add_new_eq_i8_name)
  store i8 90, ptr @cell_i8
  %r29 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 -128)
  %m29 = load i8, ptr @cell_i8
  %rok29 = icmp eq i1 %r29, false
  %mok29 = icmp eq i8 %m29, -38
  %ok29 = and i1 %rok29, %mok29
  call void @check(i1 %ok29, ptr @add_new_eq_i8_name)
  store i8 90, ptr @cell_i8
  %r30 = call i1 @add_new_eq_i8(ptr @cell_i8, i8 15)
  %m30 = load i8, ptr @cell_i8
  %rok30 = icmp eq i1 %r30, false
  %mok30 = icmp eq i8 %m30, 105
  %ok30 = and i1 %rok30, %mok30
  call void @check(i1 %ok30, ptr @add_new_eq_i8_name)
  store i16 0, ptr @cell_i16
  %r31 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 0)
  %m31 = load i16, ptr @cell_i16
  %rok31 = icmp eq i1 %r31, false
  %mok31 = icmp eq i16 %m31, 0
  %ok31 = and i1 %rok31, %mok31
  call void @check(i1 %ok31, ptr @add_new_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r32 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 1)
  %m32 = load i16, ptr @cell_i16
  %rok32 = icmp eq i1 %r32, true
  %mok32 = icmp eq i16 %m32, 1
  %ok32 = and i1 %rok32, %mok32
  call void @check(i1 %ok32, ptr @add_new_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r33 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -1)
  %m33 = load i16, ptr @cell_i16
  %rok33 = icmp eq i1 %r33, true
  %mok33 = icmp eq i16 %m33, -1
  %ok33 = and i1 %rok33, %mok33
  call void @check(i1 %ok33, ptr @add_new_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r34 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m34 = load i16, ptr @cell_i16
  %rok34 = icmp eq i1 %r34, true
  %mok34 = icmp eq i16 %m34, -32768
  %ok34 = and i1 %rok34, %mok34
  call void @check(i1 %ok34, ptr @add_new_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r35 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 3855)
  %m35 = load i16, ptr @cell_i16
  %rok35 = icmp eq i1 %r35, true
  %mok35 = icmp eq i16 %m35, 3855
  %ok35 = and i1 %rok35, %mok35
  call void @check(i1 %ok35, ptr @add_new_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r36 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 0)
  %m36 = load i16, ptr @cell_i16
  %rok36 = icmp eq i1 %r36, true
  %mok36 = icmp eq i16 %m36, 1
  %ok36 = and i1 %rok36, %mok36
  call void @check(i1 %ok36, ptr @add_new_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r37 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 1)
  %m37 = load i16, ptr @cell_i16
  %rok37 = icmp eq i1 %r37, true
  %mok37 = icmp eq i16 %m37, 2
  %ok37 = and i1 %rok37, %mok37
  call void @check(i1 %ok37, ptr @add_new_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r38 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -1)
  %m38 = load i16, ptr @cell_i16
  %rok38 = icmp eq i1 %r38, false
  %mok38 = icmp eq i16 %m38, 0
  %ok38 = and i1 %rok38, %mok38
  call void @check(i1 %ok38, ptr @add_new_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r39 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m39 = load i16, ptr @cell_i16
  %rok39 = icmp eq i1 %r39, true
  %mok39 = icmp eq i16 %m39, -32767
  %ok39 = and i1 %rok39, %mok39
  call void @check(i1 %ok39, ptr @add_new_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r40 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 3855)
  %m40 = load i16, ptr @cell_i16
  %rok40 = icmp eq i1 %r40, true
  %mok40 = icmp eq i16 %m40, 3856
  %ok40 = and i1 %rok40, %mok40
  call void @check(i1 %ok40, ptr @add_new_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r41 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 0)
  %m41 = load i16, ptr @cell_i16
  %rok41 = icmp eq i1 %r41, true
  %mok41 = icmp eq i16 %m41, -1
  %ok41 = and i1 %rok41, %mok41
  call void @check(i1 %ok41, ptr @add_new_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r42 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 1)
  %m42 = load i16, ptr @cell_i16
  %rok42 = icmp eq i1 %r42, false
  %mok42 = icmp eq i16 %m42, 0
  %ok42 = and i1 %rok42, %mok42
  call void @check(i1 %ok42, ptr @add_new_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r43 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -1)
  %m43 = load i16, ptr @cell_i16
  %rok43 = icmp eq i1 %r43, true
  %mok43 = icmp eq i16 %m43, -2
  %ok43 = and i1 %rok43, %mok43
  call void @check(i1 %ok43, ptr @add_new_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r44 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m44 = load i16, ptr @cell_i16
  %rok44 = icmp eq i1 %r44, true
  %mok44 = icmp eq i16 %m44, 32767
  %ok44 = and i1 %rok44, %mok44
  call void @check(i1 %ok44, ptr @add_new_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r45 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 3855)
  %m45 = load i16, ptr @cell_i16
  %rok45 = icmp eq i1 %r45, true
  %mok45 = icmp eq i16 %m45, 3854
  %ok45 = and i1 %rok45, %mok45
  call void @check(i1 %ok45, ptr @add_new_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r46 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 0)
  %m46 = load i16, ptr @cell_i16
  %rok46 = icmp eq i1 %r46, true
  %mok46 = icmp eq i16 %m46, -32768
  %ok46 = and i1 %rok46, %mok46
  call void @check(i1 %ok46, ptr @add_new_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r47 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 1)
  %m47 = load i16, ptr @cell_i16
  %rok47 = icmp eq i1 %r47, true
  %mok47 = icmp eq i16 %m47, -32767
  %ok47 = and i1 %rok47, %mok47
  call void @check(i1 %ok47, ptr @add_new_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r48 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -1)
  %m48 = load i16, ptr @cell_i16
  %rok48 = icmp eq i1 %r48, true
  %mok48 = icmp eq i16 %m48, 32767
  %ok48 = and i1 %rok48, %mok48
  call void @check(i1 %ok48, ptr @add_new_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r49 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m49 = load i16, ptr @cell_i16
  %rok49 = icmp eq i1 %r49, false
  %mok49 = icmp eq i16 %m49, 0
  %ok49 = and i1 %rok49, %mok49
  call void @check(i1 %ok49, ptr @add_new_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r50 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 3855)
  %m50 = load i16, ptr @cell_i16
  %rok50 = icmp eq i1 %r50, true
  %mok50 = icmp eq i16 %m50, -28913
  %ok50 = and i1 %rok50, %mok50
  call void @check(i1 %ok50, ptr @add_new_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r51 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 0)
  %m51 = load i16, ptr @cell_i16
  %rok51 = icmp eq i1 %r51, true
  %mok51 = icmp eq i16 %m51, 32767
  %ok51 = and i1 %rok51, %mok51
  call void @check(i1 %ok51, ptr @add_new_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r52 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 1)
  %m52 = load i16, ptr @cell_i16
  %rok52 = icmp eq i1 %r52, true
  %mok52 = icmp eq i16 %m52, -32768
  %ok52 = and i1 %rok52, %mok52
  call void @check(i1 %ok52, ptr @add_new_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r53 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -1)
  %m53 = load i16, ptr @cell_i16
  %rok53 = icmp eq i1 %r53, true
  %mok53 = icmp eq i16 %m53, 32766
  %ok53 = and i1 %rok53, %mok53
  call void @check(i1 %ok53, ptr @add_new_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r54 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m54 = load i16, ptr @cell_i16
  %rok54 = icmp eq i1 %r54, true
  %mok54 = icmp eq i16 %m54, -1
  %ok54 = and i1 %rok54, %mok54
  call void @check(i1 %ok54, ptr @add_new_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r55 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 3855)
  %m55 = load i16, ptr @cell_i16
  %rok55 = icmp eq i1 %r55, true
  %mok55 = icmp eq i16 %m55, -28914
  %ok55 = and i1 %rok55, %mok55
  call void @check(i1 %ok55, ptr @add_new_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r56 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 0)
  %m56 = load i16, ptr @cell_i16
  %rok56 = icmp eq i1 %r56, true
  %mok56 = icmp eq i16 %m56, 23130
  %ok56 = and i1 %rok56, %mok56
  call void @check(i1 %ok56, ptr @add_new_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r57 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 1)
  %m57 = load i16, ptr @cell_i16
  %rok57 = icmp eq i1 %r57, true
  %mok57 = icmp eq i16 %m57, 23131
  %ok57 = and i1 %rok57, %mok57
  call void @check(i1 %ok57, ptr @add_new_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r58 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -1)
  %m58 = load i16, ptr @cell_i16
  %rok58 = icmp eq i1 %r58, true
  %mok58 = icmp eq i16 %m58, 23129
  %ok58 = and i1 %rok58, %mok58
  call void @check(i1 %ok58, ptr @add_new_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r59 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m59 = load i16, ptr @cell_i16
  %rok59 = icmp eq i1 %r59, true
  %mok59 = icmp eq i16 %m59, -9638
  %ok59 = and i1 %rok59, %mok59
  call void @check(i1 %ok59, ptr @add_new_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r60 = call i1 @add_new_ne_i16(ptr @cell_i16, i16 3855)
  %m60 = load i16, ptr @cell_i16
  %rok60 = icmp eq i1 %r60, true
  %mok60 = icmp eq i16 %m60, 26985
  %ok60 = and i1 %rok60, %mok60
  call void @check(i1 %ok60, ptr @add_new_ne_i16_name)
  store i32 0, ptr @cell_i32
  %r61 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 0)
  %m61 = load i32, ptr @cell_i32
  %rok61 = icmp eq i1 %r61, false
  %mok61 = icmp eq i32 %m61, 0
  %ok61 = and i1 %rok61, %mok61
  call void @check(i1 %ok61, ptr @add_new_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r62 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 1)
  %m62 = load i32, ptr @cell_i32
  %rok62 = icmp eq i1 %r62, false
  %mok62 = icmp eq i32 %m62, 1
  %ok62 = and i1 %rok62, %mok62
  call void @check(i1 %ok62, ptr @add_new_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r63 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -1)
  %m63 = load i32, ptr @cell_i32
  %rok63 = icmp eq i1 %r63, true
  %mok63 = icmp eq i32 %m63, -1
  %ok63 = and i1 %rok63, %mok63
  call void @check(i1 %ok63, ptr @add_new_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r64 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m64 = load i32, ptr @cell_i32
  %rok64 = icmp eq i1 %r64, true
  %mok64 = icmp eq i32 %m64, -2147483648
  %ok64 = and i1 %rok64, %mok64
  call void @check(i1 %ok64, ptr @add_new_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r65 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m65 = load i32, ptr @cell_i32
  %rok65 = icmp eq i1 %r65, false
  %mok65 = icmp eq i32 %m65, 252645135
  %ok65 = and i1 %rok65, %mok65
  call void @check(i1 %ok65, ptr @add_new_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r66 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 0)
  %m66 = load i32, ptr @cell_i32
  %rok66 = icmp eq i1 %r66, false
  %mok66 = icmp eq i32 %m66, 1
  %ok66 = and i1 %rok66, %mok66
  call void @check(i1 %ok66, ptr @add_new_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r67 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 1)
  %m67 = load i32, ptr @cell_i32
  %rok67 = icmp eq i1 %r67, false
  %mok67 = icmp eq i32 %m67, 2
  %ok67 = and i1 %rok67, %mok67
  call void @check(i1 %ok67, ptr @add_new_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r68 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -1)
  %m68 = load i32, ptr @cell_i32
  %rok68 = icmp eq i1 %r68, false
  %mok68 = icmp eq i32 %m68, 0
  %ok68 = and i1 %rok68, %mok68
  call void @check(i1 %ok68, ptr @add_new_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r69 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m69 = load i32, ptr @cell_i32
  %rok69 = icmp eq i1 %r69, true
  %mok69 = icmp eq i32 %m69, -2147483647
  %ok69 = and i1 %rok69, %mok69
  call void @check(i1 %ok69, ptr @add_new_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r70 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m70 = load i32, ptr @cell_i32
  %rok70 = icmp eq i1 %r70, false
  %mok70 = icmp eq i32 %m70, 252645136
  %ok70 = and i1 %rok70, %mok70
  call void @check(i1 %ok70, ptr @add_new_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r71 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 0)
  %m71 = load i32, ptr @cell_i32
  %rok71 = icmp eq i1 %r71, true
  %mok71 = icmp eq i32 %m71, -1
  %ok71 = and i1 %rok71, %mok71
  call void @check(i1 %ok71, ptr @add_new_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r72 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 1)
  %m72 = load i32, ptr @cell_i32
  %rok72 = icmp eq i1 %r72, false
  %mok72 = icmp eq i32 %m72, 0
  %ok72 = and i1 %rok72, %mok72
  call void @check(i1 %ok72, ptr @add_new_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r73 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -1)
  %m73 = load i32, ptr @cell_i32
  %rok73 = icmp eq i1 %r73, true
  %mok73 = icmp eq i32 %m73, -2
  %ok73 = and i1 %rok73, %mok73
  call void @check(i1 %ok73, ptr @add_new_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r74 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m74 = load i32, ptr @cell_i32
  %rok74 = icmp eq i1 %r74, false
  %mok74 = icmp eq i32 %m74, 2147483647
  %ok74 = and i1 %rok74, %mok74
  call void @check(i1 %ok74, ptr @add_new_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r75 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m75 = load i32, ptr @cell_i32
  %rok75 = icmp eq i1 %r75, false
  %mok75 = icmp eq i32 %m75, 252645134
  %ok75 = and i1 %rok75, %mok75
  call void @check(i1 %ok75, ptr @add_new_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r76 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 0)
  %m76 = load i32, ptr @cell_i32
  %rok76 = icmp eq i1 %r76, true
  %mok76 = icmp eq i32 %m76, -2147483648
  %ok76 = and i1 %rok76, %mok76
  call void @check(i1 %ok76, ptr @add_new_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r77 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 1)
  %m77 = load i32, ptr @cell_i32
  %rok77 = icmp eq i1 %r77, true
  %mok77 = icmp eq i32 %m77, -2147483647
  %ok77 = and i1 %rok77, %mok77
  call void @check(i1 %ok77, ptr @add_new_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r78 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -1)
  %m78 = load i32, ptr @cell_i32
  %rok78 = icmp eq i1 %r78, false
  %mok78 = icmp eq i32 %m78, 2147483647
  %ok78 = and i1 %rok78, %mok78
  call void @check(i1 %ok78, ptr @add_new_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r79 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m79 = load i32, ptr @cell_i32
  %rok79 = icmp eq i1 %r79, false
  %mok79 = icmp eq i32 %m79, 0
  %ok79 = and i1 %rok79, %mok79
  call void @check(i1 %ok79, ptr @add_new_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r80 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m80 = load i32, ptr @cell_i32
  %rok80 = icmp eq i1 %r80, true
  %mok80 = icmp eq i32 %m80, -1894838513
  %ok80 = and i1 %rok80, %mok80
  call void @check(i1 %ok80, ptr @add_new_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r81 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 0)
  %m81 = load i32, ptr @cell_i32
  %rok81 = icmp eq i1 %r81, false
  %mok81 = icmp eq i32 %m81, 2147483647
  %ok81 = and i1 %rok81, %mok81
  call void @check(i1 %ok81, ptr @add_new_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r82 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 1)
  %m82 = load i32, ptr @cell_i32
  %rok82 = icmp eq i1 %r82, true
  %mok82 = icmp eq i32 %m82, -2147483648
  %ok82 = and i1 %rok82, %mok82
  call void @check(i1 %ok82, ptr @add_new_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r83 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -1)
  %m83 = load i32, ptr @cell_i32
  %rok83 = icmp eq i1 %r83, false
  %mok83 = icmp eq i32 %m83, 2147483646
  %ok83 = and i1 %rok83, %mok83
  call void @check(i1 %ok83, ptr @add_new_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r84 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m84 = load i32, ptr @cell_i32
  %rok84 = icmp eq i1 %r84, true
  %mok84 = icmp eq i32 %m84, -1
  %ok84 = and i1 %rok84, %mok84
  call void @check(i1 %ok84, ptr @add_new_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r85 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m85 = load i32, ptr @cell_i32
  %rok85 = icmp eq i1 %r85, true
  %mok85 = icmp eq i32 %m85, -1894838514
  %ok85 = and i1 %rok85, %mok85
  call void @check(i1 %ok85, ptr @add_new_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r86 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 0)
  %m86 = load i32, ptr @cell_i32
  %rok86 = icmp eq i1 %r86, false
  %mok86 = icmp eq i32 %m86, 1515870810
  %ok86 = and i1 %rok86, %mok86
  call void @check(i1 %ok86, ptr @add_new_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r87 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 1)
  %m87 = load i32, ptr @cell_i32
  %rok87 = icmp eq i1 %r87, false
  %mok87 = icmp eq i32 %m87, 1515870811
  %ok87 = and i1 %rok87, %mok87
  call void @check(i1 %ok87, ptr @add_new_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r88 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -1)
  %m88 = load i32, ptr @cell_i32
  %rok88 = icmp eq i1 %r88, false
  %mok88 = icmp eq i32 %m88, 1515870809
  %ok88 = and i1 %rok88, %mok88
  call void @check(i1 %ok88, ptr @add_new_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r89 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m89 = load i32, ptr @cell_i32
  %rok89 = icmp eq i1 %r89, true
  %mok89 = icmp eq i32 %m89, -631612838
  %ok89 = and i1 %rok89, %mok89
  call void @check(i1 %ok89, ptr @add_new_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r90 = call i1 @add_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m90 = load i32, ptr @cell_i32
  %rok90 = icmp eq i1 %r90, false
  %mok90 = icmp eq i32 %m90, 1768515945
  %ok90 = and i1 %rok90, %mok90
  call void @check(i1 %ok90, ptr @add_new_slt_i32_name)
  store i64 0, ptr @cell_i64
  %r91 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 0)
  %m91 = load i64, ptr @cell_i64
  %rok91 = icmp eq i1 %r91, true
  %mok91 = icmp eq i64 %m91, 0
  %ok91 = and i1 %rok91, %mok91
  call void @check(i1 %ok91, ptr @add_new_sgt_i64_name)
  store i64 0, ptr @cell_i64
  %r92 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1)
  %m92 = load i64, ptr @cell_i64
  %rok92 = icmp eq i1 %r92, true
  %mok92 = icmp eq i64 %m92, 1
  %ok92 = and i1 %rok92, %mok92
  call void @check(i1 %ok92, ptr @add_new_sgt_i64_name)
  store i64 0, ptr @cell_i64
  %r93 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m93 = load i64, ptr @cell_i64
  %rok93 = icmp eq i1 %r93, false
  %mok93 = icmp eq i64 %m93, -1
  %ok93 = and i1 %rok93, %mok93
  call void @check(i1 %ok93, ptr @add_new_sgt_i64_name)
  store i64 0, ptr @cell_i64
  %r94 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m94 = load i64, ptr @cell_i64
  %rok94 = icmp eq i1 %r94, false
  %mok94 = icmp eq i64 %m94, -9223372036854775808
  %ok94 = and i1 %rok94, %mok94
  call void @check(i1 %ok94, ptr @add_new_sgt_i64_name)
  store i64 0, ptr @cell_i64
  %r95 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m95 = load i64, ptr @cell_i64
  %rok95 = icmp eq i1 %r95, true
  %mok95 = icmp eq i64 %m95, 1085102592571150095
  %ok95 = and i1 %rok95, %mok95
  call void @check(i1 %ok95, ptr @add_new_sgt_i64_name)
  store i64 1, ptr @cell_i64
  %r96 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 0)
  %m96 = load i64, ptr @cell_i64
  %rok96 = icmp eq i1 %r96, true
  %mok96 = icmp eq i64 %m96, 1
  %ok96 = and i1 %rok96, %mok96
  call void @check(i1 %ok96, ptr @add_new_sgt_i64_name)
  store i64 1, ptr @cell_i64
  %r97 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1)
  %m97 = load i64, ptr @cell_i64
  %rok97 = icmp eq i1 %r97, true
  %mok97 = icmp eq i64 %m97, 2
  %ok97 = and i1 %rok97, %mok97
  call void @check(i1 %ok97, ptr @add_new_sgt_i64_name)
  store i64 1, ptr @cell_i64
  %r98 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m98 = load i64, ptr @cell_i64
  %rok98 = icmp eq i1 %r98, true
  %mok98 = icmp eq i64 %m98, 0
  %ok98 = and i1 %rok98, %mok98
  call void @check(i1 %ok98, ptr @add_new_sgt_i64_name)
  store i64 1, ptr @cell_i64
  %r99 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m99 = load i64, ptr @cell_i64
  %rok99 = icmp eq i1 %r99, false
  %mok99 = icmp eq i64 %m99, -9223372036854775807
  %ok99 = and i1 %rok99, %mok99
  call void @check(i1 %ok99, ptr @add_new_sgt_i64_name)
  store i64 1, ptr @cell_i64
  %r100 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m100 = load i64, ptr @cell_i64
  %rok100 = icmp eq i1 %r100, true
  %mok100 = icmp eq i64 %m100, 1085102592571150096
  %ok100 = and i1 %rok100, %mok100
  call void @check(i1 %ok100, ptr @add_new_sgt_i64_name)
  store i64 -1, ptr @cell_i64
  %r101 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 0)
  %m101 = load i64, ptr @cell_i64
  %rok101 = icmp eq i1 %r101, false
  %mok101 = icmp eq i64 %m101, -1
  %ok101 = and i1 %rok101, %mok101
  call void @check(i1 %ok101, ptr @add_new_sgt_i64_name)
  store i64 -1, ptr @cell_i64
  %r102 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1)
  %m102 = load i64, ptr @cell_i64
  %rok102 = icmp eq i1 %r102, true
  %mok102 = icmp eq i64 %m102, 0
  %ok102 = and i1 %rok102, %mok102
  call void @check(i1 %ok102, ptr @add_new_sgt_i64_name)
  store i64 -1, ptr @cell_i64
  %r103 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m103 = load i64, ptr @cell_i64
  %rok103 = icmp eq i1 %r103, false
  %mok103 = icmp eq i64 %m103, -2
  %ok103 = and i1 %rok103, %mok103
  call void @check(i1 %ok103, ptr @add_new_sgt_i64_name)
  store i64 -1, ptr @cell_i64
  %r104 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m104 = load i64, ptr @cell_i64
  %rok104 = icmp eq i1 %r104, true
  %mok104 = icmp eq i64 %m104, 9223372036854775807
  %ok104 = and i1 %rok104, %mok104
  call void @check(i1 %ok104, ptr @add_new_sgt_i64_name)
  store i64 -1, ptr @cell_i64
  %r105 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m105 = load i64, ptr @cell_i64
  %rok105 = icmp eq i1 %r105, true
  %mok105 = icmp eq i64 %m105, 1085102592571150094
  %ok105 = and i1 %rok105, %mok105
  call void @check(i1 %ok105, ptr @add_new_sgt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r106 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 0)
  %m106 = load i64, ptr @cell_i64
  %rok106 = icmp eq i1 %r106, false
  %mok106 = icmp eq i64 %m106, -9223372036854775808
  %ok106 = and i1 %rok106, %mok106
  call void @check(i1 %ok106, ptr @add_new_sgt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r107 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1)
  %m107 = load i64, ptr @cell_i64
  %rok107 = icmp eq i1 %r107, false
  %mok107 = icmp eq i64 %m107, -9223372036854775807
  %ok107 = and i1 %rok107, %mok107
  call void @check(i1 %ok107, ptr @add_new_sgt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r108 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m108 = load i64, ptr @cell_i64
  %rok108 = icmp eq i1 %r108, true
  %mok108 = icmp eq i64 %m108, 9223372036854775807
  %ok108 = and i1 %rok108, %mok108
  call void @check(i1 %ok108, ptr @add_new_sgt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r109 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m109 = load i64, ptr @cell_i64
  %rok109 = icmp eq i1 %r109, true
  %mok109 = icmp eq i64 %m109, 0
  %ok109 = and i1 %rok109, %mok109
  call void @check(i1 %ok109, ptr @add_new_sgt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r110 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m110 = load i64, ptr @cell_i64
  %rok110 = icmp eq i1 %r110, false
  %mok110 = icmp eq i64 %m110, -8138269444283625713
  %ok110 = and i1 %rok110, %mok110
  call void @check(i1 %ok110, ptr @add_new_sgt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r111 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 0)
  %m111 = load i64, ptr @cell_i64
  %rok111 = icmp eq i1 %r111, true
  %mok111 = icmp eq i64 %m111, 9223372036854775807
  %ok111 = and i1 %rok111, %mok111
  call void @check(i1 %ok111, ptr @add_new_sgt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r112 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1)
  %m112 = load i64, ptr @cell_i64
  %rok112 = icmp eq i1 %r112, false
  %mok112 = icmp eq i64 %m112, -9223372036854775808
  %ok112 = and i1 %rok112, %mok112
  call void @check(i1 %ok112, ptr @add_new_sgt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r113 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m113 = load i64, ptr @cell_i64
  %rok113 = icmp eq i1 %r113, true
  %mok113 = icmp eq i64 %m113, 9223372036854775806
  %ok113 = and i1 %rok113, %mok113
  call void @check(i1 %ok113, ptr @add_new_sgt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r114 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m114 = load i64, ptr @cell_i64
  %rok114 = icmp eq i1 %r114, false
  %mok114 = icmp eq i64 %m114, -1
  %ok114 = and i1 %rok114, %mok114
  call void @check(i1 %ok114, ptr @add_new_sgt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r115 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m115 = load i64, ptr @cell_i64
  %rok115 = icmp eq i1 %r115, false
  %mok115 = icmp eq i64 %m115, -8138269444283625714
  %ok115 = and i1 %rok115, %mok115
  call void @check(i1 %ok115, ptr @add_new_sgt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r116 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 0)
  %m116 = load i64, ptr @cell_i64
  %rok116 = icmp eq i1 %r116, true
  %mok116 = icmp eq i64 %m116, 6510615555426900570
  %ok116 = and i1 %rok116, %mok116
  call void @check(i1 %ok116, ptr @add_new_sgt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r117 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1)
  %m117 = load i64, ptr @cell_i64
  %rok117 = icmp eq i1 %r117, true
  %mok117 = icmp eq i64 %m117, 6510615555426900571
  %ok117 = and i1 %rok117, %mok117
  call void @check(i1 %ok117, ptr @add_new_sgt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r118 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m118 = load i64, ptr @cell_i64
  %rok118 = icmp eq i1 %r118, true
  %mok118 = icmp eq i64 %m118, 6510615555426900569
  %ok118 = and i1 %rok118, %mok118
  call void @check(i1 %ok118, ptr @add_new_sgt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r119 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m119 = load i64, ptr @cell_i64
  %rok119 = icmp eq i1 %r119, false
  %mok119 = icmp eq i64 %m119, -2712756481427875238
  %ok119 = and i1 %rok119, %mok119
  call void @check(i1 %ok119, ptr @add_new_sgt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r120 = call i1 @add_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m120 = load i64, ptr @cell_i64
  %rok120 = icmp eq i1 %r120, true
  %mok120 = icmp eq i64 %m120, 7595718147998050665
  %ok120 = and i1 %rok120, %mok120
  call void @check(i1 %ok120, ptr @add_new_sgt_i64_name)
  store i8 0, ptr @cell_i8
  %r121 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 0)
  %m121 = load i8, ptr @cell_i8
  %rok121 = icmp eq i1 %r121, true
  %mok121 = icmp eq i8 %m121, 0
  %ok121 = and i1 %rok121, %mok121
  call void @check(i1 %ok121, ptr @add_new_sge_i8_name)
  store i8 0, ptr @cell_i8
  %r122 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 1)
  %m122 = load i8, ptr @cell_i8
  %rok122 = icmp eq i1 %r122, true
  %mok122 = icmp eq i8 %m122, 1
  %ok122 = and i1 %rok122, %mok122
  call void @check(i1 %ok122, ptr @add_new_sge_i8_name)
  store i8 0, ptr @cell_i8
  %r123 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -1)
  %m123 = load i8, ptr @cell_i8
  %rok123 = icmp eq i1 %r123, false
  %mok123 = icmp eq i8 %m123, -1
  %ok123 = and i1 %rok123, %mok123
  call void @check(i1 %ok123, ptr @add_new_sge_i8_name)
  store i8 0, ptr @cell_i8
  %r124 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -128)
  %m124 = load i8, ptr @cell_i8
  %rok124 = icmp eq i1 %r124, false
  %mok124 = icmp eq i8 %m124, -128
  %ok124 = and i1 %rok124, %mok124
  call void @check(i1 %ok124, ptr @add_new_sge_i8_name)
  store i8 0, ptr @cell_i8
  %r125 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 15)
  %m125 = load i8, ptr @cell_i8
  %rok125 = icmp eq i1 %r125, true
  %mok125 = icmp eq i8 %m125, 15
  %ok125 = and i1 %rok125, %mok125
  call void @check(i1 %ok125, ptr @add_new_sge_i8_name)
  store i8 1, ptr @cell_i8
  %r126 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 0)
  %m126 = load i8, ptr @cell_i8
  %rok126 = icmp eq i1 %r126, true
  %mok126 = icmp eq i8 %m126, 1
  %ok126 = and i1 %rok126, %mok126
  call void @check(i1 %ok126, ptr @add_new_sge_i8_name)
  store i8 1, ptr @cell_i8
  %r127 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 1)
  %m127 = load i8, ptr @cell_i8
  %rok127 = icmp eq i1 %r127, true
  %mok127 = icmp eq i8 %m127, 2
  %ok127 = and i1 %rok127, %mok127
  call void @check(i1 %ok127, ptr @add_new_sge_i8_name)
  store i8 1, ptr @cell_i8
  %r128 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -1)
  %m128 = load i8, ptr @cell_i8
  %rok128 = icmp eq i1 %r128, true
  %mok128 = icmp eq i8 %m128, 0
  %ok128 = and i1 %rok128, %mok128
  call void @check(i1 %ok128, ptr @add_new_sge_i8_name)
  store i8 1, ptr @cell_i8
  %r129 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -128)
  %m129 = load i8, ptr @cell_i8
  %rok129 = icmp eq i1 %r129, false
  %mok129 = icmp eq i8 %m129, -127
  %ok129 = and i1 %rok129, %mok129
  call void @check(i1 %ok129, ptr @add_new_sge_i8_name)
  store i8 1, ptr @cell_i8
  %r130 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 15)
  %m130 = load i8, ptr @cell_i8
  %rok130 = icmp eq i1 %r130, true
  %mok130 = icmp eq i8 %m130, 16
  %ok130 = and i1 %rok130, %mok130
  call void @check(i1 %ok130, ptr @add_new_sge_i8_name)
  store i8 -1, ptr @cell_i8
  %r131 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 0)
  %m131 = load i8, ptr @cell_i8
  %rok131 = icmp eq i1 %r131, false
  %mok131 = icmp eq i8 %m131, -1
  %ok131 = and i1 %rok131, %mok131
  call void @check(i1 %ok131, ptr @add_new_sge_i8_name)
  store i8 -1, ptr @cell_i8
  %r132 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 1)
  %m132 = load i8, ptr @cell_i8
  %rok132 = icmp eq i1 %r132, true
  %mok132 = icmp eq i8 %m132, 0
  %ok132 = and i1 %rok132, %mok132
  call void @check(i1 %ok132, ptr @add_new_sge_i8_name)
  store i8 -1, ptr @cell_i8
  %r133 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -1)
  %m133 = load i8, ptr @cell_i8
  %rok133 = icmp eq i1 %r133, false
  %mok133 = icmp eq i8 %m133, -2
  %ok133 = and i1 %rok133, %mok133
  call void @check(i1 %ok133, ptr @add_new_sge_i8_name)
  store i8 -1, ptr @cell_i8
  %r134 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -128)
  %m134 = load i8, ptr @cell_i8
  %rok134 = icmp eq i1 %r134, true
  %mok134 = icmp eq i8 %m134, 127
  %ok134 = and i1 %rok134, %mok134
  call void @check(i1 %ok134, ptr @add_new_sge_i8_name)
  store i8 -1, ptr @cell_i8
  %r135 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 15)
  %m135 = load i8, ptr @cell_i8
  %rok135 = icmp eq i1 %r135, true
  %mok135 = icmp eq i8 %m135, 14
  %ok135 = and i1 %rok135, %mok135
  call void @check(i1 %ok135, ptr @add_new_sge_i8_name)
  store i8 -128, ptr @cell_i8
  %r136 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 0)
  %m136 = load i8, ptr @cell_i8
  %rok136 = icmp eq i1 %r136, false
  %mok136 = icmp eq i8 %m136, -128
  %ok136 = and i1 %rok136, %mok136
  call void @check(i1 %ok136, ptr @add_new_sge_i8_name)
  store i8 -128, ptr @cell_i8
  %r137 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 1)
  %m137 = load i8, ptr @cell_i8
  %rok137 = icmp eq i1 %r137, false
  %mok137 = icmp eq i8 %m137, -127
  %ok137 = and i1 %rok137, %mok137
  call void @check(i1 %ok137, ptr @add_new_sge_i8_name)
  store i8 -128, ptr @cell_i8
  %r138 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -1)
  %m138 = load i8, ptr @cell_i8
  %rok138 = icmp eq i1 %r138, true
  %mok138 = icmp eq i8 %m138, 127
  %ok138 = and i1 %rok138, %mok138
  call void @check(i1 %ok138, ptr @add_new_sge_i8_name)
  store i8 -128, ptr @cell_i8
  %r139 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -128)
  %m139 = load i8, ptr @cell_i8
  %rok139 = icmp eq i1 %r139, true
  %mok139 = icmp eq i8 %m139, 0
  %ok139 = and i1 %rok139, %mok139
  call void @check(i1 %ok139, ptr @add_new_sge_i8_name)
  store i8 -128, ptr @cell_i8
  %r140 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 15)
  %m140 = load i8, ptr @cell_i8
  %rok140 = icmp eq i1 %r140, false
  %mok140 = icmp eq i8 %m140, -113
  %ok140 = and i1 %rok140, %mok140
  call void @check(i1 %ok140, ptr @add_new_sge_i8_name)
  store i8 127, ptr @cell_i8
  %r141 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 0)
  %m141 = load i8, ptr @cell_i8
  %rok141 = icmp eq i1 %r141, true
  %mok141 = icmp eq i8 %m141, 127
  %ok141 = and i1 %rok141, %mok141
  call void @check(i1 %ok141, ptr @add_new_sge_i8_name)
  store i8 127, ptr @cell_i8
  %r142 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 1)
  %m142 = load i8, ptr @cell_i8
  %rok142 = icmp eq i1 %r142, false
  %mok142 = icmp eq i8 %m142, -128
  %ok142 = and i1 %rok142, %mok142
  call void @check(i1 %ok142, ptr @add_new_sge_i8_name)
  store i8 127, ptr @cell_i8
  %r143 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -1)
  %m143 = load i8, ptr @cell_i8
  %rok143 = icmp eq i1 %r143, true
  %mok143 = icmp eq i8 %m143, 126
  %ok143 = and i1 %rok143, %mok143
  call void @check(i1 %ok143, ptr @add_new_sge_i8_name)
  store i8 127, ptr @cell_i8
  %r144 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -128)
  %m144 = load i8, ptr @cell_i8
  %rok144 = icmp eq i1 %r144, false
  %mok144 = icmp eq i8 %m144, -1
  %ok144 = and i1 %rok144, %mok144
  call void @check(i1 %ok144, ptr @add_new_sge_i8_name)
  store i8 127, ptr @cell_i8
  %r145 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 15)
  %m145 = load i8, ptr @cell_i8
  %rok145 = icmp eq i1 %r145, false
  %mok145 = icmp eq i8 %m145, -114
  %ok145 = and i1 %rok145, %mok145
  call void @check(i1 %ok145, ptr @add_new_sge_i8_name)
  store i8 90, ptr @cell_i8
  %r146 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 0)
  %m146 = load i8, ptr @cell_i8
  %rok146 = icmp eq i1 %r146, true
  %mok146 = icmp eq i8 %m146, 90
  %ok146 = and i1 %rok146, %mok146
  call void @check(i1 %ok146, ptr @add_new_sge_i8_name)
  store i8 90, ptr @cell_i8
  %r147 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 1)
  %m147 = load i8, ptr @cell_i8
  %rok147 = icmp eq i1 %r147, true
  %mok147 = icmp eq i8 %m147, 91
  %ok147 = and i1 %rok147, %mok147
  call void @check(i1 %ok147, ptr @add_new_sge_i8_name)
  store i8 90, ptr @cell_i8
  %r148 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -1)
  %m148 = load i8, ptr @cell_i8
  %rok148 = icmp eq i1 %r148, true
  %mok148 = icmp eq i8 %m148, 89
  %ok148 = and i1 %rok148, %mok148
  call void @check(i1 %ok148, ptr @add_new_sge_i8_name)
  store i8 90, ptr @cell_i8
  %r149 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 -128)
  %m149 = load i8, ptr @cell_i8
  %rok149 = icmp eq i1 %r149, false
  %mok149 = icmp eq i8 %m149, -38
  %ok149 = and i1 %rok149, %mok149
  call void @check(i1 %ok149, ptr @add_new_sge_i8_name)
  store i8 90, ptr @cell_i8
  %r150 = call i1 @add_new_sge_i8(ptr @cell_i8, i8 15)
  %m150 = load i8, ptr @cell_i8
  %rok150 = icmp eq i1 %r150, true
  %mok150 = icmp eq i8 %m150, 105
  %ok150 = and i1 %rok150, %mok150
  call void @check(i1 %ok150, ptr @add_new_sge_i8_name)
  store i16 0, ptr @cell_i16
  %r151 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 0)
  %m151 = load i16, ptr @cell_i16
  %rok151 = icmp eq i1 %r151, false
  %mok151 = icmp eq i16 %m151, 0
  %ok151 = and i1 %rok151, %mok151
  call void @check(i1 %ok151, ptr @add_new_sle_i16_name)
  store i16 0, ptr @cell_i16
  %r152 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 1)
  %m152 = load i16, ptr @cell_i16
  %rok152 = icmp eq i1 %r152, false
  %mok152 = icmp eq i16 %m152, 1
  %ok152 = and i1 %rok152, %mok152
  call void @check(i1 %ok152, ptr @add_new_sle_i16_name)
  store i16 0, ptr @cell_i16
  %r153 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -1)
  %m153 = load i16, ptr @cell_i16
  %rok153 = icmp eq i1 %r153, true
  %mok153 = icmp eq i16 %m153, -1
  %ok153 = and i1 %rok153, %mok153
  call void @check(i1 %ok153, ptr @add_new_sle_i16_name)
  store i16 0, ptr @cell_i16
  %r154 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m154 = load i16, ptr @cell_i16
  %rok154 = icmp eq i1 %r154, true
  %mok154 = icmp eq i16 %m154, -32768
  %ok154 = and i1 %rok154, %mok154
  call void @check(i1 %ok154, ptr @add_new_sle_i16_name)
  store i16 0, ptr @cell_i16
  %r155 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 3855)
  %m155 = load i16, ptr @cell_i16
  %rok155 = icmp eq i1 %r155, false
  %mok155 = icmp eq i16 %m155, 3855
  %ok155 = and i1 %rok155, %mok155
  call void @check(i1 %ok155, ptr @add_new_sle_i16_name)
  store i16 1, ptr @cell_i16
  %r156 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 0)
  %m156 = load i16, ptr @cell_i16
  %rok156 = icmp eq i1 %r156, false
  %mok156 = icmp eq i16 %m156, 1
  %ok156 = and i1 %rok156, %mok156
  call void @check(i1 %ok156, ptr @add_new_sle_i16_name)
  store i16 1, ptr @cell_i16
  %r157 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 1)
  %m157 = load i16, ptr @cell_i16
  %rok157 = icmp eq i1 %r157, false
  %mok157 = icmp eq i16 %m157, 2
  %ok157 = and i1 %rok157, %mok157
  call void @check(i1 %ok157, ptr @add_new_sle_i16_name)
  store i16 1, ptr @cell_i16
  %r158 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -1)
  %m158 = load i16, ptr @cell_i16
  %rok158 = icmp eq i1 %r158, false
  %mok158 = icmp eq i16 %m158, 0
  %ok158 = and i1 %rok158, %mok158
  call void @check(i1 %ok158, ptr @add_new_sle_i16_name)
  store i16 1, ptr @cell_i16
  %r159 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m159 = load i16, ptr @cell_i16
  %rok159 = icmp eq i1 %r159, true
  %mok159 = icmp eq i16 %m159, -32767
  %ok159 = and i1 %rok159, %mok159
  call void @check(i1 %ok159, ptr @add_new_sle_i16_name)
  store i16 1, ptr @cell_i16
  %r160 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 3855)
  %m160 = load i16, ptr @cell_i16
  %rok160 = icmp eq i1 %r160, false
  %mok160 = icmp eq i16 %m160, 3856
  %ok160 = and i1 %rok160, %mok160
  call void @check(i1 %ok160, ptr @add_new_sle_i16_name)
  store i16 -1, ptr @cell_i16
  %r161 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 0)
  %m161 = load i16, ptr @cell_i16
  %rok161 = icmp eq i1 %r161, true
  %mok161 = icmp eq i16 %m161, -1
  %ok161 = and i1 %rok161, %mok161
  call void @check(i1 %ok161, ptr @add_new_sle_i16_name)
  store i16 -1, ptr @cell_i16
  %r162 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 1)
  %m162 = load i16, ptr @cell_i16
  %rok162 = icmp eq i1 %r162, false
  %mok162 = icmp eq i16 %m162, 0
  %ok162 = and i1 %rok162, %mok162
  call void @check(i1 %ok162, ptr @add_new_sle_i16_name)
  store i16 -1, ptr @cell_i16
  %r163 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -1)
  %m163 = load i16, ptr @cell_i16
  %rok163 = icmp eq i1 %r163, true
  %mok163 = icmp eq i16 %m163, -2
  %ok163 = and i1 %rok163, %mok163
  call void @check(i1 %ok163, ptr @add_new_sle_i16_name)
  store i16 -1, ptr @cell_i16
  %r164 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m164 = load i16, ptr @cell_i16
  %rok164 = icmp eq i1 %r164, false
  %mok164 = icmp eq i16 %m164, 32767
  %ok164 = and i1 %rok164, %mok164
  call void @check(i1 %ok164, ptr @add_new_sle_i16_name)
  store i16 -1, ptr @cell_i16
  %r165 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 3855)
  %m165 = load i16, ptr @cell_i16
  %rok165 = icmp eq i1 %r165, false
  %mok165 = icmp eq i16 %m165, 3854
  %ok165 = and i1 %rok165, %mok165
  call void @check(i1 %ok165, ptr @add_new_sle_i16_name)
  store i16 -32768, ptr @cell_i16
  %r166 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 0)
  %m166 = load i16, ptr @cell_i16
  %rok166 = icmp eq i1 %r166, true
  %mok166 = icmp eq i16 %m166, -32768
  %ok166 = and i1 %rok166, %mok166
  call void @check(i1 %ok166, ptr @add_new_sle_i16_name)
  store i16 -32768, ptr @cell_i16
  %r167 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 1)
  %m167 = load i16, ptr @cell_i16
  %rok167 = icmp eq i1 %r167, true
  %mok167 = icmp eq i16 %m167, -32767
  %ok167 = and i1 %rok167, %mok167
  call void @check(i1 %ok167, ptr @add_new_sle_i16_name)
  store i16 -32768, ptr @cell_i16
  %r168 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -1)
  %m168 = load i16, ptr @cell_i16
  %rok168 = icmp eq i1 %r168, false
  %mok168 = icmp eq i16 %m168, 32767
  %ok168 = and i1 %rok168, %mok168
  call void @check(i1 %ok168, ptr @add_new_sle_i16_name)
  store i16 -32768, ptr @cell_i16
  %r169 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m169 = load i16, ptr @cell_i16
  %rok169 = icmp eq i1 %r169, false
  %mok169 = icmp eq i16 %m169, 0
  %ok169 = and i1 %rok169, %mok169
  call void @check(i1 %ok169, ptr @add_new_sle_i16_name)
  store i16 -32768, ptr @cell_i16
  %r170 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 3855)
  %m170 = load i16, ptr @cell_i16
  %rok170 = icmp eq i1 %r170, true
  %mok170 = icmp eq i16 %m170, -28913
  %ok170 = and i1 %rok170, %mok170
  call void @check(i1 %ok170, ptr @add_new_sle_i16_name)
  store i16 32767, ptr @cell_i16
  %r171 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 0)
  %m171 = load i16, ptr @cell_i16
  %rok171 = icmp eq i1 %r171, false
  %mok171 = icmp eq i16 %m171, 32767
  %ok171 = and i1 %rok171, %mok171
  call void @check(i1 %ok171, ptr @add_new_sle_i16_name)
  store i16 32767, ptr @cell_i16
  %r172 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 1)
  %m172 = load i16, ptr @cell_i16
  %rok172 = icmp eq i1 %r172, true
  %mok172 = icmp eq i16 %m172, -32768
  %ok172 = and i1 %rok172, %mok172
  call void @check(i1 %ok172, ptr @add_new_sle_i16_name)
  store i16 32767, ptr @cell_i16
  %r173 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -1)
  %m173 = load i16, ptr @cell_i16
  %rok173 = icmp eq i1 %r173, false
  %mok173 = icmp eq i16 %m173, 32766
  %ok173 = and i1 %rok173, %mok173
  call void @check(i1 %ok173, ptr @add_new_sle_i16_name)
  store i16 32767, ptr @cell_i16
  %r174 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m174 = load i16, ptr @cell_i16
  %rok174 = icmp eq i1 %r174, true
  %mok174 = icmp eq i16 %m174, -1
  %ok174 = and i1 %rok174, %mok174
  call void @check(i1 %ok174, ptr @add_new_sle_i16_name)
  store i16 32767, ptr @cell_i16
  %r175 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 3855)
  %m175 = load i16, ptr @cell_i16
  %rok175 = icmp eq i1 %r175, true
  %mok175 = icmp eq i16 %m175, -28914
  %ok175 = and i1 %rok175, %mok175
  call void @check(i1 %ok175, ptr @add_new_sle_i16_name)
  store i16 23130, ptr @cell_i16
  %r176 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 0)
  %m176 = load i16, ptr @cell_i16
  %rok176 = icmp eq i1 %r176, false
  %mok176 = icmp eq i16 %m176, 23130
  %ok176 = and i1 %rok176, %mok176
  call void @check(i1 %ok176, ptr @add_new_sle_i16_name)
  store i16 23130, ptr @cell_i16
  %r177 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 1)
  %m177 = load i16, ptr @cell_i16
  %rok177 = icmp eq i1 %r177, false
  %mok177 = icmp eq i16 %m177, 23131
  %ok177 = and i1 %rok177, %mok177
  call void @check(i1 %ok177, ptr @add_new_sle_i16_name)
  store i16 23130, ptr @cell_i16
  %r178 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -1)
  %m178 = load i16, ptr @cell_i16
  %rok178 = icmp eq i1 %r178, false
  %mok178 = icmp eq i16 %m178, 23129
  %ok178 = and i1 %rok178, %mok178
  call void @check(i1 %ok178, ptr @add_new_sle_i16_name)
  store i16 23130, ptr @cell_i16
  %r179 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m179 = load i16, ptr @cell_i16
  %rok179 = icmp eq i1 %r179, true
  %mok179 = icmp eq i16 %m179, -9638
  %ok179 = and i1 %rok179, %mok179
  call void @check(i1 %ok179, ptr @add_new_sle_i16_name)
  store i16 23130, ptr @cell_i16
  %r180 = call i1 @add_new_sle_i16(ptr @cell_i16, i16 3855)
  %m180 = load i16, ptr @cell_i16
  %rok180 = icmp eq i1 %r180, false
  %mok180 = icmp eq i16 %m180, 26985
  %ok180 = and i1 %rok180, %mok180
  call void @check(i1 %ok180, ptr @add_new_sle_i16_name)
  store i16 0, ptr @cell_i16
  %r181 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 0)
  %m181 = load i16, ptr @cell_i16
  %rok181 = icmp eq i1 %r181, true
  %mok181 = icmp eq i16 %m181, 0
  %ok181 = and i1 %rok181, %mok181
  call void @check(i1 %ok181, ptr @sub_new_eq_i16_name)
  store i16 0, ptr @cell_i16
  %r182 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 1)
  %m182 = load i16, ptr @cell_i16
  %rok182 = icmp eq i1 %r182, false
  %mok182 = icmp eq i16 %m182, -1
  %ok182 = and i1 %rok182, %mok182
  call void @check(i1 %ok182, ptr @sub_new_eq_i16_name)
  store i16 0, ptr @cell_i16
  %r183 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -1)
  %m183 = load i16, ptr @cell_i16
  %rok183 = icmp eq i1 %r183, false
  %mok183 = icmp eq i16 %m183, 1
  %ok183 = and i1 %rok183, %mok183
  call void @check(i1 %ok183, ptr @sub_new_eq_i16_name)
  store i16 0, ptr @cell_i16
  %r184 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -32768)
  %m184 = load i16, ptr @cell_i16
  %rok184 = icmp eq i1 %r184, false
  %mok184 = icmp eq i16 %m184, -32768
  %ok184 = and i1 %rok184, %mok184
  call void @check(i1 %ok184, ptr @sub_new_eq_i16_name)
  store i16 0, ptr @cell_i16
  %r185 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 3855)
  %m185 = load i16, ptr @cell_i16
  %rok185 = icmp eq i1 %r185, false
  %mok185 = icmp eq i16 %m185, -3855
  %ok185 = and i1 %rok185, %mok185
  call void @check(i1 %ok185, ptr @sub_new_eq_i16_name)
  store i16 1, ptr @cell_i16
  %r186 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 0)
  %m186 = load i16, ptr @cell_i16
  %rok186 = icmp eq i1 %r186, false
  %mok186 = icmp eq i16 %m186, 1
  %ok186 = and i1 %rok186, %mok186
  call void @check(i1 %ok186, ptr @sub_new_eq_i16_name)
  store i16 1, ptr @cell_i16
  %r187 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 1)
  %m187 = load i16, ptr @cell_i16
  %rok187 = icmp eq i1 %r187, true
  %mok187 = icmp eq i16 %m187, 0
  %ok187 = and i1 %rok187, %mok187
  call void @check(i1 %ok187, ptr @sub_new_eq_i16_name)
  store i16 1, ptr @cell_i16
  %r188 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -1)
  %m188 = load i16, ptr @cell_i16
  %rok188 = icmp eq i1 %r188, false
  %mok188 = icmp eq i16 %m188, 2
  %ok188 = and i1 %rok188, %mok188
  call void @check(i1 %ok188, ptr @sub_new_eq_i16_name)
  store i16 1, ptr @cell_i16
  %r189 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -32768)
  %m189 = load i16, ptr @cell_i16
  %rok189 = icmp eq i1 %r189, false
  %mok189 = icmp eq i16 %m189, -32767
  %ok189 = and i1 %rok189, %mok189
  call void @check(i1 %ok189, ptr @sub_new_eq_i16_name)
  store i16 1, ptr @cell_i16
  %r190 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 3855)
  %m190 = load i16, ptr @cell_i16
  %rok190 = icmp eq i1 %r190, false
  %mok190 = icmp eq i16 %m190, -3854
  %ok190 = and i1 %rok190, %mok190
  call void @check(i1 %ok190, ptr @sub_new_eq_i16_name)
  store i16 -1, ptr @cell_i16
  %r191 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 0)
  %m191 = load i16, ptr @cell_i16
  %rok191 = icmp eq i1 %r191, false
  %mok191 = icmp eq i16 %m191, -1
  %ok191 = and i1 %rok191, %mok191
  call void @check(i1 %ok191, ptr @sub_new_eq_i16_name)
  store i16 -1, ptr @cell_i16
  %r192 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 1)
  %m192 = load i16, ptr @cell_i16
  %rok192 = icmp eq i1 %r192, false
  %mok192 = icmp eq i16 %m192, -2
  %ok192 = and i1 %rok192, %mok192
  call void @check(i1 %ok192, ptr @sub_new_eq_i16_name)
  store i16 -1, ptr @cell_i16
  %r193 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -1)
  %m193 = load i16, ptr @cell_i16
  %rok193 = icmp eq i1 %r193, true
  %mok193 = icmp eq i16 %m193, 0
  %ok193 = and i1 %rok193, %mok193
  call void @check(i1 %ok193, ptr @sub_new_eq_i16_name)
  store i16 -1, ptr @cell_i16
  %r194 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -32768)
  %m194 = load i16, ptr @cell_i16
  %rok194 = icmp eq i1 %r194, false
  %mok194 = icmp eq i16 %m194, 32767
  %ok194 = and i1 %rok194, %mok194
  call void @check(i1 %ok194, ptr @sub_new_eq_i16_name)
  store i16 -1, ptr @cell_i16
  %r195 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 3855)
  %m195 = load i16, ptr @cell_i16
  %rok195 = icmp eq i1 %r195, false
  %mok195 = icmp eq i16 %m195, -3856
  %ok195 = and i1 %rok195, %mok195
  call void @check(i1 %ok195, ptr @sub_new_eq_i16_name)
  store i16 -32768, ptr @cell_i16
  %r196 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 0)
  %m196 = load i16, ptr @cell_i16
  %rok196 = icmp eq i1 %r196, false
  %mok196 = icmp eq i16 %m196, -32768
  %ok196 = and i1 %rok196, %mok196
  call void @check(i1 %ok196, ptr @sub_new_eq_i16_name)
  store i16 -32768, ptr @cell_i16
  %r197 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 1)
  %m197 = load i16, ptr @cell_i16
  %rok197 = icmp eq i1 %r197, false
  %mok197 = icmp eq i16 %m197, 32767
  %ok197 = and i1 %rok197, %mok197
  call void @check(i1 %ok197, ptr @sub_new_eq_i16_name)
  store i16 -32768, ptr @cell_i16
  %r198 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -1)
  %m198 = load i16, ptr @cell_i16
  %rok198 = icmp eq i1 %r198, false
  %mok198 = icmp eq i16 %m198, -32767
  %ok198 = and i1 %rok198, %mok198
  call void @check(i1 %ok198, ptr @sub_new_eq_i16_name)
  store i16 -32768, ptr @cell_i16
  %r199 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -32768)
  %m199 = load i16, ptr @cell_i16
  %rok199 = icmp eq i1 %r199, true
  %mok199 = icmp eq i16 %m199, 0
  %ok199 = and i1 %rok199, %mok199
  call void @check(i1 %ok199, ptr @sub_new_eq_i16_name)
  store i16 -32768, ptr @cell_i16
  %r200 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 3855)
  %m200 = load i16, ptr @cell_i16
  %rok200 = icmp eq i1 %r200, false
  %mok200 = icmp eq i16 %m200, 28913
  %ok200 = and i1 %rok200, %mok200
  call void @check(i1 %ok200, ptr @sub_new_eq_i16_name)
  store i16 32767, ptr @cell_i16
  %r201 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 0)
  %m201 = load i16, ptr @cell_i16
  %rok201 = icmp eq i1 %r201, false
  %mok201 = icmp eq i16 %m201, 32767
  %ok201 = and i1 %rok201, %mok201
  call void @check(i1 %ok201, ptr @sub_new_eq_i16_name)
  store i16 32767, ptr @cell_i16
  %r202 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 1)
  %m202 = load i16, ptr @cell_i16
  %rok202 = icmp eq i1 %r202, false
  %mok202 = icmp eq i16 %m202, 32766
  %ok202 = and i1 %rok202, %mok202
  call void @check(i1 %ok202, ptr @sub_new_eq_i16_name)
  store i16 32767, ptr @cell_i16
  %r203 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -1)
  %m203 = load i16, ptr @cell_i16
  %rok203 = icmp eq i1 %r203, false
  %mok203 = icmp eq i16 %m203, -32768
  %ok203 = and i1 %rok203, %mok203
  call void @check(i1 %ok203, ptr @sub_new_eq_i16_name)
  store i16 32767, ptr @cell_i16
  %r204 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -32768)
  %m204 = load i16, ptr @cell_i16
  %rok204 = icmp eq i1 %r204, false
  %mok204 = icmp eq i16 %m204, -1
  %ok204 = and i1 %rok204, %mok204
  call void @check(i1 %ok204, ptr @sub_new_eq_i16_name)
  store i16 32767, ptr @cell_i16
  %r205 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 3855)
  %m205 = load i16, ptr @cell_i16
  %rok205 = icmp eq i1 %r205, false
  %mok205 = icmp eq i16 %m205, 28912
  %ok205 = and i1 %rok205, %mok205
  call void @check(i1 %ok205, ptr @sub_new_eq_i16_name)
  store i16 23130, ptr @cell_i16
  %r206 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 0)
  %m206 = load i16, ptr @cell_i16
  %rok206 = icmp eq i1 %r206, false
  %mok206 = icmp eq i16 %m206, 23130
  %ok206 = and i1 %rok206, %mok206
  call void @check(i1 %ok206, ptr @sub_new_eq_i16_name)
  store i16 23130, ptr @cell_i16
  %r207 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 1)
  %m207 = load i16, ptr @cell_i16
  %rok207 = icmp eq i1 %r207, false
  %mok207 = icmp eq i16 %m207, 23129
  %ok207 = and i1 %rok207, %mok207
  call void @check(i1 %ok207, ptr @sub_new_eq_i16_name)
  store i16 23130, ptr @cell_i16
  %r208 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -1)
  %m208 = load i16, ptr @cell_i16
  %rok208 = icmp eq i1 %r208, false
  %mok208 = icmp eq i16 %m208, 23131
  %ok208 = and i1 %rok208, %mok208
  call void @check(i1 %ok208, ptr @sub_new_eq_i16_name)
  store i16 23130, ptr @cell_i16
  %r209 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 -32768)
  %m209 = load i16, ptr @cell_i16
  %rok209 = icmp eq i1 %r209, false
  %mok209 = icmp eq i16 %m209, -9638
  %ok209 = and i1 %rok209, %mok209
  call void @check(i1 %ok209, ptr @sub_new_eq_i16_name)
  store i16 23130, ptr @cell_i16
  %r210 = call i1 @sub_new_eq_i16(ptr @cell_i16, i16 3855)
  %m210 = load i16, ptr @cell_i16
  %rok210 = icmp eq i1 %r210, false
  %mok210 = icmp eq i16 %m210, 19275
  %ok210 = and i1 %rok210, %mok210
  call void @check(i1 %ok210, ptr @sub_new_eq_i16_name)
  store i32 0, ptr @cell_i32
  %r211 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 0)
  %m211 = load i32, ptr @cell_i32
  %rok211 = icmp eq i1 %r211, false
  %mok211 = icmp eq i32 %m211, 0
  %ok211 = and i1 %rok211, %mok211
  call void @check(i1 %ok211, ptr @sub_new_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r212 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 1)
  %m212 = load i32, ptr @cell_i32
  %rok212 = icmp eq i1 %r212, true
  %mok212 = icmp eq i32 %m212, -1
  %ok212 = and i1 %rok212, %mok212
  call void @check(i1 %ok212, ptr @sub_new_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r213 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -1)
  %m213 = load i32, ptr @cell_i32
  %rok213 = icmp eq i1 %r213, true
  %mok213 = icmp eq i32 %m213, 1
  %ok213 = and i1 %rok213, %mok213
  call void @check(i1 %ok213, ptr @sub_new_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r214 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m214 = load i32, ptr @cell_i32
  %rok214 = icmp eq i1 %r214, true
  %mok214 = icmp eq i32 %m214, -2147483648
  %ok214 = and i1 %rok214, %mok214
  call void @check(i1 %ok214, ptr @sub_new_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r215 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 252645135)
  %m215 = load i32, ptr @cell_i32
  %rok215 = icmp eq i1 %r215, true
  %mok215 = icmp eq i32 %m215, -252645135
  %ok215 = and i1 %rok215, %mok215
  call void @check(i1 %ok215, ptr @sub_new_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r216 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 0)
  %m216 = load i32, ptr @cell_i32
  %rok216 = icmp eq i1 %r216, true
  %mok216 = icmp eq i32 %m216, 1
  %ok216 = and i1 %rok216, %mok216
  call void @check(i1 %ok216, ptr @sub_new_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r217 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 1)
  %m217 = load i32, ptr @cell_i32
  %rok217 = icmp eq i1 %r217, false
  %mok217 = icmp eq i32 %m217, 0
  %ok217 = and i1 %rok217, %mok217
  call void @check(i1 %ok217, ptr @sub_new_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r218 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -1)
  %m218 = load i32, ptr @cell_i32
  %rok218 = icmp eq i1 %r218, true
  %mok218 = icmp eq i32 %m218, 2
  %ok218 = and i1 %rok218, %mok218
  call void @check(i1 %ok218, ptr @sub_new_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r219 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m219 = load i32, ptr @cell_i32
  %rok219 = icmp eq i1 %r219, true
  %mok219 = icmp eq i32 %m219, -2147483647
  %ok219 = and i1 %rok219, %mok219
  call void @check(i1 %ok219, ptr @sub_new_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r220 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 252645135)
  %m220 = load i32, ptr @cell_i32
  %rok220 = icmp eq i1 %r220, true
  %mok220 = icmp eq i32 %m220, -252645134
  %ok220 = and i1 %rok220, %mok220
  call void @check(i1 %ok220, ptr @sub_new_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r221 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 0)
  %m221 = load i32, ptr @cell_i32
  %rok221 = icmp eq i1 %r221, true
  %mok221 = icmp eq i32 %m221, -1
  %ok221 = and i1 %rok221, %mok221
  call void @check(i1 %ok221, ptr @sub_new_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r222 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 1)
  %m222 = load i32, ptr @cell_i32
  %rok222 = icmp eq i1 %r222, true
  %mok222 = icmp eq i32 %m222, -2
  %ok222 = and i1 %rok222, %mok222
  call void @check(i1 %ok222, ptr @sub_new_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r223 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -1)
  %m223 = load i32, ptr @cell_i32
  %rok223 = icmp eq i1 %r223, false
  %mok223 = icmp eq i32 %m223, 0
  %ok223 = and i1 %rok223, %mok223
  call void @check(i1 %ok223, ptr @sub_new_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r224 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m224 = load i32, ptr @cell_i32
  %rok224 = icmp eq i1 %r224, true
  %mok224 = icmp eq i32 %m224, 2147483647
  %ok224 = and i1 %rok224, %mok224
  call void @check(i1 %ok224, ptr @sub_new_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r225 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 252645135)
  %m225 = load i32, ptr @cell_i32
  %rok225 = icmp eq i1 %r225, true
  %mok225 = icmp eq i32 %m225, -252645136
  %ok225 = and i1 %rok225, %mok225
  call void @check(i1 %ok225, ptr @sub_new_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r226 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 0)
  %m226 = load i32, ptr @cell_i32
  %rok226 = icmp eq i1 %r226, true
  %mok226 = icmp eq i32 %m226, -2147483648
  %ok226 = and i1 %rok226, %mok226
  call void @check(i1 %ok226, ptr @sub_new_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r227 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 1)
  %m227 = load i32, ptr @cell_i32
  %rok227 = icmp eq i1 %r227, true
  %mok227 = icmp eq i32 %m227, 2147483647
  %ok227 = and i1 %rok227, %mok227
  call void @check(i1 %ok227, ptr @sub_new_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r228 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -1)
  %m228 = load i32, ptr @cell_i32
  %rok228 = icmp eq i1 %r228, true
  %mok228 = icmp eq i32 %m228, -2147483647
  %ok228 = and i1 %rok228, %mok228
  call void @check(i1 %ok228, ptr @sub_new_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r229 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m229 = load i32, ptr @cell_i32
  %rok229 = icmp eq i1 %r229, false
  %mok229 = icmp eq i32 %m229, 0
  %ok229 = and i1 %rok229, %mok229
  call void @check(i1 %ok229, ptr @sub_new_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r230 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 252645135)
  %m230 = load i32, ptr @cell_i32
  %rok230 = icmp eq i1 %r230, true
  %mok230 = icmp eq i32 %m230, 1894838513
  %ok230 = and i1 %rok230, %mok230
  call void @check(i1 %ok230, ptr @sub_new_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r231 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 0)
  %m231 = load i32, ptr @cell_i32
  %rok231 = icmp eq i1 %r231, true
  %mok231 = icmp eq i32 %m231, 2147483647
  %ok231 = and i1 %rok231, %mok231
  call void @check(i1 %ok231, ptr @sub_new_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r232 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 1)
  %m232 = load i32, ptr @cell_i32
  %rok232 = icmp eq i1 %r232, true
  %mok232 = icmp eq i32 %m232, 2147483646
  %ok232 = and i1 %rok232, %mok232
  call void @check(i1 %ok232, ptr @sub_new_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r233 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -1)
  %m233 = load i32, ptr @cell_i32
  %rok233 = icmp eq i1 %r233, true
  %mok233 = icmp eq i32 %m233, -2147483648
  %ok233 = and i1 %rok233, %mok233
  call void @check(i1 %ok233, ptr @sub_new_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r234 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m234 = load i32, ptr @cell_i32
  %rok234 = icmp eq i1 %r234, true
  %mok234 = icmp eq i32 %m234, -1
  %ok234 = and i1 %rok234, %mok234
  call void @check(i1 %ok234, ptr @sub_new_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r235 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 252645135)
  %m235 = load i32, ptr @cell_i32
  %rok235 = icmp eq i1 %r235, true
  %mok235 = icmp eq i32 %m235, 1894838512
  %ok235 = and i1 %rok235, %mok235
  call void @check(i1 %ok235, ptr @sub_new_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r236 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 0)
  %m236 = load i32, ptr @cell_i32
  %rok236 = icmp eq i1 %r236, true
  %mok236 = icmp eq i32 %m236, 1515870810
  %ok236 = and i1 %rok236, %mok236
  call void @check(i1 %ok236, ptr @sub_new_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r237 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 1)
  %m237 = load i32, ptr @cell_i32
  %rok237 = icmp eq i1 %r237, true
  %mok237 = icmp eq i32 %m237, 1515870809
  %ok237 = and i1 %rok237, %mok237
  call void @check(i1 %ok237, ptr @sub_new_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r238 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -1)
  %m238 = load i32, ptr @cell_i32
  %rok238 = icmp eq i1 %r238, true
  %mok238 = icmp eq i32 %m238, 1515870811
  %ok238 = and i1 %rok238, %mok238
  call void @check(i1 %ok238, ptr @sub_new_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r239 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m239 = load i32, ptr @cell_i32
  %rok239 = icmp eq i1 %r239, true
  %mok239 = icmp eq i32 %m239, -631612838
  %ok239 = and i1 %rok239, %mok239
  call void @check(i1 %ok239, ptr @sub_new_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r240 = call i1 @sub_new_ne_i32(ptr @cell_i32, i32 252645135)
  %m240 = load i32, ptr @cell_i32
  %rok240 = icmp eq i1 %r240, true
  %mok240 = icmp eq i32 %m240, 1263225675
  %ok240 = and i1 %rok240, %mok240
  call void @check(i1 %ok240, ptr @sub_new_ne_i32_name)
  store i64 0, ptr @cell_i64
  %r241 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 0)
  %m241 = load i64, ptr @cell_i64
  %rok241 = icmp eq i1 %r241, false
  %mok241 = icmp eq i64 %m241, 0
  %ok241 = and i1 %rok241, %mok241
  call void @check(i1 %ok241, ptr @sub_new_slt_i64_name)
  store i64 0, ptr @cell_i64
  %r242 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1)
  %m242 = load i64, ptr @cell_i64
  %rok242 = icmp eq i1 %r242, true
  %mok242 = icmp eq i64 %m242, -1
  %ok242 = and i1 %rok242, %mok242
  call void @check(i1 %ok242, ptr @sub_new_slt_i64_name)
  store i64 0, ptr @cell_i64
  %r243 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -1)
  %m243 = load i64, ptr @cell_i64
  %rok243 = icmp eq i1 %r243, false
  %mok243 = icmp eq i64 %m243, 1
  %ok243 = and i1 %rok243, %mok243
  call void @check(i1 %ok243, ptr @sub_new_slt_i64_name)
  store i64 0, ptr @cell_i64
  %r244 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m244 = load i64, ptr @cell_i64
  %rok244 = icmp eq i1 %r244, true
  %mok244 = icmp eq i64 %m244, -9223372036854775808
  %ok244 = and i1 %rok244, %mok244
  call void @check(i1 %ok244, ptr @sub_new_slt_i64_name)
  store i64 0, ptr @cell_i64
  %r245 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m245 = load i64, ptr @cell_i64
  %rok245 = icmp eq i1 %r245, true
  %mok245 = icmp eq i64 %m245, -1085102592571150095
  %ok245 = and i1 %rok245, %mok245
  call void @check(i1 %ok245, ptr @sub_new_slt_i64_name)
  store i64 1, ptr @cell_i64
  %r246 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 0)
  %m246 = load i64, ptr @cell_i64
  %rok246 = icmp eq i1 %r246, false
  %mok246 = icmp eq i64 %m246, 1
  %ok246 = and i1 %rok246, %mok246
  call void @check(i1 %ok246, ptr @sub_new_slt_i64_name)
  store i64 1, ptr @cell_i64
  %r247 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1)
  %m247 = load i64, ptr @cell_i64
  %rok247 = icmp eq i1 %r247, false
  %mok247 = icmp eq i64 %m247, 0
  %ok247 = and i1 %rok247, %mok247
  call void @check(i1 %ok247, ptr @sub_new_slt_i64_name)
  store i64 1, ptr @cell_i64
  %r248 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -1)
  %m248 = load i64, ptr @cell_i64
  %rok248 = icmp eq i1 %r248, false
  %mok248 = icmp eq i64 %m248, 2
  %ok248 = and i1 %rok248, %mok248
  call void @check(i1 %ok248, ptr @sub_new_slt_i64_name)
  store i64 1, ptr @cell_i64
  %r249 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m249 = load i64, ptr @cell_i64
  %rok249 = icmp eq i1 %r249, true
  %mok249 = icmp eq i64 %m249, -9223372036854775807
  %ok249 = and i1 %rok249, %mok249
  call void @check(i1 %ok249, ptr @sub_new_slt_i64_name)
  store i64 1, ptr @cell_i64
  %r250 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m250 = load i64, ptr @cell_i64
  %rok250 = icmp eq i1 %r250, true
  %mok250 = icmp eq i64 %m250, -1085102592571150094
  %ok250 = and i1 %rok250, %mok250
  call void @check(i1 %ok250, ptr @sub_new_slt_i64_name)
  store i64 -1, ptr @cell_i64
  %r251 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 0)
  %m251 = load i64, ptr @cell_i64
  %rok251 = icmp eq i1 %r251, true
  %mok251 = icmp eq i64 %m251, -1
  %ok251 = and i1 %rok251, %mok251
  call void @check(i1 %ok251, ptr @sub_new_slt_i64_name)
  store i64 -1, ptr @cell_i64
  %r252 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1)
  %m252 = load i64, ptr @cell_i64
  %rok252 = icmp eq i1 %r252, true
  %mok252 = icmp eq i64 %m252, -2
  %ok252 = and i1 %rok252, %mok252
  call void @check(i1 %ok252, ptr @sub_new_slt_i64_name)
  store i64 -1, ptr @cell_i64
  %r253 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -1)
  %m253 = load i64, ptr @cell_i64
  %rok253 = icmp eq i1 %r253, false
  %mok253 = icmp eq i64 %m253, 0
  %ok253 = and i1 %rok253, %mok253
  call void @check(i1 %ok253, ptr @sub_new_slt_i64_name)
  store i64 -1, ptr @cell_i64
  %r254 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m254 = load i64, ptr @cell_i64
  %rok254 = icmp eq i1 %r254, false
  %mok254 = icmp eq i64 %m254, 9223372036854775807
  %ok254 = and i1 %rok254, %mok254
  call void @check(i1 %ok254, ptr @sub_new_slt_i64_name)
  store i64 -1, ptr @cell_i64
  %r255 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m255 = load i64, ptr @cell_i64
  %rok255 = icmp eq i1 %r255, true
  %mok255 = icmp eq i64 %m255, -1085102592571150096
  %ok255 = and i1 %rok255, %mok255
  call void @check(i1 %ok255, ptr @sub_new_slt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r256 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 0)
  %m256 = load i64, ptr @cell_i64
  %rok256 = icmp eq i1 %r256, true
  %mok256 = icmp eq i64 %m256, -9223372036854775808
  %ok256 = and i1 %rok256, %mok256
  call void @check(i1 %ok256, ptr @sub_new_slt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r257 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1)
  %m257 = load i64, ptr @cell_i64
  %rok257 = icmp eq i1 %r257, false
  %mok257 = icmp eq i64 %m257, 9223372036854775807
  %ok257 = and i1 %rok257, %mok257
  call void @check(i1 %ok257, ptr @sub_new_slt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r258 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -1)
  %m258 = load i64, ptr @cell_i64
  %rok258 = icmp eq i1 %r258, true
  %mok258 = icmp eq i64 %m258, -9223372036854775807
  %ok258 = and i1 %rok258, %mok258
  call void @check(i1 %ok258, ptr @sub_new_slt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r259 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m259 = load i64, ptr @cell_i64
  %rok259 = icmp eq i1 %r259, false
  %mok259 = icmp eq i64 %m259, 0
  %ok259 = and i1 %rok259, %mok259
  call void @check(i1 %ok259, ptr @sub_new_slt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r260 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m260 = load i64, ptr @cell_i64
  %rok260 = icmp eq i1 %r260, false
  %mok260 = icmp eq i64 %m260, 8138269444283625713
  %ok260 = and i1 %rok260, %mok260
  call void @check(i1 %ok260, ptr @sub_new_slt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r261 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 0)
  %m261 = load i64, ptr @cell_i64
  %rok261 = icmp eq i1 %r261, false
  %mok261 = icmp eq i64 %m261, 9223372036854775807
  %ok261 = and i1 %rok261, %mok261
  call void @check(i1 %ok261, ptr @sub_new_slt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r262 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1)
  %m262 = load i64, ptr @cell_i64
  %rok262 = icmp eq i1 %r262, false
  %mok262 = icmp eq i64 %m262, 9223372036854775806
  %ok262 = and i1 %rok262, %mok262
  call void @check(i1 %ok262, ptr @sub_new_slt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r263 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -1)
  %m263 = load i64, ptr @cell_i64
  %rok263 = icmp eq i1 %r263, true
  %mok263 = icmp eq i64 %m263, -9223372036854775808
  %ok263 = and i1 %rok263, %mok263
  call void @check(i1 %ok263, ptr @sub_new_slt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r264 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m264 = load i64, ptr @cell_i64
  %rok264 = icmp eq i1 %r264, true
  %mok264 = icmp eq i64 %m264, -1
  %ok264 = and i1 %rok264, %mok264
  call void @check(i1 %ok264, ptr @sub_new_slt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r265 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m265 = load i64, ptr @cell_i64
  %rok265 = icmp eq i1 %r265, false
  %mok265 = icmp eq i64 %m265, 8138269444283625712
  %ok265 = and i1 %rok265, %mok265
  call void @check(i1 %ok265, ptr @sub_new_slt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r266 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 0)
  %m266 = load i64, ptr @cell_i64
  %rok266 = icmp eq i1 %r266, false
  %mok266 = icmp eq i64 %m266, 6510615555426900570
  %ok266 = and i1 %rok266, %mok266
  call void @check(i1 %ok266, ptr @sub_new_slt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r267 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1)
  %m267 = load i64, ptr @cell_i64
  %rok267 = icmp eq i1 %r267, false
  %mok267 = icmp eq i64 %m267, 6510615555426900569
  %ok267 = and i1 %rok267, %mok267
  call void @check(i1 %ok267, ptr @sub_new_slt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r268 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -1)
  %m268 = load i64, ptr @cell_i64
  %rok268 = icmp eq i1 %r268, false
  %mok268 = icmp eq i64 %m268, 6510615555426900571
  %ok268 = and i1 %rok268, %mok268
  call void @check(i1 %ok268, ptr @sub_new_slt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r269 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m269 = load i64, ptr @cell_i64
  %rok269 = icmp eq i1 %r269, true
  %mok269 = icmp eq i64 %m269, -2712756481427875238
  %ok269 = and i1 %rok269, %mok269
  call void @check(i1 %ok269, ptr @sub_new_slt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r270 = call i1 @sub_new_slt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m270 = load i64, ptr @cell_i64
  %rok270 = icmp eq i1 %r270, false
  %mok270 = icmp eq i64 %m270, 5425512962855750475
  %ok270 = and i1 %rok270, %mok270
  call void @check(i1 %ok270, ptr @sub_new_slt_i64_name)
  store i8 0, ptr @cell_i8
  %r271 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 0)
  %m271 = load i8, ptr @cell_i8
  %rok271 = icmp eq i1 %r271, true
  %mok271 = icmp eq i8 %m271, 0
  %ok271 = and i1 %rok271, %mok271
  call void @check(i1 %ok271, ptr @sub_new_sgt_i8_name)
  store i8 0, ptr @cell_i8
  %r272 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 1)
  %m272 = load i8, ptr @cell_i8
  %rok272 = icmp eq i1 %r272, false
  %mok272 = icmp eq i8 %m272, -1
  %ok272 = and i1 %rok272, %mok272
  call void @check(i1 %ok272, ptr @sub_new_sgt_i8_name)
  store i8 0, ptr @cell_i8
  %r273 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -1)
  %m273 = load i8, ptr @cell_i8
  %rok273 = icmp eq i1 %r273, true
  %mok273 = icmp eq i8 %m273, 1
  %ok273 = and i1 %rok273, %mok273
  call void @check(i1 %ok273, ptr @sub_new_sgt_i8_name)
  store i8 0, ptr @cell_i8
  %r274 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -128)
  %m274 = load i8, ptr @cell_i8
  %rok274 = icmp eq i1 %r274, false
  %mok274 = icmp eq i8 %m274, -128
  %ok274 = and i1 %rok274, %mok274
  call void @check(i1 %ok274, ptr @sub_new_sgt_i8_name)
  store i8 0, ptr @cell_i8
  %r275 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 15)
  %m275 = load i8, ptr @cell_i8
  %rok275 = icmp eq i1 %r275, false
  %mok275 = icmp eq i8 %m275, -15
  %ok275 = and i1 %rok275, %mok275
  call void @check(i1 %ok275, ptr @sub_new_sgt_i8_name)
  store i8 1, ptr @cell_i8
  %r276 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 0)
  %m276 = load i8, ptr @cell_i8
  %rok276 = icmp eq i1 %r276, true
  %mok276 = icmp eq i8 %m276, 1
  %ok276 = and i1 %rok276, %mok276
  call void @check(i1 %ok276, ptr @sub_new_sgt_i8_name)
  store i8 1, ptr @cell_i8
  %r277 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 1)
  %m277 = load i8, ptr @cell_i8
  %rok277 = icmp eq i1 %r277, true
  %mok277 = icmp eq i8 %m277, 0
  %ok277 = and i1 %rok277, %mok277
  call void @check(i1 %ok277, ptr @sub_new_sgt_i8_name)
  store i8 1, ptr @cell_i8
  %r278 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -1)
  %m278 = load i8, ptr @cell_i8
  %rok278 = icmp eq i1 %r278, true
  %mok278 = icmp eq i8 %m278, 2
  %ok278 = and i1 %rok278, %mok278
  call void @check(i1 %ok278, ptr @sub_new_sgt_i8_name)
  store i8 1, ptr @cell_i8
  %r279 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -128)
  %m279 = load i8, ptr @cell_i8
  %rok279 = icmp eq i1 %r279, false
  %mok279 = icmp eq i8 %m279, -127
  %ok279 = and i1 %rok279, %mok279
  call void @check(i1 %ok279, ptr @sub_new_sgt_i8_name)
  store i8 1, ptr @cell_i8
  %r280 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 15)
  %m280 = load i8, ptr @cell_i8
  %rok280 = icmp eq i1 %r280, false
  %mok280 = icmp eq i8 %m280, -14
  %ok280 = and i1 %rok280, %mok280
  call void @check(i1 %ok280, ptr @sub_new_sgt_i8_name)
  store i8 -1, ptr @cell_i8
  %r281 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 0)
  %m281 = load i8, ptr @cell_i8
  %rok281 = icmp eq i1 %r281, false
  %mok281 = icmp eq i8 %m281, -1
  %ok281 = and i1 %rok281, %mok281
  call void @check(i1 %ok281, ptr @sub_new_sgt_i8_name)
  store i8 -1, ptr @cell_i8
  %r282 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 1)
  %m282 = load i8, ptr @cell_i8
  %rok282 = icmp eq i1 %r282, false
  %mok282 = icmp eq i8 %m282, -2
  %ok282 = and i1 %rok282, %mok282
  call void @check(i1 %ok282, ptr @sub_new_sgt_i8_name)
  store i8 -1, ptr @cell_i8
  %r283 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -1)
  %m283 = load i8, ptr @cell_i8
  %rok283 = icmp eq i1 %r283, true
  %mok283 = icmp eq i8 %m283, 0
  %ok283 = and i1 %rok283, %mok283
  call void @check(i1 %ok283, ptr @sub_new_sgt_i8_name)
  store i8 -1, ptr @cell_i8
  %r284 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -128)
  %m284 = load i8, ptr @cell_i8
  %rok284 = icmp eq i1 %r284, true
  %mok284 = icmp eq i8 %m284, 127
  %ok284 = and i1 %rok284, %mok284
  call void @check(i1 %ok284, ptr @sub_new_sgt_i8_name)
  store i8 -1, ptr @cell_i8
  %r285 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 15)
  %m285 = load i8, ptr @cell_i8
  %rok285 = icmp eq i1 %r285, false
  %mok285 = icmp eq i8 %m285, -16
  %ok285 = and i1 %rok285, %mok285
  call void @check(i1 %ok285, ptr @sub_new_sgt_i8_name)
  store i8 -128, ptr @cell_i8
  %r286 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 0)
  %m286 = load i8, ptr @cell_i8
  %rok286 = icmp eq i1 %r286, false
  %mok286 = icmp eq i8 %m286, -128
  %ok286 = and i1 %rok286, %mok286
  call void @check(i1 %ok286, ptr @sub_new_sgt_i8_name)
  store i8 -128, ptr @cell_i8
  %r287 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 1)
  %m287 = load i8, ptr @cell_i8
  %rok287 = icmp eq i1 %r287, true
  %mok287 = icmp eq i8 %m287, 127
  %ok287 = and i1 %rok287, %mok287
  call void @check(i1 %ok287, ptr @sub_new_sgt_i8_name)
  store i8 -128, ptr @cell_i8
  %r288 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -1)
  %m288 = load i8, ptr @cell_i8
  %rok288 = icmp eq i1 %r288, false
  %mok288 = icmp eq i8 %m288, -127
  %ok288 = and i1 %rok288, %mok288
  call void @check(i1 %ok288, ptr @sub_new_sgt_i8_name)
  store i8 -128, ptr @cell_i8
  %r289 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -128)
  %m289 = load i8, ptr @cell_i8
  %rok289 = icmp eq i1 %r289, true
  %mok289 = icmp eq i8 %m289, 0
  %ok289 = and i1 %rok289, %mok289
  call void @check(i1 %ok289, ptr @sub_new_sgt_i8_name)
  store i8 -128, ptr @cell_i8
  %r290 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 15)
  %m290 = load i8, ptr @cell_i8
  %rok290 = icmp eq i1 %r290, true
  %mok290 = icmp eq i8 %m290, 113
  %ok290 = and i1 %rok290, %mok290
  call void @check(i1 %ok290, ptr @sub_new_sgt_i8_name)
  store i8 127, ptr @cell_i8
  %r291 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 0)
  %m291 = load i8, ptr @cell_i8
  %rok291 = icmp eq i1 %r291, true
  %mok291 = icmp eq i8 %m291, 127
  %ok291 = and i1 %rok291, %mok291
  call void @check(i1 %ok291, ptr @sub_new_sgt_i8_name)
  store i8 127, ptr @cell_i8
  %r292 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 1)
  %m292 = load i8, ptr @cell_i8
  %rok292 = icmp eq i1 %r292, true
  %mok292 = icmp eq i8 %m292, 126
  %ok292 = and i1 %rok292, %mok292
  call void @check(i1 %ok292, ptr @sub_new_sgt_i8_name)
  store i8 127, ptr @cell_i8
  %r293 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -1)
  %m293 = load i8, ptr @cell_i8
  %rok293 = icmp eq i1 %r293, false
  %mok293 = icmp eq i8 %m293, -128
  %ok293 = and i1 %rok293, %mok293
  call void @check(i1 %ok293, ptr @sub_new_sgt_i8_name)
  store i8 127, ptr @cell_i8
  %r294 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -128)
  %m294 = load i8, ptr @cell_i8
  %rok294 = icmp eq i1 %r294, false
  %mok294 = icmp eq i8 %m294, -1
  %ok294 = and i1 %rok294, %mok294
  call void @check(i1 %ok294, ptr @sub_new_sgt_i8_name)
  store i8 127, ptr @cell_i8
  %r295 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 15)
  %m295 = load i8, ptr @cell_i8
  %rok295 = icmp eq i1 %r295, true
  %mok295 = icmp eq i8 %m295, 112
  %ok295 = and i1 %rok295, %mok295
  call void @check(i1 %ok295, ptr @sub_new_sgt_i8_name)
  store i8 90, ptr @cell_i8
  %r296 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 0)
  %m296 = load i8, ptr @cell_i8
  %rok296 = icmp eq i1 %r296, true
  %mok296 = icmp eq i8 %m296, 90
  %ok296 = and i1 %rok296, %mok296
  call void @check(i1 %ok296, ptr @sub_new_sgt_i8_name)
  store i8 90, ptr @cell_i8
  %r297 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 1)
  %m297 = load i8, ptr @cell_i8
  %rok297 = icmp eq i1 %r297, true
  %mok297 = icmp eq i8 %m297, 89
  %ok297 = and i1 %rok297, %mok297
  call void @check(i1 %ok297, ptr @sub_new_sgt_i8_name)
  store i8 90, ptr @cell_i8
  %r298 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -1)
  %m298 = load i8, ptr @cell_i8
  %rok298 = icmp eq i1 %r298, true
  %mok298 = icmp eq i8 %m298, 91
  %ok298 = and i1 %rok298, %mok298
  call void @check(i1 %ok298, ptr @sub_new_sgt_i8_name)
  store i8 90, ptr @cell_i8
  %r299 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 -128)
  %m299 = load i8, ptr @cell_i8
  %rok299 = icmp eq i1 %r299, false
  %mok299 = icmp eq i8 %m299, -38
  %ok299 = and i1 %rok299, %mok299
  call void @check(i1 %ok299, ptr @sub_new_sgt_i8_name)
  store i8 90, ptr @cell_i8
  %r300 = call i1 @sub_new_sgt_i8(ptr @cell_i8, i8 15)
  %m300 = load i8, ptr @cell_i8
  %rok300 = icmp eq i1 %r300, true
  %mok300 = icmp eq i8 %m300, 75
  %ok300 = and i1 %rok300, %mok300
  call void @check(i1 %ok300, ptr @sub_new_sgt_i8_name)
  store i16 0, ptr @cell_i16
  %r301 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 0)
  %m301 = load i16, ptr @cell_i16
  %rok301 = icmp eq i1 %r301, true
  %mok301 = icmp eq i16 %m301, 0
  %ok301 = and i1 %rok301, %mok301
  call void @check(i1 %ok301, ptr @sub_new_sge_i16_name)
  store i16 0, ptr @cell_i16
  %r302 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 1)
  %m302 = load i16, ptr @cell_i16
  %rok302 = icmp eq i1 %r302, false
  %mok302 = icmp eq i16 %m302, -1
  %ok302 = and i1 %rok302, %mok302
  call void @check(i1 %ok302, ptr @sub_new_sge_i16_name)
  store i16 0, ptr @cell_i16
  %r303 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -1)
  %m303 = load i16, ptr @cell_i16
  %rok303 = icmp eq i1 %r303, true
  %mok303 = icmp eq i16 %m303, 1
  %ok303 = and i1 %rok303, %mok303
  call void @check(i1 %ok303, ptr @sub_new_sge_i16_name)
  store i16 0, ptr @cell_i16
  %r304 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -32768)
  %m304 = load i16, ptr @cell_i16
  %rok304 = icmp eq i1 %r304, false
  %mok304 = icmp eq i16 %m304, -32768
  %ok304 = and i1 %rok304, %mok304
  call void @check(i1 %ok304, ptr @sub_new_sge_i16_name)
  store i16 0, ptr @cell_i16
  %r305 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 3855)
  %m305 = load i16, ptr @cell_i16
  %rok305 = icmp eq i1 %r305, false
  %mok305 = icmp eq i16 %m305, -3855
  %ok305 = and i1 %rok305, %mok305
  call void @check(i1 %ok305, ptr @sub_new_sge_i16_name)
  store i16 1, ptr @cell_i16
  %r306 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 0)
  %m306 = load i16, ptr @cell_i16
  %rok306 = icmp eq i1 %r306, true
  %mok306 = icmp eq i16 %m306, 1
  %ok306 = and i1 %rok306, %mok306
  call void @check(i1 %ok306, ptr @sub_new_sge_i16_name)
  store i16 1, ptr @cell_i16
  %r307 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 1)
  %m307 = load i16, ptr @cell_i16
  %rok307 = icmp eq i1 %r307, true
  %mok307 = icmp eq i16 %m307, 0
  %ok307 = and i1 %rok307, %mok307
  call void @check(i1 %ok307, ptr @sub_new_sge_i16_name)
  store i16 1, ptr @cell_i16
  %r308 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -1)
  %m308 = load i16, ptr @cell_i16
  %rok308 = icmp eq i1 %r308, true
  %mok308 = icmp eq i16 %m308, 2
  %ok308 = and i1 %rok308, %mok308
  call void @check(i1 %ok308, ptr @sub_new_sge_i16_name)
  store i16 1, ptr @cell_i16
  %r309 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -32768)
  %m309 = load i16, ptr @cell_i16
  %rok309 = icmp eq i1 %r309, false
  %mok309 = icmp eq i16 %m309, -32767
  %ok309 = and i1 %rok309, %mok309
  call void @check(i1 %ok309, ptr @sub_new_sge_i16_name)
  store i16 1, ptr @cell_i16
  %r310 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 3855)
  %m310 = load i16, ptr @cell_i16
  %rok310 = icmp eq i1 %r310, false
  %mok310 = icmp eq i16 %m310, -3854
  %ok310 = and i1 %rok310, %mok310
  call void @check(i1 %ok310, ptr @sub_new_sge_i16_name)
  store i16 -1, ptr @cell_i16
  %r311 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 0)
  %m311 = load i16, ptr @cell_i16
  %rok311 = icmp eq i1 %r311, false
  %mok311 = icmp eq i16 %m311, -1
  %ok311 = and i1 %rok311, %mok311
  call void @check(i1 %ok311, ptr @sub_new_sge_i16_name)
  store i16 -1, ptr @cell_i16
  %r312 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 1)
  %m312 = load i16, ptr @cell_i16
  %rok312 = icmp eq i1 %r312, false
  %mok312 = icmp eq i16 %m312, -2
  %ok312 = and i1 %rok312, %mok312
  call void @check(i1 %ok312, ptr @sub_new_sge_i16_name)
  store i16 -1, ptr @cell_i16
  %r313 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -1)
  %m313 = load i16, ptr @cell_i16
  %rok313 = icmp eq i1 %r313, true
  %mok313 = icmp eq i16 %m313, 0
  %ok313 = and i1 %rok313, %mok313
  call void @check(i1 %ok313, ptr @sub_new_sge_i16_name)
  store i16 -1, ptr @cell_i16
  %r314 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -32768)
  %m314 = load i16, ptr @cell_i16
  %rok314 = icmp eq i1 %r314, true
  %mok314 = icmp eq i16 %m314, 32767
  %ok314 = and i1 %rok314, %mok314
  call void @check(i1 %ok314, ptr @sub_new_sge_i16_name)
  store i16 -1, ptr @cell_i16
  %r315 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 3855)
  %m315 = load i16, ptr @cell_i16
  %rok315 = icmp eq i1 %r315, false
  %mok315 = icmp eq i16 %m315, -3856
  %ok315 = and i1 %rok315, %mok315
  call void @check(i1 %ok315, ptr @sub_new_sge_i16_name)
  store i16 -32768, ptr @cell_i16
  %r316 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 0)
  %m316 = load i16, ptr @cell_i16
  %rok316 = icmp eq i1 %r316, false
  %mok316 = icmp eq i16 %m316, -32768
  %ok316 = and i1 %rok316, %mok316
  call void @check(i1 %ok316, ptr @sub_new_sge_i16_name)
  store i16 -32768, ptr @cell_i16
  %r317 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 1)
  %m317 = load i16, ptr @cell_i16
  %rok317 = icmp eq i1 %r317, true
  %mok317 = icmp eq i16 %m317, 32767
  %ok317 = and i1 %rok317, %mok317
  call void @check(i1 %ok317, ptr @sub_new_sge_i16_name)
  store i16 -32768, ptr @cell_i16
  %r318 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -1)
  %m318 = load i16, ptr @cell_i16
  %rok318 = icmp eq i1 %r318, false
  %mok318 = icmp eq i16 %m318, -32767
  %ok318 = and i1 %rok318, %mok318
  call void @check(i1 %ok318, ptr @sub_new_sge_i16_name)
  store i16 -32768, ptr @cell_i16
  %r319 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -32768)
  %m319 = load i16, ptr @cell_i16
  %rok319 = icmp eq i1 %r319, true
  %mok319 = icmp eq i16 %m319, 0
  %ok319 = and i1 %rok319, %mok319
  call void @check(i1 %ok319, ptr @sub_new_sge_i16_name)
  store i16 -32768, ptr @cell_i16
  %r320 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 3855)
  %m320 = load i16, ptr @cell_i16
  %rok320 = icmp eq i1 %r320, true
  %mok320 = icmp eq i16 %m320, 28913
  %ok320 = and i1 %rok320, %mok320
  call void @check(i1 %ok320, ptr @sub_new_sge_i16_name)
  store i16 32767, ptr @cell_i16
  %r321 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 0)
  %m321 = load i16, ptr @cell_i16
  %rok321 = icmp eq i1 %r321, true
  %mok321 = icmp eq i16 %m321, 32767
  %ok321 = and i1 %rok321, %mok321
  call void @check(i1 %ok321, ptr @sub_new_sge_i16_name)
  store i16 32767, ptr @cell_i16
  %r322 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 1)
  %m322 = load i16, ptr @cell_i16
  %rok322 = icmp eq i1 %r322, true
  %mok322 = icmp eq i16 %m322, 32766
  %ok322 = and i1 %rok322, %mok322
  call void @check(i1 %ok322, ptr @sub_new_sge_i16_name)
  store i16 32767, ptr @cell_i16
  %r323 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -1)
  %m323 = load i16, ptr @cell_i16
  %rok323 = icmp eq i1 %r323, false
  %mok323 = icmp eq i16 %m323, -32768
  %ok323 = and i1 %rok323, %mok323
  call void @check(i1 %ok323, ptr @sub_new_sge_i16_name)
  store i16 32767, ptr @cell_i16
  %r324 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -32768)
  %m324 = load i16, ptr @cell_i16
  %rok324 = icmp eq i1 %r324, false
  %mok324 = icmp eq i16 %m324, -1
  %ok324 = and i1 %rok324, %mok324
  call void @check(i1 %ok324, ptr @sub_new_sge_i16_name)
  store i16 32767, ptr @cell_i16
  %r325 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 3855)
  %m325 = load i16, ptr @cell_i16
  %rok325 = icmp eq i1 %r325, true
  %mok325 = icmp eq i16 %m325, 28912
  %ok325 = and i1 %rok325, %mok325
  call void @check(i1 %ok325, ptr @sub_new_sge_i16_name)
  store i16 23130, ptr @cell_i16
  %r326 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 0)
  %m326 = load i16, ptr @cell_i16
  %rok326 = icmp eq i1 %r326, true
  %mok326 = icmp eq i16 %m326, 23130
  %ok326 = and i1 %rok326, %mok326
  call void @check(i1 %ok326, ptr @sub_new_sge_i16_name)
  store i16 23130, ptr @cell_i16
  %r327 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 1)
  %m327 = load i16, ptr @cell_i16
  %rok327 = icmp eq i1 %r327, true
  %mok327 = icmp eq i16 %m327, 23129
  %ok327 = and i1 %rok327, %mok327
  call void @check(i1 %ok327, ptr @sub_new_sge_i16_name)
  store i16 23130, ptr @cell_i16
  %r328 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -1)
  %m328 = load i16, ptr @cell_i16
  %rok328 = icmp eq i1 %r328, true
  %mok328 = icmp eq i16 %m328, 23131
  %ok328 = and i1 %rok328, %mok328
  call void @check(i1 %ok328, ptr @sub_new_sge_i16_name)
  store i16 23130, ptr @cell_i16
  %r329 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 -32768)
  %m329 = load i16, ptr @cell_i16
  %rok329 = icmp eq i1 %r329, false
  %mok329 = icmp eq i16 %m329, -9638
  %ok329 = and i1 %rok329, %mok329
  call void @check(i1 %ok329, ptr @sub_new_sge_i16_name)
  store i16 23130, ptr @cell_i16
  %r330 = call i1 @sub_new_sge_i16(ptr @cell_i16, i16 3855)
  %m330 = load i16, ptr @cell_i16
  %rok330 = icmp eq i1 %r330, true
  %mok330 = icmp eq i16 %m330, 19275
  %ok330 = and i1 %rok330, %mok330
  call void @check(i1 %ok330, ptr @sub_new_sge_i16_name)
  store i32 0, ptr @cell_i32
  %r331 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 0)
  %m331 = load i32, ptr @cell_i32
  %rok331 = icmp eq i1 %r331, false
  %mok331 = icmp eq i32 %m331, 0
  %ok331 = and i1 %rok331, %mok331
  call void @check(i1 %ok331, ptr @sub_new_sle_i32_name)
  store i32 0, ptr @cell_i32
  %r332 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 1)
  %m332 = load i32, ptr @cell_i32
  %rok332 = icmp eq i1 %r332, true
  %mok332 = icmp eq i32 %m332, -1
  %ok332 = and i1 %rok332, %mok332
  call void @check(i1 %ok332, ptr @sub_new_sle_i32_name)
  store i32 0, ptr @cell_i32
  %r333 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -1)
  %m333 = load i32, ptr @cell_i32
  %rok333 = icmp eq i1 %r333, false
  %mok333 = icmp eq i32 %m333, 1
  %ok333 = and i1 %rok333, %mok333
  call void @check(i1 %ok333, ptr @sub_new_sle_i32_name)
  store i32 0, ptr @cell_i32
  %r334 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m334 = load i32, ptr @cell_i32
  %rok334 = icmp eq i1 %r334, true
  %mok334 = icmp eq i32 %m334, -2147483648
  %ok334 = and i1 %rok334, %mok334
  call void @check(i1 %ok334, ptr @sub_new_sle_i32_name)
  store i32 0, ptr @cell_i32
  %r335 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 252645135)
  %m335 = load i32, ptr @cell_i32
  %rok335 = icmp eq i1 %r335, true
  %mok335 = icmp eq i32 %m335, -252645135
  %ok335 = and i1 %rok335, %mok335
  call void @check(i1 %ok335, ptr @sub_new_sle_i32_name)
  store i32 1, ptr @cell_i32
  %r336 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 0)
  %m336 = load i32, ptr @cell_i32
  %rok336 = icmp eq i1 %r336, false
  %mok336 = icmp eq i32 %m336, 1
  %ok336 = and i1 %rok336, %mok336
  call void @check(i1 %ok336, ptr @sub_new_sle_i32_name)
  store i32 1, ptr @cell_i32
  %r337 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 1)
  %m337 = load i32, ptr @cell_i32
  %rok337 = icmp eq i1 %r337, false
  %mok337 = icmp eq i32 %m337, 0
  %ok337 = and i1 %rok337, %mok337
  call void @check(i1 %ok337, ptr @sub_new_sle_i32_name)
  store i32 1, ptr @cell_i32
  %r338 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -1)
  %m338 = load i32, ptr @cell_i32
  %rok338 = icmp eq i1 %r338, false
  %mok338 = icmp eq i32 %m338, 2
  %ok338 = and i1 %rok338, %mok338
  call void @check(i1 %ok338, ptr @sub_new_sle_i32_name)
  store i32 1, ptr @cell_i32
  %r339 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m339 = load i32, ptr @cell_i32
  %rok339 = icmp eq i1 %r339, true
  %mok339 = icmp eq i32 %m339, -2147483647
  %ok339 = and i1 %rok339, %mok339
  call void @check(i1 %ok339, ptr @sub_new_sle_i32_name)
  store i32 1, ptr @cell_i32
  %r340 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 252645135)
  %m340 = load i32, ptr @cell_i32
  %rok340 = icmp eq i1 %r340, true
  %mok340 = icmp eq i32 %m340, -252645134
  %ok340 = and i1 %rok340, %mok340
  call void @check(i1 %ok340, ptr @sub_new_sle_i32_name)
  store i32 -1, ptr @cell_i32
  %r341 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 0)
  %m341 = load i32, ptr @cell_i32
  %rok341 = icmp eq i1 %r341, true
  %mok341 = icmp eq i32 %m341, -1
  %ok341 = and i1 %rok341, %mok341
  call void @check(i1 %ok341, ptr @sub_new_sle_i32_name)
  store i32 -1, ptr @cell_i32
  %r342 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 1)
  %m342 = load i32, ptr @cell_i32
  %rok342 = icmp eq i1 %r342, true
  %mok342 = icmp eq i32 %m342, -2
  %ok342 = and i1 %rok342, %mok342
  call void @check(i1 %ok342, ptr @sub_new_sle_i32_name)
  store i32 -1, ptr @cell_i32
  %r343 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -1)
  %m343 = load i32, ptr @cell_i32
  %rok343 = icmp eq i1 %r343, false
  %mok343 = icmp eq i32 %m343, 0
  %ok343 = and i1 %rok343, %mok343
  call void @check(i1 %ok343, ptr @sub_new_sle_i32_name)
  store i32 -1, ptr @cell_i32
  %r344 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m344 = load i32, ptr @cell_i32
  %rok344 = icmp eq i1 %r344, false
  %mok344 = icmp eq i32 %m344, 2147483647
  %ok344 = and i1 %rok344, %mok344
  call void @check(i1 %ok344, ptr @sub_new_sle_i32_name)
  store i32 -1, ptr @cell_i32
  %r345 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 252645135)
  %m345 = load i32, ptr @cell_i32
  %rok345 = icmp eq i1 %r345, true
  %mok345 = icmp eq i32 %m345, -252645136
  %ok345 = and i1 %rok345, %mok345
  call void @check(i1 %ok345, ptr @sub_new_sle_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r346 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 0)
  %m346 = load i32, ptr @cell_i32
  %rok346 = icmp eq i1 %r346, true
  %mok346 = icmp eq i32 %m346, -2147483648
  %ok346 = and i1 %rok346, %mok346
  call void @check(i1 %ok346, ptr @sub_new_sle_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r347 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 1)
  %m347 = load i32, ptr @cell_i32
  %rok347 = icmp eq i1 %r347, false
  %mok347 = icmp eq i32 %m347, 2147483647
  %ok347 = and i1 %rok347, %mok347
  call void @check(i1 %ok347, ptr @sub_new_sle_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r348 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -1)
  %m348 = load i32, ptr @cell_i32
  %rok348 = icmp eq i1 %r348, true
  %mok348 = icmp eq i32 %m348, -2147483647
  %ok348 = and i1 %rok348, %mok348
  call void @check(i1 %ok348, ptr @sub_new_sle_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r349 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m349 = load i32, ptr @cell_i32
  %rok349 = icmp eq i1 %r349, false
  %mok349 = icmp eq i32 %m349, 0
  %ok349 = and i1 %rok349, %mok349
  call void @check(i1 %ok349, ptr @sub_new_sle_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r350 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 252645135)
  %m350 = load i32, ptr @cell_i32
  %rok350 = icmp eq i1 %r350, false
  %mok350 = icmp eq i32 %m350, 1894838513
  %ok350 = and i1 %rok350, %mok350
  call void @check(i1 %ok350, ptr @sub_new_sle_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r351 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 0)
  %m351 = load i32, ptr @cell_i32
  %rok351 = icmp eq i1 %r351, false
  %mok351 = icmp eq i32 %m351, 2147483647
  %ok351 = and i1 %rok351, %mok351
  call void @check(i1 %ok351, ptr @sub_new_sle_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r352 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 1)
  %m352 = load i32, ptr @cell_i32
  %rok352 = icmp eq i1 %r352, false
  %mok352 = icmp eq i32 %m352, 2147483646
  %ok352 = and i1 %rok352, %mok352
  call void @check(i1 %ok352, ptr @sub_new_sle_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r353 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -1)
  %m353 = load i32, ptr @cell_i32
  %rok353 = icmp eq i1 %r353, true
  %mok353 = icmp eq i32 %m353, -2147483648
  %ok353 = and i1 %rok353, %mok353
  call void @check(i1 %ok353, ptr @sub_new_sle_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r354 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m354 = load i32, ptr @cell_i32
  %rok354 = icmp eq i1 %r354, true
  %mok354 = icmp eq i32 %m354, -1
  %ok354 = and i1 %rok354, %mok354
  call void @check(i1 %ok354, ptr @sub_new_sle_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r355 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 252645135)
  %m355 = load i32, ptr @cell_i32
  %rok355 = icmp eq i1 %r355, false
  %mok355 = icmp eq i32 %m355, 1894838512
  %ok355 = and i1 %rok355, %mok355
  call void @check(i1 %ok355, ptr @sub_new_sle_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r356 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 0)
  %m356 = load i32, ptr @cell_i32
  %rok356 = icmp eq i1 %r356, false
  %mok356 = icmp eq i32 %m356, 1515870810
  %ok356 = and i1 %rok356, %mok356
  call void @check(i1 %ok356, ptr @sub_new_sle_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r357 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 1)
  %m357 = load i32, ptr @cell_i32
  %rok357 = icmp eq i1 %r357, false
  %mok357 = icmp eq i32 %m357, 1515870809
  %ok357 = and i1 %rok357, %mok357
  call void @check(i1 %ok357, ptr @sub_new_sle_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r358 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -1)
  %m358 = load i32, ptr @cell_i32
  %rok358 = icmp eq i1 %r358, false
  %mok358 = icmp eq i32 %m358, 1515870811
  %ok358 = and i1 %rok358, %mok358
  call void @check(i1 %ok358, ptr @sub_new_sle_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r359 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m359 = load i32, ptr @cell_i32
  %rok359 = icmp eq i1 %r359, true
  %mok359 = icmp eq i32 %m359, -631612838
  %ok359 = and i1 %rok359, %mok359
  call void @check(i1 %ok359, ptr @sub_new_sle_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r360 = call i1 @sub_new_sle_i32(ptr @cell_i32, i32 252645135)
  %m360 = load i32, ptr @cell_i32
  %rok360 = icmp eq i1 %r360, false
  %mok360 = icmp eq i32 %m360, 1263225675
  %ok360 = and i1 %rok360, %mok360
  call void @check(i1 %ok360, ptr @sub_new_sle_i32_name)
  store i32 0, ptr @cell_i32
  %r361 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 0)
  %m361 = load i32, ptr @cell_i32
  %rok361 = icmp eq i1 %r361, true
  %mok361 = icmp eq i32 %m361, 0
  %ok361 = and i1 %rok361, %mok361
  call void @check(i1 %ok361, ptr @and_new_eq_i32_name)
  store i32 0, ptr @cell_i32
  %r362 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 1)
  %m362 = load i32, ptr @cell_i32
  %rok362 = icmp eq i1 %r362, true
  %mok362 = icmp eq i32 %m362, 0
  %ok362 = and i1 %rok362, %mok362
  call void @check(i1 %ok362, ptr @and_new_eq_i32_name)
  store i32 0, ptr @cell_i32
  %r363 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -1)
  %m363 = load i32, ptr @cell_i32
  %rok363 = icmp eq i1 %r363, true
  %mok363 = icmp eq i32 %m363, 0
  %ok363 = and i1 %rok363, %mok363
  call void @check(i1 %ok363, ptr @and_new_eq_i32_name)
  store i32 0, ptr @cell_i32
  %r364 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m364 = load i32, ptr @cell_i32
  %rok364 = icmp eq i1 %r364, true
  %mok364 = icmp eq i32 %m364, 0
  %ok364 = and i1 %rok364, %mok364
  call void @check(i1 %ok364, ptr @and_new_eq_i32_name)
  store i32 0, ptr @cell_i32
  %r365 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 252645135)
  %m365 = load i32, ptr @cell_i32
  %rok365 = icmp eq i1 %r365, true
  %mok365 = icmp eq i32 %m365, 0
  %ok365 = and i1 %rok365, %mok365
  call void @check(i1 %ok365, ptr @and_new_eq_i32_name)
  store i32 1, ptr @cell_i32
  %r366 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 0)
  %m366 = load i32, ptr @cell_i32
  %rok366 = icmp eq i1 %r366, true
  %mok366 = icmp eq i32 %m366, 0
  %ok366 = and i1 %rok366, %mok366
  call void @check(i1 %ok366, ptr @and_new_eq_i32_name)
  store i32 1, ptr @cell_i32
  %r367 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 1)
  %m367 = load i32, ptr @cell_i32
  %rok367 = icmp eq i1 %r367, false
  %mok367 = icmp eq i32 %m367, 1
  %ok367 = and i1 %rok367, %mok367
  call void @check(i1 %ok367, ptr @and_new_eq_i32_name)
  store i32 1, ptr @cell_i32
  %r368 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -1)
  %m368 = load i32, ptr @cell_i32
  %rok368 = icmp eq i1 %r368, false
  %mok368 = icmp eq i32 %m368, 1
  %ok368 = and i1 %rok368, %mok368
  call void @check(i1 %ok368, ptr @and_new_eq_i32_name)
  store i32 1, ptr @cell_i32
  %r369 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m369 = load i32, ptr @cell_i32
  %rok369 = icmp eq i1 %r369, true
  %mok369 = icmp eq i32 %m369, 0
  %ok369 = and i1 %rok369, %mok369
  call void @check(i1 %ok369, ptr @and_new_eq_i32_name)
  store i32 1, ptr @cell_i32
  %r370 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 252645135)
  %m370 = load i32, ptr @cell_i32
  %rok370 = icmp eq i1 %r370, false
  %mok370 = icmp eq i32 %m370, 1
  %ok370 = and i1 %rok370, %mok370
  call void @check(i1 %ok370, ptr @and_new_eq_i32_name)
  store i32 -1, ptr @cell_i32
  %r371 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 0)
  %m371 = load i32, ptr @cell_i32
  %rok371 = icmp eq i1 %r371, true
  %mok371 = icmp eq i32 %m371, 0
  %ok371 = and i1 %rok371, %mok371
  call void @check(i1 %ok371, ptr @and_new_eq_i32_name)
  store i32 -1, ptr @cell_i32
  %r372 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 1)
  %m372 = load i32, ptr @cell_i32
  %rok372 = icmp eq i1 %r372, false
  %mok372 = icmp eq i32 %m372, 1
  %ok372 = and i1 %rok372, %mok372
  call void @check(i1 %ok372, ptr @and_new_eq_i32_name)
  store i32 -1, ptr @cell_i32
  %r373 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -1)
  %m373 = load i32, ptr @cell_i32
  %rok373 = icmp eq i1 %r373, false
  %mok373 = icmp eq i32 %m373, -1
  %ok373 = and i1 %rok373, %mok373
  call void @check(i1 %ok373, ptr @and_new_eq_i32_name)
  store i32 -1, ptr @cell_i32
  %r374 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m374 = load i32, ptr @cell_i32
  %rok374 = icmp eq i1 %r374, false
  %mok374 = icmp eq i32 %m374, -2147483648
  %ok374 = and i1 %rok374, %mok374
  call void @check(i1 %ok374, ptr @and_new_eq_i32_name)
  store i32 -1, ptr @cell_i32
  %r375 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 252645135)
  %m375 = load i32, ptr @cell_i32
  %rok375 = icmp eq i1 %r375, false
  %mok375 = icmp eq i32 %m375, 252645135
  %ok375 = and i1 %rok375, %mok375
  call void @check(i1 %ok375, ptr @and_new_eq_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r376 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 0)
  %m376 = load i32, ptr @cell_i32
  %rok376 = icmp eq i1 %r376, true
  %mok376 = icmp eq i32 %m376, 0
  %ok376 = and i1 %rok376, %mok376
  call void @check(i1 %ok376, ptr @and_new_eq_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r377 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 1)
  %m377 = load i32, ptr @cell_i32
  %rok377 = icmp eq i1 %r377, true
  %mok377 = icmp eq i32 %m377, 0
  %ok377 = and i1 %rok377, %mok377
  call void @check(i1 %ok377, ptr @and_new_eq_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r378 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -1)
  %m378 = load i32, ptr @cell_i32
  %rok378 = icmp eq i1 %r378, false
  %mok378 = icmp eq i32 %m378, -2147483648
  %ok378 = and i1 %rok378, %mok378
  call void @check(i1 %ok378, ptr @and_new_eq_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r379 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m379 = load i32, ptr @cell_i32
  %rok379 = icmp eq i1 %r379, false
  %mok379 = icmp eq i32 %m379, -2147483648
  %ok379 = and i1 %rok379, %mok379
  call void @check(i1 %ok379, ptr @and_new_eq_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r380 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 252645135)
  %m380 = load i32, ptr @cell_i32
  %rok380 = icmp eq i1 %r380, true
  %mok380 = icmp eq i32 %m380, 0
  %ok380 = and i1 %rok380, %mok380
  call void @check(i1 %ok380, ptr @and_new_eq_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r381 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 0)
  %m381 = load i32, ptr @cell_i32
  %rok381 = icmp eq i1 %r381, true
  %mok381 = icmp eq i32 %m381, 0
  %ok381 = and i1 %rok381, %mok381
  call void @check(i1 %ok381, ptr @and_new_eq_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r382 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 1)
  %m382 = load i32, ptr @cell_i32
  %rok382 = icmp eq i1 %r382, false
  %mok382 = icmp eq i32 %m382, 1
  %ok382 = and i1 %rok382, %mok382
  call void @check(i1 %ok382, ptr @and_new_eq_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r383 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -1)
  %m383 = load i32, ptr @cell_i32
  %rok383 = icmp eq i1 %r383, false
  %mok383 = icmp eq i32 %m383, 2147483647
  %ok383 = and i1 %rok383, %mok383
  call void @check(i1 %ok383, ptr @and_new_eq_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r384 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m384 = load i32, ptr @cell_i32
  %rok384 = icmp eq i1 %r384, true
  %mok384 = icmp eq i32 %m384, 0
  %ok384 = and i1 %rok384, %mok384
  call void @check(i1 %ok384, ptr @and_new_eq_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r385 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 252645135)
  %m385 = load i32, ptr @cell_i32
  %rok385 = icmp eq i1 %r385, false
  %mok385 = icmp eq i32 %m385, 252645135
  %ok385 = and i1 %rok385, %mok385
  call void @check(i1 %ok385, ptr @and_new_eq_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r386 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 0)
  %m386 = load i32, ptr @cell_i32
  %rok386 = icmp eq i1 %r386, true
  %mok386 = icmp eq i32 %m386, 0
  %ok386 = and i1 %rok386, %mok386
  call void @check(i1 %ok386, ptr @and_new_eq_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r387 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 1)
  %m387 = load i32, ptr @cell_i32
  %rok387 = icmp eq i1 %r387, true
  %mok387 = icmp eq i32 %m387, 0
  %ok387 = and i1 %rok387, %mok387
  call void @check(i1 %ok387, ptr @and_new_eq_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r388 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -1)
  %m388 = load i32, ptr @cell_i32
  %rok388 = icmp eq i1 %r388, false
  %mok388 = icmp eq i32 %m388, 1515870810
  %ok388 = and i1 %rok388, %mok388
  call void @check(i1 %ok388, ptr @and_new_eq_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r389 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m389 = load i32, ptr @cell_i32
  %rok389 = icmp eq i1 %r389, true
  %mok389 = icmp eq i32 %m389, 0
  %ok389 = and i1 %rok389, %mok389
  call void @check(i1 %ok389, ptr @and_new_eq_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r390 = call i1 @and_new_eq_i32(ptr @cell_i32, i32 252645135)
  %m390 = load i32, ptr @cell_i32
  %rok390 = icmp eq i1 %r390, false
  %mok390 = icmp eq i32 %m390, 168430090
  %ok390 = and i1 %rok390, %mok390
  call void @check(i1 %ok390, ptr @and_new_eq_i32_name)
  store i64 0, ptr @cell_i64
  %r391 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 0)
  %m391 = load i64, ptr @cell_i64
  %rok391 = icmp eq i1 %r391, false
  %mok391 = icmp eq i64 %m391, 0
  %ok391 = and i1 %rok391, %mok391
  call void @check(i1 %ok391, ptr @and_new_ne_i64_name)
  store i64 0, ptr @cell_i64
  %r392 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1)
  %m392 = load i64, ptr @cell_i64
  %rok392 = icmp eq i1 %r392, false
  %mok392 = icmp eq i64 %m392, 0
  %ok392 = and i1 %rok392, %mok392
  call void @check(i1 %ok392, ptr @and_new_ne_i64_name)
  store i64 0, ptr @cell_i64
  %r393 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -1)
  %m393 = load i64, ptr @cell_i64
  %rok393 = icmp eq i1 %r393, false
  %mok393 = icmp eq i64 %m393, 0
  %ok393 = and i1 %rok393, %mok393
  call void @check(i1 %ok393, ptr @and_new_ne_i64_name)
  store i64 0, ptr @cell_i64
  %r394 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m394 = load i64, ptr @cell_i64
  %rok394 = icmp eq i1 %r394, false
  %mok394 = icmp eq i64 %m394, 0
  %ok394 = and i1 %rok394, %mok394
  call void @check(i1 %ok394, ptr @and_new_ne_i64_name)
  store i64 0, ptr @cell_i64
  %r395 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m395 = load i64, ptr @cell_i64
  %rok395 = icmp eq i1 %r395, false
  %mok395 = icmp eq i64 %m395, 0
  %ok395 = and i1 %rok395, %mok395
  call void @check(i1 %ok395, ptr @and_new_ne_i64_name)
  store i64 1, ptr @cell_i64
  %r396 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 0)
  %m396 = load i64, ptr @cell_i64
  %rok396 = icmp eq i1 %r396, false
  %mok396 = icmp eq i64 %m396, 0
  %ok396 = and i1 %rok396, %mok396
  call void @check(i1 %ok396, ptr @and_new_ne_i64_name)
  store i64 1, ptr @cell_i64
  %r397 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1)
  %m397 = load i64, ptr @cell_i64
  %rok397 = icmp eq i1 %r397, true
  %mok397 = icmp eq i64 %m397, 1
  %ok397 = and i1 %rok397, %mok397
  call void @check(i1 %ok397, ptr @and_new_ne_i64_name)
  store i64 1, ptr @cell_i64
  %r398 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -1)
  %m398 = load i64, ptr @cell_i64
  %rok398 = icmp eq i1 %r398, true
  %mok398 = icmp eq i64 %m398, 1
  %ok398 = and i1 %rok398, %mok398
  call void @check(i1 %ok398, ptr @and_new_ne_i64_name)
  store i64 1, ptr @cell_i64
  %r399 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m399 = load i64, ptr @cell_i64
  %rok399 = icmp eq i1 %r399, false
  %mok399 = icmp eq i64 %m399, 0
  %ok399 = and i1 %rok399, %mok399
  call void @check(i1 %ok399, ptr @and_new_ne_i64_name)
  store i64 1, ptr @cell_i64
  %r400 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m400 = load i64, ptr @cell_i64
  %rok400 = icmp eq i1 %r400, true
  %mok400 = icmp eq i64 %m400, 1
  %ok400 = and i1 %rok400, %mok400
  call void @check(i1 %ok400, ptr @and_new_ne_i64_name)
  store i64 -1, ptr @cell_i64
  %r401 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 0)
  %m401 = load i64, ptr @cell_i64
  %rok401 = icmp eq i1 %r401, false
  %mok401 = icmp eq i64 %m401, 0
  %ok401 = and i1 %rok401, %mok401
  call void @check(i1 %ok401, ptr @and_new_ne_i64_name)
  store i64 -1, ptr @cell_i64
  %r402 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1)
  %m402 = load i64, ptr @cell_i64
  %rok402 = icmp eq i1 %r402, true
  %mok402 = icmp eq i64 %m402, 1
  %ok402 = and i1 %rok402, %mok402
  call void @check(i1 %ok402, ptr @and_new_ne_i64_name)
  store i64 -1, ptr @cell_i64
  %r403 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -1)
  %m403 = load i64, ptr @cell_i64
  %rok403 = icmp eq i1 %r403, true
  %mok403 = icmp eq i64 %m403, -1
  %ok403 = and i1 %rok403, %mok403
  call void @check(i1 %ok403, ptr @and_new_ne_i64_name)
  store i64 -1, ptr @cell_i64
  %r404 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m404 = load i64, ptr @cell_i64
  %rok404 = icmp eq i1 %r404, true
  %mok404 = icmp eq i64 %m404, -9223372036854775808
  %ok404 = and i1 %rok404, %mok404
  call void @check(i1 %ok404, ptr @and_new_ne_i64_name)
  store i64 -1, ptr @cell_i64
  %r405 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m405 = load i64, ptr @cell_i64
  %rok405 = icmp eq i1 %r405, true
  %mok405 = icmp eq i64 %m405, 1085102592571150095
  %ok405 = and i1 %rok405, %mok405
  call void @check(i1 %ok405, ptr @and_new_ne_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r406 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 0)
  %m406 = load i64, ptr @cell_i64
  %rok406 = icmp eq i1 %r406, false
  %mok406 = icmp eq i64 %m406, 0
  %ok406 = and i1 %rok406, %mok406
  call void @check(i1 %ok406, ptr @and_new_ne_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r407 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1)
  %m407 = load i64, ptr @cell_i64
  %rok407 = icmp eq i1 %r407, false
  %mok407 = icmp eq i64 %m407, 0
  %ok407 = and i1 %rok407, %mok407
  call void @check(i1 %ok407, ptr @and_new_ne_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r408 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -1)
  %m408 = load i64, ptr @cell_i64
  %rok408 = icmp eq i1 %r408, true
  %mok408 = icmp eq i64 %m408, -9223372036854775808
  %ok408 = and i1 %rok408, %mok408
  call void @check(i1 %ok408, ptr @and_new_ne_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r409 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m409 = load i64, ptr @cell_i64
  %rok409 = icmp eq i1 %r409, true
  %mok409 = icmp eq i64 %m409, -9223372036854775808
  %ok409 = and i1 %rok409, %mok409
  call void @check(i1 %ok409, ptr @and_new_ne_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r410 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m410 = load i64, ptr @cell_i64
  %rok410 = icmp eq i1 %r410, false
  %mok410 = icmp eq i64 %m410, 0
  %ok410 = and i1 %rok410, %mok410
  call void @check(i1 %ok410, ptr @and_new_ne_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r411 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 0)
  %m411 = load i64, ptr @cell_i64
  %rok411 = icmp eq i1 %r411, false
  %mok411 = icmp eq i64 %m411, 0
  %ok411 = and i1 %rok411, %mok411
  call void @check(i1 %ok411, ptr @and_new_ne_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r412 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1)
  %m412 = load i64, ptr @cell_i64
  %rok412 = icmp eq i1 %r412, true
  %mok412 = icmp eq i64 %m412, 1
  %ok412 = and i1 %rok412, %mok412
  call void @check(i1 %ok412, ptr @and_new_ne_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r413 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -1)
  %m413 = load i64, ptr @cell_i64
  %rok413 = icmp eq i1 %r413, true
  %mok413 = icmp eq i64 %m413, 9223372036854775807
  %ok413 = and i1 %rok413, %mok413
  call void @check(i1 %ok413, ptr @and_new_ne_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r414 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m414 = load i64, ptr @cell_i64
  %rok414 = icmp eq i1 %r414, false
  %mok414 = icmp eq i64 %m414, 0
  %ok414 = and i1 %rok414, %mok414
  call void @check(i1 %ok414, ptr @and_new_ne_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r415 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m415 = load i64, ptr @cell_i64
  %rok415 = icmp eq i1 %r415, true
  %mok415 = icmp eq i64 %m415, 1085102592571150095
  %ok415 = and i1 %rok415, %mok415
  call void @check(i1 %ok415, ptr @and_new_ne_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r416 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 0)
  %m416 = load i64, ptr @cell_i64
  %rok416 = icmp eq i1 %r416, false
  %mok416 = icmp eq i64 %m416, 0
  %ok416 = and i1 %rok416, %mok416
  call void @check(i1 %ok416, ptr @and_new_ne_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r417 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1)
  %m417 = load i64, ptr @cell_i64
  %rok417 = icmp eq i1 %r417, false
  %mok417 = icmp eq i64 %m417, 0
  %ok417 = and i1 %rok417, %mok417
  call void @check(i1 %ok417, ptr @and_new_ne_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r418 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -1)
  %m418 = load i64, ptr @cell_i64
  %rok418 = icmp eq i1 %r418, true
  %mok418 = icmp eq i64 %m418, 6510615555426900570
  %ok418 = and i1 %rok418, %mok418
  call void @check(i1 %ok418, ptr @and_new_ne_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r419 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m419 = load i64, ptr @cell_i64
  %rok419 = icmp eq i1 %r419, false
  %mok419 = icmp eq i64 %m419, 0
  %ok419 = and i1 %rok419, %mok419
  call void @check(i1 %ok419, ptr @and_new_ne_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r420 = call i1 @and_new_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m420 = load i64, ptr @cell_i64
  %rok420 = icmp eq i1 %r420, true
  %mok420 = icmp eq i64 %m420, 723401728380766730
  %ok420 = and i1 %rok420, %mok420
  call void @check(i1 %ok420, ptr @and_new_ne_i64_name)
  store i8 0, ptr @cell_i8
  %r421 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 0)
  %m421 = load i8, ptr @cell_i8
  %rok421 = icmp eq i1 %r421, false
  %mok421 = icmp eq i8 %m421, 0
  %ok421 = and i1 %rok421, %mok421
  call void @check(i1 %ok421, ptr @and_new_slt_i8_name)
  store i8 0, ptr @cell_i8
  %r422 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 1)
  %m422 = load i8, ptr @cell_i8
  %rok422 = icmp eq i1 %r422, false
  %mok422 = icmp eq i8 %m422, 0
  %ok422 = and i1 %rok422, %mok422
  call void @check(i1 %ok422, ptr @and_new_slt_i8_name)
  store i8 0, ptr @cell_i8
  %r423 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -1)
  %m423 = load i8, ptr @cell_i8
  %rok423 = icmp eq i1 %r423, false
  %mok423 = icmp eq i8 %m423, 0
  %ok423 = and i1 %rok423, %mok423
  call void @check(i1 %ok423, ptr @and_new_slt_i8_name)
  store i8 0, ptr @cell_i8
  %r424 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -128)
  %m424 = load i8, ptr @cell_i8
  %rok424 = icmp eq i1 %r424, false
  %mok424 = icmp eq i8 %m424, 0
  %ok424 = and i1 %rok424, %mok424
  call void @check(i1 %ok424, ptr @and_new_slt_i8_name)
  store i8 0, ptr @cell_i8
  %r425 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 15)
  %m425 = load i8, ptr @cell_i8
  %rok425 = icmp eq i1 %r425, false
  %mok425 = icmp eq i8 %m425, 0
  %ok425 = and i1 %rok425, %mok425
  call void @check(i1 %ok425, ptr @and_new_slt_i8_name)
  store i8 1, ptr @cell_i8
  %r426 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 0)
  %m426 = load i8, ptr @cell_i8
  %rok426 = icmp eq i1 %r426, false
  %mok426 = icmp eq i8 %m426, 0
  %ok426 = and i1 %rok426, %mok426
  call void @check(i1 %ok426, ptr @and_new_slt_i8_name)
  store i8 1, ptr @cell_i8
  %r427 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 1)
  %m427 = load i8, ptr @cell_i8
  %rok427 = icmp eq i1 %r427, false
  %mok427 = icmp eq i8 %m427, 1
  %ok427 = and i1 %rok427, %mok427
  call void @check(i1 %ok427, ptr @and_new_slt_i8_name)
  store i8 1, ptr @cell_i8
  %r428 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -1)
  %m428 = load i8, ptr @cell_i8
  %rok428 = icmp eq i1 %r428, false
  %mok428 = icmp eq i8 %m428, 1
  %ok428 = and i1 %rok428, %mok428
  call void @check(i1 %ok428, ptr @and_new_slt_i8_name)
  store i8 1, ptr @cell_i8
  %r429 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -128)
  %m429 = load i8, ptr @cell_i8
  %rok429 = icmp eq i1 %r429, false
  %mok429 = icmp eq i8 %m429, 0
  %ok429 = and i1 %rok429, %mok429
  call void @check(i1 %ok429, ptr @and_new_slt_i8_name)
  store i8 1, ptr @cell_i8
  %r430 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 15)
  %m430 = load i8, ptr @cell_i8
  %rok430 = icmp eq i1 %r430, false
  %mok430 = icmp eq i8 %m430, 1
  %ok430 = and i1 %rok430, %mok430
  call void @check(i1 %ok430, ptr @and_new_slt_i8_name)
  store i8 -1, ptr @cell_i8
  %r431 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 0)
  %m431 = load i8, ptr @cell_i8
  %rok431 = icmp eq i1 %r431, false
  %mok431 = icmp eq i8 %m431, 0
  %ok431 = and i1 %rok431, %mok431
  call void @check(i1 %ok431, ptr @and_new_slt_i8_name)
  store i8 -1, ptr @cell_i8
  %r432 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 1)
  %m432 = load i8, ptr @cell_i8
  %rok432 = icmp eq i1 %r432, false
  %mok432 = icmp eq i8 %m432, 1
  %ok432 = and i1 %rok432, %mok432
  call void @check(i1 %ok432, ptr @and_new_slt_i8_name)
  store i8 -1, ptr @cell_i8
  %r433 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -1)
  %m433 = load i8, ptr @cell_i8
  %rok433 = icmp eq i1 %r433, true
  %mok433 = icmp eq i8 %m433, -1
  %ok433 = and i1 %rok433, %mok433
  call void @check(i1 %ok433, ptr @and_new_slt_i8_name)
  store i8 -1, ptr @cell_i8
  %r434 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -128)
  %m434 = load i8, ptr @cell_i8
  %rok434 = icmp eq i1 %r434, true
  %mok434 = icmp eq i8 %m434, -128
  %ok434 = and i1 %rok434, %mok434
  call void @check(i1 %ok434, ptr @and_new_slt_i8_name)
  store i8 -1, ptr @cell_i8
  %r435 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 15)
  %m435 = load i8, ptr @cell_i8
  %rok435 = icmp eq i1 %r435, false
  %mok435 = icmp eq i8 %m435, 15
  %ok435 = and i1 %rok435, %mok435
  call void @check(i1 %ok435, ptr @and_new_slt_i8_name)
  store i8 -128, ptr @cell_i8
  %r436 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 0)
  %m436 = load i8, ptr @cell_i8
  %rok436 = icmp eq i1 %r436, false
  %mok436 = icmp eq i8 %m436, 0
  %ok436 = and i1 %rok436, %mok436
  call void @check(i1 %ok436, ptr @and_new_slt_i8_name)
  store i8 -128, ptr @cell_i8
  %r437 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 1)
  %m437 = load i8, ptr @cell_i8
  %rok437 = icmp eq i1 %r437, false
  %mok437 = icmp eq i8 %m437, 0
  %ok437 = and i1 %rok437, %mok437
  call void @check(i1 %ok437, ptr @and_new_slt_i8_name)
  store i8 -128, ptr @cell_i8
  %r438 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -1)
  %m438 = load i8, ptr @cell_i8
  %rok438 = icmp eq i1 %r438, true
  %mok438 = icmp eq i8 %m438, -128
  %ok438 = and i1 %rok438, %mok438
  call void @check(i1 %ok438, ptr @and_new_slt_i8_name)
  store i8 -128, ptr @cell_i8
  %r439 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -128)
  %m439 = load i8, ptr @cell_i8
  %rok439 = icmp eq i1 %r439, true
  %mok439 = icmp eq i8 %m439, -128
  %ok439 = and i1 %rok439, %mok439
  call void @check(i1 %ok439, ptr @and_new_slt_i8_name)
  store i8 -128, ptr @cell_i8
  %r440 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 15)
  %m440 = load i8, ptr @cell_i8
  %rok440 = icmp eq i1 %r440, false
  %mok440 = icmp eq i8 %m440, 0
  %ok440 = and i1 %rok440, %mok440
  call void @check(i1 %ok440, ptr @and_new_slt_i8_name)
  store i8 127, ptr @cell_i8
  %r441 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 0)
  %m441 = load i8, ptr @cell_i8
  %rok441 = icmp eq i1 %r441, false
  %mok441 = icmp eq i8 %m441, 0
  %ok441 = and i1 %rok441, %mok441
  call void @check(i1 %ok441, ptr @and_new_slt_i8_name)
  store i8 127, ptr @cell_i8
  %r442 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 1)
  %m442 = load i8, ptr @cell_i8
  %rok442 = icmp eq i1 %r442, false
  %mok442 = icmp eq i8 %m442, 1
  %ok442 = and i1 %rok442, %mok442
  call void @check(i1 %ok442, ptr @and_new_slt_i8_name)
  store i8 127, ptr @cell_i8
  %r443 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -1)
  %m443 = load i8, ptr @cell_i8
  %rok443 = icmp eq i1 %r443, false
  %mok443 = icmp eq i8 %m443, 127
  %ok443 = and i1 %rok443, %mok443
  call void @check(i1 %ok443, ptr @and_new_slt_i8_name)
  store i8 127, ptr @cell_i8
  %r444 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -128)
  %m444 = load i8, ptr @cell_i8
  %rok444 = icmp eq i1 %r444, false
  %mok444 = icmp eq i8 %m444, 0
  %ok444 = and i1 %rok444, %mok444
  call void @check(i1 %ok444, ptr @and_new_slt_i8_name)
  store i8 127, ptr @cell_i8
  %r445 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 15)
  %m445 = load i8, ptr @cell_i8
  %rok445 = icmp eq i1 %r445, false
  %mok445 = icmp eq i8 %m445, 15
  %ok445 = and i1 %rok445, %mok445
  call void @check(i1 %ok445, ptr @and_new_slt_i8_name)
  store i8 90, ptr @cell_i8
  %r446 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 0)
  %m446 = load i8, ptr @cell_i8
  %rok446 = icmp eq i1 %r446, false
  %mok446 = icmp eq i8 %m446, 0
  %ok446 = and i1 %rok446, %mok446
  call void @check(i1 %ok446, ptr @and_new_slt_i8_name)
  store i8 90, ptr @cell_i8
  %r447 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 1)
  %m447 = load i8, ptr @cell_i8
  %rok447 = icmp eq i1 %r447, false
  %mok447 = icmp eq i8 %m447, 0
  %ok447 = and i1 %rok447, %mok447
  call void @check(i1 %ok447, ptr @and_new_slt_i8_name)
  store i8 90, ptr @cell_i8
  %r448 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -1)
  %m448 = load i8, ptr @cell_i8
  %rok448 = icmp eq i1 %r448, false
  %mok448 = icmp eq i8 %m448, 90
  %ok448 = and i1 %rok448, %mok448
  call void @check(i1 %ok448, ptr @and_new_slt_i8_name)
  store i8 90, ptr @cell_i8
  %r449 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 -128)
  %m449 = load i8, ptr @cell_i8
  %rok449 = icmp eq i1 %r449, false
  %mok449 = icmp eq i8 %m449, 0
  %ok449 = and i1 %rok449, %mok449
  call void @check(i1 %ok449, ptr @and_new_slt_i8_name)
  store i8 90, ptr @cell_i8
  %r450 = call i1 @and_new_slt_i8(ptr @cell_i8, i8 15)
  %m450 = load i8, ptr @cell_i8
  %rok450 = icmp eq i1 %r450, false
  %mok450 = icmp eq i8 %m450, 10
  %ok450 = and i1 %rok450, %mok450
  call void @check(i1 %ok450, ptr @and_new_slt_i8_name)
  store i16 0, ptr @cell_i16
  %r451 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 0)
  %m451 = load i16, ptr @cell_i16
  %rok451 = icmp eq i1 %r451, true
  %mok451 = icmp eq i16 %m451, 0
  %ok451 = and i1 %rok451, %mok451
  call void @check(i1 %ok451, ptr @and_new_sgt_i16_name)
  store i16 0, ptr @cell_i16
  %r452 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 1)
  %m452 = load i16, ptr @cell_i16
  %rok452 = icmp eq i1 %r452, true
  %mok452 = icmp eq i16 %m452, 0
  %ok452 = and i1 %rok452, %mok452
  call void @check(i1 %ok452, ptr @and_new_sgt_i16_name)
  store i16 0, ptr @cell_i16
  %r453 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -1)
  %m453 = load i16, ptr @cell_i16
  %rok453 = icmp eq i1 %r453, true
  %mok453 = icmp eq i16 %m453, 0
  %ok453 = and i1 %rok453, %mok453
  call void @check(i1 %ok453, ptr @and_new_sgt_i16_name)
  store i16 0, ptr @cell_i16
  %r454 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -32768)
  %m454 = load i16, ptr @cell_i16
  %rok454 = icmp eq i1 %r454, true
  %mok454 = icmp eq i16 %m454, 0
  %ok454 = and i1 %rok454, %mok454
  call void @check(i1 %ok454, ptr @and_new_sgt_i16_name)
  store i16 0, ptr @cell_i16
  %r455 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 3855)
  %m455 = load i16, ptr @cell_i16
  %rok455 = icmp eq i1 %r455, true
  %mok455 = icmp eq i16 %m455, 0
  %ok455 = and i1 %rok455, %mok455
  call void @check(i1 %ok455, ptr @and_new_sgt_i16_name)
  store i16 1, ptr @cell_i16
  %r456 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 0)
  %m456 = load i16, ptr @cell_i16
  %rok456 = icmp eq i1 %r456, true
  %mok456 = icmp eq i16 %m456, 0
  %ok456 = and i1 %rok456, %mok456
  call void @check(i1 %ok456, ptr @and_new_sgt_i16_name)
  store i16 1, ptr @cell_i16
  %r457 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 1)
  %m457 = load i16, ptr @cell_i16
  %rok457 = icmp eq i1 %r457, true
  %mok457 = icmp eq i16 %m457, 1
  %ok457 = and i1 %rok457, %mok457
  call void @check(i1 %ok457, ptr @and_new_sgt_i16_name)
  store i16 1, ptr @cell_i16
  %r458 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -1)
  %m458 = load i16, ptr @cell_i16
  %rok458 = icmp eq i1 %r458, true
  %mok458 = icmp eq i16 %m458, 1
  %ok458 = and i1 %rok458, %mok458
  call void @check(i1 %ok458, ptr @and_new_sgt_i16_name)
  store i16 1, ptr @cell_i16
  %r459 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -32768)
  %m459 = load i16, ptr @cell_i16
  %rok459 = icmp eq i1 %r459, true
  %mok459 = icmp eq i16 %m459, 0
  %ok459 = and i1 %rok459, %mok459
  call void @check(i1 %ok459, ptr @and_new_sgt_i16_name)
  store i16 1, ptr @cell_i16
  %r460 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 3855)
  %m460 = load i16, ptr @cell_i16
  %rok460 = icmp eq i1 %r460, true
  %mok460 = icmp eq i16 %m460, 1
  %ok460 = and i1 %rok460, %mok460
  call void @check(i1 %ok460, ptr @and_new_sgt_i16_name)
  store i16 -1, ptr @cell_i16
  %r461 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 0)
  %m461 = load i16, ptr @cell_i16
  %rok461 = icmp eq i1 %r461, true
  %mok461 = icmp eq i16 %m461, 0
  %ok461 = and i1 %rok461, %mok461
  call void @check(i1 %ok461, ptr @and_new_sgt_i16_name)
  store i16 -1, ptr @cell_i16
  %r462 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 1)
  %m462 = load i16, ptr @cell_i16
  %rok462 = icmp eq i1 %r462, true
  %mok462 = icmp eq i16 %m462, 1
  %ok462 = and i1 %rok462, %mok462
  call void @check(i1 %ok462, ptr @and_new_sgt_i16_name)
  store i16 -1, ptr @cell_i16
  %r463 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -1)
  %m463 = load i16, ptr @cell_i16
  %rok463 = icmp eq i1 %r463, false
  %mok463 = icmp eq i16 %m463, -1
  %ok463 = and i1 %rok463, %mok463
  call void @check(i1 %ok463, ptr @and_new_sgt_i16_name)
  store i16 -1, ptr @cell_i16
  %r464 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -32768)
  %m464 = load i16, ptr @cell_i16
  %rok464 = icmp eq i1 %r464, false
  %mok464 = icmp eq i16 %m464, -32768
  %ok464 = and i1 %rok464, %mok464
  call void @check(i1 %ok464, ptr @and_new_sgt_i16_name)
  store i16 -1, ptr @cell_i16
  %r465 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 3855)
  %m465 = load i16, ptr @cell_i16
  %rok465 = icmp eq i1 %r465, true
  %mok465 = icmp eq i16 %m465, 3855
  %ok465 = and i1 %rok465, %mok465
  call void @check(i1 %ok465, ptr @and_new_sgt_i16_name)
  store i16 -32768, ptr @cell_i16
  %r466 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 0)
  %m466 = load i16, ptr @cell_i16
  %rok466 = icmp eq i1 %r466, true
  %mok466 = icmp eq i16 %m466, 0
  %ok466 = and i1 %rok466, %mok466
  call void @check(i1 %ok466, ptr @and_new_sgt_i16_name)
  store i16 -32768, ptr @cell_i16
  %r467 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 1)
  %m467 = load i16, ptr @cell_i16
  %rok467 = icmp eq i1 %r467, true
  %mok467 = icmp eq i16 %m467, 0
  %ok467 = and i1 %rok467, %mok467
  call void @check(i1 %ok467, ptr @and_new_sgt_i16_name)
  store i16 -32768, ptr @cell_i16
  %r468 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -1)
  %m468 = load i16, ptr @cell_i16
  %rok468 = icmp eq i1 %r468, false
  %mok468 = icmp eq i16 %m468, -32768
  %ok468 = and i1 %rok468, %mok468
  call void @check(i1 %ok468, ptr @and_new_sgt_i16_name)
  store i16 -32768, ptr @cell_i16
  %r469 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -32768)
  %m469 = load i16, ptr @cell_i16
  %rok469 = icmp eq i1 %r469, false
  %mok469 = icmp eq i16 %m469, -32768
  %ok469 = and i1 %rok469, %mok469
  call void @check(i1 %ok469, ptr @and_new_sgt_i16_name)
  store i16 -32768, ptr @cell_i16
  %r470 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 3855)
  %m470 = load i16, ptr @cell_i16
  %rok470 = icmp eq i1 %r470, true
  %mok470 = icmp eq i16 %m470, 0
  %ok470 = and i1 %rok470, %mok470
  call void @check(i1 %ok470, ptr @and_new_sgt_i16_name)
  store i16 32767, ptr @cell_i16
  %r471 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 0)
  %m471 = load i16, ptr @cell_i16
  %rok471 = icmp eq i1 %r471, true
  %mok471 = icmp eq i16 %m471, 0
  %ok471 = and i1 %rok471, %mok471
  call void @check(i1 %ok471, ptr @and_new_sgt_i16_name)
  store i16 32767, ptr @cell_i16
  %r472 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 1)
  %m472 = load i16, ptr @cell_i16
  %rok472 = icmp eq i1 %r472, true
  %mok472 = icmp eq i16 %m472, 1
  %ok472 = and i1 %rok472, %mok472
  call void @check(i1 %ok472, ptr @and_new_sgt_i16_name)
  store i16 32767, ptr @cell_i16
  %r473 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -1)
  %m473 = load i16, ptr @cell_i16
  %rok473 = icmp eq i1 %r473, true
  %mok473 = icmp eq i16 %m473, 32767
  %ok473 = and i1 %rok473, %mok473
  call void @check(i1 %ok473, ptr @and_new_sgt_i16_name)
  store i16 32767, ptr @cell_i16
  %r474 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -32768)
  %m474 = load i16, ptr @cell_i16
  %rok474 = icmp eq i1 %r474, true
  %mok474 = icmp eq i16 %m474, 0
  %ok474 = and i1 %rok474, %mok474
  call void @check(i1 %ok474, ptr @and_new_sgt_i16_name)
  store i16 32767, ptr @cell_i16
  %r475 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 3855)
  %m475 = load i16, ptr @cell_i16
  %rok475 = icmp eq i1 %r475, true
  %mok475 = icmp eq i16 %m475, 3855
  %ok475 = and i1 %rok475, %mok475
  call void @check(i1 %ok475, ptr @and_new_sgt_i16_name)
  store i16 23130, ptr @cell_i16
  %r476 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 0)
  %m476 = load i16, ptr @cell_i16
  %rok476 = icmp eq i1 %r476, true
  %mok476 = icmp eq i16 %m476, 0
  %ok476 = and i1 %rok476, %mok476
  call void @check(i1 %ok476, ptr @and_new_sgt_i16_name)
  store i16 23130, ptr @cell_i16
  %r477 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 1)
  %m477 = load i16, ptr @cell_i16
  %rok477 = icmp eq i1 %r477, true
  %mok477 = icmp eq i16 %m477, 0
  %ok477 = and i1 %rok477, %mok477
  call void @check(i1 %ok477, ptr @and_new_sgt_i16_name)
  store i16 23130, ptr @cell_i16
  %r478 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -1)
  %m478 = load i16, ptr @cell_i16
  %rok478 = icmp eq i1 %r478, true
  %mok478 = icmp eq i16 %m478, 23130
  %ok478 = and i1 %rok478, %mok478
  call void @check(i1 %ok478, ptr @and_new_sgt_i16_name)
  store i16 23130, ptr @cell_i16
  %r479 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 -32768)
  %m479 = load i16, ptr @cell_i16
  %rok479 = icmp eq i1 %r479, true
  %mok479 = icmp eq i16 %m479, 0
  %ok479 = and i1 %rok479, %mok479
  call void @check(i1 %ok479, ptr @and_new_sgt_i16_name)
  store i16 23130, ptr @cell_i16
  %r480 = call i1 @and_new_sgt_i16(ptr @cell_i16, i16 3855)
  %m480 = load i16, ptr @cell_i16
  %rok480 = icmp eq i1 %r480, true
  %mok480 = icmp eq i16 %m480, 2570
  %ok480 = and i1 %rok480, %mok480
  call void @check(i1 %ok480, ptr @and_new_sgt_i16_name)
  store i32 0, ptr @cell_i32
  %r481 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 0)
  %m481 = load i32, ptr @cell_i32
  %rok481 = icmp eq i1 %r481, true
  %mok481 = icmp eq i32 %m481, 0
  %ok481 = and i1 %rok481, %mok481
  call void @check(i1 %ok481, ptr @and_new_sge_i32_name)
  store i32 0, ptr @cell_i32
  %r482 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 1)
  %m482 = load i32, ptr @cell_i32
  %rok482 = icmp eq i1 %r482, true
  %mok482 = icmp eq i32 %m482, 0
  %ok482 = and i1 %rok482, %mok482
  call void @check(i1 %ok482, ptr @and_new_sge_i32_name)
  store i32 0, ptr @cell_i32
  %r483 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -1)
  %m483 = load i32, ptr @cell_i32
  %rok483 = icmp eq i1 %r483, true
  %mok483 = icmp eq i32 %m483, 0
  %ok483 = and i1 %rok483, %mok483
  call void @check(i1 %ok483, ptr @and_new_sge_i32_name)
  store i32 0, ptr @cell_i32
  %r484 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m484 = load i32, ptr @cell_i32
  %rok484 = icmp eq i1 %r484, true
  %mok484 = icmp eq i32 %m484, 0
  %ok484 = and i1 %rok484, %mok484
  call void @check(i1 %ok484, ptr @and_new_sge_i32_name)
  store i32 0, ptr @cell_i32
  %r485 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 252645135)
  %m485 = load i32, ptr @cell_i32
  %rok485 = icmp eq i1 %r485, true
  %mok485 = icmp eq i32 %m485, 0
  %ok485 = and i1 %rok485, %mok485
  call void @check(i1 %ok485, ptr @and_new_sge_i32_name)
  store i32 1, ptr @cell_i32
  %r486 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 0)
  %m486 = load i32, ptr @cell_i32
  %rok486 = icmp eq i1 %r486, true
  %mok486 = icmp eq i32 %m486, 0
  %ok486 = and i1 %rok486, %mok486
  call void @check(i1 %ok486, ptr @and_new_sge_i32_name)
  store i32 1, ptr @cell_i32
  %r487 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 1)
  %m487 = load i32, ptr @cell_i32
  %rok487 = icmp eq i1 %r487, true
  %mok487 = icmp eq i32 %m487, 1
  %ok487 = and i1 %rok487, %mok487
  call void @check(i1 %ok487, ptr @and_new_sge_i32_name)
  store i32 1, ptr @cell_i32
  %r488 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -1)
  %m488 = load i32, ptr @cell_i32
  %rok488 = icmp eq i1 %r488, true
  %mok488 = icmp eq i32 %m488, 1
  %ok488 = and i1 %rok488, %mok488
  call void @check(i1 %ok488, ptr @and_new_sge_i32_name)
  store i32 1, ptr @cell_i32
  %r489 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m489 = load i32, ptr @cell_i32
  %rok489 = icmp eq i1 %r489, true
  %mok489 = icmp eq i32 %m489, 0
  %ok489 = and i1 %rok489, %mok489
  call void @check(i1 %ok489, ptr @and_new_sge_i32_name)
  store i32 1, ptr @cell_i32
  %r490 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 252645135)
  %m490 = load i32, ptr @cell_i32
  %rok490 = icmp eq i1 %r490, true
  %mok490 = icmp eq i32 %m490, 1
  %ok490 = and i1 %rok490, %mok490
  call void @check(i1 %ok490, ptr @and_new_sge_i32_name)
  store i32 -1, ptr @cell_i32
  %r491 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 0)
  %m491 = load i32, ptr @cell_i32
  %rok491 = icmp eq i1 %r491, true
  %mok491 = icmp eq i32 %m491, 0
  %ok491 = and i1 %rok491, %mok491
  call void @check(i1 %ok491, ptr @and_new_sge_i32_name)
  store i32 -1, ptr @cell_i32
  %r492 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 1)
  %m492 = load i32, ptr @cell_i32
  %rok492 = icmp eq i1 %r492, true
  %mok492 = icmp eq i32 %m492, 1
  %ok492 = and i1 %rok492, %mok492
  call void @check(i1 %ok492, ptr @and_new_sge_i32_name)
  store i32 -1, ptr @cell_i32
  %r493 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -1)
  %m493 = load i32, ptr @cell_i32
  %rok493 = icmp eq i1 %r493, false
  %mok493 = icmp eq i32 %m493, -1
  %ok493 = and i1 %rok493, %mok493
  call void @check(i1 %ok493, ptr @and_new_sge_i32_name)
  store i32 -1, ptr @cell_i32
  %r494 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m494 = load i32, ptr @cell_i32
  %rok494 = icmp eq i1 %r494, false
  %mok494 = icmp eq i32 %m494, -2147483648
  %ok494 = and i1 %rok494, %mok494
  call void @check(i1 %ok494, ptr @and_new_sge_i32_name)
  store i32 -1, ptr @cell_i32
  %r495 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 252645135)
  %m495 = load i32, ptr @cell_i32
  %rok495 = icmp eq i1 %r495, true
  %mok495 = icmp eq i32 %m495, 252645135
  %ok495 = and i1 %rok495, %mok495
  call void @check(i1 %ok495, ptr @and_new_sge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r496 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 0)
  %m496 = load i32, ptr @cell_i32
  %rok496 = icmp eq i1 %r496, true
  %mok496 = icmp eq i32 %m496, 0
  %ok496 = and i1 %rok496, %mok496
  call void @check(i1 %ok496, ptr @and_new_sge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r497 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 1)
  %m497 = load i32, ptr @cell_i32
  %rok497 = icmp eq i1 %r497, true
  %mok497 = icmp eq i32 %m497, 0
  %ok497 = and i1 %rok497, %mok497
  call void @check(i1 %ok497, ptr @and_new_sge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r498 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -1)
  %m498 = load i32, ptr @cell_i32
  %rok498 = icmp eq i1 %r498, false
  %mok498 = icmp eq i32 %m498, -2147483648
  %ok498 = and i1 %rok498, %mok498
  call void @check(i1 %ok498, ptr @and_new_sge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r499 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m499 = load i32, ptr @cell_i32
  %rok499 = icmp eq i1 %r499, false
  %mok499 = icmp eq i32 %m499, -2147483648
  %ok499 = and i1 %rok499, %mok499
  call void @check(i1 %ok499, ptr @and_new_sge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r500 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 252645135)
  %m500 = load i32, ptr @cell_i32
  %rok500 = icmp eq i1 %r500, true
  %mok500 = icmp eq i32 %m500, 0
  %ok500 = and i1 %rok500, %mok500
  call void @check(i1 %ok500, ptr @and_new_sge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r501 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 0)
  %m501 = load i32, ptr @cell_i32
  %rok501 = icmp eq i1 %r501, true
  %mok501 = icmp eq i32 %m501, 0
  %ok501 = and i1 %rok501, %mok501
  call void @check(i1 %ok501, ptr @and_new_sge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r502 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 1)
  %m502 = load i32, ptr @cell_i32
  %rok502 = icmp eq i1 %r502, true
  %mok502 = icmp eq i32 %m502, 1
  %ok502 = and i1 %rok502, %mok502
  call void @check(i1 %ok502, ptr @and_new_sge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r503 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -1)
  %m503 = load i32, ptr @cell_i32
  %rok503 = icmp eq i1 %r503, true
  %mok503 = icmp eq i32 %m503, 2147483647
  %ok503 = and i1 %rok503, %mok503
  call void @check(i1 %ok503, ptr @and_new_sge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r504 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m504 = load i32, ptr @cell_i32
  %rok504 = icmp eq i1 %r504, true
  %mok504 = icmp eq i32 %m504, 0
  %ok504 = and i1 %rok504, %mok504
  call void @check(i1 %ok504, ptr @and_new_sge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r505 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 252645135)
  %m505 = load i32, ptr @cell_i32
  %rok505 = icmp eq i1 %r505, true
  %mok505 = icmp eq i32 %m505, 252645135
  %ok505 = and i1 %rok505, %mok505
  call void @check(i1 %ok505, ptr @and_new_sge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r506 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 0)
  %m506 = load i32, ptr @cell_i32
  %rok506 = icmp eq i1 %r506, true
  %mok506 = icmp eq i32 %m506, 0
  %ok506 = and i1 %rok506, %mok506
  call void @check(i1 %ok506, ptr @and_new_sge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r507 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 1)
  %m507 = load i32, ptr @cell_i32
  %rok507 = icmp eq i1 %r507, true
  %mok507 = icmp eq i32 %m507, 0
  %ok507 = and i1 %rok507, %mok507
  call void @check(i1 %ok507, ptr @and_new_sge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r508 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -1)
  %m508 = load i32, ptr @cell_i32
  %rok508 = icmp eq i1 %r508, true
  %mok508 = icmp eq i32 %m508, 1515870810
  %ok508 = and i1 %rok508, %mok508
  call void @check(i1 %ok508, ptr @and_new_sge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r509 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m509 = load i32, ptr @cell_i32
  %rok509 = icmp eq i1 %r509, true
  %mok509 = icmp eq i32 %m509, 0
  %ok509 = and i1 %rok509, %mok509
  call void @check(i1 %ok509, ptr @and_new_sge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r510 = call i1 @and_new_sge_i32(ptr @cell_i32, i32 252645135)
  %m510 = load i32, ptr @cell_i32
  %rok510 = icmp eq i1 %r510, true
  %mok510 = icmp eq i32 %m510, 168430090
  %ok510 = and i1 %rok510, %mok510
  call void @check(i1 %ok510, ptr @and_new_sge_i32_name)
  store i64 0, ptr @cell_i64
  %r511 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 0)
  %m511 = load i64, ptr @cell_i64
  %rok511 = icmp eq i1 %r511, false
  %mok511 = icmp eq i64 %m511, 0
  %ok511 = and i1 %rok511, %mok511
  call void @check(i1 %ok511, ptr @and_new_sle_i64_name)
  store i64 0, ptr @cell_i64
  %r512 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1)
  %m512 = load i64, ptr @cell_i64
  %rok512 = icmp eq i1 %r512, false
  %mok512 = icmp eq i64 %m512, 0
  %ok512 = and i1 %rok512, %mok512
  call void @check(i1 %ok512, ptr @and_new_sle_i64_name)
  store i64 0, ptr @cell_i64
  %r513 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -1)
  %m513 = load i64, ptr @cell_i64
  %rok513 = icmp eq i1 %r513, false
  %mok513 = icmp eq i64 %m513, 0
  %ok513 = and i1 %rok513, %mok513
  call void @check(i1 %ok513, ptr @and_new_sle_i64_name)
  store i64 0, ptr @cell_i64
  %r514 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m514 = load i64, ptr @cell_i64
  %rok514 = icmp eq i1 %r514, false
  %mok514 = icmp eq i64 %m514, 0
  %ok514 = and i1 %rok514, %mok514
  call void @check(i1 %ok514, ptr @and_new_sle_i64_name)
  store i64 0, ptr @cell_i64
  %r515 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1085102592571150095)
  %m515 = load i64, ptr @cell_i64
  %rok515 = icmp eq i1 %r515, false
  %mok515 = icmp eq i64 %m515, 0
  %ok515 = and i1 %rok515, %mok515
  call void @check(i1 %ok515, ptr @and_new_sle_i64_name)
  store i64 1, ptr @cell_i64
  %r516 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 0)
  %m516 = load i64, ptr @cell_i64
  %rok516 = icmp eq i1 %r516, false
  %mok516 = icmp eq i64 %m516, 0
  %ok516 = and i1 %rok516, %mok516
  call void @check(i1 %ok516, ptr @and_new_sle_i64_name)
  store i64 1, ptr @cell_i64
  %r517 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1)
  %m517 = load i64, ptr @cell_i64
  %rok517 = icmp eq i1 %r517, false
  %mok517 = icmp eq i64 %m517, 1
  %ok517 = and i1 %rok517, %mok517
  call void @check(i1 %ok517, ptr @and_new_sle_i64_name)
  store i64 1, ptr @cell_i64
  %r518 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -1)
  %m518 = load i64, ptr @cell_i64
  %rok518 = icmp eq i1 %r518, false
  %mok518 = icmp eq i64 %m518, 1
  %ok518 = and i1 %rok518, %mok518
  call void @check(i1 %ok518, ptr @and_new_sle_i64_name)
  store i64 1, ptr @cell_i64
  %r519 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m519 = load i64, ptr @cell_i64
  %rok519 = icmp eq i1 %r519, false
  %mok519 = icmp eq i64 %m519, 0
  %ok519 = and i1 %rok519, %mok519
  call void @check(i1 %ok519, ptr @and_new_sle_i64_name)
  store i64 1, ptr @cell_i64
  %r520 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1085102592571150095)
  %m520 = load i64, ptr @cell_i64
  %rok520 = icmp eq i1 %r520, false
  %mok520 = icmp eq i64 %m520, 1
  %ok520 = and i1 %rok520, %mok520
  call void @check(i1 %ok520, ptr @and_new_sle_i64_name)
  store i64 -1, ptr @cell_i64
  %r521 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 0)
  %m521 = load i64, ptr @cell_i64
  %rok521 = icmp eq i1 %r521, false
  %mok521 = icmp eq i64 %m521, 0
  %ok521 = and i1 %rok521, %mok521
  call void @check(i1 %ok521, ptr @and_new_sle_i64_name)
  store i64 -1, ptr @cell_i64
  %r522 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1)
  %m522 = load i64, ptr @cell_i64
  %rok522 = icmp eq i1 %r522, false
  %mok522 = icmp eq i64 %m522, 1
  %ok522 = and i1 %rok522, %mok522
  call void @check(i1 %ok522, ptr @and_new_sle_i64_name)
  store i64 -1, ptr @cell_i64
  %r523 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -1)
  %m523 = load i64, ptr @cell_i64
  %rok523 = icmp eq i1 %r523, true
  %mok523 = icmp eq i64 %m523, -1
  %ok523 = and i1 %rok523, %mok523
  call void @check(i1 %ok523, ptr @and_new_sle_i64_name)
  store i64 -1, ptr @cell_i64
  %r524 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m524 = load i64, ptr @cell_i64
  %rok524 = icmp eq i1 %r524, true
  %mok524 = icmp eq i64 %m524, -9223372036854775808
  %ok524 = and i1 %rok524, %mok524
  call void @check(i1 %ok524, ptr @and_new_sle_i64_name)
  store i64 -1, ptr @cell_i64
  %r525 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1085102592571150095)
  %m525 = load i64, ptr @cell_i64
  %rok525 = icmp eq i1 %r525, false
  %mok525 = icmp eq i64 %m525, 1085102592571150095
  %ok525 = and i1 %rok525, %mok525
  call void @check(i1 %ok525, ptr @and_new_sle_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r526 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 0)
  %m526 = load i64, ptr @cell_i64
  %rok526 = icmp eq i1 %r526, false
  %mok526 = icmp eq i64 %m526, 0
  %ok526 = and i1 %rok526, %mok526
  call void @check(i1 %ok526, ptr @and_new_sle_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r527 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1)
  %m527 = load i64, ptr @cell_i64
  %rok527 = icmp eq i1 %r527, false
  %mok527 = icmp eq i64 %m527, 0
  %ok527 = and i1 %rok527, %mok527
  call void @check(i1 %ok527, ptr @and_new_sle_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r528 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -1)
  %m528 = load i64, ptr @cell_i64
  %rok528 = icmp eq i1 %r528, true
  %mok528 = icmp eq i64 %m528, -9223372036854775808
  %ok528 = and i1 %rok528, %mok528
  call void @check(i1 %ok528, ptr @and_new_sle_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r529 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m529 = load i64, ptr @cell_i64
  %rok529 = icmp eq i1 %r529, true
  %mok529 = icmp eq i64 %m529, -9223372036854775808
  %ok529 = and i1 %rok529, %mok529
  call void @check(i1 %ok529, ptr @and_new_sle_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r530 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1085102592571150095)
  %m530 = load i64, ptr @cell_i64
  %rok530 = icmp eq i1 %r530, false
  %mok530 = icmp eq i64 %m530, 0
  %ok530 = and i1 %rok530, %mok530
  call void @check(i1 %ok530, ptr @and_new_sle_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r531 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 0)
  %m531 = load i64, ptr @cell_i64
  %rok531 = icmp eq i1 %r531, false
  %mok531 = icmp eq i64 %m531, 0
  %ok531 = and i1 %rok531, %mok531
  call void @check(i1 %ok531, ptr @and_new_sle_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r532 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1)
  %m532 = load i64, ptr @cell_i64
  %rok532 = icmp eq i1 %r532, false
  %mok532 = icmp eq i64 %m532, 1
  %ok532 = and i1 %rok532, %mok532
  call void @check(i1 %ok532, ptr @and_new_sle_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r533 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -1)
  %m533 = load i64, ptr @cell_i64
  %rok533 = icmp eq i1 %r533, false
  %mok533 = icmp eq i64 %m533, 9223372036854775807
  %ok533 = and i1 %rok533, %mok533
  call void @check(i1 %ok533, ptr @and_new_sle_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r534 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m534 = load i64, ptr @cell_i64
  %rok534 = icmp eq i1 %r534, false
  %mok534 = icmp eq i64 %m534, 0
  %ok534 = and i1 %rok534, %mok534
  call void @check(i1 %ok534, ptr @and_new_sle_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r535 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1085102592571150095)
  %m535 = load i64, ptr @cell_i64
  %rok535 = icmp eq i1 %r535, false
  %mok535 = icmp eq i64 %m535, 1085102592571150095
  %ok535 = and i1 %rok535, %mok535
  call void @check(i1 %ok535, ptr @and_new_sle_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r536 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 0)
  %m536 = load i64, ptr @cell_i64
  %rok536 = icmp eq i1 %r536, false
  %mok536 = icmp eq i64 %m536, 0
  %ok536 = and i1 %rok536, %mok536
  call void @check(i1 %ok536, ptr @and_new_sle_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r537 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1)
  %m537 = load i64, ptr @cell_i64
  %rok537 = icmp eq i1 %r537, false
  %mok537 = icmp eq i64 %m537, 0
  %ok537 = and i1 %rok537, %mok537
  call void @check(i1 %ok537, ptr @and_new_sle_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r538 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -1)
  %m538 = load i64, ptr @cell_i64
  %rok538 = icmp eq i1 %r538, false
  %mok538 = icmp eq i64 %m538, 6510615555426900570
  %ok538 = and i1 %rok538, %mok538
  call void @check(i1 %ok538, ptr @and_new_sle_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r539 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m539 = load i64, ptr @cell_i64
  %rok539 = icmp eq i1 %r539, false
  %mok539 = icmp eq i64 %m539, 0
  %ok539 = and i1 %rok539, %mok539
  call void @check(i1 %ok539, ptr @and_new_sle_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r540 = call i1 @and_new_sle_i64(ptr @cell_i64, i64 1085102592571150095)
  %m540 = load i64, ptr @cell_i64
  %rok540 = icmp eq i1 %r540, false
  %mok540 = icmp eq i64 %m540, 723401728380766730
  %ok540 = and i1 %rok540, %mok540
  call void @check(i1 %ok540, ptr @and_new_sle_i64_name)
  store i64 0, ptr @cell_i64
  %r541 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 0)
  %m541 = load i64, ptr @cell_i64
  %rok541 = icmp eq i1 %r541, true
  %mok541 = icmp eq i64 %m541, 0
  %ok541 = and i1 %rok541, %mok541
  call void @check(i1 %ok541, ptr @or_new_eq_i64_name)
  store i64 0, ptr @cell_i64
  %r542 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1)
  %m542 = load i64, ptr @cell_i64
  %rok542 = icmp eq i1 %r542, false
  %mok542 = icmp eq i64 %m542, 1
  %ok542 = and i1 %rok542, %mok542
  call void @check(i1 %ok542, ptr @or_new_eq_i64_name)
  store i64 0, ptr @cell_i64
  %r543 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -1)
  %m543 = load i64, ptr @cell_i64
  %rok543 = icmp eq i1 %r543, false
  %mok543 = icmp eq i64 %m543, -1
  %ok543 = and i1 %rok543, %mok543
  call void @check(i1 %ok543, ptr @or_new_eq_i64_name)
  store i64 0, ptr @cell_i64
  %r544 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m544 = load i64, ptr @cell_i64
  %rok544 = icmp eq i1 %r544, false
  %mok544 = icmp eq i64 %m544, -9223372036854775808
  %ok544 = and i1 %rok544, %mok544
  call void @check(i1 %ok544, ptr @or_new_eq_i64_name)
  store i64 0, ptr @cell_i64
  %r545 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m545 = load i64, ptr @cell_i64
  %rok545 = icmp eq i1 %r545, false
  %mok545 = icmp eq i64 %m545, 1085102592571150095
  %ok545 = and i1 %rok545, %mok545
  call void @check(i1 %ok545, ptr @or_new_eq_i64_name)
  store i64 1, ptr @cell_i64
  %r546 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 0)
  %m546 = load i64, ptr @cell_i64
  %rok546 = icmp eq i1 %r546, false
  %mok546 = icmp eq i64 %m546, 1
  %ok546 = and i1 %rok546, %mok546
  call void @check(i1 %ok546, ptr @or_new_eq_i64_name)
  store i64 1, ptr @cell_i64
  %r547 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1)
  %m547 = load i64, ptr @cell_i64
  %rok547 = icmp eq i1 %r547, false
  %mok547 = icmp eq i64 %m547, 1
  %ok547 = and i1 %rok547, %mok547
  call void @check(i1 %ok547, ptr @or_new_eq_i64_name)
  store i64 1, ptr @cell_i64
  %r548 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -1)
  %m548 = load i64, ptr @cell_i64
  %rok548 = icmp eq i1 %r548, false
  %mok548 = icmp eq i64 %m548, -1
  %ok548 = and i1 %rok548, %mok548
  call void @check(i1 %ok548, ptr @or_new_eq_i64_name)
  store i64 1, ptr @cell_i64
  %r549 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m549 = load i64, ptr @cell_i64
  %rok549 = icmp eq i1 %r549, false
  %mok549 = icmp eq i64 %m549, -9223372036854775807
  %ok549 = and i1 %rok549, %mok549
  call void @check(i1 %ok549, ptr @or_new_eq_i64_name)
  store i64 1, ptr @cell_i64
  %r550 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m550 = load i64, ptr @cell_i64
  %rok550 = icmp eq i1 %r550, false
  %mok550 = icmp eq i64 %m550, 1085102592571150095
  %ok550 = and i1 %rok550, %mok550
  call void @check(i1 %ok550, ptr @or_new_eq_i64_name)
  store i64 -1, ptr @cell_i64
  %r551 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 0)
  %m551 = load i64, ptr @cell_i64
  %rok551 = icmp eq i1 %r551, false
  %mok551 = icmp eq i64 %m551, -1
  %ok551 = and i1 %rok551, %mok551
  call void @check(i1 %ok551, ptr @or_new_eq_i64_name)
  store i64 -1, ptr @cell_i64
  %r552 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1)
  %m552 = load i64, ptr @cell_i64
  %rok552 = icmp eq i1 %r552, false
  %mok552 = icmp eq i64 %m552, -1
  %ok552 = and i1 %rok552, %mok552
  call void @check(i1 %ok552, ptr @or_new_eq_i64_name)
  store i64 -1, ptr @cell_i64
  %r553 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -1)
  %m553 = load i64, ptr @cell_i64
  %rok553 = icmp eq i1 %r553, false
  %mok553 = icmp eq i64 %m553, -1
  %ok553 = and i1 %rok553, %mok553
  call void @check(i1 %ok553, ptr @or_new_eq_i64_name)
  store i64 -1, ptr @cell_i64
  %r554 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m554 = load i64, ptr @cell_i64
  %rok554 = icmp eq i1 %r554, false
  %mok554 = icmp eq i64 %m554, -1
  %ok554 = and i1 %rok554, %mok554
  call void @check(i1 %ok554, ptr @or_new_eq_i64_name)
  store i64 -1, ptr @cell_i64
  %r555 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m555 = load i64, ptr @cell_i64
  %rok555 = icmp eq i1 %r555, false
  %mok555 = icmp eq i64 %m555, -1
  %ok555 = and i1 %rok555, %mok555
  call void @check(i1 %ok555, ptr @or_new_eq_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r556 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 0)
  %m556 = load i64, ptr @cell_i64
  %rok556 = icmp eq i1 %r556, false
  %mok556 = icmp eq i64 %m556, -9223372036854775808
  %ok556 = and i1 %rok556, %mok556
  call void @check(i1 %ok556, ptr @or_new_eq_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r557 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1)
  %m557 = load i64, ptr @cell_i64
  %rok557 = icmp eq i1 %r557, false
  %mok557 = icmp eq i64 %m557, -9223372036854775807
  %ok557 = and i1 %rok557, %mok557
  call void @check(i1 %ok557, ptr @or_new_eq_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r558 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -1)
  %m558 = load i64, ptr @cell_i64
  %rok558 = icmp eq i1 %r558, false
  %mok558 = icmp eq i64 %m558, -1
  %ok558 = and i1 %rok558, %mok558
  call void @check(i1 %ok558, ptr @or_new_eq_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r559 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m559 = load i64, ptr @cell_i64
  %rok559 = icmp eq i1 %r559, false
  %mok559 = icmp eq i64 %m559, -9223372036854775808
  %ok559 = and i1 %rok559, %mok559
  call void @check(i1 %ok559, ptr @or_new_eq_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r560 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m560 = load i64, ptr @cell_i64
  %rok560 = icmp eq i1 %r560, false
  %mok560 = icmp eq i64 %m560, -8138269444283625713
  %ok560 = and i1 %rok560, %mok560
  call void @check(i1 %ok560, ptr @or_new_eq_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r561 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 0)
  %m561 = load i64, ptr @cell_i64
  %rok561 = icmp eq i1 %r561, false
  %mok561 = icmp eq i64 %m561, 9223372036854775807
  %ok561 = and i1 %rok561, %mok561
  call void @check(i1 %ok561, ptr @or_new_eq_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r562 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1)
  %m562 = load i64, ptr @cell_i64
  %rok562 = icmp eq i1 %r562, false
  %mok562 = icmp eq i64 %m562, 9223372036854775807
  %ok562 = and i1 %rok562, %mok562
  call void @check(i1 %ok562, ptr @or_new_eq_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r563 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -1)
  %m563 = load i64, ptr @cell_i64
  %rok563 = icmp eq i1 %r563, false
  %mok563 = icmp eq i64 %m563, -1
  %ok563 = and i1 %rok563, %mok563
  call void @check(i1 %ok563, ptr @or_new_eq_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r564 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m564 = load i64, ptr @cell_i64
  %rok564 = icmp eq i1 %r564, false
  %mok564 = icmp eq i64 %m564, -1
  %ok564 = and i1 %rok564, %mok564
  call void @check(i1 %ok564, ptr @or_new_eq_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r565 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m565 = load i64, ptr @cell_i64
  %rok565 = icmp eq i1 %r565, false
  %mok565 = icmp eq i64 %m565, 9223372036854775807
  %ok565 = and i1 %rok565, %mok565
  call void @check(i1 %ok565, ptr @or_new_eq_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r566 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 0)
  %m566 = load i64, ptr @cell_i64
  %rok566 = icmp eq i1 %r566, false
  %mok566 = icmp eq i64 %m566, 6510615555426900570
  %ok566 = and i1 %rok566, %mok566
  call void @check(i1 %ok566, ptr @or_new_eq_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r567 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1)
  %m567 = load i64, ptr @cell_i64
  %rok567 = icmp eq i1 %r567, false
  %mok567 = icmp eq i64 %m567, 6510615555426900571
  %ok567 = and i1 %rok567, %mok567
  call void @check(i1 %ok567, ptr @or_new_eq_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r568 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -1)
  %m568 = load i64, ptr @cell_i64
  %rok568 = icmp eq i1 %r568, false
  %mok568 = icmp eq i64 %m568, -1
  %ok568 = and i1 %rok568, %mok568
  call void @check(i1 %ok568, ptr @or_new_eq_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r569 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m569 = load i64, ptr @cell_i64
  %rok569 = icmp eq i1 %r569, false
  %mok569 = icmp eq i64 %m569, -2712756481427875238
  %ok569 = and i1 %rok569, %mok569
  call void @check(i1 %ok569, ptr @or_new_eq_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r570 = call i1 @or_new_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m570 = load i64, ptr @cell_i64
  %rok570 = icmp eq i1 %r570, false
  %mok570 = icmp eq i64 %m570, 6872316419617283935
  %ok570 = and i1 %rok570, %mok570
  call void @check(i1 %ok570, ptr @or_new_eq_i64_name)
  store i8 0, ptr @cell_i8
  %r571 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 0)
  %m571 = load i8, ptr @cell_i8
  %rok571 = icmp eq i1 %r571, false
  %mok571 = icmp eq i8 %m571, 0
  %ok571 = and i1 %rok571, %mok571
  call void @check(i1 %ok571, ptr @or_new_ne_i8_name)
  store i8 0, ptr @cell_i8
  %r572 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 1)
  %m572 = load i8, ptr @cell_i8
  %rok572 = icmp eq i1 %r572, true
  %mok572 = icmp eq i8 %m572, 1
  %ok572 = and i1 %rok572, %mok572
  call void @check(i1 %ok572, ptr @or_new_ne_i8_name)
  store i8 0, ptr @cell_i8
  %r573 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -1)
  %m573 = load i8, ptr @cell_i8
  %rok573 = icmp eq i1 %r573, true
  %mok573 = icmp eq i8 %m573, -1
  %ok573 = and i1 %rok573, %mok573
  call void @check(i1 %ok573, ptr @or_new_ne_i8_name)
  store i8 0, ptr @cell_i8
  %r574 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -128)
  %m574 = load i8, ptr @cell_i8
  %rok574 = icmp eq i1 %r574, true
  %mok574 = icmp eq i8 %m574, -128
  %ok574 = and i1 %rok574, %mok574
  call void @check(i1 %ok574, ptr @or_new_ne_i8_name)
  store i8 0, ptr @cell_i8
  %r575 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 15)
  %m575 = load i8, ptr @cell_i8
  %rok575 = icmp eq i1 %r575, true
  %mok575 = icmp eq i8 %m575, 15
  %ok575 = and i1 %rok575, %mok575
  call void @check(i1 %ok575, ptr @or_new_ne_i8_name)
  store i8 1, ptr @cell_i8
  %r576 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 0)
  %m576 = load i8, ptr @cell_i8
  %rok576 = icmp eq i1 %r576, true
  %mok576 = icmp eq i8 %m576, 1
  %ok576 = and i1 %rok576, %mok576
  call void @check(i1 %ok576, ptr @or_new_ne_i8_name)
  store i8 1, ptr @cell_i8
  %r577 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 1)
  %m577 = load i8, ptr @cell_i8
  %rok577 = icmp eq i1 %r577, true
  %mok577 = icmp eq i8 %m577, 1
  %ok577 = and i1 %rok577, %mok577
  call void @check(i1 %ok577, ptr @or_new_ne_i8_name)
  store i8 1, ptr @cell_i8
  %r578 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -1)
  %m578 = load i8, ptr @cell_i8
  %rok578 = icmp eq i1 %r578, true
  %mok578 = icmp eq i8 %m578, -1
  %ok578 = and i1 %rok578, %mok578
  call void @check(i1 %ok578, ptr @or_new_ne_i8_name)
  store i8 1, ptr @cell_i8
  %r579 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -128)
  %m579 = load i8, ptr @cell_i8
  %rok579 = icmp eq i1 %r579, true
  %mok579 = icmp eq i8 %m579, -127
  %ok579 = and i1 %rok579, %mok579
  call void @check(i1 %ok579, ptr @or_new_ne_i8_name)
  store i8 1, ptr @cell_i8
  %r580 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 15)
  %m580 = load i8, ptr @cell_i8
  %rok580 = icmp eq i1 %r580, true
  %mok580 = icmp eq i8 %m580, 15
  %ok580 = and i1 %rok580, %mok580
  call void @check(i1 %ok580, ptr @or_new_ne_i8_name)
  store i8 -1, ptr @cell_i8
  %r581 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 0)
  %m581 = load i8, ptr @cell_i8
  %rok581 = icmp eq i1 %r581, true
  %mok581 = icmp eq i8 %m581, -1
  %ok581 = and i1 %rok581, %mok581
  call void @check(i1 %ok581, ptr @or_new_ne_i8_name)
  store i8 -1, ptr @cell_i8
  %r582 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 1)
  %m582 = load i8, ptr @cell_i8
  %rok582 = icmp eq i1 %r582, true
  %mok582 = icmp eq i8 %m582, -1
  %ok582 = and i1 %rok582, %mok582
  call void @check(i1 %ok582, ptr @or_new_ne_i8_name)
  store i8 -1, ptr @cell_i8
  %r583 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -1)
  %m583 = load i8, ptr @cell_i8
  %rok583 = icmp eq i1 %r583, true
  %mok583 = icmp eq i8 %m583, -1
  %ok583 = and i1 %rok583, %mok583
  call void @check(i1 %ok583, ptr @or_new_ne_i8_name)
  store i8 -1, ptr @cell_i8
  %r584 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -128)
  %m584 = load i8, ptr @cell_i8
  %rok584 = icmp eq i1 %r584, true
  %mok584 = icmp eq i8 %m584, -1
  %ok584 = and i1 %rok584, %mok584
  call void @check(i1 %ok584, ptr @or_new_ne_i8_name)
  store i8 -1, ptr @cell_i8
  %r585 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 15)
  %m585 = load i8, ptr @cell_i8
  %rok585 = icmp eq i1 %r585, true
  %mok585 = icmp eq i8 %m585, -1
  %ok585 = and i1 %rok585, %mok585
  call void @check(i1 %ok585, ptr @or_new_ne_i8_name)
  store i8 -128, ptr @cell_i8
  %r586 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 0)
  %m586 = load i8, ptr @cell_i8
  %rok586 = icmp eq i1 %r586, true
  %mok586 = icmp eq i8 %m586, -128
  %ok586 = and i1 %rok586, %mok586
  call void @check(i1 %ok586, ptr @or_new_ne_i8_name)
  store i8 -128, ptr @cell_i8
  %r587 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 1)
  %m587 = load i8, ptr @cell_i8
  %rok587 = icmp eq i1 %r587, true
  %mok587 = icmp eq i8 %m587, -127
  %ok587 = and i1 %rok587, %mok587
  call void @check(i1 %ok587, ptr @or_new_ne_i8_name)
  store i8 -128, ptr @cell_i8
  %r588 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -1)
  %m588 = load i8, ptr @cell_i8
  %rok588 = icmp eq i1 %r588, true
  %mok588 = icmp eq i8 %m588, -1
  %ok588 = and i1 %rok588, %mok588
  call void @check(i1 %ok588, ptr @or_new_ne_i8_name)
  store i8 -128, ptr @cell_i8
  %r589 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -128)
  %m589 = load i8, ptr @cell_i8
  %rok589 = icmp eq i1 %r589, true
  %mok589 = icmp eq i8 %m589, -128
  %ok589 = and i1 %rok589, %mok589
  call void @check(i1 %ok589, ptr @or_new_ne_i8_name)
  store i8 -128, ptr @cell_i8
  %r590 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 15)
  %m590 = load i8, ptr @cell_i8
  %rok590 = icmp eq i1 %r590, true
  %mok590 = icmp eq i8 %m590, -113
  %ok590 = and i1 %rok590, %mok590
  call void @check(i1 %ok590, ptr @or_new_ne_i8_name)
  store i8 127, ptr @cell_i8
  %r591 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 0)
  %m591 = load i8, ptr @cell_i8
  %rok591 = icmp eq i1 %r591, true
  %mok591 = icmp eq i8 %m591, 127
  %ok591 = and i1 %rok591, %mok591
  call void @check(i1 %ok591, ptr @or_new_ne_i8_name)
  store i8 127, ptr @cell_i8
  %r592 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 1)
  %m592 = load i8, ptr @cell_i8
  %rok592 = icmp eq i1 %r592, true
  %mok592 = icmp eq i8 %m592, 127
  %ok592 = and i1 %rok592, %mok592
  call void @check(i1 %ok592, ptr @or_new_ne_i8_name)
  store i8 127, ptr @cell_i8
  %r593 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -1)
  %m593 = load i8, ptr @cell_i8
  %rok593 = icmp eq i1 %r593, true
  %mok593 = icmp eq i8 %m593, -1
  %ok593 = and i1 %rok593, %mok593
  call void @check(i1 %ok593, ptr @or_new_ne_i8_name)
  store i8 127, ptr @cell_i8
  %r594 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -128)
  %m594 = load i8, ptr @cell_i8
  %rok594 = icmp eq i1 %r594, true
  %mok594 = icmp eq i8 %m594, -1
  %ok594 = and i1 %rok594, %mok594
  call void @check(i1 %ok594, ptr @or_new_ne_i8_name)
  store i8 127, ptr @cell_i8
  %r595 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 15)
  %m595 = load i8, ptr @cell_i8
  %rok595 = icmp eq i1 %r595, true
  %mok595 = icmp eq i8 %m595, 127
  %ok595 = and i1 %rok595, %mok595
  call void @check(i1 %ok595, ptr @or_new_ne_i8_name)
  store i8 90, ptr @cell_i8
  %r596 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 0)
  %m596 = load i8, ptr @cell_i8
  %rok596 = icmp eq i1 %r596, true
  %mok596 = icmp eq i8 %m596, 90
  %ok596 = and i1 %rok596, %mok596
  call void @check(i1 %ok596, ptr @or_new_ne_i8_name)
  store i8 90, ptr @cell_i8
  %r597 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 1)
  %m597 = load i8, ptr @cell_i8
  %rok597 = icmp eq i1 %r597, true
  %mok597 = icmp eq i8 %m597, 91
  %ok597 = and i1 %rok597, %mok597
  call void @check(i1 %ok597, ptr @or_new_ne_i8_name)
  store i8 90, ptr @cell_i8
  %r598 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -1)
  %m598 = load i8, ptr @cell_i8
  %rok598 = icmp eq i1 %r598, true
  %mok598 = icmp eq i8 %m598, -1
  %ok598 = and i1 %rok598, %mok598
  call void @check(i1 %ok598, ptr @or_new_ne_i8_name)
  store i8 90, ptr @cell_i8
  %r599 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 -128)
  %m599 = load i8, ptr @cell_i8
  %rok599 = icmp eq i1 %r599, true
  %mok599 = icmp eq i8 %m599, -38
  %ok599 = and i1 %rok599, %mok599
  call void @check(i1 %ok599, ptr @or_new_ne_i8_name)
  store i8 90, ptr @cell_i8
  %r600 = call i1 @or_new_ne_i8(ptr @cell_i8, i8 15)
  %m600 = load i8, ptr @cell_i8
  %rok600 = icmp eq i1 %r600, true
  %mok600 = icmp eq i8 %m600, 95
  %ok600 = and i1 %rok600, %mok600
  call void @check(i1 %ok600, ptr @or_new_ne_i8_name)
  store i16 0, ptr @cell_i16
  %r601 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 0)
  %m601 = load i16, ptr @cell_i16
  %rok601 = icmp eq i1 %r601, false
  %mok601 = icmp eq i16 %m601, 0
  %ok601 = and i1 %rok601, %mok601
  call void @check(i1 %ok601, ptr @or_new_slt_i16_name)
  store i16 0, ptr @cell_i16
  %r602 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 1)
  %m602 = load i16, ptr @cell_i16
  %rok602 = icmp eq i1 %r602, false
  %mok602 = icmp eq i16 %m602, 1
  %ok602 = and i1 %rok602, %mok602
  call void @check(i1 %ok602, ptr @or_new_slt_i16_name)
  store i16 0, ptr @cell_i16
  %r603 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -1)
  %m603 = load i16, ptr @cell_i16
  %rok603 = icmp eq i1 %r603, true
  %mok603 = icmp eq i16 %m603, -1
  %ok603 = and i1 %rok603, %mok603
  call void @check(i1 %ok603, ptr @or_new_slt_i16_name)
  store i16 0, ptr @cell_i16
  %r604 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -32768)
  %m604 = load i16, ptr @cell_i16
  %rok604 = icmp eq i1 %r604, true
  %mok604 = icmp eq i16 %m604, -32768
  %ok604 = and i1 %rok604, %mok604
  call void @check(i1 %ok604, ptr @or_new_slt_i16_name)
  store i16 0, ptr @cell_i16
  %r605 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 3855)
  %m605 = load i16, ptr @cell_i16
  %rok605 = icmp eq i1 %r605, false
  %mok605 = icmp eq i16 %m605, 3855
  %ok605 = and i1 %rok605, %mok605
  call void @check(i1 %ok605, ptr @or_new_slt_i16_name)
  store i16 1, ptr @cell_i16
  %r606 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 0)
  %m606 = load i16, ptr @cell_i16
  %rok606 = icmp eq i1 %r606, false
  %mok606 = icmp eq i16 %m606, 1
  %ok606 = and i1 %rok606, %mok606
  call void @check(i1 %ok606, ptr @or_new_slt_i16_name)
  store i16 1, ptr @cell_i16
  %r607 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 1)
  %m607 = load i16, ptr @cell_i16
  %rok607 = icmp eq i1 %r607, false
  %mok607 = icmp eq i16 %m607, 1
  %ok607 = and i1 %rok607, %mok607
  call void @check(i1 %ok607, ptr @or_new_slt_i16_name)
  store i16 1, ptr @cell_i16
  %r608 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -1)
  %m608 = load i16, ptr @cell_i16
  %rok608 = icmp eq i1 %r608, true
  %mok608 = icmp eq i16 %m608, -1
  %ok608 = and i1 %rok608, %mok608
  call void @check(i1 %ok608, ptr @or_new_slt_i16_name)
  store i16 1, ptr @cell_i16
  %r609 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -32768)
  %m609 = load i16, ptr @cell_i16
  %rok609 = icmp eq i1 %r609, true
  %mok609 = icmp eq i16 %m609, -32767
  %ok609 = and i1 %rok609, %mok609
  call void @check(i1 %ok609, ptr @or_new_slt_i16_name)
  store i16 1, ptr @cell_i16
  %r610 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 3855)
  %m610 = load i16, ptr @cell_i16
  %rok610 = icmp eq i1 %r610, false
  %mok610 = icmp eq i16 %m610, 3855
  %ok610 = and i1 %rok610, %mok610
  call void @check(i1 %ok610, ptr @or_new_slt_i16_name)
  store i16 -1, ptr @cell_i16
  %r611 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 0)
  %m611 = load i16, ptr @cell_i16
  %rok611 = icmp eq i1 %r611, true
  %mok611 = icmp eq i16 %m611, -1
  %ok611 = and i1 %rok611, %mok611
  call void @check(i1 %ok611, ptr @or_new_slt_i16_name)
  store i16 -1, ptr @cell_i16
  %r612 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 1)
  %m612 = load i16, ptr @cell_i16
  %rok612 = icmp eq i1 %r612, true
  %mok612 = icmp eq i16 %m612, -1
  %ok612 = and i1 %rok612, %mok612
  call void @check(i1 %ok612, ptr @or_new_slt_i16_name)
  store i16 -1, ptr @cell_i16
  %r613 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -1)
  %m613 = load i16, ptr @cell_i16
  %rok613 = icmp eq i1 %r613, true
  %mok613 = icmp eq i16 %m613, -1
  %ok613 = and i1 %rok613, %mok613
  call void @check(i1 %ok613, ptr @or_new_slt_i16_name)
  store i16 -1, ptr @cell_i16
  %r614 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -32768)
  %m614 = load i16, ptr @cell_i16
  %rok614 = icmp eq i1 %r614, true
  %mok614 = icmp eq i16 %m614, -1
  %ok614 = and i1 %rok614, %mok614
  call void @check(i1 %ok614, ptr @or_new_slt_i16_name)
  store i16 -1, ptr @cell_i16
  %r615 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 3855)
  %m615 = load i16, ptr @cell_i16
  %rok615 = icmp eq i1 %r615, true
  %mok615 = icmp eq i16 %m615, -1
  %ok615 = and i1 %rok615, %mok615
  call void @check(i1 %ok615, ptr @or_new_slt_i16_name)
  store i16 -32768, ptr @cell_i16
  %r616 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 0)
  %m616 = load i16, ptr @cell_i16
  %rok616 = icmp eq i1 %r616, true
  %mok616 = icmp eq i16 %m616, -32768
  %ok616 = and i1 %rok616, %mok616
  call void @check(i1 %ok616, ptr @or_new_slt_i16_name)
  store i16 -32768, ptr @cell_i16
  %r617 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 1)
  %m617 = load i16, ptr @cell_i16
  %rok617 = icmp eq i1 %r617, true
  %mok617 = icmp eq i16 %m617, -32767
  %ok617 = and i1 %rok617, %mok617
  call void @check(i1 %ok617, ptr @or_new_slt_i16_name)
  store i16 -32768, ptr @cell_i16
  %r618 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -1)
  %m618 = load i16, ptr @cell_i16
  %rok618 = icmp eq i1 %r618, true
  %mok618 = icmp eq i16 %m618, -1
  %ok618 = and i1 %rok618, %mok618
  call void @check(i1 %ok618, ptr @or_new_slt_i16_name)
  store i16 -32768, ptr @cell_i16
  %r619 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -32768)
  %m619 = load i16, ptr @cell_i16
  %rok619 = icmp eq i1 %r619, true
  %mok619 = icmp eq i16 %m619, -32768
  %ok619 = and i1 %rok619, %mok619
  call void @check(i1 %ok619, ptr @or_new_slt_i16_name)
  store i16 -32768, ptr @cell_i16
  %r620 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 3855)
  %m620 = load i16, ptr @cell_i16
  %rok620 = icmp eq i1 %r620, true
  %mok620 = icmp eq i16 %m620, -28913
  %ok620 = and i1 %rok620, %mok620
  call void @check(i1 %ok620, ptr @or_new_slt_i16_name)
  store i16 32767, ptr @cell_i16
  %r621 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 0)
  %m621 = load i16, ptr @cell_i16
  %rok621 = icmp eq i1 %r621, false
  %mok621 = icmp eq i16 %m621, 32767
  %ok621 = and i1 %rok621, %mok621
  call void @check(i1 %ok621, ptr @or_new_slt_i16_name)
  store i16 32767, ptr @cell_i16
  %r622 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 1)
  %m622 = load i16, ptr @cell_i16
  %rok622 = icmp eq i1 %r622, false
  %mok622 = icmp eq i16 %m622, 32767
  %ok622 = and i1 %rok622, %mok622
  call void @check(i1 %ok622, ptr @or_new_slt_i16_name)
  store i16 32767, ptr @cell_i16
  %r623 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -1)
  %m623 = load i16, ptr @cell_i16
  %rok623 = icmp eq i1 %r623, true
  %mok623 = icmp eq i16 %m623, -1
  %ok623 = and i1 %rok623, %mok623
  call void @check(i1 %ok623, ptr @or_new_slt_i16_name)
  store i16 32767, ptr @cell_i16
  %r624 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -32768)
  %m624 = load i16, ptr @cell_i16
  %rok624 = icmp eq i1 %r624, true
  %mok624 = icmp eq i16 %m624, -1
  %ok624 = and i1 %rok624, %mok624
  call void @check(i1 %ok624, ptr @or_new_slt_i16_name)
  store i16 32767, ptr @cell_i16
  %r625 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 3855)
  %m625 = load i16, ptr @cell_i16
  %rok625 = icmp eq i1 %r625, false
  %mok625 = icmp eq i16 %m625, 32767
  %ok625 = and i1 %rok625, %mok625
  call void @check(i1 %ok625, ptr @or_new_slt_i16_name)
  store i16 23130, ptr @cell_i16
  %r626 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 0)
  %m626 = load i16, ptr @cell_i16
  %rok626 = icmp eq i1 %r626, false
  %mok626 = icmp eq i16 %m626, 23130
  %ok626 = and i1 %rok626, %mok626
  call void @check(i1 %ok626, ptr @or_new_slt_i16_name)
  store i16 23130, ptr @cell_i16
  %r627 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 1)
  %m627 = load i16, ptr @cell_i16
  %rok627 = icmp eq i1 %r627, false
  %mok627 = icmp eq i16 %m627, 23131
  %ok627 = and i1 %rok627, %mok627
  call void @check(i1 %ok627, ptr @or_new_slt_i16_name)
  store i16 23130, ptr @cell_i16
  %r628 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -1)
  %m628 = load i16, ptr @cell_i16
  %rok628 = icmp eq i1 %r628, true
  %mok628 = icmp eq i16 %m628, -1
  %ok628 = and i1 %rok628, %mok628
  call void @check(i1 %ok628, ptr @or_new_slt_i16_name)
  store i16 23130, ptr @cell_i16
  %r629 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 -32768)
  %m629 = load i16, ptr @cell_i16
  %rok629 = icmp eq i1 %r629, true
  %mok629 = icmp eq i16 %m629, -9638
  %ok629 = and i1 %rok629, %mok629
  call void @check(i1 %ok629, ptr @or_new_slt_i16_name)
  store i16 23130, ptr @cell_i16
  %r630 = call i1 @or_new_slt_i16(ptr @cell_i16, i16 3855)
  %m630 = load i16, ptr @cell_i16
  %rok630 = icmp eq i1 %r630, false
  %mok630 = icmp eq i16 %m630, 24415
  %ok630 = and i1 %rok630, %mok630
  call void @check(i1 %ok630, ptr @or_new_slt_i16_name)
  store i32 0, ptr @cell_i32
  %r631 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 0)
  %m631 = load i32, ptr @cell_i32
  %rok631 = icmp eq i1 %r631, true
  %mok631 = icmp eq i32 %m631, 0
  %ok631 = and i1 %rok631, %mok631
  call void @check(i1 %ok631, ptr @or_new_sgt_i32_name)
  store i32 0, ptr @cell_i32
  %r632 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 1)
  %m632 = load i32, ptr @cell_i32
  %rok632 = icmp eq i1 %r632, true
  %mok632 = icmp eq i32 %m632, 1
  %ok632 = and i1 %rok632, %mok632
  call void @check(i1 %ok632, ptr @or_new_sgt_i32_name)
  store i32 0, ptr @cell_i32
  %r633 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -1)
  %m633 = load i32, ptr @cell_i32
  %rok633 = icmp eq i1 %r633, false
  %mok633 = icmp eq i32 %m633, -1
  %ok633 = and i1 %rok633, %mok633
  call void @check(i1 %ok633, ptr @or_new_sgt_i32_name)
  store i32 0, ptr @cell_i32
  %r634 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m634 = load i32, ptr @cell_i32
  %rok634 = icmp eq i1 %r634, false
  %mok634 = icmp eq i32 %m634, -2147483648
  %ok634 = and i1 %rok634, %mok634
  call void @check(i1 %ok634, ptr @or_new_sgt_i32_name)
  store i32 0, ptr @cell_i32
  %r635 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 252645135)
  %m635 = load i32, ptr @cell_i32
  %rok635 = icmp eq i1 %r635, true
  %mok635 = icmp eq i32 %m635, 252645135
  %ok635 = and i1 %rok635, %mok635
  call void @check(i1 %ok635, ptr @or_new_sgt_i32_name)
  store i32 1, ptr @cell_i32
  %r636 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 0)
  %m636 = load i32, ptr @cell_i32
  %rok636 = icmp eq i1 %r636, true
  %mok636 = icmp eq i32 %m636, 1
  %ok636 = and i1 %rok636, %mok636
  call void @check(i1 %ok636, ptr @or_new_sgt_i32_name)
  store i32 1, ptr @cell_i32
  %r637 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 1)
  %m637 = load i32, ptr @cell_i32
  %rok637 = icmp eq i1 %r637, true
  %mok637 = icmp eq i32 %m637, 1
  %ok637 = and i1 %rok637, %mok637
  call void @check(i1 %ok637, ptr @or_new_sgt_i32_name)
  store i32 1, ptr @cell_i32
  %r638 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -1)
  %m638 = load i32, ptr @cell_i32
  %rok638 = icmp eq i1 %r638, false
  %mok638 = icmp eq i32 %m638, -1
  %ok638 = and i1 %rok638, %mok638
  call void @check(i1 %ok638, ptr @or_new_sgt_i32_name)
  store i32 1, ptr @cell_i32
  %r639 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m639 = load i32, ptr @cell_i32
  %rok639 = icmp eq i1 %r639, false
  %mok639 = icmp eq i32 %m639, -2147483647
  %ok639 = and i1 %rok639, %mok639
  call void @check(i1 %ok639, ptr @or_new_sgt_i32_name)
  store i32 1, ptr @cell_i32
  %r640 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 252645135)
  %m640 = load i32, ptr @cell_i32
  %rok640 = icmp eq i1 %r640, true
  %mok640 = icmp eq i32 %m640, 252645135
  %ok640 = and i1 %rok640, %mok640
  call void @check(i1 %ok640, ptr @or_new_sgt_i32_name)
  store i32 -1, ptr @cell_i32
  %r641 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 0)
  %m641 = load i32, ptr @cell_i32
  %rok641 = icmp eq i1 %r641, false
  %mok641 = icmp eq i32 %m641, -1
  %ok641 = and i1 %rok641, %mok641
  call void @check(i1 %ok641, ptr @or_new_sgt_i32_name)
  store i32 -1, ptr @cell_i32
  %r642 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 1)
  %m642 = load i32, ptr @cell_i32
  %rok642 = icmp eq i1 %r642, false
  %mok642 = icmp eq i32 %m642, -1
  %ok642 = and i1 %rok642, %mok642
  call void @check(i1 %ok642, ptr @or_new_sgt_i32_name)
  store i32 -1, ptr @cell_i32
  %r643 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -1)
  %m643 = load i32, ptr @cell_i32
  %rok643 = icmp eq i1 %r643, false
  %mok643 = icmp eq i32 %m643, -1
  %ok643 = and i1 %rok643, %mok643
  call void @check(i1 %ok643, ptr @or_new_sgt_i32_name)
  store i32 -1, ptr @cell_i32
  %r644 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m644 = load i32, ptr @cell_i32
  %rok644 = icmp eq i1 %r644, false
  %mok644 = icmp eq i32 %m644, -1
  %ok644 = and i1 %rok644, %mok644
  call void @check(i1 %ok644, ptr @or_new_sgt_i32_name)
  store i32 -1, ptr @cell_i32
  %r645 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 252645135)
  %m645 = load i32, ptr @cell_i32
  %rok645 = icmp eq i1 %r645, false
  %mok645 = icmp eq i32 %m645, -1
  %ok645 = and i1 %rok645, %mok645
  call void @check(i1 %ok645, ptr @or_new_sgt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r646 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 0)
  %m646 = load i32, ptr @cell_i32
  %rok646 = icmp eq i1 %r646, false
  %mok646 = icmp eq i32 %m646, -2147483648
  %ok646 = and i1 %rok646, %mok646
  call void @check(i1 %ok646, ptr @or_new_sgt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r647 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 1)
  %m647 = load i32, ptr @cell_i32
  %rok647 = icmp eq i1 %r647, false
  %mok647 = icmp eq i32 %m647, -2147483647
  %ok647 = and i1 %rok647, %mok647
  call void @check(i1 %ok647, ptr @or_new_sgt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r648 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -1)
  %m648 = load i32, ptr @cell_i32
  %rok648 = icmp eq i1 %r648, false
  %mok648 = icmp eq i32 %m648, -1
  %ok648 = and i1 %rok648, %mok648
  call void @check(i1 %ok648, ptr @or_new_sgt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r649 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m649 = load i32, ptr @cell_i32
  %rok649 = icmp eq i1 %r649, false
  %mok649 = icmp eq i32 %m649, -2147483648
  %ok649 = and i1 %rok649, %mok649
  call void @check(i1 %ok649, ptr @or_new_sgt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r650 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 252645135)
  %m650 = load i32, ptr @cell_i32
  %rok650 = icmp eq i1 %r650, false
  %mok650 = icmp eq i32 %m650, -1894838513
  %ok650 = and i1 %rok650, %mok650
  call void @check(i1 %ok650, ptr @or_new_sgt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r651 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 0)
  %m651 = load i32, ptr @cell_i32
  %rok651 = icmp eq i1 %r651, true
  %mok651 = icmp eq i32 %m651, 2147483647
  %ok651 = and i1 %rok651, %mok651
  call void @check(i1 %ok651, ptr @or_new_sgt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r652 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 1)
  %m652 = load i32, ptr @cell_i32
  %rok652 = icmp eq i1 %r652, true
  %mok652 = icmp eq i32 %m652, 2147483647
  %ok652 = and i1 %rok652, %mok652
  call void @check(i1 %ok652, ptr @or_new_sgt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r653 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -1)
  %m653 = load i32, ptr @cell_i32
  %rok653 = icmp eq i1 %r653, false
  %mok653 = icmp eq i32 %m653, -1
  %ok653 = and i1 %rok653, %mok653
  call void @check(i1 %ok653, ptr @or_new_sgt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r654 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m654 = load i32, ptr @cell_i32
  %rok654 = icmp eq i1 %r654, false
  %mok654 = icmp eq i32 %m654, -1
  %ok654 = and i1 %rok654, %mok654
  call void @check(i1 %ok654, ptr @or_new_sgt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r655 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 252645135)
  %m655 = load i32, ptr @cell_i32
  %rok655 = icmp eq i1 %r655, true
  %mok655 = icmp eq i32 %m655, 2147483647
  %ok655 = and i1 %rok655, %mok655
  call void @check(i1 %ok655, ptr @or_new_sgt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r656 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 0)
  %m656 = load i32, ptr @cell_i32
  %rok656 = icmp eq i1 %r656, true
  %mok656 = icmp eq i32 %m656, 1515870810
  %ok656 = and i1 %rok656, %mok656
  call void @check(i1 %ok656, ptr @or_new_sgt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r657 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 1)
  %m657 = load i32, ptr @cell_i32
  %rok657 = icmp eq i1 %r657, true
  %mok657 = icmp eq i32 %m657, 1515870811
  %ok657 = and i1 %rok657, %mok657
  call void @check(i1 %ok657, ptr @or_new_sgt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r658 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -1)
  %m658 = load i32, ptr @cell_i32
  %rok658 = icmp eq i1 %r658, false
  %mok658 = icmp eq i32 %m658, -1
  %ok658 = and i1 %rok658, %mok658
  call void @check(i1 %ok658, ptr @or_new_sgt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r659 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m659 = load i32, ptr @cell_i32
  %rok659 = icmp eq i1 %r659, false
  %mok659 = icmp eq i32 %m659, -631612838
  %ok659 = and i1 %rok659, %mok659
  call void @check(i1 %ok659, ptr @or_new_sgt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r660 = call i1 @or_new_sgt_i32(ptr @cell_i32, i32 252645135)
  %m660 = load i32, ptr @cell_i32
  %rok660 = icmp eq i1 %r660, true
  %mok660 = icmp eq i32 %m660, 1600085855
  %ok660 = and i1 %rok660, %mok660
  call void @check(i1 %ok660, ptr @or_new_sgt_i32_name)
  store i64 0, ptr @cell_i64
  %r661 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 0)
  %m661 = load i64, ptr @cell_i64
  %rok661 = icmp eq i1 %r661, true
  %mok661 = icmp eq i64 %m661, 0
  %ok661 = and i1 %rok661, %mok661
  call void @check(i1 %ok661, ptr @or_new_sge_i64_name)
  store i64 0, ptr @cell_i64
  %r662 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1)
  %m662 = load i64, ptr @cell_i64
  %rok662 = icmp eq i1 %r662, true
  %mok662 = icmp eq i64 %m662, 1
  %ok662 = and i1 %rok662, %mok662
  call void @check(i1 %ok662, ptr @or_new_sge_i64_name)
  store i64 0, ptr @cell_i64
  %r663 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -1)
  %m663 = load i64, ptr @cell_i64
  %rok663 = icmp eq i1 %r663, false
  %mok663 = icmp eq i64 %m663, -1
  %ok663 = and i1 %rok663, %mok663
  call void @check(i1 %ok663, ptr @or_new_sge_i64_name)
  store i64 0, ptr @cell_i64
  %r664 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m664 = load i64, ptr @cell_i64
  %rok664 = icmp eq i1 %r664, false
  %mok664 = icmp eq i64 %m664, -9223372036854775808
  %ok664 = and i1 %rok664, %mok664
  call void @check(i1 %ok664, ptr @or_new_sge_i64_name)
  store i64 0, ptr @cell_i64
  %r665 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1085102592571150095)
  %m665 = load i64, ptr @cell_i64
  %rok665 = icmp eq i1 %r665, true
  %mok665 = icmp eq i64 %m665, 1085102592571150095
  %ok665 = and i1 %rok665, %mok665
  call void @check(i1 %ok665, ptr @or_new_sge_i64_name)
  store i64 1, ptr @cell_i64
  %r666 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 0)
  %m666 = load i64, ptr @cell_i64
  %rok666 = icmp eq i1 %r666, true
  %mok666 = icmp eq i64 %m666, 1
  %ok666 = and i1 %rok666, %mok666
  call void @check(i1 %ok666, ptr @or_new_sge_i64_name)
  store i64 1, ptr @cell_i64
  %r667 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1)
  %m667 = load i64, ptr @cell_i64
  %rok667 = icmp eq i1 %r667, true
  %mok667 = icmp eq i64 %m667, 1
  %ok667 = and i1 %rok667, %mok667
  call void @check(i1 %ok667, ptr @or_new_sge_i64_name)
  store i64 1, ptr @cell_i64
  %r668 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -1)
  %m668 = load i64, ptr @cell_i64
  %rok668 = icmp eq i1 %r668, false
  %mok668 = icmp eq i64 %m668, -1
  %ok668 = and i1 %rok668, %mok668
  call void @check(i1 %ok668, ptr @or_new_sge_i64_name)
  store i64 1, ptr @cell_i64
  %r669 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m669 = load i64, ptr @cell_i64
  %rok669 = icmp eq i1 %r669, false
  %mok669 = icmp eq i64 %m669, -9223372036854775807
  %ok669 = and i1 %rok669, %mok669
  call void @check(i1 %ok669, ptr @or_new_sge_i64_name)
  store i64 1, ptr @cell_i64
  %r670 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1085102592571150095)
  %m670 = load i64, ptr @cell_i64
  %rok670 = icmp eq i1 %r670, true
  %mok670 = icmp eq i64 %m670, 1085102592571150095
  %ok670 = and i1 %rok670, %mok670
  call void @check(i1 %ok670, ptr @or_new_sge_i64_name)
  store i64 -1, ptr @cell_i64
  %r671 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 0)
  %m671 = load i64, ptr @cell_i64
  %rok671 = icmp eq i1 %r671, false
  %mok671 = icmp eq i64 %m671, -1
  %ok671 = and i1 %rok671, %mok671
  call void @check(i1 %ok671, ptr @or_new_sge_i64_name)
  store i64 -1, ptr @cell_i64
  %r672 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1)
  %m672 = load i64, ptr @cell_i64
  %rok672 = icmp eq i1 %r672, false
  %mok672 = icmp eq i64 %m672, -1
  %ok672 = and i1 %rok672, %mok672
  call void @check(i1 %ok672, ptr @or_new_sge_i64_name)
  store i64 -1, ptr @cell_i64
  %r673 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -1)
  %m673 = load i64, ptr @cell_i64
  %rok673 = icmp eq i1 %r673, false
  %mok673 = icmp eq i64 %m673, -1
  %ok673 = and i1 %rok673, %mok673
  call void @check(i1 %ok673, ptr @or_new_sge_i64_name)
  store i64 -1, ptr @cell_i64
  %r674 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m674 = load i64, ptr @cell_i64
  %rok674 = icmp eq i1 %r674, false
  %mok674 = icmp eq i64 %m674, -1
  %ok674 = and i1 %rok674, %mok674
  call void @check(i1 %ok674, ptr @or_new_sge_i64_name)
  store i64 -1, ptr @cell_i64
  %r675 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1085102592571150095)
  %m675 = load i64, ptr @cell_i64
  %rok675 = icmp eq i1 %r675, false
  %mok675 = icmp eq i64 %m675, -1
  %ok675 = and i1 %rok675, %mok675
  call void @check(i1 %ok675, ptr @or_new_sge_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r676 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 0)
  %m676 = load i64, ptr @cell_i64
  %rok676 = icmp eq i1 %r676, false
  %mok676 = icmp eq i64 %m676, -9223372036854775808
  %ok676 = and i1 %rok676, %mok676
  call void @check(i1 %ok676, ptr @or_new_sge_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r677 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1)
  %m677 = load i64, ptr @cell_i64
  %rok677 = icmp eq i1 %r677, false
  %mok677 = icmp eq i64 %m677, -9223372036854775807
  %ok677 = and i1 %rok677, %mok677
  call void @check(i1 %ok677, ptr @or_new_sge_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r678 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -1)
  %m678 = load i64, ptr @cell_i64
  %rok678 = icmp eq i1 %r678, false
  %mok678 = icmp eq i64 %m678, -1
  %ok678 = and i1 %rok678, %mok678
  call void @check(i1 %ok678, ptr @or_new_sge_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r679 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m679 = load i64, ptr @cell_i64
  %rok679 = icmp eq i1 %r679, false
  %mok679 = icmp eq i64 %m679, -9223372036854775808
  %ok679 = and i1 %rok679, %mok679
  call void @check(i1 %ok679, ptr @or_new_sge_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r680 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1085102592571150095)
  %m680 = load i64, ptr @cell_i64
  %rok680 = icmp eq i1 %r680, false
  %mok680 = icmp eq i64 %m680, -8138269444283625713
  %ok680 = and i1 %rok680, %mok680
  call void @check(i1 %ok680, ptr @or_new_sge_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r681 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 0)
  %m681 = load i64, ptr @cell_i64
  %rok681 = icmp eq i1 %r681, true
  %mok681 = icmp eq i64 %m681, 9223372036854775807
  %ok681 = and i1 %rok681, %mok681
  call void @check(i1 %ok681, ptr @or_new_sge_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r682 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1)
  %m682 = load i64, ptr @cell_i64
  %rok682 = icmp eq i1 %r682, true
  %mok682 = icmp eq i64 %m682, 9223372036854775807
  %ok682 = and i1 %rok682, %mok682
  call void @check(i1 %ok682, ptr @or_new_sge_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r683 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -1)
  %m683 = load i64, ptr @cell_i64
  %rok683 = icmp eq i1 %r683, false
  %mok683 = icmp eq i64 %m683, -1
  %ok683 = and i1 %rok683, %mok683
  call void @check(i1 %ok683, ptr @or_new_sge_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r684 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m684 = load i64, ptr @cell_i64
  %rok684 = icmp eq i1 %r684, false
  %mok684 = icmp eq i64 %m684, -1
  %ok684 = and i1 %rok684, %mok684
  call void @check(i1 %ok684, ptr @or_new_sge_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r685 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1085102592571150095)
  %m685 = load i64, ptr @cell_i64
  %rok685 = icmp eq i1 %r685, true
  %mok685 = icmp eq i64 %m685, 9223372036854775807
  %ok685 = and i1 %rok685, %mok685
  call void @check(i1 %ok685, ptr @or_new_sge_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r686 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 0)
  %m686 = load i64, ptr @cell_i64
  %rok686 = icmp eq i1 %r686, true
  %mok686 = icmp eq i64 %m686, 6510615555426900570
  %ok686 = and i1 %rok686, %mok686
  call void @check(i1 %ok686, ptr @or_new_sge_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r687 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1)
  %m687 = load i64, ptr @cell_i64
  %rok687 = icmp eq i1 %r687, true
  %mok687 = icmp eq i64 %m687, 6510615555426900571
  %ok687 = and i1 %rok687, %mok687
  call void @check(i1 %ok687, ptr @or_new_sge_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r688 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -1)
  %m688 = load i64, ptr @cell_i64
  %rok688 = icmp eq i1 %r688, false
  %mok688 = icmp eq i64 %m688, -1
  %ok688 = and i1 %rok688, %mok688
  call void @check(i1 %ok688, ptr @or_new_sge_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r689 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m689 = load i64, ptr @cell_i64
  %rok689 = icmp eq i1 %r689, false
  %mok689 = icmp eq i64 %m689, -2712756481427875238
  %ok689 = and i1 %rok689, %mok689
  call void @check(i1 %ok689, ptr @or_new_sge_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r690 = call i1 @or_new_sge_i64(ptr @cell_i64, i64 1085102592571150095)
  %m690 = load i64, ptr @cell_i64
  %rok690 = icmp eq i1 %r690, true
  %mok690 = icmp eq i64 %m690, 6872316419617283935
  %ok690 = and i1 %rok690, %mok690
  call void @check(i1 %ok690, ptr @or_new_sge_i64_name)
  store i8 0, ptr @cell_i8
  %r691 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 0)
  %m691 = load i8, ptr @cell_i8
  %rok691 = icmp eq i1 %r691, false
  %mok691 = icmp eq i8 %m691, 0
  %ok691 = and i1 %rok691, %mok691
  call void @check(i1 %ok691, ptr @or_new_sle_i8_name)
  store i8 0, ptr @cell_i8
  %r692 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 1)
  %m692 = load i8, ptr @cell_i8
  %rok692 = icmp eq i1 %r692, false
  %mok692 = icmp eq i8 %m692, 1
  %ok692 = and i1 %rok692, %mok692
  call void @check(i1 %ok692, ptr @or_new_sle_i8_name)
  store i8 0, ptr @cell_i8
  %r693 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -1)
  %m693 = load i8, ptr @cell_i8
  %rok693 = icmp eq i1 %r693, true
  %mok693 = icmp eq i8 %m693, -1
  %ok693 = and i1 %rok693, %mok693
  call void @check(i1 %ok693, ptr @or_new_sle_i8_name)
  store i8 0, ptr @cell_i8
  %r694 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -128)
  %m694 = load i8, ptr @cell_i8
  %rok694 = icmp eq i1 %r694, true
  %mok694 = icmp eq i8 %m694, -128
  %ok694 = and i1 %rok694, %mok694
  call void @check(i1 %ok694, ptr @or_new_sle_i8_name)
  store i8 0, ptr @cell_i8
  %r695 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 15)
  %m695 = load i8, ptr @cell_i8
  %rok695 = icmp eq i1 %r695, false
  %mok695 = icmp eq i8 %m695, 15
  %ok695 = and i1 %rok695, %mok695
  call void @check(i1 %ok695, ptr @or_new_sle_i8_name)
  store i8 1, ptr @cell_i8
  %r696 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 0)
  %m696 = load i8, ptr @cell_i8
  %rok696 = icmp eq i1 %r696, false
  %mok696 = icmp eq i8 %m696, 1
  %ok696 = and i1 %rok696, %mok696
  call void @check(i1 %ok696, ptr @or_new_sle_i8_name)
  store i8 1, ptr @cell_i8
  %r697 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 1)
  %m697 = load i8, ptr @cell_i8
  %rok697 = icmp eq i1 %r697, false
  %mok697 = icmp eq i8 %m697, 1
  %ok697 = and i1 %rok697, %mok697
  call void @check(i1 %ok697, ptr @or_new_sle_i8_name)
  store i8 1, ptr @cell_i8
  %r698 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -1)
  %m698 = load i8, ptr @cell_i8
  %rok698 = icmp eq i1 %r698, true
  %mok698 = icmp eq i8 %m698, -1
  %ok698 = and i1 %rok698, %mok698
  call void @check(i1 %ok698, ptr @or_new_sle_i8_name)
  store i8 1, ptr @cell_i8
  %r699 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -128)
  %m699 = load i8, ptr @cell_i8
  %rok699 = icmp eq i1 %r699, true
  %mok699 = icmp eq i8 %m699, -127
  %ok699 = and i1 %rok699, %mok699
  call void @check(i1 %ok699, ptr @or_new_sle_i8_name)
  store i8 1, ptr @cell_i8
  %r700 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 15)
  %m700 = load i8, ptr @cell_i8
  %rok700 = icmp eq i1 %r700, false
  %mok700 = icmp eq i8 %m700, 15
  %ok700 = and i1 %rok700, %mok700
  call void @check(i1 %ok700, ptr @or_new_sle_i8_name)
  store i8 -1, ptr @cell_i8
  %r701 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 0)
  %m701 = load i8, ptr @cell_i8
  %rok701 = icmp eq i1 %r701, true
  %mok701 = icmp eq i8 %m701, -1
  %ok701 = and i1 %rok701, %mok701
  call void @check(i1 %ok701, ptr @or_new_sle_i8_name)
  store i8 -1, ptr @cell_i8
  %r702 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 1)
  %m702 = load i8, ptr @cell_i8
  %rok702 = icmp eq i1 %r702, true
  %mok702 = icmp eq i8 %m702, -1
  %ok702 = and i1 %rok702, %mok702
  call void @check(i1 %ok702, ptr @or_new_sle_i8_name)
  store i8 -1, ptr @cell_i8
  %r703 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -1)
  %m703 = load i8, ptr @cell_i8
  %rok703 = icmp eq i1 %r703, true
  %mok703 = icmp eq i8 %m703, -1
  %ok703 = and i1 %rok703, %mok703
  call void @check(i1 %ok703, ptr @or_new_sle_i8_name)
  store i8 -1, ptr @cell_i8
  %r704 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -128)
  %m704 = load i8, ptr @cell_i8
  %rok704 = icmp eq i1 %r704, true
  %mok704 = icmp eq i8 %m704, -1
  %ok704 = and i1 %rok704, %mok704
  call void @check(i1 %ok704, ptr @or_new_sle_i8_name)
  store i8 -1, ptr @cell_i8
  %r705 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 15)
  %m705 = load i8, ptr @cell_i8
  %rok705 = icmp eq i1 %r705, true
  %mok705 = icmp eq i8 %m705, -1
  %ok705 = and i1 %rok705, %mok705
  call void @check(i1 %ok705, ptr @or_new_sle_i8_name)
  store i8 -128, ptr @cell_i8
  %r706 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 0)
  %m706 = load i8, ptr @cell_i8
  %rok706 = icmp eq i1 %r706, true
  %mok706 = icmp eq i8 %m706, -128
  %ok706 = and i1 %rok706, %mok706
  call void @check(i1 %ok706, ptr @or_new_sle_i8_name)
  store i8 -128, ptr @cell_i8
  %r707 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 1)
  %m707 = load i8, ptr @cell_i8
  %rok707 = icmp eq i1 %r707, true
  %mok707 = icmp eq i8 %m707, -127
  %ok707 = and i1 %rok707, %mok707
  call void @check(i1 %ok707, ptr @or_new_sle_i8_name)
  store i8 -128, ptr @cell_i8
  %r708 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -1)
  %m708 = load i8, ptr @cell_i8
  %rok708 = icmp eq i1 %r708, true
  %mok708 = icmp eq i8 %m708, -1
  %ok708 = and i1 %rok708, %mok708
  call void @check(i1 %ok708, ptr @or_new_sle_i8_name)
  store i8 -128, ptr @cell_i8
  %r709 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -128)
  %m709 = load i8, ptr @cell_i8
  %rok709 = icmp eq i1 %r709, true
  %mok709 = icmp eq i8 %m709, -128
  %ok709 = and i1 %rok709, %mok709
  call void @check(i1 %ok709, ptr @or_new_sle_i8_name)
  store i8 -128, ptr @cell_i8
  %r710 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 15)
  %m710 = load i8, ptr @cell_i8
  %rok710 = icmp eq i1 %r710, true
  %mok710 = icmp eq i8 %m710, -113
  %ok710 = and i1 %rok710, %mok710
  call void @check(i1 %ok710, ptr @or_new_sle_i8_name)
  store i8 127, ptr @cell_i8
  %r711 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 0)
  %m711 = load i8, ptr @cell_i8
  %rok711 = icmp eq i1 %r711, false
  %mok711 = icmp eq i8 %m711, 127
  %ok711 = and i1 %rok711, %mok711
  call void @check(i1 %ok711, ptr @or_new_sle_i8_name)
  store i8 127, ptr @cell_i8
  %r712 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 1)
  %m712 = load i8, ptr @cell_i8
  %rok712 = icmp eq i1 %r712, false
  %mok712 = icmp eq i8 %m712, 127
  %ok712 = and i1 %rok712, %mok712
  call void @check(i1 %ok712, ptr @or_new_sle_i8_name)
  store i8 127, ptr @cell_i8
  %r713 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -1)
  %m713 = load i8, ptr @cell_i8
  %rok713 = icmp eq i1 %r713, true
  %mok713 = icmp eq i8 %m713, -1
  %ok713 = and i1 %rok713, %mok713
  call void @check(i1 %ok713, ptr @or_new_sle_i8_name)
  store i8 127, ptr @cell_i8
  %r714 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -128)
  %m714 = load i8, ptr @cell_i8
  %rok714 = icmp eq i1 %r714, true
  %mok714 = icmp eq i8 %m714, -1
  %ok714 = and i1 %rok714, %mok714
  call void @check(i1 %ok714, ptr @or_new_sle_i8_name)
  store i8 127, ptr @cell_i8
  %r715 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 15)
  %m715 = load i8, ptr @cell_i8
  %rok715 = icmp eq i1 %r715, false
  %mok715 = icmp eq i8 %m715, 127
  %ok715 = and i1 %rok715, %mok715
  call void @check(i1 %ok715, ptr @or_new_sle_i8_name)
  store i8 90, ptr @cell_i8
  %r716 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 0)
  %m716 = load i8, ptr @cell_i8
  %rok716 = icmp eq i1 %r716, false
  %mok716 = icmp eq i8 %m716, 90
  %ok716 = and i1 %rok716, %mok716
  call void @check(i1 %ok716, ptr @or_new_sle_i8_name)
  store i8 90, ptr @cell_i8
  %r717 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 1)
  %m717 = load i8, ptr @cell_i8
  %rok717 = icmp eq i1 %r717, false
  %mok717 = icmp eq i8 %m717, 91
  %ok717 = and i1 %rok717, %mok717
  call void @check(i1 %ok717, ptr @or_new_sle_i8_name)
  store i8 90, ptr @cell_i8
  %r718 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -1)
  %m718 = load i8, ptr @cell_i8
  %rok718 = icmp eq i1 %r718, true
  %mok718 = icmp eq i8 %m718, -1
  %ok718 = and i1 %rok718, %mok718
  call void @check(i1 %ok718, ptr @or_new_sle_i8_name)
  store i8 90, ptr @cell_i8
  %r719 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 -128)
  %m719 = load i8, ptr @cell_i8
  %rok719 = icmp eq i1 %r719, true
  %mok719 = icmp eq i8 %m719, -38
  %ok719 = and i1 %rok719, %mok719
  call void @check(i1 %ok719, ptr @or_new_sle_i8_name)
  store i8 90, ptr @cell_i8
  %r720 = call i1 @or_new_sle_i8(ptr @cell_i8, i8 15)
  %m720 = load i8, ptr @cell_i8
  %rok720 = icmp eq i1 %r720, false
  %mok720 = icmp eq i8 %m720, 95
  %ok720 = and i1 %rok720, %mok720
  call void @check(i1 %ok720, ptr @or_new_sle_i8_name)
  store i8 0, ptr @cell_i8
  %r721 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 0)
  %m721 = load i8, ptr @cell_i8
  %rok721 = icmp eq i1 %r721, true
  %mok721 = icmp eq i8 %m721, 0
  %ok721 = and i1 %rok721, %mok721
  call void @check(i1 %ok721, ptr @xor_new_eq_i8_name)
  store i8 0, ptr @cell_i8
  %r722 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 1)
  %m722 = load i8, ptr @cell_i8
  %rok722 = icmp eq i1 %r722, false
  %mok722 = icmp eq i8 %m722, 1
  %ok722 = and i1 %rok722, %mok722
  call void @check(i1 %ok722, ptr @xor_new_eq_i8_name)
  store i8 0, ptr @cell_i8
  %r723 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -1)
  %m723 = load i8, ptr @cell_i8
  %rok723 = icmp eq i1 %r723, false
  %mok723 = icmp eq i8 %m723, -1
  %ok723 = and i1 %rok723, %mok723
  call void @check(i1 %ok723, ptr @xor_new_eq_i8_name)
  store i8 0, ptr @cell_i8
  %r724 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -128)
  %m724 = load i8, ptr @cell_i8
  %rok724 = icmp eq i1 %r724, false
  %mok724 = icmp eq i8 %m724, -128
  %ok724 = and i1 %rok724, %mok724
  call void @check(i1 %ok724, ptr @xor_new_eq_i8_name)
  store i8 0, ptr @cell_i8
  %r725 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 15)
  %m725 = load i8, ptr @cell_i8
  %rok725 = icmp eq i1 %r725, false
  %mok725 = icmp eq i8 %m725, 15
  %ok725 = and i1 %rok725, %mok725
  call void @check(i1 %ok725, ptr @xor_new_eq_i8_name)
  store i8 1, ptr @cell_i8
  %r726 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 0)
  %m726 = load i8, ptr @cell_i8
  %rok726 = icmp eq i1 %r726, false
  %mok726 = icmp eq i8 %m726, 1
  %ok726 = and i1 %rok726, %mok726
  call void @check(i1 %ok726, ptr @xor_new_eq_i8_name)
  store i8 1, ptr @cell_i8
  %r727 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 1)
  %m727 = load i8, ptr @cell_i8
  %rok727 = icmp eq i1 %r727, true
  %mok727 = icmp eq i8 %m727, 0
  %ok727 = and i1 %rok727, %mok727
  call void @check(i1 %ok727, ptr @xor_new_eq_i8_name)
  store i8 1, ptr @cell_i8
  %r728 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -1)
  %m728 = load i8, ptr @cell_i8
  %rok728 = icmp eq i1 %r728, false
  %mok728 = icmp eq i8 %m728, -2
  %ok728 = and i1 %rok728, %mok728
  call void @check(i1 %ok728, ptr @xor_new_eq_i8_name)
  store i8 1, ptr @cell_i8
  %r729 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -128)
  %m729 = load i8, ptr @cell_i8
  %rok729 = icmp eq i1 %r729, false
  %mok729 = icmp eq i8 %m729, -127
  %ok729 = and i1 %rok729, %mok729
  call void @check(i1 %ok729, ptr @xor_new_eq_i8_name)
  store i8 1, ptr @cell_i8
  %r730 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 15)
  %m730 = load i8, ptr @cell_i8
  %rok730 = icmp eq i1 %r730, false
  %mok730 = icmp eq i8 %m730, 14
  %ok730 = and i1 %rok730, %mok730
  call void @check(i1 %ok730, ptr @xor_new_eq_i8_name)
  store i8 -1, ptr @cell_i8
  %r731 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 0)
  %m731 = load i8, ptr @cell_i8
  %rok731 = icmp eq i1 %r731, false
  %mok731 = icmp eq i8 %m731, -1
  %ok731 = and i1 %rok731, %mok731
  call void @check(i1 %ok731, ptr @xor_new_eq_i8_name)
  store i8 -1, ptr @cell_i8
  %r732 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 1)
  %m732 = load i8, ptr @cell_i8
  %rok732 = icmp eq i1 %r732, false
  %mok732 = icmp eq i8 %m732, -2
  %ok732 = and i1 %rok732, %mok732
  call void @check(i1 %ok732, ptr @xor_new_eq_i8_name)
  store i8 -1, ptr @cell_i8
  %r733 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -1)
  %m733 = load i8, ptr @cell_i8
  %rok733 = icmp eq i1 %r733, true
  %mok733 = icmp eq i8 %m733, 0
  %ok733 = and i1 %rok733, %mok733
  call void @check(i1 %ok733, ptr @xor_new_eq_i8_name)
  store i8 -1, ptr @cell_i8
  %r734 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -128)
  %m734 = load i8, ptr @cell_i8
  %rok734 = icmp eq i1 %r734, false
  %mok734 = icmp eq i8 %m734, 127
  %ok734 = and i1 %rok734, %mok734
  call void @check(i1 %ok734, ptr @xor_new_eq_i8_name)
  store i8 -1, ptr @cell_i8
  %r735 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 15)
  %m735 = load i8, ptr @cell_i8
  %rok735 = icmp eq i1 %r735, false
  %mok735 = icmp eq i8 %m735, -16
  %ok735 = and i1 %rok735, %mok735
  call void @check(i1 %ok735, ptr @xor_new_eq_i8_name)
  store i8 -128, ptr @cell_i8
  %r736 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 0)
  %m736 = load i8, ptr @cell_i8
  %rok736 = icmp eq i1 %r736, false
  %mok736 = icmp eq i8 %m736, -128
  %ok736 = and i1 %rok736, %mok736
  call void @check(i1 %ok736, ptr @xor_new_eq_i8_name)
  store i8 -128, ptr @cell_i8
  %r737 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 1)
  %m737 = load i8, ptr @cell_i8
  %rok737 = icmp eq i1 %r737, false
  %mok737 = icmp eq i8 %m737, -127
  %ok737 = and i1 %rok737, %mok737
  call void @check(i1 %ok737, ptr @xor_new_eq_i8_name)
  store i8 -128, ptr @cell_i8
  %r738 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -1)
  %m738 = load i8, ptr @cell_i8
  %rok738 = icmp eq i1 %r738, false
  %mok738 = icmp eq i8 %m738, 127
  %ok738 = and i1 %rok738, %mok738
  call void @check(i1 %ok738, ptr @xor_new_eq_i8_name)
  store i8 -128, ptr @cell_i8
  %r739 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -128)
  %m739 = load i8, ptr @cell_i8
  %rok739 = icmp eq i1 %r739, true
  %mok739 = icmp eq i8 %m739, 0
  %ok739 = and i1 %rok739, %mok739
  call void @check(i1 %ok739, ptr @xor_new_eq_i8_name)
  store i8 -128, ptr @cell_i8
  %r740 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 15)
  %m740 = load i8, ptr @cell_i8
  %rok740 = icmp eq i1 %r740, false
  %mok740 = icmp eq i8 %m740, -113
  %ok740 = and i1 %rok740, %mok740
  call void @check(i1 %ok740, ptr @xor_new_eq_i8_name)
  store i8 127, ptr @cell_i8
  %r741 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 0)
  %m741 = load i8, ptr @cell_i8
  %rok741 = icmp eq i1 %r741, false
  %mok741 = icmp eq i8 %m741, 127
  %ok741 = and i1 %rok741, %mok741
  call void @check(i1 %ok741, ptr @xor_new_eq_i8_name)
  store i8 127, ptr @cell_i8
  %r742 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 1)
  %m742 = load i8, ptr @cell_i8
  %rok742 = icmp eq i1 %r742, false
  %mok742 = icmp eq i8 %m742, 126
  %ok742 = and i1 %rok742, %mok742
  call void @check(i1 %ok742, ptr @xor_new_eq_i8_name)
  store i8 127, ptr @cell_i8
  %r743 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -1)
  %m743 = load i8, ptr @cell_i8
  %rok743 = icmp eq i1 %r743, false
  %mok743 = icmp eq i8 %m743, -128
  %ok743 = and i1 %rok743, %mok743
  call void @check(i1 %ok743, ptr @xor_new_eq_i8_name)
  store i8 127, ptr @cell_i8
  %r744 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -128)
  %m744 = load i8, ptr @cell_i8
  %rok744 = icmp eq i1 %r744, false
  %mok744 = icmp eq i8 %m744, -1
  %ok744 = and i1 %rok744, %mok744
  call void @check(i1 %ok744, ptr @xor_new_eq_i8_name)
  store i8 127, ptr @cell_i8
  %r745 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 15)
  %m745 = load i8, ptr @cell_i8
  %rok745 = icmp eq i1 %r745, false
  %mok745 = icmp eq i8 %m745, 112
  %ok745 = and i1 %rok745, %mok745
  call void @check(i1 %ok745, ptr @xor_new_eq_i8_name)
  store i8 90, ptr @cell_i8
  %r746 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 0)
  %m746 = load i8, ptr @cell_i8
  %rok746 = icmp eq i1 %r746, false
  %mok746 = icmp eq i8 %m746, 90
  %ok746 = and i1 %rok746, %mok746
  call void @check(i1 %ok746, ptr @xor_new_eq_i8_name)
  store i8 90, ptr @cell_i8
  %r747 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 1)
  %m747 = load i8, ptr @cell_i8
  %rok747 = icmp eq i1 %r747, false
  %mok747 = icmp eq i8 %m747, 91
  %ok747 = and i1 %rok747, %mok747
  call void @check(i1 %ok747, ptr @xor_new_eq_i8_name)
  store i8 90, ptr @cell_i8
  %r748 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -1)
  %m748 = load i8, ptr @cell_i8
  %rok748 = icmp eq i1 %r748, false
  %mok748 = icmp eq i8 %m748, -91
  %ok748 = and i1 %rok748, %mok748
  call void @check(i1 %ok748, ptr @xor_new_eq_i8_name)
  store i8 90, ptr @cell_i8
  %r749 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 -128)
  %m749 = load i8, ptr @cell_i8
  %rok749 = icmp eq i1 %r749, false
  %mok749 = icmp eq i8 %m749, -38
  %ok749 = and i1 %rok749, %mok749
  call void @check(i1 %ok749, ptr @xor_new_eq_i8_name)
  store i8 90, ptr @cell_i8
  %r750 = call i1 @xor_new_eq_i8(ptr @cell_i8, i8 15)
  %m750 = load i8, ptr @cell_i8
  %rok750 = icmp eq i1 %r750, false
  %mok750 = icmp eq i8 %m750, 85
  %ok750 = and i1 %rok750, %mok750
  call void @check(i1 %ok750, ptr @xor_new_eq_i8_name)
  store i16 0, ptr @cell_i16
  %r751 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 0)
  %m751 = load i16, ptr @cell_i16
  %rok751 = icmp eq i1 %r751, false
  %mok751 = icmp eq i16 %m751, 0
  %ok751 = and i1 %rok751, %mok751
  call void @check(i1 %ok751, ptr @xor_new_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r752 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 1)
  %m752 = load i16, ptr @cell_i16
  %rok752 = icmp eq i1 %r752, true
  %mok752 = icmp eq i16 %m752, 1
  %ok752 = and i1 %rok752, %mok752
  call void @check(i1 %ok752, ptr @xor_new_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r753 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -1)
  %m753 = load i16, ptr @cell_i16
  %rok753 = icmp eq i1 %r753, true
  %mok753 = icmp eq i16 %m753, -1
  %ok753 = and i1 %rok753, %mok753
  call void @check(i1 %ok753, ptr @xor_new_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r754 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m754 = load i16, ptr @cell_i16
  %rok754 = icmp eq i1 %r754, true
  %mok754 = icmp eq i16 %m754, -32768
  %ok754 = and i1 %rok754, %mok754
  call void @check(i1 %ok754, ptr @xor_new_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r755 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 3855)
  %m755 = load i16, ptr @cell_i16
  %rok755 = icmp eq i1 %r755, true
  %mok755 = icmp eq i16 %m755, 3855
  %ok755 = and i1 %rok755, %mok755
  call void @check(i1 %ok755, ptr @xor_new_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r756 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 0)
  %m756 = load i16, ptr @cell_i16
  %rok756 = icmp eq i1 %r756, true
  %mok756 = icmp eq i16 %m756, 1
  %ok756 = and i1 %rok756, %mok756
  call void @check(i1 %ok756, ptr @xor_new_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r757 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 1)
  %m757 = load i16, ptr @cell_i16
  %rok757 = icmp eq i1 %r757, false
  %mok757 = icmp eq i16 %m757, 0
  %ok757 = and i1 %rok757, %mok757
  call void @check(i1 %ok757, ptr @xor_new_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r758 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -1)
  %m758 = load i16, ptr @cell_i16
  %rok758 = icmp eq i1 %r758, true
  %mok758 = icmp eq i16 %m758, -2
  %ok758 = and i1 %rok758, %mok758
  call void @check(i1 %ok758, ptr @xor_new_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r759 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m759 = load i16, ptr @cell_i16
  %rok759 = icmp eq i1 %r759, true
  %mok759 = icmp eq i16 %m759, -32767
  %ok759 = and i1 %rok759, %mok759
  call void @check(i1 %ok759, ptr @xor_new_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r760 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 3855)
  %m760 = load i16, ptr @cell_i16
  %rok760 = icmp eq i1 %r760, true
  %mok760 = icmp eq i16 %m760, 3854
  %ok760 = and i1 %rok760, %mok760
  call void @check(i1 %ok760, ptr @xor_new_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r761 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 0)
  %m761 = load i16, ptr @cell_i16
  %rok761 = icmp eq i1 %r761, true
  %mok761 = icmp eq i16 %m761, -1
  %ok761 = and i1 %rok761, %mok761
  call void @check(i1 %ok761, ptr @xor_new_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r762 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 1)
  %m762 = load i16, ptr @cell_i16
  %rok762 = icmp eq i1 %r762, true
  %mok762 = icmp eq i16 %m762, -2
  %ok762 = and i1 %rok762, %mok762
  call void @check(i1 %ok762, ptr @xor_new_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r763 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -1)
  %m763 = load i16, ptr @cell_i16
  %rok763 = icmp eq i1 %r763, false
  %mok763 = icmp eq i16 %m763, 0
  %ok763 = and i1 %rok763, %mok763
  call void @check(i1 %ok763, ptr @xor_new_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r764 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m764 = load i16, ptr @cell_i16
  %rok764 = icmp eq i1 %r764, true
  %mok764 = icmp eq i16 %m764, 32767
  %ok764 = and i1 %rok764, %mok764
  call void @check(i1 %ok764, ptr @xor_new_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r765 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 3855)
  %m765 = load i16, ptr @cell_i16
  %rok765 = icmp eq i1 %r765, true
  %mok765 = icmp eq i16 %m765, -3856
  %ok765 = and i1 %rok765, %mok765
  call void @check(i1 %ok765, ptr @xor_new_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r766 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 0)
  %m766 = load i16, ptr @cell_i16
  %rok766 = icmp eq i1 %r766, true
  %mok766 = icmp eq i16 %m766, -32768
  %ok766 = and i1 %rok766, %mok766
  call void @check(i1 %ok766, ptr @xor_new_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r767 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 1)
  %m767 = load i16, ptr @cell_i16
  %rok767 = icmp eq i1 %r767, true
  %mok767 = icmp eq i16 %m767, -32767
  %ok767 = and i1 %rok767, %mok767
  call void @check(i1 %ok767, ptr @xor_new_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r768 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -1)
  %m768 = load i16, ptr @cell_i16
  %rok768 = icmp eq i1 %r768, true
  %mok768 = icmp eq i16 %m768, 32767
  %ok768 = and i1 %rok768, %mok768
  call void @check(i1 %ok768, ptr @xor_new_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r769 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m769 = load i16, ptr @cell_i16
  %rok769 = icmp eq i1 %r769, false
  %mok769 = icmp eq i16 %m769, 0
  %ok769 = and i1 %rok769, %mok769
  call void @check(i1 %ok769, ptr @xor_new_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r770 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 3855)
  %m770 = load i16, ptr @cell_i16
  %rok770 = icmp eq i1 %r770, true
  %mok770 = icmp eq i16 %m770, -28913
  %ok770 = and i1 %rok770, %mok770
  call void @check(i1 %ok770, ptr @xor_new_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r771 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 0)
  %m771 = load i16, ptr @cell_i16
  %rok771 = icmp eq i1 %r771, true
  %mok771 = icmp eq i16 %m771, 32767
  %ok771 = and i1 %rok771, %mok771
  call void @check(i1 %ok771, ptr @xor_new_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r772 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 1)
  %m772 = load i16, ptr @cell_i16
  %rok772 = icmp eq i1 %r772, true
  %mok772 = icmp eq i16 %m772, 32766
  %ok772 = and i1 %rok772, %mok772
  call void @check(i1 %ok772, ptr @xor_new_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r773 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -1)
  %m773 = load i16, ptr @cell_i16
  %rok773 = icmp eq i1 %r773, true
  %mok773 = icmp eq i16 %m773, -32768
  %ok773 = and i1 %rok773, %mok773
  call void @check(i1 %ok773, ptr @xor_new_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r774 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m774 = load i16, ptr @cell_i16
  %rok774 = icmp eq i1 %r774, true
  %mok774 = icmp eq i16 %m774, -1
  %ok774 = and i1 %rok774, %mok774
  call void @check(i1 %ok774, ptr @xor_new_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r775 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 3855)
  %m775 = load i16, ptr @cell_i16
  %rok775 = icmp eq i1 %r775, true
  %mok775 = icmp eq i16 %m775, 28912
  %ok775 = and i1 %rok775, %mok775
  call void @check(i1 %ok775, ptr @xor_new_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r776 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 0)
  %m776 = load i16, ptr @cell_i16
  %rok776 = icmp eq i1 %r776, true
  %mok776 = icmp eq i16 %m776, 23130
  %ok776 = and i1 %rok776, %mok776
  call void @check(i1 %ok776, ptr @xor_new_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r777 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 1)
  %m777 = load i16, ptr @cell_i16
  %rok777 = icmp eq i1 %r777, true
  %mok777 = icmp eq i16 %m777, 23131
  %ok777 = and i1 %rok777, %mok777
  call void @check(i1 %ok777, ptr @xor_new_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r778 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -1)
  %m778 = load i16, ptr @cell_i16
  %rok778 = icmp eq i1 %r778, true
  %mok778 = icmp eq i16 %m778, -23131
  %ok778 = and i1 %rok778, %mok778
  call void @check(i1 %ok778, ptr @xor_new_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r779 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 -32768)
  %m779 = load i16, ptr @cell_i16
  %rok779 = icmp eq i1 %r779, true
  %mok779 = icmp eq i16 %m779, -9638
  %ok779 = and i1 %rok779, %mok779
  call void @check(i1 %ok779, ptr @xor_new_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r780 = call i1 @xor_new_ne_i16(ptr @cell_i16, i16 3855)
  %m780 = load i16, ptr @cell_i16
  %rok780 = icmp eq i1 %r780, true
  %mok780 = icmp eq i16 %m780, 21845
  %ok780 = and i1 %rok780, %mok780
  call void @check(i1 %ok780, ptr @xor_new_ne_i16_name)
  store i32 0, ptr @cell_i32
  %r781 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 0)
  %m781 = load i32, ptr @cell_i32
  %rok781 = icmp eq i1 %r781, false
  %mok781 = icmp eq i32 %m781, 0
  %ok781 = and i1 %rok781, %mok781
  call void @check(i1 %ok781, ptr @xor_new_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r782 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 1)
  %m782 = load i32, ptr @cell_i32
  %rok782 = icmp eq i1 %r782, false
  %mok782 = icmp eq i32 %m782, 1
  %ok782 = and i1 %rok782, %mok782
  call void @check(i1 %ok782, ptr @xor_new_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r783 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -1)
  %m783 = load i32, ptr @cell_i32
  %rok783 = icmp eq i1 %r783, true
  %mok783 = icmp eq i32 %m783, -1
  %ok783 = and i1 %rok783, %mok783
  call void @check(i1 %ok783, ptr @xor_new_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r784 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m784 = load i32, ptr @cell_i32
  %rok784 = icmp eq i1 %r784, true
  %mok784 = icmp eq i32 %m784, -2147483648
  %ok784 = and i1 %rok784, %mok784
  call void @check(i1 %ok784, ptr @xor_new_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r785 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m785 = load i32, ptr @cell_i32
  %rok785 = icmp eq i1 %r785, false
  %mok785 = icmp eq i32 %m785, 252645135
  %ok785 = and i1 %rok785, %mok785
  call void @check(i1 %ok785, ptr @xor_new_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r786 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 0)
  %m786 = load i32, ptr @cell_i32
  %rok786 = icmp eq i1 %r786, false
  %mok786 = icmp eq i32 %m786, 1
  %ok786 = and i1 %rok786, %mok786
  call void @check(i1 %ok786, ptr @xor_new_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r787 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 1)
  %m787 = load i32, ptr @cell_i32
  %rok787 = icmp eq i1 %r787, false
  %mok787 = icmp eq i32 %m787, 0
  %ok787 = and i1 %rok787, %mok787
  call void @check(i1 %ok787, ptr @xor_new_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r788 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -1)
  %m788 = load i32, ptr @cell_i32
  %rok788 = icmp eq i1 %r788, true
  %mok788 = icmp eq i32 %m788, -2
  %ok788 = and i1 %rok788, %mok788
  call void @check(i1 %ok788, ptr @xor_new_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r789 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m789 = load i32, ptr @cell_i32
  %rok789 = icmp eq i1 %r789, true
  %mok789 = icmp eq i32 %m789, -2147483647
  %ok789 = and i1 %rok789, %mok789
  call void @check(i1 %ok789, ptr @xor_new_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r790 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m790 = load i32, ptr @cell_i32
  %rok790 = icmp eq i1 %r790, false
  %mok790 = icmp eq i32 %m790, 252645134
  %ok790 = and i1 %rok790, %mok790
  call void @check(i1 %ok790, ptr @xor_new_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r791 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 0)
  %m791 = load i32, ptr @cell_i32
  %rok791 = icmp eq i1 %r791, true
  %mok791 = icmp eq i32 %m791, -1
  %ok791 = and i1 %rok791, %mok791
  call void @check(i1 %ok791, ptr @xor_new_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r792 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 1)
  %m792 = load i32, ptr @cell_i32
  %rok792 = icmp eq i1 %r792, true
  %mok792 = icmp eq i32 %m792, -2
  %ok792 = and i1 %rok792, %mok792
  call void @check(i1 %ok792, ptr @xor_new_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r793 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -1)
  %m793 = load i32, ptr @cell_i32
  %rok793 = icmp eq i1 %r793, false
  %mok793 = icmp eq i32 %m793, 0
  %ok793 = and i1 %rok793, %mok793
  call void @check(i1 %ok793, ptr @xor_new_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r794 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m794 = load i32, ptr @cell_i32
  %rok794 = icmp eq i1 %r794, false
  %mok794 = icmp eq i32 %m794, 2147483647
  %ok794 = and i1 %rok794, %mok794
  call void @check(i1 %ok794, ptr @xor_new_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r795 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m795 = load i32, ptr @cell_i32
  %rok795 = icmp eq i1 %r795, true
  %mok795 = icmp eq i32 %m795, -252645136
  %ok795 = and i1 %rok795, %mok795
  call void @check(i1 %ok795, ptr @xor_new_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r796 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 0)
  %m796 = load i32, ptr @cell_i32
  %rok796 = icmp eq i1 %r796, true
  %mok796 = icmp eq i32 %m796, -2147483648
  %ok796 = and i1 %rok796, %mok796
  call void @check(i1 %ok796, ptr @xor_new_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r797 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 1)
  %m797 = load i32, ptr @cell_i32
  %rok797 = icmp eq i1 %r797, true
  %mok797 = icmp eq i32 %m797, -2147483647
  %ok797 = and i1 %rok797, %mok797
  call void @check(i1 %ok797, ptr @xor_new_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r798 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -1)
  %m798 = load i32, ptr @cell_i32
  %rok798 = icmp eq i1 %r798, false
  %mok798 = icmp eq i32 %m798, 2147483647
  %ok798 = and i1 %rok798, %mok798
  call void @check(i1 %ok798, ptr @xor_new_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r799 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m799 = load i32, ptr @cell_i32
  %rok799 = icmp eq i1 %r799, false
  %mok799 = icmp eq i32 %m799, 0
  %ok799 = and i1 %rok799, %mok799
  call void @check(i1 %ok799, ptr @xor_new_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r800 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m800 = load i32, ptr @cell_i32
  %rok800 = icmp eq i1 %r800, true
  %mok800 = icmp eq i32 %m800, -1894838513
  %ok800 = and i1 %rok800, %mok800
  call void @check(i1 %ok800, ptr @xor_new_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r801 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 0)
  %m801 = load i32, ptr @cell_i32
  %rok801 = icmp eq i1 %r801, false
  %mok801 = icmp eq i32 %m801, 2147483647
  %ok801 = and i1 %rok801, %mok801
  call void @check(i1 %ok801, ptr @xor_new_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r802 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 1)
  %m802 = load i32, ptr @cell_i32
  %rok802 = icmp eq i1 %r802, false
  %mok802 = icmp eq i32 %m802, 2147483646
  %ok802 = and i1 %rok802, %mok802
  call void @check(i1 %ok802, ptr @xor_new_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r803 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -1)
  %m803 = load i32, ptr @cell_i32
  %rok803 = icmp eq i1 %r803, true
  %mok803 = icmp eq i32 %m803, -2147483648
  %ok803 = and i1 %rok803, %mok803
  call void @check(i1 %ok803, ptr @xor_new_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r804 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m804 = load i32, ptr @cell_i32
  %rok804 = icmp eq i1 %r804, true
  %mok804 = icmp eq i32 %m804, -1
  %ok804 = and i1 %rok804, %mok804
  call void @check(i1 %ok804, ptr @xor_new_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r805 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m805 = load i32, ptr @cell_i32
  %rok805 = icmp eq i1 %r805, false
  %mok805 = icmp eq i32 %m805, 1894838512
  %ok805 = and i1 %rok805, %mok805
  call void @check(i1 %ok805, ptr @xor_new_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r806 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 0)
  %m806 = load i32, ptr @cell_i32
  %rok806 = icmp eq i1 %r806, false
  %mok806 = icmp eq i32 %m806, 1515870810
  %ok806 = and i1 %rok806, %mok806
  call void @check(i1 %ok806, ptr @xor_new_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r807 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 1)
  %m807 = load i32, ptr @cell_i32
  %rok807 = icmp eq i1 %r807, false
  %mok807 = icmp eq i32 %m807, 1515870811
  %ok807 = and i1 %rok807, %mok807
  call void @check(i1 %ok807, ptr @xor_new_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r808 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -1)
  %m808 = load i32, ptr @cell_i32
  %rok808 = icmp eq i1 %r808, true
  %mok808 = icmp eq i32 %m808, -1515870811
  %ok808 = and i1 %rok808, %mok808
  call void @check(i1 %ok808, ptr @xor_new_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r809 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m809 = load i32, ptr @cell_i32
  %rok809 = icmp eq i1 %r809, true
  %mok809 = icmp eq i32 %m809, -631612838
  %ok809 = and i1 %rok809, %mok809
  call void @check(i1 %ok809, ptr @xor_new_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r810 = call i1 @xor_new_slt_i32(ptr @cell_i32, i32 252645135)
  %m810 = load i32, ptr @cell_i32
  %rok810 = icmp eq i1 %r810, false
  %mok810 = icmp eq i32 %m810, 1431655765
  %ok810 = and i1 %rok810, %mok810
  call void @check(i1 %ok810, ptr @xor_new_slt_i32_name)
  store i64 0, ptr @cell_i64
  %r811 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 0)
  %m811 = load i64, ptr @cell_i64
  %rok811 = icmp eq i1 %r811, true
  %mok811 = icmp eq i64 %m811, 0
  %ok811 = and i1 %rok811, %mok811
  call void @check(i1 %ok811, ptr @xor_new_sgt_i64_name)
  store i64 0, ptr @cell_i64
  %r812 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1)
  %m812 = load i64, ptr @cell_i64
  %rok812 = icmp eq i1 %r812, true
  %mok812 = icmp eq i64 %m812, 1
  %ok812 = and i1 %rok812, %mok812
  call void @check(i1 %ok812, ptr @xor_new_sgt_i64_name)
  store i64 0, ptr @cell_i64
  %r813 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m813 = load i64, ptr @cell_i64
  %rok813 = icmp eq i1 %r813, false
  %mok813 = icmp eq i64 %m813, -1
  %ok813 = and i1 %rok813, %mok813
  call void @check(i1 %ok813, ptr @xor_new_sgt_i64_name)
  store i64 0, ptr @cell_i64
  %r814 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m814 = load i64, ptr @cell_i64
  %rok814 = icmp eq i1 %r814, false
  %mok814 = icmp eq i64 %m814, -9223372036854775808
  %ok814 = and i1 %rok814, %mok814
  call void @check(i1 %ok814, ptr @xor_new_sgt_i64_name)
  store i64 0, ptr @cell_i64
  %r815 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m815 = load i64, ptr @cell_i64
  %rok815 = icmp eq i1 %r815, true
  %mok815 = icmp eq i64 %m815, 1085102592571150095
  %ok815 = and i1 %rok815, %mok815
  call void @check(i1 %ok815, ptr @xor_new_sgt_i64_name)
  store i64 1, ptr @cell_i64
  %r816 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 0)
  %m816 = load i64, ptr @cell_i64
  %rok816 = icmp eq i1 %r816, true
  %mok816 = icmp eq i64 %m816, 1
  %ok816 = and i1 %rok816, %mok816
  call void @check(i1 %ok816, ptr @xor_new_sgt_i64_name)
  store i64 1, ptr @cell_i64
  %r817 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1)
  %m817 = load i64, ptr @cell_i64
  %rok817 = icmp eq i1 %r817, true
  %mok817 = icmp eq i64 %m817, 0
  %ok817 = and i1 %rok817, %mok817
  call void @check(i1 %ok817, ptr @xor_new_sgt_i64_name)
  store i64 1, ptr @cell_i64
  %r818 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m818 = load i64, ptr @cell_i64
  %rok818 = icmp eq i1 %r818, false
  %mok818 = icmp eq i64 %m818, -2
  %ok818 = and i1 %rok818, %mok818
  call void @check(i1 %ok818, ptr @xor_new_sgt_i64_name)
  store i64 1, ptr @cell_i64
  %r819 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m819 = load i64, ptr @cell_i64
  %rok819 = icmp eq i1 %r819, false
  %mok819 = icmp eq i64 %m819, -9223372036854775807
  %ok819 = and i1 %rok819, %mok819
  call void @check(i1 %ok819, ptr @xor_new_sgt_i64_name)
  store i64 1, ptr @cell_i64
  %r820 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m820 = load i64, ptr @cell_i64
  %rok820 = icmp eq i1 %r820, true
  %mok820 = icmp eq i64 %m820, 1085102592571150094
  %ok820 = and i1 %rok820, %mok820
  call void @check(i1 %ok820, ptr @xor_new_sgt_i64_name)
  store i64 -1, ptr @cell_i64
  %r821 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 0)
  %m821 = load i64, ptr @cell_i64
  %rok821 = icmp eq i1 %r821, false
  %mok821 = icmp eq i64 %m821, -1
  %ok821 = and i1 %rok821, %mok821
  call void @check(i1 %ok821, ptr @xor_new_sgt_i64_name)
  store i64 -1, ptr @cell_i64
  %r822 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1)
  %m822 = load i64, ptr @cell_i64
  %rok822 = icmp eq i1 %r822, false
  %mok822 = icmp eq i64 %m822, -2
  %ok822 = and i1 %rok822, %mok822
  call void @check(i1 %ok822, ptr @xor_new_sgt_i64_name)
  store i64 -1, ptr @cell_i64
  %r823 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m823 = load i64, ptr @cell_i64
  %rok823 = icmp eq i1 %r823, true
  %mok823 = icmp eq i64 %m823, 0
  %ok823 = and i1 %rok823, %mok823
  call void @check(i1 %ok823, ptr @xor_new_sgt_i64_name)
  store i64 -1, ptr @cell_i64
  %r824 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m824 = load i64, ptr @cell_i64
  %rok824 = icmp eq i1 %r824, true
  %mok824 = icmp eq i64 %m824, 9223372036854775807
  %ok824 = and i1 %rok824, %mok824
  call void @check(i1 %ok824, ptr @xor_new_sgt_i64_name)
  store i64 -1, ptr @cell_i64
  %r825 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m825 = load i64, ptr @cell_i64
  %rok825 = icmp eq i1 %r825, false
  %mok825 = icmp eq i64 %m825, -1085102592571150096
  %ok825 = and i1 %rok825, %mok825
  call void @check(i1 %ok825, ptr @xor_new_sgt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r826 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 0)
  %m826 = load i64, ptr @cell_i64
  %rok826 = icmp eq i1 %r826, false
  %mok826 = icmp eq i64 %m826, -9223372036854775808
  %ok826 = and i1 %rok826, %mok826
  call void @check(i1 %ok826, ptr @xor_new_sgt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r827 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1)
  %m827 = load i64, ptr @cell_i64
  %rok827 = icmp eq i1 %r827, false
  %mok827 = icmp eq i64 %m827, -9223372036854775807
  %ok827 = and i1 %rok827, %mok827
  call void @check(i1 %ok827, ptr @xor_new_sgt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r828 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m828 = load i64, ptr @cell_i64
  %rok828 = icmp eq i1 %r828, true
  %mok828 = icmp eq i64 %m828, 9223372036854775807
  %ok828 = and i1 %rok828, %mok828
  call void @check(i1 %ok828, ptr @xor_new_sgt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r829 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m829 = load i64, ptr @cell_i64
  %rok829 = icmp eq i1 %r829, true
  %mok829 = icmp eq i64 %m829, 0
  %ok829 = and i1 %rok829, %mok829
  call void @check(i1 %ok829, ptr @xor_new_sgt_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r830 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m830 = load i64, ptr @cell_i64
  %rok830 = icmp eq i1 %r830, false
  %mok830 = icmp eq i64 %m830, -8138269444283625713
  %ok830 = and i1 %rok830, %mok830
  call void @check(i1 %ok830, ptr @xor_new_sgt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r831 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 0)
  %m831 = load i64, ptr @cell_i64
  %rok831 = icmp eq i1 %r831, true
  %mok831 = icmp eq i64 %m831, 9223372036854775807
  %ok831 = and i1 %rok831, %mok831
  call void @check(i1 %ok831, ptr @xor_new_sgt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r832 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1)
  %m832 = load i64, ptr @cell_i64
  %rok832 = icmp eq i1 %r832, true
  %mok832 = icmp eq i64 %m832, 9223372036854775806
  %ok832 = and i1 %rok832, %mok832
  call void @check(i1 %ok832, ptr @xor_new_sgt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r833 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m833 = load i64, ptr @cell_i64
  %rok833 = icmp eq i1 %r833, false
  %mok833 = icmp eq i64 %m833, -9223372036854775808
  %ok833 = and i1 %rok833, %mok833
  call void @check(i1 %ok833, ptr @xor_new_sgt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r834 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m834 = load i64, ptr @cell_i64
  %rok834 = icmp eq i1 %r834, false
  %mok834 = icmp eq i64 %m834, -1
  %ok834 = and i1 %rok834, %mok834
  call void @check(i1 %ok834, ptr @xor_new_sgt_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r835 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m835 = load i64, ptr @cell_i64
  %rok835 = icmp eq i1 %r835, true
  %mok835 = icmp eq i64 %m835, 8138269444283625712
  %ok835 = and i1 %rok835, %mok835
  call void @check(i1 %ok835, ptr @xor_new_sgt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r836 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 0)
  %m836 = load i64, ptr @cell_i64
  %rok836 = icmp eq i1 %r836, true
  %mok836 = icmp eq i64 %m836, 6510615555426900570
  %ok836 = and i1 %rok836, %mok836
  call void @check(i1 %ok836, ptr @xor_new_sgt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r837 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1)
  %m837 = load i64, ptr @cell_i64
  %rok837 = icmp eq i1 %r837, true
  %mok837 = icmp eq i64 %m837, 6510615555426900571
  %ok837 = and i1 %rok837, %mok837
  call void @check(i1 %ok837, ptr @xor_new_sgt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r838 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -1)
  %m838 = load i64, ptr @cell_i64
  %rok838 = icmp eq i1 %r838, false
  %mok838 = icmp eq i64 %m838, -6510615555426900571
  %ok838 = and i1 %rok838, %mok838
  call void @check(i1 %ok838, ptr @xor_new_sgt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r839 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m839 = load i64, ptr @cell_i64
  %rok839 = icmp eq i1 %r839, false
  %mok839 = icmp eq i64 %m839, -2712756481427875238
  %ok839 = and i1 %rok839, %mok839
  call void @check(i1 %ok839, ptr @xor_new_sgt_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r840 = call i1 @xor_new_sgt_i64(ptr @cell_i64, i64 1085102592571150095)
  %m840 = load i64, ptr @cell_i64
  %rok840 = icmp eq i1 %r840, true
  %mok840 = icmp eq i64 %m840, 6148914691236517205
  %ok840 = and i1 %rok840, %mok840
  call void @check(i1 %ok840, ptr @xor_new_sgt_i64_name)
  store i8 0, ptr @cell_i8
  %r841 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 0)
  %m841 = load i8, ptr @cell_i8
  %rok841 = icmp eq i1 %r841, true
  %mok841 = icmp eq i8 %m841, 0
  %ok841 = and i1 %rok841, %mok841
  call void @check(i1 %ok841, ptr @xor_new_sge_i8_name)
  store i8 0, ptr @cell_i8
  %r842 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 1)
  %m842 = load i8, ptr @cell_i8
  %rok842 = icmp eq i1 %r842, true
  %mok842 = icmp eq i8 %m842, 1
  %ok842 = and i1 %rok842, %mok842
  call void @check(i1 %ok842, ptr @xor_new_sge_i8_name)
  store i8 0, ptr @cell_i8
  %r843 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -1)
  %m843 = load i8, ptr @cell_i8
  %rok843 = icmp eq i1 %r843, false
  %mok843 = icmp eq i8 %m843, -1
  %ok843 = and i1 %rok843, %mok843
  call void @check(i1 %ok843, ptr @xor_new_sge_i8_name)
  store i8 0, ptr @cell_i8
  %r844 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -128)
  %m844 = load i8, ptr @cell_i8
  %rok844 = icmp eq i1 %r844, false
  %mok844 = icmp eq i8 %m844, -128
  %ok844 = and i1 %rok844, %mok844
  call void @check(i1 %ok844, ptr @xor_new_sge_i8_name)
  store i8 0, ptr @cell_i8
  %r845 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 15)
  %m845 = load i8, ptr @cell_i8
  %rok845 = icmp eq i1 %r845, true
  %mok845 = icmp eq i8 %m845, 15
  %ok845 = and i1 %rok845, %mok845
  call void @check(i1 %ok845, ptr @xor_new_sge_i8_name)
  store i8 1, ptr @cell_i8
  %r846 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 0)
  %m846 = load i8, ptr @cell_i8
  %rok846 = icmp eq i1 %r846, true
  %mok846 = icmp eq i8 %m846, 1
  %ok846 = and i1 %rok846, %mok846
  call void @check(i1 %ok846, ptr @xor_new_sge_i8_name)
  store i8 1, ptr @cell_i8
  %r847 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 1)
  %m847 = load i8, ptr @cell_i8
  %rok847 = icmp eq i1 %r847, true
  %mok847 = icmp eq i8 %m847, 0
  %ok847 = and i1 %rok847, %mok847
  call void @check(i1 %ok847, ptr @xor_new_sge_i8_name)
  store i8 1, ptr @cell_i8
  %r848 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -1)
  %m848 = load i8, ptr @cell_i8
  %rok848 = icmp eq i1 %r848, false
  %mok848 = icmp eq i8 %m848, -2
  %ok848 = and i1 %rok848, %mok848
  call void @check(i1 %ok848, ptr @xor_new_sge_i8_name)
  store i8 1, ptr @cell_i8
  %r849 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -128)
  %m849 = load i8, ptr @cell_i8
  %rok849 = icmp eq i1 %r849, false
  %mok849 = icmp eq i8 %m849, -127
  %ok849 = and i1 %rok849, %mok849
  call void @check(i1 %ok849, ptr @xor_new_sge_i8_name)
  store i8 1, ptr @cell_i8
  %r850 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 15)
  %m850 = load i8, ptr @cell_i8
  %rok850 = icmp eq i1 %r850, true
  %mok850 = icmp eq i8 %m850, 14
  %ok850 = and i1 %rok850, %mok850
  call void @check(i1 %ok850, ptr @xor_new_sge_i8_name)
  store i8 -1, ptr @cell_i8
  %r851 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 0)
  %m851 = load i8, ptr @cell_i8
  %rok851 = icmp eq i1 %r851, false
  %mok851 = icmp eq i8 %m851, -1
  %ok851 = and i1 %rok851, %mok851
  call void @check(i1 %ok851, ptr @xor_new_sge_i8_name)
  store i8 -1, ptr @cell_i8
  %r852 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 1)
  %m852 = load i8, ptr @cell_i8
  %rok852 = icmp eq i1 %r852, false
  %mok852 = icmp eq i8 %m852, -2
  %ok852 = and i1 %rok852, %mok852
  call void @check(i1 %ok852, ptr @xor_new_sge_i8_name)
  store i8 -1, ptr @cell_i8
  %r853 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -1)
  %m853 = load i8, ptr @cell_i8
  %rok853 = icmp eq i1 %r853, true
  %mok853 = icmp eq i8 %m853, 0
  %ok853 = and i1 %rok853, %mok853
  call void @check(i1 %ok853, ptr @xor_new_sge_i8_name)
  store i8 -1, ptr @cell_i8
  %r854 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -128)
  %m854 = load i8, ptr @cell_i8
  %rok854 = icmp eq i1 %r854, true
  %mok854 = icmp eq i8 %m854, 127
  %ok854 = and i1 %rok854, %mok854
  call void @check(i1 %ok854, ptr @xor_new_sge_i8_name)
  store i8 -1, ptr @cell_i8
  %r855 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 15)
  %m855 = load i8, ptr @cell_i8
  %rok855 = icmp eq i1 %r855, false
  %mok855 = icmp eq i8 %m855, -16
  %ok855 = and i1 %rok855, %mok855
  call void @check(i1 %ok855, ptr @xor_new_sge_i8_name)
  store i8 -128, ptr @cell_i8
  %r856 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 0)
  %m856 = load i8, ptr @cell_i8
  %rok856 = icmp eq i1 %r856, false
  %mok856 = icmp eq i8 %m856, -128
  %ok856 = and i1 %rok856, %mok856
  call void @check(i1 %ok856, ptr @xor_new_sge_i8_name)
  store i8 -128, ptr @cell_i8
  %r857 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 1)
  %m857 = load i8, ptr @cell_i8
  %rok857 = icmp eq i1 %r857, false
  %mok857 = icmp eq i8 %m857, -127
  %ok857 = and i1 %rok857, %mok857
  call void @check(i1 %ok857, ptr @xor_new_sge_i8_name)
  store i8 -128, ptr @cell_i8
  %r858 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -1)
  %m858 = load i8, ptr @cell_i8
  %rok858 = icmp eq i1 %r858, true
  %mok858 = icmp eq i8 %m858, 127
  %ok858 = and i1 %rok858, %mok858
  call void @check(i1 %ok858, ptr @xor_new_sge_i8_name)
  store i8 -128, ptr @cell_i8
  %r859 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -128)
  %m859 = load i8, ptr @cell_i8
  %rok859 = icmp eq i1 %r859, true
  %mok859 = icmp eq i8 %m859, 0
  %ok859 = and i1 %rok859, %mok859
  call void @check(i1 %ok859, ptr @xor_new_sge_i8_name)
  store i8 -128, ptr @cell_i8
  %r860 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 15)
  %m860 = load i8, ptr @cell_i8
  %rok860 = icmp eq i1 %r860, false
  %mok860 = icmp eq i8 %m860, -113
  %ok860 = and i1 %rok860, %mok860
  call void @check(i1 %ok860, ptr @xor_new_sge_i8_name)
  store i8 127, ptr @cell_i8
  %r861 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 0)
  %m861 = load i8, ptr @cell_i8
  %rok861 = icmp eq i1 %r861, true
  %mok861 = icmp eq i8 %m861, 127
  %ok861 = and i1 %rok861, %mok861
  call void @check(i1 %ok861, ptr @xor_new_sge_i8_name)
  store i8 127, ptr @cell_i8
  %r862 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 1)
  %m862 = load i8, ptr @cell_i8
  %rok862 = icmp eq i1 %r862, true
  %mok862 = icmp eq i8 %m862, 126
  %ok862 = and i1 %rok862, %mok862
  call void @check(i1 %ok862, ptr @xor_new_sge_i8_name)
  store i8 127, ptr @cell_i8
  %r863 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -1)
  %m863 = load i8, ptr @cell_i8
  %rok863 = icmp eq i1 %r863, false
  %mok863 = icmp eq i8 %m863, -128
  %ok863 = and i1 %rok863, %mok863
  call void @check(i1 %ok863, ptr @xor_new_sge_i8_name)
  store i8 127, ptr @cell_i8
  %r864 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -128)
  %m864 = load i8, ptr @cell_i8
  %rok864 = icmp eq i1 %r864, false
  %mok864 = icmp eq i8 %m864, -1
  %ok864 = and i1 %rok864, %mok864
  call void @check(i1 %ok864, ptr @xor_new_sge_i8_name)
  store i8 127, ptr @cell_i8
  %r865 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 15)
  %m865 = load i8, ptr @cell_i8
  %rok865 = icmp eq i1 %r865, true
  %mok865 = icmp eq i8 %m865, 112
  %ok865 = and i1 %rok865, %mok865
  call void @check(i1 %ok865, ptr @xor_new_sge_i8_name)
  store i8 90, ptr @cell_i8
  %r866 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 0)
  %m866 = load i8, ptr @cell_i8
  %rok866 = icmp eq i1 %r866, true
  %mok866 = icmp eq i8 %m866, 90
  %ok866 = and i1 %rok866, %mok866
  call void @check(i1 %ok866, ptr @xor_new_sge_i8_name)
  store i8 90, ptr @cell_i8
  %r867 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 1)
  %m867 = load i8, ptr @cell_i8
  %rok867 = icmp eq i1 %r867, true
  %mok867 = icmp eq i8 %m867, 91
  %ok867 = and i1 %rok867, %mok867
  call void @check(i1 %ok867, ptr @xor_new_sge_i8_name)
  store i8 90, ptr @cell_i8
  %r868 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -1)
  %m868 = load i8, ptr @cell_i8
  %rok868 = icmp eq i1 %r868, false
  %mok868 = icmp eq i8 %m868, -91
  %ok868 = and i1 %rok868, %mok868
  call void @check(i1 %ok868, ptr @xor_new_sge_i8_name)
  store i8 90, ptr @cell_i8
  %r869 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 -128)
  %m869 = load i8, ptr @cell_i8
  %rok869 = icmp eq i1 %r869, false
  %mok869 = icmp eq i8 %m869, -38
  %ok869 = and i1 %rok869, %mok869
  call void @check(i1 %ok869, ptr @xor_new_sge_i8_name)
  store i8 90, ptr @cell_i8
  %r870 = call i1 @xor_new_sge_i8(ptr @cell_i8, i8 15)
  %m870 = load i8, ptr @cell_i8
  %rok870 = icmp eq i1 %r870, true
  %mok870 = icmp eq i8 %m870, 85
  %ok870 = and i1 %rok870, %mok870
  call void @check(i1 %ok870, ptr @xor_new_sge_i8_name)
  store i16 0, ptr @cell_i16
  %r871 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 0)
  %m871 = load i16, ptr @cell_i16
  %rok871 = icmp eq i1 %r871, false
  %mok871 = icmp eq i16 %m871, 0
  %ok871 = and i1 %rok871, %mok871
  call void @check(i1 %ok871, ptr @xor_new_sle_i16_name)
  store i16 0, ptr @cell_i16
  %r872 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 1)
  %m872 = load i16, ptr @cell_i16
  %rok872 = icmp eq i1 %r872, false
  %mok872 = icmp eq i16 %m872, 1
  %ok872 = and i1 %rok872, %mok872
  call void @check(i1 %ok872, ptr @xor_new_sle_i16_name)
  store i16 0, ptr @cell_i16
  %r873 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -1)
  %m873 = load i16, ptr @cell_i16
  %rok873 = icmp eq i1 %r873, true
  %mok873 = icmp eq i16 %m873, -1
  %ok873 = and i1 %rok873, %mok873
  call void @check(i1 %ok873, ptr @xor_new_sle_i16_name)
  store i16 0, ptr @cell_i16
  %r874 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m874 = load i16, ptr @cell_i16
  %rok874 = icmp eq i1 %r874, true
  %mok874 = icmp eq i16 %m874, -32768
  %ok874 = and i1 %rok874, %mok874
  call void @check(i1 %ok874, ptr @xor_new_sle_i16_name)
  store i16 0, ptr @cell_i16
  %r875 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 3855)
  %m875 = load i16, ptr @cell_i16
  %rok875 = icmp eq i1 %r875, false
  %mok875 = icmp eq i16 %m875, 3855
  %ok875 = and i1 %rok875, %mok875
  call void @check(i1 %ok875, ptr @xor_new_sle_i16_name)
  store i16 1, ptr @cell_i16
  %r876 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 0)
  %m876 = load i16, ptr @cell_i16
  %rok876 = icmp eq i1 %r876, false
  %mok876 = icmp eq i16 %m876, 1
  %ok876 = and i1 %rok876, %mok876
  call void @check(i1 %ok876, ptr @xor_new_sle_i16_name)
  store i16 1, ptr @cell_i16
  %r877 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 1)
  %m877 = load i16, ptr @cell_i16
  %rok877 = icmp eq i1 %r877, false
  %mok877 = icmp eq i16 %m877, 0
  %ok877 = and i1 %rok877, %mok877
  call void @check(i1 %ok877, ptr @xor_new_sle_i16_name)
  store i16 1, ptr @cell_i16
  %r878 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -1)
  %m878 = load i16, ptr @cell_i16
  %rok878 = icmp eq i1 %r878, true
  %mok878 = icmp eq i16 %m878, -2
  %ok878 = and i1 %rok878, %mok878
  call void @check(i1 %ok878, ptr @xor_new_sle_i16_name)
  store i16 1, ptr @cell_i16
  %r879 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m879 = load i16, ptr @cell_i16
  %rok879 = icmp eq i1 %r879, true
  %mok879 = icmp eq i16 %m879, -32767
  %ok879 = and i1 %rok879, %mok879
  call void @check(i1 %ok879, ptr @xor_new_sle_i16_name)
  store i16 1, ptr @cell_i16
  %r880 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 3855)
  %m880 = load i16, ptr @cell_i16
  %rok880 = icmp eq i1 %r880, false
  %mok880 = icmp eq i16 %m880, 3854
  %ok880 = and i1 %rok880, %mok880
  call void @check(i1 %ok880, ptr @xor_new_sle_i16_name)
  store i16 -1, ptr @cell_i16
  %r881 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 0)
  %m881 = load i16, ptr @cell_i16
  %rok881 = icmp eq i1 %r881, true
  %mok881 = icmp eq i16 %m881, -1
  %ok881 = and i1 %rok881, %mok881
  call void @check(i1 %ok881, ptr @xor_new_sle_i16_name)
  store i16 -1, ptr @cell_i16
  %r882 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 1)
  %m882 = load i16, ptr @cell_i16
  %rok882 = icmp eq i1 %r882, true
  %mok882 = icmp eq i16 %m882, -2
  %ok882 = and i1 %rok882, %mok882
  call void @check(i1 %ok882, ptr @xor_new_sle_i16_name)
  store i16 -1, ptr @cell_i16
  %r883 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -1)
  %m883 = load i16, ptr @cell_i16
  %rok883 = icmp eq i1 %r883, false
  %mok883 = icmp eq i16 %m883, 0
  %ok883 = and i1 %rok883, %mok883
  call void @check(i1 %ok883, ptr @xor_new_sle_i16_name)
  store i16 -1, ptr @cell_i16
  %r884 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m884 = load i16, ptr @cell_i16
  %rok884 = icmp eq i1 %r884, false
  %mok884 = icmp eq i16 %m884, 32767
  %ok884 = and i1 %rok884, %mok884
  call void @check(i1 %ok884, ptr @xor_new_sle_i16_name)
  store i16 -1, ptr @cell_i16
  %r885 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 3855)
  %m885 = load i16, ptr @cell_i16
  %rok885 = icmp eq i1 %r885, true
  %mok885 = icmp eq i16 %m885, -3856
  %ok885 = and i1 %rok885, %mok885
  call void @check(i1 %ok885, ptr @xor_new_sle_i16_name)
  store i16 -32768, ptr @cell_i16
  %r886 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 0)
  %m886 = load i16, ptr @cell_i16
  %rok886 = icmp eq i1 %r886, true
  %mok886 = icmp eq i16 %m886, -32768
  %ok886 = and i1 %rok886, %mok886
  call void @check(i1 %ok886, ptr @xor_new_sle_i16_name)
  store i16 -32768, ptr @cell_i16
  %r887 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 1)
  %m887 = load i16, ptr @cell_i16
  %rok887 = icmp eq i1 %r887, true
  %mok887 = icmp eq i16 %m887, -32767
  %ok887 = and i1 %rok887, %mok887
  call void @check(i1 %ok887, ptr @xor_new_sle_i16_name)
  store i16 -32768, ptr @cell_i16
  %r888 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -1)
  %m888 = load i16, ptr @cell_i16
  %rok888 = icmp eq i1 %r888, false
  %mok888 = icmp eq i16 %m888, 32767
  %ok888 = and i1 %rok888, %mok888
  call void @check(i1 %ok888, ptr @xor_new_sle_i16_name)
  store i16 -32768, ptr @cell_i16
  %r889 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m889 = load i16, ptr @cell_i16
  %rok889 = icmp eq i1 %r889, false
  %mok889 = icmp eq i16 %m889, 0
  %ok889 = and i1 %rok889, %mok889
  call void @check(i1 %ok889, ptr @xor_new_sle_i16_name)
  store i16 -32768, ptr @cell_i16
  %r890 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 3855)
  %m890 = load i16, ptr @cell_i16
  %rok890 = icmp eq i1 %r890, true
  %mok890 = icmp eq i16 %m890, -28913
  %ok890 = and i1 %rok890, %mok890
  call void @check(i1 %ok890, ptr @xor_new_sle_i16_name)
  store i16 32767, ptr @cell_i16
  %r891 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 0)
  %m891 = load i16, ptr @cell_i16
  %rok891 = icmp eq i1 %r891, false
  %mok891 = icmp eq i16 %m891, 32767
  %ok891 = and i1 %rok891, %mok891
  call void @check(i1 %ok891, ptr @xor_new_sle_i16_name)
  store i16 32767, ptr @cell_i16
  %r892 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 1)
  %m892 = load i16, ptr @cell_i16
  %rok892 = icmp eq i1 %r892, false
  %mok892 = icmp eq i16 %m892, 32766
  %ok892 = and i1 %rok892, %mok892
  call void @check(i1 %ok892, ptr @xor_new_sle_i16_name)
  store i16 32767, ptr @cell_i16
  %r893 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -1)
  %m893 = load i16, ptr @cell_i16
  %rok893 = icmp eq i1 %r893, true
  %mok893 = icmp eq i16 %m893, -32768
  %ok893 = and i1 %rok893, %mok893
  call void @check(i1 %ok893, ptr @xor_new_sle_i16_name)
  store i16 32767, ptr @cell_i16
  %r894 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m894 = load i16, ptr @cell_i16
  %rok894 = icmp eq i1 %r894, true
  %mok894 = icmp eq i16 %m894, -1
  %ok894 = and i1 %rok894, %mok894
  call void @check(i1 %ok894, ptr @xor_new_sle_i16_name)
  store i16 32767, ptr @cell_i16
  %r895 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 3855)
  %m895 = load i16, ptr @cell_i16
  %rok895 = icmp eq i1 %r895, false
  %mok895 = icmp eq i16 %m895, 28912
  %ok895 = and i1 %rok895, %mok895
  call void @check(i1 %ok895, ptr @xor_new_sle_i16_name)
  store i16 23130, ptr @cell_i16
  %r896 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 0)
  %m896 = load i16, ptr @cell_i16
  %rok896 = icmp eq i1 %r896, false
  %mok896 = icmp eq i16 %m896, 23130
  %ok896 = and i1 %rok896, %mok896
  call void @check(i1 %ok896, ptr @xor_new_sle_i16_name)
  store i16 23130, ptr @cell_i16
  %r897 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 1)
  %m897 = load i16, ptr @cell_i16
  %rok897 = icmp eq i1 %r897, false
  %mok897 = icmp eq i16 %m897, 23131
  %ok897 = and i1 %rok897, %mok897
  call void @check(i1 %ok897, ptr @xor_new_sle_i16_name)
  store i16 23130, ptr @cell_i16
  %r898 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -1)
  %m898 = load i16, ptr @cell_i16
  %rok898 = icmp eq i1 %r898, true
  %mok898 = icmp eq i16 %m898, -23131
  %ok898 = and i1 %rok898, %mok898
  call void @check(i1 %ok898, ptr @xor_new_sle_i16_name)
  store i16 23130, ptr @cell_i16
  %r899 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 -32768)
  %m899 = load i16, ptr @cell_i16
  %rok899 = icmp eq i1 %r899, true
  %mok899 = icmp eq i16 %m899, -9638
  %ok899 = and i1 %rok899, %mok899
  call void @check(i1 %ok899, ptr @xor_new_sle_i16_name)
  store i16 23130, ptr @cell_i16
  %r900 = call i1 @xor_new_sle_i16(ptr @cell_i16, i16 3855)
  %m900 = load i16, ptr @cell_i16
  %rok900 = icmp eq i1 %r900, false
  %mok900 = icmp eq i16 %m900, 21845
  %ok900 = and i1 %rok900, %mok900
  call void @check(i1 %ok900, ptr @xor_new_sle_i16_name)
  store i16 0, ptr @cell_i16
  %r901 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 0)
  %m901 = load i16, ptr @cell_i16
  %rok901 = icmp eq i1 %r901, true
  %mok901 = icmp eq i16 %m901, 0
  %ok901 = and i1 %rok901, %mok901
  call void @check(i1 %ok901, ptr @sub_old_eq_i16_name)
  store i16 0, ptr @cell_i16
  %r902 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 1)
  %m902 = load i16, ptr @cell_i16
  %rok902 = icmp eq i1 %r902, false
  %mok902 = icmp eq i16 %m902, -1
  %ok902 = and i1 %rok902, %mok902
  call void @check(i1 %ok902, ptr @sub_old_eq_i16_name)
  store i16 0, ptr @cell_i16
  %r903 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -1)
  %m903 = load i16, ptr @cell_i16
  %rok903 = icmp eq i1 %r903, false
  %mok903 = icmp eq i16 %m903, 1
  %ok903 = and i1 %rok903, %mok903
  call void @check(i1 %ok903, ptr @sub_old_eq_i16_name)
  store i16 0, ptr @cell_i16
  %r904 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -32768)
  %m904 = load i16, ptr @cell_i16
  %rok904 = icmp eq i1 %r904, false
  %mok904 = icmp eq i16 %m904, -32768
  %ok904 = and i1 %rok904, %mok904
  call void @check(i1 %ok904, ptr @sub_old_eq_i16_name)
  store i16 0, ptr @cell_i16
  %r905 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 3855)
  %m905 = load i16, ptr @cell_i16
  %rok905 = icmp eq i1 %r905, false
  %mok905 = icmp eq i16 %m905, -3855
  %ok905 = and i1 %rok905, %mok905
  call void @check(i1 %ok905, ptr @sub_old_eq_i16_name)
  store i16 1, ptr @cell_i16
  %r906 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 0)
  %m906 = load i16, ptr @cell_i16
  %rok906 = icmp eq i1 %r906, false
  %mok906 = icmp eq i16 %m906, 1
  %ok906 = and i1 %rok906, %mok906
  call void @check(i1 %ok906, ptr @sub_old_eq_i16_name)
  store i16 1, ptr @cell_i16
  %r907 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 1)
  %m907 = load i16, ptr @cell_i16
  %rok907 = icmp eq i1 %r907, true
  %mok907 = icmp eq i16 %m907, 0
  %ok907 = and i1 %rok907, %mok907
  call void @check(i1 %ok907, ptr @sub_old_eq_i16_name)
  store i16 1, ptr @cell_i16
  %r908 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -1)
  %m908 = load i16, ptr @cell_i16
  %rok908 = icmp eq i1 %r908, false
  %mok908 = icmp eq i16 %m908, 2
  %ok908 = and i1 %rok908, %mok908
  call void @check(i1 %ok908, ptr @sub_old_eq_i16_name)
  store i16 1, ptr @cell_i16
  %r909 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -32768)
  %m909 = load i16, ptr @cell_i16
  %rok909 = icmp eq i1 %r909, false
  %mok909 = icmp eq i16 %m909, -32767
  %ok909 = and i1 %rok909, %mok909
  call void @check(i1 %ok909, ptr @sub_old_eq_i16_name)
  store i16 1, ptr @cell_i16
  %r910 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 3855)
  %m910 = load i16, ptr @cell_i16
  %rok910 = icmp eq i1 %r910, false
  %mok910 = icmp eq i16 %m910, -3854
  %ok910 = and i1 %rok910, %mok910
  call void @check(i1 %ok910, ptr @sub_old_eq_i16_name)
  store i16 -1, ptr @cell_i16
  %r911 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 0)
  %m911 = load i16, ptr @cell_i16
  %rok911 = icmp eq i1 %r911, false
  %mok911 = icmp eq i16 %m911, -1
  %ok911 = and i1 %rok911, %mok911
  call void @check(i1 %ok911, ptr @sub_old_eq_i16_name)
  store i16 -1, ptr @cell_i16
  %r912 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 1)
  %m912 = load i16, ptr @cell_i16
  %rok912 = icmp eq i1 %r912, false
  %mok912 = icmp eq i16 %m912, -2
  %ok912 = and i1 %rok912, %mok912
  call void @check(i1 %ok912, ptr @sub_old_eq_i16_name)
  store i16 -1, ptr @cell_i16
  %r913 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -1)
  %m913 = load i16, ptr @cell_i16
  %rok913 = icmp eq i1 %r913, true
  %mok913 = icmp eq i16 %m913, 0
  %ok913 = and i1 %rok913, %mok913
  call void @check(i1 %ok913, ptr @sub_old_eq_i16_name)
  store i16 -1, ptr @cell_i16
  %r914 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -32768)
  %m914 = load i16, ptr @cell_i16
  %rok914 = icmp eq i1 %r914, false
  %mok914 = icmp eq i16 %m914, 32767
  %ok914 = and i1 %rok914, %mok914
  call void @check(i1 %ok914, ptr @sub_old_eq_i16_name)
  store i16 -1, ptr @cell_i16
  %r915 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 3855)
  %m915 = load i16, ptr @cell_i16
  %rok915 = icmp eq i1 %r915, false
  %mok915 = icmp eq i16 %m915, -3856
  %ok915 = and i1 %rok915, %mok915
  call void @check(i1 %ok915, ptr @sub_old_eq_i16_name)
  store i16 -32768, ptr @cell_i16
  %r916 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 0)
  %m916 = load i16, ptr @cell_i16
  %rok916 = icmp eq i1 %r916, false
  %mok916 = icmp eq i16 %m916, -32768
  %ok916 = and i1 %rok916, %mok916
  call void @check(i1 %ok916, ptr @sub_old_eq_i16_name)
  store i16 -32768, ptr @cell_i16
  %r917 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 1)
  %m917 = load i16, ptr @cell_i16
  %rok917 = icmp eq i1 %r917, false
  %mok917 = icmp eq i16 %m917, 32767
  %ok917 = and i1 %rok917, %mok917
  call void @check(i1 %ok917, ptr @sub_old_eq_i16_name)
  store i16 -32768, ptr @cell_i16
  %r918 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -1)
  %m918 = load i16, ptr @cell_i16
  %rok918 = icmp eq i1 %r918, false
  %mok918 = icmp eq i16 %m918, -32767
  %ok918 = and i1 %rok918, %mok918
  call void @check(i1 %ok918, ptr @sub_old_eq_i16_name)
  store i16 -32768, ptr @cell_i16
  %r919 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -32768)
  %m919 = load i16, ptr @cell_i16
  %rok919 = icmp eq i1 %r919, true
  %mok919 = icmp eq i16 %m919, 0
  %ok919 = and i1 %rok919, %mok919
  call void @check(i1 %ok919, ptr @sub_old_eq_i16_name)
  store i16 -32768, ptr @cell_i16
  %r920 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 3855)
  %m920 = load i16, ptr @cell_i16
  %rok920 = icmp eq i1 %r920, false
  %mok920 = icmp eq i16 %m920, 28913
  %ok920 = and i1 %rok920, %mok920
  call void @check(i1 %ok920, ptr @sub_old_eq_i16_name)
  store i16 32767, ptr @cell_i16
  %r921 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 0)
  %m921 = load i16, ptr @cell_i16
  %rok921 = icmp eq i1 %r921, false
  %mok921 = icmp eq i16 %m921, 32767
  %ok921 = and i1 %rok921, %mok921
  call void @check(i1 %ok921, ptr @sub_old_eq_i16_name)
  store i16 32767, ptr @cell_i16
  %r922 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 1)
  %m922 = load i16, ptr @cell_i16
  %rok922 = icmp eq i1 %r922, false
  %mok922 = icmp eq i16 %m922, 32766
  %ok922 = and i1 %rok922, %mok922
  call void @check(i1 %ok922, ptr @sub_old_eq_i16_name)
  store i16 32767, ptr @cell_i16
  %r923 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -1)
  %m923 = load i16, ptr @cell_i16
  %rok923 = icmp eq i1 %r923, false
  %mok923 = icmp eq i16 %m923, -32768
  %ok923 = and i1 %rok923, %mok923
  call void @check(i1 %ok923, ptr @sub_old_eq_i16_name)
  store i16 32767, ptr @cell_i16
  %r924 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -32768)
  %m924 = load i16, ptr @cell_i16
  %rok924 = icmp eq i1 %r924, false
  %mok924 = icmp eq i16 %m924, -1
  %ok924 = and i1 %rok924, %mok924
  call void @check(i1 %ok924, ptr @sub_old_eq_i16_name)
  store i16 32767, ptr @cell_i16
  %r925 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 3855)
  %m925 = load i16, ptr @cell_i16
  %rok925 = icmp eq i1 %r925, false
  %mok925 = icmp eq i16 %m925, 28912
  %ok925 = and i1 %rok925, %mok925
  call void @check(i1 %ok925, ptr @sub_old_eq_i16_name)
  store i16 23130, ptr @cell_i16
  %r926 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 0)
  %m926 = load i16, ptr @cell_i16
  %rok926 = icmp eq i1 %r926, false
  %mok926 = icmp eq i16 %m926, 23130
  %ok926 = and i1 %rok926, %mok926
  call void @check(i1 %ok926, ptr @sub_old_eq_i16_name)
  store i16 23130, ptr @cell_i16
  %r927 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 1)
  %m927 = load i16, ptr @cell_i16
  %rok927 = icmp eq i1 %r927, false
  %mok927 = icmp eq i16 %m927, 23129
  %ok927 = and i1 %rok927, %mok927
  call void @check(i1 %ok927, ptr @sub_old_eq_i16_name)
  store i16 23130, ptr @cell_i16
  %r928 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -1)
  %m928 = load i16, ptr @cell_i16
  %rok928 = icmp eq i1 %r928, false
  %mok928 = icmp eq i16 %m928, 23131
  %ok928 = and i1 %rok928, %mok928
  call void @check(i1 %ok928, ptr @sub_old_eq_i16_name)
  store i16 23130, ptr @cell_i16
  %r929 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 -32768)
  %m929 = load i16, ptr @cell_i16
  %rok929 = icmp eq i1 %r929, false
  %mok929 = icmp eq i16 %m929, -9638
  %ok929 = and i1 %rok929, %mok929
  call void @check(i1 %ok929, ptr @sub_old_eq_i16_name)
  store i16 23130, ptr @cell_i16
  %r930 = call i1 @sub_old_eq_i16(ptr @cell_i16, i16 3855)
  %m930 = load i16, ptr @cell_i16
  %rok930 = icmp eq i1 %r930, false
  %mok930 = icmp eq i16 %m930, 19275
  %ok930 = and i1 %rok930, %mok930
  call void @check(i1 %ok930, ptr @sub_old_eq_i16_name)
  store i16 0, ptr @cell_i16
  %r931 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 0)
  %m931 = load i16, ptr @cell_i16
  %rok931 = icmp eq i1 %r931, false
  %mok931 = icmp eq i16 %m931, 0
  %ok931 = and i1 %rok931, %mok931
  call void @check(i1 %ok931, ptr @xor_old_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r932 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 1)
  %m932 = load i16, ptr @cell_i16
  %rok932 = icmp eq i1 %r932, true
  %mok932 = icmp eq i16 %m932, 1
  %ok932 = and i1 %rok932, %mok932
  call void @check(i1 %ok932, ptr @xor_old_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r933 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -1)
  %m933 = load i16, ptr @cell_i16
  %rok933 = icmp eq i1 %r933, true
  %mok933 = icmp eq i16 %m933, -1
  %ok933 = and i1 %rok933, %mok933
  call void @check(i1 %ok933, ptr @xor_old_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r934 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -32768)
  %m934 = load i16, ptr @cell_i16
  %rok934 = icmp eq i1 %r934, true
  %mok934 = icmp eq i16 %m934, -32768
  %ok934 = and i1 %rok934, %mok934
  call void @check(i1 %ok934, ptr @xor_old_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r935 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 3855)
  %m935 = load i16, ptr @cell_i16
  %rok935 = icmp eq i1 %r935, true
  %mok935 = icmp eq i16 %m935, 3855
  %ok935 = and i1 %rok935, %mok935
  call void @check(i1 %ok935, ptr @xor_old_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r936 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 0)
  %m936 = load i16, ptr @cell_i16
  %rok936 = icmp eq i1 %r936, true
  %mok936 = icmp eq i16 %m936, 1
  %ok936 = and i1 %rok936, %mok936
  call void @check(i1 %ok936, ptr @xor_old_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r937 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 1)
  %m937 = load i16, ptr @cell_i16
  %rok937 = icmp eq i1 %r937, false
  %mok937 = icmp eq i16 %m937, 0
  %ok937 = and i1 %rok937, %mok937
  call void @check(i1 %ok937, ptr @xor_old_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r938 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -1)
  %m938 = load i16, ptr @cell_i16
  %rok938 = icmp eq i1 %r938, true
  %mok938 = icmp eq i16 %m938, -2
  %ok938 = and i1 %rok938, %mok938
  call void @check(i1 %ok938, ptr @xor_old_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r939 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -32768)
  %m939 = load i16, ptr @cell_i16
  %rok939 = icmp eq i1 %r939, true
  %mok939 = icmp eq i16 %m939, -32767
  %ok939 = and i1 %rok939, %mok939
  call void @check(i1 %ok939, ptr @xor_old_ne_i16_name)
  store i16 1, ptr @cell_i16
  %r940 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 3855)
  %m940 = load i16, ptr @cell_i16
  %rok940 = icmp eq i1 %r940, true
  %mok940 = icmp eq i16 %m940, 3854
  %ok940 = and i1 %rok940, %mok940
  call void @check(i1 %ok940, ptr @xor_old_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r941 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 0)
  %m941 = load i16, ptr @cell_i16
  %rok941 = icmp eq i1 %r941, true
  %mok941 = icmp eq i16 %m941, -1
  %ok941 = and i1 %rok941, %mok941
  call void @check(i1 %ok941, ptr @xor_old_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r942 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 1)
  %m942 = load i16, ptr @cell_i16
  %rok942 = icmp eq i1 %r942, true
  %mok942 = icmp eq i16 %m942, -2
  %ok942 = and i1 %rok942, %mok942
  call void @check(i1 %ok942, ptr @xor_old_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r943 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -1)
  %m943 = load i16, ptr @cell_i16
  %rok943 = icmp eq i1 %r943, false
  %mok943 = icmp eq i16 %m943, 0
  %ok943 = and i1 %rok943, %mok943
  call void @check(i1 %ok943, ptr @xor_old_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r944 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -32768)
  %m944 = load i16, ptr @cell_i16
  %rok944 = icmp eq i1 %r944, true
  %mok944 = icmp eq i16 %m944, 32767
  %ok944 = and i1 %rok944, %mok944
  call void @check(i1 %ok944, ptr @xor_old_ne_i16_name)
  store i16 -1, ptr @cell_i16
  %r945 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 3855)
  %m945 = load i16, ptr @cell_i16
  %rok945 = icmp eq i1 %r945, true
  %mok945 = icmp eq i16 %m945, -3856
  %ok945 = and i1 %rok945, %mok945
  call void @check(i1 %ok945, ptr @xor_old_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r946 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 0)
  %m946 = load i16, ptr @cell_i16
  %rok946 = icmp eq i1 %r946, true
  %mok946 = icmp eq i16 %m946, -32768
  %ok946 = and i1 %rok946, %mok946
  call void @check(i1 %ok946, ptr @xor_old_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r947 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 1)
  %m947 = load i16, ptr @cell_i16
  %rok947 = icmp eq i1 %r947, true
  %mok947 = icmp eq i16 %m947, -32767
  %ok947 = and i1 %rok947, %mok947
  call void @check(i1 %ok947, ptr @xor_old_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r948 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -1)
  %m948 = load i16, ptr @cell_i16
  %rok948 = icmp eq i1 %r948, true
  %mok948 = icmp eq i16 %m948, 32767
  %ok948 = and i1 %rok948, %mok948
  call void @check(i1 %ok948, ptr @xor_old_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r949 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -32768)
  %m949 = load i16, ptr @cell_i16
  %rok949 = icmp eq i1 %r949, false
  %mok949 = icmp eq i16 %m949, 0
  %ok949 = and i1 %rok949, %mok949
  call void @check(i1 %ok949, ptr @xor_old_ne_i16_name)
  store i16 -32768, ptr @cell_i16
  %r950 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 3855)
  %m950 = load i16, ptr @cell_i16
  %rok950 = icmp eq i1 %r950, true
  %mok950 = icmp eq i16 %m950, -28913
  %ok950 = and i1 %rok950, %mok950
  call void @check(i1 %ok950, ptr @xor_old_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r951 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 0)
  %m951 = load i16, ptr @cell_i16
  %rok951 = icmp eq i1 %r951, true
  %mok951 = icmp eq i16 %m951, 32767
  %ok951 = and i1 %rok951, %mok951
  call void @check(i1 %ok951, ptr @xor_old_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r952 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 1)
  %m952 = load i16, ptr @cell_i16
  %rok952 = icmp eq i1 %r952, true
  %mok952 = icmp eq i16 %m952, 32766
  %ok952 = and i1 %rok952, %mok952
  call void @check(i1 %ok952, ptr @xor_old_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r953 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -1)
  %m953 = load i16, ptr @cell_i16
  %rok953 = icmp eq i1 %r953, true
  %mok953 = icmp eq i16 %m953, -32768
  %ok953 = and i1 %rok953, %mok953
  call void @check(i1 %ok953, ptr @xor_old_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r954 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -32768)
  %m954 = load i16, ptr @cell_i16
  %rok954 = icmp eq i1 %r954, true
  %mok954 = icmp eq i16 %m954, -1
  %ok954 = and i1 %rok954, %mok954
  call void @check(i1 %ok954, ptr @xor_old_ne_i16_name)
  store i16 32767, ptr @cell_i16
  %r955 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 3855)
  %m955 = load i16, ptr @cell_i16
  %rok955 = icmp eq i1 %r955, true
  %mok955 = icmp eq i16 %m955, 28912
  %ok955 = and i1 %rok955, %mok955
  call void @check(i1 %ok955, ptr @xor_old_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r956 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 0)
  %m956 = load i16, ptr @cell_i16
  %rok956 = icmp eq i1 %r956, true
  %mok956 = icmp eq i16 %m956, 23130
  %ok956 = and i1 %rok956, %mok956
  call void @check(i1 %ok956, ptr @xor_old_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r957 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 1)
  %m957 = load i16, ptr @cell_i16
  %rok957 = icmp eq i1 %r957, true
  %mok957 = icmp eq i16 %m957, 23131
  %ok957 = and i1 %rok957, %mok957
  call void @check(i1 %ok957, ptr @xor_old_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r958 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -1)
  %m958 = load i16, ptr @cell_i16
  %rok958 = icmp eq i1 %r958, true
  %mok958 = icmp eq i16 %m958, -23131
  %ok958 = and i1 %rok958, %mok958
  call void @check(i1 %ok958, ptr @xor_old_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r959 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 -32768)
  %m959 = load i16, ptr @cell_i16
  %rok959 = icmp eq i1 %r959, true
  %mok959 = icmp eq i16 %m959, -9638
  %ok959 = and i1 %rok959, %mok959
  call void @check(i1 %ok959, ptr @xor_old_ne_i16_name)
  store i16 23130, ptr @cell_i16
  %r960 = call i1 @xor_old_ne_i16(ptr @cell_i16, i16 3855)
  %m960 = load i16, ptr @cell_i16
  %rok960 = icmp eq i1 %r960, true
  %mok960 = icmp eq i16 %m960, 21845
  %ok960 = and i1 %rok960, %mok960
  call void @check(i1 %ok960, ptr @xor_old_ne_i16_name)
  store i16 0, ptr @cell_i16
  %r961 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 0)
  %m961 = load i16, ptr @cell_i16
  %rok961 = icmp eq i1 %r961, true
  %mok961 = icmp eq i16 %m961, 0
  %ok961 = and i1 %rok961, %mok961
  call void @check(i1 %ok961, ptr @add_old_neg_i16_name)
  store i16 0, ptr @cell_i16
  %r962 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 1)
  %m962 = load i16, ptr @cell_i16
  %rok962 = icmp eq i1 %r962, false
  %mok962 = icmp eq i16 %m962, 1
  %ok962 = and i1 %rok962, %mok962
  call void @check(i1 %ok962, ptr @add_old_neg_i16_name)
  store i16 0, ptr @cell_i16
  %r963 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -1)
  %m963 = load i16, ptr @cell_i16
  %rok963 = icmp eq i1 %r963, false
  %mok963 = icmp eq i16 %m963, -1
  %ok963 = and i1 %rok963, %mok963
  call void @check(i1 %ok963, ptr @add_old_neg_i16_name)
  store i16 0, ptr @cell_i16
  %r964 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -32768)
  %m964 = load i16, ptr @cell_i16
  %rok964 = icmp eq i1 %r964, false
  %mok964 = icmp eq i16 %m964, -32768
  %ok964 = and i1 %rok964, %mok964
  call void @check(i1 %ok964, ptr @add_old_neg_i16_name)
  store i16 0, ptr @cell_i16
  %r965 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 3855)
  %m965 = load i16, ptr @cell_i16
  %rok965 = icmp eq i1 %r965, false
  %mok965 = icmp eq i16 %m965, 3855
  %ok965 = and i1 %rok965, %mok965
  call void @check(i1 %ok965, ptr @add_old_neg_i16_name)
  store i16 1, ptr @cell_i16
  %r966 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 0)
  %m966 = load i16, ptr @cell_i16
  %rok966 = icmp eq i1 %r966, false
  %mok966 = icmp eq i16 %m966, 1
  %ok966 = and i1 %rok966, %mok966
  call void @check(i1 %ok966, ptr @add_old_neg_i16_name)
  store i16 1, ptr @cell_i16
  %r967 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 1)
  %m967 = load i16, ptr @cell_i16
  %rok967 = icmp eq i1 %r967, false
  %mok967 = icmp eq i16 %m967, 2
  %ok967 = and i1 %rok967, %mok967
  call void @check(i1 %ok967, ptr @add_old_neg_i16_name)
  store i16 1, ptr @cell_i16
  %r968 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -1)
  %m968 = load i16, ptr @cell_i16
  %rok968 = icmp eq i1 %r968, true
  %mok968 = icmp eq i16 %m968, 0
  %ok968 = and i1 %rok968, %mok968
  call void @check(i1 %ok968, ptr @add_old_neg_i16_name)
  store i16 1, ptr @cell_i16
  %r969 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -32768)
  %m969 = load i16, ptr @cell_i16
  %rok969 = icmp eq i1 %r969, false
  %mok969 = icmp eq i16 %m969, -32767
  %ok969 = and i1 %rok969, %mok969
  call void @check(i1 %ok969, ptr @add_old_neg_i16_name)
  store i16 1, ptr @cell_i16
  %r970 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 3855)
  %m970 = load i16, ptr @cell_i16
  %rok970 = icmp eq i1 %r970, false
  %mok970 = icmp eq i16 %m970, 3856
  %ok970 = and i1 %rok970, %mok970
  call void @check(i1 %ok970, ptr @add_old_neg_i16_name)
  store i16 -1, ptr @cell_i16
  %r971 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 0)
  %m971 = load i16, ptr @cell_i16
  %rok971 = icmp eq i1 %r971, false
  %mok971 = icmp eq i16 %m971, -1
  %ok971 = and i1 %rok971, %mok971
  call void @check(i1 %ok971, ptr @add_old_neg_i16_name)
  store i16 -1, ptr @cell_i16
  %r972 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 1)
  %m972 = load i16, ptr @cell_i16
  %rok972 = icmp eq i1 %r972, true
  %mok972 = icmp eq i16 %m972, 0
  %ok972 = and i1 %rok972, %mok972
  call void @check(i1 %ok972, ptr @add_old_neg_i16_name)
  store i16 -1, ptr @cell_i16
  %r973 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -1)
  %m973 = load i16, ptr @cell_i16
  %rok973 = icmp eq i1 %r973, false
  %mok973 = icmp eq i16 %m973, -2
  %ok973 = and i1 %rok973, %mok973
  call void @check(i1 %ok973, ptr @add_old_neg_i16_name)
  store i16 -1, ptr @cell_i16
  %r974 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -32768)
  %m974 = load i16, ptr @cell_i16
  %rok974 = icmp eq i1 %r974, false
  %mok974 = icmp eq i16 %m974, 32767
  %ok974 = and i1 %rok974, %mok974
  call void @check(i1 %ok974, ptr @add_old_neg_i16_name)
  store i16 -1, ptr @cell_i16
  %r975 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 3855)
  %m975 = load i16, ptr @cell_i16
  %rok975 = icmp eq i1 %r975, false
  %mok975 = icmp eq i16 %m975, 3854
  %ok975 = and i1 %rok975, %mok975
  call void @check(i1 %ok975, ptr @add_old_neg_i16_name)
  store i16 -32768, ptr @cell_i16
  %r976 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 0)
  %m976 = load i16, ptr @cell_i16
  %rok976 = icmp eq i1 %r976, false
  %mok976 = icmp eq i16 %m976, -32768
  %ok976 = and i1 %rok976, %mok976
  call void @check(i1 %ok976, ptr @add_old_neg_i16_name)
  store i16 -32768, ptr @cell_i16
  %r977 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 1)
  %m977 = load i16, ptr @cell_i16
  %rok977 = icmp eq i1 %r977, false
  %mok977 = icmp eq i16 %m977, -32767
  %ok977 = and i1 %rok977, %mok977
  call void @check(i1 %ok977, ptr @add_old_neg_i16_name)
  store i16 -32768, ptr @cell_i16
  %r978 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -1)
  %m978 = load i16, ptr @cell_i16
  %rok978 = icmp eq i1 %r978, false
  %mok978 = icmp eq i16 %m978, 32767
  %ok978 = and i1 %rok978, %mok978
  call void @check(i1 %ok978, ptr @add_old_neg_i16_name)
  store i16 -32768, ptr @cell_i16
  %r979 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -32768)
  %m979 = load i16, ptr @cell_i16
  %rok979 = icmp eq i1 %r979, true
  %mok979 = icmp eq i16 %m979, 0
  %ok979 = and i1 %rok979, %mok979
  call void @check(i1 %ok979, ptr @add_old_neg_i16_name)
  store i16 -32768, ptr @cell_i16
  %r980 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 3855)
  %m980 = load i16, ptr @cell_i16
  %rok980 = icmp eq i1 %r980, false
  %mok980 = icmp eq i16 %m980, -28913
  %ok980 = and i1 %rok980, %mok980
  call void @check(i1 %ok980, ptr @add_old_neg_i16_name)
  store i16 32767, ptr @cell_i16
  %r981 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 0)
  %m981 = load i16, ptr @cell_i16
  %rok981 = icmp eq i1 %r981, false
  %mok981 = icmp eq i16 %m981, 32767
  %ok981 = and i1 %rok981, %mok981
  call void @check(i1 %ok981, ptr @add_old_neg_i16_name)
  store i16 32767, ptr @cell_i16
  %r982 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 1)
  %m982 = load i16, ptr @cell_i16
  %rok982 = icmp eq i1 %r982, false
  %mok982 = icmp eq i16 %m982, -32768
  %ok982 = and i1 %rok982, %mok982
  call void @check(i1 %ok982, ptr @add_old_neg_i16_name)
  store i16 32767, ptr @cell_i16
  %r983 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -1)
  %m983 = load i16, ptr @cell_i16
  %rok983 = icmp eq i1 %r983, false
  %mok983 = icmp eq i16 %m983, 32766
  %ok983 = and i1 %rok983, %mok983
  call void @check(i1 %ok983, ptr @add_old_neg_i16_name)
  store i16 32767, ptr @cell_i16
  %r984 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -32768)
  %m984 = load i16, ptr @cell_i16
  %rok984 = icmp eq i1 %r984, false
  %mok984 = icmp eq i16 %m984, -1
  %ok984 = and i1 %rok984, %mok984
  call void @check(i1 %ok984, ptr @add_old_neg_i16_name)
  store i16 32767, ptr @cell_i16
  %r985 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 3855)
  %m985 = load i16, ptr @cell_i16
  %rok985 = icmp eq i1 %r985, false
  %mok985 = icmp eq i16 %m985, -28914
  %ok985 = and i1 %rok985, %mok985
  call void @check(i1 %ok985, ptr @add_old_neg_i16_name)
  store i16 23130, ptr @cell_i16
  %r986 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 0)
  %m986 = load i16, ptr @cell_i16
  %rok986 = icmp eq i1 %r986, false
  %mok986 = icmp eq i16 %m986, 23130
  %ok986 = and i1 %rok986, %mok986
  call void @check(i1 %ok986, ptr @add_old_neg_i16_name)
  store i16 23130, ptr @cell_i16
  %r987 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 1)
  %m987 = load i16, ptr @cell_i16
  %rok987 = icmp eq i1 %r987, false
  %mok987 = icmp eq i16 %m987, 23131
  %ok987 = and i1 %rok987, %mok987
  call void @check(i1 %ok987, ptr @add_old_neg_i16_name)
  store i16 23130, ptr @cell_i16
  %r988 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -1)
  %m988 = load i16, ptr @cell_i16
  %rok988 = icmp eq i1 %r988, false
  %mok988 = icmp eq i16 %m988, 23129
  %ok988 = and i1 %rok988, %mok988
  call void @check(i1 %ok988, ptr @add_old_neg_i16_name)
  store i16 23130, ptr @cell_i16
  %r989 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 -32768)
  %m989 = load i16, ptr @cell_i16
  %rok989 = icmp eq i1 %r989, false
  %mok989 = icmp eq i16 %m989, -9638
  %ok989 = and i1 %rok989, %mok989
  call void @check(i1 %ok989, ptr @add_old_neg_i16_name)
  store i16 23130, ptr @cell_i16
  %r990 = call i1 @add_old_neg_i16(ptr @cell_i16, i16 3855)
  %m990 = load i16, ptr @cell_i16
  %rok990 = icmp eq i1 %r990, false
  %mok990 = icmp eq i16 %m990, 26985
  %ok990 = and i1 %rok990, %mok990
  call void @check(i1 %ok990, ptr @add_old_neg_i16_name)
  store i32 0, ptr @cell_i32
  %r991 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 0)
  %m991 = load i32, ptr @cell_i32
  %rok991 = icmp eq i1 %r991, true
  %mok991 = icmp eq i32 %m991, 0
  %ok991 = and i1 %rok991, %mok991
  call void @check(i1 %ok991, ptr @sub_old_eq_i32_name)
  store i32 0, ptr @cell_i32
  %r992 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 1)
  %m992 = load i32, ptr @cell_i32
  %rok992 = icmp eq i1 %r992, false
  %mok992 = icmp eq i32 %m992, -1
  %ok992 = and i1 %rok992, %mok992
  call void @check(i1 %ok992, ptr @sub_old_eq_i32_name)
  store i32 0, ptr @cell_i32
  %r993 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -1)
  %m993 = load i32, ptr @cell_i32
  %rok993 = icmp eq i1 %r993, false
  %mok993 = icmp eq i32 %m993, 1
  %ok993 = and i1 %rok993, %mok993
  call void @check(i1 %ok993, ptr @sub_old_eq_i32_name)
  store i32 0, ptr @cell_i32
  %r994 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m994 = load i32, ptr @cell_i32
  %rok994 = icmp eq i1 %r994, false
  %mok994 = icmp eq i32 %m994, -2147483648
  %ok994 = and i1 %rok994, %mok994
  call void @check(i1 %ok994, ptr @sub_old_eq_i32_name)
  store i32 0, ptr @cell_i32
  %r995 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 252645135)
  %m995 = load i32, ptr @cell_i32
  %rok995 = icmp eq i1 %r995, false
  %mok995 = icmp eq i32 %m995, -252645135
  %ok995 = and i1 %rok995, %mok995
  call void @check(i1 %ok995, ptr @sub_old_eq_i32_name)
  store i32 1, ptr @cell_i32
  %r996 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 0)
  %m996 = load i32, ptr @cell_i32
  %rok996 = icmp eq i1 %r996, false
  %mok996 = icmp eq i32 %m996, 1
  %ok996 = and i1 %rok996, %mok996
  call void @check(i1 %ok996, ptr @sub_old_eq_i32_name)
  store i32 1, ptr @cell_i32
  %r997 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 1)
  %m997 = load i32, ptr @cell_i32
  %rok997 = icmp eq i1 %r997, true
  %mok997 = icmp eq i32 %m997, 0
  %ok997 = and i1 %rok997, %mok997
  call void @check(i1 %ok997, ptr @sub_old_eq_i32_name)
  store i32 1, ptr @cell_i32
  %r998 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -1)
  %m998 = load i32, ptr @cell_i32
  %rok998 = icmp eq i1 %r998, false
  %mok998 = icmp eq i32 %m998, 2
  %ok998 = and i1 %rok998, %mok998
  call void @check(i1 %ok998, ptr @sub_old_eq_i32_name)
  store i32 1, ptr @cell_i32
  %r999 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m999 = load i32, ptr @cell_i32
  %rok999 = icmp eq i1 %r999, false
  %mok999 = icmp eq i32 %m999, -2147483647
  %ok999 = and i1 %rok999, %mok999
  call void @check(i1 %ok999, ptr @sub_old_eq_i32_name)
  store i32 1, ptr @cell_i32
  %r1000 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 252645135)
  %m1000 = load i32, ptr @cell_i32
  %rok1000 = icmp eq i1 %r1000, false
  %mok1000 = icmp eq i32 %m1000, -252645134
  %ok1000 = and i1 %rok1000, %mok1000
  call void @check(i1 %ok1000, ptr @sub_old_eq_i32_name)
  store i32 -1, ptr @cell_i32
  %r1001 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 0)
  %m1001 = load i32, ptr @cell_i32
  %rok1001 = icmp eq i1 %r1001, false
  %mok1001 = icmp eq i32 %m1001, -1
  %ok1001 = and i1 %rok1001, %mok1001
  call void @check(i1 %ok1001, ptr @sub_old_eq_i32_name)
  store i32 -1, ptr @cell_i32
  %r1002 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 1)
  %m1002 = load i32, ptr @cell_i32
  %rok1002 = icmp eq i1 %r1002, false
  %mok1002 = icmp eq i32 %m1002, -2
  %ok1002 = and i1 %rok1002, %mok1002
  call void @check(i1 %ok1002, ptr @sub_old_eq_i32_name)
  store i32 -1, ptr @cell_i32
  %r1003 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -1)
  %m1003 = load i32, ptr @cell_i32
  %rok1003 = icmp eq i1 %r1003, true
  %mok1003 = icmp eq i32 %m1003, 0
  %ok1003 = and i1 %rok1003, %mok1003
  call void @check(i1 %ok1003, ptr @sub_old_eq_i32_name)
  store i32 -1, ptr @cell_i32
  %r1004 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m1004 = load i32, ptr @cell_i32
  %rok1004 = icmp eq i1 %r1004, false
  %mok1004 = icmp eq i32 %m1004, 2147483647
  %ok1004 = and i1 %rok1004, %mok1004
  call void @check(i1 %ok1004, ptr @sub_old_eq_i32_name)
  store i32 -1, ptr @cell_i32
  %r1005 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 252645135)
  %m1005 = load i32, ptr @cell_i32
  %rok1005 = icmp eq i1 %r1005, false
  %mok1005 = icmp eq i32 %m1005, -252645136
  %ok1005 = and i1 %rok1005, %mok1005
  call void @check(i1 %ok1005, ptr @sub_old_eq_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1006 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 0)
  %m1006 = load i32, ptr @cell_i32
  %rok1006 = icmp eq i1 %r1006, false
  %mok1006 = icmp eq i32 %m1006, -2147483648
  %ok1006 = and i1 %rok1006, %mok1006
  call void @check(i1 %ok1006, ptr @sub_old_eq_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1007 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 1)
  %m1007 = load i32, ptr @cell_i32
  %rok1007 = icmp eq i1 %r1007, false
  %mok1007 = icmp eq i32 %m1007, 2147483647
  %ok1007 = and i1 %rok1007, %mok1007
  call void @check(i1 %ok1007, ptr @sub_old_eq_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1008 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -1)
  %m1008 = load i32, ptr @cell_i32
  %rok1008 = icmp eq i1 %r1008, false
  %mok1008 = icmp eq i32 %m1008, -2147483647
  %ok1008 = and i1 %rok1008, %mok1008
  call void @check(i1 %ok1008, ptr @sub_old_eq_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1009 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m1009 = load i32, ptr @cell_i32
  %rok1009 = icmp eq i1 %r1009, true
  %mok1009 = icmp eq i32 %m1009, 0
  %ok1009 = and i1 %rok1009, %mok1009
  call void @check(i1 %ok1009, ptr @sub_old_eq_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1010 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 252645135)
  %m1010 = load i32, ptr @cell_i32
  %rok1010 = icmp eq i1 %r1010, false
  %mok1010 = icmp eq i32 %m1010, 1894838513
  %ok1010 = and i1 %rok1010, %mok1010
  call void @check(i1 %ok1010, ptr @sub_old_eq_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1011 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 0)
  %m1011 = load i32, ptr @cell_i32
  %rok1011 = icmp eq i1 %r1011, false
  %mok1011 = icmp eq i32 %m1011, 2147483647
  %ok1011 = and i1 %rok1011, %mok1011
  call void @check(i1 %ok1011, ptr @sub_old_eq_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1012 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 1)
  %m1012 = load i32, ptr @cell_i32
  %rok1012 = icmp eq i1 %r1012, false
  %mok1012 = icmp eq i32 %m1012, 2147483646
  %ok1012 = and i1 %rok1012, %mok1012
  call void @check(i1 %ok1012, ptr @sub_old_eq_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1013 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -1)
  %m1013 = load i32, ptr @cell_i32
  %rok1013 = icmp eq i1 %r1013, false
  %mok1013 = icmp eq i32 %m1013, -2147483648
  %ok1013 = and i1 %rok1013, %mok1013
  call void @check(i1 %ok1013, ptr @sub_old_eq_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1014 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m1014 = load i32, ptr @cell_i32
  %rok1014 = icmp eq i1 %r1014, false
  %mok1014 = icmp eq i32 %m1014, -1
  %ok1014 = and i1 %rok1014, %mok1014
  call void @check(i1 %ok1014, ptr @sub_old_eq_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1015 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 252645135)
  %m1015 = load i32, ptr @cell_i32
  %rok1015 = icmp eq i1 %r1015, false
  %mok1015 = icmp eq i32 %m1015, 1894838512
  %ok1015 = and i1 %rok1015, %mok1015
  call void @check(i1 %ok1015, ptr @sub_old_eq_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1016 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 0)
  %m1016 = load i32, ptr @cell_i32
  %rok1016 = icmp eq i1 %r1016, false
  %mok1016 = icmp eq i32 %m1016, 1515870810
  %ok1016 = and i1 %rok1016, %mok1016
  call void @check(i1 %ok1016, ptr @sub_old_eq_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1017 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 1)
  %m1017 = load i32, ptr @cell_i32
  %rok1017 = icmp eq i1 %r1017, false
  %mok1017 = icmp eq i32 %m1017, 1515870809
  %ok1017 = and i1 %rok1017, %mok1017
  call void @check(i1 %ok1017, ptr @sub_old_eq_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1018 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -1)
  %m1018 = load i32, ptr @cell_i32
  %rok1018 = icmp eq i1 %r1018, false
  %mok1018 = icmp eq i32 %m1018, 1515870811
  %ok1018 = and i1 %rok1018, %mok1018
  call void @check(i1 %ok1018, ptr @sub_old_eq_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1019 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 -2147483648)
  %m1019 = load i32, ptr @cell_i32
  %rok1019 = icmp eq i1 %r1019, false
  %mok1019 = icmp eq i32 %m1019, -631612838
  %ok1019 = and i1 %rok1019, %mok1019
  call void @check(i1 %ok1019, ptr @sub_old_eq_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1020 = call i1 @sub_old_eq_i32(ptr @cell_i32, i32 252645135)
  %m1020 = load i32, ptr @cell_i32
  %rok1020 = icmp eq i1 %r1020, false
  %mok1020 = icmp eq i32 %m1020, 1263225675
  %ok1020 = and i1 %rok1020, %mok1020
  call void @check(i1 %ok1020, ptr @sub_old_eq_i32_name)
  store i32 0, ptr @cell_i32
  %r1021 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 0)
  %m1021 = load i32, ptr @cell_i32
  %rok1021 = icmp eq i1 %r1021, false
  %mok1021 = icmp eq i32 %m1021, 0
  %ok1021 = and i1 %rok1021, %mok1021
  call void @check(i1 %ok1021, ptr @xor_old_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r1022 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 1)
  %m1022 = load i32, ptr @cell_i32
  %rok1022 = icmp eq i1 %r1022, true
  %mok1022 = icmp eq i32 %m1022, 1
  %ok1022 = and i1 %rok1022, %mok1022
  call void @check(i1 %ok1022, ptr @xor_old_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r1023 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1023 = load i32, ptr @cell_i32
  %rok1023 = icmp eq i1 %r1023, true
  %mok1023 = icmp eq i32 %m1023, -1
  %ok1023 = and i1 %rok1023, %mok1023
  call void @check(i1 %ok1023, ptr @xor_old_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r1024 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1024 = load i32, ptr @cell_i32
  %rok1024 = icmp eq i1 %r1024, true
  %mok1024 = icmp eq i32 %m1024, -2147483648
  %ok1024 = and i1 %rok1024, %mok1024
  call void @check(i1 %ok1024, ptr @xor_old_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r1025 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1025 = load i32, ptr @cell_i32
  %rok1025 = icmp eq i1 %r1025, true
  %mok1025 = icmp eq i32 %m1025, 252645135
  %ok1025 = and i1 %rok1025, %mok1025
  call void @check(i1 %ok1025, ptr @xor_old_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r1026 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 0)
  %m1026 = load i32, ptr @cell_i32
  %rok1026 = icmp eq i1 %r1026, true
  %mok1026 = icmp eq i32 %m1026, 1
  %ok1026 = and i1 %rok1026, %mok1026
  call void @check(i1 %ok1026, ptr @xor_old_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r1027 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 1)
  %m1027 = load i32, ptr @cell_i32
  %rok1027 = icmp eq i1 %r1027, false
  %mok1027 = icmp eq i32 %m1027, 0
  %ok1027 = and i1 %rok1027, %mok1027
  call void @check(i1 %ok1027, ptr @xor_old_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r1028 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1028 = load i32, ptr @cell_i32
  %rok1028 = icmp eq i1 %r1028, true
  %mok1028 = icmp eq i32 %m1028, -2
  %ok1028 = and i1 %rok1028, %mok1028
  call void @check(i1 %ok1028, ptr @xor_old_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r1029 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1029 = load i32, ptr @cell_i32
  %rok1029 = icmp eq i1 %r1029, true
  %mok1029 = icmp eq i32 %m1029, -2147483647
  %ok1029 = and i1 %rok1029, %mok1029
  call void @check(i1 %ok1029, ptr @xor_old_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r1030 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1030 = load i32, ptr @cell_i32
  %rok1030 = icmp eq i1 %r1030, true
  %mok1030 = icmp eq i32 %m1030, 252645134
  %ok1030 = and i1 %rok1030, %mok1030
  call void @check(i1 %ok1030, ptr @xor_old_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r1031 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 0)
  %m1031 = load i32, ptr @cell_i32
  %rok1031 = icmp eq i1 %r1031, true
  %mok1031 = icmp eq i32 %m1031, -1
  %ok1031 = and i1 %rok1031, %mok1031
  call void @check(i1 %ok1031, ptr @xor_old_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r1032 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 1)
  %m1032 = load i32, ptr @cell_i32
  %rok1032 = icmp eq i1 %r1032, true
  %mok1032 = icmp eq i32 %m1032, -2
  %ok1032 = and i1 %rok1032, %mok1032
  call void @check(i1 %ok1032, ptr @xor_old_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r1033 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1033 = load i32, ptr @cell_i32
  %rok1033 = icmp eq i1 %r1033, false
  %mok1033 = icmp eq i32 %m1033, 0
  %ok1033 = and i1 %rok1033, %mok1033
  call void @check(i1 %ok1033, ptr @xor_old_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r1034 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1034 = load i32, ptr @cell_i32
  %rok1034 = icmp eq i1 %r1034, true
  %mok1034 = icmp eq i32 %m1034, 2147483647
  %ok1034 = and i1 %rok1034, %mok1034
  call void @check(i1 %ok1034, ptr @xor_old_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r1035 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1035 = load i32, ptr @cell_i32
  %rok1035 = icmp eq i1 %r1035, true
  %mok1035 = icmp eq i32 %m1035, -252645136
  %ok1035 = and i1 %rok1035, %mok1035
  call void @check(i1 %ok1035, ptr @xor_old_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1036 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 0)
  %m1036 = load i32, ptr @cell_i32
  %rok1036 = icmp eq i1 %r1036, true
  %mok1036 = icmp eq i32 %m1036, -2147483648
  %ok1036 = and i1 %rok1036, %mok1036
  call void @check(i1 %ok1036, ptr @xor_old_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1037 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 1)
  %m1037 = load i32, ptr @cell_i32
  %rok1037 = icmp eq i1 %r1037, true
  %mok1037 = icmp eq i32 %m1037, -2147483647
  %ok1037 = and i1 %rok1037, %mok1037
  call void @check(i1 %ok1037, ptr @xor_old_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1038 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1038 = load i32, ptr @cell_i32
  %rok1038 = icmp eq i1 %r1038, true
  %mok1038 = icmp eq i32 %m1038, 2147483647
  %ok1038 = and i1 %rok1038, %mok1038
  call void @check(i1 %ok1038, ptr @xor_old_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1039 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1039 = load i32, ptr @cell_i32
  %rok1039 = icmp eq i1 %r1039, false
  %mok1039 = icmp eq i32 %m1039, 0
  %ok1039 = and i1 %rok1039, %mok1039
  call void @check(i1 %ok1039, ptr @xor_old_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1040 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1040 = load i32, ptr @cell_i32
  %rok1040 = icmp eq i1 %r1040, true
  %mok1040 = icmp eq i32 %m1040, -1894838513
  %ok1040 = and i1 %rok1040, %mok1040
  call void @check(i1 %ok1040, ptr @xor_old_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1041 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 0)
  %m1041 = load i32, ptr @cell_i32
  %rok1041 = icmp eq i1 %r1041, true
  %mok1041 = icmp eq i32 %m1041, 2147483647
  %ok1041 = and i1 %rok1041, %mok1041
  call void @check(i1 %ok1041, ptr @xor_old_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1042 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 1)
  %m1042 = load i32, ptr @cell_i32
  %rok1042 = icmp eq i1 %r1042, true
  %mok1042 = icmp eq i32 %m1042, 2147483646
  %ok1042 = and i1 %rok1042, %mok1042
  call void @check(i1 %ok1042, ptr @xor_old_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1043 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1043 = load i32, ptr @cell_i32
  %rok1043 = icmp eq i1 %r1043, true
  %mok1043 = icmp eq i32 %m1043, -2147483648
  %ok1043 = and i1 %rok1043, %mok1043
  call void @check(i1 %ok1043, ptr @xor_old_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1044 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1044 = load i32, ptr @cell_i32
  %rok1044 = icmp eq i1 %r1044, true
  %mok1044 = icmp eq i32 %m1044, -1
  %ok1044 = and i1 %rok1044, %mok1044
  call void @check(i1 %ok1044, ptr @xor_old_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1045 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1045 = load i32, ptr @cell_i32
  %rok1045 = icmp eq i1 %r1045, true
  %mok1045 = icmp eq i32 %m1045, 1894838512
  %ok1045 = and i1 %rok1045, %mok1045
  call void @check(i1 %ok1045, ptr @xor_old_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1046 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 0)
  %m1046 = load i32, ptr @cell_i32
  %rok1046 = icmp eq i1 %r1046, true
  %mok1046 = icmp eq i32 %m1046, 1515870810
  %ok1046 = and i1 %rok1046, %mok1046
  call void @check(i1 %ok1046, ptr @xor_old_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1047 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 1)
  %m1047 = load i32, ptr @cell_i32
  %rok1047 = icmp eq i1 %r1047, true
  %mok1047 = icmp eq i32 %m1047, 1515870811
  %ok1047 = and i1 %rok1047, %mok1047
  call void @check(i1 %ok1047, ptr @xor_old_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1048 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1048 = load i32, ptr @cell_i32
  %rok1048 = icmp eq i1 %r1048, true
  %mok1048 = icmp eq i32 %m1048, -1515870811
  %ok1048 = and i1 %rok1048, %mok1048
  call void @check(i1 %ok1048, ptr @xor_old_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1049 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1049 = load i32, ptr @cell_i32
  %rok1049 = icmp eq i1 %r1049, true
  %mok1049 = icmp eq i32 %m1049, -631612838
  %ok1049 = and i1 %rok1049, %mok1049
  call void @check(i1 %ok1049, ptr @xor_old_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1050 = call i1 @xor_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1050 = load i32, ptr @cell_i32
  %rok1050 = icmp eq i1 %r1050, true
  %mok1050 = icmp eq i32 %m1050, 1431655765
  %ok1050 = and i1 %rok1050, %mok1050
  call void @check(i1 %ok1050, ptr @xor_old_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r1051 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 0)
  %m1051 = load i32, ptr @cell_i32
  %rok1051 = icmp eq i1 %r1051, true
  %mok1051 = icmp eq i32 %m1051, 0
  %ok1051 = and i1 %rok1051, %mok1051
  call void @check(i1 %ok1051, ptr @add_old_neg_i32_name)
  store i32 0, ptr @cell_i32
  %r1052 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 1)
  %m1052 = load i32, ptr @cell_i32
  %rok1052 = icmp eq i1 %r1052, false
  %mok1052 = icmp eq i32 %m1052, 1
  %ok1052 = and i1 %rok1052, %mok1052
  call void @check(i1 %ok1052, ptr @add_old_neg_i32_name)
  store i32 0, ptr @cell_i32
  %r1053 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -1)
  %m1053 = load i32, ptr @cell_i32
  %rok1053 = icmp eq i1 %r1053, false
  %mok1053 = icmp eq i32 %m1053, -1
  %ok1053 = and i1 %rok1053, %mok1053
  call void @check(i1 %ok1053, ptr @add_old_neg_i32_name)
  store i32 0, ptr @cell_i32
  %r1054 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -2147483648)
  %m1054 = load i32, ptr @cell_i32
  %rok1054 = icmp eq i1 %r1054, false
  %mok1054 = icmp eq i32 %m1054, -2147483648
  %ok1054 = and i1 %rok1054, %mok1054
  call void @check(i1 %ok1054, ptr @add_old_neg_i32_name)
  store i32 0, ptr @cell_i32
  %r1055 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 252645135)
  %m1055 = load i32, ptr @cell_i32
  %rok1055 = icmp eq i1 %r1055, false
  %mok1055 = icmp eq i32 %m1055, 252645135
  %ok1055 = and i1 %rok1055, %mok1055
  call void @check(i1 %ok1055, ptr @add_old_neg_i32_name)
  store i32 1, ptr @cell_i32
  %r1056 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 0)
  %m1056 = load i32, ptr @cell_i32
  %rok1056 = icmp eq i1 %r1056, false
  %mok1056 = icmp eq i32 %m1056, 1
  %ok1056 = and i1 %rok1056, %mok1056
  call void @check(i1 %ok1056, ptr @add_old_neg_i32_name)
  store i32 1, ptr @cell_i32
  %r1057 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 1)
  %m1057 = load i32, ptr @cell_i32
  %rok1057 = icmp eq i1 %r1057, false
  %mok1057 = icmp eq i32 %m1057, 2
  %ok1057 = and i1 %rok1057, %mok1057
  call void @check(i1 %ok1057, ptr @add_old_neg_i32_name)
  store i32 1, ptr @cell_i32
  %r1058 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -1)
  %m1058 = load i32, ptr @cell_i32
  %rok1058 = icmp eq i1 %r1058, true
  %mok1058 = icmp eq i32 %m1058, 0
  %ok1058 = and i1 %rok1058, %mok1058
  call void @check(i1 %ok1058, ptr @add_old_neg_i32_name)
  store i32 1, ptr @cell_i32
  %r1059 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -2147483648)
  %m1059 = load i32, ptr @cell_i32
  %rok1059 = icmp eq i1 %r1059, false
  %mok1059 = icmp eq i32 %m1059, -2147483647
  %ok1059 = and i1 %rok1059, %mok1059
  call void @check(i1 %ok1059, ptr @add_old_neg_i32_name)
  store i32 1, ptr @cell_i32
  %r1060 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 252645135)
  %m1060 = load i32, ptr @cell_i32
  %rok1060 = icmp eq i1 %r1060, false
  %mok1060 = icmp eq i32 %m1060, 252645136
  %ok1060 = and i1 %rok1060, %mok1060
  call void @check(i1 %ok1060, ptr @add_old_neg_i32_name)
  store i32 -1, ptr @cell_i32
  %r1061 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 0)
  %m1061 = load i32, ptr @cell_i32
  %rok1061 = icmp eq i1 %r1061, false
  %mok1061 = icmp eq i32 %m1061, -1
  %ok1061 = and i1 %rok1061, %mok1061
  call void @check(i1 %ok1061, ptr @add_old_neg_i32_name)
  store i32 -1, ptr @cell_i32
  %r1062 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 1)
  %m1062 = load i32, ptr @cell_i32
  %rok1062 = icmp eq i1 %r1062, true
  %mok1062 = icmp eq i32 %m1062, 0
  %ok1062 = and i1 %rok1062, %mok1062
  call void @check(i1 %ok1062, ptr @add_old_neg_i32_name)
  store i32 -1, ptr @cell_i32
  %r1063 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -1)
  %m1063 = load i32, ptr @cell_i32
  %rok1063 = icmp eq i1 %r1063, false
  %mok1063 = icmp eq i32 %m1063, -2
  %ok1063 = and i1 %rok1063, %mok1063
  call void @check(i1 %ok1063, ptr @add_old_neg_i32_name)
  store i32 -1, ptr @cell_i32
  %r1064 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -2147483648)
  %m1064 = load i32, ptr @cell_i32
  %rok1064 = icmp eq i1 %r1064, false
  %mok1064 = icmp eq i32 %m1064, 2147483647
  %ok1064 = and i1 %rok1064, %mok1064
  call void @check(i1 %ok1064, ptr @add_old_neg_i32_name)
  store i32 -1, ptr @cell_i32
  %r1065 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 252645135)
  %m1065 = load i32, ptr @cell_i32
  %rok1065 = icmp eq i1 %r1065, false
  %mok1065 = icmp eq i32 %m1065, 252645134
  %ok1065 = and i1 %rok1065, %mok1065
  call void @check(i1 %ok1065, ptr @add_old_neg_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1066 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 0)
  %m1066 = load i32, ptr @cell_i32
  %rok1066 = icmp eq i1 %r1066, false
  %mok1066 = icmp eq i32 %m1066, -2147483648
  %ok1066 = and i1 %rok1066, %mok1066
  call void @check(i1 %ok1066, ptr @add_old_neg_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1067 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 1)
  %m1067 = load i32, ptr @cell_i32
  %rok1067 = icmp eq i1 %r1067, false
  %mok1067 = icmp eq i32 %m1067, -2147483647
  %ok1067 = and i1 %rok1067, %mok1067
  call void @check(i1 %ok1067, ptr @add_old_neg_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1068 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -1)
  %m1068 = load i32, ptr @cell_i32
  %rok1068 = icmp eq i1 %r1068, false
  %mok1068 = icmp eq i32 %m1068, 2147483647
  %ok1068 = and i1 %rok1068, %mok1068
  call void @check(i1 %ok1068, ptr @add_old_neg_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1069 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -2147483648)
  %m1069 = load i32, ptr @cell_i32
  %rok1069 = icmp eq i1 %r1069, true
  %mok1069 = icmp eq i32 %m1069, 0
  %ok1069 = and i1 %rok1069, %mok1069
  call void @check(i1 %ok1069, ptr @add_old_neg_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1070 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 252645135)
  %m1070 = load i32, ptr @cell_i32
  %rok1070 = icmp eq i1 %r1070, false
  %mok1070 = icmp eq i32 %m1070, -1894838513
  %ok1070 = and i1 %rok1070, %mok1070
  call void @check(i1 %ok1070, ptr @add_old_neg_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1071 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 0)
  %m1071 = load i32, ptr @cell_i32
  %rok1071 = icmp eq i1 %r1071, false
  %mok1071 = icmp eq i32 %m1071, 2147483647
  %ok1071 = and i1 %rok1071, %mok1071
  call void @check(i1 %ok1071, ptr @add_old_neg_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1072 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 1)
  %m1072 = load i32, ptr @cell_i32
  %rok1072 = icmp eq i1 %r1072, false
  %mok1072 = icmp eq i32 %m1072, -2147483648
  %ok1072 = and i1 %rok1072, %mok1072
  call void @check(i1 %ok1072, ptr @add_old_neg_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1073 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -1)
  %m1073 = load i32, ptr @cell_i32
  %rok1073 = icmp eq i1 %r1073, false
  %mok1073 = icmp eq i32 %m1073, 2147483646
  %ok1073 = and i1 %rok1073, %mok1073
  call void @check(i1 %ok1073, ptr @add_old_neg_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1074 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -2147483648)
  %m1074 = load i32, ptr @cell_i32
  %rok1074 = icmp eq i1 %r1074, false
  %mok1074 = icmp eq i32 %m1074, -1
  %ok1074 = and i1 %rok1074, %mok1074
  call void @check(i1 %ok1074, ptr @add_old_neg_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1075 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 252645135)
  %m1075 = load i32, ptr @cell_i32
  %rok1075 = icmp eq i1 %r1075, false
  %mok1075 = icmp eq i32 %m1075, -1894838514
  %ok1075 = and i1 %rok1075, %mok1075
  call void @check(i1 %ok1075, ptr @add_old_neg_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1076 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 0)
  %m1076 = load i32, ptr @cell_i32
  %rok1076 = icmp eq i1 %r1076, false
  %mok1076 = icmp eq i32 %m1076, 1515870810
  %ok1076 = and i1 %rok1076, %mok1076
  call void @check(i1 %ok1076, ptr @add_old_neg_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1077 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 1)
  %m1077 = load i32, ptr @cell_i32
  %rok1077 = icmp eq i1 %r1077, false
  %mok1077 = icmp eq i32 %m1077, 1515870811
  %ok1077 = and i1 %rok1077, %mok1077
  call void @check(i1 %ok1077, ptr @add_old_neg_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1078 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -1)
  %m1078 = load i32, ptr @cell_i32
  %rok1078 = icmp eq i1 %r1078, false
  %mok1078 = icmp eq i32 %m1078, 1515870809
  %ok1078 = and i1 %rok1078, %mok1078
  call void @check(i1 %ok1078, ptr @add_old_neg_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1079 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 -2147483648)
  %m1079 = load i32, ptr @cell_i32
  %rok1079 = icmp eq i1 %r1079, false
  %mok1079 = icmp eq i32 %m1079, -631612838
  %ok1079 = and i1 %rok1079, %mok1079
  call void @check(i1 %ok1079, ptr @add_old_neg_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1080 = call i1 @add_old_neg_i32(ptr @cell_i32, i32 252645135)
  %m1080 = load i32, ptr @cell_i32
  %rok1080 = icmp eq i1 %r1080, false
  %mok1080 = icmp eq i32 %m1080, 1768515945
  %ok1080 = and i1 %rok1080, %mok1080
  call void @check(i1 %ok1080, ptr @add_old_neg_i32_name)
  store i64 0, ptr @cell_i64
  %r1081 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 0)
  %m1081 = load i64, ptr @cell_i64
  %rok1081 = icmp eq i1 %r1081, true
  %mok1081 = icmp eq i64 %m1081, 0
  %ok1081 = and i1 %rok1081, %mok1081
  call void @check(i1 %ok1081, ptr @sub_old_eq_i64_name)
  store i64 0, ptr @cell_i64
  %r1082 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1)
  %m1082 = load i64, ptr @cell_i64
  %rok1082 = icmp eq i1 %r1082, false
  %mok1082 = icmp eq i64 %m1082, -1
  %ok1082 = and i1 %rok1082, %mok1082
  call void @check(i1 %ok1082, ptr @sub_old_eq_i64_name)
  store i64 0, ptr @cell_i64
  %r1083 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -1)
  %m1083 = load i64, ptr @cell_i64
  %rok1083 = icmp eq i1 %r1083, false
  %mok1083 = icmp eq i64 %m1083, 1
  %ok1083 = and i1 %rok1083, %mok1083
  call void @check(i1 %ok1083, ptr @sub_old_eq_i64_name)
  store i64 0, ptr @cell_i64
  %r1084 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1084 = load i64, ptr @cell_i64
  %rok1084 = icmp eq i1 %r1084, false
  %mok1084 = icmp eq i64 %m1084, -9223372036854775808
  %ok1084 = and i1 %rok1084, %mok1084
  call void @check(i1 %ok1084, ptr @sub_old_eq_i64_name)
  store i64 0, ptr @cell_i64
  %r1085 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1085 = load i64, ptr @cell_i64
  %rok1085 = icmp eq i1 %r1085, false
  %mok1085 = icmp eq i64 %m1085, -1085102592571150095
  %ok1085 = and i1 %rok1085, %mok1085
  call void @check(i1 %ok1085, ptr @sub_old_eq_i64_name)
  store i64 1, ptr @cell_i64
  %r1086 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 0)
  %m1086 = load i64, ptr @cell_i64
  %rok1086 = icmp eq i1 %r1086, false
  %mok1086 = icmp eq i64 %m1086, 1
  %ok1086 = and i1 %rok1086, %mok1086
  call void @check(i1 %ok1086, ptr @sub_old_eq_i64_name)
  store i64 1, ptr @cell_i64
  %r1087 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1)
  %m1087 = load i64, ptr @cell_i64
  %rok1087 = icmp eq i1 %r1087, true
  %mok1087 = icmp eq i64 %m1087, 0
  %ok1087 = and i1 %rok1087, %mok1087
  call void @check(i1 %ok1087, ptr @sub_old_eq_i64_name)
  store i64 1, ptr @cell_i64
  %r1088 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -1)
  %m1088 = load i64, ptr @cell_i64
  %rok1088 = icmp eq i1 %r1088, false
  %mok1088 = icmp eq i64 %m1088, 2
  %ok1088 = and i1 %rok1088, %mok1088
  call void @check(i1 %ok1088, ptr @sub_old_eq_i64_name)
  store i64 1, ptr @cell_i64
  %r1089 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1089 = load i64, ptr @cell_i64
  %rok1089 = icmp eq i1 %r1089, false
  %mok1089 = icmp eq i64 %m1089, -9223372036854775807
  %ok1089 = and i1 %rok1089, %mok1089
  call void @check(i1 %ok1089, ptr @sub_old_eq_i64_name)
  store i64 1, ptr @cell_i64
  %r1090 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1090 = load i64, ptr @cell_i64
  %rok1090 = icmp eq i1 %r1090, false
  %mok1090 = icmp eq i64 %m1090, -1085102592571150094
  %ok1090 = and i1 %rok1090, %mok1090
  call void @check(i1 %ok1090, ptr @sub_old_eq_i64_name)
  store i64 -1, ptr @cell_i64
  %r1091 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 0)
  %m1091 = load i64, ptr @cell_i64
  %rok1091 = icmp eq i1 %r1091, false
  %mok1091 = icmp eq i64 %m1091, -1
  %ok1091 = and i1 %rok1091, %mok1091
  call void @check(i1 %ok1091, ptr @sub_old_eq_i64_name)
  store i64 -1, ptr @cell_i64
  %r1092 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1)
  %m1092 = load i64, ptr @cell_i64
  %rok1092 = icmp eq i1 %r1092, false
  %mok1092 = icmp eq i64 %m1092, -2
  %ok1092 = and i1 %rok1092, %mok1092
  call void @check(i1 %ok1092, ptr @sub_old_eq_i64_name)
  store i64 -1, ptr @cell_i64
  %r1093 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -1)
  %m1093 = load i64, ptr @cell_i64
  %rok1093 = icmp eq i1 %r1093, true
  %mok1093 = icmp eq i64 %m1093, 0
  %ok1093 = and i1 %rok1093, %mok1093
  call void @check(i1 %ok1093, ptr @sub_old_eq_i64_name)
  store i64 -1, ptr @cell_i64
  %r1094 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1094 = load i64, ptr @cell_i64
  %rok1094 = icmp eq i1 %r1094, false
  %mok1094 = icmp eq i64 %m1094, 9223372036854775807
  %ok1094 = and i1 %rok1094, %mok1094
  call void @check(i1 %ok1094, ptr @sub_old_eq_i64_name)
  store i64 -1, ptr @cell_i64
  %r1095 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1095 = load i64, ptr @cell_i64
  %rok1095 = icmp eq i1 %r1095, false
  %mok1095 = icmp eq i64 %m1095, -1085102592571150096
  %ok1095 = and i1 %rok1095, %mok1095
  call void @check(i1 %ok1095, ptr @sub_old_eq_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1096 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 0)
  %m1096 = load i64, ptr @cell_i64
  %rok1096 = icmp eq i1 %r1096, false
  %mok1096 = icmp eq i64 %m1096, -9223372036854775808
  %ok1096 = and i1 %rok1096, %mok1096
  call void @check(i1 %ok1096, ptr @sub_old_eq_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1097 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1)
  %m1097 = load i64, ptr @cell_i64
  %rok1097 = icmp eq i1 %r1097, false
  %mok1097 = icmp eq i64 %m1097, 9223372036854775807
  %ok1097 = and i1 %rok1097, %mok1097
  call void @check(i1 %ok1097, ptr @sub_old_eq_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1098 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -1)
  %m1098 = load i64, ptr @cell_i64
  %rok1098 = icmp eq i1 %r1098, false
  %mok1098 = icmp eq i64 %m1098, -9223372036854775807
  %ok1098 = and i1 %rok1098, %mok1098
  call void @check(i1 %ok1098, ptr @sub_old_eq_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1099 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1099 = load i64, ptr @cell_i64
  %rok1099 = icmp eq i1 %r1099, true
  %mok1099 = icmp eq i64 %m1099, 0
  %ok1099 = and i1 %rok1099, %mok1099
  call void @check(i1 %ok1099, ptr @sub_old_eq_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1100 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1100 = load i64, ptr @cell_i64
  %rok1100 = icmp eq i1 %r1100, false
  %mok1100 = icmp eq i64 %m1100, 8138269444283625713
  %ok1100 = and i1 %rok1100, %mok1100
  call void @check(i1 %ok1100, ptr @sub_old_eq_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1101 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 0)
  %m1101 = load i64, ptr @cell_i64
  %rok1101 = icmp eq i1 %r1101, false
  %mok1101 = icmp eq i64 %m1101, 9223372036854775807
  %ok1101 = and i1 %rok1101, %mok1101
  call void @check(i1 %ok1101, ptr @sub_old_eq_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1102 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1)
  %m1102 = load i64, ptr @cell_i64
  %rok1102 = icmp eq i1 %r1102, false
  %mok1102 = icmp eq i64 %m1102, 9223372036854775806
  %ok1102 = and i1 %rok1102, %mok1102
  call void @check(i1 %ok1102, ptr @sub_old_eq_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1103 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -1)
  %m1103 = load i64, ptr @cell_i64
  %rok1103 = icmp eq i1 %r1103, false
  %mok1103 = icmp eq i64 %m1103, -9223372036854775808
  %ok1103 = and i1 %rok1103, %mok1103
  call void @check(i1 %ok1103, ptr @sub_old_eq_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1104 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1104 = load i64, ptr @cell_i64
  %rok1104 = icmp eq i1 %r1104, false
  %mok1104 = icmp eq i64 %m1104, -1
  %ok1104 = and i1 %rok1104, %mok1104
  call void @check(i1 %ok1104, ptr @sub_old_eq_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1105 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1105 = load i64, ptr @cell_i64
  %rok1105 = icmp eq i1 %r1105, false
  %mok1105 = icmp eq i64 %m1105, 8138269444283625712
  %ok1105 = and i1 %rok1105, %mok1105
  call void @check(i1 %ok1105, ptr @sub_old_eq_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1106 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 0)
  %m1106 = load i64, ptr @cell_i64
  %rok1106 = icmp eq i1 %r1106, false
  %mok1106 = icmp eq i64 %m1106, 6510615555426900570
  %ok1106 = and i1 %rok1106, %mok1106
  call void @check(i1 %ok1106, ptr @sub_old_eq_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1107 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1)
  %m1107 = load i64, ptr @cell_i64
  %rok1107 = icmp eq i1 %r1107, false
  %mok1107 = icmp eq i64 %m1107, 6510615555426900569
  %ok1107 = and i1 %rok1107, %mok1107
  call void @check(i1 %ok1107, ptr @sub_old_eq_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1108 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -1)
  %m1108 = load i64, ptr @cell_i64
  %rok1108 = icmp eq i1 %r1108, false
  %mok1108 = icmp eq i64 %m1108, 6510615555426900571
  %ok1108 = and i1 %rok1108, %mok1108
  call void @check(i1 %ok1108, ptr @sub_old_eq_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1109 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1109 = load i64, ptr @cell_i64
  %rok1109 = icmp eq i1 %r1109, false
  %mok1109 = icmp eq i64 %m1109, -2712756481427875238
  %ok1109 = and i1 %rok1109, %mok1109
  call void @check(i1 %ok1109, ptr @sub_old_eq_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1110 = call i1 @sub_old_eq_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1110 = load i64, ptr @cell_i64
  %rok1110 = icmp eq i1 %r1110, false
  %mok1110 = icmp eq i64 %m1110, 5425512962855750475
  %ok1110 = and i1 %rok1110, %mok1110
  call void @check(i1 %ok1110, ptr @sub_old_eq_i64_name)
  store i64 0, ptr @cell_i64
  %r1111 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 0)
  %m1111 = load i64, ptr @cell_i64
  %rok1111 = icmp eq i1 %r1111, false
  %mok1111 = icmp eq i64 %m1111, 0
  %ok1111 = and i1 %rok1111, %mok1111
  call void @check(i1 %ok1111, ptr @xor_old_ne_i64_name)
  store i64 0, ptr @cell_i64
  %r1112 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1)
  %m1112 = load i64, ptr @cell_i64
  %rok1112 = icmp eq i1 %r1112, true
  %mok1112 = icmp eq i64 %m1112, 1
  %ok1112 = and i1 %rok1112, %mok1112
  call void @check(i1 %ok1112, ptr @xor_old_ne_i64_name)
  store i64 0, ptr @cell_i64
  %r1113 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -1)
  %m1113 = load i64, ptr @cell_i64
  %rok1113 = icmp eq i1 %r1113, true
  %mok1113 = icmp eq i64 %m1113, -1
  %ok1113 = and i1 %rok1113, %mok1113
  call void @check(i1 %ok1113, ptr @xor_old_ne_i64_name)
  store i64 0, ptr @cell_i64
  %r1114 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1114 = load i64, ptr @cell_i64
  %rok1114 = icmp eq i1 %r1114, true
  %mok1114 = icmp eq i64 %m1114, -9223372036854775808
  %ok1114 = and i1 %rok1114, %mok1114
  call void @check(i1 %ok1114, ptr @xor_old_ne_i64_name)
  store i64 0, ptr @cell_i64
  %r1115 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1115 = load i64, ptr @cell_i64
  %rok1115 = icmp eq i1 %r1115, true
  %mok1115 = icmp eq i64 %m1115, 1085102592571150095
  %ok1115 = and i1 %rok1115, %mok1115
  call void @check(i1 %ok1115, ptr @xor_old_ne_i64_name)
  store i64 1, ptr @cell_i64
  %r1116 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 0)
  %m1116 = load i64, ptr @cell_i64
  %rok1116 = icmp eq i1 %r1116, true
  %mok1116 = icmp eq i64 %m1116, 1
  %ok1116 = and i1 %rok1116, %mok1116
  call void @check(i1 %ok1116, ptr @xor_old_ne_i64_name)
  store i64 1, ptr @cell_i64
  %r1117 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1)
  %m1117 = load i64, ptr @cell_i64
  %rok1117 = icmp eq i1 %r1117, false
  %mok1117 = icmp eq i64 %m1117, 0
  %ok1117 = and i1 %rok1117, %mok1117
  call void @check(i1 %ok1117, ptr @xor_old_ne_i64_name)
  store i64 1, ptr @cell_i64
  %r1118 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -1)
  %m1118 = load i64, ptr @cell_i64
  %rok1118 = icmp eq i1 %r1118, true
  %mok1118 = icmp eq i64 %m1118, -2
  %ok1118 = and i1 %rok1118, %mok1118
  call void @check(i1 %ok1118, ptr @xor_old_ne_i64_name)
  store i64 1, ptr @cell_i64
  %r1119 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1119 = load i64, ptr @cell_i64
  %rok1119 = icmp eq i1 %r1119, true
  %mok1119 = icmp eq i64 %m1119, -9223372036854775807
  %ok1119 = and i1 %rok1119, %mok1119
  call void @check(i1 %ok1119, ptr @xor_old_ne_i64_name)
  store i64 1, ptr @cell_i64
  %r1120 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1120 = load i64, ptr @cell_i64
  %rok1120 = icmp eq i1 %r1120, true
  %mok1120 = icmp eq i64 %m1120, 1085102592571150094
  %ok1120 = and i1 %rok1120, %mok1120
  call void @check(i1 %ok1120, ptr @xor_old_ne_i64_name)
  store i64 -1, ptr @cell_i64
  %r1121 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 0)
  %m1121 = load i64, ptr @cell_i64
  %rok1121 = icmp eq i1 %r1121, true
  %mok1121 = icmp eq i64 %m1121, -1
  %ok1121 = and i1 %rok1121, %mok1121
  call void @check(i1 %ok1121, ptr @xor_old_ne_i64_name)
  store i64 -1, ptr @cell_i64
  %r1122 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1)
  %m1122 = load i64, ptr @cell_i64
  %rok1122 = icmp eq i1 %r1122, true
  %mok1122 = icmp eq i64 %m1122, -2
  %ok1122 = and i1 %rok1122, %mok1122
  call void @check(i1 %ok1122, ptr @xor_old_ne_i64_name)
  store i64 -1, ptr @cell_i64
  %r1123 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -1)
  %m1123 = load i64, ptr @cell_i64
  %rok1123 = icmp eq i1 %r1123, false
  %mok1123 = icmp eq i64 %m1123, 0
  %ok1123 = and i1 %rok1123, %mok1123
  call void @check(i1 %ok1123, ptr @xor_old_ne_i64_name)
  store i64 -1, ptr @cell_i64
  %r1124 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1124 = load i64, ptr @cell_i64
  %rok1124 = icmp eq i1 %r1124, true
  %mok1124 = icmp eq i64 %m1124, 9223372036854775807
  %ok1124 = and i1 %rok1124, %mok1124
  call void @check(i1 %ok1124, ptr @xor_old_ne_i64_name)
  store i64 -1, ptr @cell_i64
  %r1125 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1125 = load i64, ptr @cell_i64
  %rok1125 = icmp eq i1 %r1125, true
  %mok1125 = icmp eq i64 %m1125, -1085102592571150096
  %ok1125 = and i1 %rok1125, %mok1125
  call void @check(i1 %ok1125, ptr @xor_old_ne_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1126 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 0)
  %m1126 = load i64, ptr @cell_i64
  %rok1126 = icmp eq i1 %r1126, true
  %mok1126 = icmp eq i64 %m1126, -9223372036854775808
  %ok1126 = and i1 %rok1126, %mok1126
  call void @check(i1 %ok1126, ptr @xor_old_ne_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1127 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1)
  %m1127 = load i64, ptr @cell_i64
  %rok1127 = icmp eq i1 %r1127, true
  %mok1127 = icmp eq i64 %m1127, -9223372036854775807
  %ok1127 = and i1 %rok1127, %mok1127
  call void @check(i1 %ok1127, ptr @xor_old_ne_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1128 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -1)
  %m1128 = load i64, ptr @cell_i64
  %rok1128 = icmp eq i1 %r1128, true
  %mok1128 = icmp eq i64 %m1128, 9223372036854775807
  %ok1128 = and i1 %rok1128, %mok1128
  call void @check(i1 %ok1128, ptr @xor_old_ne_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1129 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1129 = load i64, ptr @cell_i64
  %rok1129 = icmp eq i1 %r1129, false
  %mok1129 = icmp eq i64 %m1129, 0
  %ok1129 = and i1 %rok1129, %mok1129
  call void @check(i1 %ok1129, ptr @xor_old_ne_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1130 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1130 = load i64, ptr @cell_i64
  %rok1130 = icmp eq i1 %r1130, true
  %mok1130 = icmp eq i64 %m1130, -8138269444283625713
  %ok1130 = and i1 %rok1130, %mok1130
  call void @check(i1 %ok1130, ptr @xor_old_ne_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1131 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 0)
  %m1131 = load i64, ptr @cell_i64
  %rok1131 = icmp eq i1 %r1131, true
  %mok1131 = icmp eq i64 %m1131, 9223372036854775807
  %ok1131 = and i1 %rok1131, %mok1131
  call void @check(i1 %ok1131, ptr @xor_old_ne_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1132 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1)
  %m1132 = load i64, ptr @cell_i64
  %rok1132 = icmp eq i1 %r1132, true
  %mok1132 = icmp eq i64 %m1132, 9223372036854775806
  %ok1132 = and i1 %rok1132, %mok1132
  call void @check(i1 %ok1132, ptr @xor_old_ne_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1133 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -1)
  %m1133 = load i64, ptr @cell_i64
  %rok1133 = icmp eq i1 %r1133, true
  %mok1133 = icmp eq i64 %m1133, -9223372036854775808
  %ok1133 = and i1 %rok1133, %mok1133
  call void @check(i1 %ok1133, ptr @xor_old_ne_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1134 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1134 = load i64, ptr @cell_i64
  %rok1134 = icmp eq i1 %r1134, true
  %mok1134 = icmp eq i64 %m1134, -1
  %ok1134 = and i1 %rok1134, %mok1134
  call void @check(i1 %ok1134, ptr @xor_old_ne_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1135 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1135 = load i64, ptr @cell_i64
  %rok1135 = icmp eq i1 %r1135, true
  %mok1135 = icmp eq i64 %m1135, 8138269444283625712
  %ok1135 = and i1 %rok1135, %mok1135
  call void @check(i1 %ok1135, ptr @xor_old_ne_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1136 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 0)
  %m1136 = load i64, ptr @cell_i64
  %rok1136 = icmp eq i1 %r1136, true
  %mok1136 = icmp eq i64 %m1136, 6510615555426900570
  %ok1136 = and i1 %rok1136, %mok1136
  call void @check(i1 %ok1136, ptr @xor_old_ne_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1137 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1)
  %m1137 = load i64, ptr @cell_i64
  %rok1137 = icmp eq i1 %r1137, true
  %mok1137 = icmp eq i64 %m1137, 6510615555426900571
  %ok1137 = and i1 %rok1137, %mok1137
  call void @check(i1 %ok1137, ptr @xor_old_ne_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1138 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -1)
  %m1138 = load i64, ptr @cell_i64
  %rok1138 = icmp eq i1 %r1138, true
  %mok1138 = icmp eq i64 %m1138, -6510615555426900571
  %ok1138 = and i1 %rok1138, %mok1138
  call void @check(i1 %ok1138, ptr @xor_old_ne_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1139 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1139 = load i64, ptr @cell_i64
  %rok1139 = icmp eq i1 %r1139, true
  %mok1139 = icmp eq i64 %m1139, -2712756481427875238
  %ok1139 = and i1 %rok1139, %mok1139
  call void @check(i1 %ok1139, ptr @xor_old_ne_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1140 = call i1 @xor_old_ne_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1140 = load i64, ptr @cell_i64
  %rok1140 = icmp eq i1 %r1140, true
  %mok1140 = icmp eq i64 %m1140, 6148914691236517205
  %ok1140 = and i1 %rok1140, %mok1140
  call void @check(i1 %ok1140, ptr @xor_old_ne_i64_name)
  store i64 0, ptr @cell_i64
  %r1141 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 0)
  %m1141 = load i64, ptr @cell_i64
  %rok1141 = icmp eq i1 %r1141, true
  %mok1141 = icmp eq i64 %m1141, 0
  %ok1141 = and i1 %rok1141, %mok1141
  call void @check(i1 %ok1141, ptr @add_old_neg_i64_name)
  store i64 0, ptr @cell_i64
  %r1142 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1)
  %m1142 = load i64, ptr @cell_i64
  %rok1142 = icmp eq i1 %r1142, false
  %mok1142 = icmp eq i64 %m1142, 1
  %ok1142 = and i1 %rok1142, %mok1142
  call void @check(i1 %ok1142, ptr @add_old_neg_i64_name)
  store i64 0, ptr @cell_i64
  %r1143 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -1)
  %m1143 = load i64, ptr @cell_i64
  %rok1143 = icmp eq i1 %r1143, false
  %mok1143 = icmp eq i64 %m1143, -1
  %ok1143 = and i1 %rok1143, %mok1143
  call void @check(i1 %ok1143, ptr @add_old_neg_i64_name)
  store i64 0, ptr @cell_i64
  %r1144 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1144 = load i64, ptr @cell_i64
  %rok1144 = icmp eq i1 %r1144, false
  %mok1144 = icmp eq i64 %m1144, -9223372036854775808
  %ok1144 = and i1 %rok1144, %mok1144
  call void @check(i1 %ok1144, ptr @add_old_neg_i64_name)
  store i64 0, ptr @cell_i64
  %r1145 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1145 = load i64, ptr @cell_i64
  %rok1145 = icmp eq i1 %r1145, false
  %mok1145 = icmp eq i64 %m1145, 1085102592571150095
  %ok1145 = and i1 %rok1145, %mok1145
  call void @check(i1 %ok1145, ptr @add_old_neg_i64_name)
  store i64 1, ptr @cell_i64
  %r1146 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 0)
  %m1146 = load i64, ptr @cell_i64
  %rok1146 = icmp eq i1 %r1146, false
  %mok1146 = icmp eq i64 %m1146, 1
  %ok1146 = and i1 %rok1146, %mok1146
  call void @check(i1 %ok1146, ptr @add_old_neg_i64_name)
  store i64 1, ptr @cell_i64
  %r1147 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1)
  %m1147 = load i64, ptr @cell_i64
  %rok1147 = icmp eq i1 %r1147, false
  %mok1147 = icmp eq i64 %m1147, 2
  %ok1147 = and i1 %rok1147, %mok1147
  call void @check(i1 %ok1147, ptr @add_old_neg_i64_name)
  store i64 1, ptr @cell_i64
  %r1148 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -1)
  %m1148 = load i64, ptr @cell_i64
  %rok1148 = icmp eq i1 %r1148, true
  %mok1148 = icmp eq i64 %m1148, 0
  %ok1148 = and i1 %rok1148, %mok1148
  call void @check(i1 %ok1148, ptr @add_old_neg_i64_name)
  store i64 1, ptr @cell_i64
  %r1149 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1149 = load i64, ptr @cell_i64
  %rok1149 = icmp eq i1 %r1149, false
  %mok1149 = icmp eq i64 %m1149, -9223372036854775807
  %ok1149 = and i1 %rok1149, %mok1149
  call void @check(i1 %ok1149, ptr @add_old_neg_i64_name)
  store i64 1, ptr @cell_i64
  %r1150 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1150 = load i64, ptr @cell_i64
  %rok1150 = icmp eq i1 %r1150, false
  %mok1150 = icmp eq i64 %m1150, 1085102592571150096
  %ok1150 = and i1 %rok1150, %mok1150
  call void @check(i1 %ok1150, ptr @add_old_neg_i64_name)
  store i64 -1, ptr @cell_i64
  %r1151 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 0)
  %m1151 = load i64, ptr @cell_i64
  %rok1151 = icmp eq i1 %r1151, false
  %mok1151 = icmp eq i64 %m1151, -1
  %ok1151 = and i1 %rok1151, %mok1151
  call void @check(i1 %ok1151, ptr @add_old_neg_i64_name)
  store i64 -1, ptr @cell_i64
  %r1152 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1)
  %m1152 = load i64, ptr @cell_i64
  %rok1152 = icmp eq i1 %r1152, true
  %mok1152 = icmp eq i64 %m1152, 0
  %ok1152 = and i1 %rok1152, %mok1152
  call void @check(i1 %ok1152, ptr @add_old_neg_i64_name)
  store i64 -1, ptr @cell_i64
  %r1153 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -1)
  %m1153 = load i64, ptr @cell_i64
  %rok1153 = icmp eq i1 %r1153, false
  %mok1153 = icmp eq i64 %m1153, -2
  %ok1153 = and i1 %rok1153, %mok1153
  call void @check(i1 %ok1153, ptr @add_old_neg_i64_name)
  store i64 -1, ptr @cell_i64
  %r1154 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1154 = load i64, ptr @cell_i64
  %rok1154 = icmp eq i1 %r1154, false
  %mok1154 = icmp eq i64 %m1154, 9223372036854775807
  %ok1154 = and i1 %rok1154, %mok1154
  call void @check(i1 %ok1154, ptr @add_old_neg_i64_name)
  store i64 -1, ptr @cell_i64
  %r1155 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1155 = load i64, ptr @cell_i64
  %rok1155 = icmp eq i1 %r1155, false
  %mok1155 = icmp eq i64 %m1155, 1085102592571150094
  %ok1155 = and i1 %rok1155, %mok1155
  call void @check(i1 %ok1155, ptr @add_old_neg_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1156 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 0)
  %m1156 = load i64, ptr @cell_i64
  %rok1156 = icmp eq i1 %r1156, false
  %mok1156 = icmp eq i64 %m1156, -9223372036854775808
  %ok1156 = and i1 %rok1156, %mok1156
  call void @check(i1 %ok1156, ptr @add_old_neg_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1157 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1)
  %m1157 = load i64, ptr @cell_i64
  %rok1157 = icmp eq i1 %r1157, false
  %mok1157 = icmp eq i64 %m1157, -9223372036854775807
  %ok1157 = and i1 %rok1157, %mok1157
  call void @check(i1 %ok1157, ptr @add_old_neg_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1158 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -1)
  %m1158 = load i64, ptr @cell_i64
  %rok1158 = icmp eq i1 %r1158, false
  %mok1158 = icmp eq i64 %m1158, 9223372036854775807
  %ok1158 = and i1 %rok1158, %mok1158
  call void @check(i1 %ok1158, ptr @add_old_neg_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1159 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1159 = load i64, ptr @cell_i64
  %rok1159 = icmp eq i1 %r1159, true
  %mok1159 = icmp eq i64 %m1159, 0
  %ok1159 = and i1 %rok1159, %mok1159
  call void @check(i1 %ok1159, ptr @add_old_neg_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1160 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1160 = load i64, ptr @cell_i64
  %rok1160 = icmp eq i1 %r1160, false
  %mok1160 = icmp eq i64 %m1160, -8138269444283625713
  %ok1160 = and i1 %rok1160, %mok1160
  call void @check(i1 %ok1160, ptr @add_old_neg_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1161 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 0)
  %m1161 = load i64, ptr @cell_i64
  %rok1161 = icmp eq i1 %r1161, false
  %mok1161 = icmp eq i64 %m1161, 9223372036854775807
  %ok1161 = and i1 %rok1161, %mok1161
  call void @check(i1 %ok1161, ptr @add_old_neg_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1162 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1)
  %m1162 = load i64, ptr @cell_i64
  %rok1162 = icmp eq i1 %r1162, false
  %mok1162 = icmp eq i64 %m1162, -9223372036854775808
  %ok1162 = and i1 %rok1162, %mok1162
  call void @check(i1 %ok1162, ptr @add_old_neg_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1163 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -1)
  %m1163 = load i64, ptr @cell_i64
  %rok1163 = icmp eq i1 %r1163, false
  %mok1163 = icmp eq i64 %m1163, 9223372036854775806
  %ok1163 = and i1 %rok1163, %mok1163
  call void @check(i1 %ok1163, ptr @add_old_neg_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1164 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1164 = load i64, ptr @cell_i64
  %rok1164 = icmp eq i1 %r1164, false
  %mok1164 = icmp eq i64 %m1164, -1
  %ok1164 = and i1 %rok1164, %mok1164
  call void @check(i1 %ok1164, ptr @add_old_neg_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1165 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1165 = load i64, ptr @cell_i64
  %rok1165 = icmp eq i1 %r1165, false
  %mok1165 = icmp eq i64 %m1165, -8138269444283625714
  %ok1165 = and i1 %rok1165, %mok1165
  call void @check(i1 %ok1165, ptr @add_old_neg_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1166 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 0)
  %m1166 = load i64, ptr @cell_i64
  %rok1166 = icmp eq i1 %r1166, false
  %mok1166 = icmp eq i64 %m1166, 6510615555426900570
  %ok1166 = and i1 %rok1166, %mok1166
  call void @check(i1 %ok1166, ptr @add_old_neg_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1167 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1)
  %m1167 = load i64, ptr @cell_i64
  %rok1167 = icmp eq i1 %r1167, false
  %mok1167 = icmp eq i64 %m1167, 6510615555426900571
  %ok1167 = and i1 %rok1167, %mok1167
  call void @check(i1 %ok1167, ptr @add_old_neg_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1168 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -1)
  %m1168 = load i64, ptr @cell_i64
  %rok1168 = icmp eq i1 %r1168, false
  %mok1168 = icmp eq i64 %m1168, 6510615555426900569
  %ok1168 = and i1 %rok1168, %mok1168
  call void @check(i1 %ok1168, ptr @add_old_neg_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1169 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1169 = load i64, ptr @cell_i64
  %rok1169 = icmp eq i1 %r1169, false
  %mok1169 = icmp eq i64 %m1169, -2712756481427875238
  %ok1169 = and i1 %rok1169, %mok1169
  call void @check(i1 %ok1169, ptr @add_old_neg_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1170 = call i1 @add_old_neg_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1170 = load i64, ptr @cell_i64
  %rok1170 = icmp eq i1 %r1170, false
  %mok1170 = icmp eq i64 %m1170, 7595718147998050665
  %ok1170 = and i1 %rok1170, %mok1170
  call void @check(i1 %ok1170, ptr @add_old_neg_i64_name)
  store i32 0, ptr @cell_i32
  %r1171 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 0)
  %m1171 = load i32, ptr @cell_i32
  %rok1171 = icmp eq i1 %r1171, false
  %mok1171 = icmp eq i32 %m1171, 0
  %ok1171 = and i1 %rok1171, %mok1171
  call void @check(i1 %ok1171, ptr @sub_old_ult_i32_name)
  store i32 0, ptr @cell_i32
  %r1172 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 1)
  %m1172 = load i32, ptr @cell_i32
  %rok1172 = icmp eq i1 %r1172, true
  %mok1172 = icmp eq i32 %m1172, -1
  %ok1172 = and i1 %rok1172, %mok1172
  call void @check(i1 %ok1172, ptr @sub_old_ult_i32_name)
  store i32 0, ptr @cell_i32
  %r1173 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -1)
  %m1173 = load i32, ptr @cell_i32
  %rok1173 = icmp eq i1 %r1173, true
  %mok1173 = icmp eq i32 %m1173, 1
  %ok1173 = and i1 %rok1173, %mok1173
  call void @check(i1 %ok1173, ptr @sub_old_ult_i32_name)
  store i32 0, ptr @cell_i32
  %r1174 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -2147483648)
  %m1174 = load i32, ptr @cell_i32
  %rok1174 = icmp eq i1 %r1174, true
  %mok1174 = icmp eq i32 %m1174, -2147483648
  %ok1174 = and i1 %rok1174, %mok1174
  call void @check(i1 %ok1174, ptr @sub_old_ult_i32_name)
  store i32 0, ptr @cell_i32
  %r1175 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 252645135)
  %m1175 = load i32, ptr @cell_i32
  %rok1175 = icmp eq i1 %r1175, true
  %mok1175 = icmp eq i32 %m1175, -252645135
  %ok1175 = and i1 %rok1175, %mok1175
  call void @check(i1 %ok1175, ptr @sub_old_ult_i32_name)
  store i32 1, ptr @cell_i32
  %r1176 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 0)
  %m1176 = load i32, ptr @cell_i32
  %rok1176 = icmp eq i1 %r1176, false
  %mok1176 = icmp eq i32 %m1176, 1
  %ok1176 = and i1 %rok1176, %mok1176
  call void @check(i1 %ok1176, ptr @sub_old_ult_i32_name)
  store i32 1, ptr @cell_i32
  %r1177 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 1)
  %m1177 = load i32, ptr @cell_i32
  %rok1177 = icmp eq i1 %r1177, false
  %mok1177 = icmp eq i32 %m1177, 0
  %ok1177 = and i1 %rok1177, %mok1177
  call void @check(i1 %ok1177, ptr @sub_old_ult_i32_name)
  store i32 1, ptr @cell_i32
  %r1178 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -1)
  %m1178 = load i32, ptr @cell_i32
  %rok1178 = icmp eq i1 %r1178, true
  %mok1178 = icmp eq i32 %m1178, 2
  %ok1178 = and i1 %rok1178, %mok1178
  call void @check(i1 %ok1178, ptr @sub_old_ult_i32_name)
  store i32 1, ptr @cell_i32
  %r1179 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -2147483648)
  %m1179 = load i32, ptr @cell_i32
  %rok1179 = icmp eq i1 %r1179, true
  %mok1179 = icmp eq i32 %m1179, -2147483647
  %ok1179 = and i1 %rok1179, %mok1179
  call void @check(i1 %ok1179, ptr @sub_old_ult_i32_name)
  store i32 1, ptr @cell_i32
  %r1180 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 252645135)
  %m1180 = load i32, ptr @cell_i32
  %rok1180 = icmp eq i1 %r1180, true
  %mok1180 = icmp eq i32 %m1180, -252645134
  %ok1180 = and i1 %rok1180, %mok1180
  call void @check(i1 %ok1180, ptr @sub_old_ult_i32_name)
  store i32 -1, ptr @cell_i32
  %r1181 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 0)
  %m1181 = load i32, ptr @cell_i32
  %rok1181 = icmp eq i1 %r1181, false
  %mok1181 = icmp eq i32 %m1181, -1
  %ok1181 = and i1 %rok1181, %mok1181
  call void @check(i1 %ok1181, ptr @sub_old_ult_i32_name)
  store i32 -1, ptr @cell_i32
  %r1182 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 1)
  %m1182 = load i32, ptr @cell_i32
  %rok1182 = icmp eq i1 %r1182, false
  %mok1182 = icmp eq i32 %m1182, -2
  %ok1182 = and i1 %rok1182, %mok1182
  call void @check(i1 %ok1182, ptr @sub_old_ult_i32_name)
  store i32 -1, ptr @cell_i32
  %r1183 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -1)
  %m1183 = load i32, ptr @cell_i32
  %rok1183 = icmp eq i1 %r1183, false
  %mok1183 = icmp eq i32 %m1183, 0
  %ok1183 = and i1 %rok1183, %mok1183
  call void @check(i1 %ok1183, ptr @sub_old_ult_i32_name)
  store i32 -1, ptr @cell_i32
  %r1184 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -2147483648)
  %m1184 = load i32, ptr @cell_i32
  %rok1184 = icmp eq i1 %r1184, false
  %mok1184 = icmp eq i32 %m1184, 2147483647
  %ok1184 = and i1 %rok1184, %mok1184
  call void @check(i1 %ok1184, ptr @sub_old_ult_i32_name)
  store i32 -1, ptr @cell_i32
  %r1185 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 252645135)
  %m1185 = load i32, ptr @cell_i32
  %rok1185 = icmp eq i1 %r1185, false
  %mok1185 = icmp eq i32 %m1185, -252645136
  %ok1185 = and i1 %rok1185, %mok1185
  call void @check(i1 %ok1185, ptr @sub_old_ult_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1186 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 0)
  %m1186 = load i32, ptr @cell_i32
  %rok1186 = icmp eq i1 %r1186, false
  %mok1186 = icmp eq i32 %m1186, -2147483648
  %ok1186 = and i1 %rok1186, %mok1186
  call void @check(i1 %ok1186, ptr @sub_old_ult_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1187 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 1)
  %m1187 = load i32, ptr @cell_i32
  %rok1187 = icmp eq i1 %r1187, false
  %mok1187 = icmp eq i32 %m1187, 2147483647
  %ok1187 = and i1 %rok1187, %mok1187
  call void @check(i1 %ok1187, ptr @sub_old_ult_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1188 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -1)
  %m1188 = load i32, ptr @cell_i32
  %rok1188 = icmp eq i1 %r1188, true
  %mok1188 = icmp eq i32 %m1188, -2147483647
  %ok1188 = and i1 %rok1188, %mok1188
  call void @check(i1 %ok1188, ptr @sub_old_ult_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1189 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -2147483648)
  %m1189 = load i32, ptr @cell_i32
  %rok1189 = icmp eq i1 %r1189, false
  %mok1189 = icmp eq i32 %m1189, 0
  %ok1189 = and i1 %rok1189, %mok1189
  call void @check(i1 %ok1189, ptr @sub_old_ult_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1190 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 252645135)
  %m1190 = load i32, ptr @cell_i32
  %rok1190 = icmp eq i1 %r1190, false
  %mok1190 = icmp eq i32 %m1190, 1894838513
  %ok1190 = and i1 %rok1190, %mok1190
  call void @check(i1 %ok1190, ptr @sub_old_ult_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1191 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 0)
  %m1191 = load i32, ptr @cell_i32
  %rok1191 = icmp eq i1 %r1191, false
  %mok1191 = icmp eq i32 %m1191, 2147483647
  %ok1191 = and i1 %rok1191, %mok1191
  call void @check(i1 %ok1191, ptr @sub_old_ult_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1192 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 1)
  %m1192 = load i32, ptr @cell_i32
  %rok1192 = icmp eq i1 %r1192, false
  %mok1192 = icmp eq i32 %m1192, 2147483646
  %ok1192 = and i1 %rok1192, %mok1192
  call void @check(i1 %ok1192, ptr @sub_old_ult_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1193 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -1)
  %m1193 = load i32, ptr @cell_i32
  %rok1193 = icmp eq i1 %r1193, true
  %mok1193 = icmp eq i32 %m1193, -2147483648
  %ok1193 = and i1 %rok1193, %mok1193
  call void @check(i1 %ok1193, ptr @sub_old_ult_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1194 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -2147483648)
  %m1194 = load i32, ptr @cell_i32
  %rok1194 = icmp eq i1 %r1194, true
  %mok1194 = icmp eq i32 %m1194, -1
  %ok1194 = and i1 %rok1194, %mok1194
  call void @check(i1 %ok1194, ptr @sub_old_ult_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1195 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 252645135)
  %m1195 = load i32, ptr @cell_i32
  %rok1195 = icmp eq i1 %r1195, false
  %mok1195 = icmp eq i32 %m1195, 1894838512
  %ok1195 = and i1 %rok1195, %mok1195
  call void @check(i1 %ok1195, ptr @sub_old_ult_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1196 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 0)
  %m1196 = load i32, ptr @cell_i32
  %rok1196 = icmp eq i1 %r1196, false
  %mok1196 = icmp eq i32 %m1196, 1515870810
  %ok1196 = and i1 %rok1196, %mok1196
  call void @check(i1 %ok1196, ptr @sub_old_ult_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1197 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 1)
  %m1197 = load i32, ptr @cell_i32
  %rok1197 = icmp eq i1 %r1197, false
  %mok1197 = icmp eq i32 %m1197, 1515870809
  %ok1197 = and i1 %rok1197, %mok1197
  call void @check(i1 %ok1197, ptr @sub_old_ult_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1198 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -1)
  %m1198 = load i32, ptr @cell_i32
  %rok1198 = icmp eq i1 %r1198, true
  %mok1198 = icmp eq i32 %m1198, 1515870811
  %ok1198 = and i1 %rok1198, %mok1198
  call void @check(i1 %ok1198, ptr @sub_old_ult_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1199 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 -2147483648)
  %m1199 = load i32, ptr @cell_i32
  %rok1199 = icmp eq i1 %r1199, true
  %mok1199 = icmp eq i32 %m1199, -631612838
  %ok1199 = and i1 %rok1199, %mok1199
  call void @check(i1 %ok1199, ptr @sub_old_ult_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1200 = call i1 @sub_old_ult_i32(ptr @cell_i32, i32 252645135)
  %m1200 = load i32, ptr @cell_i32
  %rok1200 = icmp eq i1 %r1200, false
  %mok1200 = icmp eq i32 %m1200, 1263225675
  %ok1200 = and i1 %rok1200, %mok1200
  call void @check(i1 %ok1200, ptr @sub_old_ult_i32_name)
  store i32 0, ptr @cell_i32
  %r1201 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 0)
  %m1201 = load i32, ptr @cell_i32
  %rok1201 = icmp eq i1 %r1201, false
  %mok1201 = icmp eq i32 %m1201, 0
  %ok1201 = and i1 %rok1201, %mok1201
  call void @check(i1 %ok1201, ptr @sub_old_ugt_i32_name)
  store i32 0, ptr @cell_i32
  %r1202 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 1)
  %m1202 = load i32, ptr @cell_i32
  %rok1202 = icmp eq i1 %r1202, false
  %mok1202 = icmp eq i32 %m1202, -1
  %ok1202 = and i1 %rok1202, %mok1202
  call void @check(i1 %ok1202, ptr @sub_old_ugt_i32_name)
  store i32 0, ptr @cell_i32
  %r1203 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -1)
  %m1203 = load i32, ptr @cell_i32
  %rok1203 = icmp eq i1 %r1203, false
  %mok1203 = icmp eq i32 %m1203, 1
  %ok1203 = and i1 %rok1203, %mok1203
  call void @check(i1 %ok1203, ptr @sub_old_ugt_i32_name)
  store i32 0, ptr @cell_i32
  %r1204 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -2147483648)
  %m1204 = load i32, ptr @cell_i32
  %rok1204 = icmp eq i1 %r1204, false
  %mok1204 = icmp eq i32 %m1204, -2147483648
  %ok1204 = and i1 %rok1204, %mok1204
  call void @check(i1 %ok1204, ptr @sub_old_ugt_i32_name)
  store i32 0, ptr @cell_i32
  %r1205 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 252645135)
  %m1205 = load i32, ptr @cell_i32
  %rok1205 = icmp eq i1 %r1205, false
  %mok1205 = icmp eq i32 %m1205, -252645135
  %ok1205 = and i1 %rok1205, %mok1205
  call void @check(i1 %ok1205, ptr @sub_old_ugt_i32_name)
  store i32 1, ptr @cell_i32
  %r1206 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 0)
  %m1206 = load i32, ptr @cell_i32
  %rok1206 = icmp eq i1 %r1206, true
  %mok1206 = icmp eq i32 %m1206, 1
  %ok1206 = and i1 %rok1206, %mok1206
  call void @check(i1 %ok1206, ptr @sub_old_ugt_i32_name)
  store i32 1, ptr @cell_i32
  %r1207 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 1)
  %m1207 = load i32, ptr @cell_i32
  %rok1207 = icmp eq i1 %r1207, false
  %mok1207 = icmp eq i32 %m1207, 0
  %ok1207 = and i1 %rok1207, %mok1207
  call void @check(i1 %ok1207, ptr @sub_old_ugt_i32_name)
  store i32 1, ptr @cell_i32
  %r1208 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -1)
  %m1208 = load i32, ptr @cell_i32
  %rok1208 = icmp eq i1 %r1208, false
  %mok1208 = icmp eq i32 %m1208, 2
  %ok1208 = and i1 %rok1208, %mok1208
  call void @check(i1 %ok1208, ptr @sub_old_ugt_i32_name)
  store i32 1, ptr @cell_i32
  %r1209 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -2147483648)
  %m1209 = load i32, ptr @cell_i32
  %rok1209 = icmp eq i1 %r1209, false
  %mok1209 = icmp eq i32 %m1209, -2147483647
  %ok1209 = and i1 %rok1209, %mok1209
  call void @check(i1 %ok1209, ptr @sub_old_ugt_i32_name)
  store i32 1, ptr @cell_i32
  %r1210 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 252645135)
  %m1210 = load i32, ptr @cell_i32
  %rok1210 = icmp eq i1 %r1210, false
  %mok1210 = icmp eq i32 %m1210, -252645134
  %ok1210 = and i1 %rok1210, %mok1210
  call void @check(i1 %ok1210, ptr @sub_old_ugt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1211 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 0)
  %m1211 = load i32, ptr @cell_i32
  %rok1211 = icmp eq i1 %r1211, true
  %mok1211 = icmp eq i32 %m1211, -1
  %ok1211 = and i1 %rok1211, %mok1211
  call void @check(i1 %ok1211, ptr @sub_old_ugt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1212 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 1)
  %m1212 = load i32, ptr @cell_i32
  %rok1212 = icmp eq i1 %r1212, true
  %mok1212 = icmp eq i32 %m1212, -2
  %ok1212 = and i1 %rok1212, %mok1212
  call void @check(i1 %ok1212, ptr @sub_old_ugt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1213 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -1)
  %m1213 = load i32, ptr @cell_i32
  %rok1213 = icmp eq i1 %r1213, false
  %mok1213 = icmp eq i32 %m1213, 0
  %ok1213 = and i1 %rok1213, %mok1213
  call void @check(i1 %ok1213, ptr @sub_old_ugt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1214 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -2147483648)
  %m1214 = load i32, ptr @cell_i32
  %rok1214 = icmp eq i1 %r1214, true
  %mok1214 = icmp eq i32 %m1214, 2147483647
  %ok1214 = and i1 %rok1214, %mok1214
  call void @check(i1 %ok1214, ptr @sub_old_ugt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1215 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 252645135)
  %m1215 = load i32, ptr @cell_i32
  %rok1215 = icmp eq i1 %r1215, true
  %mok1215 = icmp eq i32 %m1215, -252645136
  %ok1215 = and i1 %rok1215, %mok1215
  call void @check(i1 %ok1215, ptr @sub_old_ugt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1216 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 0)
  %m1216 = load i32, ptr @cell_i32
  %rok1216 = icmp eq i1 %r1216, true
  %mok1216 = icmp eq i32 %m1216, -2147483648
  %ok1216 = and i1 %rok1216, %mok1216
  call void @check(i1 %ok1216, ptr @sub_old_ugt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1217 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 1)
  %m1217 = load i32, ptr @cell_i32
  %rok1217 = icmp eq i1 %r1217, true
  %mok1217 = icmp eq i32 %m1217, 2147483647
  %ok1217 = and i1 %rok1217, %mok1217
  call void @check(i1 %ok1217, ptr @sub_old_ugt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1218 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -1)
  %m1218 = load i32, ptr @cell_i32
  %rok1218 = icmp eq i1 %r1218, false
  %mok1218 = icmp eq i32 %m1218, -2147483647
  %ok1218 = and i1 %rok1218, %mok1218
  call void @check(i1 %ok1218, ptr @sub_old_ugt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1219 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -2147483648)
  %m1219 = load i32, ptr @cell_i32
  %rok1219 = icmp eq i1 %r1219, false
  %mok1219 = icmp eq i32 %m1219, 0
  %ok1219 = and i1 %rok1219, %mok1219
  call void @check(i1 %ok1219, ptr @sub_old_ugt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1220 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 252645135)
  %m1220 = load i32, ptr @cell_i32
  %rok1220 = icmp eq i1 %r1220, true
  %mok1220 = icmp eq i32 %m1220, 1894838513
  %ok1220 = and i1 %rok1220, %mok1220
  call void @check(i1 %ok1220, ptr @sub_old_ugt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1221 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 0)
  %m1221 = load i32, ptr @cell_i32
  %rok1221 = icmp eq i1 %r1221, true
  %mok1221 = icmp eq i32 %m1221, 2147483647
  %ok1221 = and i1 %rok1221, %mok1221
  call void @check(i1 %ok1221, ptr @sub_old_ugt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1222 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 1)
  %m1222 = load i32, ptr @cell_i32
  %rok1222 = icmp eq i1 %r1222, true
  %mok1222 = icmp eq i32 %m1222, 2147483646
  %ok1222 = and i1 %rok1222, %mok1222
  call void @check(i1 %ok1222, ptr @sub_old_ugt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1223 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -1)
  %m1223 = load i32, ptr @cell_i32
  %rok1223 = icmp eq i1 %r1223, false
  %mok1223 = icmp eq i32 %m1223, -2147483648
  %ok1223 = and i1 %rok1223, %mok1223
  call void @check(i1 %ok1223, ptr @sub_old_ugt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1224 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -2147483648)
  %m1224 = load i32, ptr @cell_i32
  %rok1224 = icmp eq i1 %r1224, false
  %mok1224 = icmp eq i32 %m1224, -1
  %ok1224 = and i1 %rok1224, %mok1224
  call void @check(i1 %ok1224, ptr @sub_old_ugt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1225 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 252645135)
  %m1225 = load i32, ptr @cell_i32
  %rok1225 = icmp eq i1 %r1225, true
  %mok1225 = icmp eq i32 %m1225, 1894838512
  %ok1225 = and i1 %rok1225, %mok1225
  call void @check(i1 %ok1225, ptr @sub_old_ugt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1226 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 0)
  %m1226 = load i32, ptr @cell_i32
  %rok1226 = icmp eq i1 %r1226, true
  %mok1226 = icmp eq i32 %m1226, 1515870810
  %ok1226 = and i1 %rok1226, %mok1226
  call void @check(i1 %ok1226, ptr @sub_old_ugt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1227 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 1)
  %m1227 = load i32, ptr @cell_i32
  %rok1227 = icmp eq i1 %r1227, true
  %mok1227 = icmp eq i32 %m1227, 1515870809
  %ok1227 = and i1 %rok1227, %mok1227
  call void @check(i1 %ok1227, ptr @sub_old_ugt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1228 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -1)
  %m1228 = load i32, ptr @cell_i32
  %rok1228 = icmp eq i1 %r1228, false
  %mok1228 = icmp eq i32 %m1228, 1515870811
  %ok1228 = and i1 %rok1228, %mok1228
  call void @check(i1 %ok1228, ptr @sub_old_ugt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1229 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 -2147483648)
  %m1229 = load i32, ptr @cell_i32
  %rok1229 = icmp eq i1 %r1229, false
  %mok1229 = icmp eq i32 %m1229, -631612838
  %ok1229 = and i1 %rok1229, %mok1229
  call void @check(i1 %ok1229, ptr @sub_old_ugt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1230 = call i1 @sub_old_ugt_i32(ptr @cell_i32, i32 252645135)
  %m1230 = load i32, ptr @cell_i32
  %rok1230 = icmp eq i1 %r1230, true
  %mok1230 = icmp eq i32 %m1230, 1263225675
  %ok1230 = and i1 %rok1230, %mok1230
  call void @check(i1 %ok1230, ptr @sub_old_ugt_i32_name)
  store i32 0, ptr @cell_i32
  %r1231 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 0)
  %m1231 = load i32, ptr @cell_i32
  %rok1231 = icmp eq i1 %r1231, true
  %mok1231 = icmp eq i32 %m1231, 0
  %ok1231 = and i1 %rok1231, %mok1231
  call void @check(i1 %ok1231, ptr @sub_old_ule_i32_name)
  store i32 0, ptr @cell_i32
  %r1232 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 1)
  %m1232 = load i32, ptr @cell_i32
  %rok1232 = icmp eq i1 %r1232, true
  %mok1232 = icmp eq i32 %m1232, -1
  %ok1232 = and i1 %rok1232, %mok1232
  call void @check(i1 %ok1232, ptr @sub_old_ule_i32_name)
  store i32 0, ptr @cell_i32
  %r1233 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -1)
  %m1233 = load i32, ptr @cell_i32
  %rok1233 = icmp eq i1 %r1233, true
  %mok1233 = icmp eq i32 %m1233, 1
  %ok1233 = and i1 %rok1233, %mok1233
  call void @check(i1 %ok1233, ptr @sub_old_ule_i32_name)
  store i32 0, ptr @cell_i32
  %r1234 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -2147483648)
  %m1234 = load i32, ptr @cell_i32
  %rok1234 = icmp eq i1 %r1234, true
  %mok1234 = icmp eq i32 %m1234, -2147483648
  %ok1234 = and i1 %rok1234, %mok1234
  call void @check(i1 %ok1234, ptr @sub_old_ule_i32_name)
  store i32 0, ptr @cell_i32
  %r1235 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 252645135)
  %m1235 = load i32, ptr @cell_i32
  %rok1235 = icmp eq i1 %r1235, true
  %mok1235 = icmp eq i32 %m1235, -252645135
  %ok1235 = and i1 %rok1235, %mok1235
  call void @check(i1 %ok1235, ptr @sub_old_ule_i32_name)
  store i32 1, ptr @cell_i32
  %r1236 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 0)
  %m1236 = load i32, ptr @cell_i32
  %rok1236 = icmp eq i1 %r1236, false
  %mok1236 = icmp eq i32 %m1236, 1
  %ok1236 = and i1 %rok1236, %mok1236
  call void @check(i1 %ok1236, ptr @sub_old_ule_i32_name)
  store i32 1, ptr @cell_i32
  %r1237 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 1)
  %m1237 = load i32, ptr @cell_i32
  %rok1237 = icmp eq i1 %r1237, true
  %mok1237 = icmp eq i32 %m1237, 0
  %ok1237 = and i1 %rok1237, %mok1237
  call void @check(i1 %ok1237, ptr @sub_old_ule_i32_name)
  store i32 1, ptr @cell_i32
  %r1238 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -1)
  %m1238 = load i32, ptr @cell_i32
  %rok1238 = icmp eq i1 %r1238, true
  %mok1238 = icmp eq i32 %m1238, 2
  %ok1238 = and i1 %rok1238, %mok1238
  call void @check(i1 %ok1238, ptr @sub_old_ule_i32_name)
  store i32 1, ptr @cell_i32
  %r1239 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -2147483648)
  %m1239 = load i32, ptr @cell_i32
  %rok1239 = icmp eq i1 %r1239, true
  %mok1239 = icmp eq i32 %m1239, -2147483647
  %ok1239 = and i1 %rok1239, %mok1239
  call void @check(i1 %ok1239, ptr @sub_old_ule_i32_name)
  store i32 1, ptr @cell_i32
  %r1240 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 252645135)
  %m1240 = load i32, ptr @cell_i32
  %rok1240 = icmp eq i1 %r1240, true
  %mok1240 = icmp eq i32 %m1240, -252645134
  %ok1240 = and i1 %rok1240, %mok1240
  call void @check(i1 %ok1240, ptr @sub_old_ule_i32_name)
  store i32 -1, ptr @cell_i32
  %r1241 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 0)
  %m1241 = load i32, ptr @cell_i32
  %rok1241 = icmp eq i1 %r1241, false
  %mok1241 = icmp eq i32 %m1241, -1
  %ok1241 = and i1 %rok1241, %mok1241
  call void @check(i1 %ok1241, ptr @sub_old_ule_i32_name)
  store i32 -1, ptr @cell_i32
  %r1242 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 1)
  %m1242 = load i32, ptr @cell_i32
  %rok1242 = icmp eq i1 %r1242, false
  %mok1242 = icmp eq i32 %m1242, -2
  %ok1242 = and i1 %rok1242, %mok1242
  call void @check(i1 %ok1242, ptr @sub_old_ule_i32_name)
  store i32 -1, ptr @cell_i32
  %r1243 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -1)
  %m1243 = load i32, ptr @cell_i32
  %rok1243 = icmp eq i1 %r1243, true
  %mok1243 = icmp eq i32 %m1243, 0
  %ok1243 = and i1 %rok1243, %mok1243
  call void @check(i1 %ok1243, ptr @sub_old_ule_i32_name)
  store i32 -1, ptr @cell_i32
  %r1244 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -2147483648)
  %m1244 = load i32, ptr @cell_i32
  %rok1244 = icmp eq i1 %r1244, false
  %mok1244 = icmp eq i32 %m1244, 2147483647
  %ok1244 = and i1 %rok1244, %mok1244
  call void @check(i1 %ok1244, ptr @sub_old_ule_i32_name)
  store i32 -1, ptr @cell_i32
  %r1245 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 252645135)
  %m1245 = load i32, ptr @cell_i32
  %rok1245 = icmp eq i1 %r1245, false
  %mok1245 = icmp eq i32 %m1245, -252645136
  %ok1245 = and i1 %rok1245, %mok1245
  call void @check(i1 %ok1245, ptr @sub_old_ule_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1246 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 0)
  %m1246 = load i32, ptr @cell_i32
  %rok1246 = icmp eq i1 %r1246, false
  %mok1246 = icmp eq i32 %m1246, -2147483648
  %ok1246 = and i1 %rok1246, %mok1246
  call void @check(i1 %ok1246, ptr @sub_old_ule_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1247 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 1)
  %m1247 = load i32, ptr @cell_i32
  %rok1247 = icmp eq i1 %r1247, false
  %mok1247 = icmp eq i32 %m1247, 2147483647
  %ok1247 = and i1 %rok1247, %mok1247
  call void @check(i1 %ok1247, ptr @sub_old_ule_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1248 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -1)
  %m1248 = load i32, ptr @cell_i32
  %rok1248 = icmp eq i1 %r1248, true
  %mok1248 = icmp eq i32 %m1248, -2147483647
  %ok1248 = and i1 %rok1248, %mok1248
  call void @check(i1 %ok1248, ptr @sub_old_ule_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1249 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -2147483648)
  %m1249 = load i32, ptr @cell_i32
  %rok1249 = icmp eq i1 %r1249, true
  %mok1249 = icmp eq i32 %m1249, 0
  %ok1249 = and i1 %rok1249, %mok1249
  call void @check(i1 %ok1249, ptr @sub_old_ule_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1250 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 252645135)
  %m1250 = load i32, ptr @cell_i32
  %rok1250 = icmp eq i1 %r1250, false
  %mok1250 = icmp eq i32 %m1250, 1894838513
  %ok1250 = and i1 %rok1250, %mok1250
  call void @check(i1 %ok1250, ptr @sub_old_ule_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1251 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 0)
  %m1251 = load i32, ptr @cell_i32
  %rok1251 = icmp eq i1 %r1251, false
  %mok1251 = icmp eq i32 %m1251, 2147483647
  %ok1251 = and i1 %rok1251, %mok1251
  call void @check(i1 %ok1251, ptr @sub_old_ule_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1252 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 1)
  %m1252 = load i32, ptr @cell_i32
  %rok1252 = icmp eq i1 %r1252, false
  %mok1252 = icmp eq i32 %m1252, 2147483646
  %ok1252 = and i1 %rok1252, %mok1252
  call void @check(i1 %ok1252, ptr @sub_old_ule_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1253 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -1)
  %m1253 = load i32, ptr @cell_i32
  %rok1253 = icmp eq i1 %r1253, true
  %mok1253 = icmp eq i32 %m1253, -2147483648
  %ok1253 = and i1 %rok1253, %mok1253
  call void @check(i1 %ok1253, ptr @sub_old_ule_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1254 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -2147483648)
  %m1254 = load i32, ptr @cell_i32
  %rok1254 = icmp eq i1 %r1254, true
  %mok1254 = icmp eq i32 %m1254, -1
  %ok1254 = and i1 %rok1254, %mok1254
  call void @check(i1 %ok1254, ptr @sub_old_ule_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1255 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 252645135)
  %m1255 = load i32, ptr @cell_i32
  %rok1255 = icmp eq i1 %r1255, false
  %mok1255 = icmp eq i32 %m1255, 1894838512
  %ok1255 = and i1 %rok1255, %mok1255
  call void @check(i1 %ok1255, ptr @sub_old_ule_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1256 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 0)
  %m1256 = load i32, ptr @cell_i32
  %rok1256 = icmp eq i1 %r1256, false
  %mok1256 = icmp eq i32 %m1256, 1515870810
  %ok1256 = and i1 %rok1256, %mok1256
  call void @check(i1 %ok1256, ptr @sub_old_ule_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1257 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 1)
  %m1257 = load i32, ptr @cell_i32
  %rok1257 = icmp eq i1 %r1257, false
  %mok1257 = icmp eq i32 %m1257, 1515870809
  %ok1257 = and i1 %rok1257, %mok1257
  call void @check(i1 %ok1257, ptr @sub_old_ule_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1258 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -1)
  %m1258 = load i32, ptr @cell_i32
  %rok1258 = icmp eq i1 %r1258, true
  %mok1258 = icmp eq i32 %m1258, 1515870811
  %ok1258 = and i1 %rok1258, %mok1258
  call void @check(i1 %ok1258, ptr @sub_old_ule_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1259 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 -2147483648)
  %m1259 = load i32, ptr @cell_i32
  %rok1259 = icmp eq i1 %r1259, true
  %mok1259 = icmp eq i32 %m1259, -631612838
  %ok1259 = and i1 %rok1259, %mok1259
  call void @check(i1 %ok1259, ptr @sub_old_ule_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1260 = call i1 @sub_old_ule_i32(ptr @cell_i32, i32 252645135)
  %m1260 = load i32, ptr @cell_i32
  %rok1260 = icmp eq i1 %r1260, false
  %mok1260 = icmp eq i32 %m1260, 1263225675
  %ok1260 = and i1 %rok1260, %mok1260
  call void @check(i1 %ok1260, ptr @sub_old_ule_i32_name)
  store i32 0, ptr @cell_i32
  %r1261 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 0)
  %m1261 = load i32, ptr @cell_i32
  %rok1261 = icmp eq i1 %r1261, true
  %mok1261 = icmp eq i32 %m1261, 0
  %ok1261 = and i1 %rok1261, %mok1261
  call void @check(i1 %ok1261, ptr @sub_old_uge_i32_name)
  store i32 0, ptr @cell_i32
  %r1262 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 1)
  %m1262 = load i32, ptr @cell_i32
  %rok1262 = icmp eq i1 %r1262, false
  %mok1262 = icmp eq i32 %m1262, -1
  %ok1262 = and i1 %rok1262, %mok1262
  call void @check(i1 %ok1262, ptr @sub_old_uge_i32_name)
  store i32 0, ptr @cell_i32
  %r1263 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -1)
  %m1263 = load i32, ptr @cell_i32
  %rok1263 = icmp eq i1 %r1263, false
  %mok1263 = icmp eq i32 %m1263, 1
  %ok1263 = and i1 %rok1263, %mok1263
  call void @check(i1 %ok1263, ptr @sub_old_uge_i32_name)
  store i32 0, ptr @cell_i32
  %r1264 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -2147483648)
  %m1264 = load i32, ptr @cell_i32
  %rok1264 = icmp eq i1 %r1264, false
  %mok1264 = icmp eq i32 %m1264, -2147483648
  %ok1264 = and i1 %rok1264, %mok1264
  call void @check(i1 %ok1264, ptr @sub_old_uge_i32_name)
  store i32 0, ptr @cell_i32
  %r1265 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 252645135)
  %m1265 = load i32, ptr @cell_i32
  %rok1265 = icmp eq i1 %r1265, false
  %mok1265 = icmp eq i32 %m1265, -252645135
  %ok1265 = and i1 %rok1265, %mok1265
  call void @check(i1 %ok1265, ptr @sub_old_uge_i32_name)
  store i32 1, ptr @cell_i32
  %r1266 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 0)
  %m1266 = load i32, ptr @cell_i32
  %rok1266 = icmp eq i1 %r1266, true
  %mok1266 = icmp eq i32 %m1266, 1
  %ok1266 = and i1 %rok1266, %mok1266
  call void @check(i1 %ok1266, ptr @sub_old_uge_i32_name)
  store i32 1, ptr @cell_i32
  %r1267 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 1)
  %m1267 = load i32, ptr @cell_i32
  %rok1267 = icmp eq i1 %r1267, true
  %mok1267 = icmp eq i32 %m1267, 0
  %ok1267 = and i1 %rok1267, %mok1267
  call void @check(i1 %ok1267, ptr @sub_old_uge_i32_name)
  store i32 1, ptr @cell_i32
  %r1268 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -1)
  %m1268 = load i32, ptr @cell_i32
  %rok1268 = icmp eq i1 %r1268, false
  %mok1268 = icmp eq i32 %m1268, 2
  %ok1268 = and i1 %rok1268, %mok1268
  call void @check(i1 %ok1268, ptr @sub_old_uge_i32_name)
  store i32 1, ptr @cell_i32
  %r1269 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -2147483648)
  %m1269 = load i32, ptr @cell_i32
  %rok1269 = icmp eq i1 %r1269, false
  %mok1269 = icmp eq i32 %m1269, -2147483647
  %ok1269 = and i1 %rok1269, %mok1269
  call void @check(i1 %ok1269, ptr @sub_old_uge_i32_name)
  store i32 1, ptr @cell_i32
  %r1270 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 252645135)
  %m1270 = load i32, ptr @cell_i32
  %rok1270 = icmp eq i1 %r1270, false
  %mok1270 = icmp eq i32 %m1270, -252645134
  %ok1270 = and i1 %rok1270, %mok1270
  call void @check(i1 %ok1270, ptr @sub_old_uge_i32_name)
  store i32 -1, ptr @cell_i32
  %r1271 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 0)
  %m1271 = load i32, ptr @cell_i32
  %rok1271 = icmp eq i1 %r1271, true
  %mok1271 = icmp eq i32 %m1271, -1
  %ok1271 = and i1 %rok1271, %mok1271
  call void @check(i1 %ok1271, ptr @sub_old_uge_i32_name)
  store i32 -1, ptr @cell_i32
  %r1272 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 1)
  %m1272 = load i32, ptr @cell_i32
  %rok1272 = icmp eq i1 %r1272, true
  %mok1272 = icmp eq i32 %m1272, -2
  %ok1272 = and i1 %rok1272, %mok1272
  call void @check(i1 %ok1272, ptr @sub_old_uge_i32_name)
  store i32 -1, ptr @cell_i32
  %r1273 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -1)
  %m1273 = load i32, ptr @cell_i32
  %rok1273 = icmp eq i1 %r1273, true
  %mok1273 = icmp eq i32 %m1273, 0
  %ok1273 = and i1 %rok1273, %mok1273
  call void @check(i1 %ok1273, ptr @sub_old_uge_i32_name)
  store i32 -1, ptr @cell_i32
  %r1274 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -2147483648)
  %m1274 = load i32, ptr @cell_i32
  %rok1274 = icmp eq i1 %r1274, true
  %mok1274 = icmp eq i32 %m1274, 2147483647
  %ok1274 = and i1 %rok1274, %mok1274
  call void @check(i1 %ok1274, ptr @sub_old_uge_i32_name)
  store i32 -1, ptr @cell_i32
  %r1275 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 252645135)
  %m1275 = load i32, ptr @cell_i32
  %rok1275 = icmp eq i1 %r1275, true
  %mok1275 = icmp eq i32 %m1275, -252645136
  %ok1275 = and i1 %rok1275, %mok1275
  call void @check(i1 %ok1275, ptr @sub_old_uge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1276 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 0)
  %m1276 = load i32, ptr @cell_i32
  %rok1276 = icmp eq i1 %r1276, true
  %mok1276 = icmp eq i32 %m1276, -2147483648
  %ok1276 = and i1 %rok1276, %mok1276
  call void @check(i1 %ok1276, ptr @sub_old_uge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1277 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 1)
  %m1277 = load i32, ptr @cell_i32
  %rok1277 = icmp eq i1 %r1277, true
  %mok1277 = icmp eq i32 %m1277, 2147483647
  %ok1277 = and i1 %rok1277, %mok1277
  call void @check(i1 %ok1277, ptr @sub_old_uge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1278 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -1)
  %m1278 = load i32, ptr @cell_i32
  %rok1278 = icmp eq i1 %r1278, false
  %mok1278 = icmp eq i32 %m1278, -2147483647
  %ok1278 = and i1 %rok1278, %mok1278
  call void @check(i1 %ok1278, ptr @sub_old_uge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1279 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -2147483648)
  %m1279 = load i32, ptr @cell_i32
  %rok1279 = icmp eq i1 %r1279, true
  %mok1279 = icmp eq i32 %m1279, 0
  %ok1279 = and i1 %rok1279, %mok1279
  call void @check(i1 %ok1279, ptr @sub_old_uge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1280 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 252645135)
  %m1280 = load i32, ptr @cell_i32
  %rok1280 = icmp eq i1 %r1280, true
  %mok1280 = icmp eq i32 %m1280, 1894838513
  %ok1280 = and i1 %rok1280, %mok1280
  call void @check(i1 %ok1280, ptr @sub_old_uge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1281 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 0)
  %m1281 = load i32, ptr @cell_i32
  %rok1281 = icmp eq i1 %r1281, true
  %mok1281 = icmp eq i32 %m1281, 2147483647
  %ok1281 = and i1 %rok1281, %mok1281
  call void @check(i1 %ok1281, ptr @sub_old_uge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1282 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 1)
  %m1282 = load i32, ptr @cell_i32
  %rok1282 = icmp eq i1 %r1282, true
  %mok1282 = icmp eq i32 %m1282, 2147483646
  %ok1282 = and i1 %rok1282, %mok1282
  call void @check(i1 %ok1282, ptr @sub_old_uge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1283 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -1)
  %m1283 = load i32, ptr @cell_i32
  %rok1283 = icmp eq i1 %r1283, false
  %mok1283 = icmp eq i32 %m1283, -2147483648
  %ok1283 = and i1 %rok1283, %mok1283
  call void @check(i1 %ok1283, ptr @sub_old_uge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1284 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -2147483648)
  %m1284 = load i32, ptr @cell_i32
  %rok1284 = icmp eq i1 %r1284, false
  %mok1284 = icmp eq i32 %m1284, -1
  %ok1284 = and i1 %rok1284, %mok1284
  call void @check(i1 %ok1284, ptr @sub_old_uge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1285 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 252645135)
  %m1285 = load i32, ptr @cell_i32
  %rok1285 = icmp eq i1 %r1285, true
  %mok1285 = icmp eq i32 %m1285, 1894838512
  %ok1285 = and i1 %rok1285, %mok1285
  call void @check(i1 %ok1285, ptr @sub_old_uge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1286 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 0)
  %m1286 = load i32, ptr @cell_i32
  %rok1286 = icmp eq i1 %r1286, true
  %mok1286 = icmp eq i32 %m1286, 1515870810
  %ok1286 = and i1 %rok1286, %mok1286
  call void @check(i1 %ok1286, ptr @sub_old_uge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1287 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 1)
  %m1287 = load i32, ptr @cell_i32
  %rok1287 = icmp eq i1 %r1287, true
  %mok1287 = icmp eq i32 %m1287, 1515870809
  %ok1287 = and i1 %rok1287, %mok1287
  call void @check(i1 %ok1287, ptr @sub_old_uge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1288 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -1)
  %m1288 = load i32, ptr @cell_i32
  %rok1288 = icmp eq i1 %r1288, false
  %mok1288 = icmp eq i32 %m1288, 1515870811
  %ok1288 = and i1 %rok1288, %mok1288
  call void @check(i1 %ok1288, ptr @sub_old_uge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1289 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 -2147483648)
  %m1289 = load i32, ptr @cell_i32
  %rok1289 = icmp eq i1 %r1289, false
  %mok1289 = icmp eq i32 %m1289, -631612838
  %ok1289 = and i1 %rok1289, %mok1289
  call void @check(i1 %ok1289, ptr @sub_old_uge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1290 = call i1 @sub_old_uge_i32(ptr @cell_i32, i32 252645135)
  %m1290 = load i32, ptr @cell_i32
  %rok1290 = icmp eq i1 %r1290, true
  %mok1290 = icmp eq i32 %m1290, 1263225675
  %ok1290 = and i1 %rok1290, %mok1290
  call void @check(i1 %ok1290, ptr @sub_old_uge_i32_name)
  store i32 0, ptr @cell_i32
  %r1291 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 0)
  %m1291 = load i32, ptr @cell_i32
  %rok1291 = icmp eq i1 %r1291, false
  %mok1291 = icmp eq i32 %m1291, 0
  %ok1291 = and i1 %rok1291, %mok1291
  call void @check(i1 %ok1291, ptr @sub_old_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r1292 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 1)
  %m1292 = load i32, ptr @cell_i32
  %rok1292 = icmp eq i1 %r1292, true
  %mok1292 = icmp eq i32 %m1292, -1
  %ok1292 = and i1 %rok1292, %mok1292
  call void @check(i1 %ok1292, ptr @sub_old_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r1293 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -1)
  %m1293 = load i32, ptr @cell_i32
  %rok1293 = icmp eq i1 %r1293, false
  %mok1293 = icmp eq i32 %m1293, 1
  %ok1293 = and i1 %rok1293, %mok1293
  call void @check(i1 %ok1293, ptr @sub_old_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r1294 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m1294 = load i32, ptr @cell_i32
  %rok1294 = icmp eq i1 %r1294, false
  %mok1294 = icmp eq i32 %m1294, -2147483648
  %ok1294 = and i1 %rok1294, %mok1294
  call void @check(i1 %ok1294, ptr @sub_old_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r1295 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 252645135)
  %m1295 = load i32, ptr @cell_i32
  %rok1295 = icmp eq i1 %r1295, true
  %mok1295 = icmp eq i32 %m1295, -252645135
  %ok1295 = and i1 %rok1295, %mok1295
  call void @check(i1 %ok1295, ptr @sub_old_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r1296 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 0)
  %m1296 = load i32, ptr @cell_i32
  %rok1296 = icmp eq i1 %r1296, false
  %mok1296 = icmp eq i32 %m1296, 1
  %ok1296 = and i1 %rok1296, %mok1296
  call void @check(i1 %ok1296, ptr @sub_old_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r1297 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 1)
  %m1297 = load i32, ptr @cell_i32
  %rok1297 = icmp eq i1 %r1297, false
  %mok1297 = icmp eq i32 %m1297, 0
  %ok1297 = and i1 %rok1297, %mok1297
  call void @check(i1 %ok1297, ptr @sub_old_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r1298 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -1)
  %m1298 = load i32, ptr @cell_i32
  %rok1298 = icmp eq i1 %r1298, false
  %mok1298 = icmp eq i32 %m1298, 2
  %ok1298 = and i1 %rok1298, %mok1298
  call void @check(i1 %ok1298, ptr @sub_old_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r1299 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m1299 = load i32, ptr @cell_i32
  %rok1299 = icmp eq i1 %r1299, false
  %mok1299 = icmp eq i32 %m1299, -2147483647
  %ok1299 = and i1 %rok1299, %mok1299
  call void @check(i1 %ok1299, ptr @sub_old_slt_i32_name)
  store i32 1, ptr @cell_i32
  %r1300 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 252645135)
  %m1300 = load i32, ptr @cell_i32
  %rok1300 = icmp eq i1 %r1300, true
  %mok1300 = icmp eq i32 %m1300, -252645134
  %ok1300 = and i1 %rok1300, %mok1300
  call void @check(i1 %ok1300, ptr @sub_old_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1301 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 0)
  %m1301 = load i32, ptr @cell_i32
  %rok1301 = icmp eq i1 %r1301, true
  %mok1301 = icmp eq i32 %m1301, -1
  %ok1301 = and i1 %rok1301, %mok1301
  call void @check(i1 %ok1301, ptr @sub_old_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1302 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 1)
  %m1302 = load i32, ptr @cell_i32
  %rok1302 = icmp eq i1 %r1302, true
  %mok1302 = icmp eq i32 %m1302, -2
  %ok1302 = and i1 %rok1302, %mok1302
  call void @check(i1 %ok1302, ptr @sub_old_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1303 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -1)
  %m1303 = load i32, ptr @cell_i32
  %rok1303 = icmp eq i1 %r1303, false
  %mok1303 = icmp eq i32 %m1303, 0
  %ok1303 = and i1 %rok1303, %mok1303
  call void @check(i1 %ok1303, ptr @sub_old_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1304 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m1304 = load i32, ptr @cell_i32
  %rok1304 = icmp eq i1 %r1304, false
  %mok1304 = icmp eq i32 %m1304, 2147483647
  %ok1304 = and i1 %rok1304, %mok1304
  call void @check(i1 %ok1304, ptr @sub_old_slt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1305 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 252645135)
  %m1305 = load i32, ptr @cell_i32
  %rok1305 = icmp eq i1 %r1305, true
  %mok1305 = icmp eq i32 %m1305, -252645136
  %ok1305 = and i1 %rok1305, %mok1305
  call void @check(i1 %ok1305, ptr @sub_old_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1306 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 0)
  %m1306 = load i32, ptr @cell_i32
  %rok1306 = icmp eq i1 %r1306, true
  %mok1306 = icmp eq i32 %m1306, -2147483648
  %ok1306 = and i1 %rok1306, %mok1306
  call void @check(i1 %ok1306, ptr @sub_old_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1307 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 1)
  %m1307 = load i32, ptr @cell_i32
  %rok1307 = icmp eq i1 %r1307, true
  %mok1307 = icmp eq i32 %m1307, 2147483647
  %ok1307 = and i1 %rok1307, %mok1307
  call void @check(i1 %ok1307, ptr @sub_old_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1308 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -1)
  %m1308 = load i32, ptr @cell_i32
  %rok1308 = icmp eq i1 %r1308, true
  %mok1308 = icmp eq i32 %m1308, -2147483647
  %ok1308 = and i1 %rok1308, %mok1308
  call void @check(i1 %ok1308, ptr @sub_old_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1309 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m1309 = load i32, ptr @cell_i32
  %rok1309 = icmp eq i1 %r1309, false
  %mok1309 = icmp eq i32 %m1309, 0
  %ok1309 = and i1 %rok1309, %mok1309
  call void @check(i1 %ok1309, ptr @sub_old_slt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1310 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 252645135)
  %m1310 = load i32, ptr @cell_i32
  %rok1310 = icmp eq i1 %r1310, true
  %mok1310 = icmp eq i32 %m1310, 1894838513
  %ok1310 = and i1 %rok1310, %mok1310
  call void @check(i1 %ok1310, ptr @sub_old_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1311 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 0)
  %m1311 = load i32, ptr @cell_i32
  %rok1311 = icmp eq i1 %r1311, false
  %mok1311 = icmp eq i32 %m1311, 2147483647
  %ok1311 = and i1 %rok1311, %mok1311
  call void @check(i1 %ok1311, ptr @sub_old_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1312 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 1)
  %m1312 = load i32, ptr @cell_i32
  %rok1312 = icmp eq i1 %r1312, false
  %mok1312 = icmp eq i32 %m1312, 2147483646
  %ok1312 = and i1 %rok1312, %mok1312
  call void @check(i1 %ok1312, ptr @sub_old_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1313 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -1)
  %m1313 = load i32, ptr @cell_i32
  %rok1313 = icmp eq i1 %r1313, false
  %mok1313 = icmp eq i32 %m1313, -2147483648
  %ok1313 = and i1 %rok1313, %mok1313
  call void @check(i1 %ok1313, ptr @sub_old_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1314 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m1314 = load i32, ptr @cell_i32
  %rok1314 = icmp eq i1 %r1314, false
  %mok1314 = icmp eq i32 %m1314, -1
  %ok1314 = and i1 %rok1314, %mok1314
  call void @check(i1 %ok1314, ptr @sub_old_slt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1315 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 252645135)
  %m1315 = load i32, ptr @cell_i32
  %rok1315 = icmp eq i1 %r1315, false
  %mok1315 = icmp eq i32 %m1315, 1894838512
  %ok1315 = and i1 %rok1315, %mok1315
  call void @check(i1 %ok1315, ptr @sub_old_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1316 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 0)
  %m1316 = load i32, ptr @cell_i32
  %rok1316 = icmp eq i1 %r1316, false
  %mok1316 = icmp eq i32 %m1316, 1515870810
  %ok1316 = and i1 %rok1316, %mok1316
  call void @check(i1 %ok1316, ptr @sub_old_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1317 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 1)
  %m1317 = load i32, ptr @cell_i32
  %rok1317 = icmp eq i1 %r1317, false
  %mok1317 = icmp eq i32 %m1317, 1515870809
  %ok1317 = and i1 %rok1317, %mok1317
  call void @check(i1 %ok1317, ptr @sub_old_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1318 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -1)
  %m1318 = load i32, ptr @cell_i32
  %rok1318 = icmp eq i1 %r1318, false
  %mok1318 = icmp eq i32 %m1318, 1515870811
  %ok1318 = and i1 %rok1318, %mok1318
  call void @check(i1 %ok1318, ptr @sub_old_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1319 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 -2147483648)
  %m1319 = load i32, ptr @cell_i32
  %rok1319 = icmp eq i1 %r1319, false
  %mok1319 = icmp eq i32 %m1319, -631612838
  %ok1319 = and i1 %rok1319, %mok1319
  call void @check(i1 %ok1319, ptr @sub_old_slt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1320 = call i1 @sub_old_slt_i32(ptr @cell_i32, i32 252645135)
  %m1320 = load i32, ptr @cell_i32
  %rok1320 = icmp eq i1 %r1320, false
  %mok1320 = icmp eq i32 %m1320, 1263225675
  %ok1320 = and i1 %rok1320, %mok1320
  call void @check(i1 %ok1320, ptr @sub_old_slt_i32_name)
  store i32 0, ptr @cell_i32
  %r1321 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 0)
  %m1321 = load i32, ptr @cell_i32
  %rok1321 = icmp eq i1 %r1321, false
  %mok1321 = icmp eq i32 %m1321, 0
  %ok1321 = and i1 %rok1321, %mok1321
  call void @check(i1 %ok1321, ptr @sub_old_sgt_i32_name)
  store i32 0, ptr @cell_i32
  %r1322 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 1)
  %m1322 = load i32, ptr @cell_i32
  %rok1322 = icmp eq i1 %r1322, false
  %mok1322 = icmp eq i32 %m1322, -1
  %ok1322 = and i1 %rok1322, %mok1322
  call void @check(i1 %ok1322, ptr @sub_old_sgt_i32_name)
  store i32 0, ptr @cell_i32
  %r1323 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -1)
  %m1323 = load i32, ptr @cell_i32
  %rok1323 = icmp eq i1 %r1323, true
  %mok1323 = icmp eq i32 %m1323, 1
  %ok1323 = and i1 %rok1323, %mok1323
  call void @check(i1 %ok1323, ptr @sub_old_sgt_i32_name)
  store i32 0, ptr @cell_i32
  %r1324 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m1324 = load i32, ptr @cell_i32
  %rok1324 = icmp eq i1 %r1324, true
  %mok1324 = icmp eq i32 %m1324, -2147483648
  %ok1324 = and i1 %rok1324, %mok1324
  call void @check(i1 %ok1324, ptr @sub_old_sgt_i32_name)
  store i32 0, ptr @cell_i32
  %r1325 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 252645135)
  %m1325 = load i32, ptr @cell_i32
  %rok1325 = icmp eq i1 %r1325, false
  %mok1325 = icmp eq i32 %m1325, -252645135
  %ok1325 = and i1 %rok1325, %mok1325
  call void @check(i1 %ok1325, ptr @sub_old_sgt_i32_name)
  store i32 1, ptr @cell_i32
  %r1326 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 0)
  %m1326 = load i32, ptr @cell_i32
  %rok1326 = icmp eq i1 %r1326, true
  %mok1326 = icmp eq i32 %m1326, 1
  %ok1326 = and i1 %rok1326, %mok1326
  call void @check(i1 %ok1326, ptr @sub_old_sgt_i32_name)
  store i32 1, ptr @cell_i32
  %r1327 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 1)
  %m1327 = load i32, ptr @cell_i32
  %rok1327 = icmp eq i1 %r1327, false
  %mok1327 = icmp eq i32 %m1327, 0
  %ok1327 = and i1 %rok1327, %mok1327
  call void @check(i1 %ok1327, ptr @sub_old_sgt_i32_name)
  store i32 1, ptr @cell_i32
  %r1328 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -1)
  %m1328 = load i32, ptr @cell_i32
  %rok1328 = icmp eq i1 %r1328, true
  %mok1328 = icmp eq i32 %m1328, 2
  %ok1328 = and i1 %rok1328, %mok1328
  call void @check(i1 %ok1328, ptr @sub_old_sgt_i32_name)
  store i32 1, ptr @cell_i32
  %r1329 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m1329 = load i32, ptr @cell_i32
  %rok1329 = icmp eq i1 %r1329, true
  %mok1329 = icmp eq i32 %m1329, -2147483647
  %ok1329 = and i1 %rok1329, %mok1329
  call void @check(i1 %ok1329, ptr @sub_old_sgt_i32_name)
  store i32 1, ptr @cell_i32
  %r1330 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 252645135)
  %m1330 = load i32, ptr @cell_i32
  %rok1330 = icmp eq i1 %r1330, false
  %mok1330 = icmp eq i32 %m1330, -252645134
  %ok1330 = and i1 %rok1330, %mok1330
  call void @check(i1 %ok1330, ptr @sub_old_sgt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1331 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 0)
  %m1331 = load i32, ptr @cell_i32
  %rok1331 = icmp eq i1 %r1331, false
  %mok1331 = icmp eq i32 %m1331, -1
  %ok1331 = and i1 %rok1331, %mok1331
  call void @check(i1 %ok1331, ptr @sub_old_sgt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1332 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 1)
  %m1332 = load i32, ptr @cell_i32
  %rok1332 = icmp eq i1 %r1332, false
  %mok1332 = icmp eq i32 %m1332, -2
  %ok1332 = and i1 %rok1332, %mok1332
  call void @check(i1 %ok1332, ptr @sub_old_sgt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1333 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -1)
  %m1333 = load i32, ptr @cell_i32
  %rok1333 = icmp eq i1 %r1333, false
  %mok1333 = icmp eq i32 %m1333, 0
  %ok1333 = and i1 %rok1333, %mok1333
  call void @check(i1 %ok1333, ptr @sub_old_sgt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1334 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m1334 = load i32, ptr @cell_i32
  %rok1334 = icmp eq i1 %r1334, true
  %mok1334 = icmp eq i32 %m1334, 2147483647
  %ok1334 = and i1 %rok1334, %mok1334
  call void @check(i1 %ok1334, ptr @sub_old_sgt_i32_name)
  store i32 -1, ptr @cell_i32
  %r1335 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 252645135)
  %m1335 = load i32, ptr @cell_i32
  %rok1335 = icmp eq i1 %r1335, false
  %mok1335 = icmp eq i32 %m1335, -252645136
  %ok1335 = and i1 %rok1335, %mok1335
  call void @check(i1 %ok1335, ptr @sub_old_sgt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1336 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 0)
  %m1336 = load i32, ptr @cell_i32
  %rok1336 = icmp eq i1 %r1336, false
  %mok1336 = icmp eq i32 %m1336, -2147483648
  %ok1336 = and i1 %rok1336, %mok1336
  call void @check(i1 %ok1336, ptr @sub_old_sgt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1337 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 1)
  %m1337 = load i32, ptr @cell_i32
  %rok1337 = icmp eq i1 %r1337, false
  %mok1337 = icmp eq i32 %m1337, 2147483647
  %ok1337 = and i1 %rok1337, %mok1337
  call void @check(i1 %ok1337, ptr @sub_old_sgt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1338 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -1)
  %m1338 = load i32, ptr @cell_i32
  %rok1338 = icmp eq i1 %r1338, false
  %mok1338 = icmp eq i32 %m1338, -2147483647
  %ok1338 = and i1 %rok1338, %mok1338
  call void @check(i1 %ok1338, ptr @sub_old_sgt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1339 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m1339 = load i32, ptr @cell_i32
  %rok1339 = icmp eq i1 %r1339, false
  %mok1339 = icmp eq i32 %m1339, 0
  %ok1339 = and i1 %rok1339, %mok1339
  call void @check(i1 %ok1339, ptr @sub_old_sgt_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1340 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 252645135)
  %m1340 = load i32, ptr @cell_i32
  %rok1340 = icmp eq i1 %r1340, false
  %mok1340 = icmp eq i32 %m1340, 1894838513
  %ok1340 = and i1 %rok1340, %mok1340
  call void @check(i1 %ok1340, ptr @sub_old_sgt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1341 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 0)
  %m1341 = load i32, ptr @cell_i32
  %rok1341 = icmp eq i1 %r1341, true
  %mok1341 = icmp eq i32 %m1341, 2147483647
  %ok1341 = and i1 %rok1341, %mok1341
  call void @check(i1 %ok1341, ptr @sub_old_sgt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1342 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 1)
  %m1342 = load i32, ptr @cell_i32
  %rok1342 = icmp eq i1 %r1342, true
  %mok1342 = icmp eq i32 %m1342, 2147483646
  %ok1342 = and i1 %rok1342, %mok1342
  call void @check(i1 %ok1342, ptr @sub_old_sgt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1343 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -1)
  %m1343 = load i32, ptr @cell_i32
  %rok1343 = icmp eq i1 %r1343, true
  %mok1343 = icmp eq i32 %m1343, -2147483648
  %ok1343 = and i1 %rok1343, %mok1343
  call void @check(i1 %ok1343, ptr @sub_old_sgt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1344 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m1344 = load i32, ptr @cell_i32
  %rok1344 = icmp eq i1 %r1344, true
  %mok1344 = icmp eq i32 %m1344, -1
  %ok1344 = and i1 %rok1344, %mok1344
  call void @check(i1 %ok1344, ptr @sub_old_sgt_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1345 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 252645135)
  %m1345 = load i32, ptr @cell_i32
  %rok1345 = icmp eq i1 %r1345, true
  %mok1345 = icmp eq i32 %m1345, 1894838512
  %ok1345 = and i1 %rok1345, %mok1345
  call void @check(i1 %ok1345, ptr @sub_old_sgt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1346 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 0)
  %m1346 = load i32, ptr @cell_i32
  %rok1346 = icmp eq i1 %r1346, true
  %mok1346 = icmp eq i32 %m1346, 1515870810
  %ok1346 = and i1 %rok1346, %mok1346
  call void @check(i1 %ok1346, ptr @sub_old_sgt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1347 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 1)
  %m1347 = load i32, ptr @cell_i32
  %rok1347 = icmp eq i1 %r1347, true
  %mok1347 = icmp eq i32 %m1347, 1515870809
  %ok1347 = and i1 %rok1347, %mok1347
  call void @check(i1 %ok1347, ptr @sub_old_sgt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1348 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -1)
  %m1348 = load i32, ptr @cell_i32
  %rok1348 = icmp eq i1 %r1348, true
  %mok1348 = icmp eq i32 %m1348, 1515870811
  %ok1348 = and i1 %rok1348, %mok1348
  call void @check(i1 %ok1348, ptr @sub_old_sgt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1349 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 -2147483648)
  %m1349 = load i32, ptr @cell_i32
  %rok1349 = icmp eq i1 %r1349, true
  %mok1349 = icmp eq i32 %m1349, -631612838
  %ok1349 = and i1 %rok1349, %mok1349
  call void @check(i1 %ok1349, ptr @sub_old_sgt_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1350 = call i1 @sub_old_sgt_i32(ptr @cell_i32, i32 252645135)
  %m1350 = load i32, ptr @cell_i32
  %rok1350 = icmp eq i1 %r1350, true
  %mok1350 = icmp eq i32 %m1350, 1263225675
  %ok1350 = and i1 %rok1350, %mok1350
  call void @check(i1 %ok1350, ptr @sub_old_sgt_i32_name)
  store i32 0, ptr @cell_i32
  %r1351 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 0)
  %m1351 = load i32, ptr @cell_i32
  %rok1351 = icmp eq i1 %r1351, true
  %mok1351 = icmp eq i32 %m1351, 0
  %ok1351 = and i1 %rok1351, %mok1351
  call void @check(i1 %ok1351, ptr @sub_old_sle_i32_name)
  store i32 0, ptr @cell_i32
  %r1352 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 1)
  %m1352 = load i32, ptr @cell_i32
  %rok1352 = icmp eq i1 %r1352, true
  %mok1352 = icmp eq i32 %m1352, -1
  %ok1352 = and i1 %rok1352, %mok1352
  call void @check(i1 %ok1352, ptr @sub_old_sle_i32_name)
  store i32 0, ptr @cell_i32
  %r1353 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -1)
  %m1353 = load i32, ptr @cell_i32
  %rok1353 = icmp eq i1 %r1353, false
  %mok1353 = icmp eq i32 %m1353, 1
  %ok1353 = and i1 %rok1353, %mok1353
  call void @check(i1 %ok1353, ptr @sub_old_sle_i32_name)
  store i32 0, ptr @cell_i32
  %r1354 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m1354 = load i32, ptr @cell_i32
  %rok1354 = icmp eq i1 %r1354, false
  %mok1354 = icmp eq i32 %m1354, -2147483648
  %ok1354 = and i1 %rok1354, %mok1354
  call void @check(i1 %ok1354, ptr @sub_old_sle_i32_name)
  store i32 0, ptr @cell_i32
  %r1355 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 252645135)
  %m1355 = load i32, ptr @cell_i32
  %rok1355 = icmp eq i1 %r1355, true
  %mok1355 = icmp eq i32 %m1355, -252645135
  %ok1355 = and i1 %rok1355, %mok1355
  call void @check(i1 %ok1355, ptr @sub_old_sle_i32_name)
  store i32 1, ptr @cell_i32
  %r1356 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 0)
  %m1356 = load i32, ptr @cell_i32
  %rok1356 = icmp eq i1 %r1356, false
  %mok1356 = icmp eq i32 %m1356, 1
  %ok1356 = and i1 %rok1356, %mok1356
  call void @check(i1 %ok1356, ptr @sub_old_sle_i32_name)
  store i32 1, ptr @cell_i32
  %r1357 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 1)
  %m1357 = load i32, ptr @cell_i32
  %rok1357 = icmp eq i1 %r1357, true
  %mok1357 = icmp eq i32 %m1357, 0
  %ok1357 = and i1 %rok1357, %mok1357
  call void @check(i1 %ok1357, ptr @sub_old_sle_i32_name)
  store i32 1, ptr @cell_i32
  %r1358 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -1)
  %m1358 = load i32, ptr @cell_i32
  %rok1358 = icmp eq i1 %r1358, false
  %mok1358 = icmp eq i32 %m1358, 2
  %ok1358 = and i1 %rok1358, %mok1358
  call void @check(i1 %ok1358, ptr @sub_old_sle_i32_name)
  store i32 1, ptr @cell_i32
  %r1359 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m1359 = load i32, ptr @cell_i32
  %rok1359 = icmp eq i1 %r1359, false
  %mok1359 = icmp eq i32 %m1359, -2147483647
  %ok1359 = and i1 %rok1359, %mok1359
  call void @check(i1 %ok1359, ptr @sub_old_sle_i32_name)
  store i32 1, ptr @cell_i32
  %r1360 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 252645135)
  %m1360 = load i32, ptr @cell_i32
  %rok1360 = icmp eq i1 %r1360, true
  %mok1360 = icmp eq i32 %m1360, -252645134
  %ok1360 = and i1 %rok1360, %mok1360
  call void @check(i1 %ok1360, ptr @sub_old_sle_i32_name)
  store i32 -1, ptr @cell_i32
  %r1361 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 0)
  %m1361 = load i32, ptr @cell_i32
  %rok1361 = icmp eq i1 %r1361, true
  %mok1361 = icmp eq i32 %m1361, -1
  %ok1361 = and i1 %rok1361, %mok1361
  call void @check(i1 %ok1361, ptr @sub_old_sle_i32_name)
  store i32 -1, ptr @cell_i32
  %r1362 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 1)
  %m1362 = load i32, ptr @cell_i32
  %rok1362 = icmp eq i1 %r1362, true
  %mok1362 = icmp eq i32 %m1362, -2
  %ok1362 = and i1 %rok1362, %mok1362
  call void @check(i1 %ok1362, ptr @sub_old_sle_i32_name)
  store i32 -1, ptr @cell_i32
  %r1363 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -1)
  %m1363 = load i32, ptr @cell_i32
  %rok1363 = icmp eq i1 %r1363, true
  %mok1363 = icmp eq i32 %m1363, 0
  %ok1363 = and i1 %rok1363, %mok1363
  call void @check(i1 %ok1363, ptr @sub_old_sle_i32_name)
  store i32 -1, ptr @cell_i32
  %r1364 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m1364 = load i32, ptr @cell_i32
  %rok1364 = icmp eq i1 %r1364, false
  %mok1364 = icmp eq i32 %m1364, 2147483647
  %ok1364 = and i1 %rok1364, %mok1364
  call void @check(i1 %ok1364, ptr @sub_old_sle_i32_name)
  store i32 -1, ptr @cell_i32
  %r1365 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 252645135)
  %m1365 = load i32, ptr @cell_i32
  %rok1365 = icmp eq i1 %r1365, true
  %mok1365 = icmp eq i32 %m1365, -252645136
  %ok1365 = and i1 %rok1365, %mok1365
  call void @check(i1 %ok1365, ptr @sub_old_sle_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1366 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 0)
  %m1366 = load i32, ptr @cell_i32
  %rok1366 = icmp eq i1 %r1366, true
  %mok1366 = icmp eq i32 %m1366, -2147483648
  %ok1366 = and i1 %rok1366, %mok1366
  call void @check(i1 %ok1366, ptr @sub_old_sle_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1367 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 1)
  %m1367 = load i32, ptr @cell_i32
  %rok1367 = icmp eq i1 %r1367, true
  %mok1367 = icmp eq i32 %m1367, 2147483647
  %ok1367 = and i1 %rok1367, %mok1367
  call void @check(i1 %ok1367, ptr @sub_old_sle_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1368 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -1)
  %m1368 = load i32, ptr @cell_i32
  %rok1368 = icmp eq i1 %r1368, true
  %mok1368 = icmp eq i32 %m1368, -2147483647
  %ok1368 = and i1 %rok1368, %mok1368
  call void @check(i1 %ok1368, ptr @sub_old_sle_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1369 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m1369 = load i32, ptr @cell_i32
  %rok1369 = icmp eq i1 %r1369, true
  %mok1369 = icmp eq i32 %m1369, 0
  %ok1369 = and i1 %rok1369, %mok1369
  call void @check(i1 %ok1369, ptr @sub_old_sle_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1370 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 252645135)
  %m1370 = load i32, ptr @cell_i32
  %rok1370 = icmp eq i1 %r1370, true
  %mok1370 = icmp eq i32 %m1370, 1894838513
  %ok1370 = and i1 %rok1370, %mok1370
  call void @check(i1 %ok1370, ptr @sub_old_sle_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1371 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 0)
  %m1371 = load i32, ptr @cell_i32
  %rok1371 = icmp eq i1 %r1371, false
  %mok1371 = icmp eq i32 %m1371, 2147483647
  %ok1371 = and i1 %rok1371, %mok1371
  call void @check(i1 %ok1371, ptr @sub_old_sle_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1372 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 1)
  %m1372 = load i32, ptr @cell_i32
  %rok1372 = icmp eq i1 %r1372, false
  %mok1372 = icmp eq i32 %m1372, 2147483646
  %ok1372 = and i1 %rok1372, %mok1372
  call void @check(i1 %ok1372, ptr @sub_old_sle_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1373 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -1)
  %m1373 = load i32, ptr @cell_i32
  %rok1373 = icmp eq i1 %r1373, false
  %mok1373 = icmp eq i32 %m1373, -2147483648
  %ok1373 = and i1 %rok1373, %mok1373
  call void @check(i1 %ok1373, ptr @sub_old_sle_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1374 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m1374 = load i32, ptr @cell_i32
  %rok1374 = icmp eq i1 %r1374, false
  %mok1374 = icmp eq i32 %m1374, -1
  %ok1374 = and i1 %rok1374, %mok1374
  call void @check(i1 %ok1374, ptr @sub_old_sle_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1375 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 252645135)
  %m1375 = load i32, ptr @cell_i32
  %rok1375 = icmp eq i1 %r1375, false
  %mok1375 = icmp eq i32 %m1375, 1894838512
  %ok1375 = and i1 %rok1375, %mok1375
  call void @check(i1 %ok1375, ptr @sub_old_sle_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1376 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 0)
  %m1376 = load i32, ptr @cell_i32
  %rok1376 = icmp eq i1 %r1376, false
  %mok1376 = icmp eq i32 %m1376, 1515870810
  %ok1376 = and i1 %rok1376, %mok1376
  call void @check(i1 %ok1376, ptr @sub_old_sle_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1377 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 1)
  %m1377 = load i32, ptr @cell_i32
  %rok1377 = icmp eq i1 %r1377, false
  %mok1377 = icmp eq i32 %m1377, 1515870809
  %ok1377 = and i1 %rok1377, %mok1377
  call void @check(i1 %ok1377, ptr @sub_old_sle_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1378 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -1)
  %m1378 = load i32, ptr @cell_i32
  %rok1378 = icmp eq i1 %r1378, false
  %mok1378 = icmp eq i32 %m1378, 1515870811
  %ok1378 = and i1 %rok1378, %mok1378
  call void @check(i1 %ok1378, ptr @sub_old_sle_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1379 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 -2147483648)
  %m1379 = load i32, ptr @cell_i32
  %rok1379 = icmp eq i1 %r1379, false
  %mok1379 = icmp eq i32 %m1379, -631612838
  %ok1379 = and i1 %rok1379, %mok1379
  call void @check(i1 %ok1379, ptr @sub_old_sle_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1380 = call i1 @sub_old_sle_i32(ptr @cell_i32, i32 252645135)
  %m1380 = load i32, ptr @cell_i32
  %rok1380 = icmp eq i1 %r1380, false
  %mok1380 = icmp eq i32 %m1380, 1263225675
  %ok1380 = and i1 %rok1380, %mok1380
  call void @check(i1 %ok1380, ptr @sub_old_sle_i32_name)
  store i32 0, ptr @cell_i32
  %r1381 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 0)
  %m1381 = load i32, ptr @cell_i32
  %rok1381 = icmp eq i1 %r1381, true
  %mok1381 = icmp eq i32 %m1381, 0
  %ok1381 = and i1 %rok1381, %mok1381
  call void @check(i1 %ok1381, ptr @sub_old_sge_i32_name)
  store i32 0, ptr @cell_i32
  %r1382 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 1)
  %m1382 = load i32, ptr @cell_i32
  %rok1382 = icmp eq i1 %r1382, false
  %mok1382 = icmp eq i32 %m1382, -1
  %ok1382 = and i1 %rok1382, %mok1382
  call void @check(i1 %ok1382, ptr @sub_old_sge_i32_name)
  store i32 0, ptr @cell_i32
  %r1383 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -1)
  %m1383 = load i32, ptr @cell_i32
  %rok1383 = icmp eq i1 %r1383, true
  %mok1383 = icmp eq i32 %m1383, 1
  %ok1383 = and i1 %rok1383, %mok1383
  call void @check(i1 %ok1383, ptr @sub_old_sge_i32_name)
  store i32 0, ptr @cell_i32
  %r1384 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m1384 = load i32, ptr @cell_i32
  %rok1384 = icmp eq i1 %r1384, true
  %mok1384 = icmp eq i32 %m1384, -2147483648
  %ok1384 = and i1 %rok1384, %mok1384
  call void @check(i1 %ok1384, ptr @sub_old_sge_i32_name)
  store i32 0, ptr @cell_i32
  %r1385 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 252645135)
  %m1385 = load i32, ptr @cell_i32
  %rok1385 = icmp eq i1 %r1385, false
  %mok1385 = icmp eq i32 %m1385, -252645135
  %ok1385 = and i1 %rok1385, %mok1385
  call void @check(i1 %ok1385, ptr @sub_old_sge_i32_name)
  store i32 1, ptr @cell_i32
  %r1386 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 0)
  %m1386 = load i32, ptr @cell_i32
  %rok1386 = icmp eq i1 %r1386, true
  %mok1386 = icmp eq i32 %m1386, 1
  %ok1386 = and i1 %rok1386, %mok1386
  call void @check(i1 %ok1386, ptr @sub_old_sge_i32_name)
  store i32 1, ptr @cell_i32
  %r1387 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 1)
  %m1387 = load i32, ptr @cell_i32
  %rok1387 = icmp eq i1 %r1387, true
  %mok1387 = icmp eq i32 %m1387, 0
  %ok1387 = and i1 %rok1387, %mok1387
  call void @check(i1 %ok1387, ptr @sub_old_sge_i32_name)
  store i32 1, ptr @cell_i32
  %r1388 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -1)
  %m1388 = load i32, ptr @cell_i32
  %rok1388 = icmp eq i1 %r1388, true
  %mok1388 = icmp eq i32 %m1388, 2
  %ok1388 = and i1 %rok1388, %mok1388
  call void @check(i1 %ok1388, ptr @sub_old_sge_i32_name)
  store i32 1, ptr @cell_i32
  %r1389 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m1389 = load i32, ptr @cell_i32
  %rok1389 = icmp eq i1 %r1389, true
  %mok1389 = icmp eq i32 %m1389, -2147483647
  %ok1389 = and i1 %rok1389, %mok1389
  call void @check(i1 %ok1389, ptr @sub_old_sge_i32_name)
  store i32 1, ptr @cell_i32
  %r1390 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 252645135)
  %m1390 = load i32, ptr @cell_i32
  %rok1390 = icmp eq i1 %r1390, false
  %mok1390 = icmp eq i32 %m1390, -252645134
  %ok1390 = and i1 %rok1390, %mok1390
  call void @check(i1 %ok1390, ptr @sub_old_sge_i32_name)
  store i32 -1, ptr @cell_i32
  %r1391 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 0)
  %m1391 = load i32, ptr @cell_i32
  %rok1391 = icmp eq i1 %r1391, false
  %mok1391 = icmp eq i32 %m1391, -1
  %ok1391 = and i1 %rok1391, %mok1391
  call void @check(i1 %ok1391, ptr @sub_old_sge_i32_name)
  store i32 -1, ptr @cell_i32
  %r1392 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 1)
  %m1392 = load i32, ptr @cell_i32
  %rok1392 = icmp eq i1 %r1392, false
  %mok1392 = icmp eq i32 %m1392, -2
  %ok1392 = and i1 %rok1392, %mok1392
  call void @check(i1 %ok1392, ptr @sub_old_sge_i32_name)
  store i32 -1, ptr @cell_i32
  %r1393 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -1)
  %m1393 = load i32, ptr @cell_i32
  %rok1393 = icmp eq i1 %r1393, true
  %mok1393 = icmp eq i32 %m1393, 0
  %ok1393 = and i1 %rok1393, %mok1393
  call void @check(i1 %ok1393, ptr @sub_old_sge_i32_name)
  store i32 -1, ptr @cell_i32
  %r1394 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m1394 = load i32, ptr @cell_i32
  %rok1394 = icmp eq i1 %r1394, true
  %mok1394 = icmp eq i32 %m1394, 2147483647
  %ok1394 = and i1 %rok1394, %mok1394
  call void @check(i1 %ok1394, ptr @sub_old_sge_i32_name)
  store i32 -1, ptr @cell_i32
  %r1395 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 252645135)
  %m1395 = load i32, ptr @cell_i32
  %rok1395 = icmp eq i1 %r1395, false
  %mok1395 = icmp eq i32 %m1395, -252645136
  %ok1395 = and i1 %rok1395, %mok1395
  call void @check(i1 %ok1395, ptr @sub_old_sge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1396 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 0)
  %m1396 = load i32, ptr @cell_i32
  %rok1396 = icmp eq i1 %r1396, false
  %mok1396 = icmp eq i32 %m1396, -2147483648
  %ok1396 = and i1 %rok1396, %mok1396
  call void @check(i1 %ok1396, ptr @sub_old_sge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1397 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 1)
  %m1397 = load i32, ptr @cell_i32
  %rok1397 = icmp eq i1 %r1397, false
  %mok1397 = icmp eq i32 %m1397, 2147483647
  %ok1397 = and i1 %rok1397, %mok1397
  call void @check(i1 %ok1397, ptr @sub_old_sge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1398 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -1)
  %m1398 = load i32, ptr @cell_i32
  %rok1398 = icmp eq i1 %r1398, false
  %mok1398 = icmp eq i32 %m1398, -2147483647
  %ok1398 = and i1 %rok1398, %mok1398
  call void @check(i1 %ok1398, ptr @sub_old_sge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1399 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m1399 = load i32, ptr @cell_i32
  %rok1399 = icmp eq i1 %r1399, true
  %mok1399 = icmp eq i32 %m1399, 0
  %ok1399 = and i1 %rok1399, %mok1399
  call void @check(i1 %ok1399, ptr @sub_old_sge_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1400 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 252645135)
  %m1400 = load i32, ptr @cell_i32
  %rok1400 = icmp eq i1 %r1400, false
  %mok1400 = icmp eq i32 %m1400, 1894838513
  %ok1400 = and i1 %rok1400, %mok1400
  call void @check(i1 %ok1400, ptr @sub_old_sge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1401 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 0)
  %m1401 = load i32, ptr @cell_i32
  %rok1401 = icmp eq i1 %r1401, true
  %mok1401 = icmp eq i32 %m1401, 2147483647
  %ok1401 = and i1 %rok1401, %mok1401
  call void @check(i1 %ok1401, ptr @sub_old_sge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1402 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 1)
  %m1402 = load i32, ptr @cell_i32
  %rok1402 = icmp eq i1 %r1402, true
  %mok1402 = icmp eq i32 %m1402, 2147483646
  %ok1402 = and i1 %rok1402, %mok1402
  call void @check(i1 %ok1402, ptr @sub_old_sge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1403 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -1)
  %m1403 = load i32, ptr @cell_i32
  %rok1403 = icmp eq i1 %r1403, true
  %mok1403 = icmp eq i32 %m1403, -2147483648
  %ok1403 = and i1 %rok1403, %mok1403
  call void @check(i1 %ok1403, ptr @sub_old_sge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1404 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m1404 = load i32, ptr @cell_i32
  %rok1404 = icmp eq i1 %r1404, true
  %mok1404 = icmp eq i32 %m1404, -1
  %ok1404 = and i1 %rok1404, %mok1404
  call void @check(i1 %ok1404, ptr @sub_old_sge_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1405 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 252645135)
  %m1405 = load i32, ptr @cell_i32
  %rok1405 = icmp eq i1 %r1405, true
  %mok1405 = icmp eq i32 %m1405, 1894838512
  %ok1405 = and i1 %rok1405, %mok1405
  call void @check(i1 %ok1405, ptr @sub_old_sge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1406 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 0)
  %m1406 = load i32, ptr @cell_i32
  %rok1406 = icmp eq i1 %r1406, true
  %mok1406 = icmp eq i32 %m1406, 1515870810
  %ok1406 = and i1 %rok1406, %mok1406
  call void @check(i1 %ok1406, ptr @sub_old_sge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1407 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 1)
  %m1407 = load i32, ptr @cell_i32
  %rok1407 = icmp eq i1 %r1407, true
  %mok1407 = icmp eq i32 %m1407, 1515870809
  %ok1407 = and i1 %rok1407, %mok1407
  call void @check(i1 %ok1407, ptr @sub_old_sge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1408 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -1)
  %m1408 = load i32, ptr @cell_i32
  %rok1408 = icmp eq i1 %r1408, true
  %mok1408 = icmp eq i32 %m1408, 1515870811
  %ok1408 = and i1 %rok1408, %mok1408
  call void @check(i1 %ok1408, ptr @sub_old_sge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1409 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 -2147483648)
  %m1409 = load i32, ptr @cell_i32
  %rok1409 = icmp eq i1 %r1409, true
  %mok1409 = icmp eq i32 %m1409, -631612838
  %ok1409 = and i1 %rok1409, %mok1409
  call void @check(i1 %ok1409, ptr @sub_old_sge_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1410 = call i1 @sub_old_sge_i32(ptr @cell_i32, i32 252645135)
  %m1410 = load i32, ptr @cell_i32
  %rok1410 = icmp eq i1 %r1410, true
  %mok1410 = icmp eq i32 %m1410, 1263225675
  %ok1410 = and i1 %rok1410, %mok1410
  call void @check(i1 %ok1410, ptr @sub_old_sge_i32_name)
  store i64 0, ptr @cell_i64
  %r1411 = call i1 @sub_one_last_i64(ptr @cell_i64)
  %m1411 = load i64, ptr @cell_i64
  %rok1411 = icmp eq i1 %r1411, false
  %mok1411 = icmp eq i64 %m1411, -1
  %ok1411 = and i1 %rok1411, %mok1411
  call void @check(i1 %ok1411, ptr @sub_one_last_i64_name)
  store i64 1, ptr @cell_i64
  %r1412 = call i1 @sub_one_last_i64(ptr @cell_i64)
  %m1412 = load i64, ptr @cell_i64
  %rok1412 = icmp eq i1 %r1412, true
  %mok1412 = icmp eq i64 %m1412, 0
  %ok1412 = and i1 %rok1412, %mok1412
  call void @check(i1 %ok1412, ptr @sub_one_last_i64_name)
  store i64 -1, ptr @cell_i64
  %r1413 = call i1 @sub_one_last_i64(ptr @cell_i64)
  %m1413 = load i64, ptr @cell_i64
  %rok1413 = icmp eq i1 %r1413, false
  %mok1413 = icmp eq i64 %m1413, -2
  %ok1413 = and i1 %rok1413, %mok1413
  call void @check(i1 %ok1413, ptr @sub_one_last_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1414 = call i1 @sub_one_last_i64(ptr @cell_i64)
  %m1414 = load i64, ptr @cell_i64
  %rok1414 = icmp eq i1 %r1414, false
  %mok1414 = icmp eq i64 %m1414, 9223372036854775807
  %ok1414 = and i1 %rok1414, %mok1414
  call void @check(i1 %ok1414, ptr @sub_one_last_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1415 = call i1 @sub_one_last_i64(ptr @cell_i64)
  %m1415 = load i64, ptr @cell_i64
  %rok1415 = icmp eq i1 %r1415, false
  %mok1415 = icmp eq i64 %m1415, 9223372036854775806
  %ok1415 = and i1 %rok1415, %mok1415
  call void @check(i1 %ok1415, ptr @sub_one_last_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1416 = call i1 @sub_one_last_i64(ptr @cell_i64)
  %m1416 = load i64, ptr @cell_i64
  %rok1416 = icmp eq i1 %r1416, false
  %mok1416 = icmp eq i64 %m1416, 6510615555426900569
  %ok1416 = and i1 %rok1416, %mok1416
  call void @check(i1 %ok1416, ptr @sub_one_last_i64_name)
  store i16 0, ptr @cell_i16
  %r1417 = call i1 @add_minus_one_i16(ptr @cell_i16)
  %m1417 = load i16, ptr @cell_i16
  %rok1417 = icmp eq i1 %r1417, false
  %mok1417 = icmp eq i16 %m1417, -1
  %ok1417 = and i1 %rok1417, %mok1417
  call void @check(i1 %ok1417, ptr @add_minus_one_i16_name)
  store i16 1, ptr @cell_i16
  %r1418 = call i1 @add_minus_one_i16(ptr @cell_i16)
  %m1418 = load i16, ptr @cell_i16
  %rok1418 = icmp eq i1 %r1418, true
  %mok1418 = icmp eq i16 %m1418, 0
  %ok1418 = and i1 %rok1418, %mok1418
  call void @check(i1 %ok1418, ptr @add_minus_one_i16_name)
  store i16 -1, ptr @cell_i16
  %r1419 = call i1 @add_minus_one_i16(ptr @cell_i16)
  %m1419 = load i16, ptr @cell_i16
  %rok1419 = icmp eq i1 %r1419, false
  %mok1419 = icmp eq i16 %m1419, -2
  %ok1419 = and i1 %rok1419, %mok1419
  call void @check(i1 %ok1419, ptr @add_minus_one_i16_name)
  store i16 -32768, ptr @cell_i16
  %r1420 = call i1 @add_minus_one_i16(ptr @cell_i16)
  %m1420 = load i16, ptr @cell_i16
  %rok1420 = icmp eq i1 %r1420, false
  %mok1420 = icmp eq i16 %m1420, 32767
  %ok1420 = and i1 %rok1420, %mok1420
  call void @check(i1 %ok1420, ptr @add_minus_one_i16_name)
  store i16 32767, ptr @cell_i16
  %r1421 = call i1 @add_minus_one_i16(ptr @cell_i16)
  %m1421 = load i16, ptr @cell_i16
  %rok1421 = icmp eq i1 %r1421, false
  %mok1421 = icmp eq i16 %m1421, 32766
  %ok1421 = and i1 %rok1421, %mok1421
  call void @check(i1 %ok1421, ptr @add_minus_one_i16_name)
  store i16 23130, ptr @cell_i16
  %r1422 = call i1 @add_minus_one_i16(ptr @cell_i16)
  %m1422 = load i16, ptr @cell_i16
  %rok1422 = icmp eq i1 %r1422, false
  %mok1422 = icmp eq i16 %m1422, 23129
  %ok1422 = and i1 %rok1422, %mok1422
  call void @check(i1 %ok1422, ptr @add_minus_one_i16_name)
  store i8 0, ptr @cell_i8
  %r1423 = call i1 @add_one_sign_i8(ptr @cell_i8)
  %m1423 = load i8, ptr @cell_i8
  %rok1423 = icmp eq i1 %r1423, false
  %mok1423 = icmp eq i8 %m1423, 1
  %ok1423 = and i1 %rok1423, %mok1423
  call void @check(i1 %ok1423, ptr @add_one_sign_i8_name)
  store i8 1, ptr @cell_i8
  %r1424 = call i1 @add_one_sign_i8(ptr @cell_i8)
  %m1424 = load i8, ptr @cell_i8
  %rok1424 = icmp eq i1 %r1424, false
  %mok1424 = icmp eq i8 %m1424, 2
  %ok1424 = and i1 %rok1424, %mok1424
  call void @check(i1 %ok1424, ptr @add_one_sign_i8_name)
  store i8 -1, ptr @cell_i8
  %r1425 = call i1 @add_one_sign_i8(ptr @cell_i8)
  %m1425 = load i8, ptr @cell_i8
  %rok1425 = icmp eq i1 %r1425, false
  %mok1425 = icmp eq i8 %m1425, 0
  %ok1425 = and i1 %rok1425, %mok1425
  call void @check(i1 %ok1425, ptr @add_one_sign_i8_name)
  store i8 -128, ptr @cell_i8
  %r1426 = call i1 @add_one_sign_i8(ptr @cell_i8)
  %m1426 = load i8, ptr @cell_i8
  %rok1426 = icmp eq i1 %r1426, true
  %mok1426 = icmp eq i8 %m1426, -127
  %ok1426 = and i1 %rok1426, %mok1426
  call void @check(i1 %ok1426, ptr @add_one_sign_i8_name)
  store i8 127, ptr @cell_i8
  %r1427 = call i1 @add_one_sign_i8(ptr @cell_i8)
  %m1427 = load i8, ptr @cell_i8
  %rok1427 = icmp eq i1 %r1427, true
  %mok1427 = icmp eq i8 %m1427, -128
  %ok1427 = and i1 %rok1427, %mok1427
  call void @check(i1 %ok1427, ptr @add_one_sign_i8_name)
  store i8 90, ptr @cell_i8
  %r1428 = call i1 @add_one_sign_i8(ptr @cell_i8)
  %m1428 = load i8, ptr @cell_i8
  %rok1428 = icmp eq i1 %r1428, false
  %mok1428 = icmp eq i8 %m1428, 91
  %ok1428 = and i1 %rok1428, %mok1428
  call void @check(i1 %ok1428, ptr @add_one_sign_i8_name)
  store i32 0, ptr @cell_i32
  %r1429 = call i1 @sub_one_below_i32(ptr @cell_i32)
  %m1429 = load i32, ptr @cell_i32
  %rok1429 = icmp eq i1 %r1429, true
  %mok1429 = icmp eq i32 %m1429, -1
  %ok1429 = and i1 %rok1429, %mok1429
  call void @check(i1 %ok1429, ptr @sub_one_below_i32_name)
  store i32 1, ptr @cell_i32
  %r1430 = call i1 @sub_one_below_i32(ptr @cell_i32)
  %m1430 = load i32, ptr @cell_i32
  %rok1430 = icmp eq i1 %r1430, false
  %mok1430 = icmp eq i32 %m1430, 0
  %ok1430 = and i1 %rok1430, %mok1430
  call void @check(i1 %ok1430, ptr @sub_one_below_i32_name)
  store i32 -1, ptr @cell_i32
  %r1431 = call i1 @sub_one_below_i32(ptr @cell_i32)
  %m1431 = load i32, ptr @cell_i32
  %rok1431 = icmp eq i1 %r1431, false
  %mok1431 = icmp eq i32 %m1431, -2
  %ok1431 = and i1 %rok1431, %mok1431
  call void @check(i1 %ok1431, ptr @sub_one_below_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1432 = call i1 @sub_one_below_i32(ptr @cell_i32)
  %m1432 = load i32, ptr @cell_i32
  %rok1432 = icmp eq i1 %r1432, false
  %mok1432 = icmp eq i32 %m1432, 2147483647
  %ok1432 = and i1 %rok1432, %mok1432
  call void @check(i1 %ok1432, ptr @sub_one_below_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1433 = call i1 @sub_one_below_i32(ptr @cell_i32)
  %m1433 = load i32, ptr @cell_i32
  %rok1433 = icmp eq i1 %r1433, false
  %mok1433 = icmp eq i32 %m1433, 2147483646
  %ok1433 = and i1 %rok1433, %mok1433
  call void @check(i1 %ok1433, ptr @sub_one_below_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1434 = call i1 @sub_one_below_i32(ptr @cell_i32)
  %m1434 = load i32, ptr @cell_i32
  %rok1434 = icmp eq i1 %r1434, false
  %mok1434 = icmp eq i32 %m1434, 1515870809
  %ok1434 = and i1 %rok1434, %mok1434
  call void @check(i1 %ok1434, ptr @sub_one_below_i32_name)
  store i32 0, ptr @cell_i32
  %r1435 = call i1 @and_constant_i32(ptr @cell_i32)
  %m1435 = load i32, ptr @cell_i32
  %rok1435 = icmp eq i1 %r1435, false
  %mok1435 = icmp eq i32 %m1435, 0
  %ok1435 = and i1 %rok1435, %mok1435
  call void @check(i1 %ok1435, ptr @and_constant_i32_name)
  store i32 1, ptr @cell_i32
  %r1436 = call i1 @and_constant_i32(ptr @cell_i32)
  %m1436 = load i32, ptr @cell_i32
  %rok1436 = icmp eq i1 %r1436, true
  %mok1436 = icmp eq i32 %m1436, 1
  %ok1436 = and i1 %rok1436, %mok1436
  call void @check(i1 %ok1436, ptr @and_constant_i32_name)
  store i32 -1, ptr @cell_i32
  %r1437 = call i1 @and_constant_i32(ptr @cell_i32)
  %m1437 = load i32, ptr @cell_i32
  %rok1437 = icmp eq i1 %r1437, true
  %mok1437 = icmp eq i32 %m1437, 255
  %ok1437 = and i1 %rok1437, %mok1437
  call void @check(i1 %ok1437, ptr @and_constant_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1438 = call i1 @and_constant_i32(ptr @cell_i32)
  %m1438 = load i32, ptr @cell_i32
  %rok1438 = icmp eq i1 %r1438, false
  %mok1438 = icmp eq i32 %m1438, 0
  %ok1438 = and i1 %rok1438, %mok1438
  call void @check(i1 %ok1438, ptr @and_constant_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1439 = call i1 @and_constant_i32(ptr @cell_i32)
  %m1439 = load i32, ptr @cell_i32
  %rok1439 = icmp eq i1 %r1439, true
  %mok1439 = icmp eq i32 %m1439, 255
  %ok1439 = and i1 %rok1439, %mok1439
  call void @check(i1 %ok1439, ptr @and_constant_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1440 = call i1 @and_constant_i32(ptr @cell_i32)
  %m1440 = load i32, ptr @cell_i32
  %rok1440 = icmp eq i1 %r1440, true
  %mok1440 = icmp eq i32 %m1440, 90
  %ok1440 = and i1 %rok1440, %mok1440
  call void @check(i1 %ok1440, ptr @and_constant_i32_name)
  store i32 0, ptr @cell_i32
  %r1441 = call i32 @or_both_i32(ptr @cell_i32, i32 0)
  %m1441 = load i32, ptr @cell_i32
  %rok1441 = icmp eq i32 %r1441, 1
  %mok1441 = icmp eq i32 %m1441, 0
  %ok1441 = and i1 %rok1441, %mok1441
  call void @check(i1 %ok1441, ptr @or_both_i32_name)
  store i32 0, ptr @cell_i32
  %r1442 = call i32 @or_both_i32(ptr @cell_i32, i32 1)
  %m1442 = load i32, ptr @cell_i32
  %rok1442 = icmp eq i32 %r1442, 2
  %mok1442 = icmp eq i32 %m1442, 1
  %ok1442 = and i1 %rok1442, %mok1442
  call void @check(i1 %ok1442, ptr @or_both_i32_name)
  store i32 0, ptr @cell_i32
  %r1443 = call i32 @or_both_i32(ptr @cell_i32, i32 -1)
  %m1443 = load i32, ptr @cell_i32
  %rok1443 = icmp eq i32 %r1443, 2
  %mok1443 = icmp eq i32 %m1443, -1
  %ok1443 = and i1 %rok1443, %mok1443
  call void @check(i1 %ok1443, ptr @or_both_i32_name)
  store i32 0, ptr @cell_i32
  %r1444 = call i32 @or_both_i32(ptr @cell_i32, i32 -2147483648)
  %m1444 = load i32, ptr @cell_i32
  %rok1444 = icmp eq i32 %r1444, 2
  %mok1444 = icmp eq i32 %m1444, -2147483648
  %ok1444 = and i1 %rok1444, %mok1444
  call void @check(i1 %ok1444, ptr @or_both_i32_name)
  store i32 0, ptr @cell_i32
  %r1445 = call i32 @or_both_i32(ptr @cell_i32, i32 252645135)
  %m1445 = load i32, ptr @cell_i32
  %rok1445 = icmp eq i32 %r1445, 2
  %mok1445 = icmp eq i32 %m1445, 252645135
  %ok1445 = and i1 %rok1445, %mok1445
  call void @check(i1 %ok1445, ptr @or_both_i32_name)
  store i32 1, ptr @cell_i32
  %r1446 = call i32 @or_both_i32(ptr @cell_i32, i32 0)
  %m1446 = load i32, ptr @cell_i32
  %rok1446 = icmp eq i32 %r1446, 2
  %mok1446 = icmp eq i32 %m1446, 1
  %ok1446 = and i1 %rok1446, %mok1446
  call void @check(i1 %ok1446, ptr @or_both_i32_name)
  store i32 1, ptr @cell_i32
  %r1447 = call i32 @or_both_i32(ptr @cell_i32, i32 1)
  %m1447 = load i32, ptr @cell_i32
  %rok1447 = icmp eq i32 %r1447, 2
  %mok1447 = icmp eq i32 %m1447, 1
  %ok1447 = and i1 %rok1447, %mok1447
  call void @check(i1 %ok1447, ptr @or_both_i32_name)
  store i32 1, ptr @cell_i32
  %r1448 = call i32 @or_both_i32(ptr @cell_i32, i32 -1)
  %m1448 = load i32, ptr @cell_i32
  %rok1448 = icmp eq i32 %r1448, 2
  %mok1448 = icmp eq i32 %m1448, -1
  %ok1448 = and i1 %rok1448, %mok1448
  call void @check(i1 %ok1448, ptr @or_both_i32_name)
  store i32 1, ptr @cell_i32
  %r1449 = call i32 @or_both_i32(ptr @cell_i32, i32 -2147483648)
  %m1449 = load i32, ptr @cell_i32
  %rok1449 = icmp eq i32 %r1449, 2
  %mok1449 = icmp eq i32 %m1449, -2147483647
  %ok1449 = and i1 %rok1449, %mok1449
  call void @check(i1 %ok1449, ptr @or_both_i32_name)
  store i32 1, ptr @cell_i32
  %r1450 = call i32 @or_both_i32(ptr @cell_i32, i32 252645135)
  %m1450 = load i32, ptr @cell_i32
  %rok1450 = icmp eq i32 %r1450, 2
  %mok1450 = icmp eq i32 %m1450, 252645135
  %ok1450 = and i1 %rok1450, %mok1450
  call void @check(i1 %ok1450, ptr @or_both_i32_name)
  store i32 -1, ptr @cell_i32
  %r1451 = call i32 @or_both_i32(ptr @cell_i32, i32 0)
  %m1451 = load i32, ptr @cell_i32
  %rok1451 = icmp eq i32 %r1451, 2
  %mok1451 = icmp eq i32 %m1451, -1
  %ok1451 = and i1 %rok1451, %mok1451
  call void @check(i1 %ok1451, ptr @or_both_i32_name)
  store i32 -1, ptr @cell_i32
  %r1452 = call i32 @or_both_i32(ptr @cell_i32, i32 1)
  %m1452 = load i32, ptr @cell_i32
  %rok1452 = icmp eq i32 %r1452, 2
  %mok1452 = icmp eq i32 %m1452, -1
  %ok1452 = and i1 %rok1452, %mok1452
  call void @check(i1 %ok1452, ptr @or_both_i32_name)
  store i32 -1, ptr @cell_i32
  %r1453 = call i32 @or_both_i32(ptr @cell_i32, i32 -1)
  %m1453 = load i32, ptr @cell_i32
  %rok1453 = icmp eq i32 %r1453, 2
  %mok1453 = icmp eq i32 %m1453, -1
  %ok1453 = and i1 %rok1453, %mok1453
  call void @check(i1 %ok1453, ptr @or_both_i32_name)
  store i32 -1, ptr @cell_i32
  %r1454 = call i32 @or_both_i32(ptr @cell_i32, i32 -2147483648)
  %m1454 = load i32, ptr @cell_i32
  %rok1454 = icmp eq i32 %r1454, 2
  %mok1454 = icmp eq i32 %m1454, -1
  %ok1454 = and i1 %rok1454, %mok1454
  call void @check(i1 %ok1454, ptr @or_both_i32_name)
  store i32 -1, ptr @cell_i32
  %r1455 = call i32 @or_both_i32(ptr @cell_i32, i32 252645135)
  %m1455 = load i32, ptr @cell_i32
  %rok1455 = icmp eq i32 %r1455, 2
  %mok1455 = icmp eq i32 %m1455, -1
  %ok1455 = and i1 %rok1455, %mok1455
  call void @check(i1 %ok1455, ptr @or_both_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1456 = call i32 @or_both_i32(ptr @cell_i32, i32 0)
  %m1456 = load i32, ptr @cell_i32
  %rok1456 = icmp eq i32 %r1456, 2
  %mok1456 = icmp eq i32 %m1456, -2147483648
  %ok1456 = and i1 %rok1456, %mok1456
  call void @check(i1 %ok1456, ptr @or_both_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1457 = call i32 @or_both_i32(ptr @cell_i32, i32 1)
  %m1457 = load i32, ptr @cell_i32
  %rok1457 = icmp eq i32 %r1457, 2
  %mok1457 = icmp eq i32 %m1457, -2147483647
  %ok1457 = and i1 %rok1457, %mok1457
  call void @check(i1 %ok1457, ptr @or_both_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1458 = call i32 @or_both_i32(ptr @cell_i32, i32 -1)
  %m1458 = load i32, ptr @cell_i32
  %rok1458 = icmp eq i32 %r1458, 2
  %mok1458 = icmp eq i32 %m1458, -1
  %ok1458 = and i1 %rok1458, %mok1458
  call void @check(i1 %ok1458, ptr @or_both_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1459 = call i32 @or_both_i32(ptr @cell_i32, i32 -2147483648)
  %m1459 = load i32, ptr @cell_i32
  %rok1459 = icmp eq i32 %r1459, 2
  %mok1459 = icmp eq i32 %m1459, -2147483648
  %ok1459 = and i1 %rok1459, %mok1459
  call void @check(i1 %ok1459, ptr @or_both_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1460 = call i32 @or_both_i32(ptr @cell_i32, i32 252645135)
  %m1460 = load i32, ptr @cell_i32
  %rok1460 = icmp eq i32 %r1460, 2
  %mok1460 = icmp eq i32 %m1460, -1894838513
  %ok1460 = and i1 %rok1460, %mok1460
  call void @check(i1 %ok1460, ptr @or_both_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1461 = call i32 @or_both_i32(ptr @cell_i32, i32 0)
  %m1461 = load i32, ptr @cell_i32
  %rok1461 = icmp eq i32 %r1461, 2
  %mok1461 = icmp eq i32 %m1461, 2147483647
  %ok1461 = and i1 %rok1461, %mok1461
  call void @check(i1 %ok1461, ptr @or_both_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1462 = call i32 @or_both_i32(ptr @cell_i32, i32 1)
  %m1462 = load i32, ptr @cell_i32
  %rok1462 = icmp eq i32 %r1462, 2
  %mok1462 = icmp eq i32 %m1462, 2147483647
  %ok1462 = and i1 %rok1462, %mok1462
  call void @check(i1 %ok1462, ptr @or_both_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1463 = call i32 @or_both_i32(ptr @cell_i32, i32 -1)
  %m1463 = load i32, ptr @cell_i32
  %rok1463 = icmp eq i32 %r1463, 2
  %mok1463 = icmp eq i32 %m1463, -1
  %ok1463 = and i1 %rok1463, %mok1463
  call void @check(i1 %ok1463, ptr @or_both_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1464 = call i32 @or_both_i32(ptr @cell_i32, i32 -2147483648)
  %m1464 = load i32, ptr @cell_i32
  %rok1464 = icmp eq i32 %r1464, 2
  %mok1464 = icmp eq i32 %m1464, -1
  %ok1464 = and i1 %rok1464, %mok1464
  call void @check(i1 %ok1464, ptr @or_both_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1465 = call i32 @or_both_i32(ptr @cell_i32, i32 252645135)
  %m1465 = load i32, ptr @cell_i32
  %rok1465 = icmp eq i32 %r1465, 2
  %mok1465 = icmp eq i32 %m1465, 2147483647
  %ok1465 = and i1 %rok1465, %mok1465
  call void @check(i1 %ok1465, ptr @or_both_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1466 = call i32 @or_both_i32(ptr @cell_i32, i32 0)
  %m1466 = load i32, ptr @cell_i32
  %rok1466 = icmp eq i32 %r1466, 2
  %mok1466 = icmp eq i32 %m1466, 1515870810
  %ok1466 = and i1 %rok1466, %mok1466
  call void @check(i1 %ok1466, ptr @or_both_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1467 = call i32 @or_both_i32(ptr @cell_i32, i32 1)
  %m1467 = load i32, ptr @cell_i32
  %rok1467 = icmp eq i32 %r1467, 2
  %mok1467 = icmp eq i32 %m1467, 1515870811
  %ok1467 = and i1 %rok1467, %mok1467
  call void @check(i1 %ok1467, ptr @or_both_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1468 = call i32 @or_both_i32(ptr @cell_i32, i32 -1)
  %m1468 = load i32, ptr @cell_i32
  %rok1468 = icmp eq i32 %r1468, 2
  %mok1468 = icmp eq i32 %m1468, -1
  %ok1468 = and i1 %rok1468, %mok1468
  call void @check(i1 %ok1468, ptr @or_both_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1469 = call i32 @or_both_i32(ptr @cell_i32, i32 -2147483648)
  %m1469 = load i32, ptr @cell_i32
  %rok1469 = icmp eq i32 %r1469, 2
  %mok1469 = icmp eq i32 %m1469, -631612838
  %ok1469 = and i1 %rok1469, %mok1469
  call void @check(i1 %ok1469, ptr @or_both_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1470 = call i32 @or_both_i32(ptr @cell_i32, i32 252645135)
  %m1470 = load i32, ptr @cell_i32
  %rok1470 = icmp eq i32 %r1470, 2
  %mok1470 = icmp eq i32 %m1470, 1600085855
  %ok1470 = and i1 %rok1470, %mok1470
  call void @check(i1 %ok1470, ptr @or_both_i32_name)
  store i64 0, ptr @cell_i64
  %r1471 = call i32 @add_branch_i64(ptr @cell_i64, i64 0)
  %m1471 = load i64, ptr @cell_i64
  %rok1471 = icmp eq i32 %r1471, 20
  %mok1471 = icmp eq i64 %m1471, 0
  %ok1471 = and i1 %rok1471, %mok1471
  call void @check(i1 %ok1471, ptr @add_branch_i64_name)
  store i64 0, ptr @cell_i64
  %r1472 = call i32 @add_branch_i64(ptr @cell_i64, i64 1)
  %m1472 = load i64, ptr @cell_i64
  %rok1472 = icmp eq i32 %r1472, 20
  %mok1472 = icmp eq i64 %m1472, 1
  %ok1472 = and i1 %rok1472, %mok1472
  call void @check(i1 %ok1472, ptr @add_branch_i64_name)
  store i64 0, ptr @cell_i64
  %r1473 = call i32 @add_branch_i64(ptr @cell_i64, i64 -1)
  %m1473 = load i64, ptr @cell_i64
  %rok1473 = icmp eq i32 %r1473, 10
  %mok1473 = icmp eq i64 %m1473, -1
  %ok1473 = and i1 %rok1473, %mok1473
  call void @check(i1 %ok1473, ptr @add_branch_i64_name)
  store i64 0, ptr @cell_i64
  %r1474 = call i32 @add_branch_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1474 = load i64, ptr @cell_i64
  %rok1474 = icmp eq i32 %r1474, 10
  %mok1474 = icmp eq i64 %m1474, -9223372036854775808
  %ok1474 = and i1 %rok1474, %mok1474
  call void @check(i1 %ok1474, ptr @add_branch_i64_name)
  store i64 0, ptr @cell_i64
  %r1475 = call i32 @add_branch_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1475 = load i64, ptr @cell_i64
  %rok1475 = icmp eq i32 %r1475, 20
  %mok1475 = icmp eq i64 %m1475, 1085102592571150095
  %ok1475 = and i1 %rok1475, %mok1475
  call void @check(i1 %ok1475, ptr @add_branch_i64_name)
  store i64 1, ptr @cell_i64
  %r1476 = call i32 @add_branch_i64(ptr @cell_i64, i64 0)
  %m1476 = load i64, ptr @cell_i64
  %rok1476 = icmp eq i32 %r1476, 20
  %mok1476 = icmp eq i64 %m1476, 1
  %ok1476 = and i1 %rok1476, %mok1476
  call void @check(i1 %ok1476, ptr @add_branch_i64_name)
  store i64 1, ptr @cell_i64
  %r1477 = call i32 @add_branch_i64(ptr @cell_i64, i64 1)
  %m1477 = load i64, ptr @cell_i64
  %rok1477 = icmp eq i32 %r1477, 20
  %mok1477 = icmp eq i64 %m1477, 2
  %ok1477 = and i1 %rok1477, %mok1477
  call void @check(i1 %ok1477, ptr @add_branch_i64_name)
  store i64 1, ptr @cell_i64
  %r1478 = call i32 @add_branch_i64(ptr @cell_i64, i64 -1)
  %m1478 = load i64, ptr @cell_i64
  %rok1478 = icmp eq i32 %r1478, 20
  %mok1478 = icmp eq i64 %m1478, 0
  %ok1478 = and i1 %rok1478, %mok1478
  call void @check(i1 %ok1478, ptr @add_branch_i64_name)
  store i64 1, ptr @cell_i64
  %r1479 = call i32 @add_branch_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1479 = load i64, ptr @cell_i64
  %rok1479 = icmp eq i32 %r1479, 10
  %mok1479 = icmp eq i64 %m1479, -9223372036854775807
  %ok1479 = and i1 %rok1479, %mok1479
  call void @check(i1 %ok1479, ptr @add_branch_i64_name)
  store i64 1, ptr @cell_i64
  %r1480 = call i32 @add_branch_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1480 = load i64, ptr @cell_i64
  %rok1480 = icmp eq i32 %r1480, 20
  %mok1480 = icmp eq i64 %m1480, 1085102592571150096
  %ok1480 = and i1 %rok1480, %mok1480
  call void @check(i1 %ok1480, ptr @add_branch_i64_name)
  store i64 -1, ptr @cell_i64
  %r1481 = call i32 @add_branch_i64(ptr @cell_i64, i64 0)
  %m1481 = load i64, ptr @cell_i64
  %rok1481 = icmp eq i32 %r1481, 10
  %mok1481 = icmp eq i64 %m1481, -1
  %ok1481 = and i1 %rok1481, %mok1481
  call void @check(i1 %ok1481, ptr @add_branch_i64_name)
  store i64 -1, ptr @cell_i64
  %r1482 = call i32 @add_branch_i64(ptr @cell_i64, i64 1)
  %m1482 = load i64, ptr @cell_i64
  %rok1482 = icmp eq i32 %r1482, 20
  %mok1482 = icmp eq i64 %m1482, 0
  %ok1482 = and i1 %rok1482, %mok1482
  call void @check(i1 %ok1482, ptr @add_branch_i64_name)
  store i64 -1, ptr @cell_i64
  %r1483 = call i32 @add_branch_i64(ptr @cell_i64, i64 -1)
  %m1483 = load i64, ptr @cell_i64
  %rok1483 = icmp eq i32 %r1483, 10
  %mok1483 = icmp eq i64 %m1483, -2
  %ok1483 = and i1 %rok1483, %mok1483
  call void @check(i1 %ok1483, ptr @add_branch_i64_name)
  store i64 -1, ptr @cell_i64
  %r1484 = call i32 @add_branch_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1484 = load i64, ptr @cell_i64
  %rok1484 = icmp eq i32 %r1484, 20
  %mok1484 = icmp eq i64 %m1484, 9223372036854775807
  %ok1484 = and i1 %rok1484, %mok1484
  call void @check(i1 %ok1484, ptr @add_branch_i64_name)
  store i64 -1, ptr @cell_i64
  %r1485 = call i32 @add_branch_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1485 = load i64, ptr @cell_i64
  %rok1485 = icmp eq i32 %r1485, 20
  %mok1485 = icmp eq i64 %m1485, 1085102592571150094
  %ok1485 = and i1 %rok1485, %mok1485
  call void @check(i1 %ok1485, ptr @add_branch_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1486 = call i32 @add_branch_i64(ptr @cell_i64, i64 0)
  %m1486 = load i64, ptr @cell_i64
  %rok1486 = icmp eq i32 %r1486, 10
  %mok1486 = icmp eq i64 %m1486, -9223372036854775808
  %ok1486 = and i1 %rok1486, %mok1486
  call void @check(i1 %ok1486, ptr @add_branch_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1487 = call i32 @add_branch_i64(ptr @cell_i64, i64 1)
  %m1487 = load i64, ptr @cell_i64
  %rok1487 = icmp eq i32 %r1487, 10
  %mok1487 = icmp eq i64 %m1487, -9223372036854775807
  %ok1487 = and i1 %rok1487, %mok1487
  call void @check(i1 %ok1487, ptr @add_branch_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1488 = call i32 @add_branch_i64(ptr @cell_i64, i64 -1)
  %m1488 = load i64, ptr @cell_i64
  %rok1488 = icmp eq i32 %r1488, 20
  %mok1488 = icmp eq i64 %m1488, 9223372036854775807
  %ok1488 = and i1 %rok1488, %mok1488
  call void @check(i1 %ok1488, ptr @add_branch_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1489 = call i32 @add_branch_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1489 = load i64, ptr @cell_i64
  %rok1489 = icmp eq i32 %r1489, 20
  %mok1489 = icmp eq i64 %m1489, 0
  %ok1489 = and i1 %rok1489, %mok1489
  call void @check(i1 %ok1489, ptr @add_branch_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r1490 = call i32 @add_branch_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1490 = load i64, ptr @cell_i64
  %rok1490 = icmp eq i32 %r1490, 10
  %mok1490 = icmp eq i64 %m1490, -8138269444283625713
  %ok1490 = and i1 %rok1490, %mok1490
  call void @check(i1 %ok1490, ptr @add_branch_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1491 = call i32 @add_branch_i64(ptr @cell_i64, i64 0)
  %m1491 = load i64, ptr @cell_i64
  %rok1491 = icmp eq i32 %r1491, 20
  %mok1491 = icmp eq i64 %m1491, 9223372036854775807
  %ok1491 = and i1 %rok1491, %mok1491
  call void @check(i1 %ok1491, ptr @add_branch_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1492 = call i32 @add_branch_i64(ptr @cell_i64, i64 1)
  %m1492 = load i64, ptr @cell_i64
  %rok1492 = icmp eq i32 %r1492, 10
  %mok1492 = icmp eq i64 %m1492, -9223372036854775808
  %ok1492 = and i1 %rok1492, %mok1492
  call void @check(i1 %ok1492, ptr @add_branch_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1493 = call i32 @add_branch_i64(ptr @cell_i64, i64 -1)
  %m1493 = load i64, ptr @cell_i64
  %rok1493 = icmp eq i32 %r1493, 20
  %mok1493 = icmp eq i64 %m1493, 9223372036854775806
  %ok1493 = and i1 %rok1493, %mok1493
  call void @check(i1 %ok1493, ptr @add_branch_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1494 = call i32 @add_branch_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1494 = load i64, ptr @cell_i64
  %rok1494 = icmp eq i32 %r1494, 10
  %mok1494 = icmp eq i64 %m1494, -1
  %ok1494 = and i1 %rok1494, %mok1494
  call void @check(i1 %ok1494, ptr @add_branch_i64_name)
  store i64 9223372036854775807, ptr @cell_i64
  %r1495 = call i32 @add_branch_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1495 = load i64, ptr @cell_i64
  %rok1495 = icmp eq i32 %r1495, 10
  %mok1495 = icmp eq i64 %m1495, -8138269444283625714
  %ok1495 = and i1 %rok1495, %mok1495
  call void @check(i1 %ok1495, ptr @add_branch_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1496 = call i32 @add_branch_i64(ptr @cell_i64, i64 0)
  %m1496 = load i64, ptr @cell_i64
  %rok1496 = icmp eq i32 %r1496, 20
  %mok1496 = icmp eq i64 %m1496, 6510615555426900570
  %ok1496 = and i1 %rok1496, %mok1496
  call void @check(i1 %ok1496, ptr @add_branch_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1497 = call i32 @add_branch_i64(ptr @cell_i64, i64 1)
  %m1497 = load i64, ptr @cell_i64
  %rok1497 = icmp eq i32 %r1497, 20
  %mok1497 = icmp eq i64 %m1497, 6510615555426900571
  %ok1497 = and i1 %rok1497, %mok1497
  call void @check(i1 %ok1497, ptr @add_branch_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1498 = call i32 @add_branch_i64(ptr @cell_i64, i64 -1)
  %m1498 = load i64, ptr @cell_i64
  %rok1498 = icmp eq i32 %r1498, 20
  %mok1498 = icmp eq i64 %m1498, 6510615555426900569
  %ok1498 = and i1 %rok1498, %mok1498
  call void @check(i1 %ok1498, ptr @add_branch_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1499 = call i32 @add_branch_i64(ptr @cell_i64, i64 -9223372036854775808)
  %m1499 = load i64, ptr @cell_i64
  %rok1499 = icmp eq i32 %r1499, 10
  %mok1499 = icmp eq i64 %m1499, -2712756481427875238
  %ok1499 = and i1 %rok1499, %mok1499
  call void @check(i1 %ok1499, ptr @add_branch_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r1500 = call i32 @add_branch_i64(ptr @cell_i64, i64 1085102592571150095)
  %m1500 = load i64, ptr @cell_i64
  %rok1500 = icmp eq i32 %r1500, 20
  %mok1500 = icmp eq i64 %m1500, 7595718147998050665
  %ok1500 = and i1 %rok1500, %mok1500
  call void @check(i1 %ok1500, ptr @add_branch_i64_name)
  store i32 0, ptr @cell_i32
  %r1501 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 0)
  %m1501 = load i32, ptr @cell_i32
  %rok1501 = icmp eq i32 %r1501, 1
  %mok1501 = icmp eq i32 %m1501, 0
  %ok1501 = and i1 %rok1501, %mok1501
  call void @check(i1 %ok1501, ptr @add_eq_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1502 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 1)
  %m1502 = load i32, ptr @cell_i32
  %rok1502 = icmp eq i32 %r1502, -1
  %mok1502 = icmp eq i32 %m1502, 1
  %ok1502 = and i1 %rok1502, %mok1502
  call void @check(i1 %ok1502, ptr @add_eq_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1503 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1503 = load i32, ptr @cell_i32
  %rok1503 = icmp eq i32 %r1503, -1
  %mok1503 = icmp eq i32 %m1503, -1
  %ok1503 = and i1 %rok1503, %mok1503
  call void @check(i1 %ok1503, ptr @add_eq_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1504 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1504 = load i32, ptr @cell_i32
  %rok1504 = icmp eq i32 %r1504, -1
  %mok1504 = icmp eq i32 %m1504, -2147483648
  %ok1504 = and i1 %rok1504, %mok1504
  call void @check(i1 %ok1504, ptr @add_eq_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1505 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1505 = load i32, ptr @cell_i32
  %rok1505 = icmp eq i32 %r1505, -1
  %mok1505 = icmp eq i32 %m1505, 252645135
  %ok1505 = and i1 %rok1505, %mok1505
  call void @check(i1 %ok1505, ptr @add_eq_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1506 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 0)
  %m1506 = load i32, ptr @cell_i32
  %rok1506 = icmp eq i32 %r1506, -1
  %mok1506 = icmp eq i32 %m1506, 1
  %ok1506 = and i1 %rok1506, %mok1506
  call void @check(i1 %ok1506, ptr @add_eq_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1507 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 1)
  %m1507 = load i32, ptr @cell_i32
  %rok1507 = icmp eq i32 %r1507, -1
  %mok1507 = icmp eq i32 %m1507, 2
  %ok1507 = and i1 %rok1507, %mok1507
  call void @check(i1 %ok1507, ptr @add_eq_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1508 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1508 = load i32, ptr @cell_i32
  %rok1508 = icmp eq i32 %r1508, -2147483648
  %mok1508 = icmp eq i32 %m1508, 0
  %ok1508 = and i1 %rok1508, %mok1508
  call void @check(i1 %ok1508, ptr @add_eq_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1509 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1509 = load i32, ptr @cell_i32
  %rok1509 = icmp eq i32 %r1509, -1
  %mok1509 = icmp eq i32 %m1509, -2147483647
  %ok1509 = and i1 %rok1509, %mok1509
  call void @check(i1 %ok1509, ptr @add_eq_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1510 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1510 = load i32, ptr @cell_i32
  %rok1510 = icmp eq i32 %r1510, -1
  %mok1510 = icmp eq i32 %m1510, 252645136
  %ok1510 = and i1 %rok1510, %mok1510
  call void @check(i1 %ok1510, ptr @add_eq_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1511 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 0)
  %m1511 = load i32, ptr @cell_i32
  %rok1511 = icmp eq i32 %r1511, -1
  %mok1511 = icmp eq i32 %m1511, -1
  %ok1511 = and i1 %rok1511, %mok1511
  call void @check(i1 %ok1511, ptr @add_eq_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1512 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 1)
  %m1512 = load i32, ptr @cell_i32
  %rok1512 = icmp eq i32 %r1512, 2
  %mok1512 = icmp eq i32 %m1512, 0
  %ok1512 = and i1 %rok1512, %mok1512
  call void @check(i1 %ok1512, ptr @add_eq_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1513 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1513 = load i32, ptr @cell_i32
  %rok1513 = icmp eq i32 %r1513, -1
  %mok1513 = icmp eq i32 %m1513, -2
  %ok1513 = and i1 %rok1513, %mok1513
  call void @check(i1 %ok1513, ptr @add_eq_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1514 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1514 = load i32, ptr @cell_i32
  %rok1514 = icmp eq i32 %r1514, -1
  %mok1514 = icmp eq i32 %m1514, 2147483647
  %ok1514 = and i1 %rok1514, %mok1514
  call void @check(i1 %ok1514, ptr @add_eq_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1515 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1515 = load i32, ptr @cell_i32
  %rok1515 = icmp eq i32 %r1515, -1
  %mok1515 = icmp eq i32 %m1515, 252645134
  %ok1515 = and i1 %rok1515, %mok1515
  call void @check(i1 %ok1515, ptr @add_eq_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1516 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 0)
  %m1516 = load i32, ptr @cell_i32
  %rok1516 = icmp eq i32 %r1516, -1
  %mok1516 = icmp eq i32 %m1516, -2147483648
  %ok1516 = and i1 %rok1516, %mok1516
  call void @check(i1 %ok1516, ptr @add_eq_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1517 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 1)
  %m1517 = load i32, ptr @cell_i32
  %rok1517 = icmp eq i32 %r1517, -1
  %mok1517 = icmp eq i32 %m1517, -2147483647
  %ok1517 = and i1 %rok1517, %mok1517
  call void @check(i1 %ok1517, ptr @add_eq_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1518 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1518 = load i32, ptr @cell_i32
  %rok1518 = icmp eq i32 %r1518, -1
  %mok1518 = icmp eq i32 %m1518, 2147483647
  %ok1518 = and i1 %rok1518, %mok1518
  call void @check(i1 %ok1518, ptr @add_eq_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1519 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1519 = load i32, ptr @cell_i32
  %rok1519 = icmp eq i32 %r1519, 1
  %mok1519 = icmp eq i32 %m1519, 0
  %ok1519 = and i1 %rok1519, %mok1519
  call void @check(i1 %ok1519, ptr @add_eq_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1520 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1520 = load i32, ptr @cell_i32
  %rok1520 = icmp eq i32 %r1520, -1
  %mok1520 = icmp eq i32 %m1520, -1894838513
  %ok1520 = and i1 %rok1520, %mok1520
  call void @check(i1 %ok1520, ptr @add_eq_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1521 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 0)
  %m1521 = load i32, ptr @cell_i32
  %rok1521 = icmp eq i32 %r1521, -1
  %mok1521 = icmp eq i32 %m1521, 2147483647
  %ok1521 = and i1 %rok1521, %mok1521
  call void @check(i1 %ok1521, ptr @add_eq_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1522 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 1)
  %m1522 = load i32, ptr @cell_i32
  %rok1522 = icmp eq i32 %r1522, -1
  %mok1522 = icmp eq i32 %m1522, -2147483648
  %ok1522 = and i1 %rok1522, %mok1522
  call void @check(i1 %ok1522, ptr @add_eq_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1523 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1523 = load i32, ptr @cell_i32
  %rok1523 = icmp eq i32 %r1523, -1
  %mok1523 = icmp eq i32 %m1523, 2147483646
  %ok1523 = and i1 %rok1523, %mok1523
  call void @check(i1 %ok1523, ptr @add_eq_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1524 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1524 = load i32, ptr @cell_i32
  %rok1524 = icmp eq i32 %r1524, -1
  %mok1524 = icmp eq i32 %m1524, -1
  %ok1524 = and i1 %rok1524, %mok1524
  call void @check(i1 %ok1524, ptr @add_eq_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1525 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1525 = load i32, ptr @cell_i32
  %rok1525 = icmp eq i32 %r1525, -1
  %mok1525 = icmp eq i32 %m1525, -1894838514
  %ok1525 = and i1 %rok1525, %mok1525
  call void @check(i1 %ok1525, ptr @add_eq_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1526 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 0)
  %m1526 = load i32, ptr @cell_i32
  %rok1526 = icmp eq i32 %r1526, -1
  %mok1526 = icmp eq i32 %m1526, 1515870810
  %ok1526 = and i1 %rok1526, %mok1526
  call void @check(i1 %ok1526, ptr @add_eq_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1527 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 1)
  %m1527 = load i32, ptr @cell_i32
  %rok1527 = icmp eq i32 %r1527, -1
  %mok1527 = icmp eq i32 %m1527, 1515870811
  %ok1527 = and i1 %rok1527, %mok1527
  call void @check(i1 %ok1527, ptr @add_eq_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1528 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1528 = load i32, ptr @cell_i32
  %rok1528 = icmp eq i32 %r1528, -1
  %mok1528 = icmp eq i32 %m1528, 1515870809
  %ok1528 = and i1 %rok1528, %mok1528
  call void @check(i1 %ok1528, ptr @add_eq_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1529 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1529 = load i32, ptr @cell_i32
  %rok1529 = icmp eq i32 %r1529, -1
  %mok1529 = icmp eq i32 %m1529, -631612838
  %ok1529 = and i1 %rok1529, %mok1529
  call void @check(i1 %ok1529, ptr @add_eq_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1530 = call i32 @add_eq_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1530 = load i32, ptr @cell_i32
  %rok1530 = icmp eq i32 %r1530, -1
  %mok1530 = icmp eq i32 %m1530, 1768515945
  %ok1530 = and i1 %rok1530, %mok1530
  call void @check(i1 %ok1530, ptr @add_eq_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1531 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 0)
  %m1531 = load i32, ptr @cell_i32
  %rok1531 = icmp eq i32 %r1531, -1
  %mok1531 = icmp eq i32 %m1531, 0
  %ok1531 = and i1 %rok1531, %mok1531
  call void @check(i1 %ok1531, ptr @add_ne_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1532 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 1)
  %m1532 = load i32, ptr @cell_i32
  %rok1532 = icmp eq i32 %r1532, 2
  %mok1532 = icmp eq i32 %m1532, 1
  %ok1532 = and i1 %rok1532, %mok1532
  call void @check(i1 %ok1532, ptr @add_ne_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1533 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1533 = load i32, ptr @cell_i32
  %rok1533 = icmp eq i32 %r1533, -2147483648
  %mok1533 = icmp eq i32 %m1533, -1
  %ok1533 = and i1 %rok1533, %mok1533
  call void @check(i1 %ok1533, ptr @add_ne_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1534 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1534 = load i32, ptr @cell_i32
  %rok1534 = icmp eq i32 %r1534, 1
  %mok1534 = icmp eq i32 %m1534, -2147483648
  %ok1534 = and i1 %rok1534, %mok1534
  call void @check(i1 %ok1534, ptr @add_ne_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1535 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1535 = load i32, ptr @cell_i32
  %rok1535 = icmp eq i32 %r1535, 32768
  %mok1535 = icmp eq i32 %m1535, 252645135
  %ok1535 = and i1 %rok1535, %mok1535
  call void @check(i1 %ok1535, ptr @add_ne_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1536 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 0)
  %m1536 = load i32, ptr @cell_i32
  %rok1536 = icmp eq i32 %r1536, 1
  %mok1536 = icmp eq i32 %m1536, 1
  %ok1536 = and i1 %rok1536, %mok1536
  call void @check(i1 %ok1536, ptr @add_ne_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1537 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 1)
  %m1537 = load i32, ptr @cell_i32
  %rok1537 = icmp eq i32 %r1537, 2
  %mok1537 = icmp eq i32 %m1537, 2
  %ok1537 = and i1 %rok1537, %mok1537
  call void @check(i1 %ok1537, ptr @add_ne_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1538 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1538 = load i32, ptr @cell_i32
  %rok1538 = icmp eq i32 %r1538, -1
  %mok1538 = icmp eq i32 %m1538, 0
  %ok1538 = and i1 %rok1538, %mok1538
  call void @check(i1 %ok1538, ptr @add_ne_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1539 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1539 = load i32, ptr @cell_i32
  %rok1539 = icmp eq i32 %r1539, 1
  %mok1539 = icmp eq i32 %m1539, -2147483647
  %ok1539 = and i1 %rok1539, %mok1539
  call void @check(i1 %ok1539, ptr @add_ne_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1540 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1540 = load i32, ptr @cell_i32
  %rok1540 = icmp eq i32 %r1540, 32768
  %mok1540 = icmp eq i32 %m1540, 252645136
  %ok1540 = and i1 %rok1540, %mok1540
  call void @check(i1 %ok1540, ptr @add_ne_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1541 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 0)
  %m1541 = load i32, ptr @cell_i32
  %rok1541 = icmp eq i32 %r1541, 1
  %mok1541 = icmp eq i32 %m1541, -1
  %ok1541 = and i1 %rok1541, %mok1541
  call void @check(i1 %ok1541, ptr @add_ne_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1542 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 1)
  %m1542 = load i32, ptr @cell_i32
  %rok1542 = icmp eq i32 %r1542, -1
  %mok1542 = icmp eq i32 %m1542, 0
  %ok1542 = and i1 %rok1542, %mok1542
  call void @check(i1 %ok1542, ptr @add_ne_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1543 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1543 = load i32, ptr @cell_i32
  %rok1543 = icmp eq i32 %r1543, -2147483648
  %mok1543 = icmp eq i32 %m1543, -2
  %ok1543 = and i1 %rok1543, %mok1543
  call void @check(i1 %ok1543, ptr @add_ne_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1544 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1544 = load i32, ptr @cell_i32
  %rok1544 = icmp eq i32 %r1544, 1
  %mok1544 = icmp eq i32 %m1544, 2147483647
  %ok1544 = and i1 %rok1544, %mok1544
  call void @check(i1 %ok1544, ptr @add_ne_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1545 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1545 = load i32, ptr @cell_i32
  %rok1545 = icmp eq i32 %r1545, 32768
  %mok1545 = icmp eq i32 %m1545, 252645134
  %ok1545 = and i1 %rok1545, %mok1545
  call void @check(i1 %ok1545, ptr @add_ne_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1546 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 0)
  %m1546 = load i32, ptr @cell_i32
  %rok1546 = icmp eq i32 %r1546, 1
  %mok1546 = icmp eq i32 %m1546, -2147483648
  %ok1546 = and i1 %rok1546, %mok1546
  call void @check(i1 %ok1546, ptr @add_ne_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1547 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 1)
  %m1547 = load i32, ptr @cell_i32
  %rok1547 = icmp eq i32 %r1547, 2
  %mok1547 = icmp eq i32 %m1547, -2147483647
  %ok1547 = and i1 %rok1547, %mok1547
  call void @check(i1 %ok1547, ptr @add_ne_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1548 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1548 = load i32, ptr @cell_i32
  %rok1548 = icmp eq i32 %r1548, -2147483648
  %mok1548 = icmp eq i32 %m1548, 2147483647
  %ok1548 = and i1 %rok1548, %mok1548
  call void @check(i1 %ok1548, ptr @add_ne_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1549 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1549 = load i32, ptr @cell_i32
  %rok1549 = icmp eq i32 %r1549, -1
  %mok1549 = icmp eq i32 %m1549, 0
  %ok1549 = and i1 %rok1549, %mok1549
  call void @check(i1 %ok1549, ptr @add_ne_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1550 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1550 = load i32, ptr @cell_i32
  %rok1550 = icmp eq i32 %r1550, 32768
  %mok1550 = icmp eq i32 %m1550, -1894838513
  %ok1550 = and i1 %rok1550, %mok1550
  call void @check(i1 %ok1550, ptr @add_ne_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1551 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 0)
  %m1551 = load i32, ptr @cell_i32
  %rok1551 = icmp eq i32 %r1551, 1
  %mok1551 = icmp eq i32 %m1551, 2147483647
  %ok1551 = and i1 %rok1551, %mok1551
  call void @check(i1 %ok1551, ptr @add_ne_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1552 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 1)
  %m1552 = load i32, ptr @cell_i32
  %rok1552 = icmp eq i32 %r1552, 2
  %mok1552 = icmp eq i32 %m1552, -2147483648
  %ok1552 = and i1 %rok1552, %mok1552
  call void @check(i1 %ok1552, ptr @add_ne_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1553 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1553 = load i32, ptr @cell_i32
  %rok1553 = icmp eq i32 %r1553, -2147483648
  %mok1553 = icmp eq i32 %m1553, 2147483646
  %ok1553 = and i1 %rok1553, %mok1553
  call void @check(i1 %ok1553, ptr @add_ne_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1554 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1554 = load i32, ptr @cell_i32
  %rok1554 = icmp eq i32 %r1554, 1
  %mok1554 = icmp eq i32 %m1554, -1
  %ok1554 = and i1 %rok1554, %mok1554
  call void @check(i1 %ok1554, ptr @add_ne_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1555 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1555 = load i32, ptr @cell_i32
  %rok1555 = icmp eq i32 %r1555, 32768
  %mok1555 = icmp eq i32 %m1555, -1894838514
  %ok1555 = and i1 %rok1555, %mok1555
  call void @check(i1 %ok1555, ptr @add_ne_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1556 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 0)
  %m1556 = load i32, ptr @cell_i32
  %rok1556 = icmp eq i32 %r1556, 1
  %mok1556 = icmp eq i32 %m1556, 1515870810
  %ok1556 = and i1 %rok1556, %mok1556
  call void @check(i1 %ok1556, ptr @add_ne_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1557 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 1)
  %m1557 = load i32, ptr @cell_i32
  %rok1557 = icmp eq i32 %r1557, 2
  %mok1557 = icmp eq i32 %m1557, 1515870811
  %ok1557 = and i1 %rok1557, %mok1557
  call void @check(i1 %ok1557, ptr @add_ne_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1558 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1558 = load i32, ptr @cell_i32
  %rok1558 = icmp eq i32 %r1558, -2147483648
  %mok1558 = icmp eq i32 %m1558, 1515870809
  %ok1558 = and i1 %rok1558, %mok1558
  call void @check(i1 %ok1558, ptr @add_ne_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1559 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1559 = load i32, ptr @cell_i32
  %rok1559 = icmp eq i32 %r1559, 1
  %mok1559 = icmp eq i32 %m1559, -631612838
  %ok1559 = and i1 %rok1559, %mok1559
  call void @check(i1 %ok1559, ptr @add_ne_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1560 = call i32 @add_ne_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1560 = load i32, ptr @cell_i32
  %rok1560 = icmp eq i32 %r1560, 32768
  %mok1560 = icmp eq i32 %m1560, 1768515945
  %ok1560 = and i1 %rok1560, %mok1560
  call void @check(i1 %ok1560, ptr @add_ne_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1561 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1561 = load i32, ptr @cell_i32
  %rok1561 = icmp eq i32 %r1561, -1
  %mok1561 = icmp eq i32 %m1561, 0
  %ok1561 = and i1 %rok1561, %mok1561
  call void @check(i1 %ok1561, ptr @add_slt_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1562 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1562 = load i32, ptr @cell_i32
  %rok1562 = icmp eq i32 %r1562, -1
  %mok1562 = icmp eq i32 %m1562, 1
  %ok1562 = and i1 %rok1562, %mok1562
  call void @check(i1 %ok1562, ptr @add_slt_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1563 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1563 = load i32, ptr @cell_i32
  %rok1563 = icmp eq i32 %r1563, -2147483648
  %mok1563 = icmp eq i32 %m1563, -1
  %ok1563 = and i1 %rok1563, %mok1563
  call void @check(i1 %ok1563, ptr @add_slt_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1564 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1564 = load i32, ptr @cell_i32
  %rok1564 = icmp eq i32 %r1564, 1
  %mok1564 = icmp eq i32 %m1564, -2147483648
  %ok1564 = and i1 %rok1564, %mok1564
  call void @check(i1 %ok1564, ptr @add_slt_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1565 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1565 = load i32, ptr @cell_i32
  %rok1565 = icmp eq i32 %r1565, -1
  %mok1565 = icmp eq i32 %m1565, 252645135
  %ok1565 = and i1 %rok1565, %mok1565
  call void @check(i1 %ok1565, ptr @add_slt_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1566 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1566 = load i32, ptr @cell_i32
  %rok1566 = icmp eq i32 %r1566, -1
  %mok1566 = icmp eq i32 %m1566, 1
  %ok1566 = and i1 %rok1566, %mok1566
  call void @check(i1 %ok1566, ptr @add_slt_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1567 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1567 = load i32, ptr @cell_i32
  %rok1567 = icmp eq i32 %r1567, -1
  %mok1567 = icmp eq i32 %m1567, 2
  %ok1567 = and i1 %rok1567, %mok1567
  call void @check(i1 %ok1567, ptr @add_slt_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1568 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1568 = load i32, ptr @cell_i32
  %rok1568 = icmp eq i32 %r1568, -1
  %mok1568 = icmp eq i32 %m1568, 0
  %ok1568 = and i1 %rok1568, %mok1568
  call void @check(i1 %ok1568, ptr @add_slt_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1569 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1569 = load i32, ptr @cell_i32
  %rok1569 = icmp eq i32 %r1569, 1
  %mok1569 = icmp eq i32 %m1569, -2147483647
  %ok1569 = and i1 %rok1569, %mok1569
  call void @check(i1 %ok1569, ptr @add_slt_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1570 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1570 = load i32, ptr @cell_i32
  %rok1570 = icmp eq i32 %r1570, -1
  %mok1570 = icmp eq i32 %m1570, 252645136
  %ok1570 = and i1 %rok1570, %mok1570
  call void @check(i1 %ok1570, ptr @add_slt_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1571 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1571 = load i32, ptr @cell_i32
  %rok1571 = icmp eq i32 %r1571, 1
  %mok1571 = icmp eq i32 %m1571, -1
  %ok1571 = and i1 %rok1571, %mok1571
  call void @check(i1 %ok1571, ptr @add_slt_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1572 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1572 = load i32, ptr @cell_i32
  %rok1572 = icmp eq i32 %r1572, -1
  %mok1572 = icmp eq i32 %m1572, 0
  %ok1572 = and i1 %rok1572, %mok1572
  call void @check(i1 %ok1572, ptr @add_slt_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1573 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1573 = load i32, ptr @cell_i32
  %rok1573 = icmp eq i32 %r1573, -2147483648
  %mok1573 = icmp eq i32 %m1573, -2
  %ok1573 = and i1 %rok1573, %mok1573
  call void @check(i1 %ok1573, ptr @add_slt_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1574 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1574 = load i32, ptr @cell_i32
  %rok1574 = icmp eq i32 %r1574, -1
  %mok1574 = icmp eq i32 %m1574, 2147483647
  %ok1574 = and i1 %rok1574, %mok1574
  call void @check(i1 %ok1574, ptr @add_slt_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1575 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1575 = load i32, ptr @cell_i32
  %rok1575 = icmp eq i32 %r1575, -1
  %mok1575 = icmp eq i32 %m1575, 252645134
  %ok1575 = and i1 %rok1575, %mok1575
  call void @check(i1 %ok1575, ptr @add_slt_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1576 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1576 = load i32, ptr @cell_i32
  %rok1576 = icmp eq i32 %r1576, 1
  %mok1576 = icmp eq i32 %m1576, -2147483648
  %ok1576 = and i1 %rok1576, %mok1576
  call void @check(i1 %ok1576, ptr @add_slt_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1577 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1577 = load i32, ptr @cell_i32
  %rok1577 = icmp eq i32 %r1577, 2
  %mok1577 = icmp eq i32 %m1577, -2147483647
  %ok1577 = and i1 %rok1577, %mok1577
  call void @check(i1 %ok1577, ptr @add_slt_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1578 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1578 = load i32, ptr @cell_i32
  %rok1578 = icmp eq i32 %r1578, -1
  %mok1578 = icmp eq i32 %m1578, 2147483647
  %ok1578 = and i1 %rok1578, %mok1578
  call void @check(i1 %ok1578, ptr @add_slt_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1579 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1579 = load i32, ptr @cell_i32
  %rok1579 = icmp eq i32 %r1579, -1
  %mok1579 = icmp eq i32 %m1579, 0
  %ok1579 = and i1 %rok1579, %mok1579
  call void @check(i1 %ok1579, ptr @add_slt_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1580 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1580 = load i32, ptr @cell_i32
  %rok1580 = icmp eq i32 %r1580, 32768
  %mok1580 = icmp eq i32 %m1580, -1894838513
  %ok1580 = and i1 %rok1580, %mok1580
  call void @check(i1 %ok1580, ptr @add_slt_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1581 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1581 = load i32, ptr @cell_i32
  %rok1581 = icmp eq i32 %r1581, -1
  %mok1581 = icmp eq i32 %m1581, 2147483647
  %ok1581 = and i1 %rok1581, %mok1581
  call void @check(i1 %ok1581, ptr @add_slt_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1582 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1582 = load i32, ptr @cell_i32
  %rok1582 = icmp eq i32 %r1582, 2
  %mok1582 = icmp eq i32 %m1582, -2147483648
  %ok1582 = and i1 %rok1582, %mok1582
  call void @check(i1 %ok1582, ptr @add_slt_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1583 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1583 = load i32, ptr @cell_i32
  %rok1583 = icmp eq i32 %r1583, -1
  %mok1583 = icmp eq i32 %m1583, 2147483646
  %ok1583 = and i1 %rok1583, %mok1583
  call void @check(i1 %ok1583, ptr @add_slt_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1584 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1584 = load i32, ptr @cell_i32
  %rok1584 = icmp eq i32 %r1584, 1
  %mok1584 = icmp eq i32 %m1584, -1
  %ok1584 = and i1 %rok1584, %mok1584
  call void @check(i1 %ok1584, ptr @add_slt_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1585 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1585 = load i32, ptr @cell_i32
  %rok1585 = icmp eq i32 %r1585, 32768
  %mok1585 = icmp eq i32 %m1585, -1894838514
  %ok1585 = and i1 %rok1585, %mok1585
  call void @check(i1 %ok1585, ptr @add_slt_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1586 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1586 = load i32, ptr @cell_i32
  %rok1586 = icmp eq i32 %r1586, -1
  %mok1586 = icmp eq i32 %m1586, 1515870810
  %ok1586 = and i1 %rok1586, %mok1586
  call void @check(i1 %ok1586, ptr @add_slt_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1587 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1587 = load i32, ptr @cell_i32
  %rok1587 = icmp eq i32 %r1587, -1
  %mok1587 = icmp eq i32 %m1587, 1515870811
  %ok1587 = and i1 %rok1587, %mok1587
  call void @check(i1 %ok1587, ptr @add_slt_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1588 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1588 = load i32, ptr @cell_i32
  %rok1588 = icmp eq i32 %r1588, -1
  %mok1588 = icmp eq i32 %m1588, 1515870809
  %ok1588 = and i1 %rok1588, %mok1588
  call void @check(i1 %ok1588, ptr @add_slt_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1589 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1589 = load i32, ptr @cell_i32
  %rok1589 = icmp eq i32 %r1589, 1
  %mok1589 = icmp eq i32 %m1589, -631612838
  %ok1589 = and i1 %rok1589, %mok1589
  call void @check(i1 %ok1589, ptr @add_slt_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1590 = call i32 @add_slt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1590 = load i32, ptr @cell_i32
  %rok1590 = icmp eq i32 %r1590, -1
  %mok1590 = icmp eq i32 %m1590, 1768515945
  %ok1590 = and i1 %rok1590, %mok1590
  call void @check(i1 %ok1590, ptr @add_slt_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1591 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1591 = load i32, ptr @cell_i32
  %rok1591 = icmp eq i32 %r1591, 1
  %mok1591 = icmp eq i32 %m1591, 0
  %ok1591 = and i1 %rok1591, %mok1591
  call void @check(i1 %ok1591, ptr @add_sgt_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1592 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1592 = load i32, ptr @cell_i32
  %rok1592 = icmp eq i32 %r1592, 2
  %mok1592 = icmp eq i32 %m1592, 1
  %ok1592 = and i1 %rok1592, %mok1592
  call void @check(i1 %ok1592, ptr @add_sgt_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1593 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1593 = load i32, ptr @cell_i32
  %rok1593 = icmp eq i32 %r1593, -1
  %mok1593 = icmp eq i32 %m1593, -1
  %ok1593 = and i1 %rok1593, %mok1593
  call void @check(i1 %ok1593, ptr @add_sgt_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1594 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1594 = load i32, ptr @cell_i32
  %rok1594 = icmp eq i32 %r1594, -1
  %mok1594 = icmp eq i32 %m1594, -2147483648
  %ok1594 = and i1 %rok1594, %mok1594
  call void @check(i1 %ok1594, ptr @add_sgt_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1595 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1595 = load i32, ptr @cell_i32
  %rok1595 = icmp eq i32 %r1595, 32768
  %mok1595 = icmp eq i32 %m1595, 252645135
  %ok1595 = and i1 %rok1595, %mok1595
  call void @check(i1 %ok1595, ptr @add_sgt_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1596 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1596 = load i32, ptr @cell_i32
  %rok1596 = icmp eq i32 %r1596, 1
  %mok1596 = icmp eq i32 %m1596, 1
  %ok1596 = and i1 %rok1596, %mok1596
  call void @check(i1 %ok1596, ptr @add_sgt_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1597 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1597 = load i32, ptr @cell_i32
  %rok1597 = icmp eq i32 %r1597, 2
  %mok1597 = icmp eq i32 %m1597, 2
  %ok1597 = and i1 %rok1597, %mok1597
  call void @check(i1 %ok1597, ptr @add_sgt_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1598 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1598 = load i32, ptr @cell_i32
  %rok1598 = icmp eq i32 %r1598, -2147483648
  %mok1598 = icmp eq i32 %m1598, 0
  %ok1598 = and i1 %rok1598, %mok1598
  call void @check(i1 %ok1598, ptr @add_sgt_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1599 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1599 = load i32, ptr @cell_i32
  %rok1599 = icmp eq i32 %r1599, -1
  %mok1599 = icmp eq i32 %m1599, -2147483647
  %ok1599 = and i1 %rok1599, %mok1599
  call void @check(i1 %ok1599, ptr @add_sgt_clobbered_i32_name)
  store i32 1, ptr @cell_i32
  %r1600 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1600 = load i32, ptr @cell_i32
  %rok1600 = icmp eq i32 %r1600, 32768
  %mok1600 = icmp eq i32 %m1600, 252645136
  %ok1600 = and i1 %rok1600, %mok1600
  call void @check(i1 %ok1600, ptr @add_sgt_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1601 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1601 = load i32, ptr @cell_i32
  %rok1601 = icmp eq i32 %r1601, -1
  %mok1601 = icmp eq i32 %m1601, -1
  %ok1601 = and i1 %rok1601, %mok1601
  call void @check(i1 %ok1601, ptr @add_sgt_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1602 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1602 = load i32, ptr @cell_i32
  %rok1602 = icmp eq i32 %r1602, 2
  %mok1602 = icmp eq i32 %m1602, 0
  %ok1602 = and i1 %rok1602, %mok1602
  call void @check(i1 %ok1602, ptr @add_sgt_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1603 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1603 = load i32, ptr @cell_i32
  %rok1603 = icmp eq i32 %r1603, -1
  %mok1603 = icmp eq i32 %m1603, -2
  %ok1603 = and i1 %rok1603, %mok1603
  call void @check(i1 %ok1603, ptr @add_sgt_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1604 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1604 = load i32, ptr @cell_i32
  %rok1604 = icmp eq i32 %r1604, 1
  %mok1604 = icmp eq i32 %m1604, 2147483647
  %ok1604 = and i1 %rok1604, %mok1604
  call void @check(i1 %ok1604, ptr @add_sgt_clobbered_i32_name)
  store i32 -1, ptr @cell_i32
  %r1605 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1605 = load i32, ptr @cell_i32
  %rok1605 = icmp eq i32 %r1605, 32768
  %mok1605 = icmp eq i32 %m1605, 252645134
  %ok1605 = and i1 %rok1605, %mok1605
  call void @check(i1 %ok1605, ptr @add_sgt_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1606 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1606 = load i32, ptr @cell_i32
  %rok1606 = icmp eq i32 %r1606, -1
  %mok1606 = icmp eq i32 %m1606, -2147483648
  %ok1606 = and i1 %rok1606, %mok1606
  call void @check(i1 %ok1606, ptr @add_sgt_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1607 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1607 = load i32, ptr @cell_i32
  %rok1607 = icmp eq i32 %r1607, -1
  %mok1607 = icmp eq i32 %m1607, -2147483647
  %ok1607 = and i1 %rok1607, %mok1607
  call void @check(i1 %ok1607, ptr @add_sgt_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1608 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1608 = load i32, ptr @cell_i32
  %rok1608 = icmp eq i32 %r1608, -2147483648
  %mok1608 = icmp eq i32 %m1608, 2147483647
  %ok1608 = and i1 %rok1608, %mok1608
  call void @check(i1 %ok1608, ptr @add_sgt_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1609 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1609 = load i32, ptr @cell_i32
  %rok1609 = icmp eq i32 %r1609, 1
  %mok1609 = icmp eq i32 %m1609, 0
  %ok1609 = and i1 %rok1609, %mok1609
  call void @check(i1 %ok1609, ptr @add_sgt_clobbered_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1610 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1610 = load i32, ptr @cell_i32
  %rok1610 = icmp eq i32 %r1610, -1
  %mok1610 = icmp eq i32 %m1610, -1894838513
  %ok1610 = and i1 %rok1610, %mok1610
  call void @check(i1 %ok1610, ptr @add_sgt_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1611 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1611 = load i32, ptr @cell_i32
  %rok1611 = icmp eq i32 %r1611, 1
  %mok1611 = icmp eq i32 %m1611, 2147483647
  %ok1611 = and i1 %rok1611, %mok1611
  call void @check(i1 %ok1611, ptr @add_sgt_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1612 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1612 = load i32, ptr @cell_i32
  %rok1612 = icmp eq i32 %r1612, -1
  %mok1612 = icmp eq i32 %m1612, -2147483648
  %ok1612 = and i1 %rok1612, %mok1612
  call void @check(i1 %ok1612, ptr @add_sgt_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1613 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1613 = load i32, ptr @cell_i32
  %rok1613 = icmp eq i32 %r1613, -2147483648
  %mok1613 = icmp eq i32 %m1613, 2147483646
  %ok1613 = and i1 %rok1613, %mok1613
  call void @check(i1 %ok1613, ptr @add_sgt_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1614 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1614 = load i32, ptr @cell_i32
  %rok1614 = icmp eq i32 %r1614, -1
  %mok1614 = icmp eq i32 %m1614, -1
  %ok1614 = and i1 %rok1614, %mok1614
  call void @check(i1 %ok1614, ptr @add_sgt_clobbered_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1615 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1615 = load i32, ptr @cell_i32
  %rok1615 = icmp eq i32 %r1615, -1
  %mok1615 = icmp eq i32 %m1615, -1894838514
  %ok1615 = and i1 %rok1615, %mok1615
  call void @check(i1 %ok1615, ptr @add_sgt_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1616 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 0)
  %m1616 = load i32, ptr @cell_i32
  %rok1616 = icmp eq i32 %r1616, 1
  %mok1616 = icmp eq i32 %m1616, 1515870810
  %ok1616 = and i1 %rok1616, %mok1616
  call void @check(i1 %ok1616, ptr @add_sgt_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1617 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 1)
  %m1617 = load i32, ptr @cell_i32
  %rok1617 = icmp eq i32 %r1617, 2
  %mok1617 = icmp eq i32 %m1617, 1515870811
  %ok1617 = and i1 %rok1617, %mok1617
  call void @check(i1 %ok1617, ptr @add_sgt_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1618 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -1)
  %m1618 = load i32, ptr @cell_i32
  %rok1618 = icmp eq i32 %r1618, -2147483648
  %mok1618 = icmp eq i32 %m1618, 1515870809
  %ok1618 = and i1 %rok1618, %mok1618
  call void @check(i1 %ok1618, ptr @add_sgt_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1619 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 -2147483648)
  %m1619 = load i32, ptr @cell_i32
  %rok1619 = icmp eq i32 %r1619, -1
  %mok1619 = icmp eq i32 %m1619, -631612838
  %ok1619 = and i1 %rok1619, %mok1619
  call void @check(i1 %ok1619, ptr @add_sgt_clobbered_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1620 = call i32 @add_sgt_clobbered_i32(ptr @cell_i32, i32 252645135)
  %m1620 = load i32, ptr @cell_i32
  %rok1620 = icmp eq i32 %r1620, 32768
  %mok1620 = icmp eq i32 %m1620, 1768515945
  %ok1620 = and i1 %rok1620, %mok1620
  call void @check(i1 %ok1620, ptr @add_sgt_clobbered_i32_name)
  store i32 0, ptr @cell_i32
  %r1621 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 0)
  %m1621 = load i32, ptr @cell_i32
  %rok1621 = icmp eq i32 %r1621, 1
  %mok1621 = icmp eq i32 %m1621, 0
  %ok1621 = and i1 %rok1621, %mok1621
  call void @check(i1 %ok1621, ptr @add_two_conditions_i32_name)
  store i32 0, ptr @cell_i32
  %r1622 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 1)
  %m1622 = load i32, ptr @cell_i32
  %rok1622 = icmp eq i32 %r1622, 0
  %mok1622 = icmp eq i32 %m1622, 1
  %ok1622 = and i1 %rok1622, %mok1622
  call void @check(i1 %ok1622, ptr @add_two_conditions_i32_name)
  store i32 0, ptr @cell_i32
  %r1623 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -1)
  %m1623 = load i32, ptr @cell_i32
  %rok1623 = icmp eq i32 %r1623, 2
  %mok1623 = icmp eq i32 %m1623, -1
  %ok1623 = and i1 %rok1623, %mok1623
  call void @check(i1 %ok1623, ptr @add_two_conditions_i32_name)
  store i32 0, ptr @cell_i32
  %r1624 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -2147483648)
  %m1624 = load i32, ptr @cell_i32
  %rok1624 = icmp eq i32 %r1624, 2
  %mok1624 = icmp eq i32 %m1624, -2147483648
  %ok1624 = and i1 %rok1624, %mok1624
  call void @check(i1 %ok1624, ptr @add_two_conditions_i32_name)
  store i32 0, ptr @cell_i32
  %r1625 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 252645135)
  %m1625 = load i32, ptr @cell_i32
  %rok1625 = icmp eq i32 %r1625, 0
  %mok1625 = icmp eq i32 %m1625, 252645135
  %ok1625 = and i1 %rok1625, %mok1625
  call void @check(i1 %ok1625, ptr @add_two_conditions_i32_name)
  store i32 1, ptr @cell_i32
  %r1626 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 0)
  %m1626 = load i32, ptr @cell_i32
  %rok1626 = icmp eq i32 %r1626, 0
  %mok1626 = icmp eq i32 %m1626, 1
  %ok1626 = and i1 %rok1626, %mok1626
  call void @check(i1 %ok1626, ptr @add_two_conditions_i32_name)
  store i32 1, ptr @cell_i32
  %r1627 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 1)
  %m1627 = load i32, ptr @cell_i32
  %rok1627 = icmp eq i32 %r1627, 0
  %mok1627 = icmp eq i32 %m1627, 2
  %ok1627 = and i1 %rok1627, %mok1627
  call void @check(i1 %ok1627, ptr @add_two_conditions_i32_name)
  store i32 1, ptr @cell_i32
  %r1628 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -1)
  %m1628 = load i32, ptr @cell_i32
  %rok1628 = icmp eq i32 %r1628, 1
  %mok1628 = icmp eq i32 %m1628, 0
  %ok1628 = and i1 %rok1628, %mok1628
  call void @check(i1 %ok1628, ptr @add_two_conditions_i32_name)
  store i32 1, ptr @cell_i32
  %r1629 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -2147483648)
  %m1629 = load i32, ptr @cell_i32
  %rok1629 = icmp eq i32 %r1629, 2
  %mok1629 = icmp eq i32 %m1629, -2147483647
  %ok1629 = and i1 %rok1629, %mok1629
  call void @check(i1 %ok1629, ptr @add_two_conditions_i32_name)
  store i32 1, ptr @cell_i32
  %r1630 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 252645135)
  %m1630 = load i32, ptr @cell_i32
  %rok1630 = icmp eq i32 %r1630, 0
  %mok1630 = icmp eq i32 %m1630, 252645136
  %ok1630 = and i1 %rok1630, %mok1630
  call void @check(i1 %ok1630, ptr @add_two_conditions_i32_name)
  store i32 -1, ptr @cell_i32
  %r1631 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 0)
  %m1631 = load i32, ptr @cell_i32
  %rok1631 = icmp eq i32 %r1631, 2
  %mok1631 = icmp eq i32 %m1631, -1
  %ok1631 = and i1 %rok1631, %mok1631
  call void @check(i1 %ok1631, ptr @add_two_conditions_i32_name)
  store i32 -1, ptr @cell_i32
  %r1632 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 1)
  %m1632 = load i32, ptr @cell_i32
  %rok1632 = icmp eq i32 %r1632, 1
  %mok1632 = icmp eq i32 %m1632, 0
  %ok1632 = and i1 %rok1632, %mok1632
  call void @check(i1 %ok1632, ptr @add_two_conditions_i32_name)
  store i32 -1, ptr @cell_i32
  %r1633 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -1)
  %m1633 = load i32, ptr @cell_i32
  %rok1633 = icmp eq i32 %r1633, 2
  %mok1633 = icmp eq i32 %m1633, -2
  %ok1633 = and i1 %rok1633, %mok1633
  call void @check(i1 %ok1633, ptr @add_two_conditions_i32_name)
  store i32 -1, ptr @cell_i32
  %r1634 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -2147483648)
  %m1634 = load i32, ptr @cell_i32
  %rok1634 = icmp eq i32 %r1634, 0
  %mok1634 = icmp eq i32 %m1634, 2147483647
  %ok1634 = and i1 %rok1634, %mok1634
  call void @check(i1 %ok1634, ptr @add_two_conditions_i32_name)
  store i32 -1, ptr @cell_i32
  %r1635 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 252645135)
  %m1635 = load i32, ptr @cell_i32
  %rok1635 = icmp eq i32 %r1635, 0
  %mok1635 = icmp eq i32 %m1635, 252645134
  %ok1635 = and i1 %rok1635, %mok1635
  call void @check(i1 %ok1635, ptr @add_two_conditions_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1636 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 0)
  %m1636 = load i32, ptr @cell_i32
  %rok1636 = icmp eq i32 %r1636, 2
  %mok1636 = icmp eq i32 %m1636, -2147483648
  %ok1636 = and i1 %rok1636, %mok1636
  call void @check(i1 %ok1636, ptr @add_two_conditions_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1637 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 1)
  %m1637 = load i32, ptr @cell_i32
  %rok1637 = icmp eq i32 %r1637, 2
  %mok1637 = icmp eq i32 %m1637, -2147483647
  %ok1637 = and i1 %rok1637, %mok1637
  call void @check(i1 %ok1637, ptr @add_two_conditions_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1638 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -1)
  %m1638 = load i32, ptr @cell_i32
  %rok1638 = icmp eq i32 %r1638, 0
  %mok1638 = icmp eq i32 %m1638, 2147483647
  %ok1638 = and i1 %rok1638, %mok1638
  call void @check(i1 %ok1638, ptr @add_two_conditions_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1639 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -2147483648)
  %m1639 = load i32, ptr @cell_i32
  %rok1639 = icmp eq i32 %r1639, 1
  %mok1639 = icmp eq i32 %m1639, 0
  %ok1639 = and i1 %rok1639, %mok1639
  call void @check(i1 %ok1639, ptr @add_two_conditions_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1640 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 252645135)
  %m1640 = load i32, ptr @cell_i32
  %rok1640 = icmp eq i32 %r1640, 2
  %mok1640 = icmp eq i32 %m1640, -1894838513
  %ok1640 = and i1 %rok1640, %mok1640
  call void @check(i1 %ok1640, ptr @add_two_conditions_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1641 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 0)
  %m1641 = load i32, ptr @cell_i32
  %rok1641 = icmp eq i32 %r1641, 0
  %mok1641 = icmp eq i32 %m1641, 2147483647
  %ok1641 = and i1 %rok1641, %mok1641
  call void @check(i1 %ok1641, ptr @add_two_conditions_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1642 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 1)
  %m1642 = load i32, ptr @cell_i32
  %rok1642 = icmp eq i32 %r1642, 2
  %mok1642 = icmp eq i32 %m1642, -2147483648
  %ok1642 = and i1 %rok1642, %mok1642
  call void @check(i1 %ok1642, ptr @add_two_conditions_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1643 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -1)
  %m1643 = load i32, ptr @cell_i32
  %rok1643 = icmp eq i32 %r1643, 0
  %mok1643 = icmp eq i32 %m1643, 2147483646
  %ok1643 = and i1 %rok1643, %mok1643
  call void @check(i1 %ok1643, ptr @add_two_conditions_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1644 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -2147483648)
  %m1644 = load i32, ptr @cell_i32
  %rok1644 = icmp eq i32 %r1644, 2
  %mok1644 = icmp eq i32 %m1644, -1
  %ok1644 = and i1 %rok1644, %mok1644
  call void @check(i1 %ok1644, ptr @add_two_conditions_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1645 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 252645135)
  %m1645 = load i32, ptr @cell_i32
  %rok1645 = icmp eq i32 %r1645, 2
  %mok1645 = icmp eq i32 %m1645, -1894838514
  %ok1645 = and i1 %rok1645, %mok1645
  call void @check(i1 %ok1645, ptr @add_two_conditions_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1646 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 0)
  %m1646 = load i32, ptr @cell_i32
  %rok1646 = icmp eq i32 %r1646, 0
  %mok1646 = icmp eq i32 %m1646, 1515870810
  %ok1646 = and i1 %rok1646, %mok1646
  call void @check(i1 %ok1646, ptr @add_two_conditions_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1647 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 1)
  %m1647 = load i32, ptr @cell_i32
  %rok1647 = icmp eq i32 %r1647, 0
  %mok1647 = icmp eq i32 %m1647, 1515870811
  %ok1647 = and i1 %rok1647, %mok1647
  call void @check(i1 %ok1647, ptr @add_two_conditions_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1648 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -1)
  %m1648 = load i32, ptr @cell_i32
  %rok1648 = icmp eq i32 %r1648, 0
  %mok1648 = icmp eq i32 %m1648, 1515870809
  %ok1648 = and i1 %rok1648, %mok1648
  call void @check(i1 %ok1648, ptr @add_two_conditions_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1649 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 -2147483648)
  %m1649 = load i32, ptr @cell_i32
  %rok1649 = icmp eq i32 %r1649, 2
  %mok1649 = icmp eq i32 %m1649, -631612838
  %ok1649 = and i1 %rok1649, %mok1649
  call void @check(i1 %ok1649, ptr @add_two_conditions_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1650 = call i32 @add_two_conditions_i32(ptr @cell_i32, i32 252645135)
  %m1650 = load i32, ptr @cell_i32
  %rok1650 = icmp eq i32 %r1650, 0
  %mok1650 = icmp eq i32 %m1650, 1768515945
  %ok1650 = and i1 %rok1650, %mok1650
  call void @check(i1 %ok1650, ptr @add_two_conditions_i32_name)
  store i32 0, ptr @cell_i32
  %r1651 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 0)
  %m1651 = load i32, ptr @cell_i32
  %rok1651 = icmp eq i32 %r1651, -1
  %mok1651 = icmp eq i32 %m1651, 0
  %ok1651 = and i1 %rok1651, %mok1651
  call void @check(i1 %ok1651, ptr @sub_value_read_i32_name)
  store i32 0, ptr @cell_i32
  %r1652 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 1)
  %m1652 = load i32, ptr @cell_i32
  %rok1652 = icmp eq i32 %r1652, -1
  %mok1652 = icmp eq i32 %m1652, -1
  %ok1652 = and i1 %rok1652, %mok1652
  call void @check(i1 %ok1652, ptr @sub_value_read_i32_name)
  store i32 0, ptr @cell_i32
  %r1653 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -1)
  %m1653 = load i32, ptr @cell_i32
  %rok1653 = icmp eq i32 %r1653, 1
  %mok1653 = icmp eq i32 %m1653, 1
  %ok1653 = and i1 %rok1653, %mok1653
  call void @check(i1 %ok1653, ptr @sub_value_read_i32_name)
  store i32 0, ptr @cell_i32
  %r1654 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -2147483648)
  %m1654 = load i32, ptr @cell_i32
  %rok1654 = icmp eq i32 %r1654, -2147483648
  %mok1654 = icmp eq i32 %m1654, -2147483648
  %ok1654 = and i1 %rok1654, %mok1654
  call void @check(i1 %ok1654, ptr @sub_value_read_i32_name)
  store i32 0, ptr @cell_i32
  %r1655 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 252645135)
  %m1655 = load i32, ptr @cell_i32
  %rok1655 = icmp eq i32 %r1655, -252645135
  %mok1655 = icmp eq i32 %m1655, -252645135
  %ok1655 = and i1 %rok1655, %mok1655
  call void @check(i1 %ok1655, ptr @sub_value_read_i32_name)
  store i32 1, ptr @cell_i32
  %r1656 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 0)
  %m1656 = load i32, ptr @cell_i32
  %rok1656 = icmp eq i32 %r1656, 1
  %mok1656 = icmp eq i32 %m1656, 1
  %ok1656 = and i1 %rok1656, %mok1656
  call void @check(i1 %ok1656, ptr @sub_value_read_i32_name)
  store i32 1, ptr @cell_i32
  %r1657 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 1)
  %m1657 = load i32, ptr @cell_i32
  %rok1657 = icmp eq i32 %r1657, -1
  %mok1657 = icmp eq i32 %m1657, 0
  %ok1657 = and i1 %rok1657, %mok1657
  call void @check(i1 %ok1657, ptr @sub_value_read_i32_name)
  store i32 1, ptr @cell_i32
  %r1658 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -1)
  %m1658 = load i32, ptr @cell_i32
  %rok1658 = icmp eq i32 %r1658, 2
  %mok1658 = icmp eq i32 %m1658, 2
  %ok1658 = and i1 %rok1658, %mok1658
  call void @check(i1 %ok1658, ptr @sub_value_read_i32_name)
  store i32 1, ptr @cell_i32
  %r1659 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -2147483648)
  %m1659 = load i32, ptr @cell_i32
  %rok1659 = icmp eq i32 %r1659, -2147483647
  %mok1659 = icmp eq i32 %m1659, -2147483647
  %ok1659 = and i1 %rok1659, %mok1659
  call void @check(i1 %ok1659, ptr @sub_value_read_i32_name)
  store i32 1, ptr @cell_i32
  %r1660 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 252645135)
  %m1660 = load i32, ptr @cell_i32
  %rok1660 = icmp eq i32 %r1660, -252645134
  %mok1660 = icmp eq i32 %m1660, -252645134
  %ok1660 = and i1 %rok1660, %mok1660
  call void @check(i1 %ok1660, ptr @sub_value_read_i32_name)
  store i32 -1, ptr @cell_i32
  %r1661 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 0)
  %m1661 = load i32, ptr @cell_i32
  %rok1661 = icmp eq i32 %r1661, -1
  %mok1661 = icmp eq i32 %m1661, -1
  %ok1661 = and i1 %rok1661, %mok1661
  call void @check(i1 %ok1661, ptr @sub_value_read_i32_name)
  store i32 -1, ptr @cell_i32
  %r1662 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 1)
  %m1662 = load i32, ptr @cell_i32
  %rok1662 = icmp eq i32 %r1662, -2
  %mok1662 = icmp eq i32 %m1662, -2
  %ok1662 = and i1 %rok1662, %mok1662
  call void @check(i1 %ok1662, ptr @sub_value_read_i32_name)
  store i32 -1, ptr @cell_i32
  %r1663 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -1)
  %m1663 = load i32, ptr @cell_i32
  %rok1663 = icmp eq i32 %r1663, -1
  %mok1663 = icmp eq i32 %m1663, 0
  %ok1663 = and i1 %rok1663, %mok1663
  call void @check(i1 %ok1663, ptr @sub_value_read_i32_name)
  store i32 -1, ptr @cell_i32
  %r1664 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -2147483648)
  %m1664 = load i32, ptr @cell_i32
  %rok1664 = icmp eq i32 %r1664, 2147483647
  %mok1664 = icmp eq i32 %m1664, 2147483647
  %ok1664 = and i1 %rok1664, %mok1664
  call void @check(i1 %ok1664, ptr @sub_value_read_i32_name)
  store i32 -1, ptr @cell_i32
  %r1665 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 252645135)
  %m1665 = load i32, ptr @cell_i32
  %rok1665 = icmp eq i32 %r1665, -252645136
  %mok1665 = icmp eq i32 %m1665, -252645136
  %ok1665 = and i1 %rok1665, %mok1665
  call void @check(i1 %ok1665, ptr @sub_value_read_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1666 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 0)
  %m1666 = load i32, ptr @cell_i32
  %rok1666 = icmp eq i32 %r1666, -2147483648
  %mok1666 = icmp eq i32 %m1666, -2147483648
  %ok1666 = and i1 %rok1666, %mok1666
  call void @check(i1 %ok1666, ptr @sub_value_read_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1667 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 1)
  %m1667 = load i32, ptr @cell_i32
  %rok1667 = icmp eq i32 %r1667, 2147483647
  %mok1667 = icmp eq i32 %m1667, 2147483647
  %ok1667 = and i1 %rok1667, %mok1667
  call void @check(i1 %ok1667, ptr @sub_value_read_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1668 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -1)
  %m1668 = load i32, ptr @cell_i32
  %rok1668 = icmp eq i32 %r1668, -2147483647
  %mok1668 = icmp eq i32 %m1668, -2147483647
  %ok1668 = and i1 %rok1668, %mok1668
  call void @check(i1 %ok1668, ptr @sub_value_read_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1669 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -2147483648)
  %m1669 = load i32, ptr @cell_i32
  %rok1669 = icmp eq i32 %r1669, -1
  %mok1669 = icmp eq i32 %m1669, 0
  %ok1669 = and i1 %rok1669, %mok1669
  call void @check(i1 %ok1669, ptr @sub_value_read_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1670 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 252645135)
  %m1670 = load i32, ptr @cell_i32
  %rok1670 = icmp eq i32 %r1670, 1894838513
  %mok1670 = icmp eq i32 %m1670, 1894838513
  %ok1670 = and i1 %rok1670, %mok1670
  call void @check(i1 %ok1670, ptr @sub_value_read_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1671 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 0)
  %m1671 = load i32, ptr @cell_i32
  %rok1671 = icmp eq i32 %r1671, 2147483647
  %mok1671 = icmp eq i32 %m1671, 2147483647
  %ok1671 = and i1 %rok1671, %mok1671
  call void @check(i1 %ok1671, ptr @sub_value_read_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1672 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 1)
  %m1672 = load i32, ptr @cell_i32
  %rok1672 = icmp eq i32 %r1672, 2147483646
  %mok1672 = icmp eq i32 %m1672, 2147483646
  %ok1672 = and i1 %rok1672, %mok1672
  call void @check(i1 %ok1672, ptr @sub_value_read_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1673 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -1)
  %m1673 = load i32, ptr @cell_i32
  %rok1673 = icmp eq i32 %r1673, -2147483648
  %mok1673 = icmp eq i32 %m1673, -2147483648
  %ok1673 = and i1 %rok1673, %mok1673
  call void @check(i1 %ok1673, ptr @sub_value_read_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1674 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -2147483648)
  %m1674 = load i32, ptr @cell_i32
  %rok1674 = icmp eq i32 %r1674, -1
  %mok1674 = icmp eq i32 %m1674, -1
  %ok1674 = and i1 %rok1674, %mok1674
  call void @check(i1 %ok1674, ptr @sub_value_read_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1675 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 252645135)
  %m1675 = load i32, ptr @cell_i32
  %rok1675 = icmp eq i32 %r1675, 1894838512
  %mok1675 = icmp eq i32 %m1675, 1894838512
  %ok1675 = and i1 %rok1675, %mok1675
  call void @check(i1 %ok1675, ptr @sub_value_read_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1676 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 0)
  %m1676 = load i32, ptr @cell_i32
  %rok1676 = icmp eq i32 %r1676, 1515870810
  %mok1676 = icmp eq i32 %m1676, 1515870810
  %ok1676 = and i1 %rok1676, %mok1676
  call void @check(i1 %ok1676, ptr @sub_value_read_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1677 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 1)
  %m1677 = load i32, ptr @cell_i32
  %rok1677 = icmp eq i32 %r1677, 1515870809
  %mok1677 = icmp eq i32 %m1677, 1515870809
  %ok1677 = and i1 %rok1677, %mok1677
  call void @check(i1 %ok1677, ptr @sub_value_read_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1678 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -1)
  %m1678 = load i32, ptr @cell_i32
  %rok1678 = icmp eq i32 %r1678, 1515870811
  %mok1678 = icmp eq i32 %m1678, 1515870811
  %ok1678 = and i1 %rok1678, %mok1678
  call void @check(i1 %ok1678, ptr @sub_value_read_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1679 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 -2147483648)
  %m1679 = load i32, ptr @cell_i32
  %rok1679 = icmp eq i32 %r1679, -631612838
  %mok1679 = icmp eq i32 %m1679, -631612838
  %ok1679 = and i1 %rok1679, %mok1679
  call void @check(i1 %ok1679, ptr @sub_value_read_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1680 = call i32 @sub_value_read_i32(ptr @cell_i32, i32 252645135)
  %m1680 = load i32, ptr @cell_i32
  %rok1680 = icmp eq i32 %r1680, 1263225675
  %mok1680 = icmp eq i32 %m1680, 1263225675
  %ok1680 = and i1 %rok1680, %mok1680
  call void @check(i1 %ok1680, ptr @sub_value_read_i32_name)
  store i32 0, ptr @cell_i32
  %r1681 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 0)
  %m1681 = load i32, ptr @cell_i32
  %rok1681 = icmp eq i1 %r1681, false
  %mok1681 = icmp eq i32 %m1681, 0
  %ok1681 = and i1 %rok1681, %mok1681
  call void @check(i1 %ok1681, ptr @and_old_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r1682 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 1)
  %m1682 = load i32, ptr @cell_i32
  %rok1682 = icmp eq i1 %r1682, true
  %mok1682 = icmp eq i32 %m1682, 0
  %ok1682 = and i1 %rok1682, %mok1682
  call void @check(i1 %ok1682, ptr @and_old_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r1683 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1683 = load i32, ptr @cell_i32
  %rok1683 = icmp eq i1 %r1683, true
  %mok1683 = icmp eq i32 %m1683, 0
  %ok1683 = and i1 %rok1683, %mok1683
  call void @check(i1 %ok1683, ptr @and_old_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r1684 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1684 = load i32, ptr @cell_i32
  %rok1684 = icmp eq i1 %r1684, true
  %mok1684 = icmp eq i32 %m1684, 0
  %ok1684 = and i1 %rok1684, %mok1684
  call void @check(i1 %ok1684, ptr @and_old_ne_i32_name)
  store i32 0, ptr @cell_i32
  %r1685 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1685 = load i32, ptr @cell_i32
  %rok1685 = icmp eq i1 %r1685, true
  %mok1685 = icmp eq i32 %m1685, 0
  %ok1685 = and i1 %rok1685, %mok1685
  call void @check(i1 %ok1685, ptr @and_old_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r1686 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 0)
  %m1686 = load i32, ptr @cell_i32
  %rok1686 = icmp eq i1 %r1686, true
  %mok1686 = icmp eq i32 %m1686, 0
  %ok1686 = and i1 %rok1686, %mok1686
  call void @check(i1 %ok1686, ptr @and_old_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r1687 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 1)
  %m1687 = load i32, ptr @cell_i32
  %rok1687 = icmp eq i1 %r1687, false
  %mok1687 = icmp eq i32 %m1687, 1
  %ok1687 = and i1 %rok1687, %mok1687
  call void @check(i1 %ok1687, ptr @and_old_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r1688 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1688 = load i32, ptr @cell_i32
  %rok1688 = icmp eq i1 %r1688, true
  %mok1688 = icmp eq i32 %m1688, 1
  %ok1688 = and i1 %rok1688, %mok1688
  call void @check(i1 %ok1688, ptr @and_old_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r1689 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1689 = load i32, ptr @cell_i32
  %rok1689 = icmp eq i1 %r1689, true
  %mok1689 = icmp eq i32 %m1689, 0
  %ok1689 = and i1 %rok1689, %mok1689
  call void @check(i1 %ok1689, ptr @and_old_ne_i32_name)
  store i32 1, ptr @cell_i32
  %r1690 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1690 = load i32, ptr @cell_i32
  %rok1690 = icmp eq i1 %r1690, true
  %mok1690 = icmp eq i32 %m1690, 1
  %ok1690 = and i1 %rok1690, %mok1690
  call void @check(i1 %ok1690, ptr @and_old_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r1691 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 0)
  %m1691 = load i32, ptr @cell_i32
  %rok1691 = icmp eq i1 %r1691, true
  %mok1691 = icmp eq i32 %m1691, 0
  %ok1691 = and i1 %rok1691, %mok1691
  call void @check(i1 %ok1691, ptr @and_old_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r1692 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 1)
  %m1692 = load i32, ptr @cell_i32
  %rok1692 = icmp eq i1 %r1692, true
  %mok1692 = icmp eq i32 %m1692, 1
  %ok1692 = and i1 %rok1692, %mok1692
  call void @check(i1 %ok1692, ptr @and_old_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r1693 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1693 = load i32, ptr @cell_i32
  %rok1693 = icmp eq i1 %r1693, false
  %mok1693 = icmp eq i32 %m1693, -1
  %ok1693 = and i1 %rok1693, %mok1693
  call void @check(i1 %ok1693, ptr @and_old_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r1694 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1694 = load i32, ptr @cell_i32
  %rok1694 = icmp eq i1 %r1694, true
  %mok1694 = icmp eq i32 %m1694, -2147483648
  %ok1694 = and i1 %rok1694, %mok1694
  call void @check(i1 %ok1694, ptr @and_old_ne_i32_name)
  store i32 -1, ptr @cell_i32
  %r1695 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1695 = load i32, ptr @cell_i32
  %rok1695 = icmp eq i1 %r1695, true
  %mok1695 = icmp eq i32 %m1695, 252645135
  %ok1695 = and i1 %rok1695, %mok1695
  call void @check(i1 %ok1695, ptr @and_old_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1696 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 0)
  %m1696 = load i32, ptr @cell_i32
  %rok1696 = icmp eq i1 %r1696, true
  %mok1696 = icmp eq i32 %m1696, 0
  %ok1696 = and i1 %rok1696, %mok1696
  call void @check(i1 %ok1696, ptr @and_old_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1697 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 1)
  %m1697 = load i32, ptr @cell_i32
  %rok1697 = icmp eq i1 %r1697, true
  %mok1697 = icmp eq i32 %m1697, 0
  %ok1697 = and i1 %rok1697, %mok1697
  call void @check(i1 %ok1697, ptr @and_old_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1698 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1698 = load i32, ptr @cell_i32
  %rok1698 = icmp eq i1 %r1698, true
  %mok1698 = icmp eq i32 %m1698, -2147483648
  %ok1698 = and i1 %rok1698, %mok1698
  call void @check(i1 %ok1698, ptr @and_old_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1699 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1699 = load i32, ptr @cell_i32
  %rok1699 = icmp eq i1 %r1699, false
  %mok1699 = icmp eq i32 %m1699, -2147483648
  %ok1699 = and i1 %rok1699, %mok1699
  call void @check(i1 %ok1699, ptr @and_old_ne_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r1700 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1700 = load i32, ptr @cell_i32
  %rok1700 = icmp eq i1 %r1700, true
  %mok1700 = icmp eq i32 %m1700, 0
  %ok1700 = and i1 %rok1700, %mok1700
  call void @check(i1 %ok1700, ptr @and_old_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1701 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 0)
  %m1701 = load i32, ptr @cell_i32
  %rok1701 = icmp eq i1 %r1701, true
  %mok1701 = icmp eq i32 %m1701, 0
  %ok1701 = and i1 %rok1701, %mok1701
  call void @check(i1 %ok1701, ptr @and_old_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1702 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 1)
  %m1702 = load i32, ptr @cell_i32
  %rok1702 = icmp eq i1 %r1702, true
  %mok1702 = icmp eq i32 %m1702, 1
  %ok1702 = and i1 %rok1702, %mok1702
  call void @check(i1 %ok1702, ptr @and_old_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1703 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1703 = load i32, ptr @cell_i32
  %rok1703 = icmp eq i1 %r1703, true
  %mok1703 = icmp eq i32 %m1703, 2147483647
  %ok1703 = and i1 %rok1703, %mok1703
  call void @check(i1 %ok1703, ptr @and_old_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1704 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1704 = load i32, ptr @cell_i32
  %rok1704 = icmp eq i1 %r1704, true
  %mok1704 = icmp eq i32 %m1704, 0
  %ok1704 = and i1 %rok1704, %mok1704
  call void @check(i1 %ok1704, ptr @and_old_ne_i32_name)
  store i32 2147483647, ptr @cell_i32
  %r1705 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1705 = load i32, ptr @cell_i32
  %rok1705 = icmp eq i1 %r1705, true
  %mok1705 = icmp eq i32 %m1705, 252645135
  %ok1705 = and i1 %rok1705, %mok1705
  call void @check(i1 %ok1705, ptr @and_old_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1706 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 0)
  %m1706 = load i32, ptr @cell_i32
  %rok1706 = icmp eq i1 %r1706, true
  %mok1706 = icmp eq i32 %m1706, 0
  %ok1706 = and i1 %rok1706, %mok1706
  call void @check(i1 %ok1706, ptr @and_old_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1707 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 1)
  %m1707 = load i32, ptr @cell_i32
  %rok1707 = icmp eq i1 %r1707, true
  %mok1707 = icmp eq i32 %m1707, 0
  %ok1707 = and i1 %rok1707, %mok1707
  call void @check(i1 %ok1707, ptr @and_old_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1708 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -1)
  %m1708 = load i32, ptr @cell_i32
  %rok1708 = icmp eq i1 %r1708, true
  %mok1708 = icmp eq i32 %m1708, 1515870810
  %ok1708 = and i1 %rok1708, %mok1708
  call void @check(i1 %ok1708, ptr @and_old_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1709 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 -2147483648)
  %m1709 = load i32, ptr @cell_i32
  %rok1709 = icmp eq i1 %r1709, true
  %mok1709 = icmp eq i32 %m1709, 0
  %ok1709 = and i1 %rok1709, %mok1709
  call void @check(i1 %ok1709, ptr @and_old_ne_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r1710 = call i1 @and_old_ne_i32(ptr @cell_i32, i32 252645135)
  %m1710 = load i32, ptr @cell_i32
  %rok1710 = icmp eq i1 %r1710, true
  %mok1710 = icmp eq i32 %m1710, 168430090
  %ok1710 = and i1 %rok1710, %mok1710
  call void @check(i1 %ok1710, ptr @and_old_ne_i32_name)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
