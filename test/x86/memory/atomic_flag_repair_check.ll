; Execution checker for atomic_flag_repair.ll: each function on a few
; values of memory and operand, each way through, against results
; computed beforehand. A failed case prints the function's name; main
; returns the failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@seen = global i32 0
@calls = internal global i32 0
declare i32 @puts(ptr)

; Changes the flags, as any call may.
define void @clobber() {
  %n = load i32, ptr @calls
  %next = add i32 %n, 1
  store i32 %next, ptr @calls
  ret void
}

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
declare i32 @sub_eq_call(ptr, i32, i1)
@sub_eq_call_name = private constant [12 x i8] c"sub_eq_call\00"
@sub_eq_call_cell = internal global i32 0, align 8
declare i32 @sub_eq_join(ptr, i32, i1)
@sub_eq_join_name = private constant [12 x i8] c"sub_eq_join\00"
@sub_eq_join_cell = internal global i32 0, align 8
declare i32 @sub_eq_twice(ptr, i32, i1)
@sub_eq_twice_name = private constant [13 x i8] c"sub_eq_twice\00"
@sub_eq_twice_cell = internal global i32 0, align 8
declare i32 @add_slt_call(ptr, i64, i1)
@add_slt_call_name = private constant [13 x i8] c"add_slt_call\00"
@add_slt_call_cell = internal global i64 0, align 8
declare i32 @add_slt_join(ptr, i64, i1)
@add_slt_join_name = private constant [13 x i8] c"add_slt_join\00"
@add_slt_join_cell = internal global i64 0, align 8
declare i32 @add_slt_byte(ptr, i64, i1)
@add_slt_byte_name = private constant [13 x i8] c"add_slt_byte\00"
@add_slt_byte_cell = internal global i64 0, align 8
declare i32 @sub_ult_call(ptr, i32, i1)
@sub_ult_call_name = private constant [13 x i8] c"sub_ult_call\00"
@sub_ult_call_cell = internal global i32 0, align 8
declare i32 @sub_ult_join(ptr, i32, i1)
@sub_ult_join_name = private constant [13 x i8] c"sub_ult_join\00"
@sub_ult_join_cell = internal global i32 0, align 8
declare i32 @sub_ugt_call(ptr, i16, i1)
@sub_ugt_call_name = private constant [13 x i8] c"sub_ugt_call\00"
@sub_ugt_call_cell = internal global i16 0, align 8
declare i32 @sub_ugt_join(ptr, i16, i1)
@sub_ugt_join_name = private constant [13 x i8] c"sub_ugt_join\00"
@sub_ugt_join_cell = internal global i16 0, align 8
declare i32 @sub_ugt_twice(ptr, i16, i1)
@sub_ugt_twice_name = private constant [14 x i8] c"sub_ugt_twice\00"
@sub_ugt_twice_cell = internal global i16 0, align 8
declare i32 @sub_slt_call(ptr, i32, i1)
@sub_slt_call_name = private constant [13 x i8] c"sub_slt_call\00"
@sub_slt_call_cell = internal global i32 0, align 8
declare i32 @sub_slt_join(ptr, i32, i1)
@sub_slt_join_name = private constant [13 x i8] c"sub_slt_join\00"
@sub_slt_join_cell = internal global i32 0, align 8
declare i32 @sub_slt_byte(ptr, i32, i1)
@sub_slt_byte_name = private constant [13 x i8] c"sub_slt_byte\00"
@sub_slt_byte_cell = internal global i32 0, align 8
declare i32 @sub_sgt_call(ptr, i8, i1)
@sub_sgt_call_name = private constant [13 x i8] c"sub_sgt_call\00"
@sub_sgt_call_cell = internal global i8 0, align 8
declare i32 @sub_sgt_join(ptr, i8, i1)
@sub_sgt_join_name = private constant [13 x i8] c"sub_sgt_join\00"
@sub_sgt_join_cell = internal global i8 0, align 8
declare i32 @or_bit_call(ptr, i32, i1)
@or_bit_call_name = private constant [12 x i8] c"or_bit_call\00"
@or_bit_call_cell = internal global i32 0, align 8
declare i32 @or_bit_join(ptr, i32, i1)
@or_bit_join_name = private constant [12 x i8] c"or_bit_join\00"
@or_bit_join_cell = internal global i32 0, align 8
declare i32 @or_bit_twice(ptr, i32, i1)
@or_bit_twice_name = private constant [13 x i8] c"or_bit_twice\00"
@or_bit_twice_cell = internal global i32 0, align 8
declare i32 @add_cc_o_call(ptr, i32, i1)
@add_cc_o_call_name = private constant [14 x i8] c"add_cc_o_call\00"
@add_cc_o_call_cell = internal global i32 0, align 8
declare i32 @add_cc_o_join(ptr, i32, i1)
@add_cc_o_join_name = private constant [14 x i8] c"add_cc_o_join\00"
@add_cc_o_join_cell = internal global i32 0, align 8
declare i32 @add_cc_o_byte(ptr, i32, i1)
@add_cc_o_byte_name = private constant [14 x i8] c"add_cc_o_byte\00"
@add_cc_o_byte_cell = internal global i32 0, align 8
declare i32 @sub_cc_p_call(ptr, i64, i1)
@sub_cc_p_call_name = private constant [14 x i8] c"sub_cc_p_call\00"
@sub_cc_p_call_cell = internal global i64 0, align 8
declare i32 @sub_cc_p_join(ptr, i64, i1)
@sub_cc_p_join_name = private constant [14 x i8] c"sub_cc_p_join\00"
@sub_cc_p_join_cell = internal global i64 0, align 8
declare i32 @and_cc_e_call(ptr, i16, i1)
@and_cc_e_call_name = private constant [14 x i8] c"and_cc_e_call\00"
@and_cc_e_call_cell = internal global i16 0, align 8
declare i32 @and_cc_e_join(ptr, i16, i1)
@and_cc_e_join_name = private constant [14 x i8] c"and_cc_e_join\00"
@and_cc_e_join_cell = internal global i16 0, align 8
declare i32 @and_cc_e_twice(ptr, i16, i1)
@and_cc_e_twice_name = private constant [15 x i8] c"and_cc_e_twice\00"
@and_cc_e_twice_cell = internal global i16 0, align 8
declare i32 @or_cc_ns_call(ptr, i8, i1)
@or_cc_ns_call_name = private constant [14 x i8] c"or_cc_ns_call\00"
@or_cc_ns_call_cell = internal global i8 0, align 8
declare i32 @or_cc_ns_join(ptr, i8, i1)
@or_cc_ns_join_name = private constant [14 x i8] c"or_cc_ns_join\00"
@or_cc_ns_join_cell = internal global i8 0, align 8
declare i32 @or_cc_ns_byte(ptr, i8, i1)
@or_cc_ns_byte_name = private constant [14 x i8] c"or_cc_ns_byte\00"
@or_cc_ns_byte_cell = internal global i8 0, align 8
declare i32 @xor_cc_le_call(ptr, i32, i1)
@xor_cc_le_call_name = private constant [15 x i8] c"xor_cc_le_call\00"
@xor_cc_le_call_cell = internal global i32 0, align 8
declare i32 @xor_cc_le_join(ptr, i32, i1)
@xor_cc_le_join_name = private constant [15 x i8] c"xor_cc_le_join\00"
@xor_cc_le_join_cell = internal global i32 0, align 8
declare i32 @bts_rm_call(ptr, i64, i1)
@bts_rm_call_name = private constant [12 x i8] c"bts_rm_call\00"
@bts_rm_call_cell = internal global i64 0, align 8
declare i32 @bts_rm_join(ptr, i64, i1)
@bts_rm_join_name = private constant [12 x i8] c"bts_rm_join\00"
@bts_rm_join_cell = internal global i64 0, align 8
declare i32 @bts_rm_twice(ptr, i64, i1)
@bts_rm_twice_name = private constant [13 x i8] c"bts_rm_twice\00"
@bts_rm_twice_cell = internal global i64 0, align 8
declare i32 @btr_rm_call(ptr, i32, i1)
@btr_rm_call_name = private constant [12 x i8] c"btr_rm_call\00"
@btr_rm_call_cell = internal global i32 0, align 8
declare i32 @btr_rm_join(ptr, i32, i1)
@btr_rm_join_name = private constant [12 x i8] c"btr_rm_join\00"
@btr_rm_join_cell = internal global i32 0, align 8
declare i32 @btr_rm_byte(ptr, i32, i1)
@btr_rm_byte_name = private constant [12 x i8] c"btr_rm_byte\00"
@btr_rm_byte_cell = internal global i32 0, align 8
declare i32 @btc_imm_call(ptr, i16, i1)
@btc_imm_call_name = private constant [13 x i8] c"btc_imm_call\00"
@btc_imm_call_cell = internal global i16 0, align 8
declare i32 @btc_imm_join(ptr, i16, i1)
@btc_imm_join_name = private constant [13 x i8] c"btc_imm_join\00"
@btc_imm_join_cell = internal global i16 0, align 8

define i32 @main() {
  store i32 0, ptr @sub_eq_call_cell
  %r1 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok1 = icmp eq i32 %r1, 20
  %m1 = load i32, ptr @sub_eq_call_cell
  %mok1 = icmp eq i32 %m1, -1
  %ok1 = and i1 %rok1, %mok1
  call void @check(i1 %ok1, ptr @sub_eq_call_name)
  store i32 0, ptr @sub_eq_call_cell
  %r2 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok2 = icmp eq i32 %r2, 20
  %m2 = load i32, ptr @sub_eq_call_cell
  %mok2 = icmp eq i32 %m2, -1
  %ok2 = and i1 %rok2, %mok2
  call void @check(i1 %ok2, ptr @sub_eq_call_name)
  store i32 0, ptr @sub_eq_call_cell
  %r3 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok3 = icmp eq i32 %r3, 20
  %m3 = load i32, ptr @sub_eq_call_cell
  %mok3 = icmp eq i32 %m3, -1
  %ok3 = and i1 %rok3, %mok3
  call void @check(i1 %ok3, ptr @sub_eq_call_name)
  store i32 0, ptr @sub_eq_call_cell
  %r4 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok4 = icmp eq i32 %r4, 20
  %m4 = load i32, ptr @sub_eq_call_cell
  %mok4 = icmp eq i32 %m4, -1
  %ok4 = and i1 %rok4, %mok4
  call void @check(i1 %ok4, ptr @sub_eq_call_name)
  store i32 0, ptr @sub_eq_call_cell
  %r5 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok5 = icmp eq i32 %r5, 20
  %m5 = load i32, ptr @sub_eq_call_cell
  %mok5 = icmp eq i32 %m5, -1
  %ok5 = and i1 %rok5, %mok5
  call void @check(i1 %ok5, ptr @sub_eq_call_name)
  store i32 0, ptr @sub_eq_call_cell
  %r6 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok6 = icmp eq i32 %r6, 20
  %m6 = load i32, ptr @sub_eq_call_cell
  %mok6 = icmp eq i32 %m6, -1
  %ok6 = and i1 %rok6, %mok6
  call void @check(i1 %ok6, ptr @sub_eq_call_name)
  store i32 1, ptr @sub_eq_call_cell
  %r7 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok7 = icmp eq i32 %r7, 10
  %m7 = load i32, ptr @sub_eq_call_cell
  %mok7 = icmp eq i32 %m7, 0
  %ok7 = and i1 %rok7, %mok7
  call void @check(i1 %ok7, ptr @sub_eq_call_name)
  store i32 1, ptr @sub_eq_call_cell
  %r8 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok8 = icmp eq i32 %r8, 10
  %m8 = load i32, ptr @sub_eq_call_cell
  %mok8 = icmp eq i32 %m8, 0
  %ok8 = and i1 %rok8, %mok8
  call void @check(i1 %ok8, ptr @sub_eq_call_name)
  store i32 1, ptr @sub_eq_call_cell
  %r9 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok9 = icmp eq i32 %r9, 10
  %m9 = load i32, ptr @sub_eq_call_cell
  %mok9 = icmp eq i32 %m9, 0
  %ok9 = and i1 %rok9, %mok9
  call void @check(i1 %ok9, ptr @sub_eq_call_name)
  store i32 1, ptr @sub_eq_call_cell
  %r10 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok10 = icmp eq i32 %r10, 10
  %m10 = load i32, ptr @sub_eq_call_cell
  %mok10 = icmp eq i32 %m10, 0
  %ok10 = and i1 %rok10, %mok10
  call void @check(i1 %ok10, ptr @sub_eq_call_name)
  store i32 1, ptr @sub_eq_call_cell
  %r11 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok11 = icmp eq i32 %r11, 10
  %m11 = load i32, ptr @sub_eq_call_cell
  %mok11 = icmp eq i32 %m11, 0
  %ok11 = and i1 %rok11, %mok11
  call void @check(i1 %ok11, ptr @sub_eq_call_name)
  store i32 1, ptr @sub_eq_call_cell
  %r12 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok12 = icmp eq i32 %r12, 10
  %m12 = load i32, ptr @sub_eq_call_cell
  %mok12 = icmp eq i32 %m12, 0
  %ok12 = and i1 %rok12, %mok12
  call void @check(i1 %ok12, ptr @sub_eq_call_name)
  store i32 2, ptr @sub_eq_call_cell
  %r13 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok13 = icmp eq i32 %r13, 20
  %m13 = load i32, ptr @sub_eq_call_cell
  %mok13 = icmp eq i32 %m13, 1
  %ok13 = and i1 %rok13, %mok13
  call void @check(i1 %ok13, ptr @sub_eq_call_name)
  store i32 2, ptr @sub_eq_call_cell
  %r14 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok14 = icmp eq i32 %r14, 20
  %m14 = load i32, ptr @sub_eq_call_cell
  %mok14 = icmp eq i32 %m14, 1
  %ok14 = and i1 %rok14, %mok14
  call void @check(i1 %ok14, ptr @sub_eq_call_name)
  store i32 2, ptr @sub_eq_call_cell
  %r15 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok15 = icmp eq i32 %r15, 20
  %m15 = load i32, ptr @sub_eq_call_cell
  %mok15 = icmp eq i32 %m15, 1
  %ok15 = and i1 %rok15, %mok15
  call void @check(i1 %ok15, ptr @sub_eq_call_name)
  store i32 2, ptr @sub_eq_call_cell
  %r16 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok16 = icmp eq i32 %r16, 20
  %m16 = load i32, ptr @sub_eq_call_cell
  %mok16 = icmp eq i32 %m16, 1
  %ok16 = and i1 %rok16, %mok16
  call void @check(i1 %ok16, ptr @sub_eq_call_name)
  store i32 2, ptr @sub_eq_call_cell
  %r17 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok17 = icmp eq i32 %r17, 20
  %m17 = load i32, ptr @sub_eq_call_cell
  %mok17 = icmp eq i32 %m17, 1
  %ok17 = and i1 %rok17, %mok17
  call void @check(i1 %ok17, ptr @sub_eq_call_name)
  store i32 2, ptr @sub_eq_call_cell
  %r18 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok18 = icmp eq i32 %r18, 20
  %m18 = load i32, ptr @sub_eq_call_cell
  %mok18 = icmp eq i32 %m18, 1
  %ok18 = and i1 %rok18, %mok18
  call void @check(i1 %ok18, ptr @sub_eq_call_name)
  store i32 5, ptr @sub_eq_call_cell
  %r19 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok19 = icmp eq i32 %r19, 20
  %m19 = load i32, ptr @sub_eq_call_cell
  %mok19 = icmp eq i32 %m19, 4
  %ok19 = and i1 %rok19, %mok19
  call void @check(i1 %ok19, ptr @sub_eq_call_name)
  store i32 5, ptr @sub_eq_call_cell
  %r20 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok20 = icmp eq i32 %r20, 20
  %m20 = load i32, ptr @sub_eq_call_cell
  %mok20 = icmp eq i32 %m20, 4
  %ok20 = and i1 %rok20, %mok20
  call void @check(i1 %ok20, ptr @sub_eq_call_name)
  store i32 5, ptr @sub_eq_call_cell
  %r21 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok21 = icmp eq i32 %r21, 20
  %m21 = load i32, ptr @sub_eq_call_cell
  %mok21 = icmp eq i32 %m21, 4
  %ok21 = and i1 %rok21, %mok21
  call void @check(i1 %ok21, ptr @sub_eq_call_name)
  store i32 5, ptr @sub_eq_call_cell
  %r22 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok22 = icmp eq i32 %r22, 20
  %m22 = load i32, ptr @sub_eq_call_cell
  %mok22 = icmp eq i32 %m22, 4
  %ok22 = and i1 %rok22, %mok22
  call void @check(i1 %ok22, ptr @sub_eq_call_name)
  store i32 5, ptr @sub_eq_call_cell
  %r23 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok23 = icmp eq i32 %r23, 20
  %m23 = load i32, ptr @sub_eq_call_cell
  %mok23 = icmp eq i32 %m23, 4
  %ok23 = and i1 %rok23, %mok23
  call void @check(i1 %ok23, ptr @sub_eq_call_name)
  store i32 5, ptr @sub_eq_call_cell
  %r24 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok24 = icmp eq i32 %r24, 20
  %m24 = load i32, ptr @sub_eq_call_cell
  %mok24 = icmp eq i32 %m24, 4
  %ok24 = and i1 %rok24, %mok24
  call void @check(i1 %ok24, ptr @sub_eq_call_name)
  store i32 32, ptr @sub_eq_call_cell
  %r25 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok25 = icmp eq i32 %r25, 20
  %m25 = load i32, ptr @sub_eq_call_cell
  %mok25 = icmp eq i32 %m25, 31
  %ok25 = and i1 %rok25, %mok25
  call void @check(i1 %ok25, ptr @sub_eq_call_name)
  store i32 32, ptr @sub_eq_call_cell
  %r26 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok26 = icmp eq i32 %r26, 20
  %m26 = load i32, ptr @sub_eq_call_cell
  %mok26 = icmp eq i32 %m26, 31
  %ok26 = and i1 %rok26, %mok26
  call void @check(i1 %ok26, ptr @sub_eq_call_name)
  store i32 32, ptr @sub_eq_call_cell
  %r27 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok27 = icmp eq i32 %r27, 20
  %m27 = load i32, ptr @sub_eq_call_cell
  %mok27 = icmp eq i32 %m27, 31
  %ok27 = and i1 %rok27, %mok27
  call void @check(i1 %ok27, ptr @sub_eq_call_name)
  store i32 32, ptr @sub_eq_call_cell
  %r28 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok28 = icmp eq i32 %r28, 20
  %m28 = load i32, ptr @sub_eq_call_cell
  %mok28 = icmp eq i32 %m28, 31
  %ok28 = and i1 %rok28, %mok28
  call void @check(i1 %ok28, ptr @sub_eq_call_name)
  store i32 32, ptr @sub_eq_call_cell
  %r29 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok29 = icmp eq i32 %r29, 20
  %m29 = load i32, ptr @sub_eq_call_cell
  %mok29 = icmp eq i32 %m29, 31
  %ok29 = and i1 %rok29, %mok29
  call void @check(i1 %ok29, ptr @sub_eq_call_name)
  store i32 32, ptr @sub_eq_call_cell
  %r30 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok30 = icmp eq i32 %r30, 20
  %m30 = load i32, ptr @sub_eq_call_cell
  %mok30 = icmp eq i32 %m30, 31
  %ok30 = and i1 %rok30, %mok30
  call void @check(i1 %ok30, ptr @sub_eq_call_name)
  store i32 35, ptr @sub_eq_call_cell
  %r31 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok31 = icmp eq i32 %r31, 20
  %m31 = load i32, ptr @sub_eq_call_cell
  %mok31 = icmp eq i32 %m31, 34
  %ok31 = and i1 %rok31, %mok31
  call void @check(i1 %ok31, ptr @sub_eq_call_name)
  store i32 35, ptr @sub_eq_call_cell
  %r32 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok32 = icmp eq i32 %r32, 20
  %m32 = load i32, ptr @sub_eq_call_cell
  %mok32 = icmp eq i32 %m32, 34
  %ok32 = and i1 %rok32, %mok32
  call void @check(i1 %ok32, ptr @sub_eq_call_name)
  store i32 35, ptr @sub_eq_call_cell
  %r33 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok33 = icmp eq i32 %r33, 20
  %m33 = load i32, ptr @sub_eq_call_cell
  %mok33 = icmp eq i32 %m33, 34
  %ok33 = and i1 %rok33, %mok33
  call void @check(i1 %ok33, ptr @sub_eq_call_name)
  store i32 35, ptr @sub_eq_call_cell
  %r34 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok34 = icmp eq i32 %r34, 20
  %m34 = load i32, ptr @sub_eq_call_cell
  %mok34 = icmp eq i32 %m34, 34
  %ok34 = and i1 %rok34, %mok34
  call void @check(i1 %ok34, ptr @sub_eq_call_name)
  store i32 35, ptr @sub_eq_call_cell
  %r35 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok35 = icmp eq i32 %r35, 20
  %m35 = load i32, ptr @sub_eq_call_cell
  %mok35 = icmp eq i32 %m35, 34
  %ok35 = and i1 %rok35, %mok35
  call void @check(i1 %ok35, ptr @sub_eq_call_name)
  store i32 35, ptr @sub_eq_call_cell
  %r36 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok36 = icmp eq i32 %r36, 20
  %m36 = load i32, ptr @sub_eq_call_cell
  %mok36 = icmp eq i32 %m36, 34
  %ok36 = and i1 %rok36, %mok36
  call void @check(i1 %ok36, ptr @sub_eq_call_name)
  store i32 512, ptr @sub_eq_call_cell
  %r37 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok37 = icmp eq i32 %r37, 20
  %m37 = load i32, ptr @sub_eq_call_cell
  %mok37 = icmp eq i32 %m37, 511
  %ok37 = and i1 %rok37, %mok37
  call void @check(i1 %ok37, ptr @sub_eq_call_name)
  store i32 512, ptr @sub_eq_call_cell
  %r38 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok38 = icmp eq i32 %r38, 20
  %m38 = load i32, ptr @sub_eq_call_cell
  %mok38 = icmp eq i32 %m38, 511
  %ok38 = and i1 %rok38, %mok38
  call void @check(i1 %ok38, ptr @sub_eq_call_name)
  store i32 512, ptr @sub_eq_call_cell
  %r39 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok39 = icmp eq i32 %r39, 20
  %m39 = load i32, ptr @sub_eq_call_cell
  %mok39 = icmp eq i32 %m39, 511
  %ok39 = and i1 %rok39, %mok39
  call void @check(i1 %ok39, ptr @sub_eq_call_name)
  store i32 512, ptr @sub_eq_call_cell
  %r40 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok40 = icmp eq i32 %r40, 20
  %m40 = load i32, ptr @sub_eq_call_cell
  %mok40 = icmp eq i32 %m40, 511
  %ok40 = and i1 %rok40, %mok40
  call void @check(i1 %ok40, ptr @sub_eq_call_name)
  store i32 512, ptr @sub_eq_call_cell
  %r41 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok41 = icmp eq i32 %r41, 20
  %m41 = load i32, ptr @sub_eq_call_cell
  %mok41 = icmp eq i32 %m41, 511
  %ok41 = and i1 %rok41, %mok41
  call void @check(i1 %ok41, ptr @sub_eq_call_name)
  store i32 512, ptr @sub_eq_call_cell
  %r42 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok42 = icmp eq i32 %r42, 20
  %m42 = load i32, ptr @sub_eq_call_cell
  %mok42 = icmp eq i32 %m42, 511
  %ok42 = and i1 %rok42, %mok42
  call void @check(i1 %ok42, ptr @sub_eq_call_name)
  store i32 65536, ptr @sub_eq_call_cell
  %r43 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok43 = icmp eq i32 %r43, 20
  %m43 = load i32, ptr @sub_eq_call_cell
  %mok43 = icmp eq i32 %m43, 65535
  %ok43 = and i1 %rok43, %mok43
  call void @check(i1 %ok43, ptr @sub_eq_call_name)
  store i32 65536, ptr @sub_eq_call_cell
  %r44 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok44 = icmp eq i32 %r44, 20
  %m44 = load i32, ptr @sub_eq_call_cell
  %mok44 = icmp eq i32 %m44, 65535
  %ok44 = and i1 %rok44, %mok44
  call void @check(i1 %ok44, ptr @sub_eq_call_name)
  store i32 65536, ptr @sub_eq_call_cell
  %r45 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok45 = icmp eq i32 %r45, 20
  %m45 = load i32, ptr @sub_eq_call_cell
  %mok45 = icmp eq i32 %m45, 65535
  %ok45 = and i1 %rok45, %mok45
  call void @check(i1 %ok45, ptr @sub_eq_call_name)
  store i32 65536, ptr @sub_eq_call_cell
  %r46 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok46 = icmp eq i32 %r46, 20
  %m46 = load i32, ptr @sub_eq_call_cell
  %mok46 = icmp eq i32 %m46, 65535
  %ok46 = and i1 %rok46, %mok46
  call void @check(i1 %ok46, ptr @sub_eq_call_name)
  store i32 65536, ptr @sub_eq_call_cell
  %r47 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok47 = icmp eq i32 %r47, 20
  %m47 = load i32, ptr @sub_eq_call_cell
  %mok47 = icmp eq i32 %m47, 65535
  %ok47 = and i1 %rok47, %mok47
  call void @check(i1 %ok47, ptr @sub_eq_call_name)
  store i32 65536, ptr @sub_eq_call_cell
  %r48 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok48 = icmp eq i32 %r48, 20
  %m48 = load i32, ptr @sub_eq_call_cell
  %mok48 = icmp eq i32 %m48, 65535
  %ok48 = and i1 %rok48, %mok48
  call void @check(i1 %ok48, ptr @sub_eq_call_name)
  store i32 2147483647, ptr @sub_eq_call_cell
  %r49 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok49 = icmp eq i32 %r49, 20
  %m49 = load i32, ptr @sub_eq_call_cell
  %mok49 = icmp eq i32 %m49, 2147483646
  %ok49 = and i1 %rok49, %mok49
  call void @check(i1 %ok49, ptr @sub_eq_call_name)
  store i32 2147483647, ptr @sub_eq_call_cell
  %r50 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok50 = icmp eq i32 %r50, 20
  %m50 = load i32, ptr @sub_eq_call_cell
  %mok50 = icmp eq i32 %m50, 2147483646
  %ok50 = and i1 %rok50, %mok50
  call void @check(i1 %ok50, ptr @sub_eq_call_name)
  store i32 2147483647, ptr @sub_eq_call_cell
  %r51 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok51 = icmp eq i32 %r51, 20
  %m51 = load i32, ptr @sub_eq_call_cell
  %mok51 = icmp eq i32 %m51, 2147483646
  %ok51 = and i1 %rok51, %mok51
  call void @check(i1 %ok51, ptr @sub_eq_call_name)
  store i32 2147483647, ptr @sub_eq_call_cell
  %r52 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok52 = icmp eq i32 %r52, 20
  %m52 = load i32, ptr @sub_eq_call_cell
  %mok52 = icmp eq i32 %m52, 2147483646
  %ok52 = and i1 %rok52, %mok52
  call void @check(i1 %ok52, ptr @sub_eq_call_name)
  store i32 2147483647, ptr @sub_eq_call_cell
  %r53 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok53 = icmp eq i32 %r53, 20
  %m53 = load i32, ptr @sub_eq_call_cell
  %mok53 = icmp eq i32 %m53, 2147483646
  %ok53 = and i1 %rok53, %mok53
  call void @check(i1 %ok53, ptr @sub_eq_call_name)
  store i32 2147483647, ptr @sub_eq_call_cell
  %r54 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok54 = icmp eq i32 %r54, 20
  %m54 = load i32, ptr @sub_eq_call_cell
  %mok54 = icmp eq i32 %m54, 2147483646
  %ok54 = and i1 %rok54, %mok54
  call void @check(i1 %ok54, ptr @sub_eq_call_name)
  store i32 -2147483648, ptr @sub_eq_call_cell
  %r55 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok55 = icmp eq i32 %r55, 20
  %m55 = load i32, ptr @sub_eq_call_cell
  %mok55 = icmp eq i32 %m55, 2147483647
  %ok55 = and i1 %rok55, %mok55
  call void @check(i1 %ok55, ptr @sub_eq_call_name)
  store i32 -2147483648, ptr @sub_eq_call_cell
  %r56 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok56 = icmp eq i32 %r56, 20
  %m56 = load i32, ptr @sub_eq_call_cell
  %mok56 = icmp eq i32 %m56, 2147483647
  %ok56 = and i1 %rok56, %mok56
  call void @check(i1 %ok56, ptr @sub_eq_call_name)
  store i32 -2147483648, ptr @sub_eq_call_cell
  %r57 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok57 = icmp eq i32 %r57, 20
  %m57 = load i32, ptr @sub_eq_call_cell
  %mok57 = icmp eq i32 %m57, 2147483647
  %ok57 = and i1 %rok57, %mok57
  call void @check(i1 %ok57, ptr @sub_eq_call_name)
  store i32 -2147483648, ptr @sub_eq_call_cell
  %r58 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok58 = icmp eq i32 %r58, 20
  %m58 = load i32, ptr @sub_eq_call_cell
  %mok58 = icmp eq i32 %m58, 2147483647
  %ok58 = and i1 %rok58, %mok58
  call void @check(i1 %ok58, ptr @sub_eq_call_name)
  store i32 -2147483648, ptr @sub_eq_call_cell
  %r59 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok59 = icmp eq i32 %r59, 20
  %m59 = load i32, ptr @sub_eq_call_cell
  %mok59 = icmp eq i32 %m59, 2147483647
  %ok59 = and i1 %rok59, %mok59
  call void @check(i1 %ok59, ptr @sub_eq_call_name)
  store i32 -2147483648, ptr @sub_eq_call_cell
  %r60 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok60 = icmp eq i32 %r60, 20
  %m60 = load i32, ptr @sub_eq_call_cell
  %mok60 = icmp eq i32 %m60, 2147483647
  %ok60 = and i1 %rok60, %mok60
  call void @check(i1 %ok60, ptr @sub_eq_call_name)
  store i32 -2147483647, ptr @sub_eq_call_cell
  %r61 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok61 = icmp eq i32 %r61, 20
  %m61 = load i32, ptr @sub_eq_call_cell
  %mok61 = icmp eq i32 %m61, -2147483648
  %ok61 = and i1 %rok61, %mok61
  call void @check(i1 %ok61, ptr @sub_eq_call_name)
  store i32 -2147483647, ptr @sub_eq_call_cell
  %r62 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok62 = icmp eq i32 %r62, 20
  %m62 = load i32, ptr @sub_eq_call_cell
  %mok62 = icmp eq i32 %m62, -2147483648
  %ok62 = and i1 %rok62, %mok62
  call void @check(i1 %ok62, ptr @sub_eq_call_name)
  store i32 -2147483647, ptr @sub_eq_call_cell
  %r63 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok63 = icmp eq i32 %r63, 20
  %m63 = load i32, ptr @sub_eq_call_cell
  %mok63 = icmp eq i32 %m63, -2147483648
  %ok63 = and i1 %rok63, %mok63
  call void @check(i1 %ok63, ptr @sub_eq_call_name)
  store i32 -2147483647, ptr @sub_eq_call_cell
  %r64 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok64 = icmp eq i32 %r64, 20
  %m64 = load i32, ptr @sub_eq_call_cell
  %mok64 = icmp eq i32 %m64, -2147483648
  %ok64 = and i1 %rok64, %mok64
  call void @check(i1 %ok64, ptr @sub_eq_call_name)
  store i32 -2147483647, ptr @sub_eq_call_cell
  %r65 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok65 = icmp eq i32 %r65, 20
  %m65 = load i32, ptr @sub_eq_call_cell
  %mok65 = icmp eq i32 %m65, -2147483648
  %ok65 = and i1 %rok65, %mok65
  call void @check(i1 %ok65, ptr @sub_eq_call_name)
  store i32 -2147483647, ptr @sub_eq_call_cell
  %r66 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok66 = icmp eq i32 %r66, 20
  %m66 = load i32, ptr @sub_eq_call_cell
  %mok66 = icmp eq i32 %m66, -2147483648
  %ok66 = and i1 %rok66, %mok66
  call void @check(i1 %ok66, ptr @sub_eq_call_name)
  store i32 -1, ptr @sub_eq_call_cell
  %r67 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 0, i1 false)
  %rok67 = icmp eq i32 %r67, 20
  %m67 = load i32, ptr @sub_eq_call_cell
  %mok67 = icmp eq i32 %m67, -2
  %ok67 = and i1 %rok67, %mok67
  call void @check(i1 %ok67, ptr @sub_eq_call_name)
  store i32 -1, ptr @sub_eq_call_cell
  %r68 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2, i1 true)
  %rok68 = icmp eq i32 %r68, 20
  %m68 = load i32, ptr @sub_eq_call_cell
  %mok68 = icmp eq i32 %m68, -2
  %ok68 = and i1 %rok68, %mok68
  call void @check(i1 %ok68, ptr @sub_eq_call_name)
  store i32 -1, ptr @sub_eq_call_cell
  %r69 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 32, i1 false)
  %rok69 = icmp eq i32 %r69, 20
  %m69 = load i32, ptr @sub_eq_call_cell
  %mok69 = icmp eq i32 %m69, -2
  %ok69 = and i1 %rok69, %mok69
  call void @check(i1 %ok69, ptr @sub_eq_call_name)
  store i32 -1, ptr @sub_eq_call_cell
  %r70 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 512, i1 true)
  %rok70 = icmp eq i32 %r70, 20
  %m70 = load i32, ptr @sub_eq_call_cell
  %mok70 = icmp eq i32 %m70, -2
  %ok70 = and i1 %rok70, %mok70
  call void @check(i1 %ok70, ptr @sub_eq_call_name)
  store i32 -1, ptr @sub_eq_call_cell
  %r71 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 2147483647, i1 false)
  %rok71 = icmp eq i32 %r71, 20
  %m71 = load i32, ptr @sub_eq_call_cell
  %mok71 = icmp eq i32 %m71, -2
  %ok71 = and i1 %rok71, %mok71
  call void @check(i1 %ok71, ptr @sub_eq_call_name)
  store i32 -1, ptr @sub_eq_call_cell
  %r72 = call i32 @sub_eq_call(ptr @sub_eq_call_cell, i32 -2147483647, i1 true)
  %rok72 = icmp eq i32 %r72, 20
  %m72 = load i32, ptr @sub_eq_call_cell
  %mok72 = icmp eq i32 %m72, -2
  %ok72 = and i1 %rok72, %mok72
  call void @check(i1 %ok72, ptr @sub_eq_call_name)
  store i32 0, ptr @sub_eq_join_cell
  %r73 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok73 = icmp eq i32 %r73, 20
  %m73 = load i32, ptr @sub_eq_join_cell
  %mok73 = icmp eq i32 %m73, -1
  %ok73 = and i1 %rok73, %mok73
  call void @check(i1 %ok73, ptr @sub_eq_join_name)
  store i32 0, ptr @sub_eq_join_cell
  %r74 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok74 = icmp eq i32 %r74, 20
  %m74 = load i32, ptr @sub_eq_join_cell
  %mok74 = icmp eq i32 %m74, -1
  %ok74 = and i1 %rok74, %mok74
  call void @check(i1 %ok74, ptr @sub_eq_join_name)
  store i32 0, ptr @sub_eq_join_cell
  %r75 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok75 = icmp eq i32 %r75, 20
  %m75 = load i32, ptr @sub_eq_join_cell
  %mok75 = icmp eq i32 %m75, -1
  %ok75 = and i1 %rok75, %mok75
  call void @check(i1 %ok75, ptr @sub_eq_join_name)
  store i32 0, ptr @sub_eq_join_cell
  %r76 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok76 = icmp eq i32 %r76, 20
  %m76 = load i32, ptr @sub_eq_join_cell
  %mok76 = icmp eq i32 %m76, -1
  %ok76 = and i1 %rok76, %mok76
  call void @check(i1 %ok76, ptr @sub_eq_join_name)
  store i32 0, ptr @sub_eq_join_cell
  %r77 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok77 = icmp eq i32 %r77, 20
  %m77 = load i32, ptr @sub_eq_join_cell
  %mok77 = icmp eq i32 %m77, -1
  %ok77 = and i1 %rok77, %mok77
  call void @check(i1 %ok77, ptr @sub_eq_join_name)
  store i32 0, ptr @sub_eq_join_cell
  %r78 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok78 = icmp eq i32 %r78, 20
  %m78 = load i32, ptr @sub_eq_join_cell
  %mok78 = icmp eq i32 %m78, -1
  %ok78 = and i1 %rok78, %mok78
  call void @check(i1 %ok78, ptr @sub_eq_join_name)
  store i32 1, ptr @sub_eq_join_cell
  %r79 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok79 = icmp eq i32 %r79, 10
  %m79 = load i32, ptr @sub_eq_join_cell
  %mok79 = icmp eq i32 %m79, 0
  %ok79 = and i1 %rok79, %mok79
  call void @check(i1 %ok79, ptr @sub_eq_join_name)
  store i32 1, ptr @sub_eq_join_cell
  %r80 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok80 = icmp eq i32 %r80, 10
  %m80 = load i32, ptr @sub_eq_join_cell
  %mok80 = icmp eq i32 %m80, 0
  %ok80 = and i1 %rok80, %mok80
  call void @check(i1 %ok80, ptr @sub_eq_join_name)
  store i32 1, ptr @sub_eq_join_cell
  %r81 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok81 = icmp eq i32 %r81, 10
  %m81 = load i32, ptr @sub_eq_join_cell
  %mok81 = icmp eq i32 %m81, 0
  %ok81 = and i1 %rok81, %mok81
  call void @check(i1 %ok81, ptr @sub_eq_join_name)
  store i32 1, ptr @sub_eq_join_cell
  %r82 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok82 = icmp eq i32 %r82, 10
  %m82 = load i32, ptr @sub_eq_join_cell
  %mok82 = icmp eq i32 %m82, 0
  %ok82 = and i1 %rok82, %mok82
  call void @check(i1 %ok82, ptr @sub_eq_join_name)
  store i32 1, ptr @sub_eq_join_cell
  %r83 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok83 = icmp eq i32 %r83, 10
  %m83 = load i32, ptr @sub_eq_join_cell
  %mok83 = icmp eq i32 %m83, 0
  %ok83 = and i1 %rok83, %mok83
  call void @check(i1 %ok83, ptr @sub_eq_join_name)
  store i32 1, ptr @sub_eq_join_cell
  %r84 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok84 = icmp eq i32 %r84, 10
  %m84 = load i32, ptr @sub_eq_join_cell
  %mok84 = icmp eq i32 %m84, 0
  %ok84 = and i1 %rok84, %mok84
  call void @check(i1 %ok84, ptr @sub_eq_join_name)
  store i32 2, ptr @sub_eq_join_cell
  %r85 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok85 = icmp eq i32 %r85, 20
  %m85 = load i32, ptr @sub_eq_join_cell
  %mok85 = icmp eq i32 %m85, 1
  %ok85 = and i1 %rok85, %mok85
  call void @check(i1 %ok85, ptr @sub_eq_join_name)
  store i32 2, ptr @sub_eq_join_cell
  %r86 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok86 = icmp eq i32 %r86, 20
  %m86 = load i32, ptr @sub_eq_join_cell
  %mok86 = icmp eq i32 %m86, 1
  %ok86 = and i1 %rok86, %mok86
  call void @check(i1 %ok86, ptr @sub_eq_join_name)
  store i32 2, ptr @sub_eq_join_cell
  %r87 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok87 = icmp eq i32 %r87, 20
  %m87 = load i32, ptr @sub_eq_join_cell
  %mok87 = icmp eq i32 %m87, 1
  %ok87 = and i1 %rok87, %mok87
  call void @check(i1 %ok87, ptr @sub_eq_join_name)
  store i32 2, ptr @sub_eq_join_cell
  %r88 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok88 = icmp eq i32 %r88, 20
  %m88 = load i32, ptr @sub_eq_join_cell
  %mok88 = icmp eq i32 %m88, 1
  %ok88 = and i1 %rok88, %mok88
  call void @check(i1 %ok88, ptr @sub_eq_join_name)
  store i32 2, ptr @sub_eq_join_cell
  %r89 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok89 = icmp eq i32 %r89, 20
  %m89 = load i32, ptr @sub_eq_join_cell
  %mok89 = icmp eq i32 %m89, 1
  %ok89 = and i1 %rok89, %mok89
  call void @check(i1 %ok89, ptr @sub_eq_join_name)
  store i32 2, ptr @sub_eq_join_cell
  %r90 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok90 = icmp eq i32 %r90, 20
  %m90 = load i32, ptr @sub_eq_join_cell
  %mok90 = icmp eq i32 %m90, 1
  %ok90 = and i1 %rok90, %mok90
  call void @check(i1 %ok90, ptr @sub_eq_join_name)
  store i32 5, ptr @sub_eq_join_cell
  %r91 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok91 = icmp eq i32 %r91, 20
  %m91 = load i32, ptr @sub_eq_join_cell
  %mok91 = icmp eq i32 %m91, 4
  %ok91 = and i1 %rok91, %mok91
  call void @check(i1 %ok91, ptr @sub_eq_join_name)
  store i32 5, ptr @sub_eq_join_cell
  %r92 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok92 = icmp eq i32 %r92, 20
  %m92 = load i32, ptr @sub_eq_join_cell
  %mok92 = icmp eq i32 %m92, 4
  %ok92 = and i1 %rok92, %mok92
  call void @check(i1 %ok92, ptr @sub_eq_join_name)
  store i32 5, ptr @sub_eq_join_cell
  %r93 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok93 = icmp eq i32 %r93, 20
  %m93 = load i32, ptr @sub_eq_join_cell
  %mok93 = icmp eq i32 %m93, 4
  %ok93 = and i1 %rok93, %mok93
  call void @check(i1 %ok93, ptr @sub_eq_join_name)
  store i32 5, ptr @sub_eq_join_cell
  %r94 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok94 = icmp eq i32 %r94, 20
  %m94 = load i32, ptr @sub_eq_join_cell
  %mok94 = icmp eq i32 %m94, 4
  %ok94 = and i1 %rok94, %mok94
  call void @check(i1 %ok94, ptr @sub_eq_join_name)
  store i32 5, ptr @sub_eq_join_cell
  %r95 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok95 = icmp eq i32 %r95, 20
  %m95 = load i32, ptr @sub_eq_join_cell
  %mok95 = icmp eq i32 %m95, 4
  %ok95 = and i1 %rok95, %mok95
  call void @check(i1 %ok95, ptr @sub_eq_join_name)
  store i32 5, ptr @sub_eq_join_cell
  %r96 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok96 = icmp eq i32 %r96, 20
  %m96 = load i32, ptr @sub_eq_join_cell
  %mok96 = icmp eq i32 %m96, 4
  %ok96 = and i1 %rok96, %mok96
  call void @check(i1 %ok96, ptr @sub_eq_join_name)
  store i32 32, ptr @sub_eq_join_cell
  %r97 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok97 = icmp eq i32 %r97, 20
  %m97 = load i32, ptr @sub_eq_join_cell
  %mok97 = icmp eq i32 %m97, 31
  %ok97 = and i1 %rok97, %mok97
  call void @check(i1 %ok97, ptr @sub_eq_join_name)
  store i32 32, ptr @sub_eq_join_cell
  %r98 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok98 = icmp eq i32 %r98, 20
  %m98 = load i32, ptr @sub_eq_join_cell
  %mok98 = icmp eq i32 %m98, 31
  %ok98 = and i1 %rok98, %mok98
  call void @check(i1 %ok98, ptr @sub_eq_join_name)
  store i32 32, ptr @sub_eq_join_cell
  %r99 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok99 = icmp eq i32 %r99, 20
  %m99 = load i32, ptr @sub_eq_join_cell
  %mok99 = icmp eq i32 %m99, 31
  %ok99 = and i1 %rok99, %mok99
  call void @check(i1 %ok99, ptr @sub_eq_join_name)
  store i32 32, ptr @sub_eq_join_cell
  %r100 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok100 = icmp eq i32 %r100, 20
  %m100 = load i32, ptr @sub_eq_join_cell
  %mok100 = icmp eq i32 %m100, 31
  %ok100 = and i1 %rok100, %mok100
  call void @check(i1 %ok100, ptr @sub_eq_join_name)
  store i32 32, ptr @sub_eq_join_cell
  %r101 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok101 = icmp eq i32 %r101, 20
  %m101 = load i32, ptr @sub_eq_join_cell
  %mok101 = icmp eq i32 %m101, 31
  %ok101 = and i1 %rok101, %mok101
  call void @check(i1 %ok101, ptr @sub_eq_join_name)
  store i32 32, ptr @sub_eq_join_cell
  %r102 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok102 = icmp eq i32 %r102, 20
  %m102 = load i32, ptr @sub_eq_join_cell
  %mok102 = icmp eq i32 %m102, 31
  %ok102 = and i1 %rok102, %mok102
  call void @check(i1 %ok102, ptr @sub_eq_join_name)
  store i32 35, ptr @sub_eq_join_cell
  %r103 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok103 = icmp eq i32 %r103, 20
  %m103 = load i32, ptr @sub_eq_join_cell
  %mok103 = icmp eq i32 %m103, 34
  %ok103 = and i1 %rok103, %mok103
  call void @check(i1 %ok103, ptr @sub_eq_join_name)
  store i32 35, ptr @sub_eq_join_cell
  %r104 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok104 = icmp eq i32 %r104, 20
  %m104 = load i32, ptr @sub_eq_join_cell
  %mok104 = icmp eq i32 %m104, 34
  %ok104 = and i1 %rok104, %mok104
  call void @check(i1 %ok104, ptr @sub_eq_join_name)
  store i32 35, ptr @sub_eq_join_cell
  %r105 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok105 = icmp eq i32 %r105, 20
  %m105 = load i32, ptr @sub_eq_join_cell
  %mok105 = icmp eq i32 %m105, 34
  %ok105 = and i1 %rok105, %mok105
  call void @check(i1 %ok105, ptr @sub_eq_join_name)
  store i32 35, ptr @sub_eq_join_cell
  %r106 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok106 = icmp eq i32 %r106, 20
  %m106 = load i32, ptr @sub_eq_join_cell
  %mok106 = icmp eq i32 %m106, 34
  %ok106 = and i1 %rok106, %mok106
  call void @check(i1 %ok106, ptr @sub_eq_join_name)
  store i32 35, ptr @sub_eq_join_cell
  %r107 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok107 = icmp eq i32 %r107, 20
  %m107 = load i32, ptr @sub_eq_join_cell
  %mok107 = icmp eq i32 %m107, 34
  %ok107 = and i1 %rok107, %mok107
  call void @check(i1 %ok107, ptr @sub_eq_join_name)
  store i32 35, ptr @sub_eq_join_cell
  %r108 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok108 = icmp eq i32 %r108, 20
  %m108 = load i32, ptr @sub_eq_join_cell
  %mok108 = icmp eq i32 %m108, 34
  %ok108 = and i1 %rok108, %mok108
  call void @check(i1 %ok108, ptr @sub_eq_join_name)
  store i32 512, ptr @sub_eq_join_cell
  %r109 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok109 = icmp eq i32 %r109, 20
  %m109 = load i32, ptr @sub_eq_join_cell
  %mok109 = icmp eq i32 %m109, 511
  %ok109 = and i1 %rok109, %mok109
  call void @check(i1 %ok109, ptr @sub_eq_join_name)
  store i32 512, ptr @sub_eq_join_cell
  %r110 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok110 = icmp eq i32 %r110, 20
  %m110 = load i32, ptr @sub_eq_join_cell
  %mok110 = icmp eq i32 %m110, 511
  %ok110 = and i1 %rok110, %mok110
  call void @check(i1 %ok110, ptr @sub_eq_join_name)
  store i32 512, ptr @sub_eq_join_cell
  %r111 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok111 = icmp eq i32 %r111, 20
  %m111 = load i32, ptr @sub_eq_join_cell
  %mok111 = icmp eq i32 %m111, 511
  %ok111 = and i1 %rok111, %mok111
  call void @check(i1 %ok111, ptr @sub_eq_join_name)
  store i32 512, ptr @sub_eq_join_cell
  %r112 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok112 = icmp eq i32 %r112, 20
  %m112 = load i32, ptr @sub_eq_join_cell
  %mok112 = icmp eq i32 %m112, 511
  %ok112 = and i1 %rok112, %mok112
  call void @check(i1 %ok112, ptr @sub_eq_join_name)
  store i32 512, ptr @sub_eq_join_cell
  %r113 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok113 = icmp eq i32 %r113, 20
  %m113 = load i32, ptr @sub_eq_join_cell
  %mok113 = icmp eq i32 %m113, 511
  %ok113 = and i1 %rok113, %mok113
  call void @check(i1 %ok113, ptr @sub_eq_join_name)
  store i32 512, ptr @sub_eq_join_cell
  %r114 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok114 = icmp eq i32 %r114, 20
  %m114 = load i32, ptr @sub_eq_join_cell
  %mok114 = icmp eq i32 %m114, 511
  %ok114 = and i1 %rok114, %mok114
  call void @check(i1 %ok114, ptr @sub_eq_join_name)
  store i32 65536, ptr @sub_eq_join_cell
  %r115 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok115 = icmp eq i32 %r115, 20
  %m115 = load i32, ptr @sub_eq_join_cell
  %mok115 = icmp eq i32 %m115, 65535
  %ok115 = and i1 %rok115, %mok115
  call void @check(i1 %ok115, ptr @sub_eq_join_name)
  store i32 65536, ptr @sub_eq_join_cell
  %r116 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok116 = icmp eq i32 %r116, 20
  %m116 = load i32, ptr @sub_eq_join_cell
  %mok116 = icmp eq i32 %m116, 65535
  %ok116 = and i1 %rok116, %mok116
  call void @check(i1 %ok116, ptr @sub_eq_join_name)
  store i32 65536, ptr @sub_eq_join_cell
  %r117 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok117 = icmp eq i32 %r117, 20
  %m117 = load i32, ptr @sub_eq_join_cell
  %mok117 = icmp eq i32 %m117, 65535
  %ok117 = and i1 %rok117, %mok117
  call void @check(i1 %ok117, ptr @sub_eq_join_name)
  store i32 65536, ptr @sub_eq_join_cell
  %r118 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok118 = icmp eq i32 %r118, 20
  %m118 = load i32, ptr @sub_eq_join_cell
  %mok118 = icmp eq i32 %m118, 65535
  %ok118 = and i1 %rok118, %mok118
  call void @check(i1 %ok118, ptr @sub_eq_join_name)
  store i32 65536, ptr @sub_eq_join_cell
  %r119 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok119 = icmp eq i32 %r119, 20
  %m119 = load i32, ptr @sub_eq_join_cell
  %mok119 = icmp eq i32 %m119, 65535
  %ok119 = and i1 %rok119, %mok119
  call void @check(i1 %ok119, ptr @sub_eq_join_name)
  store i32 65536, ptr @sub_eq_join_cell
  %r120 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok120 = icmp eq i32 %r120, 20
  %m120 = load i32, ptr @sub_eq_join_cell
  %mok120 = icmp eq i32 %m120, 65535
  %ok120 = and i1 %rok120, %mok120
  call void @check(i1 %ok120, ptr @sub_eq_join_name)
  store i32 2147483647, ptr @sub_eq_join_cell
  %r121 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok121 = icmp eq i32 %r121, 20
  %m121 = load i32, ptr @sub_eq_join_cell
  %mok121 = icmp eq i32 %m121, 2147483646
  %ok121 = and i1 %rok121, %mok121
  call void @check(i1 %ok121, ptr @sub_eq_join_name)
  store i32 2147483647, ptr @sub_eq_join_cell
  %r122 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok122 = icmp eq i32 %r122, 20
  %m122 = load i32, ptr @sub_eq_join_cell
  %mok122 = icmp eq i32 %m122, 2147483646
  %ok122 = and i1 %rok122, %mok122
  call void @check(i1 %ok122, ptr @sub_eq_join_name)
  store i32 2147483647, ptr @sub_eq_join_cell
  %r123 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok123 = icmp eq i32 %r123, 20
  %m123 = load i32, ptr @sub_eq_join_cell
  %mok123 = icmp eq i32 %m123, 2147483646
  %ok123 = and i1 %rok123, %mok123
  call void @check(i1 %ok123, ptr @sub_eq_join_name)
  store i32 2147483647, ptr @sub_eq_join_cell
  %r124 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok124 = icmp eq i32 %r124, 20
  %m124 = load i32, ptr @sub_eq_join_cell
  %mok124 = icmp eq i32 %m124, 2147483646
  %ok124 = and i1 %rok124, %mok124
  call void @check(i1 %ok124, ptr @sub_eq_join_name)
  store i32 2147483647, ptr @sub_eq_join_cell
  %r125 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok125 = icmp eq i32 %r125, 20
  %m125 = load i32, ptr @sub_eq_join_cell
  %mok125 = icmp eq i32 %m125, 2147483646
  %ok125 = and i1 %rok125, %mok125
  call void @check(i1 %ok125, ptr @sub_eq_join_name)
  store i32 2147483647, ptr @sub_eq_join_cell
  %r126 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok126 = icmp eq i32 %r126, 20
  %m126 = load i32, ptr @sub_eq_join_cell
  %mok126 = icmp eq i32 %m126, 2147483646
  %ok126 = and i1 %rok126, %mok126
  call void @check(i1 %ok126, ptr @sub_eq_join_name)
  store i32 -2147483648, ptr @sub_eq_join_cell
  %r127 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok127 = icmp eq i32 %r127, 20
  %m127 = load i32, ptr @sub_eq_join_cell
  %mok127 = icmp eq i32 %m127, 2147483647
  %ok127 = and i1 %rok127, %mok127
  call void @check(i1 %ok127, ptr @sub_eq_join_name)
  store i32 -2147483648, ptr @sub_eq_join_cell
  %r128 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok128 = icmp eq i32 %r128, 20
  %m128 = load i32, ptr @sub_eq_join_cell
  %mok128 = icmp eq i32 %m128, 2147483647
  %ok128 = and i1 %rok128, %mok128
  call void @check(i1 %ok128, ptr @sub_eq_join_name)
  store i32 -2147483648, ptr @sub_eq_join_cell
  %r129 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok129 = icmp eq i32 %r129, 20
  %m129 = load i32, ptr @sub_eq_join_cell
  %mok129 = icmp eq i32 %m129, 2147483647
  %ok129 = and i1 %rok129, %mok129
  call void @check(i1 %ok129, ptr @sub_eq_join_name)
  store i32 -2147483648, ptr @sub_eq_join_cell
  %r130 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok130 = icmp eq i32 %r130, 20
  %m130 = load i32, ptr @sub_eq_join_cell
  %mok130 = icmp eq i32 %m130, 2147483647
  %ok130 = and i1 %rok130, %mok130
  call void @check(i1 %ok130, ptr @sub_eq_join_name)
  store i32 -2147483648, ptr @sub_eq_join_cell
  %r131 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok131 = icmp eq i32 %r131, 20
  %m131 = load i32, ptr @sub_eq_join_cell
  %mok131 = icmp eq i32 %m131, 2147483647
  %ok131 = and i1 %rok131, %mok131
  call void @check(i1 %ok131, ptr @sub_eq_join_name)
  store i32 -2147483648, ptr @sub_eq_join_cell
  %r132 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok132 = icmp eq i32 %r132, 20
  %m132 = load i32, ptr @sub_eq_join_cell
  %mok132 = icmp eq i32 %m132, 2147483647
  %ok132 = and i1 %rok132, %mok132
  call void @check(i1 %ok132, ptr @sub_eq_join_name)
  store i32 -2147483647, ptr @sub_eq_join_cell
  %r133 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok133 = icmp eq i32 %r133, 20
  %m133 = load i32, ptr @sub_eq_join_cell
  %mok133 = icmp eq i32 %m133, -2147483648
  %ok133 = and i1 %rok133, %mok133
  call void @check(i1 %ok133, ptr @sub_eq_join_name)
  store i32 -2147483647, ptr @sub_eq_join_cell
  %r134 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok134 = icmp eq i32 %r134, 20
  %m134 = load i32, ptr @sub_eq_join_cell
  %mok134 = icmp eq i32 %m134, -2147483648
  %ok134 = and i1 %rok134, %mok134
  call void @check(i1 %ok134, ptr @sub_eq_join_name)
  store i32 -2147483647, ptr @sub_eq_join_cell
  %r135 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok135 = icmp eq i32 %r135, 20
  %m135 = load i32, ptr @sub_eq_join_cell
  %mok135 = icmp eq i32 %m135, -2147483648
  %ok135 = and i1 %rok135, %mok135
  call void @check(i1 %ok135, ptr @sub_eq_join_name)
  store i32 -2147483647, ptr @sub_eq_join_cell
  %r136 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok136 = icmp eq i32 %r136, 20
  %m136 = load i32, ptr @sub_eq_join_cell
  %mok136 = icmp eq i32 %m136, -2147483648
  %ok136 = and i1 %rok136, %mok136
  call void @check(i1 %ok136, ptr @sub_eq_join_name)
  store i32 -2147483647, ptr @sub_eq_join_cell
  %r137 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok137 = icmp eq i32 %r137, 20
  %m137 = load i32, ptr @sub_eq_join_cell
  %mok137 = icmp eq i32 %m137, -2147483648
  %ok137 = and i1 %rok137, %mok137
  call void @check(i1 %ok137, ptr @sub_eq_join_name)
  store i32 -2147483647, ptr @sub_eq_join_cell
  %r138 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok138 = icmp eq i32 %r138, 20
  %m138 = load i32, ptr @sub_eq_join_cell
  %mok138 = icmp eq i32 %m138, -2147483648
  %ok138 = and i1 %rok138, %mok138
  call void @check(i1 %ok138, ptr @sub_eq_join_name)
  store i32 -1, ptr @sub_eq_join_cell
  %r139 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 0, i1 false)
  %rok139 = icmp eq i32 %r139, 20
  %m139 = load i32, ptr @sub_eq_join_cell
  %mok139 = icmp eq i32 %m139, -2
  %ok139 = and i1 %rok139, %mok139
  call void @check(i1 %ok139, ptr @sub_eq_join_name)
  store i32 -1, ptr @sub_eq_join_cell
  %r140 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2, i1 true)
  %rok140 = icmp eq i32 %r140, 20
  %m140 = load i32, ptr @sub_eq_join_cell
  %mok140 = icmp eq i32 %m140, -2
  %ok140 = and i1 %rok140, %mok140
  call void @check(i1 %ok140, ptr @sub_eq_join_name)
  store i32 -1, ptr @sub_eq_join_cell
  %r141 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 32, i1 false)
  %rok141 = icmp eq i32 %r141, 20
  %m141 = load i32, ptr @sub_eq_join_cell
  %mok141 = icmp eq i32 %m141, -2
  %ok141 = and i1 %rok141, %mok141
  call void @check(i1 %ok141, ptr @sub_eq_join_name)
  store i32 -1, ptr @sub_eq_join_cell
  %r142 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 512, i1 true)
  %rok142 = icmp eq i32 %r142, 20
  %m142 = load i32, ptr @sub_eq_join_cell
  %mok142 = icmp eq i32 %m142, -2
  %ok142 = and i1 %rok142, %mok142
  call void @check(i1 %ok142, ptr @sub_eq_join_name)
  store i32 -1, ptr @sub_eq_join_cell
  %r143 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 2147483647, i1 false)
  %rok143 = icmp eq i32 %r143, 20
  %m143 = load i32, ptr @sub_eq_join_cell
  %mok143 = icmp eq i32 %m143, -2
  %ok143 = and i1 %rok143, %mok143
  call void @check(i1 %ok143, ptr @sub_eq_join_name)
  store i32 -1, ptr @sub_eq_join_cell
  %r144 = call i32 @sub_eq_join(ptr @sub_eq_join_cell, i32 -2147483647, i1 true)
  %rok144 = icmp eq i32 %r144, 20
  %m144 = load i32, ptr @sub_eq_join_cell
  %mok144 = icmp eq i32 %m144, -2
  %ok144 = and i1 %rok144, %mok144
  call void @check(i1 %ok144, ptr @sub_eq_join_name)
  store i32 0, ptr @sub_eq_twice_cell
  %r145 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok145 = icmp eq i32 %r145, 20
  %m145 = load i32, ptr @sub_eq_twice_cell
  %mok145 = icmp eq i32 %m145, -1
  %ok145 = and i1 %rok145, %mok145
  call void @check(i1 %ok145, ptr @sub_eq_twice_name)
  store i32 0, ptr @sub_eq_twice_cell
  %r146 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok146 = icmp eq i32 %r146, 20
  %m146 = load i32, ptr @sub_eq_twice_cell
  %mok146 = icmp eq i32 %m146, -1
  %ok146 = and i1 %rok146, %mok146
  call void @check(i1 %ok146, ptr @sub_eq_twice_name)
  store i32 0, ptr @sub_eq_twice_cell
  %r147 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok147 = icmp eq i32 %r147, 20
  %m147 = load i32, ptr @sub_eq_twice_cell
  %mok147 = icmp eq i32 %m147, -1
  %ok147 = and i1 %rok147, %mok147
  call void @check(i1 %ok147, ptr @sub_eq_twice_name)
  store i32 0, ptr @sub_eq_twice_cell
  %r148 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok148 = icmp eq i32 %r148, 20
  %m148 = load i32, ptr @sub_eq_twice_cell
  %mok148 = icmp eq i32 %m148, -1
  %ok148 = and i1 %rok148, %mok148
  call void @check(i1 %ok148, ptr @sub_eq_twice_name)
  store i32 0, ptr @sub_eq_twice_cell
  %r149 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok149 = icmp eq i32 %r149, 20
  %m149 = load i32, ptr @sub_eq_twice_cell
  %mok149 = icmp eq i32 %m149, -1
  %ok149 = and i1 %rok149, %mok149
  call void @check(i1 %ok149, ptr @sub_eq_twice_name)
  store i32 0, ptr @sub_eq_twice_cell
  %r150 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok150 = icmp eq i32 %r150, 20
  %m150 = load i32, ptr @sub_eq_twice_cell
  %mok150 = icmp eq i32 %m150, -1
  %ok150 = and i1 %rok150, %mok150
  call void @check(i1 %ok150, ptr @sub_eq_twice_name)
  store i32 1, ptr @sub_eq_twice_cell
  %r151 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok151 = icmp eq i32 %r151, 10
  %m151 = load i32, ptr @sub_eq_twice_cell
  %mok151 = icmp eq i32 %m151, 0
  %ok151 = and i1 %rok151, %mok151
  call void @check(i1 %ok151, ptr @sub_eq_twice_name)
  store i32 1, ptr @sub_eq_twice_cell
  %r152 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok152 = icmp eq i32 %r152, 10
  %m152 = load i32, ptr @sub_eq_twice_cell
  %mok152 = icmp eq i32 %m152, 0
  %ok152 = and i1 %rok152, %mok152
  call void @check(i1 %ok152, ptr @sub_eq_twice_name)
  store i32 1, ptr @sub_eq_twice_cell
  %r153 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok153 = icmp eq i32 %r153, 10
  %m153 = load i32, ptr @sub_eq_twice_cell
  %mok153 = icmp eq i32 %m153, 0
  %ok153 = and i1 %rok153, %mok153
  call void @check(i1 %ok153, ptr @sub_eq_twice_name)
  store i32 1, ptr @sub_eq_twice_cell
  %r154 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok154 = icmp eq i32 %r154, 10
  %m154 = load i32, ptr @sub_eq_twice_cell
  %mok154 = icmp eq i32 %m154, 0
  %ok154 = and i1 %rok154, %mok154
  call void @check(i1 %ok154, ptr @sub_eq_twice_name)
  store i32 1, ptr @sub_eq_twice_cell
  %r155 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok155 = icmp eq i32 %r155, 10
  %m155 = load i32, ptr @sub_eq_twice_cell
  %mok155 = icmp eq i32 %m155, 0
  %ok155 = and i1 %rok155, %mok155
  call void @check(i1 %ok155, ptr @sub_eq_twice_name)
  store i32 1, ptr @sub_eq_twice_cell
  %r156 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok156 = icmp eq i32 %r156, 10
  %m156 = load i32, ptr @sub_eq_twice_cell
  %mok156 = icmp eq i32 %m156, 0
  %ok156 = and i1 %rok156, %mok156
  call void @check(i1 %ok156, ptr @sub_eq_twice_name)
  store i32 2, ptr @sub_eq_twice_cell
  %r157 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok157 = icmp eq i32 %r157, 20
  %m157 = load i32, ptr @sub_eq_twice_cell
  %mok157 = icmp eq i32 %m157, 1
  %ok157 = and i1 %rok157, %mok157
  call void @check(i1 %ok157, ptr @sub_eq_twice_name)
  store i32 2, ptr @sub_eq_twice_cell
  %r158 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok158 = icmp eq i32 %r158, 20
  %m158 = load i32, ptr @sub_eq_twice_cell
  %mok158 = icmp eq i32 %m158, 1
  %ok158 = and i1 %rok158, %mok158
  call void @check(i1 %ok158, ptr @sub_eq_twice_name)
  store i32 2, ptr @sub_eq_twice_cell
  %r159 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok159 = icmp eq i32 %r159, 20
  %m159 = load i32, ptr @sub_eq_twice_cell
  %mok159 = icmp eq i32 %m159, 1
  %ok159 = and i1 %rok159, %mok159
  call void @check(i1 %ok159, ptr @sub_eq_twice_name)
  store i32 2, ptr @sub_eq_twice_cell
  %r160 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok160 = icmp eq i32 %r160, 20
  %m160 = load i32, ptr @sub_eq_twice_cell
  %mok160 = icmp eq i32 %m160, 1
  %ok160 = and i1 %rok160, %mok160
  call void @check(i1 %ok160, ptr @sub_eq_twice_name)
  store i32 2, ptr @sub_eq_twice_cell
  %r161 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok161 = icmp eq i32 %r161, 20
  %m161 = load i32, ptr @sub_eq_twice_cell
  %mok161 = icmp eq i32 %m161, 1
  %ok161 = and i1 %rok161, %mok161
  call void @check(i1 %ok161, ptr @sub_eq_twice_name)
  store i32 2, ptr @sub_eq_twice_cell
  %r162 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok162 = icmp eq i32 %r162, 20
  %m162 = load i32, ptr @sub_eq_twice_cell
  %mok162 = icmp eq i32 %m162, 1
  %ok162 = and i1 %rok162, %mok162
  call void @check(i1 %ok162, ptr @sub_eq_twice_name)
  store i32 5, ptr @sub_eq_twice_cell
  %r163 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok163 = icmp eq i32 %r163, 20
  %m163 = load i32, ptr @sub_eq_twice_cell
  %mok163 = icmp eq i32 %m163, 4
  %ok163 = and i1 %rok163, %mok163
  call void @check(i1 %ok163, ptr @sub_eq_twice_name)
  store i32 5, ptr @sub_eq_twice_cell
  %r164 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok164 = icmp eq i32 %r164, 20
  %m164 = load i32, ptr @sub_eq_twice_cell
  %mok164 = icmp eq i32 %m164, 4
  %ok164 = and i1 %rok164, %mok164
  call void @check(i1 %ok164, ptr @sub_eq_twice_name)
  store i32 5, ptr @sub_eq_twice_cell
  %r165 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok165 = icmp eq i32 %r165, 20
  %m165 = load i32, ptr @sub_eq_twice_cell
  %mok165 = icmp eq i32 %m165, 4
  %ok165 = and i1 %rok165, %mok165
  call void @check(i1 %ok165, ptr @sub_eq_twice_name)
  store i32 5, ptr @sub_eq_twice_cell
  %r166 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok166 = icmp eq i32 %r166, 20
  %m166 = load i32, ptr @sub_eq_twice_cell
  %mok166 = icmp eq i32 %m166, 4
  %ok166 = and i1 %rok166, %mok166
  call void @check(i1 %ok166, ptr @sub_eq_twice_name)
  store i32 5, ptr @sub_eq_twice_cell
  %r167 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok167 = icmp eq i32 %r167, 20
  %m167 = load i32, ptr @sub_eq_twice_cell
  %mok167 = icmp eq i32 %m167, 4
  %ok167 = and i1 %rok167, %mok167
  call void @check(i1 %ok167, ptr @sub_eq_twice_name)
  store i32 5, ptr @sub_eq_twice_cell
  %r168 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok168 = icmp eq i32 %r168, 20
  %m168 = load i32, ptr @sub_eq_twice_cell
  %mok168 = icmp eq i32 %m168, 4
  %ok168 = and i1 %rok168, %mok168
  call void @check(i1 %ok168, ptr @sub_eq_twice_name)
  store i32 32, ptr @sub_eq_twice_cell
  %r169 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok169 = icmp eq i32 %r169, 20
  %m169 = load i32, ptr @sub_eq_twice_cell
  %mok169 = icmp eq i32 %m169, 31
  %ok169 = and i1 %rok169, %mok169
  call void @check(i1 %ok169, ptr @sub_eq_twice_name)
  store i32 32, ptr @sub_eq_twice_cell
  %r170 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok170 = icmp eq i32 %r170, 20
  %m170 = load i32, ptr @sub_eq_twice_cell
  %mok170 = icmp eq i32 %m170, 31
  %ok170 = and i1 %rok170, %mok170
  call void @check(i1 %ok170, ptr @sub_eq_twice_name)
  store i32 32, ptr @sub_eq_twice_cell
  %r171 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok171 = icmp eq i32 %r171, 20
  %m171 = load i32, ptr @sub_eq_twice_cell
  %mok171 = icmp eq i32 %m171, 31
  %ok171 = and i1 %rok171, %mok171
  call void @check(i1 %ok171, ptr @sub_eq_twice_name)
  store i32 32, ptr @sub_eq_twice_cell
  %r172 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok172 = icmp eq i32 %r172, 20
  %m172 = load i32, ptr @sub_eq_twice_cell
  %mok172 = icmp eq i32 %m172, 31
  %ok172 = and i1 %rok172, %mok172
  call void @check(i1 %ok172, ptr @sub_eq_twice_name)
  store i32 32, ptr @sub_eq_twice_cell
  %r173 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok173 = icmp eq i32 %r173, 20
  %m173 = load i32, ptr @sub_eq_twice_cell
  %mok173 = icmp eq i32 %m173, 31
  %ok173 = and i1 %rok173, %mok173
  call void @check(i1 %ok173, ptr @sub_eq_twice_name)
  store i32 32, ptr @sub_eq_twice_cell
  %r174 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok174 = icmp eq i32 %r174, 20
  %m174 = load i32, ptr @sub_eq_twice_cell
  %mok174 = icmp eq i32 %m174, 31
  %ok174 = and i1 %rok174, %mok174
  call void @check(i1 %ok174, ptr @sub_eq_twice_name)
  store i32 35, ptr @sub_eq_twice_cell
  %r175 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok175 = icmp eq i32 %r175, 20
  %m175 = load i32, ptr @sub_eq_twice_cell
  %mok175 = icmp eq i32 %m175, 34
  %ok175 = and i1 %rok175, %mok175
  call void @check(i1 %ok175, ptr @sub_eq_twice_name)
  store i32 35, ptr @sub_eq_twice_cell
  %r176 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok176 = icmp eq i32 %r176, 20
  %m176 = load i32, ptr @sub_eq_twice_cell
  %mok176 = icmp eq i32 %m176, 34
  %ok176 = and i1 %rok176, %mok176
  call void @check(i1 %ok176, ptr @sub_eq_twice_name)
  store i32 35, ptr @sub_eq_twice_cell
  %r177 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok177 = icmp eq i32 %r177, 20
  %m177 = load i32, ptr @sub_eq_twice_cell
  %mok177 = icmp eq i32 %m177, 34
  %ok177 = and i1 %rok177, %mok177
  call void @check(i1 %ok177, ptr @sub_eq_twice_name)
  store i32 35, ptr @sub_eq_twice_cell
  %r178 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok178 = icmp eq i32 %r178, 20
  %m178 = load i32, ptr @sub_eq_twice_cell
  %mok178 = icmp eq i32 %m178, 34
  %ok178 = and i1 %rok178, %mok178
  call void @check(i1 %ok178, ptr @sub_eq_twice_name)
  store i32 35, ptr @sub_eq_twice_cell
  %r179 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok179 = icmp eq i32 %r179, 20
  %m179 = load i32, ptr @sub_eq_twice_cell
  %mok179 = icmp eq i32 %m179, 34
  %ok179 = and i1 %rok179, %mok179
  call void @check(i1 %ok179, ptr @sub_eq_twice_name)
  store i32 35, ptr @sub_eq_twice_cell
  %r180 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok180 = icmp eq i32 %r180, 20
  %m180 = load i32, ptr @sub_eq_twice_cell
  %mok180 = icmp eq i32 %m180, 34
  %ok180 = and i1 %rok180, %mok180
  call void @check(i1 %ok180, ptr @sub_eq_twice_name)
  store i32 512, ptr @sub_eq_twice_cell
  %r181 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok181 = icmp eq i32 %r181, 20
  %m181 = load i32, ptr @sub_eq_twice_cell
  %mok181 = icmp eq i32 %m181, 511
  %ok181 = and i1 %rok181, %mok181
  call void @check(i1 %ok181, ptr @sub_eq_twice_name)
  store i32 512, ptr @sub_eq_twice_cell
  %r182 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok182 = icmp eq i32 %r182, 20
  %m182 = load i32, ptr @sub_eq_twice_cell
  %mok182 = icmp eq i32 %m182, 511
  %ok182 = and i1 %rok182, %mok182
  call void @check(i1 %ok182, ptr @sub_eq_twice_name)
  store i32 512, ptr @sub_eq_twice_cell
  %r183 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok183 = icmp eq i32 %r183, 20
  %m183 = load i32, ptr @sub_eq_twice_cell
  %mok183 = icmp eq i32 %m183, 511
  %ok183 = and i1 %rok183, %mok183
  call void @check(i1 %ok183, ptr @sub_eq_twice_name)
  store i32 512, ptr @sub_eq_twice_cell
  %r184 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok184 = icmp eq i32 %r184, 20
  %m184 = load i32, ptr @sub_eq_twice_cell
  %mok184 = icmp eq i32 %m184, 511
  %ok184 = and i1 %rok184, %mok184
  call void @check(i1 %ok184, ptr @sub_eq_twice_name)
  store i32 512, ptr @sub_eq_twice_cell
  %r185 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok185 = icmp eq i32 %r185, 20
  %m185 = load i32, ptr @sub_eq_twice_cell
  %mok185 = icmp eq i32 %m185, 511
  %ok185 = and i1 %rok185, %mok185
  call void @check(i1 %ok185, ptr @sub_eq_twice_name)
  store i32 512, ptr @sub_eq_twice_cell
  %r186 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok186 = icmp eq i32 %r186, 20
  %m186 = load i32, ptr @sub_eq_twice_cell
  %mok186 = icmp eq i32 %m186, 511
  %ok186 = and i1 %rok186, %mok186
  call void @check(i1 %ok186, ptr @sub_eq_twice_name)
  store i32 65536, ptr @sub_eq_twice_cell
  %r187 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok187 = icmp eq i32 %r187, 20
  %m187 = load i32, ptr @sub_eq_twice_cell
  %mok187 = icmp eq i32 %m187, 65535
  %ok187 = and i1 %rok187, %mok187
  call void @check(i1 %ok187, ptr @sub_eq_twice_name)
  store i32 65536, ptr @sub_eq_twice_cell
  %r188 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok188 = icmp eq i32 %r188, 20
  %m188 = load i32, ptr @sub_eq_twice_cell
  %mok188 = icmp eq i32 %m188, 65535
  %ok188 = and i1 %rok188, %mok188
  call void @check(i1 %ok188, ptr @sub_eq_twice_name)
  store i32 65536, ptr @sub_eq_twice_cell
  %r189 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok189 = icmp eq i32 %r189, 20
  %m189 = load i32, ptr @sub_eq_twice_cell
  %mok189 = icmp eq i32 %m189, 65535
  %ok189 = and i1 %rok189, %mok189
  call void @check(i1 %ok189, ptr @sub_eq_twice_name)
  store i32 65536, ptr @sub_eq_twice_cell
  %r190 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok190 = icmp eq i32 %r190, 20
  %m190 = load i32, ptr @sub_eq_twice_cell
  %mok190 = icmp eq i32 %m190, 65535
  %ok190 = and i1 %rok190, %mok190
  call void @check(i1 %ok190, ptr @sub_eq_twice_name)
  store i32 65536, ptr @sub_eq_twice_cell
  %r191 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok191 = icmp eq i32 %r191, 20
  %m191 = load i32, ptr @sub_eq_twice_cell
  %mok191 = icmp eq i32 %m191, 65535
  %ok191 = and i1 %rok191, %mok191
  call void @check(i1 %ok191, ptr @sub_eq_twice_name)
  store i32 65536, ptr @sub_eq_twice_cell
  %r192 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok192 = icmp eq i32 %r192, 20
  %m192 = load i32, ptr @sub_eq_twice_cell
  %mok192 = icmp eq i32 %m192, 65535
  %ok192 = and i1 %rok192, %mok192
  call void @check(i1 %ok192, ptr @sub_eq_twice_name)
  store i32 2147483647, ptr @sub_eq_twice_cell
  %r193 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok193 = icmp eq i32 %r193, 20
  %m193 = load i32, ptr @sub_eq_twice_cell
  %mok193 = icmp eq i32 %m193, 2147483646
  %ok193 = and i1 %rok193, %mok193
  call void @check(i1 %ok193, ptr @sub_eq_twice_name)
  store i32 2147483647, ptr @sub_eq_twice_cell
  %r194 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok194 = icmp eq i32 %r194, 20
  %m194 = load i32, ptr @sub_eq_twice_cell
  %mok194 = icmp eq i32 %m194, 2147483646
  %ok194 = and i1 %rok194, %mok194
  call void @check(i1 %ok194, ptr @sub_eq_twice_name)
  store i32 2147483647, ptr @sub_eq_twice_cell
  %r195 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok195 = icmp eq i32 %r195, 20
  %m195 = load i32, ptr @sub_eq_twice_cell
  %mok195 = icmp eq i32 %m195, 2147483646
  %ok195 = and i1 %rok195, %mok195
  call void @check(i1 %ok195, ptr @sub_eq_twice_name)
  store i32 2147483647, ptr @sub_eq_twice_cell
  %r196 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok196 = icmp eq i32 %r196, 20
  %m196 = load i32, ptr @sub_eq_twice_cell
  %mok196 = icmp eq i32 %m196, 2147483646
  %ok196 = and i1 %rok196, %mok196
  call void @check(i1 %ok196, ptr @sub_eq_twice_name)
  store i32 2147483647, ptr @sub_eq_twice_cell
  %r197 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok197 = icmp eq i32 %r197, 20
  %m197 = load i32, ptr @sub_eq_twice_cell
  %mok197 = icmp eq i32 %m197, 2147483646
  %ok197 = and i1 %rok197, %mok197
  call void @check(i1 %ok197, ptr @sub_eq_twice_name)
  store i32 2147483647, ptr @sub_eq_twice_cell
  %r198 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok198 = icmp eq i32 %r198, 20
  %m198 = load i32, ptr @sub_eq_twice_cell
  %mok198 = icmp eq i32 %m198, 2147483646
  %ok198 = and i1 %rok198, %mok198
  call void @check(i1 %ok198, ptr @sub_eq_twice_name)
  store i32 -2147483648, ptr @sub_eq_twice_cell
  %r199 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok199 = icmp eq i32 %r199, 20
  %m199 = load i32, ptr @sub_eq_twice_cell
  %mok199 = icmp eq i32 %m199, 2147483647
  %ok199 = and i1 %rok199, %mok199
  call void @check(i1 %ok199, ptr @sub_eq_twice_name)
  store i32 -2147483648, ptr @sub_eq_twice_cell
  %r200 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok200 = icmp eq i32 %r200, 20
  %m200 = load i32, ptr @sub_eq_twice_cell
  %mok200 = icmp eq i32 %m200, 2147483647
  %ok200 = and i1 %rok200, %mok200
  call void @check(i1 %ok200, ptr @sub_eq_twice_name)
  store i32 -2147483648, ptr @sub_eq_twice_cell
  %r201 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok201 = icmp eq i32 %r201, 20
  %m201 = load i32, ptr @sub_eq_twice_cell
  %mok201 = icmp eq i32 %m201, 2147483647
  %ok201 = and i1 %rok201, %mok201
  call void @check(i1 %ok201, ptr @sub_eq_twice_name)
  store i32 -2147483648, ptr @sub_eq_twice_cell
  %r202 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok202 = icmp eq i32 %r202, 20
  %m202 = load i32, ptr @sub_eq_twice_cell
  %mok202 = icmp eq i32 %m202, 2147483647
  %ok202 = and i1 %rok202, %mok202
  call void @check(i1 %ok202, ptr @sub_eq_twice_name)
  store i32 -2147483648, ptr @sub_eq_twice_cell
  %r203 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok203 = icmp eq i32 %r203, 20
  %m203 = load i32, ptr @sub_eq_twice_cell
  %mok203 = icmp eq i32 %m203, 2147483647
  %ok203 = and i1 %rok203, %mok203
  call void @check(i1 %ok203, ptr @sub_eq_twice_name)
  store i32 -2147483648, ptr @sub_eq_twice_cell
  %r204 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok204 = icmp eq i32 %r204, 20
  %m204 = load i32, ptr @sub_eq_twice_cell
  %mok204 = icmp eq i32 %m204, 2147483647
  %ok204 = and i1 %rok204, %mok204
  call void @check(i1 %ok204, ptr @sub_eq_twice_name)
  store i32 -2147483647, ptr @sub_eq_twice_cell
  %r205 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok205 = icmp eq i32 %r205, 20
  %m205 = load i32, ptr @sub_eq_twice_cell
  %mok205 = icmp eq i32 %m205, -2147483648
  %ok205 = and i1 %rok205, %mok205
  call void @check(i1 %ok205, ptr @sub_eq_twice_name)
  store i32 -2147483647, ptr @sub_eq_twice_cell
  %r206 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok206 = icmp eq i32 %r206, 20
  %m206 = load i32, ptr @sub_eq_twice_cell
  %mok206 = icmp eq i32 %m206, -2147483648
  %ok206 = and i1 %rok206, %mok206
  call void @check(i1 %ok206, ptr @sub_eq_twice_name)
  store i32 -2147483647, ptr @sub_eq_twice_cell
  %r207 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok207 = icmp eq i32 %r207, 20
  %m207 = load i32, ptr @sub_eq_twice_cell
  %mok207 = icmp eq i32 %m207, -2147483648
  %ok207 = and i1 %rok207, %mok207
  call void @check(i1 %ok207, ptr @sub_eq_twice_name)
  store i32 -2147483647, ptr @sub_eq_twice_cell
  %r208 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok208 = icmp eq i32 %r208, 20
  %m208 = load i32, ptr @sub_eq_twice_cell
  %mok208 = icmp eq i32 %m208, -2147483648
  %ok208 = and i1 %rok208, %mok208
  call void @check(i1 %ok208, ptr @sub_eq_twice_name)
  store i32 -2147483647, ptr @sub_eq_twice_cell
  %r209 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok209 = icmp eq i32 %r209, 20
  %m209 = load i32, ptr @sub_eq_twice_cell
  %mok209 = icmp eq i32 %m209, -2147483648
  %ok209 = and i1 %rok209, %mok209
  call void @check(i1 %ok209, ptr @sub_eq_twice_name)
  store i32 -2147483647, ptr @sub_eq_twice_cell
  %r210 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok210 = icmp eq i32 %r210, 20
  %m210 = load i32, ptr @sub_eq_twice_cell
  %mok210 = icmp eq i32 %m210, -2147483648
  %ok210 = and i1 %rok210, %mok210
  call void @check(i1 %ok210, ptr @sub_eq_twice_name)
  store i32 -1, ptr @sub_eq_twice_cell
  %r211 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 0, i1 false)
  %rok211 = icmp eq i32 %r211, 20
  %m211 = load i32, ptr @sub_eq_twice_cell
  %mok211 = icmp eq i32 %m211, -2
  %ok211 = and i1 %rok211, %mok211
  call void @check(i1 %ok211, ptr @sub_eq_twice_name)
  store i32 -1, ptr @sub_eq_twice_cell
  %r212 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2, i1 true)
  %rok212 = icmp eq i32 %r212, 20
  %m212 = load i32, ptr @sub_eq_twice_cell
  %mok212 = icmp eq i32 %m212, -2
  %ok212 = and i1 %rok212, %mok212
  call void @check(i1 %ok212, ptr @sub_eq_twice_name)
  store i32 -1, ptr @sub_eq_twice_cell
  %r213 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 32, i1 false)
  %rok213 = icmp eq i32 %r213, 20
  %m213 = load i32, ptr @sub_eq_twice_cell
  %mok213 = icmp eq i32 %m213, -2
  %ok213 = and i1 %rok213, %mok213
  call void @check(i1 %ok213, ptr @sub_eq_twice_name)
  store i32 -1, ptr @sub_eq_twice_cell
  %r214 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 512, i1 true)
  %rok214 = icmp eq i32 %r214, 20
  %m214 = load i32, ptr @sub_eq_twice_cell
  %mok214 = icmp eq i32 %m214, -2
  %ok214 = and i1 %rok214, %mok214
  call void @check(i1 %ok214, ptr @sub_eq_twice_name)
  store i32 -1, ptr @sub_eq_twice_cell
  %r215 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 2147483647, i1 false)
  %rok215 = icmp eq i32 %r215, 20
  %m215 = load i32, ptr @sub_eq_twice_cell
  %mok215 = icmp eq i32 %m215, -2
  %ok215 = and i1 %rok215, %mok215
  call void @check(i1 %ok215, ptr @sub_eq_twice_name)
  store i32 -1, ptr @sub_eq_twice_cell
  %r216 = call i32 @sub_eq_twice(ptr @sub_eq_twice_cell, i32 -2147483647, i1 true)
  %rok216 = icmp eq i32 %r216, 20
  %m216 = load i32, ptr @sub_eq_twice_cell
  %mok216 = icmp eq i32 %m216, -2
  %ok216 = and i1 %rok216, %mok216
  call void @check(i1 %ok216, ptr @sub_eq_twice_name)
  store i64 0, ptr @add_slt_call_cell
  %r217 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok217 = icmp eq i32 %r217, 20
  %m217 = load i64, ptr @add_slt_call_cell
  %mok217 = icmp eq i64 %m217, 0
  %ok217 = and i1 %rok217, %mok217
  call void @check(i1 %ok217, ptr @add_slt_call_name)
  store i64 0, ptr @add_slt_call_cell
  %r218 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok218 = icmp eq i32 %r218, 20
  %m218 = load i64, ptr @add_slt_call_cell
  %mok218 = icmp eq i64 %m218, 2
  %ok218 = and i1 %rok218, %mok218
  call void @check(i1 %ok218, ptr @add_slt_call_name)
  store i64 0, ptr @add_slt_call_cell
  %r219 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok219 = icmp eq i32 %r219, 20
  %m219 = load i64, ptr @add_slt_call_cell
  %mok219 = icmp eq i64 %m219, 32
  %ok219 = and i1 %rok219, %mok219
  call void @check(i1 %ok219, ptr @add_slt_call_name)
  store i64 0, ptr @add_slt_call_cell
  %r220 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok220 = icmp eq i32 %r220, 20
  %m220 = load i64, ptr @add_slt_call_cell
  %mok220 = icmp eq i64 %m220, 512
  %ok220 = and i1 %rok220, %mok220
  call void @check(i1 %ok220, ptr @add_slt_call_name)
  store i64 0, ptr @add_slt_call_cell
  %r221 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok221 = icmp eq i32 %r221, 20
  %m221 = load i64, ptr @add_slt_call_cell
  %mok221 = icmp eq i64 %m221, 9223372036854775807
  %ok221 = and i1 %rok221, %mok221
  call void @check(i1 %ok221, ptr @add_slt_call_name)
  store i64 0, ptr @add_slt_call_cell
  %r222 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok222 = icmp eq i32 %r222, 10
  %m222 = load i64, ptr @add_slt_call_cell
  %mok222 = icmp eq i64 %m222, -9223372036854775807
  %ok222 = and i1 %rok222, %mok222
  call void @check(i1 %ok222, ptr @add_slt_call_name)
  store i64 1, ptr @add_slt_call_cell
  %r223 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok223 = icmp eq i32 %r223, 20
  %m223 = load i64, ptr @add_slt_call_cell
  %mok223 = icmp eq i64 %m223, 1
  %ok223 = and i1 %rok223, %mok223
  call void @check(i1 %ok223, ptr @add_slt_call_name)
  store i64 1, ptr @add_slt_call_cell
  %r224 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok224 = icmp eq i32 %r224, 20
  %m224 = load i64, ptr @add_slt_call_cell
  %mok224 = icmp eq i64 %m224, 3
  %ok224 = and i1 %rok224, %mok224
  call void @check(i1 %ok224, ptr @add_slt_call_name)
  store i64 1, ptr @add_slt_call_cell
  %r225 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok225 = icmp eq i32 %r225, 20
  %m225 = load i64, ptr @add_slt_call_cell
  %mok225 = icmp eq i64 %m225, 33
  %ok225 = and i1 %rok225, %mok225
  call void @check(i1 %ok225, ptr @add_slt_call_name)
  store i64 1, ptr @add_slt_call_cell
  %r226 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok226 = icmp eq i32 %r226, 20
  %m226 = load i64, ptr @add_slt_call_cell
  %mok226 = icmp eq i64 %m226, 513
  %ok226 = and i1 %rok226, %mok226
  call void @check(i1 %ok226, ptr @add_slt_call_name)
  store i64 1, ptr @add_slt_call_cell
  %r227 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok227 = icmp eq i32 %r227, 10
  %m227 = load i64, ptr @add_slt_call_cell
  %mok227 = icmp eq i64 %m227, -9223372036854775808
  %ok227 = and i1 %rok227, %mok227
  call void @check(i1 %ok227, ptr @add_slt_call_name)
  store i64 1, ptr @add_slt_call_cell
  %r228 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok228 = icmp eq i32 %r228, 10
  %m228 = load i64, ptr @add_slt_call_cell
  %mok228 = icmp eq i64 %m228, -9223372036854775806
  %ok228 = and i1 %rok228, %mok228
  call void @check(i1 %ok228, ptr @add_slt_call_name)
  store i64 2, ptr @add_slt_call_cell
  %r229 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok229 = icmp eq i32 %r229, 20
  %m229 = load i64, ptr @add_slt_call_cell
  %mok229 = icmp eq i64 %m229, 2
  %ok229 = and i1 %rok229, %mok229
  call void @check(i1 %ok229, ptr @add_slt_call_name)
  store i64 2, ptr @add_slt_call_cell
  %r230 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok230 = icmp eq i32 %r230, 20
  %m230 = load i64, ptr @add_slt_call_cell
  %mok230 = icmp eq i64 %m230, 4
  %ok230 = and i1 %rok230, %mok230
  call void @check(i1 %ok230, ptr @add_slt_call_name)
  store i64 2, ptr @add_slt_call_cell
  %r231 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok231 = icmp eq i32 %r231, 20
  %m231 = load i64, ptr @add_slt_call_cell
  %mok231 = icmp eq i64 %m231, 34
  %ok231 = and i1 %rok231, %mok231
  call void @check(i1 %ok231, ptr @add_slt_call_name)
  store i64 2, ptr @add_slt_call_cell
  %r232 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok232 = icmp eq i32 %r232, 20
  %m232 = load i64, ptr @add_slt_call_cell
  %mok232 = icmp eq i64 %m232, 514
  %ok232 = and i1 %rok232, %mok232
  call void @check(i1 %ok232, ptr @add_slt_call_name)
  store i64 2, ptr @add_slt_call_cell
  %r233 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok233 = icmp eq i32 %r233, 10
  %m233 = load i64, ptr @add_slt_call_cell
  %mok233 = icmp eq i64 %m233, -9223372036854775807
  %ok233 = and i1 %rok233, %mok233
  call void @check(i1 %ok233, ptr @add_slt_call_name)
  store i64 2, ptr @add_slt_call_cell
  %r234 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok234 = icmp eq i32 %r234, 10
  %m234 = load i64, ptr @add_slt_call_cell
  %mok234 = icmp eq i64 %m234, -9223372036854775805
  %ok234 = and i1 %rok234, %mok234
  call void @check(i1 %ok234, ptr @add_slt_call_name)
  store i64 5, ptr @add_slt_call_cell
  %r235 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok235 = icmp eq i32 %r235, 20
  %m235 = load i64, ptr @add_slt_call_cell
  %mok235 = icmp eq i64 %m235, 5
  %ok235 = and i1 %rok235, %mok235
  call void @check(i1 %ok235, ptr @add_slt_call_name)
  store i64 5, ptr @add_slt_call_cell
  %r236 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok236 = icmp eq i32 %r236, 20
  %m236 = load i64, ptr @add_slt_call_cell
  %mok236 = icmp eq i64 %m236, 7
  %ok236 = and i1 %rok236, %mok236
  call void @check(i1 %ok236, ptr @add_slt_call_name)
  store i64 5, ptr @add_slt_call_cell
  %r237 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok237 = icmp eq i32 %r237, 20
  %m237 = load i64, ptr @add_slt_call_cell
  %mok237 = icmp eq i64 %m237, 37
  %ok237 = and i1 %rok237, %mok237
  call void @check(i1 %ok237, ptr @add_slt_call_name)
  store i64 5, ptr @add_slt_call_cell
  %r238 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok238 = icmp eq i32 %r238, 20
  %m238 = load i64, ptr @add_slt_call_cell
  %mok238 = icmp eq i64 %m238, 517
  %ok238 = and i1 %rok238, %mok238
  call void @check(i1 %ok238, ptr @add_slt_call_name)
  store i64 5, ptr @add_slt_call_cell
  %r239 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok239 = icmp eq i32 %r239, 10
  %m239 = load i64, ptr @add_slt_call_cell
  %mok239 = icmp eq i64 %m239, -9223372036854775804
  %ok239 = and i1 %rok239, %mok239
  call void @check(i1 %ok239, ptr @add_slt_call_name)
  store i64 5, ptr @add_slt_call_cell
  %r240 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok240 = icmp eq i32 %r240, 10
  %m240 = load i64, ptr @add_slt_call_cell
  %mok240 = icmp eq i64 %m240, -9223372036854775802
  %ok240 = and i1 %rok240, %mok240
  call void @check(i1 %ok240, ptr @add_slt_call_name)
  store i64 32, ptr @add_slt_call_cell
  %r241 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok241 = icmp eq i32 %r241, 20
  %m241 = load i64, ptr @add_slt_call_cell
  %mok241 = icmp eq i64 %m241, 32
  %ok241 = and i1 %rok241, %mok241
  call void @check(i1 %ok241, ptr @add_slt_call_name)
  store i64 32, ptr @add_slt_call_cell
  %r242 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok242 = icmp eq i32 %r242, 20
  %m242 = load i64, ptr @add_slt_call_cell
  %mok242 = icmp eq i64 %m242, 34
  %ok242 = and i1 %rok242, %mok242
  call void @check(i1 %ok242, ptr @add_slt_call_name)
  store i64 32, ptr @add_slt_call_cell
  %r243 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok243 = icmp eq i32 %r243, 20
  %m243 = load i64, ptr @add_slt_call_cell
  %mok243 = icmp eq i64 %m243, 64
  %ok243 = and i1 %rok243, %mok243
  call void @check(i1 %ok243, ptr @add_slt_call_name)
  store i64 32, ptr @add_slt_call_cell
  %r244 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok244 = icmp eq i32 %r244, 20
  %m244 = load i64, ptr @add_slt_call_cell
  %mok244 = icmp eq i64 %m244, 544
  %ok244 = and i1 %rok244, %mok244
  call void @check(i1 %ok244, ptr @add_slt_call_name)
  store i64 32, ptr @add_slt_call_cell
  %r245 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok245 = icmp eq i32 %r245, 10
  %m245 = load i64, ptr @add_slt_call_cell
  %mok245 = icmp eq i64 %m245, -9223372036854775777
  %ok245 = and i1 %rok245, %mok245
  call void @check(i1 %ok245, ptr @add_slt_call_name)
  store i64 32, ptr @add_slt_call_cell
  %r246 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok246 = icmp eq i32 %r246, 10
  %m246 = load i64, ptr @add_slt_call_cell
  %mok246 = icmp eq i64 %m246, -9223372036854775775
  %ok246 = and i1 %rok246, %mok246
  call void @check(i1 %ok246, ptr @add_slt_call_name)
  store i64 35, ptr @add_slt_call_cell
  %r247 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok247 = icmp eq i32 %r247, 20
  %m247 = load i64, ptr @add_slt_call_cell
  %mok247 = icmp eq i64 %m247, 35
  %ok247 = and i1 %rok247, %mok247
  call void @check(i1 %ok247, ptr @add_slt_call_name)
  store i64 35, ptr @add_slt_call_cell
  %r248 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok248 = icmp eq i32 %r248, 20
  %m248 = load i64, ptr @add_slt_call_cell
  %mok248 = icmp eq i64 %m248, 37
  %ok248 = and i1 %rok248, %mok248
  call void @check(i1 %ok248, ptr @add_slt_call_name)
  store i64 35, ptr @add_slt_call_cell
  %r249 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok249 = icmp eq i32 %r249, 20
  %m249 = load i64, ptr @add_slt_call_cell
  %mok249 = icmp eq i64 %m249, 67
  %ok249 = and i1 %rok249, %mok249
  call void @check(i1 %ok249, ptr @add_slt_call_name)
  store i64 35, ptr @add_slt_call_cell
  %r250 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok250 = icmp eq i32 %r250, 20
  %m250 = load i64, ptr @add_slt_call_cell
  %mok250 = icmp eq i64 %m250, 547
  %ok250 = and i1 %rok250, %mok250
  call void @check(i1 %ok250, ptr @add_slt_call_name)
  store i64 35, ptr @add_slt_call_cell
  %r251 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok251 = icmp eq i32 %r251, 10
  %m251 = load i64, ptr @add_slt_call_cell
  %mok251 = icmp eq i64 %m251, -9223372036854775774
  %ok251 = and i1 %rok251, %mok251
  call void @check(i1 %ok251, ptr @add_slt_call_name)
  store i64 35, ptr @add_slt_call_cell
  %r252 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok252 = icmp eq i32 %r252, 10
  %m252 = load i64, ptr @add_slt_call_cell
  %mok252 = icmp eq i64 %m252, -9223372036854775772
  %ok252 = and i1 %rok252, %mok252
  call void @check(i1 %ok252, ptr @add_slt_call_name)
  store i64 512, ptr @add_slt_call_cell
  %r253 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok253 = icmp eq i32 %r253, 20
  %m253 = load i64, ptr @add_slt_call_cell
  %mok253 = icmp eq i64 %m253, 512
  %ok253 = and i1 %rok253, %mok253
  call void @check(i1 %ok253, ptr @add_slt_call_name)
  store i64 512, ptr @add_slt_call_cell
  %r254 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok254 = icmp eq i32 %r254, 20
  %m254 = load i64, ptr @add_slt_call_cell
  %mok254 = icmp eq i64 %m254, 514
  %ok254 = and i1 %rok254, %mok254
  call void @check(i1 %ok254, ptr @add_slt_call_name)
  store i64 512, ptr @add_slt_call_cell
  %r255 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok255 = icmp eq i32 %r255, 20
  %m255 = load i64, ptr @add_slt_call_cell
  %mok255 = icmp eq i64 %m255, 544
  %ok255 = and i1 %rok255, %mok255
  call void @check(i1 %ok255, ptr @add_slt_call_name)
  store i64 512, ptr @add_slt_call_cell
  %r256 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok256 = icmp eq i32 %r256, 20
  %m256 = load i64, ptr @add_slt_call_cell
  %mok256 = icmp eq i64 %m256, 1024
  %ok256 = and i1 %rok256, %mok256
  call void @check(i1 %ok256, ptr @add_slt_call_name)
  store i64 512, ptr @add_slt_call_cell
  %r257 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok257 = icmp eq i32 %r257, 10
  %m257 = load i64, ptr @add_slt_call_cell
  %mok257 = icmp eq i64 %m257, -9223372036854775297
  %ok257 = and i1 %rok257, %mok257
  call void @check(i1 %ok257, ptr @add_slt_call_name)
  store i64 512, ptr @add_slt_call_cell
  %r258 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok258 = icmp eq i32 %r258, 10
  %m258 = load i64, ptr @add_slt_call_cell
  %mok258 = icmp eq i64 %m258, -9223372036854775295
  %ok258 = and i1 %rok258, %mok258
  call void @check(i1 %ok258, ptr @add_slt_call_name)
  store i64 4294967296, ptr @add_slt_call_cell
  %r259 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok259 = icmp eq i32 %r259, 20
  %m259 = load i64, ptr @add_slt_call_cell
  %mok259 = icmp eq i64 %m259, 4294967296
  %ok259 = and i1 %rok259, %mok259
  call void @check(i1 %ok259, ptr @add_slt_call_name)
  store i64 4294967296, ptr @add_slt_call_cell
  %r260 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok260 = icmp eq i32 %r260, 20
  %m260 = load i64, ptr @add_slt_call_cell
  %mok260 = icmp eq i64 %m260, 4294967298
  %ok260 = and i1 %rok260, %mok260
  call void @check(i1 %ok260, ptr @add_slt_call_name)
  store i64 4294967296, ptr @add_slt_call_cell
  %r261 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok261 = icmp eq i32 %r261, 20
  %m261 = load i64, ptr @add_slt_call_cell
  %mok261 = icmp eq i64 %m261, 4294967328
  %ok261 = and i1 %rok261, %mok261
  call void @check(i1 %ok261, ptr @add_slt_call_name)
  store i64 4294967296, ptr @add_slt_call_cell
  %r262 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok262 = icmp eq i32 %r262, 20
  %m262 = load i64, ptr @add_slt_call_cell
  %mok262 = icmp eq i64 %m262, 4294967808
  %ok262 = and i1 %rok262, %mok262
  call void @check(i1 %ok262, ptr @add_slt_call_name)
  store i64 4294967296, ptr @add_slt_call_cell
  %r263 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok263 = icmp eq i32 %r263, 10
  %m263 = load i64, ptr @add_slt_call_cell
  %mok263 = icmp eq i64 %m263, -9223372032559808513
  %ok263 = and i1 %rok263, %mok263
  call void @check(i1 %ok263, ptr @add_slt_call_name)
  store i64 4294967296, ptr @add_slt_call_cell
  %r264 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok264 = icmp eq i32 %r264, 10
  %m264 = load i64, ptr @add_slt_call_cell
  %mok264 = icmp eq i64 %m264, -9223372032559808511
  %ok264 = and i1 %rok264, %mok264
  call void @check(i1 %ok264, ptr @add_slt_call_name)
  store i64 9223372036854775807, ptr @add_slt_call_cell
  %r265 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok265 = icmp eq i32 %r265, 20
  %m265 = load i64, ptr @add_slt_call_cell
  %mok265 = icmp eq i64 %m265, 9223372036854775807
  %ok265 = and i1 %rok265, %mok265
  call void @check(i1 %ok265, ptr @add_slt_call_name)
  store i64 9223372036854775807, ptr @add_slt_call_cell
  %r266 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok266 = icmp eq i32 %r266, 10
  %m266 = load i64, ptr @add_slt_call_cell
  %mok266 = icmp eq i64 %m266, -9223372036854775807
  %ok266 = and i1 %rok266, %mok266
  call void @check(i1 %ok266, ptr @add_slt_call_name)
  store i64 9223372036854775807, ptr @add_slt_call_cell
  %r267 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok267 = icmp eq i32 %r267, 10
  %m267 = load i64, ptr @add_slt_call_cell
  %mok267 = icmp eq i64 %m267, -9223372036854775777
  %ok267 = and i1 %rok267, %mok267
  call void @check(i1 %ok267, ptr @add_slt_call_name)
  store i64 9223372036854775807, ptr @add_slt_call_cell
  %r268 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok268 = icmp eq i32 %r268, 10
  %m268 = load i64, ptr @add_slt_call_cell
  %mok268 = icmp eq i64 %m268, -9223372036854775297
  %ok268 = and i1 %rok268, %mok268
  call void @check(i1 %ok268, ptr @add_slt_call_name)
  store i64 9223372036854775807, ptr @add_slt_call_cell
  %r269 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok269 = icmp eq i32 %r269, 10
  %m269 = load i64, ptr @add_slt_call_cell
  %mok269 = icmp eq i64 %m269, -2
  %ok269 = and i1 %rok269, %mok269
  call void @check(i1 %ok269, ptr @add_slt_call_name)
  store i64 9223372036854775807, ptr @add_slt_call_cell
  %r270 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok270 = icmp eq i32 %r270, 20
  %m270 = load i64, ptr @add_slt_call_cell
  %mok270 = icmp eq i64 %m270, 0
  %ok270 = and i1 %rok270, %mok270
  call void @check(i1 %ok270, ptr @add_slt_call_name)
  store i64 -9223372036854775808, ptr @add_slt_call_cell
  %r271 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok271 = icmp eq i32 %r271, 10
  %m271 = load i64, ptr @add_slt_call_cell
  %mok271 = icmp eq i64 %m271, -9223372036854775808
  %ok271 = and i1 %rok271, %mok271
  call void @check(i1 %ok271, ptr @add_slt_call_name)
  store i64 -9223372036854775808, ptr @add_slt_call_cell
  %r272 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok272 = icmp eq i32 %r272, 10
  %m272 = load i64, ptr @add_slt_call_cell
  %mok272 = icmp eq i64 %m272, -9223372036854775806
  %ok272 = and i1 %rok272, %mok272
  call void @check(i1 %ok272, ptr @add_slt_call_name)
  store i64 -9223372036854775808, ptr @add_slt_call_cell
  %r273 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok273 = icmp eq i32 %r273, 10
  %m273 = load i64, ptr @add_slt_call_cell
  %mok273 = icmp eq i64 %m273, -9223372036854775776
  %ok273 = and i1 %rok273, %mok273
  call void @check(i1 %ok273, ptr @add_slt_call_name)
  store i64 -9223372036854775808, ptr @add_slt_call_cell
  %r274 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok274 = icmp eq i32 %r274, 10
  %m274 = load i64, ptr @add_slt_call_cell
  %mok274 = icmp eq i64 %m274, -9223372036854775296
  %ok274 = and i1 %rok274, %mok274
  call void @check(i1 %ok274, ptr @add_slt_call_name)
  store i64 -9223372036854775808, ptr @add_slt_call_cell
  %r275 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok275 = icmp eq i32 %r275, 10
  %m275 = load i64, ptr @add_slt_call_cell
  %mok275 = icmp eq i64 %m275, -1
  %ok275 = and i1 %rok275, %mok275
  call void @check(i1 %ok275, ptr @add_slt_call_name)
  store i64 -9223372036854775808, ptr @add_slt_call_cell
  %r276 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok276 = icmp eq i32 %r276, 20
  %m276 = load i64, ptr @add_slt_call_cell
  %mok276 = icmp eq i64 %m276, 1
  %ok276 = and i1 %rok276, %mok276
  call void @check(i1 %ok276, ptr @add_slt_call_name)
  store i64 -9223372036854775807, ptr @add_slt_call_cell
  %r277 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok277 = icmp eq i32 %r277, 10
  %m277 = load i64, ptr @add_slt_call_cell
  %mok277 = icmp eq i64 %m277, -9223372036854775807
  %ok277 = and i1 %rok277, %mok277
  call void @check(i1 %ok277, ptr @add_slt_call_name)
  store i64 -9223372036854775807, ptr @add_slt_call_cell
  %r278 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok278 = icmp eq i32 %r278, 10
  %m278 = load i64, ptr @add_slt_call_cell
  %mok278 = icmp eq i64 %m278, -9223372036854775805
  %ok278 = and i1 %rok278, %mok278
  call void @check(i1 %ok278, ptr @add_slt_call_name)
  store i64 -9223372036854775807, ptr @add_slt_call_cell
  %r279 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok279 = icmp eq i32 %r279, 10
  %m279 = load i64, ptr @add_slt_call_cell
  %mok279 = icmp eq i64 %m279, -9223372036854775775
  %ok279 = and i1 %rok279, %mok279
  call void @check(i1 %ok279, ptr @add_slt_call_name)
  store i64 -9223372036854775807, ptr @add_slt_call_cell
  %r280 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok280 = icmp eq i32 %r280, 10
  %m280 = load i64, ptr @add_slt_call_cell
  %mok280 = icmp eq i64 %m280, -9223372036854775295
  %ok280 = and i1 %rok280, %mok280
  call void @check(i1 %ok280, ptr @add_slt_call_name)
  store i64 -9223372036854775807, ptr @add_slt_call_cell
  %r281 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok281 = icmp eq i32 %r281, 20
  %m281 = load i64, ptr @add_slt_call_cell
  %mok281 = icmp eq i64 %m281, 0
  %ok281 = and i1 %rok281, %mok281
  call void @check(i1 %ok281, ptr @add_slt_call_name)
  store i64 -9223372036854775807, ptr @add_slt_call_cell
  %r282 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok282 = icmp eq i32 %r282, 20
  %m282 = load i64, ptr @add_slt_call_cell
  %mok282 = icmp eq i64 %m282, 2
  %ok282 = and i1 %rok282, %mok282
  call void @check(i1 %ok282, ptr @add_slt_call_name)
  store i64 -1, ptr @add_slt_call_cell
  %r283 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 0, i1 false)
  %rok283 = icmp eq i32 %r283, 10
  %m283 = load i64, ptr @add_slt_call_cell
  %mok283 = icmp eq i64 %m283, -1
  %ok283 = and i1 %rok283, %mok283
  call void @check(i1 %ok283, ptr @add_slt_call_name)
  store i64 -1, ptr @add_slt_call_cell
  %r284 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 2, i1 true)
  %rok284 = icmp eq i32 %r284, 20
  %m284 = load i64, ptr @add_slt_call_cell
  %mok284 = icmp eq i64 %m284, 1
  %ok284 = and i1 %rok284, %mok284
  call void @check(i1 %ok284, ptr @add_slt_call_name)
  store i64 -1, ptr @add_slt_call_cell
  %r285 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 32, i1 false)
  %rok285 = icmp eq i32 %r285, 20
  %m285 = load i64, ptr @add_slt_call_cell
  %mok285 = icmp eq i64 %m285, 31
  %ok285 = and i1 %rok285, %mok285
  call void @check(i1 %ok285, ptr @add_slt_call_name)
  store i64 -1, ptr @add_slt_call_cell
  %r286 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 512, i1 true)
  %rok286 = icmp eq i32 %r286, 20
  %m286 = load i64, ptr @add_slt_call_cell
  %mok286 = icmp eq i64 %m286, 511
  %ok286 = and i1 %rok286, %mok286
  call void @check(i1 %ok286, ptr @add_slt_call_name)
  store i64 -1, ptr @add_slt_call_cell
  %r287 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 9223372036854775807, i1 false)
  %rok287 = icmp eq i32 %r287, 20
  %m287 = load i64, ptr @add_slt_call_cell
  %mok287 = icmp eq i64 %m287, 9223372036854775806
  %ok287 = and i1 %rok287, %mok287
  call void @check(i1 %ok287, ptr @add_slt_call_name)
  store i64 -1, ptr @add_slt_call_cell
  %r288 = call i32 @add_slt_call(ptr @add_slt_call_cell, i64 -9223372036854775807, i1 true)
  %rok288 = icmp eq i32 %r288, 10
  %m288 = load i64, ptr @add_slt_call_cell
  %mok288 = icmp eq i64 %m288, -9223372036854775808
  %ok288 = and i1 %rok288, %mok288
  call void @check(i1 %ok288, ptr @add_slt_call_name)
  store i64 0, ptr @add_slt_join_cell
  %r289 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok289 = icmp eq i32 %r289, 20
  %m289 = load i64, ptr @add_slt_join_cell
  %mok289 = icmp eq i64 %m289, 0
  %ok289 = and i1 %rok289, %mok289
  call void @check(i1 %ok289, ptr @add_slt_join_name)
  store i64 0, ptr @add_slt_join_cell
  %r290 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok290 = icmp eq i32 %r290, 20
  %m290 = load i64, ptr @add_slt_join_cell
  %mok290 = icmp eq i64 %m290, 2
  %ok290 = and i1 %rok290, %mok290
  call void @check(i1 %ok290, ptr @add_slt_join_name)
  store i64 0, ptr @add_slt_join_cell
  %r291 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok291 = icmp eq i32 %r291, 20
  %m291 = load i64, ptr @add_slt_join_cell
  %mok291 = icmp eq i64 %m291, 32
  %ok291 = and i1 %rok291, %mok291
  call void @check(i1 %ok291, ptr @add_slt_join_name)
  store i64 0, ptr @add_slt_join_cell
  %r292 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok292 = icmp eq i32 %r292, 20
  %m292 = load i64, ptr @add_slt_join_cell
  %mok292 = icmp eq i64 %m292, 512
  %ok292 = and i1 %rok292, %mok292
  call void @check(i1 %ok292, ptr @add_slt_join_name)
  store i64 0, ptr @add_slt_join_cell
  %r293 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok293 = icmp eq i32 %r293, 20
  %m293 = load i64, ptr @add_slt_join_cell
  %mok293 = icmp eq i64 %m293, 9223372036854775807
  %ok293 = and i1 %rok293, %mok293
  call void @check(i1 %ok293, ptr @add_slt_join_name)
  store i64 0, ptr @add_slt_join_cell
  %r294 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok294 = icmp eq i32 %r294, 10
  %m294 = load i64, ptr @add_slt_join_cell
  %mok294 = icmp eq i64 %m294, -9223372036854775807
  %ok294 = and i1 %rok294, %mok294
  call void @check(i1 %ok294, ptr @add_slt_join_name)
  store i64 1, ptr @add_slt_join_cell
  %r295 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok295 = icmp eq i32 %r295, 20
  %m295 = load i64, ptr @add_slt_join_cell
  %mok295 = icmp eq i64 %m295, 1
  %ok295 = and i1 %rok295, %mok295
  call void @check(i1 %ok295, ptr @add_slt_join_name)
  store i64 1, ptr @add_slt_join_cell
  %r296 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok296 = icmp eq i32 %r296, 20
  %m296 = load i64, ptr @add_slt_join_cell
  %mok296 = icmp eq i64 %m296, 3
  %ok296 = and i1 %rok296, %mok296
  call void @check(i1 %ok296, ptr @add_slt_join_name)
  store i64 1, ptr @add_slt_join_cell
  %r297 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok297 = icmp eq i32 %r297, 20
  %m297 = load i64, ptr @add_slt_join_cell
  %mok297 = icmp eq i64 %m297, 33
  %ok297 = and i1 %rok297, %mok297
  call void @check(i1 %ok297, ptr @add_slt_join_name)
  store i64 1, ptr @add_slt_join_cell
  %r298 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok298 = icmp eq i32 %r298, 20
  %m298 = load i64, ptr @add_slt_join_cell
  %mok298 = icmp eq i64 %m298, 513
  %ok298 = and i1 %rok298, %mok298
  call void @check(i1 %ok298, ptr @add_slt_join_name)
  store i64 1, ptr @add_slt_join_cell
  %r299 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok299 = icmp eq i32 %r299, 10
  %m299 = load i64, ptr @add_slt_join_cell
  %mok299 = icmp eq i64 %m299, -9223372036854775808
  %ok299 = and i1 %rok299, %mok299
  call void @check(i1 %ok299, ptr @add_slt_join_name)
  store i64 1, ptr @add_slt_join_cell
  %r300 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok300 = icmp eq i32 %r300, 10
  %m300 = load i64, ptr @add_slt_join_cell
  %mok300 = icmp eq i64 %m300, -9223372036854775806
  %ok300 = and i1 %rok300, %mok300
  call void @check(i1 %ok300, ptr @add_slt_join_name)
  store i64 2, ptr @add_slt_join_cell
  %r301 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok301 = icmp eq i32 %r301, 20
  %m301 = load i64, ptr @add_slt_join_cell
  %mok301 = icmp eq i64 %m301, 2
  %ok301 = and i1 %rok301, %mok301
  call void @check(i1 %ok301, ptr @add_slt_join_name)
  store i64 2, ptr @add_slt_join_cell
  %r302 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok302 = icmp eq i32 %r302, 20
  %m302 = load i64, ptr @add_slt_join_cell
  %mok302 = icmp eq i64 %m302, 4
  %ok302 = and i1 %rok302, %mok302
  call void @check(i1 %ok302, ptr @add_slt_join_name)
  store i64 2, ptr @add_slt_join_cell
  %r303 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok303 = icmp eq i32 %r303, 20
  %m303 = load i64, ptr @add_slt_join_cell
  %mok303 = icmp eq i64 %m303, 34
  %ok303 = and i1 %rok303, %mok303
  call void @check(i1 %ok303, ptr @add_slt_join_name)
  store i64 2, ptr @add_slt_join_cell
  %r304 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok304 = icmp eq i32 %r304, 20
  %m304 = load i64, ptr @add_slt_join_cell
  %mok304 = icmp eq i64 %m304, 514
  %ok304 = and i1 %rok304, %mok304
  call void @check(i1 %ok304, ptr @add_slt_join_name)
  store i64 2, ptr @add_slt_join_cell
  %r305 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok305 = icmp eq i32 %r305, 10
  %m305 = load i64, ptr @add_slt_join_cell
  %mok305 = icmp eq i64 %m305, -9223372036854775807
  %ok305 = and i1 %rok305, %mok305
  call void @check(i1 %ok305, ptr @add_slt_join_name)
  store i64 2, ptr @add_slt_join_cell
  %r306 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok306 = icmp eq i32 %r306, 10
  %m306 = load i64, ptr @add_slt_join_cell
  %mok306 = icmp eq i64 %m306, -9223372036854775805
  %ok306 = and i1 %rok306, %mok306
  call void @check(i1 %ok306, ptr @add_slt_join_name)
  store i64 5, ptr @add_slt_join_cell
  %r307 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok307 = icmp eq i32 %r307, 20
  %m307 = load i64, ptr @add_slt_join_cell
  %mok307 = icmp eq i64 %m307, 5
  %ok307 = and i1 %rok307, %mok307
  call void @check(i1 %ok307, ptr @add_slt_join_name)
  store i64 5, ptr @add_slt_join_cell
  %r308 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok308 = icmp eq i32 %r308, 20
  %m308 = load i64, ptr @add_slt_join_cell
  %mok308 = icmp eq i64 %m308, 7
  %ok308 = and i1 %rok308, %mok308
  call void @check(i1 %ok308, ptr @add_slt_join_name)
  store i64 5, ptr @add_slt_join_cell
  %r309 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok309 = icmp eq i32 %r309, 20
  %m309 = load i64, ptr @add_slt_join_cell
  %mok309 = icmp eq i64 %m309, 37
  %ok309 = and i1 %rok309, %mok309
  call void @check(i1 %ok309, ptr @add_slt_join_name)
  store i64 5, ptr @add_slt_join_cell
  %r310 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok310 = icmp eq i32 %r310, 20
  %m310 = load i64, ptr @add_slt_join_cell
  %mok310 = icmp eq i64 %m310, 517
  %ok310 = and i1 %rok310, %mok310
  call void @check(i1 %ok310, ptr @add_slt_join_name)
  store i64 5, ptr @add_slt_join_cell
  %r311 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok311 = icmp eq i32 %r311, 10
  %m311 = load i64, ptr @add_slt_join_cell
  %mok311 = icmp eq i64 %m311, -9223372036854775804
  %ok311 = and i1 %rok311, %mok311
  call void @check(i1 %ok311, ptr @add_slt_join_name)
  store i64 5, ptr @add_slt_join_cell
  %r312 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok312 = icmp eq i32 %r312, 10
  %m312 = load i64, ptr @add_slt_join_cell
  %mok312 = icmp eq i64 %m312, -9223372036854775802
  %ok312 = and i1 %rok312, %mok312
  call void @check(i1 %ok312, ptr @add_slt_join_name)
  store i64 32, ptr @add_slt_join_cell
  %r313 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok313 = icmp eq i32 %r313, 20
  %m313 = load i64, ptr @add_slt_join_cell
  %mok313 = icmp eq i64 %m313, 32
  %ok313 = and i1 %rok313, %mok313
  call void @check(i1 %ok313, ptr @add_slt_join_name)
  store i64 32, ptr @add_slt_join_cell
  %r314 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok314 = icmp eq i32 %r314, 20
  %m314 = load i64, ptr @add_slt_join_cell
  %mok314 = icmp eq i64 %m314, 34
  %ok314 = and i1 %rok314, %mok314
  call void @check(i1 %ok314, ptr @add_slt_join_name)
  store i64 32, ptr @add_slt_join_cell
  %r315 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok315 = icmp eq i32 %r315, 20
  %m315 = load i64, ptr @add_slt_join_cell
  %mok315 = icmp eq i64 %m315, 64
  %ok315 = and i1 %rok315, %mok315
  call void @check(i1 %ok315, ptr @add_slt_join_name)
  store i64 32, ptr @add_slt_join_cell
  %r316 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok316 = icmp eq i32 %r316, 20
  %m316 = load i64, ptr @add_slt_join_cell
  %mok316 = icmp eq i64 %m316, 544
  %ok316 = and i1 %rok316, %mok316
  call void @check(i1 %ok316, ptr @add_slt_join_name)
  store i64 32, ptr @add_slt_join_cell
  %r317 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok317 = icmp eq i32 %r317, 10
  %m317 = load i64, ptr @add_slt_join_cell
  %mok317 = icmp eq i64 %m317, -9223372036854775777
  %ok317 = and i1 %rok317, %mok317
  call void @check(i1 %ok317, ptr @add_slt_join_name)
  store i64 32, ptr @add_slt_join_cell
  %r318 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok318 = icmp eq i32 %r318, 10
  %m318 = load i64, ptr @add_slt_join_cell
  %mok318 = icmp eq i64 %m318, -9223372036854775775
  %ok318 = and i1 %rok318, %mok318
  call void @check(i1 %ok318, ptr @add_slt_join_name)
  store i64 35, ptr @add_slt_join_cell
  %r319 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok319 = icmp eq i32 %r319, 20
  %m319 = load i64, ptr @add_slt_join_cell
  %mok319 = icmp eq i64 %m319, 35
  %ok319 = and i1 %rok319, %mok319
  call void @check(i1 %ok319, ptr @add_slt_join_name)
  store i64 35, ptr @add_slt_join_cell
  %r320 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok320 = icmp eq i32 %r320, 20
  %m320 = load i64, ptr @add_slt_join_cell
  %mok320 = icmp eq i64 %m320, 37
  %ok320 = and i1 %rok320, %mok320
  call void @check(i1 %ok320, ptr @add_slt_join_name)
  store i64 35, ptr @add_slt_join_cell
  %r321 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok321 = icmp eq i32 %r321, 20
  %m321 = load i64, ptr @add_slt_join_cell
  %mok321 = icmp eq i64 %m321, 67
  %ok321 = and i1 %rok321, %mok321
  call void @check(i1 %ok321, ptr @add_slt_join_name)
  store i64 35, ptr @add_slt_join_cell
  %r322 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok322 = icmp eq i32 %r322, 20
  %m322 = load i64, ptr @add_slt_join_cell
  %mok322 = icmp eq i64 %m322, 547
  %ok322 = and i1 %rok322, %mok322
  call void @check(i1 %ok322, ptr @add_slt_join_name)
  store i64 35, ptr @add_slt_join_cell
  %r323 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok323 = icmp eq i32 %r323, 10
  %m323 = load i64, ptr @add_slt_join_cell
  %mok323 = icmp eq i64 %m323, -9223372036854775774
  %ok323 = and i1 %rok323, %mok323
  call void @check(i1 %ok323, ptr @add_slt_join_name)
  store i64 35, ptr @add_slt_join_cell
  %r324 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok324 = icmp eq i32 %r324, 10
  %m324 = load i64, ptr @add_slt_join_cell
  %mok324 = icmp eq i64 %m324, -9223372036854775772
  %ok324 = and i1 %rok324, %mok324
  call void @check(i1 %ok324, ptr @add_slt_join_name)
  store i64 512, ptr @add_slt_join_cell
  %r325 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok325 = icmp eq i32 %r325, 20
  %m325 = load i64, ptr @add_slt_join_cell
  %mok325 = icmp eq i64 %m325, 512
  %ok325 = and i1 %rok325, %mok325
  call void @check(i1 %ok325, ptr @add_slt_join_name)
  store i64 512, ptr @add_slt_join_cell
  %r326 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok326 = icmp eq i32 %r326, 20
  %m326 = load i64, ptr @add_slt_join_cell
  %mok326 = icmp eq i64 %m326, 514
  %ok326 = and i1 %rok326, %mok326
  call void @check(i1 %ok326, ptr @add_slt_join_name)
  store i64 512, ptr @add_slt_join_cell
  %r327 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok327 = icmp eq i32 %r327, 20
  %m327 = load i64, ptr @add_slt_join_cell
  %mok327 = icmp eq i64 %m327, 544
  %ok327 = and i1 %rok327, %mok327
  call void @check(i1 %ok327, ptr @add_slt_join_name)
  store i64 512, ptr @add_slt_join_cell
  %r328 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok328 = icmp eq i32 %r328, 20
  %m328 = load i64, ptr @add_slt_join_cell
  %mok328 = icmp eq i64 %m328, 1024
  %ok328 = and i1 %rok328, %mok328
  call void @check(i1 %ok328, ptr @add_slt_join_name)
  store i64 512, ptr @add_slt_join_cell
  %r329 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok329 = icmp eq i32 %r329, 10
  %m329 = load i64, ptr @add_slt_join_cell
  %mok329 = icmp eq i64 %m329, -9223372036854775297
  %ok329 = and i1 %rok329, %mok329
  call void @check(i1 %ok329, ptr @add_slt_join_name)
  store i64 512, ptr @add_slt_join_cell
  %r330 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok330 = icmp eq i32 %r330, 10
  %m330 = load i64, ptr @add_slt_join_cell
  %mok330 = icmp eq i64 %m330, -9223372036854775295
  %ok330 = and i1 %rok330, %mok330
  call void @check(i1 %ok330, ptr @add_slt_join_name)
  store i64 4294967296, ptr @add_slt_join_cell
  %r331 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok331 = icmp eq i32 %r331, 20
  %m331 = load i64, ptr @add_slt_join_cell
  %mok331 = icmp eq i64 %m331, 4294967296
  %ok331 = and i1 %rok331, %mok331
  call void @check(i1 %ok331, ptr @add_slt_join_name)
  store i64 4294967296, ptr @add_slt_join_cell
  %r332 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok332 = icmp eq i32 %r332, 20
  %m332 = load i64, ptr @add_slt_join_cell
  %mok332 = icmp eq i64 %m332, 4294967298
  %ok332 = and i1 %rok332, %mok332
  call void @check(i1 %ok332, ptr @add_slt_join_name)
  store i64 4294967296, ptr @add_slt_join_cell
  %r333 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok333 = icmp eq i32 %r333, 20
  %m333 = load i64, ptr @add_slt_join_cell
  %mok333 = icmp eq i64 %m333, 4294967328
  %ok333 = and i1 %rok333, %mok333
  call void @check(i1 %ok333, ptr @add_slt_join_name)
  store i64 4294967296, ptr @add_slt_join_cell
  %r334 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok334 = icmp eq i32 %r334, 20
  %m334 = load i64, ptr @add_slt_join_cell
  %mok334 = icmp eq i64 %m334, 4294967808
  %ok334 = and i1 %rok334, %mok334
  call void @check(i1 %ok334, ptr @add_slt_join_name)
  store i64 4294967296, ptr @add_slt_join_cell
  %r335 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok335 = icmp eq i32 %r335, 10
  %m335 = load i64, ptr @add_slt_join_cell
  %mok335 = icmp eq i64 %m335, -9223372032559808513
  %ok335 = and i1 %rok335, %mok335
  call void @check(i1 %ok335, ptr @add_slt_join_name)
  store i64 4294967296, ptr @add_slt_join_cell
  %r336 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok336 = icmp eq i32 %r336, 10
  %m336 = load i64, ptr @add_slt_join_cell
  %mok336 = icmp eq i64 %m336, -9223372032559808511
  %ok336 = and i1 %rok336, %mok336
  call void @check(i1 %ok336, ptr @add_slt_join_name)
  store i64 9223372036854775807, ptr @add_slt_join_cell
  %r337 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok337 = icmp eq i32 %r337, 20
  %m337 = load i64, ptr @add_slt_join_cell
  %mok337 = icmp eq i64 %m337, 9223372036854775807
  %ok337 = and i1 %rok337, %mok337
  call void @check(i1 %ok337, ptr @add_slt_join_name)
  store i64 9223372036854775807, ptr @add_slt_join_cell
  %r338 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok338 = icmp eq i32 %r338, 10
  %m338 = load i64, ptr @add_slt_join_cell
  %mok338 = icmp eq i64 %m338, -9223372036854775807
  %ok338 = and i1 %rok338, %mok338
  call void @check(i1 %ok338, ptr @add_slt_join_name)
  store i64 9223372036854775807, ptr @add_slt_join_cell
  %r339 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok339 = icmp eq i32 %r339, 10
  %m339 = load i64, ptr @add_slt_join_cell
  %mok339 = icmp eq i64 %m339, -9223372036854775777
  %ok339 = and i1 %rok339, %mok339
  call void @check(i1 %ok339, ptr @add_slt_join_name)
  store i64 9223372036854775807, ptr @add_slt_join_cell
  %r340 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok340 = icmp eq i32 %r340, 10
  %m340 = load i64, ptr @add_slt_join_cell
  %mok340 = icmp eq i64 %m340, -9223372036854775297
  %ok340 = and i1 %rok340, %mok340
  call void @check(i1 %ok340, ptr @add_slt_join_name)
  store i64 9223372036854775807, ptr @add_slt_join_cell
  %r341 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok341 = icmp eq i32 %r341, 10
  %m341 = load i64, ptr @add_slt_join_cell
  %mok341 = icmp eq i64 %m341, -2
  %ok341 = and i1 %rok341, %mok341
  call void @check(i1 %ok341, ptr @add_slt_join_name)
  store i64 9223372036854775807, ptr @add_slt_join_cell
  %r342 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok342 = icmp eq i32 %r342, 20
  %m342 = load i64, ptr @add_slt_join_cell
  %mok342 = icmp eq i64 %m342, 0
  %ok342 = and i1 %rok342, %mok342
  call void @check(i1 %ok342, ptr @add_slt_join_name)
  store i64 -9223372036854775808, ptr @add_slt_join_cell
  %r343 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok343 = icmp eq i32 %r343, 10
  %m343 = load i64, ptr @add_slt_join_cell
  %mok343 = icmp eq i64 %m343, -9223372036854775808
  %ok343 = and i1 %rok343, %mok343
  call void @check(i1 %ok343, ptr @add_slt_join_name)
  store i64 -9223372036854775808, ptr @add_slt_join_cell
  %r344 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok344 = icmp eq i32 %r344, 10
  %m344 = load i64, ptr @add_slt_join_cell
  %mok344 = icmp eq i64 %m344, -9223372036854775806
  %ok344 = and i1 %rok344, %mok344
  call void @check(i1 %ok344, ptr @add_slt_join_name)
  store i64 -9223372036854775808, ptr @add_slt_join_cell
  %r345 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok345 = icmp eq i32 %r345, 10
  %m345 = load i64, ptr @add_slt_join_cell
  %mok345 = icmp eq i64 %m345, -9223372036854775776
  %ok345 = and i1 %rok345, %mok345
  call void @check(i1 %ok345, ptr @add_slt_join_name)
  store i64 -9223372036854775808, ptr @add_slt_join_cell
  %r346 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok346 = icmp eq i32 %r346, 10
  %m346 = load i64, ptr @add_slt_join_cell
  %mok346 = icmp eq i64 %m346, -9223372036854775296
  %ok346 = and i1 %rok346, %mok346
  call void @check(i1 %ok346, ptr @add_slt_join_name)
  store i64 -9223372036854775808, ptr @add_slt_join_cell
  %r347 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok347 = icmp eq i32 %r347, 10
  %m347 = load i64, ptr @add_slt_join_cell
  %mok347 = icmp eq i64 %m347, -1
  %ok347 = and i1 %rok347, %mok347
  call void @check(i1 %ok347, ptr @add_slt_join_name)
  store i64 -9223372036854775808, ptr @add_slt_join_cell
  %r348 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok348 = icmp eq i32 %r348, 20
  %m348 = load i64, ptr @add_slt_join_cell
  %mok348 = icmp eq i64 %m348, 1
  %ok348 = and i1 %rok348, %mok348
  call void @check(i1 %ok348, ptr @add_slt_join_name)
  store i64 -9223372036854775807, ptr @add_slt_join_cell
  %r349 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok349 = icmp eq i32 %r349, 10
  %m349 = load i64, ptr @add_slt_join_cell
  %mok349 = icmp eq i64 %m349, -9223372036854775807
  %ok349 = and i1 %rok349, %mok349
  call void @check(i1 %ok349, ptr @add_slt_join_name)
  store i64 -9223372036854775807, ptr @add_slt_join_cell
  %r350 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok350 = icmp eq i32 %r350, 10
  %m350 = load i64, ptr @add_slt_join_cell
  %mok350 = icmp eq i64 %m350, -9223372036854775805
  %ok350 = and i1 %rok350, %mok350
  call void @check(i1 %ok350, ptr @add_slt_join_name)
  store i64 -9223372036854775807, ptr @add_slt_join_cell
  %r351 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok351 = icmp eq i32 %r351, 10
  %m351 = load i64, ptr @add_slt_join_cell
  %mok351 = icmp eq i64 %m351, -9223372036854775775
  %ok351 = and i1 %rok351, %mok351
  call void @check(i1 %ok351, ptr @add_slt_join_name)
  store i64 -9223372036854775807, ptr @add_slt_join_cell
  %r352 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok352 = icmp eq i32 %r352, 10
  %m352 = load i64, ptr @add_slt_join_cell
  %mok352 = icmp eq i64 %m352, -9223372036854775295
  %ok352 = and i1 %rok352, %mok352
  call void @check(i1 %ok352, ptr @add_slt_join_name)
  store i64 -9223372036854775807, ptr @add_slt_join_cell
  %r353 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok353 = icmp eq i32 %r353, 20
  %m353 = load i64, ptr @add_slt_join_cell
  %mok353 = icmp eq i64 %m353, 0
  %ok353 = and i1 %rok353, %mok353
  call void @check(i1 %ok353, ptr @add_slt_join_name)
  store i64 -9223372036854775807, ptr @add_slt_join_cell
  %r354 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok354 = icmp eq i32 %r354, 20
  %m354 = load i64, ptr @add_slt_join_cell
  %mok354 = icmp eq i64 %m354, 2
  %ok354 = and i1 %rok354, %mok354
  call void @check(i1 %ok354, ptr @add_slt_join_name)
  store i64 -1, ptr @add_slt_join_cell
  %r355 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 0, i1 false)
  %rok355 = icmp eq i32 %r355, 10
  %m355 = load i64, ptr @add_slt_join_cell
  %mok355 = icmp eq i64 %m355, -1
  %ok355 = and i1 %rok355, %mok355
  call void @check(i1 %ok355, ptr @add_slt_join_name)
  store i64 -1, ptr @add_slt_join_cell
  %r356 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 2, i1 true)
  %rok356 = icmp eq i32 %r356, 20
  %m356 = load i64, ptr @add_slt_join_cell
  %mok356 = icmp eq i64 %m356, 1
  %ok356 = and i1 %rok356, %mok356
  call void @check(i1 %ok356, ptr @add_slt_join_name)
  store i64 -1, ptr @add_slt_join_cell
  %r357 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 32, i1 false)
  %rok357 = icmp eq i32 %r357, 20
  %m357 = load i64, ptr @add_slt_join_cell
  %mok357 = icmp eq i64 %m357, 31
  %ok357 = and i1 %rok357, %mok357
  call void @check(i1 %ok357, ptr @add_slt_join_name)
  store i64 -1, ptr @add_slt_join_cell
  %r358 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 512, i1 true)
  %rok358 = icmp eq i32 %r358, 20
  %m358 = load i64, ptr @add_slt_join_cell
  %mok358 = icmp eq i64 %m358, 511
  %ok358 = and i1 %rok358, %mok358
  call void @check(i1 %ok358, ptr @add_slt_join_name)
  store i64 -1, ptr @add_slt_join_cell
  %r359 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 9223372036854775807, i1 false)
  %rok359 = icmp eq i32 %r359, 20
  %m359 = load i64, ptr @add_slt_join_cell
  %mok359 = icmp eq i64 %m359, 9223372036854775806
  %ok359 = and i1 %rok359, %mok359
  call void @check(i1 %ok359, ptr @add_slt_join_name)
  store i64 -1, ptr @add_slt_join_cell
  %r360 = call i32 @add_slt_join(ptr @add_slt_join_cell, i64 -9223372036854775807, i1 true)
  %rok360 = icmp eq i32 %r360, 10
  %m360 = load i64, ptr @add_slt_join_cell
  %mok360 = icmp eq i64 %m360, -9223372036854775808
  %ok360 = and i1 %rok360, %mok360
  call void @check(i1 %ok360, ptr @add_slt_join_name)
  store i64 0, ptr @add_slt_byte_cell
  %r361 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok361 = icmp eq i32 %r361, 20
  %m361 = load i64, ptr @add_slt_byte_cell
  %mok361 = icmp eq i64 %m361, 0
  %ok361 = and i1 %rok361, %mok361
  call void @check(i1 %ok361, ptr @add_slt_byte_name)
  store i64 0, ptr @add_slt_byte_cell
  %r362 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok362 = icmp eq i32 %r362, 20
  %m362 = load i64, ptr @add_slt_byte_cell
  %mok362 = icmp eq i64 %m362, 2
  %ok362 = and i1 %rok362, %mok362
  call void @check(i1 %ok362, ptr @add_slt_byte_name)
  store i64 0, ptr @add_slt_byte_cell
  %r363 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok363 = icmp eq i32 %r363, 20
  %m363 = load i64, ptr @add_slt_byte_cell
  %mok363 = icmp eq i64 %m363, 32
  %ok363 = and i1 %rok363, %mok363
  call void @check(i1 %ok363, ptr @add_slt_byte_name)
  store i64 0, ptr @add_slt_byte_cell
  %r364 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok364 = icmp eq i32 %r364, 20
  %m364 = load i64, ptr @add_slt_byte_cell
  %mok364 = icmp eq i64 %m364, 512
  %ok364 = and i1 %rok364, %mok364
  call void @check(i1 %ok364, ptr @add_slt_byte_name)
  store i64 0, ptr @add_slt_byte_cell
  %r365 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok365 = icmp eq i32 %r365, 20
  %m365 = load i64, ptr @add_slt_byte_cell
  %mok365 = icmp eq i64 %m365, 9223372036854775807
  %ok365 = and i1 %rok365, %mok365
  call void @check(i1 %ok365, ptr @add_slt_byte_name)
  store i64 0, ptr @add_slt_byte_cell
  %r366 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok366 = icmp eq i32 %r366, 10
  %m366 = load i64, ptr @add_slt_byte_cell
  %mok366 = icmp eq i64 %m366, -9223372036854775807
  %ok366 = and i1 %rok366, %mok366
  call void @check(i1 %ok366, ptr @add_slt_byte_name)
  store i64 1, ptr @add_slt_byte_cell
  %r367 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok367 = icmp eq i32 %r367, 20
  %m367 = load i64, ptr @add_slt_byte_cell
  %mok367 = icmp eq i64 %m367, 1
  %ok367 = and i1 %rok367, %mok367
  call void @check(i1 %ok367, ptr @add_slt_byte_name)
  store i64 1, ptr @add_slt_byte_cell
  %r368 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok368 = icmp eq i32 %r368, 20
  %m368 = load i64, ptr @add_slt_byte_cell
  %mok368 = icmp eq i64 %m368, 3
  %ok368 = and i1 %rok368, %mok368
  call void @check(i1 %ok368, ptr @add_slt_byte_name)
  store i64 1, ptr @add_slt_byte_cell
  %r369 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok369 = icmp eq i32 %r369, 20
  %m369 = load i64, ptr @add_slt_byte_cell
  %mok369 = icmp eq i64 %m369, 33
  %ok369 = and i1 %rok369, %mok369
  call void @check(i1 %ok369, ptr @add_slt_byte_name)
  store i64 1, ptr @add_slt_byte_cell
  %r370 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok370 = icmp eq i32 %r370, 20
  %m370 = load i64, ptr @add_slt_byte_cell
  %mok370 = icmp eq i64 %m370, 513
  %ok370 = and i1 %rok370, %mok370
  call void @check(i1 %ok370, ptr @add_slt_byte_name)
  store i64 1, ptr @add_slt_byte_cell
  %r371 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok371 = icmp eq i32 %r371, 10
  %m371 = load i64, ptr @add_slt_byte_cell
  %mok371 = icmp eq i64 %m371, -9223372036854775808
  %ok371 = and i1 %rok371, %mok371
  call void @check(i1 %ok371, ptr @add_slt_byte_name)
  store i64 1, ptr @add_slt_byte_cell
  %r372 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok372 = icmp eq i32 %r372, 10
  %m372 = load i64, ptr @add_slt_byte_cell
  %mok372 = icmp eq i64 %m372, -9223372036854775806
  %ok372 = and i1 %rok372, %mok372
  call void @check(i1 %ok372, ptr @add_slt_byte_name)
  store i64 2, ptr @add_slt_byte_cell
  %r373 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok373 = icmp eq i32 %r373, 20
  %m373 = load i64, ptr @add_slt_byte_cell
  %mok373 = icmp eq i64 %m373, 2
  %ok373 = and i1 %rok373, %mok373
  call void @check(i1 %ok373, ptr @add_slt_byte_name)
  store i64 2, ptr @add_slt_byte_cell
  %r374 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok374 = icmp eq i32 %r374, 20
  %m374 = load i64, ptr @add_slt_byte_cell
  %mok374 = icmp eq i64 %m374, 4
  %ok374 = and i1 %rok374, %mok374
  call void @check(i1 %ok374, ptr @add_slt_byte_name)
  store i64 2, ptr @add_slt_byte_cell
  %r375 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok375 = icmp eq i32 %r375, 20
  %m375 = load i64, ptr @add_slt_byte_cell
  %mok375 = icmp eq i64 %m375, 34
  %ok375 = and i1 %rok375, %mok375
  call void @check(i1 %ok375, ptr @add_slt_byte_name)
  store i64 2, ptr @add_slt_byte_cell
  %r376 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok376 = icmp eq i32 %r376, 20
  %m376 = load i64, ptr @add_slt_byte_cell
  %mok376 = icmp eq i64 %m376, 514
  %ok376 = and i1 %rok376, %mok376
  call void @check(i1 %ok376, ptr @add_slt_byte_name)
  store i64 2, ptr @add_slt_byte_cell
  %r377 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok377 = icmp eq i32 %r377, 10
  %m377 = load i64, ptr @add_slt_byte_cell
  %mok377 = icmp eq i64 %m377, -9223372036854775807
  %ok377 = and i1 %rok377, %mok377
  call void @check(i1 %ok377, ptr @add_slt_byte_name)
  store i64 2, ptr @add_slt_byte_cell
  %r378 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok378 = icmp eq i32 %r378, 10
  %m378 = load i64, ptr @add_slt_byte_cell
  %mok378 = icmp eq i64 %m378, -9223372036854775805
  %ok378 = and i1 %rok378, %mok378
  call void @check(i1 %ok378, ptr @add_slt_byte_name)
  store i64 5, ptr @add_slt_byte_cell
  %r379 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok379 = icmp eq i32 %r379, 20
  %m379 = load i64, ptr @add_slt_byte_cell
  %mok379 = icmp eq i64 %m379, 5
  %ok379 = and i1 %rok379, %mok379
  call void @check(i1 %ok379, ptr @add_slt_byte_name)
  store i64 5, ptr @add_slt_byte_cell
  %r380 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok380 = icmp eq i32 %r380, 20
  %m380 = load i64, ptr @add_slt_byte_cell
  %mok380 = icmp eq i64 %m380, 7
  %ok380 = and i1 %rok380, %mok380
  call void @check(i1 %ok380, ptr @add_slt_byte_name)
  store i64 5, ptr @add_slt_byte_cell
  %r381 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok381 = icmp eq i32 %r381, 20
  %m381 = load i64, ptr @add_slt_byte_cell
  %mok381 = icmp eq i64 %m381, 37
  %ok381 = and i1 %rok381, %mok381
  call void @check(i1 %ok381, ptr @add_slt_byte_name)
  store i64 5, ptr @add_slt_byte_cell
  %r382 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok382 = icmp eq i32 %r382, 20
  %m382 = load i64, ptr @add_slt_byte_cell
  %mok382 = icmp eq i64 %m382, 517
  %ok382 = and i1 %rok382, %mok382
  call void @check(i1 %ok382, ptr @add_slt_byte_name)
  store i64 5, ptr @add_slt_byte_cell
  %r383 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok383 = icmp eq i32 %r383, 10
  %m383 = load i64, ptr @add_slt_byte_cell
  %mok383 = icmp eq i64 %m383, -9223372036854775804
  %ok383 = and i1 %rok383, %mok383
  call void @check(i1 %ok383, ptr @add_slt_byte_name)
  store i64 5, ptr @add_slt_byte_cell
  %r384 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok384 = icmp eq i32 %r384, 10
  %m384 = load i64, ptr @add_slt_byte_cell
  %mok384 = icmp eq i64 %m384, -9223372036854775802
  %ok384 = and i1 %rok384, %mok384
  call void @check(i1 %ok384, ptr @add_slt_byte_name)
  store i64 32, ptr @add_slt_byte_cell
  %r385 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok385 = icmp eq i32 %r385, 20
  %m385 = load i64, ptr @add_slt_byte_cell
  %mok385 = icmp eq i64 %m385, 32
  %ok385 = and i1 %rok385, %mok385
  call void @check(i1 %ok385, ptr @add_slt_byte_name)
  store i64 32, ptr @add_slt_byte_cell
  %r386 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok386 = icmp eq i32 %r386, 20
  %m386 = load i64, ptr @add_slt_byte_cell
  %mok386 = icmp eq i64 %m386, 34
  %ok386 = and i1 %rok386, %mok386
  call void @check(i1 %ok386, ptr @add_slt_byte_name)
  store i64 32, ptr @add_slt_byte_cell
  %r387 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok387 = icmp eq i32 %r387, 20
  %m387 = load i64, ptr @add_slt_byte_cell
  %mok387 = icmp eq i64 %m387, 64
  %ok387 = and i1 %rok387, %mok387
  call void @check(i1 %ok387, ptr @add_slt_byte_name)
  store i64 32, ptr @add_slt_byte_cell
  %r388 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok388 = icmp eq i32 %r388, 20
  %m388 = load i64, ptr @add_slt_byte_cell
  %mok388 = icmp eq i64 %m388, 544
  %ok388 = and i1 %rok388, %mok388
  call void @check(i1 %ok388, ptr @add_slt_byte_name)
  store i64 32, ptr @add_slt_byte_cell
  %r389 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok389 = icmp eq i32 %r389, 10
  %m389 = load i64, ptr @add_slt_byte_cell
  %mok389 = icmp eq i64 %m389, -9223372036854775777
  %ok389 = and i1 %rok389, %mok389
  call void @check(i1 %ok389, ptr @add_slt_byte_name)
  store i64 32, ptr @add_slt_byte_cell
  %r390 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok390 = icmp eq i32 %r390, 10
  %m390 = load i64, ptr @add_slt_byte_cell
  %mok390 = icmp eq i64 %m390, -9223372036854775775
  %ok390 = and i1 %rok390, %mok390
  call void @check(i1 %ok390, ptr @add_slt_byte_name)
  store i64 35, ptr @add_slt_byte_cell
  %r391 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok391 = icmp eq i32 %r391, 20
  %m391 = load i64, ptr @add_slt_byte_cell
  %mok391 = icmp eq i64 %m391, 35
  %ok391 = and i1 %rok391, %mok391
  call void @check(i1 %ok391, ptr @add_slt_byte_name)
  store i64 35, ptr @add_slt_byte_cell
  %r392 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok392 = icmp eq i32 %r392, 20
  %m392 = load i64, ptr @add_slt_byte_cell
  %mok392 = icmp eq i64 %m392, 37
  %ok392 = and i1 %rok392, %mok392
  call void @check(i1 %ok392, ptr @add_slt_byte_name)
  store i64 35, ptr @add_slt_byte_cell
  %r393 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok393 = icmp eq i32 %r393, 20
  %m393 = load i64, ptr @add_slt_byte_cell
  %mok393 = icmp eq i64 %m393, 67
  %ok393 = and i1 %rok393, %mok393
  call void @check(i1 %ok393, ptr @add_slt_byte_name)
  store i64 35, ptr @add_slt_byte_cell
  %r394 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok394 = icmp eq i32 %r394, 20
  %m394 = load i64, ptr @add_slt_byte_cell
  %mok394 = icmp eq i64 %m394, 547
  %ok394 = and i1 %rok394, %mok394
  call void @check(i1 %ok394, ptr @add_slt_byte_name)
  store i64 35, ptr @add_slt_byte_cell
  %r395 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok395 = icmp eq i32 %r395, 10
  %m395 = load i64, ptr @add_slt_byte_cell
  %mok395 = icmp eq i64 %m395, -9223372036854775774
  %ok395 = and i1 %rok395, %mok395
  call void @check(i1 %ok395, ptr @add_slt_byte_name)
  store i64 35, ptr @add_slt_byte_cell
  %r396 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok396 = icmp eq i32 %r396, 10
  %m396 = load i64, ptr @add_slt_byte_cell
  %mok396 = icmp eq i64 %m396, -9223372036854775772
  %ok396 = and i1 %rok396, %mok396
  call void @check(i1 %ok396, ptr @add_slt_byte_name)
  store i64 512, ptr @add_slt_byte_cell
  %r397 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok397 = icmp eq i32 %r397, 20
  %m397 = load i64, ptr @add_slt_byte_cell
  %mok397 = icmp eq i64 %m397, 512
  %ok397 = and i1 %rok397, %mok397
  call void @check(i1 %ok397, ptr @add_slt_byte_name)
  store i64 512, ptr @add_slt_byte_cell
  %r398 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok398 = icmp eq i32 %r398, 20
  %m398 = load i64, ptr @add_slt_byte_cell
  %mok398 = icmp eq i64 %m398, 514
  %ok398 = and i1 %rok398, %mok398
  call void @check(i1 %ok398, ptr @add_slt_byte_name)
  store i64 512, ptr @add_slt_byte_cell
  %r399 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok399 = icmp eq i32 %r399, 20
  %m399 = load i64, ptr @add_slt_byte_cell
  %mok399 = icmp eq i64 %m399, 544
  %ok399 = and i1 %rok399, %mok399
  call void @check(i1 %ok399, ptr @add_slt_byte_name)
  store i64 512, ptr @add_slt_byte_cell
  %r400 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok400 = icmp eq i32 %r400, 20
  %m400 = load i64, ptr @add_slt_byte_cell
  %mok400 = icmp eq i64 %m400, 1024
  %ok400 = and i1 %rok400, %mok400
  call void @check(i1 %ok400, ptr @add_slt_byte_name)
  store i64 512, ptr @add_slt_byte_cell
  %r401 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok401 = icmp eq i32 %r401, 10
  %m401 = load i64, ptr @add_slt_byte_cell
  %mok401 = icmp eq i64 %m401, -9223372036854775297
  %ok401 = and i1 %rok401, %mok401
  call void @check(i1 %ok401, ptr @add_slt_byte_name)
  store i64 512, ptr @add_slt_byte_cell
  %r402 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok402 = icmp eq i32 %r402, 10
  %m402 = load i64, ptr @add_slt_byte_cell
  %mok402 = icmp eq i64 %m402, -9223372036854775295
  %ok402 = and i1 %rok402, %mok402
  call void @check(i1 %ok402, ptr @add_slt_byte_name)
  store i64 4294967296, ptr @add_slt_byte_cell
  %r403 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok403 = icmp eq i32 %r403, 20
  %m403 = load i64, ptr @add_slt_byte_cell
  %mok403 = icmp eq i64 %m403, 4294967296
  %ok403 = and i1 %rok403, %mok403
  call void @check(i1 %ok403, ptr @add_slt_byte_name)
  store i64 4294967296, ptr @add_slt_byte_cell
  %r404 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok404 = icmp eq i32 %r404, 20
  %m404 = load i64, ptr @add_slt_byte_cell
  %mok404 = icmp eq i64 %m404, 4294967298
  %ok404 = and i1 %rok404, %mok404
  call void @check(i1 %ok404, ptr @add_slt_byte_name)
  store i64 4294967296, ptr @add_slt_byte_cell
  %r405 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok405 = icmp eq i32 %r405, 20
  %m405 = load i64, ptr @add_slt_byte_cell
  %mok405 = icmp eq i64 %m405, 4294967328
  %ok405 = and i1 %rok405, %mok405
  call void @check(i1 %ok405, ptr @add_slt_byte_name)
  store i64 4294967296, ptr @add_slt_byte_cell
  %r406 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok406 = icmp eq i32 %r406, 20
  %m406 = load i64, ptr @add_slt_byte_cell
  %mok406 = icmp eq i64 %m406, 4294967808
  %ok406 = and i1 %rok406, %mok406
  call void @check(i1 %ok406, ptr @add_slt_byte_name)
  store i64 4294967296, ptr @add_slt_byte_cell
  %r407 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok407 = icmp eq i32 %r407, 10
  %m407 = load i64, ptr @add_slt_byte_cell
  %mok407 = icmp eq i64 %m407, -9223372032559808513
  %ok407 = and i1 %rok407, %mok407
  call void @check(i1 %ok407, ptr @add_slt_byte_name)
  store i64 4294967296, ptr @add_slt_byte_cell
  %r408 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok408 = icmp eq i32 %r408, 10
  %m408 = load i64, ptr @add_slt_byte_cell
  %mok408 = icmp eq i64 %m408, -9223372032559808511
  %ok408 = and i1 %rok408, %mok408
  call void @check(i1 %ok408, ptr @add_slt_byte_name)
  store i64 9223372036854775807, ptr @add_slt_byte_cell
  %r409 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok409 = icmp eq i32 %r409, 20
  %m409 = load i64, ptr @add_slt_byte_cell
  %mok409 = icmp eq i64 %m409, 9223372036854775807
  %ok409 = and i1 %rok409, %mok409
  call void @check(i1 %ok409, ptr @add_slt_byte_name)
  store i64 9223372036854775807, ptr @add_slt_byte_cell
  %r410 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok410 = icmp eq i32 %r410, 10
  %m410 = load i64, ptr @add_slt_byte_cell
  %mok410 = icmp eq i64 %m410, -9223372036854775807
  %ok410 = and i1 %rok410, %mok410
  call void @check(i1 %ok410, ptr @add_slt_byte_name)
  store i64 9223372036854775807, ptr @add_slt_byte_cell
  %r411 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok411 = icmp eq i32 %r411, 10
  %m411 = load i64, ptr @add_slt_byte_cell
  %mok411 = icmp eq i64 %m411, -9223372036854775777
  %ok411 = and i1 %rok411, %mok411
  call void @check(i1 %ok411, ptr @add_slt_byte_name)
  store i64 9223372036854775807, ptr @add_slt_byte_cell
  %r412 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok412 = icmp eq i32 %r412, 10
  %m412 = load i64, ptr @add_slt_byte_cell
  %mok412 = icmp eq i64 %m412, -9223372036854775297
  %ok412 = and i1 %rok412, %mok412
  call void @check(i1 %ok412, ptr @add_slt_byte_name)
  store i64 9223372036854775807, ptr @add_slt_byte_cell
  %r413 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok413 = icmp eq i32 %r413, 10
  %m413 = load i64, ptr @add_slt_byte_cell
  %mok413 = icmp eq i64 %m413, -2
  %ok413 = and i1 %rok413, %mok413
  call void @check(i1 %ok413, ptr @add_slt_byte_name)
  store i64 9223372036854775807, ptr @add_slt_byte_cell
  %r414 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok414 = icmp eq i32 %r414, 20
  %m414 = load i64, ptr @add_slt_byte_cell
  %mok414 = icmp eq i64 %m414, 0
  %ok414 = and i1 %rok414, %mok414
  call void @check(i1 %ok414, ptr @add_slt_byte_name)
  store i64 -9223372036854775808, ptr @add_slt_byte_cell
  %r415 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok415 = icmp eq i32 %r415, 10
  %m415 = load i64, ptr @add_slt_byte_cell
  %mok415 = icmp eq i64 %m415, -9223372036854775808
  %ok415 = and i1 %rok415, %mok415
  call void @check(i1 %ok415, ptr @add_slt_byte_name)
  store i64 -9223372036854775808, ptr @add_slt_byte_cell
  %r416 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok416 = icmp eq i32 %r416, 10
  %m416 = load i64, ptr @add_slt_byte_cell
  %mok416 = icmp eq i64 %m416, -9223372036854775806
  %ok416 = and i1 %rok416, %mok416
  call void @check(i1 %ok416, ptr @add_slt_byte_name)
  store i64 -9223372036854775808, ptr @add_slt_byte_cell
  %r417 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok417 = icmp eq i32 %r417, 10
  %m417 = load i64, ptr @add_slt_byte_cell
  %mok417 = icmp eq i64 %m417, -9223372036854775776
  %ok417 = and i1 %rok417, %mok417
  call void @check(i1 %ok417, ptr @add_slt_byte_name)
  store i64 -9223372036854775808, ptr @add_slt_byte_cell
  %r418 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok418 = icmp eq i32 %r418, 10
  %m418 = load i64, ptr @add_slt_byte_cell
  %mok418 = icmp eq i64 %m418, -9223372036854775296
  %ok418 = and i1 %rok418, %mok418
  call void @check(i1 %ok418, ptr @add_slt_byte_name)
  store i64 -9223372036854775808, ptr @add_slt_byte_cell
  %r419 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok419 = icmp eq i32 %r419, 10
  %m419 = load i64, ptr @add_slt_byte_cell
  %mok419 = icmp eq i64 %m419, -1
  %ok419 = and i1 %rok419, %mok419
  call void @check(i1 %ok419, ptr @add_slt_byte_name)
  store i64 -9223372036854775808, ptr @add_slt_byte_cell
  %r420 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok420 = icmp eq i32 %r420, 20
  %m420 = load i64, ptr @add_slt_byte_cell
  %mok420 = icmp eq i64 %m420, 1
  %ok420 = and i1 %rok420, %mok420
  call void @check(i1 %ok420, ptr @add_slt_byte_name)
  store i64 -9223372036854775807, ptr @add_slt_byte_cell
  %r421 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok421 = icmp eq i32 %r421, 10
  %m421 = load i64, ptr @add_slt_byte_cell
  %mok421 = icmp eq i64 %m421, -9223372036854775807
  %ok421 = and i1 %rok421, %mok421
  call void @check(i1 %ok421, ptr @add_slt_byte_name)
  store i64 -9223372036854775807, ptr @add_slt_byte_cell
  %r422 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok422 = icmp eq i32 %r422, 10
  %m422 = load i64, ptr @add_slt_byte_cell
  %mok422 = icmp eq i64 %m422, -9223372036854775805
  %ok422 = and i1 %rok422, %mok422
  call void @check(i1 %ok422, ptr @add_slt_byte_name)
  store i64 -9223372036854775807, ptr @add_slt_byte_cell
  %r423 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok423 = icmp eq i32 %r423, 10
  %m423 = load i64, ptr @add_slt_byte_cell
  %mok423 = icmp eq i64 %m423, -9223372036854775775
  %ok423 = and i1 %rok423, %mok423
  call void @check(i1 %ok423, ptr @add_slt_byte_name)
  store i64 -9223372036854775807, ptr @add_slt_byte_cell
  %r424 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok424 = icmp eq i32 %r424, 10
  %m424 = load i64, ptr @add_slt_byte_cell
  %mok424 = icmp eq i64 %m424, -9223372036854775295
  %ok424 = and i1 %rok424, %mok424
  call void @check(i1 %ok424, ptr @add_slt_byte_name)
  store i64 -9223372036854775807, ptr @add_slt_byte_cell
  %r425 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok425 = icmp eq i32 %r425, 20
  %m425 = load i64, ptr @add_slt_byte_cell
  %mok425 = icmp eq i64 %m425, 0
  %ok425 = and i1 %rok425, %mok425
  call void @check(i1 %ok425, ptr @add_slt_byte_name)
  store i64 -9223372036854775807, ptr @add_slt_byte_cell
  %r426 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok426 = icmp eq i32 %r426, 20
  %m426 = load i64, ptr @add_slt_byte_cell
  %mok426 = icmp eq i64 %m426, 2
  %ok426 = and i1 %rok426, %mok426
  call void @check(i1 %ok426, ptr @add_slt_byte_name)
  store i64 -1, ptr @add_slt_byte_cell
  %r427 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 0, i1 false)
  %rok427 = icmp eq i32 %r427, 10
  %m427 = load i64, ptr @add_slt_byte_cell
  %mok427 = icmp eq i64 %m427, -1
  %ok427 = and i1 %rok427, %mok427
  call void @check(i1 %ok427, ptr @add_slt_byte_name)
  store i64 -1, ptr @add_slt_byte_cell
  %r428 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 2, i1 true)
  %rok428 = icmp eq i32 %r428, 20
  %m428 = load i64, ptr @add_slt_byte_cell
  %mok428 = icmp eq i64 %m428, 1
  %ok428 = and i1 %rok428, %mok428
  call void @check(i1 %ok428, ptr @add_slt_byte_name)
  store i64 -1, ptr @add_slt_byte_cell
  %r429 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 32, i1 false)
  %rok429 = icmp eq i32 %r429, 20
  %m429 = load i64, ptr @add_slt_byte_cell
  %mok429 = icmp eq i64 %m429, 31
  %ok429 = and i1 %rok429, %mok429
  call void @check(i1 %ok429, ptr @add_slt_byte_name)
  store i64 -1, ptr @add_slt_byte_cell
  %r430 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 512, i1 true)
  %rok430 = icmp eq i32 %r430, 20
  %m430 = load i64, ptr @add_slt_byte_cell
  %mok430 = icmp eq i64 %m430, 511
  %ok430 = and i1 %rok430, %mok430
  call void @check(i1 %ok430, ptr @add_slt_byte_name)
  store i64 -1, ptr @add_slt_byte_cell
  %r431 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 9223372036854775807, i1 false)
  %rok431 = icmp eq i32 %r431, 20
  %m431 = load i64, ptr @add_slt_byte_cell
  %mok431 = icmp eq i64 %m431, 9223372036854775806
  %ok431 = and i1 %rok431, %mok431
  call void @check(i1 %ok431, ptr @add_slt_byte_name)
  store i64 -1, ptr @add_slt_byte_cell
  %r432 = call i32 @add_slt_byte(ptr @add_slt_byte_cell, i64 -9223372036854775807, i1 true)
  %rok432 = icmp eq i32 %r432, 10
  %m432 = load i64, ptr @add_slt_byte_cell
  %mok432 = icmp eq i64 %m432, -9223372036854775808
  %ok432 = and i1 %rok432, %mok432
  call void @check(i1 %ok432, ptr @add_slt_byte_name)
  store i32 0, ptr @sub_ult_call_cell
  %r433 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok433 = icmp eq i32 %r433, 20
  %m433 = load i32, ptr @sub_ult_call_cell
  %mok433 = icmp eq i32 %m433, 0
  %ok433 = and i1 %rok433, %mok433
  call void @check(i1 %ok433, ptr @sub_ult_call_name)
  store i32 0, ptr @sub_ult_call_cell
  %r434 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok434 = icmp eq i32 %r434, 10
  %m434 = load i32, ptr @sub_ult_call_cell
  %mok434 = icmp eq i32 %m434, -2
  %ok434 = and i1 %rok434, %mok434
  call void @check(i1 %ok434, ptr @sub_ult_call_name)
  store i32 0, ptr @sub_ult_call_cell
  %r435 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok435 = icmp eq i32 %r435, 10
  %m435 = load i32, ptr @sub_ult_call_cell
  %mok435 = icmp eq i32 %m435, -32
  %ok435 = and i1 %rok435, %mok435
  call void @check(i1 %ok435, ptr @sub_ult_call_name)
  store i32 0, ptr @sub_ult_call_cell
  %r436 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok436 = icmp eq i32 %r436, 10
  %m436 = load i32, ptr @sub_ult_call_cell
  %mok436 = icmp eq i32 %m436, -512
  %ok436 = and i1 %rok436, %mok436
  call void @check(i1 %ok436, ptr @sub_ult_call_name)
  store i32 0, ptr @sub_ult_call_cell
  %r437 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok437 = icmp eq i32 %r437, 10
  %m437 = load i32, ptr @sub_ult_call_cell
  %mok437 = icmp eq i32 %m437, -2147483647
  %ok437 = and i1 %rok437, %mok437
  call void @check(i1 %ok437, ptr @sub_ult_call_name)
  store i32 0, ptr @sub_ult_call_cell
  %r438 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok438 = icmp eq i32 %r438, 10
  %m438 = load i32, ptr @sub_ult_call_cell
  %mok438 = icmp eq i32 %m438, 2147483647
  %ok438 = and i1 %rok438, %mok438
  call void @check(i1 %ok438, ptr @sub_ult_call_name)
  store i32 1, ptr @sub_ult_call_cell
  %r439 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok439 = icmp eq i32 %r439, 20
  %m439 = load i32, ptr @sub_ult_call_cell
  %mok439 = icmp eq i32 %m439, 1
  %ok439 = and i1 %rok439, %mok439
  call void @check(i1 %ok439, ptr @sub_ult_call_name)
  store i32 1, ptr @sub_ult_call_cell
  %r440 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok440 = icmp eq i32 %r440, 10
  %m440 = load i32, ptr @sub_ult_call_cell
  %mok440 = icmp eq i32 %m440, -1
  %ok440 = and i1 %rok440, %mok440
  call void @check(i1 %ok440, ptr @sub_ult_call_name)
  store i32 1, ptr @sub_ult_call_cell
  %r441 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok441 = icmp eq i32 %r441, 10
  %m441 = load i32, ptr @sub_ult_call_cell
  %mok441 = icmp eq i32 %m441, -31
  %ok441 = and i1 %rok441, %mok441
  call void @check(i1 %ok441, ptr @sub_ult_call_name)
  store i32 1, ptr @sub_ult_call_cell
  %r442 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok442 = icmp eq i32 %r442, 10
  %m442 = load i32, ptr @sub_ult_call_cell
  %mok442 = icmp eq i32 %m442, -511
  %ok442 = and i1 %rok442, %mok442
  call void @check(i1 %ok442, ptr @sub_ult_call_name)
  store i32 1, ptr @sub_ult_call_cell
  %r443 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok443 = icmp eq i32 %r443, 10
  %m443 = load i32, ptr @sub_ult_call_cell
  %mok443 = icmp eq i32 %m443, -2147483646
  %ok443 = and i1 %rok443, %mok443
  call void @check(i1 %ok443, ptr @sub_ult_call_name)
  store i32 1, ptr @sub_ult_call_cell
  %r444 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok444 = icmp eq i32 %r444, 10
  %m444 = load i32, ptr @sub_ult_call_cell
  %mok444 = icmp eq i32 %m444, -2147483648
  %ok444 = and i1 %rok444, %mok444
  call void @check(i1 %ok444, ptr @sub_ult_call_name)
  store i32 2, ptr @sub_ult_call_cell
  %r445 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok445 = icmp eq i32 %r445, 20
  %m445 = load i32, ptr @sub_ult_call_cell
  %mok445 = icmp eq i32 %m445, 2
  %ok445 = and i1 %rok445, %mok445
  call void @check(i1 %ok445, ptr @sub_ult_call_name)
  store i32 2, ptr @sub_ult_call_cell
  %r446 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok446 = icmp eq i32 %r446, 20
  %m446 = load i32, ptr @sub_ult_call_cell
  %mok446 = icmp eq i32 %m446, 0
  %ok446 = and i1 %rok446, %mok446
  call void @check(i1 %ok446, ptr @sub_ult_call_name)
  store i32 2, ptr @sub_ult_call_cell
  %r447 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok447 = icmp eq i32 %r447, 10
  %m447 = load i32, ptr @sub_ult_call_cell
  %mok447 = icmp eq i32 %m447, -30
  %ok447 = and i1 %rok447, %mok447
  call void @check(i1 %ok447, ptr @sub_ult_call_name)
  store i32 2, ptr @sub_ult_call_cell
  %r448 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok448 = icmp eq i32 %r448, 10
  %m448 = load i32, ptr @sub_ult_call_cell
  %mok448 = icmp eq i32 %m448, -510
  %ok448 = and i1 %rok448, %mok448
  call void @check(i1 %ok448, ptr @sub_ult_call_name)
  store i32 2, ptr @sub_ult_call_cell
  %r449 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok449 = icmp eq i32 %r449, 10
  %m449 = load i32, ptr @sub_ult_call_cell
  %mok449 = icmp eq i32 %m449, -2147483645
  %ok449 = and i1 %rok449, %mok449
  call void @check(i1 %ok449, ptr @sub_ult_call_name)
  store i32 2, ptr @sub_ult_call_cell
  %r450 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok450 = icmp eq i32 %r450, 10
  %m450 = load i32, ptr @sub_ult_call_cell
  %mok450 = icmp eq i32 %m450, -2147483647
  %ok450 = and i1 %rok450, %mok450
  call void @check(i1 %ok450, ptr @sub_ult_call_name)
  store i32 5, ptr @sub_ult_call_cell
  %r451 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok451 = icmp eq i32 %r451, 20
  %m451 = load i32, ptr @sub_ult_call_cell
  %mok451 = icmp eq i32 %m451, 5
  %ok451 = and i1 %rok451, %mok451
  call void @check(i1 %ok451, ptr @sub_ult_call_name)
  store i32 5, ptr @sub_ult_call_cell
  %r452 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok452 = icmp eq i32 %r452, 20
  %m452 = load i32, ptr @sub_ult_call_cell
  %mok452 = icmp eq i32 %m452, 3
  %ok452 = and i1 %rok452, %mok452
  call void @check(i1 %ok452, ptr @sub_ult_call_name)
  store i32 5, ptr @sub_ult_call_cell
  %r453 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok453 = icmp eq i32 %r453, 10
  %m453 = load i32, ptr @sub_ult_call_cell
  %mok453 = icmp eq i32 %m453, -27
  %ok453 = and i1 %rok453, %mok453
  call void @check(i1 %ok453, ptr @sub_ult_call_name)
  store i32 5, ptr @sub_ult_call_cell
  %r454 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok454 = icmp eq i32 %r454, 10
  %m454 = load i32, ptr @sub_ult_call_cell
  %mok454 = icmp eq i32 %m454, -507
  %ok454 = and i1 %rok454, %mok454
  call void @check(i1 %ok454, ptr @sub_ult_call_name)
  store i32 5, ptr @sub_ult_call_cell
  %r455 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok455 = icmp eq i32 %r455, 10
  %m455 = load i32, ptr @sub_ult_call_cell
  %mok455 = icmp eq i32 %m455, -2147483642
  %ok455 = and i1 %rok455, %mok455
  call void @check(i1 %ok455, ptr @sub_ult_call_name)
  store i32 5, ptr @sub_ult_call_cell
  %r456 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok456 = icmp eq i32 %r456, 10
  %m456 = load i32, ptr @sub_ult_call_cell
  %mok456 = icmp eq i32 %m456, -2147483644
  %ok456 = and i1 %rok456, %mok456
  call void @check(i1 %ok456, ptr @sub_ult_call_name)
  store i32 32, ptr @sub_ult_call_cell
  %r457 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok457 = icmp eq i32 %r457, 20
  %m457 = load i32, ptr @sub_ult_call_cell
  %mok457 = icmp eq i32 %m457, 32
  %ok457 = and i1 %rok457, %mok457
  call void @check(i1 %ok457, ptr @sub_ult_call_name)
  store i32 32, ptr @sub_ult_call_cell
  %r458 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok458 = icmp eq i32 %r458, 20
  %m458 = load i32, ptr @sub_ult_call_cell
  %mok458 = icmp eq i32 %m458, 30
  %ok458 = and i1 %rok458, %mok458
  call void @check(i1 %ok458, ptr @sub_ult_call_name)
  store i32 32, ptr @sub_ult_call_cell
  %r459 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok459 = icmp eq i32 %r459, 20
  %m459 = load i32, ptr @sub_ult_call_cell
  %mok459 = icmp eq i32 %m459, 0
  %ok459 = and i1 %rok459, %mok459
  call void @check(i1 %ok459, ptr @sub_ult_call_name)
  store i32 32, ptr @sub_ult_call_cell
  %r460 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok460 = icmp eq i32 %r460, 10
  %m460 = load i32, ptr @sub_ult_call_cell
  %mok460 = icmp eq i32 %m460, -480
  %ok460 = and i1 %rok460, %mok460
  call void @check(i1 %ok460, ptr @sub_ult_call_name)
  store i32 32, ptr @sub_ult_call_cell
  %r461 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok461 = icmp eq i32 %r461, 10
  %m461 = load i32, ptr @sub_ult_call_cell
  %mok461 = icmp eq i32 %m461, -2147483615
  %ok461 = and i1 %rok461, %mok461
  call void @check(i1 %ok461, ptr @sub_ult_call_name)
  store i32 32, ptr @sub_ult_call_cell
  %r462 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok462 = icmp eq i32 %r462, 10
  %m462 = load i32, ptr @sub_ult_call_cell
  %mok462 = icmp eq i32 %m462, -2147483617
  %ok462 = and i1 %rok462, %mok462
  call void @check(i1 %ok462, ptr @sub_ult_call_name)
  store i32 35, ptr @sub_ult_call_cell
  %r463 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok463 = icmp eq i32 %r463, 20
  %m463 = load i32, ptr @sub_ult_call_cell
  %mok463 = icmp eq i32 %m463, 35
  %ok463 = and i1 %rok463, %mok463
  call void @check(i1 %ok463, ptr @sub_ult_call_name)
  store i32 35, ptr @sub_ult_call_cell
  %r464 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok464 = icmp eq i32 %r464, 20
  %m464 = load i32, ptr @sub_ult_call_cell
  %mok464 = icmp eq i32 %m464, 33
  %ok464 = and i1 %rok464, %mok464
  call void @check(i1 %ok464, ptr @sub_ult_call_name)
  store i32 35, ptr @sub_ult_call_cell
  %r465 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok465 = icmp eq i32 %r465, 20
  %m465 = load i32, ptr @sub_ult_call_cell
  %mok465 = icmp eq i32 %m465, 3
  %ok465 = and i1 %rok465, %mok465
  call void @check(i1 %ok465, ptr @sub_ult_call_name)
  store i32 35, ptr @sub_ult_call_cell
  %r466 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok466 = icmp eq i32 %r466, 10
  %m466 = load i32, ptr @sub_ult_call_cell
  %mok466 = icmp eq i32 %m466, -477
  %ok466 = and i1 %rok466, %mok466
  call void @check(i1 %ok466, ptr @sub_ult_call_name)
  store i32 35, ptr @sub_ult_call_cell
  %r467 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok467 = icmp eq i32 %r467, 10
  %m467 = load i32, ptr @sub_ult_call_cell
  %mok467 = icmp eq i32 %m467, -2147483612
  %ok467 = and i1 %rok467, %mok467
  call void @check(i1 %ok467, ptr @sub_ult_call_name)
  store i32 35, ptr @sub_ult_call_cell
  %r468 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok468 = icmp eq i32 %r468, 10
  %m468 = load i32, ptr @sub_ult_call_cell
  %mok468 = icmp eq i32 %m468, -2147483614
  %ok468 = and i1 %rok468, %mok468
  call void @check(i1 %ok468, ptr @sub_ult_call_name)
  store i32 512, ptr @sub_ult_call_cell
  %r469 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok469 = icmp eq i32 %r469, 20
  %m469 = load i32, ptr @sub_ult_call_cell
  %mok469 = icmp eq i32 %m469, 512
  %ok469 = and i1 %rok469, %mok469
  call void @check(i1 %ok469, ptr @sub_ult_call_name)
  store i32 512, ptr @sub_ult_call_cell
  %r470 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok470 = icmp eq i32 %r470, 20
  %m470 = load i32, ptr @sub_ult_call_cell
  %mok470 = icmp eq i32 %m470, 510
  %ok470 = and i1 %rok470, %mok470
  call void @check(i1 %ok470, ptr @sub_ult_call_name)
  store i32 512, ptr @sub_ult_call_cell
  %r471 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok471 = icmp eq i32 %r471, 20
  %m471 = load i32, ptr @sub_ult_call_cell
  %mok471 = icmp eq i32 %m471, 480
  %ok471 = and i1 %rok471, %mok471
  call void @check(i1 %ok471, ptr @sub_ult_call_name)
  store i32 512, ptr @sub_ult_call_cell
  %r472 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok472 = icmp eq i32 %r472, 20
  %m472 = load i32, ptr @sub_ult_call_cell
  %mok472 = icmp eq i32 %m472, 0
  %ok472 = and i1 %rok472, %mok472
  call void @check(i1 %ok472, ptr @sub_ult_call_name)
  store i32 512, ptr @sub_ult_call_cell
  %r473 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok473 = icmp eq i32 %r473, 10
  %m473 = load i32, ptr @sub_ult_call_cell
  %mok473 = icmp eq i32 %m473, -2147483135
  %ok473 = and i1 %rok473, %mok473
  call void @check(i1 %ok473, ptr @sub_ult_call_name)
  store i32 512, ptr @sub_ult_call_cell
  %r474 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok474 = icmp eq i32 %r474, 10
  %m474 = load i32, ptr @sub_ult_call_cell
  %mok474 = icmp eq i32 %m474, -2147483137
  %ok474 = and i1 %rok474, %mok474
  call void @check(i1 %ok474, ptr @sub_ult_call_name)
  store i32 65536, ptr @sub_ult_call_cell
  %r475 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok475 = icmp eq i32 %r475, 20
  %m475 = load i32, ptr @sub_ult_call_cell
  %mok475 = icmp eq i32 %m475, 65536
  %ok475 = and i1 %rok475, %mok475
  call void @check(i1 %ok475, ptr @sub_ult_call_name)
  store i32 65536, ptr @sub_ult_call_cell
  %r476 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok476 = icmp eq i32 %r476, 20
  %m476 = load i32, ptr @sub_ult_call_cell
  %mok476 = icmp eq i32 %m476, 65534
  %ok476 = and i1 %rok476, %mok476
  call void @check(i1 %ok476, ptr @sub_ult_call_name)
  store i32 65536, ptr @sub_ult_call_cell
  %r477 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok477 = icmp eq i32 %r477, 20
  %m477 = load i32, ptr @sub_ult_call_cell
  %mok477 = icmp eq i32 %m477, 65504
  %ok477 = and i1 %rok477, %mok477
  call void @check(i1 %ok477, ptr @sub_ult_call_name)
  store i32 65536, ptr @sub_ult_call_cell
  %r478 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok478 = icmp eq i32 %r478, 20
  %m478 = load i32, ptr @sub_ult_call_cell
  %mok478 = icmp eq i32 %m478, 65024
  %ok478 = and i1 %rok478, %mok478
  call void @check(i1 %ok478, ptr @sub_ult_call_name)
  store i32 65536, ptr @sub_ult_call_cell
  %r479 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok479 = icmp eq i32 %r479, 10
  %m479 = load i32, ptr @sub_ult_call_cell
  %mok479 = icmp eq i32 %m479, -2147418111
  %ok479 = and i1 %rok479, %mok479
  call void @check(i1 %ok479, ptr @sub_ult_call_name)
  store i32 65536, ptr @sub_ult_call_cell
  %r480 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok480 = icmp eq i32 %r480, 10
  %m480 = load i32, ptr @sub_ult_call_cell
  %mok480 = icmp eq i32 %m480, -2147418113
  %ok480 = and i1 %rok480, %mok480
  call void @check(i1 %ok480, ptr @sub_ult_call_name)
  store i32 2147483647, ptr @sub_ult_call_cell
  %r481 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok481 = icmp eq i32 %r481, 20
  %m481 = load i32, ptr @sub_ult_call_cell
  %mok481 = icmp eq i32 %m481, 2147483647
  %ok481 = and i1 %rok481, %mok481
  call void @check(i1 %ok481, ptr @sub_ult_call_name)
  store i32 2147483647, ptr @sub_ult_call_cell
  %r482 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok482 = icmp eq i32 %r482, 20
  %m482 = load i32, ptr @sub_ult_call_cell
  %mok482 = icmp eq i32 %m482, 2147483645
  %ok482 = and i1 %rok482, %mok482
  call void @check(i1 %ok482, ptr @sub_ult_call_name)
  store i32 2147483647, ptr @sub_ult_call_cell
  %r483 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok483 = icmp eq i32 %r483, 20
  %m483 = load i32, ptr @sub_ult_call_cell
  %mok483 = icmp eq i32 %m483, 2147483615
  %ok483 = and i1 %rok483, %mok483
  call void @check(i1 %ok483, ptr @sub_ult_call_name)
  store i32 2147483647, ptr @sub_ult_call_cell
  %r484 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok484 = icmp eq i32 %r484, 20
  %m484 = load i32, ptr @sub_ult_call_cell
  %mok484 = icmp eq i32 %m484, 2147483135
  %ok484 = and i1 %rok484, %mok484
  call void @check(i1 %ok484, ptr @sub_ult_call_name)
  store i32 2147483647, ptr @sub_ult_call_cell
  %r485 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok485 = icmp eq i32 %r485, 20
  %m485 = load i32, ptr @sub_ult_call_cell
  %mok485 = icmp eq i32 %m485, 0
  %ok485 = and i1 %rok485, %mok485
  call void @check(i1 %ok485, ptr @sub_ult_call_name)
  store i32 2147483647, ptr @sub_ult_call_cell
  %r486 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok486 = icmp eq i32 %r486, 10
  %m486 = load i32, ptr @sub_ult_call_cell
  %mok486 = icmp eq i32 %m486, -2
  %ok486 = and i1 %rok486, %mok486
  call void @check(i1 %ok486, ptr @sub_ult_call_name)
  store i32 -2147483648, ptr @sub_ult_call_cell
  %r487 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok487 = icmp eq i32 %r487, 20
  %m487 = load i32, ptr @sub_ult_call_cell
  %mok487 = icmp eq i32 %m487, -2147483648
  %ok487 = and i1 %rok487, %mok487
  call void @check(i1 %ok487, ptr @sub_ult_call_name)
  store i32 -2147483648, ptr @sub_ult_call_cell
  %r488 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok488 = icmp eq i32 %r488, 20
  %m488 = load i32, ptr @sub_ult_call_cell
  %mok488 = icmp eq i32 %m488, 2147483646
  %ok488 = and i1 %rok488, %mok488
  call void @check(i1 %ok488, ptr @sub_ult_call_name)
  store i32 -2147483648, ptr @sub_ult_call_cell
  %r489 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok489 = icmp eq i32 %r489, 20
  %m489 = load i32, ptr @sub_ult_call_cell
  %mok489 = icmp eq i32 %m489, 2147483616
  %ok489 = and i1 %rok489, %mok489
  call void @check(i1 %ok489, ptr @sub_ult_call_name)
  store i32 -2147483648, ptr @sub_ult_call_cell
  %r490 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok490 = icmp eq i32 %r490, 20
  %m490 = load i32, ptr @sub_ult_call_cell
  %mok490 = icmp eq i32 %m490, 2147483136
  %ok490 = and i1 %rok490, %mok490
  call void @check(i1 %ok490, ptr @sub_ult_call_name)
  store i32 -2147483648, ptr @sub_ult_call_cell
  %r491 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok491 = icmp eq i32 %r491, 20
  %m491 = load i32, ptr @sub_ult_call_cell
  %mok491 = icmp eq i32 %m491, 1
  %ok491 = and i1 %rok491, %mok491
  call void @check(i1 %ok491, ptr @sub_ult_call_name)
  store i32 -2147483648, ptr @sub_ult_call_cell
  %r492 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok492 = icmp eq i32 %r492, 10
  %m492 = load i32, ptr @sub_ult_call_cell
  %mok492 = icmp eq i32 %m492, -1
  %ok492 = and i1 %rok492, %mok492
  call void @check(i1 %ok492, ptr @sub_ult_call_name)
  store i32 -2147483647, ptr @sub_ult_call_cell
  %r493 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok493 = icmp eq i32 %r493, 20
  %m493 = load i32, ptr @sub_ult_call_cell
  %mok493 = icmp eq i32 %m493, -2147483647
  %ok493 = and i1 %rok493, %mok493
  call void @check(i1 %ok493, ptr @sub_ult_call_name)
  store i32 -2147483647, ptr @sub_ult_call_cell
  %r494 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok494 = icmp eq i32 %r494, 20
  %m494 = load i32, ptr @sub_ult_call_cell
  %mok494 = icmp eq i32 %m494, 2147483647
  %ok494 = and i1 %rok494, %mok494
  call void @check(i1 %ok494, ptr @sub_ult_call_name)
  store i32 -2147483647, ptr @sub_ult_call_cell
  %r495 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok495 = icmp eq i32 %r495, 20
  %m495 = load i32, ptr @sub_ult_call_cell
  %mok495 = icmp eq i32 %m495, 2147483617
  %ok495 = and i1 %rok495, %mok495
  call void @check(i1 %ok495, ptr @sub_ult_call_name)
  store i32 -2147483647, ptr @sub_ult_call_cell
  %r496 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok496 = icmp eq i32 %r496, 20
  %m496 = load i32, ptr @sub_ult_call_cell
  %mok496 = icmp eq i32 %m496, 2147483137
  %ok496 = and i1 %rok496, %mok496
  call void @check(i1 %ok496, ptr @sub_ult_call_name)
  store i32 -2147483647, ptr @sub_ult_call_cell
  %r497 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok497 = icmp eq i32 %r497, 20
  %m497 = load i32, ptr @sub_ult_call_cell
  %mok497 = icmp eq i32 %m497, 2
  %ok497 = and i1 %rok497, %mok497
  call void @check(i1 %ok497, ptr @sub_ult_call_name)
  store i32 -2147483647, ptr @sub_ult_call_cell
  %r498 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok498 = icmp eq i32 %r498, 20
  %m498 = load i32, ptr @sub_ult_call_cell
  %mok498 = icmp eq i32 %m498, 0
  %ok498 = and i1 %rok498, %mok498
  call void @check(i1 %ok498, ptr @sub_ult_call_name)
  store i32 -1, ptr @sub_ult_call_cell
  %r499 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 0, i1 false)
  %rok499 = icmp eq i32 %r499, 20
  %m499 = load i32, ptr @sub_ult_call_cell
  %mok499 = icmp eq i32 %m499, -1
  %ok499 = and i1 %rok499, %mok499
  call void @check(i1 %ok499, ptr @sub_ult_call_name)
  store i32 -1, ptr @sub_ult_call_cell
  %r500 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2, i1 true)
  %rok500 = icmp eq i32 %r500, 20
  %m500 = load i32, ptr @sub_ult_call_cell
  %mok500 = icmp eq i32 %m500, -3
  %ok500 = and i1 %rok500, %mok500
  call void @check(i1 %ok500, ptr @sub_ult_call_name)
  store i32 -1, ptr @sub_ult_call_cell
  %r501 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 32, i1 false)
  %rok501 = icmp eq i32 %r501, 20
  %m501 = load i32, ptr @sub_ult_call_cell
  %mok501 = icmp eq i32 %m501, -33
  %ok501 = and i1 %rok501, %mok501
  call void @check(i1 %ok501, ptr @sub_ult_call_name)
  store i32 -1, ptr @sub_ult_call_cell
  %r502 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 512, i1 true)
  %rok502 = icmp eq i32 %r502, 20
  %m502 = load i32, ptr @sub_ult_call_cell
  %mok502 = icmp eq i32 %m502, -513
  %ok502 = and i1 %rok502, %mok502
  call void @check(i1 %ok502, ptr @sub_ult_call_name)
  store i32 -1, ptr @sub_ult_call_cell
  %r503 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 2147483647, i1 false)
  %rok503 = icmp eq i32 %r503, 20
  %m503 = load i32, ptr @sub_ult_call_cell
  %mok503 = icmp eq i32 %m503, -2147483648
  %ok503 = and i1 %rok503, %mok503
  call void @check(i1 %ok503, ptr @sub_ult_call_name)
  store i32 -1, ptr @sub_ult_call_cell
  %r504 = call i32 @sub_ult_call(ptr @sub_ult_call_cell, i32 -2147483647, i1 true)
  %rok504 = icmp eq i32 %r504, 20
  %m504 = load i32, ptr @sub_ult_call_cell
  %mok504 = icmp eq i32 %m504, 2147483646
  %ok504 = and i1 %rok504, %mok504
  call void @check(i1 %ok504, ptr @sub_ult_call_name)
  store i32 0, ptr @sub_ult_join_cell
  %r505 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok505 = icmp eq i32 %r505, 20
  %m505 = load i32, ptr @sub_ult_join_cell
  %mok505 = icmp eq i32 %m505, 0
  %ok505 = and i1 %rok505, %mok505
  call void @check(i1 %ok505, ptr @sub_ult_join_name)
  store i32 0, ptr @sub_ult_join_cell
  %r506 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok506 = icmp eq i32 %r506, 10
  %m506 = load i32, ptr @sub_ult_join_cell
  %mok506 = icmp eq i32 %m506, -2
  %ok506 = and i1 %rok506, %mok506
  call void @check(i1 %ok506, ptr @sub_ult_join_name)
  store i32 0, ptr @sub_ult_join_cell
  %r507 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok507 = icmp eq i32 %r507, 10
  %m507 = load i32, ptr @sub_ult_join_cell
  %mok507 = icmp eq i32 %m507, -32
  %ok507 = and i1 %rok507, %mok507
  call void @check(i1 %ok507, ptr @sub_ult_join_name)
  store i32 0, ptr @sub_ult_join_cell
  %r508 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok508 = icmp eq i32 %r508, 10
  %m508 = load i32, ptr @sub_ult_join_cell
  %mok508 = icmp eq i32 %m508, -512
  %ok508 = and i1 %rok508, %mok508
  call void @check(i1 %ok508, ptr @sub_ult_join_name)
  store i32 0, ptr @sub_ult_join_cell
  %r509 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok509 = icmp eq i32 %r509, 10
  %m509 = load i32, ptr @sub_ult_join_cell
  %mok509 = icmp eq i32 %m509, -2147483647
  %ok509 = and i1 %rok509, %mok509
  call void @check(i1 %ok509, ptr @sub_ult_join_name)
  store i32 0, ptr @sub_ult_join_cell
  %r510 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok510 = icmp eq i32 %r510, 10
  %m510 = load i32, ptr @sub_ult_join_cell
  %mok510 = icmp eq i32 %m510, 2147483647
  %ok510 = and i1 %rok510, %mok510
  call void @check(i1 %ok510, ptr @sub_ult_join_name)
  store i32 1, ptr @sub_ult_join_cell
  %r511 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok511 = icmp eq i32 %r511, 20
  %m511 = load i32, ptr @sub_ult_join_cell
  %mok511 = icmp eq i32 %m511, 1
  %ok511 = and i1 %rok511, %mok511
  call void @check(i1 %ok511, ptr @sub_ult_join_name)
  store i32 1, ptr @sub_ult_join_cell
  %r512 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok512 = icmp eq i32 %r512, 10
  %m512 = load i32, ptr @sub_ult_join_cell
  %mok512 = icmp eq i32 %m512, -1
  %ok512 = and i1 %rok512, %mok512
  call void @check(i1 %ok512, ptr @sub_ult_join_name)
  store i32 1, ptr @sub_ult_join_cell
  %r513 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok513 = icmp eq i32 %r513, 10
  %m513 = load i32, ptr @sub_ult_join_cell
  %mok513 = icmp eq i32 %m513, -31
  %ok513 = and i1 %rok513, %mok513
  call void @check(i1 %ok513, ptr @sub_ult_join_name)
  store i32 1, ptr @sub_ult_join_cell
  %r514 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok514 = icmp eq i32 %r514, 10
  %m514 = load i32, ptr @sub_ult_join_cell
  %mok514 = icmp eq i32 %m514, -511
  %ok514 = and i1 %rok514, %mok514
  call void @check(i1 %ok514, ptr @sub_ult_join_name)
  store i32 1, ptr @sub_ult_join_cell
  %r515 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok515 = icmp eq i32 %r515, 10
  %m515 = load i32, ptr @sub_ult_join_cell
  %mok515 = icmp eq i32 %m515, -2147483646
  %ok515 = and i1 %rok515, %mok515
  call void @check(i1 %ok515, ptr @sub_ult_join_name)
  store i32 1, ptr @sub_ult_join_cell
  %r516 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok516 = icmp eq i32 %r516, 10
  %m516 = load i32, ptr @sub_ult_join_cell
  %mok516 = icmp eq i32 %m516, -2147483648
  %ok516 = and i1 %rok516, %mok516
  call void @check(i1 %ok516, ptr @sub_ult_join_name)
  store i32 2, ptr @sub_ult_join_cell
  %r517 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok517 = icmp eq i32 %r517, 20
  %m517 = load i32, ptr @sub_ult_join_cell
  %mok517 = icmp eq i32 %m517, 2
  %ok517 = and i1 %rok517, %mok517
  call void @check(i1 %ok517, ptr @sub_ult_join_name)
  store i32 2, ptr @sub_ult_join_cell
  %r518 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok518 = icmp eq i32 %r518, 20
  %m518 = load i32, ptr @sub_ult_join_cell
  %mok518 = icmp eq i32 %m518, 0
  %ok518 = and i1 %rok518, %mok518
  call void @check(i1 %ok518, ptr @sub_ult_join_name)
  store i32 2, ptr @sub_ult_join_cell
  %r519 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok519 = icmp eq i32 %r519, 10
  %m519 = load i32, ptr @sub_ult_join_cell
  %mok519 = icmp eq i32 %m519, -30
  %ok519 = and i1 %rok519, %mok519
  call void @check(i1 %ok519, ptr @sub_ult_join_name)
  store i32 2, ptr @sub_ult_join_cell
  %r520 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok520 = icmp eq i32 %r520, 10
  %m520 = load i32, ptr @sub_ult_join_cell
  %mok520 = icmp eq i32 %m520, -510
  %ok520 = and i1 %rok520, %mok520
  call void @check(i1 %ok520, ptr @sub_ult_join_name)
  store i32 2, ptr @sub_ult_join_cell
  %r521 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok521 = icmp eq i32 %r521, 10
  %m521 = load i32, ptr @sub_ult_join_cell
  %mok521 = icmp eq i32 %m521, -2147483645
  %ok521 = and i1 %rok521, %mok521
  call void @check(i1 %ok521, ptr @sub_ult_join_name)
  store i32 2, ptr @sub_ult_join_cell
  %r522 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok522 = icmp eq i32 %r522, 10
  %m522 = load i32, ptr @sub_ult_join_cell
  %mok522 = icmp eq i32 %m522, -2147483647
  %ok522 = and i1 %rok522, %mok522
  call void @check(i1 %ok522, ptr @sub_ult_join_name)
  store i32 5, ptr @sub_ult_join_cell
  %r523 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok523 = icmp eq i32 %r523, 20
  %m523 = load i32, ptr @sub_ult_join_cell
  %mok523 = icmp eq i32 %m523, 5
  %ok523 = and i1 %rok523, %mok523
  call void @check(i1 %ok523, ptr @sub_ult_join_name)
  store i32 5, ptr @sub_ult_join_cell
  %r524 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok524 = icmp eq i32 %r524, 20
  %m524 = load i32, ptr @sub_ult_join_cell
  %mok524 = icmp eq i32 %m524, 3
  %ok524 = and i1 %rok524, %mok524
  call void @check(i1 %ok524, ptr @sub_ult_join_name)
  store i32 5, ptr @sub_ult_join_cell
  %r525 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok525 = icmp eq i32 %r525, 10
  %m525 = load i32, ptr @sub_ult_join_cell
  %mok525 = icmp eq i32 %m525, -27
  %ok525 = and i1 %rok525, %mok525
  call void @check(i1 %ok525, ptr @sub_ult_join_name)
  store i32 5, ptr @sub_ult_join_cell
  %r526 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok526 = icmp eq i32 %r526, 10
  %m526 = load i32, ptr @sub_ult_join_cell
  %mok526 = icmp eq i32 %m526, -507
  %ok526 = and i1 %rok526, %mok526
  call void @check(i1 %ok526, ptr @sub_ult_join_name)
  store i32 5, ptr @sub_ult_join_cell
  %r527 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok527 = icmp eq i32 %r527, 10
  %m527 = load i32, ptr @sub_ult_join_cell
  %mok527 = icmp eq i32 %m527, -2147483642
  %ok527 = and i1 %rok527, %mok527
  call void @check(i1 %ok527, ptr @sub_ult_join_name)
  store i32 5, ptr @sub_ult_join_cell
  %r528 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok528 = icmp eq i32 %r528, 10
  %m528 = load i32, ptr @sub_ult_join_cell
  %mok528 = icmp eq i32 %m528, -2147483644
  %ok528 = and i1 %rok528, %mok528
  call void @check(i1 %ok528, ptr @sub_ult_join_name)
  store i32 32, ptr @sub_ult_join_cell
  %r529 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok529 = icmp eq i32 %r529, 20
  %m529 = load i32, ptr @sub_ult_join_cell
  %mok529 = icmp eq i32 %m529, 32
  %ok529 = and i1 %rok529, %mok529
  call void @check(i1 %ok529, ptr @sub_ult_join_name)
  store i32 32, ptr @sub_ult_join_cell
  %r530 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok530 = icmp eq i32 %r530, 20
  %m530 = load i32, ptr @sub_ult_join_cell
  %mok530 = icmp eq i32 %m530, 30
  %ok530 = and i1 %rok530, %mok530
  call void @check(i1 %ok530, ptr @sub_ult_join_name)
  store i32 32, ptr @sub_ult_join_cell
  %r531 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok531 = icmp eq i32 %r531, 20
  %m531 = load i32, ptr @sub_ult_join_cell
  %mok531 = icmp eq i32 %m531, 0
  %ok531 = and i1 %rok531, %mok531
  call void @check(i1 %ok531, ptr @sub_ult_join_name)
  store i32 32, ptr @sub_ult_join_cell
  %r532 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok532 = icmp eq i32 %r532, 10
  %m532 = load i32, ptr @sub_ult_join_cell
  %mok532 = icmp eq i32 %m532, -480
  %ok532 = and i1 %rok532, %mok532
  call void @check(i1 %ok532, ptr @sub_ult_join_name)
  store i32 32, ptr @sub_ult_join_cell
  %r533 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok533 = icmp eq i32 %r533, 10
  %m533 = load i32, ptr @sub_ult_join_cell
  %mok533 = icmp eq i32 %m533, -2147483615
  %ok533 = and i1 %rok533, %mok533
  call void @check(i1 %ok533, ptr @sub_ult_join_name)
  store i32 32, ptr @sub_ult_join_cell
  %r534 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok534 = icmp eq i32 %r534, 10
  %m534 = load i32, ptr @sub_ult_join_cell
  %mok534 = icmp eq i32 %m534, -2147483617
  %ok534 = and i1 %rok534, %mok534
  call void @check(i1 %ok534, ptr @sub_ult_join_name)
  store i32 35, ptr @sub_ult_join_cell
  %r535 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok535 = icmp eq i32 %r535, 20
  %m535 = load i32, ptr @sub_ult_join_cell
  %mok535 = icmp eq i32 %m535, 35
  %ok535 = and i1 %rok535, %mok535
  call void @check(i1 %ok535, ptr @sub_ult_join_name)
  store i32 35, ptr @sub_ult_join_cell
  %r536 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok536 = icmp eq i32 %r536, 20
  %m536 = load i32, ptr @sub_ult_join_cell
  %mok536 = icmp eq i32 %m536, 33
  %ok536 = and i1 %rok536, %mok536
  call void @check(i1 %ok536, ptr @sub_ult_join_name)
  store i32 35, ptr @sub_ult_join_cell
  %r537 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok537 = icmp eq i32 %r537, 20
  %m537 = load i32, ptr @sub_ult_join_cell
  %mok537 = icmp eq i32 %m537, 3
  %ok537 = and i1 %rok537, %mok537
  call void @check(i1 %ok537, ptr @sub_ult_join_name)
  store i32 35, ptr @sub_ult_join_cell
  %r538 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok538 = icmp eq i32 %r538, 10
  %m538 = load i32, ptr @sub_ult_join_cell
  %mok538 = icmp eq i32 %m538, -477
  %ok538 = and i1 %rok538, %mok538
  call void @check(i1 %ok538, ptr @sub_ult_join_name)
  store i32 35, ptr @sub_ult_join_cell
  %r539 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok539 = icmp eq i32 %r539, 10
  %m539 = load i32, ptr @sub_ult_join_cell
  %mok539 = icmp eq i32 %m539, -2147483612
  %ok539 = and i1 %rok539, %mok539
  call void @check(i1 %ok539, ptr @sub_ult_join_name)
  store i32 35, ptr @sub_ult_join_cell
  %r540 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok540 = icmp eq i32 %r540, 10
  %m540 = load i32, ptr @sub_ult_join_cell
  %mok540 = icmp eq i32 %m540, -2147483614
  %ok540 = and i1 %rok540, %mok540
  call void @check(i1 %ok540, ptr @sub_ult_join_name)
  store i32 512, ptr @sub_ult_join_cell
  %r541 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok541 = icmp eq i32 %r541, 20
  %m541 = load i32, ptr @sub_ult_join_cell
  %mok541 = icmp eq i32 %m541, 512
  %ok541 = and i1 %rok541, %mok541
  call void @check(i1 %ok541, ptr @sub_ult_join_name)
  store i32 512, ptr @sub_ult_join_cell
  %r542 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok542 = icmp eq i32 %r542, 20
  %m542 = load i32, ptr @sub_ult_join_cell
  %mok542 = icmp eq i32 %m542, 510
  %ok542 = and i1 %rok542, %mok542
  call void @check(i1 %ok542, ptr @sub_ult_join_name)
  store i32 512, ptr @sub_ult_join_cell
  %r543 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok543 = icmp eq i32 %r543, 20
  %m543 = load i32, ptr @sub_ult_join_cell
  %mok543 = icmp eq i32 %m543, 480
  %ok543 = and i1 %rok543, %mok543
  call void @check(i1 %ok543, ptr @sub_ult_join_name)
  store i32 512, ptr @sub_ult_join_cell
  %r544 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok544 = icmp eq i32 %r544, 20
  %m544 = load i32, ptr @sub_ult_join_cell
  %mok544 = icmp eq i32 %m544, 0
  %ok544 = and i1 %rok544, %mok544
  call void @check(i1 %ok544, ptr @sub_ult_join_name)
  store i32 512, ptr @sub_ult_join_cell
  %r545 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok545 = icmp eq i32 %r545, 10
  %m545 = load i32, ptr @sub_ult_join_cell
  %mok545 = icmp eq i32 %m545, -2147483135
  %ok545 = and i1 %rok545, %mok545
  call void @check(i1 %ok545, ptr @sub_ult_join_name)
  store i32 512, ptr @sub_ult_join_cell
  %r546 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok546 = icmp eq i32 %r546, 10
  %m546 = load i32, ptr @sub_ult_join_cell
  %mok546 = icmp eq i32 %m546, -2147483137
  %ok546 = and i1 %rok546, %mok546
  call void @check(i1 %ok546, ptr @sub_ult_join_name)
  store i32 65536, ptr @sub_ult_join_cell
  %r547 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok547 = icmp eq i32 %r547, 20
  %m547 = load i32, ptr @sub_ult_join_cell
  %mok547 = icmp eq i32 %m547, 65536
  %ok547 = and i1 %rok547, %mok547
  call void @check(i1 %ok547, ptr @sub_ult_join_name)
  store i32 65536, ptr @sub_ult_join_cell
  %r548 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok548 = icmp eq i32 %r548, 20
  %m548 = load i32, ptr @sub_ult_join_cell
  %mok548 = icmp eq i32 %m548, 65534
  %ok548 = and i1 %rok548, %mok548
  call void @check(i1 %ok548, ptr @sub_ult_join_name)
  store i32 65536, ptr @sub_ult_join_cell
  %r549 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok549 = icmp eq i32 %r549, 20
  %m549 = load i32, ptr @sub_ult_join_cell
  %mok549 = icmp eq i32 %m549, 65504
  %ok549 = and i1 %rok549, %mok549
  call void @check(i1 %ok549, ptr @sub_ult_join_name)
  store i32 65536, ptr @sub_ult_join_cell
  %r550 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok550 = icmp eq i32 %r550, 20
  %m550 = load i32, ptr @sub_ult_join_cell
  %mok550 = icmp eq i32 %m550, 65024
  %ok550 = and i1 %rok550, %mok550
  call void @check(i1 %ok550, ptr @sub_ult_join_name)
  store i32 65536, ptr @sub_ult_join_cell
  %r551 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok551 = icmp eq i32 %r551, 10
  %m551 = load i32, ptr @sub_ult_join_cell
  %mok551 = icmp eq i32 %m551, -2147418111
  %ok551 = and i1 %rok551, %mok551
  call void @check(i1 %ok551, ptr @sub_ult_join_name)
  store i32 65536, ptr @sub_ult_join_cell
  %r552 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok552 = icmp eq i32 %r552, 10
  %m552 = load i32, ptr @sub_ult_join_cell
  %mok552 = icmp eq i32 %m552, -2147418113
  %ok552 = and i1 %rok552, %mok552
  call void @check(i1 %ok552, ptr @sub_ult_join_name)
  store i32 2147483647, ptr @sub_ult_join_cell
  %r553 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok553 = icmp eq i32 %r553, 20
  %m553 = load i32, ptr @sub_ult_join_cell
  %mok553 = icmp eq i32 %m553, 2147483647
  %ok553 = and i1 %rok553, %mok553
  call void @check(i1 %ok553, ptr @sub_ult_join_name)
  store i32 2147483647, ptr @sub_ult_join_cell
  %r554 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok554 = icmp eq i32 %r554, 20
  %m554 = load i32, ptr @sub_ult_join_cell
  %mok554 = icmp eq i32 %m554, 2147483645
  %ok554 = and i1 %rok554, %mok554
  call void @check(i1 %ok554, ptr @sub_ult_join_name)
  store i32 2147483647, ptr @sub_ult_join_cell
  %r555 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok555 = icmp eq i32 %r555, 20
  %m555 = load i32, ptr @sub_ult_join_cell
  %mok555 = icmp eq i32 %m555, 2147483615
  %ok555 = and i1 %rok555, %mok555
  call void @check(i1 %ok555, ptr @sub_ult_join_name)
  store i32 2147483647, ptr @sub_ult_join_cell
  %r556 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok556 = icmp eq i32 %r556, 20
  %m556 = load i32, ptr @sub_ult_join_cell
  %mok556 = icmp eq i32 %m556, 2147483135
  %ok556 = and i1 %rok556, %mok556
  call void @check(i1 %ok556, ptr @sub_ult_join_name)
  store i32 2147483647, ptr @sub_ult_join_cell
  %r557 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok557 = icmp eq i32 %r557, 20
  %m557 = load i32, ptr @sub_ult_join_cell
  %mok557 = icmp eq i32 %m557, 0
  %ok557 = and i1 %rok557, %mok557
  call void @check(i1 %ok557, ptr @sub_ult_join_name)
  store i32 2147483647, ptr @sub_ult_join_cell
  %r558 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok558 = icmp eq i32 %r558, 10
  %m558 = load i32, ptr @sub_ult_join_cell
  %mok558 = icmp eq i32 %m558, -2
  %ok558 = and i1 %rok558, %mok558
  call void @check(i1 %ok558, ptr @sub_ult_join_name)
  store i32 -2147483648, ptr @sub_ult_join_cell
  %r559 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok559 = icmp eq i32 %r559, 20
  %m559 = load i32, ptr @sub_ult_join_cell
  %mok559 = icmp eq i32 %m559, -2147483648
  %ok559 = and i1 %rok559, %mok559
  call void @check(i1 %ok559, ptr @sub_ult_join_name)
  store i32 -2147483648, ptr @sub_ult_join_cell
  %r560 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok560 = icmp eq i32 %r560, 20
  %m560 = load i32, ptr @sub_ult_join_cell
  %mok560 = icmp eq i32 %m560, 2147483646
  %ok560 = and i1 %rok560, %mok560
  call void @check(i1 %ok560, ptr @sub_ult_join_name)
  store i32 -2147483648, ptr @sub_ult_join_cell
  %r561 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok561 = icmp eq i32 %r561, 20
  %m561 = load i32, ptr @sub_ult_join_cell
  %mok561 = icmp eq i32 %m561, 2147483616
  %ok561 = and i1 %rok561, %mok561
  call void @check(i1 %ok561, ptr @sub_ult_join_name)
  store i32 -2147483648, ptr @sub_ult_join_cell
  %r562 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok562 = icmp eq i32 %r562, 20
  %m562 = load i32, ptr @sub_ult_join_cell
  %mok562 = icmp eq i32 %m562, 2147483136
  %ok562 = and i1 %rok562, %mok562
  call void @check(i1 %ok562, ptr @sub_ult_join_name)
  store i32 -2147483648, ptr @sub_ult_join_cell
  %r563 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok563 = icmp eq i32 %r563, 20
  %m563 = load i32, ptr @sub_ult_join_cell
  %mok563 = icmp eq i32 %m563, 1
  %ok563 = and i1 %rok563, %mok563
  call void @check(i1 %ok563, ptr @sub_ult_join_name)
  store i32 -2147483648, ptr @sub_ult_join_cell
  %r564 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok564 = icmp eq i32 %r564, 10
  %m564 = load i32, ptr @sub_ult_join_cell
  %mok564 = icmp eq i32 %m564, -1
  %ok564 = and i1 %rok564, %mok564
  call void @check(i1 %ok564, ptr @sub_ult_join_name)
  store i32 -2147483647, ptr @sub_ult_join_cell
  %r565 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok565 = icmp eq i32 %r565, 20
  %m565 = load i32, ptr @sub_ult_join_cell
  %mok565 = icmp eq i32 %m565, -2147483647
  %ok565 = and i1 %rok565, %mok565
  call void @check(i1 %ok565, ptr @sub_ult_join_name)
  store i32 -2147483647, ptr @sub_ult_join_cell
  %r566 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok566 = icmp eq i32 %r566, 20
  %m566 = load i32, ptr @sub_ult_join_cell
  %mok566 = icmp eq i32 %m566, 2147483647
  %ok566 = and i1 %rok566, %mok566
  call void @check(i1 %ok566, ptr @sub_ult_join_name)
  store i32 -2147483647, ptr @sub_ult_join_cell
  %r567 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok567 = icmp eq i32 %r567, 20
  %m567 = load i32, ptr @sub_ult_join_cell
  %mok567 = icmp eq i32 %m567, 2147483617
  %ok567 = and i1 %rok567, %mok567
  call void @check(i1 %ok567, ptr @sub_ult_join_name)
  store i32 -2147483647, ptr @sub_ult_join_cell
  %r568 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok568 = icmp eq i32 %r568, 20
  %m568 = load i32, ptr @sub_ult_join_cell
  %mok568 = icmp eq i32 %m568, 2147483137
  %ok568 = and i1 %rok568, %mok568
  call void @check(i1 %ok568, ptr @sub_ult_join_name)
  store i32 -2147483647, ptr @sub_ult_join_cell
  %r569 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok569 = icmp eq i32 %r569, 20
  %m569 = load i32, ptr @sub_ult_join_cell
  %mok569 = icmp eq i32 %m569, 2
  %ok569 = and i1 %rok569, %mok569
  call void @check(i1 %ok569, ptr @sub_ult_join_name)
  store i32 -2147483647, ptr @sub_ult_join_cell
  %r570 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok570 = icmp eq i32 %r570, 20
  %m570 = load i32, ptr @sub_ult_join_cell
  %mok570 = icmp eq i32 %m570, 0
  %ok570 = and i1 %rok570, %mok570
  call void @check(i1 %ok570, ptr @sub_ult_join_name)
  store i32 -1, ptr @sub_ult_join_cell
  %r571 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 0, i1 false)
  %rok571 = icmp eq i32 %r571, 20
  %m571 = load i32, ptr @sub_ult_join_cell
  %mok571 = icmp eq i32 %m571, -1
  %ok571 = and i1 %rok571, %mok571
  call void @check(i1 %ok571, ptr @sub_ult_join_name)
  store i32 -1, ptr @sub_ult_join_cell
  %r572 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2, i1 true)
  %rok572 = icmp eq i32 %r572, 20
  %m572 = load i32, ptr @sub_ult_join_cell
  %mok572 = icmp eq i32 %m572, -3
  %ok572 = and i1 %rok572, %mok572
  call void @check(i1 %ok572, ptr @sub_ult_join_name)
  store i32 -1, ptr @sub_ult_join_cell
  %r573 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 32, i1 false)
  %rok573 = icmp eq i32 %r573, 20
  %m573 = load i32, ptr @sub_ult_join_cell
  %mok573 = icmp eq i32 %m573, -33
  %ok573 = and i1 %rok573, %mok573
  call void @check(i1 %ok573, ptr @sub_ult_join_name)
  store i32 -1, ptr @sub_ult_join_cell
  %r574 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 512, i1 true)
  %rok574 = icmp eq i32 %r574, 20
  %m574 = load i32, ptr @sub_ult_join_cell
  %mok574 = icmp eq i32 %m574, -513
  %ok574 = and i1 %rok574, %mok574
  call void @check(i1 %ok574, ptr @sub_ult_join_name)
  store i32 -1, ptr @sub_ult_join_cell
  %r575 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 2147483647, i1 false)
  %rok575 = icmp eq i32 %r575, 20
  %m575 = load i32, ptr @sub_ult_join_cell
  %mok575 = icmp eq i32 %m575, -2147483648
  %ok575 = and i1 %rok575, %mok575
  call void @check(i1 %ok575, ptr @sub_ult_join_name)
  store i32 -1, ptr @sub_ult_join_cell
  %r576 = call i32 @sub_ult_join(ptr @sub_ult_join_cell, i32 -2147483647, i1 true)
  %rok576 = icmp eq i32 %r576, 20
  %m576 = load i32, ptr @sub_ult_join_cell
  %mok576 = icmp eq i32 %m576, 2147483646
  %ok576 = and i1 %rok576, %mok576
  call void @check(i1 %ok576, ptr @sub_ult_join_name)
  store i16 0, ptr @sub_ugt_call_cell
  %r577 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok577 = icmp eq i32 %r577, 20
  %m577 = load i16, ptr @sub_ugt_call_cell
  %mok577 = icmp eq i16 %m577, 0
  %ok577 = and i1 %rok577, %mok577
  call void @check(i1 %ok577, ptr @sub_ugt_call_name)
  store i16 0, ptr @sub_ugt_call_cell
  %r578 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok578 = icmp eq i32 %r578, 20
  %m578 = load i16, ptr @sub_ugt_call_cell
  %mok578 = icmp eq i16 %m578, -2
  %ok578 = and i1 %rok578, %mok578
  call void @check(i1 %ok578, ptr @sub_ugt_call_name)
  store i16 0, ptr @sub_ugt_call_cell
  %r579 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok579 = icmp eq i32 %r579, 20
  %m579 = load i16, ptr @sub_ugt_call_cell
  %mok579 = icmp eq i16 %m579, -32
  %ok579 = and i1 %rok579, %mok579
  call void @check(i1 %ok579, ptr @sub_ugt_call_name)
  store i16 0, ptr @sub_ugt_call_cell
  %r580 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok580 = icmp eq i32 %r580, 20
  %m580 = load i16, ptr @sub_ugt_call_cell
  %mok580 = icmp eq i16 %m580, -256
  %ok580 = and i1 %rok580, %mok580
  call void @check(i1 %ok580, ptr @sub_ugt_call_name)
  store i16 0, ptr @sub_ugt_call_cell
  %r581 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok581 = icmp eq i32 %r581, 20
  %m581 = load i16, ptr @sub_ugt_call_cell
  %mok581 = icmp eq i16 %m581, -32767
  %ok581 = and i1 %rok581, %mok581
  call void @check(i1 %ok581, ptr @sub_ugt_call_name)
  store i16 0, ptr @sub_ugt_call_cell
  %r582 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok582 = icmp eq i32 %r582, 20
  %m582 = load i16, ptr @sub_ugt_call_cell
  %mok582 = icmp eq i16 %m582, 32767
  %ok582 = and i1 %rok582, %mok582
  call void @check(i1 %ok582, ptr @sub_ugt_call_name)
  store i16 1, ptr @sub_ugt_call_cell
  %r583 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok583 = icmp eq i32 %r583, 10
  %m583 = load i16, ptr @sub_ugt_call_cell
  %mok583 = icmp eq i16 %m583, 1
  %ok583 = and i1 %rok583, %mok583
  call void @check(i1 %ok583, ptr @sub_ugt_call_name)
  store i16 1, ptr @sub_ugt_call_cell
  %r584 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok584 = icmp eq i32 %r584, 20
  %m584 = load i16, ptr @sub_ugt_call_cell
  %mok584 = icmp eq i16 %m584, -1
  %ok584 = and i1 %rok584, %mok584
  call void @check(i1 %ok584, ptr @sub_ugt_call_name)
  store i16 1, ptr @sub_ugt_call_cell
  %r585 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok585 = icmp eq i32 %r585, 20
  %m585 = load i16, ptr @sub_ugt_call_cell
  %mok585 = icmp eq i16 %m585, -31
  %ok585 = and i1 %rok585, %mok585
  call void @check(i1 %ok585, ptr @sub_ugt_call_name)
  store i16 1, ptr @sub_ugt_call_cell
  %r586 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok586 = icmp eq i32 %r586, 20
  %m586 = load i16, ptr @sub_ugt_call_cell
  %mok586 = icmp eq i16 %m586, -255
  %ok586 = and i1 %rok586, %mok586
  call void @check(i1 %ok586, ptr @sub_ugt_call_name)
  store i16 1, ptr @sub_ugt_call_cell
  %r587 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok587 = icmp eq i32 %r587, 20
  %m587 = load i16, ptr @sub_ugt_call_cell
  %mok587 = icmp eq i16 %m587, -32766
  %ok587 = and i1 %rok587, %mok587
  call void @check(i1 %ok587, ptr @sub_ugt_call_name)
  store i16 1, ptr @sub_ugt_call_cell
  %r588 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok588 = icmp eq i32 %r588, 20
  %m588 = load i16, ptr @sub_ugt_call_cell
  %mok588 = icmp eq i16 %m588, -32768
  %ok588 = and i1 %rok588, %mok588
  call void @check(i1 %ok588, ptr @sub_ugt_call_name)
  store i16 2, ptr @sub_ugt_call_cell
  %r589 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok589 = icmp eq i32 %r589, 10
  %m589 = load i16, ptr @sub_ugt_call_cell
  %mok589 = icmp eq i16 %m589, 2
  %ok589 = and i1 %rok589, %mok589
  call void @check(i1 %ok589, ptr @sub_ugt_call_name)
  store i16 2, ptr @sub_ugt_call_cell
  %r590 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok590 = icmp eq i32 %r590, 20
  %m590 = load i16, ptr @sub_ugt_call_cell
  %mok590 = icmp eq i16 %m590, 0
  %ok590 = and i1 %rok590, %mok590
  call void @check(i1 %ok590, ptr @sub_ugt_call_name)
  store i16 2, ptr @sub_ugt_call_cell
  %r591 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok591 = icmp eq i32 %r591, 20
  %m591 = load i16, ptr @sub_ugt_call_cell
  %mok591 = icmp eq i16 %m591, -30
  %ok591 = and i1 %rok591, %mok591
  call void @check(i1 %ok591, ptr @sub_ugt_call_name)
  store i16 2, ptr @sub_ugt_call_cell
  %r592 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok592 = icmp eq i32 %r592, 20
  %m592 = load i16, ptr @sub_ugt_call_cell
  %mok592 = icmp eq i16 %m592, -254
  %ok592 = and i1 %rok592, %mok592
  call void @check(i1 %ok592, ptr @sub_ugt_call_name)
  store i16 2, ptr @sub_ugt_call_cell
  %r593 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok593 = icmp eq i32 %r593, 20
  %m593 = load i16, ptr @sub_ugt_call_cell
  %mok593 = icmp eq i16 %m593, -32765
  %ok593 = and i1 %rok593, %mok593
  call void @check(i1 %ok593, ptr @sub_ugt_call_name)
  store i16 2, ptr @sub_ugt_call_cell
  %r594 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok594 = icmp eq i32 %r594, 20
  %m594 = load i16, ptr @sub_ugt_call_cell
  %mok594 = icmp eq i16 %m594, -32767
  %ok594 = and i1 %rok594, %mok594
  call void @check(i1 %ok594, ptr @sub_ugt_call_name)
  store i16 5, ptr @sub_ugt_call_cell
  %r595 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok595 = icmp eq i32 %r595, 10
  %m595 = load i16, ptr @sub_ugt_call_cell
  %mok595 = icmp eq i16 %m595, 5
  %ok595 = and i1 %rok595, %mok595
  call void @check(i1 %ok595, ptr @sub_ugt_call_name)
  store i16 5, ptr @sub_ugt_call_cell
  %r596 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok596 = icmp eq i32 %r596, 10
  %m596 = load i16, ptr @sub_ugt_call_cell
  %mok596 = icmp eq i16 %m596, 3
  %ok596 = and i1 %rok596, %mok596
  call void @check(i1 %ok596, ptr @sub_ugt_call_name)
  store i16 5, ptr @sub_ugt_call_cell
  %r597 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok597 = icmp eq i32 %r597, 20
  %m597 = load i16, ptr @sub_ugt_call_cell
  %mok597 = icmp eq i16 %m597, -27
  %ok597 = and i1 %rok597, %mok597
  call void @check(i1 %ok597, ptr @sub_ugt_call_name)
  store i16 5, ptr @sub_ugt_call_cell
  %r598 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok598 = icmp eq i32 %r598, 20
  %m598 = load i16, ptr @sub_ugt_call_cell
  %mok598 = icmp eq i16 %m598, -251
  %ok598 = and i1 %rok598, %mok598
  call void @check(i1 %ok598, ptr @sub_ugt_call_name)
  store i16 5, ptr @sub_ugt_call_cell
  %r599 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok599 = icmp eq i32 %r599, 20
  %m599 = load i16, ptr @sub_ugt_call_cell
  %mok599 = icmp eq i16 %m599, -32762
  %ok599 = and i1 %rok599, %mok599
  call void @check(i1 %ok599, ptr @sub_ugt_call_name)
  store i16 5, ptr @sub_ugt_call_cell
  %r600 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok600 = icmp eq i32 %r600, 20
  %m600 = load i16, ptr @sub_ugt_call_cell
  %mok600 = icmp eq i16 %m600, -32764
  %ok600 = and i1 %rok600, %mok600
  call void @check(i1 %ok600, ptr @sub_ugt_call_name)
  store i16 32, ptr @sub_ugt_call_cell
  %r601 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok601 = icmp eq i32 %r601, 10
  %m601 = load i16, ptr @sub_ugt_call_cell
  %mok601 = icmp eq i16 %m601, 32
  %ok601 = and i1 %rok601, %mok601
  call void @check(i1 %ok601, ptr @sub_ugt_call_name)
  store i16 32, ptr @sub_ugt_call_cell
  %r602 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok602 = icmp eq i32 %r602, 10
  %m602 = load i16, ptr @sub_ugt_call_cell
  %mok602 = icmp eq i16 %m602, 30
  %ok602 = and i1 %rok602, %mok602
  call void @check(i1 %ok602, ptr @sub_ugt_call_name)
  store i16 32, ptr @sub_ugt_call_cell
  %r603 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok603 = icmp eq i32 %r603, 20
  %m603 = load i16, ptr @sub_ugt_call_cell
  %mok603 = icmp eq i16 %m603, 0
  %ok603 = and i1 %rok603, %mok603
  call void @check(i1 %ok603, ptr @sub_ugt_call_name)
  store i16 32, ptr @sub_ugt_call_cell
  %r604 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok604 = icmp eq i32 %r604, 20
  %m604 = load i16, ptr @sub_ugt_call_cell
  %mok604 = icmp eq i16 %m604, -224
  %ok604 = and i1 %rok604, %mok604
  call void @check(i1 %ok604, ptr @sub_ugt_call_name)
  store i16 32, ptr @sub_ugt_call_cell
  %r605 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok605 = icmp eq i32 %r605, 20
  %m605 = load i16, ptr @sub_ugt_call_cell
  %mok605 = icmp eq i16 %m605, -32735
  %ok605 = and i1 %rok605, %mok605
  call void @check(i1 %ok605, ptr @sub_ugt_call_name)
  store i16 32, ptr @sub_ugt_call_cell
  %r606 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok606 = icmp eq i32 %r606, 20
  %m606 = load i16, ptr @sub_ugt_call_cell
  %mok606 = icmp eq i16 %m606, -32737
  %ok606 = and i1 %rok606, %mok606
  call void @check(i1 %ok606, ptr @sub_ugt_call_name)
  store i16 35, ptr @sub_ugt_call_cell
  %r607 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok607 = icmp eq i32 %r607, 10
  %m607 = load i16, ptr @sub_ugt_call_cell
  %mok607 = icmp eq i16 %m607, 35
  %ok607 = and i1 %rok607, %mok607
  call void @check(i1 %ok607, ptr @sub_ugt_call_name)
  store i16 35, ptr @sub_ugt_call_cell
  %r608 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok608 = icmp eq i32 %r608, 10
  %m608 = load i16, ptr @sub_ugt_call_cell
  %mok608 = icmp eq i16 %m608, 33
  %ok608 = and i1 %rok608, %mok608
  call void @check(i1 %ok608, ptr @sub_ugt_call_name)
  store i16 35, ptr @sub_ugt_call_cell
  %r609 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok609 = icmp eq i32 %r609, 10
  %m609 = load i16, ptr @sub_ugt_call_cell
  %mok609 = icmp eq i16 %m609, 3
  %ok609 = and i1 %rok609, %mok609
  call void @check(i1 %ok609, ptr @sub_ugt_call_name)
  store i16 35, ptr @sub_ugt_call_cell
  %r610 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok610 = icmp eq i32 %r610, 20
  %m610 = load i16, ptr @sub_ugt_call_cell
  %mok610 = icmp eq i16 %m610, -221
  %ok610 = and i1 %rok610, %mok610
  call void @check(i1 %ok610, ptr @sub_ugt_call_name)
  store i16 35, ptr @sub_ugt_call_cell
  %r611 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok611 = icmp eq i32 %r611, 20
  %m611 = load i16, ptr @sub_ugt_call_cell
  %mok611 = icmp eq i16 %m611, -32732
  %ok611 = and i1 %rok611, %mok611
  call void @check(i1 %ok611, ptr @sub_ugt_call_name)
  store i16 35, ptr @sub_ugt_call_cell
  %r612 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok612 = icmp eq i32 %r612, 20
  %m612 = load i16, ptr @sub_ugt_call_cell
  %mok612 = icmp eq i16 %m612, -32734
  %ok612 = and i1 %rok612, %mok612
  call void @check(i1 %ok612, ptr @sub_ugt_call_name)
  store i16 256, ptr @sub_ugt_call_cell
  %r613 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok613 = icmp eq i32 %r613, 10
  %m613 = load i16, ptr @sub_ugt_call_cell
  %mok613 = icmp eq i16 %m613, 256
  %ok613 = and i1 %rok613, %mok613
  call void @check(i1 %ok613, ptr @sub_ugt_call_name)
  store i16 256, ptr @sub_ugt_call_cell
  %r614 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok614 = icmp eq i32 %r614, 10
  %m614 = load i16, ptr @sub_ugt_call_cell
  %mok614 = icmp eq i16 %m614, 254
  %ok614 = and i1 %rok614, %mok614
  call void @check(i1 %ok614, ptr @sub_ugt_call_name)
  store i16 256, ptr @sub_ugt_call_cell
  %r615 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok615 = icmp eq i32 %r615, 10
  %m615 = load i16, ptr @sub_ugt_call_cell
  %mok615 = icmp eq i16 %m615, 224
  %ok615 = and i1 %rok615, %mok615
  call void @check(i1 %ok615, ptr @sub_ugt_call_name)
  store i16 256, ptr @sub_ugt_call_cell
  %r616 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok616 = icmp eq i32 %r616, 20
  %m616 = load i16, ptr @sub_ugt_call_cell
  %mok616 = icmp eq i16 %m616, 0
  %ok616 = and i1 %rok616, %mok616
  call void @check(i1 %ok616, ptr @sub_ugt_call_name)
  store i16 256, ptr @sub_ugt_call_cell
  %r617 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok617 = icmp eq i32 %r617, 20
  %m617 = load i16, ptr @sub_ugt_call_cell
  %mok617 = icmp eq i16 %m617, -32511
  %ok617 = and i1 %rok617, %mok617
  call void @check(i1 %ok617, ptr @sub_ugt_call_name)
  store i16 256, ptr @sub_ugt_call_cell
  %r618 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok618 = icmp eq i32 %r618, 20
  %m618 = load i16, ptr @sub_ugt_call_cell
  %mok618 = icmp eq i16 %m618, -32513
  %ok618 = and i1 %rok618, %mok618
  call void @check(i1 %ok618, ptr @sub_ugt_call_name)
  store i16 512, ptr @sub_ugt_call_cell
  %r619 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok619 = icmp eq i32 %r619, 10
  %m619 = load i16, ptr @sub_ugt_call_cell
  %mok619 = icmp eq i16 %m619, 512
  %ok619 = and i1 %rok619, %mok619
  call void @check(i1 %ok619, ptr @sub_ugt_call_name)
  store i16 512, ptr @sub_ugt_call_cell
  %r620 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok620 = icmp eq i32 %r620, 10
  %m620 = load i16, ptr @sub_ugt_call_cell
  %mok620 = icmp eq i16 %m620, 510
  %ok620 = and i1 %rok620, %mok620
  call void @check(i1 %ok620, ptr @sub_ugt_call_name)
  store i16 512, ptr @sub_ugt_call_cell
  %r621 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok621 = icmp eq i32 %r621, 10
  %m621 = load i16, ptr @sub_ugt_call_cell
  %mok621 = icmp eq i16 %m621, 480
  %ok621 = and i1 %rok621, %mok621
  call void @check(i1 %ok621, ptr @sub_ugt_call_name)
  store i16 512, ptr @sub_ugt_call_cell
  %r622 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok622 = icmp eq i32 %r622, 10
  %m622 = load i16, ptr @sub_ugt_call_cell
  %mok622 = icmp eq i16 %m622, 256
  %ok622 = and i1 %rok622, %mok622
  call void @check(i1 %ok622, ptr @sub_ugt_call_name)
  store i16 512, ptr @sub_ugt_call_cell
  %r623 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok623 = icmp eq i32 %r623, 20
  %m623 = load i16, ptr @sub_ugt_call_cell
  %mok623 = icmp eq i16 %m623, -32255
  %ok623 = and i1 %rok623, %mok623
  call void @check(i1 %ok623, ptr @sub_ugt_call_name)
  store i16 512, ptr @sub_ugt_call_cell
  %r624 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok624 = icmp eq i32 %r624, 20
  %m624 = load i16, ptr @sub_ugt_call_cell
  %mok624 = icmp eq i16 %m624, -32257
  %ok624 = and i1 %rok624, %mok624
  call void @check(i1 %ok624, ptr @sub_ugt_call_name)
  store i16 32767, ptr @sub_ugt_call_cell
  %r625 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok625 = icmp eq i32 %r625, 10
  %m625 = load i16, ptr @sub_ugt_call_cell
  %mok625 = icmp eq i16 %m625, 32767
  %ok625 = and i1 %rok625, %mok625
  call void @check(i1 %ok625, ptr @sub_ugt_call_name)
  store i16 32767, ptr @sub_ugt_call_cell
  %r626 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok626 = icmp eq i32 %r626, 10
  %m626 = load i16, ptr @sub_ugt_call_cell
  %mok626 = icmp eq i16 %m626, 32765
  %ok626 = and i1 %rok626, %mok626
  call void @check(i1 %ok626, ptr @sub_ugt_call_name)
  store i16 32767, ptr @sub_ugt_call_cell
  %r627 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok627 = icmp eq i32 %r627, 10
  %m627 = load i16, ptr @sub_ugt_call_cell
  %mok627 = icmp eq i16 %m627, 32735
  %ok627 = and i1 %rok627, %mok627
  call void @check(i1 %ok627, ptr @sub_ugt_call_name)
  store i16 32767, ptr @sub_ugt_call_cell
  %r628 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok628 = icmp eq i32 %r628, 10
  %m628 = load i16, ptr @sub_ugt_call_cell
  %mok628 = icmp eq i16 %m628, 32511
  %ok628 = and i1 %rok628, %mok628
  call void @check(i1 %ok628, ptr @sub_ugt_call_name)
  store i16 32767, ptr @sub_ugt_call_cell
  %r629 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok629 = icmp eq i32 %r629, 20
  %m629 = load i16, ptr @sub_ugt_call_cell
  %mok629 = icmp eq i16 %m629, 0
  %ok629 = and i1 %rok629, %mok629
  call void @check(i1 %ok629, ptr @sub_ugt_call_name)
  store i16 32767, ptr @sub_ugt_call_cell
  %r630 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok630 = icmp eq i32 %r630, 20
  %m630 = load i16, ptr @sub_ugt_call_cell
  %mok630 = icmp eq i16 %m630, -2
  %ok630 = and i1 %rok630, %mok630
  call void @check(i1 %ok630, ptr @sub_ugt_call_name)
  store i16 -32768, ptr @sub_ugt_call_cell
  %r631 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok631 = icmp eq i32 %r631, 10
  %m631 = load i16, ptr @sub_ugt_call_cell
  %mok631 = icmp eq i16 %m631, -32768
  %ok631 = and i1 %rok631, %mok631
  call void @check(i1 %ok631, ptr @sub_ugt_call_name)
  store i16 -32768, ptr @sub_ugt_call_cell
  %r632 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok632 = icmp eq i32 %r632, 10
  %m632 = load i16, ptr @sub_ugt_call_cell
  %mok632 = icmp eq i16 %m632, 32766
  %ok632 = and i1 %rok632, %mok632
  call void @check(i1 %ok632, ptr @sub_ugt_call_name)
  store i16 -32768, ptr @sub_ugt_call_cell
  %r633 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok633 = icmp eq i32 %r633, 10
  %m633 = load i16, ptr @sub_ugt_call_cell
  %mok633 = icmp eq i16 %m633, 32736
  %ok633 = and i1 %rok633, %mok633
  call void @check(i1 %ok633, ptr @sub_ugt_call_name)
  store i16 -32768, ptr @sub_ugt_call_cell
  %r634 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok634 = icmp eq i32 %r634, 10
  %m634 = load i16, ptr @sub_ugt_call_cell
  %mok634 = icmp eq i16 %m634, 32512
  %ok634 = and i1 %rok634, %mok634
  call void @check(i1 %ok634, ptr @sub_ugt_call_name)
  store i16 -32768, ptr @sub_ugt_call_cell
  %r635 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok635 = icmp eq i32 %r635, 10
  %m635 = load i16, ptr @sub_ugt_call_cell
  %mok635 = icmp eq i16 %m635, 1
  %ok635 = and i1 %rok635, %mok635
  call void @check(i1 %ok635, ptr @sub_ugt_call_name)
  store i16 -32768, ptr @sub_ugt_call_cell
  %r636 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok636 = icmp eq i32 %r636, 20
  %m636 = load i16, ptr @sub_ugt_call_cell
  %mok636 = icmp eq i16 %m636, -1
  %ok636 = and i1 %rok636, %mok636
  call void @check(i1 %ok636, ptr @sub_ugt_call_name)
  store i16 -32767, ptr @sub_ugt_call_cell
  %r637 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok637 = icmp eq i32 %r637, 10
  %m637 = load i16, ptr @sub_ugt_call_cell
  %mok637 = icmp eq i16 %m637, -32767
  %ok637 = and i1 %rok637, %mok637
  call void @check(i1 %ok637, ptr @sub_ugt_call_name)
  store i16 -32767, ptr @sub_ugt_call_cell
  %r638 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok638 = icmp eq i32 %r638, 10
  %m638 = load i16, ptr @sub_ugt_call_cell
  %mok638 = icmp eq i16 %m638, 32767
  %ok638 = and i1 %rok638, %mok638
  call void @check(i1 %ok638, ptr @sub_ugt_call_name)
  store i16 -32767, ptr @sub_ugt_call_cell
  %r639 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok639 = icmp eq i32 %r639, 10
  %m639 = load i16, ptr @sub_ugt_call_cell
  %mok639 = icmp eq i16 %m639, 32737
  %ok639 = and i1 %rok639, %mok639
  call void @check(i1 %ok639, ptr @sub_ugt_call_name)
  store i16 -32767, ptr @sub_ugt_call_cell
  %r640 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok640 = icmp eq i32 %r640, 10
  %m640 = load i16, ptr @sub_ugt_call_cell
  %mok640 = icmp eq i16 %m640, 32513
  %ok640 = and i1 %rok640, %mok640
  call void @check(i1 %ok640, ptr @sub_ugt_call_name)
  store i16 -32767, ptr @sub_ugt_call_cell
  %r641 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok641 = icmp eq i32 %r641, 10
  %m641 = load i16, ptr @sub_ugt_call_cell
  %mok641 = icmp eq i16 %m641, 2
  %ok641 = and i1 %rok641, %mok641
  call void @check(i1 %ok641, ptr @sub_ugt_call_name)
  store i16 -32767, ptr @sub_ugt_call_cell
  %r642 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok642 = icmp eq i32 %r642, 20
  %m642 = load i16, ptr @sub_ugt_call_cell
  %mok642 = icmp eq i16 %m642, 0
  %ok642 = and i1 %rok642, %mok642
  call void @check(i1 %ok642, ptr @sub_ugt_call_name)
  store i16 -1, ptr @sub_ugt_call_cell
  %r643 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 0, i1 false)
  %rok643 = icmp eq i32 %r643, 10
  %m643 = load i16, ptr @sub_ugt_call_cell
  %mok643 = icmp eq i16 %m643, -1
  %ok643 = and i1 %rok643, %mok643
  call void @check(i1 %ok643, ptr @sub_ugt_call_name)
  store i16 -1, ptr @sub_ugt_call_cell
  %r644 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 2, i1 true)
  %rok644 = icmp eq i32 %r644, 10
  %m644 = load i16, ptr @sub_ugt_call_cell
  %mok644 = icmp eq i16 %m644, -3
  %ok644 = and i1 %rok644, %mok644
  call void @check(i1 %ok644, ptr @sub_ugt_call_name)
  store i16 -1, ptr @sub_ugt_call_cell
  %r645 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32, i1 false)
  %rok645 = icmp eq i32 %r645, 10
  %m645 = load i16, ptr @sub_ugt_call_cell
  %mok645 = icmp eq i16 %m645, -33
  %ok645 = and i1 %rok645, %mok645
  call void @check(i1 %ok645, ptr @sub_ugt_call_name)
  store i16 -1, ptr @sub_ugt_call_cell
  %r646 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 256, i1 true)
  %rok646 = icmp eq i32 %r646, 10
  %m646 = load i16, ptr @sub_ugt_call_cell
  %mok646 = icmp eq i16 %m646, -257
  %ok646 = and i1 %rok646, %mok646
  call void @check(i1 %ok646, ptr @sub_ugt_call_name)
  store i16 -1, ptr @sub_ugt_call_cell
  %r647 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 32767, i1 false)
  %rok647 = icmp eq i32 %r647, 10
  %m647 = load i16, ptr @sub_ugt_call_cell
  %mok647 = icmp eq i16 %m647, -32768
  %ok647 = and i1 %rok647, %mok647
  call void @check(i1 %ok647, ptr @sub_ugt_call_name)
  store i16 -1, ptr @sub_ugt_call_cell
  %r648 = call i32 @sub_ugt_call(ptr @sub_ugt_call_cell, i16 -32767, i1 true)
  %rok648 = icmp eq i32 %r648, 10
  %m648 = load i16, ptr @sub_ugt_call_cell
  %mok648 = icmp eq i16 %m648, 32766
  %ok648 = and i1 %rok648, %mok648
  call void @check(i1 %ok648, ptr @sub_ugt_call_name)
  store i16 0, ptr @sub_ugt_join_cell
  %r649 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok649 = icmp eq i32 %r649, 20
  %m649 = load i16, ptr @sub_ugt_join_cell
  %mok649 = icmp eq i16 %m649, 0
  %ok649 = and i1 %rok649, %mok649
  call void @check(i1 %ok649, ptr @sub_ugt_join_name)
  store i16 0, ptr @sub_ugt_join_cell
  %r650 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok650 = icmp eq i32 %r650, 20
  %m650 = load i16, ptr @sub_ugt_join_cell
  %mok650 = icmp eq i16 %m650, -2
  %ok650 = and i1 %rok650, %mok650
  call void @check(i1 %ok650, ptr @sub_ugt_join_name)
  store i16 0, ptr @sub_ugt_join_cell
  %r651 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok651 = icmp eq i32 %r651, 20
  %m651 = load i16, ptr @sub_ugt_join_cell
  %mok651 = icmp eq i16 %m651, -32
  %ok651 = and i1 %rok651, %mok651
  call void @check(i1 %ok651, ptr @sub_ugt_join_name)
  store i16 0, ptr @sub_ugt_join_cell
  %r652 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok652 = icmp eq i32 %r652, 20
  %m652 = load i16, ptr @sub_ugt_join_cell
  %mok652 = icmp eq i16 %m652, -256
  %ok652 = and i1 %rok652, %mok652
  call void @check(i1 %ok652, ptr @sub_ugt_join_name)
  store i16 0, ptr @sub_ugt_join_cell
  %r653 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok653 = icmp eq i32 %r653, 20
  %m653 = load i16, ptr @sub_ugt_join_cell
  %mok653 = icmp eq i16 %m653, -32767
  %ok653 = and i1 %rok653, %mok653
  call void @check(i1 %ok653, ptr @sub_ugt_join_name)
  store i16 0, ptr @sub_ugt_join_cell
  %r654 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok654 = icmp eq i32 %r654, 20
  %m654 = load i16, ptr @sub_ugt_join_cell
  %mok654 = icmp eq i16 %m654, 32767
  %ok654 = and i1 %rok654, %mok654
  call void @check(i1 %ok654, ptr @sub_ugt_join_name)
  store i16 1, ptr @sub_ugt_join_cell
  %r655 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok655 = icmp eq i32 %r655, 10
  %m655 = load i16, ptr @sub_ugt_join_cell
  %mok655 = icmp eq i16 %m655, 1
  %ok655 = and i1 %rok655, %mok655
  call void @check(i1 %ok655, ptr @sub_ugt_join_name)
  store i16 1, ptr @sub_ugt_join_cell
  %r656 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok656 = icmp eq i32 %r656, 20
  %m656 = load i16, ptr @sub_ugt_join_cell
  %mok656 = icmp eq i16 %m656, -1
  %ok656 = and i1 %rok656, %mok656
  call void @check(i1 %ok656, ptr @sub_ugt_join_name)
  store i16 1, ptr @sub_ugt_join_cell
  %r657 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok657 = icmp eq i32 %r657, 20
  %m657 = load i16, ptr @sub_ugt_join_cell
  %mok657 = icmp eq i16 %m657, -31
  %ok657 = and i1 %rok657, %mok657
  call void @check(i1 %ok657, ptr @sub_ugt_join_name)
  store i16 1, ptr @sub_ugt_join_cell
  %r658 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok658 = icmp eq i32 %r658, 20
  %m658 = load i16, ptr @sub_ugt_join_cell
  %mok658 = icmp eq i16 %m658, -255
  %ok658 = and i1 %rok658, %mok658
  call void @check(i1 %ok658, ptr @sub_ugt_join_name)
  store i16 1, ptr @sub_ugt_join_cell
  %r659 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok659 = icmp eq i32 %r659, 20
  %m659 = load i16, ptr @sub_ugt_join_cell
  %mok659 = icmp eq i16 %m659, -32766
  %ok659 = and i1 %rok659, %mok659
  call void @check(i1 %ok659, ptr @sub_ugt_join_name)
  store i16 1, ptr @sub_ugt_join_cell
  %r660 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok660 = icmp eq i32 %r660, 20
  %m660 = load i16, ptr @sub_ugt_join_cell
  %mok660 = icmp eq i16 %m660, -32768
  %ok660 = and i1 %rok660, %mok660
  call void @check(i1 %ok660, ptr @sub_ugt_join_name)
  store i16 2, ptr @sub_ugt_join_cell
  %r661 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok661 = icmp eq i32 %r661, 10
  %m661 = load i16, ptr @sub_ugt_join_cell
  %mok661 = icmp eq i16 %m661, 2
  %ok661 = and i1 %rok661, %mok661
  call void @check(i1 %ok661, ptr @sub_ugt_join_name)
  store i16 2, ptr @sub_ugt_join_cell
  %r662 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok662 = icmp eq i32 %r662, 20
  %m662 = load i16, ptr @sub_ugt_join_cell
  %mok662 = icmp eq i16 %m662, 0
  %ok662 = and i1 %rok662, %mok662
  call void @check(i1 %ok662, ptr @sub_ugt_join_name)
  store i16 2, ptr @sub_ugt_join_cell
  %r663 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok663 = icmp eq i32 %r663, 20
  %m663 = load i16, ptr @sub_ugt_join_cell
  %mok663 = icmp eq i16 %m663, -30
  %ok663 = and i1 %rok663, %mok663
  call void @check(i1 %ok663, ptr @sub_ugt_join_name)
  store i16 2, ptr @sub_ugt_join_cell
  %r664 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok664 = icmp eq i32 %r664, 20
  %m664 = load i16, ptr @sub_ugt_join_cell
  %mok664 = icmp eq i16 %m664, -254
  %ok664 = and i1 %rok664, %mok664
  call void @check(i1 %ok664, ptr @sub_ugt_join_name)
  store i16 2, ptr @sub_ugt_join_cell
  %r665 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok665 = icmp eq i32 %r665, 20
  %m665 = load i16, ptr @sub_ugt_join_cell
  %mok665 = icmp eq i16 %m665, -32765
  %ok665 = and i1 %rok665, %mok665
  call void @check(i1 %ok665, ptr @sub_ugt_join_name)
  store i16 2, ptr @sub_ugt_join_cell
  %r666 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok666 = icmp eq i32 %r666, 20
  %m666 = load i16, ptr @sub_ugt_join_cell
  %mok666 = icmp eq i16 %m666, -32767
  %ok666 = and i1 %rok666, %mok666
  call void @check(i1 %ok666, ptr @sub_ugt_join_name)
  store i16 5, ptr @sub_ugt_join_cell
  %r667 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok667 = icmp eq i32 %r667, 10
  %m667 = load i16, ptr @sub_ugt_join_cell
  %mok667 = icmp eq i16 %m667, 5
  %ok667 = and i1 %rok667, %mok667
  call void @check(i1 %ok667, ptr @sub_ugt_join_name)
  store i16 5, ptr @sub_ugt_join_cell
  %r668 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok668 = icmp eq i32 %r668, 10
  %m668 = load i16, ptr @sub_ugt_join_cell
  %mok668 = icmp eq i16 %m668, 3
  %ok668 = and i1 %rok668, %mok668
  call void @check(i1 %ok668, ptr @sub_ugt_join_name)
  store i16 5, ptr @sub_ugt_join_cell
  %r669 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok669 = icmp eq i32 %r669, 20
  %m669 = load i16, ptr @sub_ugt_join_cell
  %mok669 = icmp eq i16 %m669, -27
  %ok669 = and i1 %rok669, %mok669
  call void @check(i1 %ok669, ptr @sub_ugt_join_name)
  store i16 5, ptr @sub_ugt_join_cell
  %r670 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok670 = icmp eq i32 %r670, 20
  %m670 = load i16, ptr @sub_ugt_join_cell
  %mok670 = icmp eq i16 %m670, -251
  %ok670 = and i1 %rok670, %mok670
  call void @check(i1 %ok670, ptr @sub_ugt_join_name)
  store i16 5, ptr @sub_ugt_join_cell
  %r671 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok671 = icmp eq i32 %r671, 20
  %m671 = load i16, ptr @sub_ugt_join_cell
  %mok671 = icmp eq i16 %m671, -32762
  %ok671 = and i1 %rok671, %mok671
  call void @check(i1 %ok671, ptr @sub_ugt_join_name)
  store i16 5, ptr @sub_ugt_join_cell
  %r672 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok672 = icmp eq i32 %r672, 20
  %m672 = load i16, ptr @sub_ugt_join_cell
  %mok672 = icmp eq i16 %m672, -32764
  %ok672 = and i1 %rok672, %mok672
  call void @check(i1 %ok672, ptr @sub_ugt_join_name)
  store i16 32, ptr @sub_ugt_join_cell
  %r673 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok673 = icmp eq i32 %r673, 10
  %m673 = load i16, ptr @sub_ugt_join_cell
  %mok673 = icmp eq i16 %m673, 32
  %ok673 = and i1 %rok673, %mok673
  call void @check(i1 %ok673, ptr @sub_ugt_join_name)
  store i16 32, ptr @sub_ugt_join_cell
  %r674 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok674 = icmp eq i32 %r674, 10
  %m674 = load i16, ptr @sub_ugt_join_cell
  %mok674 = icmp eq i16 %m674, 30
  %ok674 = and i1 %rok674, %mok674
  call void @check(i1 %ok674, ptr @sub_ugt_join_name)
  store i16 32, ptr @sub_ugt_join_cell
  %r675 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok675 = icmp eq i32 %r675, 20
  %m675 = load i16, ptr @sub_ugt_join_cell
  %mok675 = icmp eq i16 %m675, 0
  %ok675 = and i1 %rok675, %mok675
  call void @check(i1 %ok675, ptr @sub_ugt_join_name)
  store i16 32, ptr @sub_ugt_join_cell
  %r676 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok676 = icmp eq i32 %r676, 20
  %m676 = load i16, ptr @sub_ugt_join_cell
  %mok676 = icmp eq i16 %m676, -224
  %ok676 = and i1 %rok676, %mok676
  call void @check(i1 %ok676, ptr @sub_ugt_join_name)
  store i16 32, ptr @sub_ugt_join_cell
  %r677 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok677 = icmp eq i32 %r677, 20
  %m677 = load i16, ptr @sub_ugt_join_cell
  %mok677 = icmp eq i16 %m677, -32735
  %ok677 = and i1 %rok677, %mok677
  call void @check(i1 %ok677, ptr @sub_ugt_join_name)
  store i16 32, ptr @sub_ugt_join_cell
  %r678 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok678 = icmp eq i32 %r678, 20
  %m678 = load i16, ptr @sub_ugt_join_cell
  %mok678 = icmp eq i16 %m678, -32737
  %ok678 = and i1 %rok678, %mok678
  call void @check(i1 %ok678, ptr @sub_ugt_join_name)
  store i16 35, ptr @sub_ugt_join_cell
  %r679 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok679 = icmp eq i32 %r679, 10
  %m679 = load i16, ptr @sub_ugt_join_cell
  %mok679 = icmp eq i16 %m679, 35
  %ok679 = and i1 %rok679, %mok679
  call void @check(i1 %ok679, ptr @sub_ugt_join_name)
  store i16 35, ptr @sub_ugt_join_cell
  %r680 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok680 = icmp eq i32 %r680, 10
  %m680 = load i16, ptr @sub_ugt_join_cell
  %mok680 = icmp eq i16 %m680, 33
  %ok680 = and i1 %rok680, %mok680
  call void @check(i1 %ok680, ptr @sub_ugt_join_name)
  store i16 35, ptr @sub_ugt_join_cell
  %r681 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok681 = icmp eq i32 %r681, 10
  %m681 = load i16, ptr @sub_ugt_join_cell
  %mok681 = icmp eq i16 %m681, 3
  %ok681 = and i1 %rok681, %mok681
  call void @check(i1 %ok681, ptr @sub_ugt_join_name)
  store i16 35, ptr @sub_ugt_join_cell
  %r682 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok682 = icmp eq i32 %r682, 20
  %m682 = load i16, ptr @sub_ugt_join_cell
  %mok682 = icmp eq i16 %m682, -221
  %ok682 = and i1 %rok682, %mok682
  call void @check(i1 %ok682, ptr @sub_ugt_join_name)
  store i16 35, ptr @sub_ugt_join_cell
  %r683 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok683 = icmp eq i32 %r683, 20
  %m683 = load i16, ptr @sub_ugt_join_cell
  %mok683 = icmp eq i16 %m683, -32732
  %ok683 = and i1 %rok683, %mok683
  call void @check(i1 %ok683, ptr @sub_ugt_join_name)
  store i16 35, ptr @sub_ugt_join_cell
  %r684 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok684 = icmp eq i32 %r684, 20
  %m684 = load i16, ptr @sub_ugt_join_cell
  %mok684 = icmp eq i16 %m684, -32734
  %ok684 = and i1 %rok684, %mok684
  call void @check(i1 %ok684, ptr @sub_ugt_join_name)
  store i16 256, ptr @sub_ugt_join_cell
  %r685 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok685 = icmp eq i32 %r685, 10
  %m685 = load i16, ptr @sub_ugt_join_cell
  %mok685 = icmp eq i16 %m685, 256
  %ok685 = and i1 %rok685, %mok685
  call void @check(i1 %ok685, ptr @sub_ugt_join_name)
  store i16 256, ptr @sub_ugt_join_cell
  %r686 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok686 = icmp eq i32 %r686, 10
  %m686 = load i16, ptr @sub_ugt_join_cell
  %mok686 = icmp eq i16 %m686, 254
  %ok686 = and i1 %rok686, %mok686
  call void @check(i1 %ok686, ptr @sub_ugt_join_name)
  store i16 256, ptr @sub_ugt_join_cell
  %r687 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok687 = icmp eq i32 %r687, 10
  %m687 = load i16, ptr @sub_ugt_join_cell
  %mok687 = icmp eq i16 %m687, 224
  %ok687 = and i1 %rok687, %mok687
  call void @check(i1 %ok687, ptr @sub_ugt_join_name)
  store i16 256, ptr @sub_ugt_join_cell
  %r688 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok688 = icmp eq i32 %r688, 20
  %m688 = load i16, ptr @sub_ugt_join_cell
  %mok688 = icmp eq i16 %m688, 0
  %ok688 = and i1 %rok688, %mok688
  call void @check(i1 %ok688, ptr @sub_ugt_join_name)
  store i16 256, ptr @sub_ugt_join_cell
  %r689 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok689 = icmp eq i32 %r689, 20
  %m689 = load i16, ptr @sub_ugt_join_cell
  %mok689 = icmp eq i16 %m689, -32511
  %ok689 = and i1 %rok689, %mok689
  call void @check(i1 %ok689, ptr @sub_ugt_join_name)
  store i16 256, ptr @sub_ugt_join_cell
  %r690 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok690 = icmp eq i32 %r690, 20
  %m690 = load i16, ptr @sub_ugt_join_cell
  %mok690 = icmp eq i16 %m690, -32513
  %ok690 = and i1 %rok690, %mok690
  call void @check(i1 %ok690, ptr @sub_ugt_join_name)
  store i16 512, ptr @sub_ugt_join_cell
  %r691 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok691 = icmp eq i32 %r691, 10
  %m691 = load i16, ptr @sub_ugt_join_cell
  %mok691 = icmp eq i16 %m691, 512
  %ok691 = and i1 %rok691, %mok691
  call void @check(i1 %ok691, ptr @sub_ugt_join_name)
  store i16 512, ptr @sub_ugt_join_cell
  %r692 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok692 = icmp eq i32 %r692, 10
  %m692 = load i16, ptr @sub_ugt_join_cell
  %mok692 = icmp eq i16 %m692, 510
  %ok692 = and i1 %rok692, %mok692
  call void @check(i1 %ok692, ptr @sub_ugt_join_name)
  store i16 512, ptr @sub_ugt_join_cell
  %r693 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok693 = icmp eq i32 %r693, 10
  %m693 = load i16, ptr @sub_ugt_join_cell
  %mok693 = icmp eq i16 %m693, 480
  %ok693 = and i1 %rok693, %mok693
  call void @check(i1 %ok693, ptr @sub_ugt_join_name)
  store i16 512, ptr @sub_ugt_join_cell
  %r694 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok694 = icmp eq i32 %r694, 10
  %m694 = load i16, ptr @sub_ugt_join_cell
  %mok694 = icmp eq i16 %m694, 256
  %ok694 = and i1 %rok694, %mok694
  call void @check(i1 %ok694, ptr @sub_ugt_join_name)
  store i16 512, ptr @sub_ugt_join_cell
  %r695 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok695 = icmp eq i32 %r695, 20
  %m695 = load i16, ptr @sub_ugt_join_cell
  %mok695 = icmp eq i16 %m695, -32255
  %ok695 = and i1 %rok695, %mok695
  call void @check(i1 %ok695, ptr @sub_ugt_join_name)
  store i16 512, ptr @sub_ugt_join_cell
  %r696 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok696 = icmp eq i32 %r696, 20
  %m696 = load i16, ptr @sub_ugt_join_cell
  %mok696 = icmp eq i16 %m696, -32257
  %ok696 = and i1 %rok696, %mok696
  call void @check(i1 %ok696, ptr @sub_ugt_join_name)
  store i16 32767, ptr @sub_ugt_join_cell
  %r697 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok697 = icmp eq i32 %r697, 10
  %m697 = load i16, ptr @sub_ugt_join_cell
  %mok697 = icmp eq i16 %m697, 32767
  %ok697 = and i1 %rok697, %mok697
  call void @check(i1 %ok697, ptr @sub_ugt_join_name)
  store i16 32767, ptr @sub_ugt_join_cell
  %r698 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok698 = icmp eq i32 %r698, 10
  %m698 = load i16, ptr @sub_ugt_join_cell
  %mok698 = icmp eq i16 %m698, 32765
  %ok698 = and i1 %rok698, %mok698
  call void @check(i1 %ok698, ptr @sub_ugt_join_name)
  store i16 32767, ptr @sub_ugt_join_cell
  %r699 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok699 = icmp eq i32 %r699, 10
  %m699 = load i16, ptr @sub_ugt_join_cell
  %mok699 = icmp eq i16 %m699, 32735
  %ok699 = and i1 %rok699, %mok699
  call void @check(i1 %ok699, ptr @sub_ugt_join_name)
  store i16 32767, ptr @sub_ugt_join_cell
  %r700 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok700 = icmp eq i32 %r700, 10
  %m700 = load i16, ptr @sub_ugt_join_cell
  %mok700 = icmp eq i16 %m700, 32511
  %ok700 = and i1 %rok700, %mok700
  call void @check(i1 %ok700, ptr @sub_ugt_join_name)
  store i16 32767, ptr @sub_ugt_join_cell
  %r701 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok701 = icmp eq i32 %r701, 20
  %m701 = load i16, ptr @sub_ugt_join_cell
  %mok701 = icmp eq i16 %m701, 0
  %ok701 = and i1 %rok701, %mok701
  call void @check(i1 %ok701, ptr @sub_ugt_join_name)
  store i16 32767, ptr @sub_ugt_join_cell
  %r702 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok702 = icmp eq i32 %r702, 20
  %m702 = load i16, ptr @sub_ugt_join_cell
  %mok702 = icmp eq i16 %m702, -2
  %ok702 = and i1 %rok702, %mok702
  call void @check(i1 %ok702, ptr @sub_ugt_join_name)
  store i16 -32768, ptr @sub_ugt_join_cell
  %r703 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok703 = icmp eq i32 %r703, 10
  %m703 = load i16, ptr @sub_ugt_join_cell
  %mok703 = icmp eq i16 %m703, -32768
  %ok703 = and i1 %rok703, %mok703
  call void @check(i1 %ok703, ptr @sub_ugt_join_name)
  store i16 -32768, ptr @sub_ugt_join_cell
  %r704 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok704 = icmp eq i32 %r704, 10
  %m704 = load i16, ptr @sub_ugt_join_cell
  %mok704 = icmp eq i16 %m704, 32766
  %ok704 = and i1 %rok704, %mok704
  call void @check(i1 %ok704, ptr @sub_ugt_join_name)
  store i16 -32768, ptr @sub_ugt_join_cell
  %r705 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok705 = icmp eq i32 %r705, 10
  %m705 = load i16, ptr @sub_ugt_join_cell
  %mok705 = icmp eq i16 %m705, 32736
  %ok705 = and i1 %rok705, %mok705
  call void @check(i1 %ok705, ptr @sub_ugt_join_name)
  store i16 -32768, ptr @sub_ugt_join_cell
  %r706 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok706 = icmp eq i32 %r706, 10
  %m706 = load i16, ptr @sub_ugt_join_cell
  %mok706 = icmp eq i16 %m706, 32512
  %ok706 = and i1 %rok706, %mok706
  call void @check(i1 %ok706, ptr @sub_ugt_join_name)
  store i16 -32768, ptr @sub_ugt_join_cell
  %r707 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok707 = icmp eq i32 %r707, 10
  %m707 = load i16, ptr @sub_ugt_join_cell
  %mok707 = icmp eq i16 %m707, 1
  %ok707 = and i1 %rok707, %mok707
  call void @check(i1 %ok707, ptr @sub_ugt_join_name)
  store i16 -32768, ptr @sub_ugt_join_cell
  %r708 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok708 = icmp eq i32 %r708, 20
  %m708 = load i16, ptr @sub_ugt_join_cell
  %mok708 = icmp eq i16 %m708, -1
  %ok708 = and i1 %rok708, %mok708
  call void @check(i1 %ok708, ptr @sub_ugt_join_name)
  store i16 -32767, ptr @sub_ugt_join_cell
  %r709 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok709 = icmp eq i32 %r709, 10
  %m709 = load i16, ptr @sub_ugt_join_cell
  %mok709 = icmp eq i16 %m709, -32767
  %ok709 = and i1 %rok709, %mok709
  call void @check(i1 %ok709, ptr @sub_ugt_join_name)
  store i16 -32767, ptr @sub_ugt_join_cell
  %r710 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok710 = icmp eq i32 %r710, 10
  %m710 = load i16, ptr @sub_ugt_join_cell
  %mok710 = icmp eq i16 %m710, 32767
  %ok710 = and i1 %rok710, %mok710
  call void @check(i1 %ok710, ptr @sub_ugt_join_name)
  store i16 -32767, ptr @sub_ugt_join_cell
  %r711 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok711 = icmp eq i32 %r711, 10
  %m711 = load i16, ptr @sub_ugt_join_cell
  %mok711 = icmp eq i16 %m711, 32737
  %ok711 = and i1 %rok711, %mok711
  call void @check(i1 %ok711, ptr @sub_ugt_join_name)
  store i16 -32767, ptr @sub_ugt_join_cell
  %r712 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok712 = icmp eq i32 %r712, 10
  %m712 = load i16, ptr @sub_ugt_join_cell
  %mok712 = icmp eq i16 %m712, 32513
  %ok712 = and i1 %rok712, %mok712
  call void @check(i1 %ok712, ptr @sub_ugt_join_name)
  store i16 -32767, ptr @sub_ugt_join_cell
  %r713 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok713 = icmp eq i32 %r713, 10
  %m713 = load i16, ptr @sub_ugt_join_cell
  %mok713 = icmp eq i16 %m713, 2
  %ok713 = and i1 %rok713, %mok713
  call void @check(i1 %ok713, ptr @sub_ugt_join_name)
  store i16 -32767, ptr @sub_ugt_join_cell
  %r714 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok714 = icmp eq i32 %r714, 20
  %m714 = load i16, ptr @sub_ugt_join_cell
  %mok714 = icmp eq i16 %m714, 0
  %ok714 = and i1 %rok714, %mok714
  call void @check(i1 %ok714, ptr @sub_ugt_join_name)
  store i16 -1, ptr @sub_ugt_join_cell
  %r715 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 0, i1 false)
  %rok715 = icmp eq i32 %r715, 10
  %m715 = load i16, ptr @sub_ugt_join_cell
  %mok715 = icmp eq i16 %m715, -1
  %ok715 = and i1 %rok715, %mok715
  call void @check(i1 %ok715, ptr @sub_ugt_join_name)
  store i16 -1, ptr @sub_ugt_join_cell
  %r716 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 2, i1 true)
  %rok716 = icmp eq i32 %r716, 10
  %m716 = load i16, ptr @sub_ugt_join_cell
  %mok716 = icmp eq i16 %m716, -3
  %ok716 = and i1 %rok716, %mok716
  call void @check(i1 %ok716, ptr @sub_ugt_join_name)
  store i16 -1, ptr @sub_ugt_join_cell
  %r717 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32, i1 false)
  %rok717 = icmp eq i32 %r717, 10
  %m717 = load i16, ptr @sub_ugt_join_cell
  %mok717 = icmp eq i16 %m717, -33
  %ok717 = and i1 %rok717, %mok717
  call void @check(i1 %ok717, ptr @sub_ugt_join_name)
  store i16 -1, ptr @sub_ugt_join_cell
  %r718 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 256, i1 true)
  %rok718 = icmp eq i32 %r718, 10
  %m718 = load i16, ptr @sub_ugt_join_cell
  %mok718 = icmp eq i16 %m718, -257
  %ok718 = and i1 %rok718, %mok718
  call void @check(i1 %ok718, ptr @sub_ugt_join_name)
  store i16 -1, ptr @sub_ugt_join_cell
  %r719 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 32767, i1 false)
  %rok719 = icmp eq i32 %r719, 10
  %m719 = load i16, ptr @sub_ugt_join_cell
  %mok719 = icmp eq i16 %m719, -32768
  %ok719 = and i1 %rok719, %mok719
  call void @check(i1 %ok719, ptr @sub_ugt_join_name)
  store i16 -1, ptr @sub_ugt_join_cell
  %r720 = call i32 @sub_ugt_join(ptr @sub_ugt_join_cell, i16 -32767, i1 true)
  %rok720 = icmp eq i32 %r720, 10
  %m720 = load i16, ptr @sub_ugt_join_cell
  %mok720 = icmp eq i16 %m720, 32766
  %ok720 = and i1 %rok720, %mok720
  call void @check(i1 %ok720, ptr @sub_ugt_join_name)
  store i16 0, ptr @sub_ugt_twice_cell
  %r721 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok721 = icmp eq i32 %r721, 20
  %m721 = load i16, ptr @sub_ugt_twice_cell
  %mok721 = icmp eq i16 %m721, 0
  %ok721 = and i1 %rok721, %mok721
  call void @check(i1 %ok721, ptr @sub_ugt_twice_name)
  store i16 0, ptr @sub_ugt_twice_cell
  %r722 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok722 = icmp eq i32 %r722, 20
  %m722 = load i16, ptr @sub_ugt_twice_cell
  %mok722 = icmp eq i16 %m722, -2
  %ok722 = and i1 %rok722, %mok722
  call void @check(i1 %ok722, ptr @sub_ugt_twice_name)
  store i16 0, ptr @sub_ugt_twice_cell
  %r723 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok723 = icmp eq i32 %r723, 20
  %m723 = load i16, ptr @sub_ugt_twice_cell
  %mok723 = icmp eq i16 %m723, -32
  %ok723 = and i1 %rok723, %mok723
  call void @check(i1 %ok723, ptr @sub_ugt_twice_name)
  store i16 0, ptr @sub_ugt_twice_cell
  %r724 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok724 = icmp eq i32 %r724, 20
  %m724 = load i16, ptr @sub_ugt_twice_cell
  %mok724 = icmp eq i16 %m724, -256
  %ok724 = and i1 %rok724, %mok724
  call void @check(i1 %ok724, ptr @sub_ugt_twice_name)
  store i16 0, ptr @sub_ugt_twice_cell
  %r725 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok725 = icmp eq i32 %r725, 20
  %m725 = load i16, ptr @sub_ugt_twice_cell
  %mok725 = icmp eq i16 %m725, -32767
  %ok725 = and i1 %rok725, %mok725
  call void @check(i1 %ok725, ptr @sub_ugt_twice_name)
  store i16 0, ptr @sub_ugt_twice_cell
  %r726 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok726 = icmp eq i32 %r726, 20
  %m726 = load i16, ptr @sub_ugt_twice_cell
  %mok726 = icmp eq i16 %m726, 32767
  %ok726 = and i1 %rok726, %mok726
  call void @check(i1 %ok726, ptr @sub_ugt_twice_name)
  store i16 1, ptr @sub_ugt_twice_cell
  %r727 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok727 = icmp eq i32 %r727, 10
  %m727 = load i16, ptr @sub_ugt_twice_cell
  %mok727 = icmp eq i16 %m727, 1
  %ok727 = and i1 %rok727, %mok727
  call void @check(i1 %ok727, ptr @sub_ugt_twice_name)
  store i16 1, ptr @sub_ugt_twice_cell
  %r728 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok728 = icmp eq i32 %r728, 20
  %m728 = load i16, ptr @sub_ugt_twice_cell
  %mok728 = icmp eq i16 %m728, -1
  %ok728 = and i1 %rok728, %mok728
  call void @check(i1 %ok728, ptr @sub_ugt_twice_name)
  store i16 1, ptr @sub_ugt_twice_cell
  %r729 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok729 = icmp eq i32 %r729, 20
  %m729 = load i16, ptr @sub_ugt_twice_cell
  %mok729 = icmp eq i16 %m729, -31
  %ok729 = and i1 %rok729, %mok729
  call void @check(i1 %ok729, ptr @sub_ugt_twice_name)
  store i16 1, ptr @sub_ugt_twice_cell
  %r730 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok730 = icmp eq i32 %r730, 20
  %m730 = load i16, ptr @sub_ugt_twice_cell
  %mok730 = icmp eq i16 %m730, -255
  %ok730 = and i1 %rok730, %mok730
  call void @check(i1 %ok730, ptr @sub_ugt_twice_name)
  store i16 1, ptr @sub_ugt_twice_cell
  %r731 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok731 = icmp eq i32 %r731, 20
  %m731 = load i16, ptr @sub_ugt_twice_cell
  %mok731 = icmp eq i16 %m731, -32766
  %ok731 = and i1 %rok731, %mok731
  call void @check(i1 %ok731, ptr @sub_ugt_twice_name)
  store i16 1, ptr @sub_ugt_twice_cell
  %r732 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok732 = icmp eq i32 %r732, 20
  %m732 = load i16, ptr @sub_ugt_twice_cell
  %mok732 = icmp eq i16 %m732, -32768
  %ok732 = and i1 %rok732, %mok732
  call void @check(i1 %ok732, ptr @sub_ugt_twice_name)
  store i16 2, ptr @sub_ugt_twice_cell
  %r733 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok733 = icmp eq i32 %r733, 10
  %m733 = load i16, ptr @sub_ugt_twice_cell
  %mok733 = icmp eq i16 %m733, 2
  %ok733 = and i1 %rok733, %mok733
  call void @check(i1 %ok733, ptr @sub_ugt_twice_name)
  store i16 2, ptr @sub_ugt_twice_cell
  %r734 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok734 = icmp eq i32 %r734, 20
  %m734 = load i16, ptr @sub_ugt_twice_cell
  %mok734 = icmp eq i16 %m734, 0
  %ok734 = and i1 %rok734, %mok734
  call void @check(i1 %ok734, ptr @sub_ugt_twice_name)
  store i16 2, ptr @sub_ugt_twice_cell
  %r735 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok735 = icmp eq i32 %r735, 20
  %m735 = load i16, ptr @sub_ugt_twice_cell
  %mok735 = icmp eq i16 %m735, -30
  %ok735 = and i1 %rok735, %mok735
  call void @check(i1 %ok735, ptr @sub_ugt_twice_name)
  store i16 2, ptr @sub_ugt_twice_cell
  %r736 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok736 = icmp eq i32 %r736, 20
  %m736 = load i16, ptr @sub_ugt_twice_cell
  %mok736 = icmp eq i16 %m736, -254
  %ok736 = and i1 %rok736, %mok736
  call void @check(i1 %ok736, ptr @sub_ugt_twice_name)
  store i16 2, ptr @sub_ugt_twice_cell
  %r737 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok737 = icmp eq i32 %r737, 20
  %m737 = load i16, ptr @sub_ugt_twice_cell
  %mok737 = icmp eq i16 %m737, -32765
  %ok737 = and i1 %rok737, %mok737
  call void @check(i1 %ok737, ptr @sub_ugt_twice_name)
  store i16 2, ptr @sub_ugt_twice_cell
  %r738 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok738 = icmp eq i32 %r738, 20
  %m738 = load i16, ptr @sub_ugt_twice_cell
  %mok738 = icmp eq i16 %m738, -32767
  %ok738 = and i1 %rok738, %mok738
  call void @check(i1 %ok738, ptr @sub_ugt_twice_name)
  store i16 5, ptr @sub_ugt_twice_cell
  %r739 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok739 = icmp eq i32 %r739, 10
  %m739 = load i16, ptr @sub_ugt_twice_cell
  %mok739 = icmp eq i16 %m739, 5
  %ok739 = and i1 %rok739, %mok739
  call void @check(i1 %ok739, ptr @sub_ugt_twice_name)
  store i16 5, ptr @sub_ugt_twice_cell
  %r740 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok740 = icmp eq i32 %r740, 10
  %m740 = load i16, ptr @sub_ugt_twice_cell
  %mok740 = icmp eq i16 %m740, 3
  %ok740 = and i1 %rok740, %mok740
  call void @check(i1 %ok740, ptr @sub_ugt_twice_name)
  store i16 5, ptr @sub_ugt_twice_cell
  %r741 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok741 = icmp eq i32 %r741, 20
  %m741 = load i16, ptr @sub_ugt_twice_cell
  %mok741 = icmp eq i16 %m741, -27
  %ok741 = and i1 %rok741, %mok741
  call void @check(i1 %ok741, ptr @sub_ugt_twice_name)
  store i16 5, ptr @sub_ugt_twice_cell
  %r742 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok742 = icmp eq i32 %r742, 20
  %m742 = load i16, ptr @sub_ugt_twice_cell
  %mok742 = icmp eq i16 %m742, -251
  %ok742 = and i1 %rok742, %mok742
  call void @check(i1 %ok742, ptr @sub_ugt_twice_name)
  store i16 5, ptr @sub_ugt_twice_cell
  %r743 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok743 = icmp eq i32 %r743, 20
  %m743 = load i16, ptr @sub_ugt_twice_cell
  %mok743 = icmp eq i16 %m743, -32762
  %ok743 = and i1 %rok743, %mok743
  call void @check(i1 %ok743, ptr @sub_ugt_twice_name)
  store i16 5, ptr @sub_ugt_twice_cell
  %r744 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok744 = icmp eq i32 %r744, 20
  %m744 = load i16, ptr @sub_ugt_twice_cell
  %mok744 = icmp eq i16 %m744, -32764
  %ok744 = and i1 %rok744, %mok744
  call void @check(i1 %ok744, ptr @sub_ugt_twice_name)
  store i16 32, ptr @sub_ugt_twice_cell
  %r745 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok745 = icmp eq i32 %r745, 10
  %m745 = load i16, ptr @sub_ugt_twice_cell
  %mok745 = icmp eq i16 %m745, 32
  %ok745 = and i1 %rok745, %mok745
  call void @check(i1 %ok745, ptr @sub_ugt_twice_name)
  store i16 32, ptr @sub_ugt_twice_cell
  %r746 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok746 = icmp eq i32 %r746, 10
  %m746 = load i16, ptr @sub_ugt_twice_cell
  %mok746 = icmp eq i16 %m746, 30
  %ok746 = and i1 %rok746, %mok746
  call void @check(i1 %ok746, ptr @sub_ugt_twice_name)
  store i16 32, ptr @sub_ugt_twice_cell
  %r747 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok747 = icmp eq i32 %r747, 20
  %m747 = load i16, ptr @sub_ugt_twice_cell
  %mok747 = icmp eq i16 %m747, 0
  %ok747 = and i1 %rok747, %mok747
  call void @check(i1 %ok747, ptr @sub_ugt_twice_name)
  store i16 32, ptr @sub_ugt_twice_cell
  %r748 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok748 = icmp eq i32 %r748, 20
  %m748 = load i16, ptr @sub_ugt_twice_cell
  %mok748 = icmp eq i16 %m748, -224
  %ok748 = and i1 %rok748, %mok748
  call void @check(i1 %ok748, ptr @sub_ugt_twice_name)
  store i16 32, ptr @sub_ugt_twice_cell
  %r749 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok749 = icmp eq i32 %r749, 20
  %m749 = load i16, ptr @sub_ugt_twice_cell
  %mok749 = icmp eq i16 %m749, -32735
  %ok749 = and i1 %rok749, %mok749
  call void @check(i1 %ok749, ptr @sub_ugt_twice_name)
  store i16 32, ptr @sub_ugt_twice_cell
  %r750 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok750 = icmp eq i32 %r750, 20
  %m750 = load i16, ptr @sub_ugt_twice_cell
  %mok750 = icmp eq i16 %m750, -32737
  %ok750 = and i1 %rok750, %mok750
  call void @check(i1 %ok750, ptr @sub_ugt_twice_name)
  store i16 35, ptr @sub_ugt_twice_cell
  %r751 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok751 = icmp eq i32 %r751, 10
  %m751 = load i16, ptr @sub_ugt_twice_cell
  %mok751 = icmp eq i16 %m751, 35
  %ok751 = and i1 %rok751, %mok751
  call void @check(i1 %ok751, ptr @sub_ugt_twice_name)
  store i16 35, ptr @sub_ugt_twice_cell
  %r752 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok752 = icmp eq i32 %r752, 10
  %m752 = load i16, ptr @sub_ugt_twice_cell
  %mok752 = icmp eq i16 %m752, 33
  %ok752 = and i1 %rok752, %mok752
  call void @check(i1 %ok752, ptr @sub_ugt_twice_name)
  store i16 35, ptr @sub_ugt_twice_cell
  %r753 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok753 = icmp eq i32 %r753, 10
  %m753 = load i16, ptr @sub_ugt_twice_cell
  %mok753 = icmp eq i16 %m753, 3
  %ok753 = and i1 %rok753, %mok753
  call void @check(i1 %ok753, ptr @sub_ugt_twice_name)
  store i16 35, ptr @sub_ugt_twice_cell
  %r754 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok754 = icmp eq i32 %r754, 20
  %m754 = load i16, ptr @sub_ugt_twice_cell
  %mok754 = icmp eq i16 %m754, -221
  %ok754 = and i1 %rok754, %mok754
  call void @check(i1 %ok754, ptr @sub_ugt_twice_name)
  store i16 35, ptr @sub_ugt_twice_cell
  %r755 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok755 = icmp eq i32 %r755, 20
  %m755 = load i16, ptr @sub_ugt_twice_cell
  %mok755 = icmp eq i16 %m755, -32732
  %ok755 = and i1 %rok755, %mok755
  call void @check(i1 %ok755, ptr @sub_ugt_twice_name)
  store i16 35, ptr @sub_ugt_twice_cell
  %r756 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok756 = icmp eq i32 %r756, 20
  %m756 = load i16, ptr @sub_ugt_twice_cell
  %mok756 = icmp eq i16 %m756, -32734
  %ok756 = and i1 %rok756, %mok756
  call void @check(i1 %ok756, ptr @sub_ugt_twice_name)
  store i16 256, ptr @sub_ugt_twice_cell
  %r757 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok757 = icmp eq i32 %r757, 10
  %m757 = load i16, ptr @sub_ugt_twice_cell
  %mok757 = icmp eq i16 %m757, 256
  %ok757 = and i1 %rok757, %mok757
  call void @check(i1 %ok757, ptr @sub_ugt_twice_name)
  store i16 256, ptr @sub_ugt_twice_cell
  %r758 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok758 = icmp eq i32 %r758, 10
  %m758 = load i16, ptr @sub_ugt_twice_cell
  %mok758 = icmp eq i16 %m758, 254
  %ok758 = and i1 %rok758, %mok758
  call void @check(i1 %ok758, ptr @sub_ugt_twice_name)
  store i16 256, ptr @sub_ugt_twice_cell
  %r759 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok759 = icmp eq i32 %r759, 10
  %m759 = load i16, ptr @sub_ugt_twice_cell
  %mok759 = icmp eq i16 %m759, 224
  %ok759 = and i1 %rok759, %mok759
  call void @check(i1 %ok759, ptr @sub_ugt_twice_name)
  store i16 256, ptr @sub_ugt_twice_cell
  %r760 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok760 = icmp eq i32 %r760, 20
  %m760 = load i16, ptr @sub_ugt_twice_cell
  %mok760 = icmp eq i16 %m760, 0
  %ok760 = and i1 %rok760, %mok760
  call void @check(i1 %ok760, ptr @sub_ugt_twice_name)
  store i16 256, ptr @sub_ugt_twice_cell
  %r761 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok761 = icmp eq i32 %r761, 20
  %m761 = load i16, ptr @sub_ugt_twice_cell
  %mok761 = icmp eq i16 %m761, -32511
  %ok761 = and i1 %rok761, %mok761
  call void @check(i1 %ok761, ptr @sub_ugt_twice_name)
  store i16 256, ptr @sub_ugt_twice_cell
  %r762 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok762 = icmp eq i32 %r762, 20
  %m762 = load i16, ptr @sub_ugt_twice_cell
  %mok762 = icmp eq i16 %m762, -32513
  %ok762 = and i1 %rok762, %mok762
  call void @check(i1 %ok762, ptr @sub_ugt_twice_name)
  store i16 512, ptr @sub_ugt_twice_cell
  %r763 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok763 = icmp eq i32 %r763, 10
  %m763 = load i16, ptr @sub_ugt_twice_cell
  %mok763 = icmp eq i16 %m763, 512
  %ok763 = and i1 %rok763, %mok763
  call void @check(i1 %ok763, ptr @sub_ugt_twice_name)
  store i16 512, ptr @sub_ugt_twice_cell
  %r764 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok764 = icmp eq i32 %r764, 10
  %m764 = load i16, ptr @sub_ugt_twice_cell
  %mok764 = icmp eq i16 %m764, 510
  %ok764 = and i1 %rok764, %mok764
  call void @check(i1 %ok764, ptr @sub_ugt_twice_name)
  store i16 512, ptr @sub_ugt_twice_cell
  %r765 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok765 = icmp eq i32 %r765, 10
  %m765 = load i16, ptr @sub_ugt_twice_cell
  %mok765 = icmp eq i16 %m765, 480
  %ok765 = and i1 %rok765, %mok765
  call void @check(i1 %ok765, ptr @sub_ugt_twice_name)
  store i16 512, ptr @sub_ugt_twice_cell
  %r766 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok766 = icmp eq i32 %r766, 10
  %m766 = load i16, ptr @sub_ugt_twice_cell
  %mok766 = icmp eq i16 %m766, 256
  %ok766 = and i1 %rok766, %mok766
  call void @check(i1 %ok766, ptr @sub_ugt_twice_name)
  store i16 512, ptr @sub_ugt_twice_cell
  %r767 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok767 = icmp eq i32 %r767, 20
  %m767 = load i16, ptr @sub_ugt_twice_cell
  %mok767 = icmp eq i16 %m767, -32255
  %ok767 = and i1 %rok767, %mok767
  call void @check(i1 %ok767, ptr @sub_ugt_twice_name)
  store i16 512, ptr @sub_ugt_twice_cell
  %r768 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok768 = icmp eq i32 %r768, 20
  %m768 = load i16, ptr @sub_ugt_twice_cell
  %mok768 = icmp eq i16 %m768, -32257
  %ok768 = and i1 %rok768, %mok768
  call void @check(i1 %ok768, ptr @sub_ugt_twice_name)
  store i16 32767, ptr @sub_ugt_twice_cell
  %r769 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok769 = icmp eq i32 %r769, 10
  %m769 = load i16, ptr @sub_ugt_twice_cell
  %mok769 = icmp eq i16 %m769, 32767
  %ok769 = and i1 %rok769, %mok769
  call void @check(i1 %ok769, ptr @sub_ugt_twice_name)
  store i16 32767, ptr @sub_ugt_twice_cell
  %r770 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok770 = icmp eq i32 %r770, 10
  %m770 = load i16, ptr @sub_ugt_twice_cell
  %mok770 = icmp eq i16 %m770, 32765
  %ok770 = and i1 %rok770, %mok770
  call void @check(i1 %ok770, ptr @sub_ugt_twice_name)
  store i16 32767, ptr @sub_ugt_twice_cell
  %r771 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok771 = icmp eq i32 %r771, 10
  %m771 = load i16, ptr @sub_ugt_twice_cell
  %mok771 = icmp eq i16 %m771, 32735
  %ok771 = and i1 %rok771, %mok771
  call void @check(i1 %ok771, ptr @sub_ugt_twice_name)
  store i16 32767, ptr @sub_ugt_twice_cell
  %r772 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok772 = icmp eq i32 %r772, 10
  %m772 = load i16, ptr @sub_ugt_twice_cell
  %mok772 = icmp eq i16 %m772, 32511
  %ok772 = and i1 %rok772, %mok772
  call void @check(i1 %ok772, ptr @sub_ugt_twice_name)
  store i16 32767, ptr @sub_ugt_twice_cell
  %r773 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok773 = icmp eq i32 %r773, 20
  %m773 = load i16, ptr @sub_ugt_twice_cell
  %mok773 = icmp eq i16 %m773, 0
  %ok773 = and i1 %rok773, %mok773
  call void @check(i1 %ok773, ptr @sub_ugt_twice_name)
  store i16 32767, ptr @sub_ugt_twice_cell
  %r774 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok774 = icmp eq i32 %r774, 20
  %m774 = load i16, ptr @sub_ugt_twice_cell
  %mok774 = icmp eq i16 %m774, -2
  %ok774 = and i1 %rok774, %mok774
  call void @check(i1 %ok774, ptr @sub_ugt_twice_name)
  store i16 -32768, ptr @sub_ugt_twice_cell
  %r775 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok775 = icmp eq i32 %r775, 10
  %m775 = load i16, ptr @sub_ugt_twice_cell
  %mok775 = icmp eq i16 %m775, -32768
  %ok775 = and i1 %rok775, %mok775
  call void @check(i1 %ok775, ptr @sub_ugt_twice_name)
  store i16 -32768, ptr @sub_ugt_twice_cell
  %r776 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok776 = icmp eq i32 %r776, 10
  %m776 = load i16, ptr @sub_ugt_twice_cell
  %mok776 = icmp eq i16 %m776, 32766
  %ok776 = and i1 %rok776, %mok776
  call void @check(i1 %ok776, ptr @sub_ugt_twice_name)
  store i16 -32768, ptr @sub_ugt_twice_cell
  %r777 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok777 = icmp eq i32 %r777, 10
  %m777 = load i16, ptr @sub_ugt_twice_cell
  %mok777 = icmp eq i16 %m777, 32736
  %ok777 = and i1 %rok777, %mok777
  call void @check(i1 %ok777, ptr @sub_ugt_twice_name)
  store i16 -32768, ptr @sub_ugt_twice_cell
  %r778 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok778 = icmp eq i32 %r778, 10
  %m778 = load i16, ptr @sub_ugt_twice_cell
  %mok778 = icmp eq i16 %m778, 32512
  %ok778 = and i1 %rok778, %mok778
  call void @check(i1 %ok778, ptr @sub_ugt_twice_name)
  store i16 -32768, ptr @sub_ugt_twice_cell
  %r779 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok779 = icmp eq i32 %r779, 10
  %m779 = load i16, ptr @sub_ugt_twice_cell
  %mok779 = icmp eq i16 %m779, 1
  %ok779 = and i1 %rok779, %mok779
  call void @check(i1 %ok779, ptr @sub_ugt_twice_name)
  store i16 -32768, ptr @sub_ugt_twice_cell
  %r780 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok780 = icmp eq i32 %r780, 20
  %m780 = load i16, ptr @sub_ugt_twice_cell
  %mok780 = icmp eq i16 %m780, -1
  %ok780 = and i1 %rok780, %mok780
  call void @check(i1 %ok780, ptr @sub_ugt_twice_name)
  store i16 -32767, ptr @sub_ugt_twice_cell
  %r781 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok781 = icmp eq i32 %r781, 10
  %m781 = load i16, ptr @sub_ugt_twice_cell
  %mok781 = icmp eq i16 %m781, -32767
  %ok781 = and i1 %rok781, %mok781
  call void @check(i1 %ok781, ptr @sub_ugt_twice_name)
  store i16 -32767, ptr @sub_ugt_twice_cell
  %r782 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok782 = icmp eq i32 %r782, 10
  %m782 = load i16, ptr @sub_ugt_twice_cell
  %mok782 = icmp eq i16 %m782, 32767
  %ok782 = and i1 %rok782, %mok782
  call void @check(i1 %ok782, ptr @sub_ugt_twice_name)
  store i16 -32767, ptr @sub_ugt_twice_cell
  %r783 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok783 = icmp eq i32 %r783, 10
  %m783 = load i16, ptr @sub_ugt_twice_cell
  %mok783 = icmp eq i16 %m783, 32737
  %ok783 = and i1 %rok783, %mok783
  call void @check(i1 %ok783, ptr @sub_ugt_twice_name)
  store i16 -32767, ptr @sub_ugt_twice_cell
  %r784 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok784 = icmp eq i32 %r784, 10
  %m784 = load i16, ptr @sub_ugt_twice_cell
  %mok784 = icmp eq i16 %m784, 32513
  %ok784 = and i1 %rok784, %mok784
  call void @check(i1 %ok784, ptr @sub_ugt_twice_name)
  store i16 -32767, ptr @sub_ugt_twice_cell
  %r785 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok785 = icmp eq i32 %r785, 10
  %m785 = load i16, ptr @sub_ugt_twice_cell
  %mok785 = icmp eq i16 %m785, 2
  %ok785 = and i1 %rok785, %mok785
  call void @check(i1 %ok785, ptr @sub_ugt_twice_name)
  store i16 -32767, ptr @sub_ugt_twice_cell
  %r786 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok786 = icmp eq i32 %r786, 20
  %m786 = load i16, ptr @sub_ugt_twice_cell
  %mok786 = icmp eq i16 %m786, 0
  %ok786 = and i1 %rok786, %mok786
  call void @check(i1 %ok786, ptr @sub_ugt_twice_name)
  store i16 -1, ptr @sub_ugt_twice_cell
  %r787 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 0, i1 false)
  %rok787 = icmp eq i32 %r787, 10
  %m787 = load i16, ptr @sub_ugt_twice_cell
  %mok787 = icmp eq i16 %m787, -1
  %ok787 = and i1 %rok787, %mok787
  call void @check(i1 %ok787, ptr @sub_ugt_twice_name)
  store i16 -1, ptr @sub_ugt_twice_cell
  %r788 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 2, i1 true)
  %rok788 = icmp eq i32 %r788, 10
  %m788 = load i16, ptr @sub_ugt_twice_cell
  %mok788 = icmp eq i16 %m788, -3
  %ok788 = and i1 %rok788, %mok788
  call void @check(i1 %ok788, ptr @sub_ugt_twice_name)
  store i16 -1, ptr @sub_ugt_twice_cell
  %r789 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32, i1 false)
  %rok789 = icmp eq i32 %r789, 10
  %m789 = load i16, ptr @sub_ugt_twice_cell
  %mok789 = icmp eq i16 %m789, -33
  %ok789 = and i1 %rok789, %mok789
  call void @check(i1 %ok789, ptr @sub_ugt_twice_name)
  store i16 -1, ptr @sub_ugt_twice_cell
  %r790 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 256, i1 true)
  %rok790 = icmp eq i32 %r790, 10
  %m790 = load i16, ptr @sub_ugt_twice_cell
  %mok790 = icmp eq i16 %m790, -257
  %ok790 = and i1 %rok790, %mok790
  call void @check(i1 %ok790, ptr @sub_ugt_twice_name)
  store i16 -1, ptr @sub_ugt_twice_cell
  %r791 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 32767, i1 false)
  %rok791 = icmp eq i32 %r791, 10
  %m791 = load i16, ptr @sub_ugt_twice_cell
  %mok791 = icmp eq i16 %m791, -32768
  %ok791 = and i1 %rok791, %mok791
  call void @check(i1 %ok791, ptr @sub_ugt_twice_name)
  store i16 -1, ptr @sub_ugt_twice_cell
  %r792 = call i32 @sub_ugt_twice(ptr @sub_ugt_twice_cell, i16 -32767, i1 true)
  %rok792 = icmp eq i32 %r792, 10
  %m792 = load i16, ptr @sub_ugt_twice_cell
  %mok792 = icmp eq i16 %m792, 32766
  %ok792 = and i1 %rok792, %mok792
  call void @check(i1 %ok792, ptr @sub_ugt_twice_name)
  store i32 0, ptr @sub_slt_call_cell
  %r793 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok793 = icmp eq i32 %r793, 20
  %m793 = load i32, ptr @sub_slt_call_cell
  %mok793 = icmp eq i32 %m793, 0
  %ok793 = and i1 %rok793, %mok793
  call void @check(i1 %ok793, ptr @sub_slt_call_name)
  store i32 0, ptr @sub_slt_call_cell
  %r794 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok794 = icmp eq i32 %r794, 10
  %m794 = load i32, ptr @sub_slt_call_cell
  %mok794 = icmp eq i32 %m794, -2
  %ok794 = and i1 %rok794, %mok794
  call void @check(i1 %ok794, ptr @sub_slt_call_name)
  store i32 0, ptr @sub_slt_call_cell
  %r795 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok795 = icmp eq i32 %r795, 10
  %m795 = load i32, ptr @sub_slt_call_cell
  %mok795 = icmp eq i32 %m795, -32
  %ok795 = and i1 %rok795, %mok795
  call void @check(i1 %ok795, ptr @sub_slt_call_name)
  store i32 0, ptr @sub_slt_call_cell
  %r796 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok796 = icmp eq i32 %r796, 10
  %m796 = load i32, ptr @sub_slt_call_cell
  %mok796 = icmp eq i32 %m796, -512
  %ok796 = and i1 %rok796, %mok796
  call void @check(i1 %ok796, ptr @sub_slt_call_name)
  store i32 0, ptr @sub_slt_call_cell
  %r797 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok797 = icmp eq i32 %r797, 10
  %m797 = load i32, ptr @sub_slt_call_cell
  %mok797 = icmp eq i32 %m797, -2147483647
  %ok797 = and i1 %rok797, %mok797
  call void @check(i1 %ok797, ptr @sub_slt_call_name)
  store i32 0, ptr @sub_slt_call_cell
  %r798 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok798 = icmp eq i32 %r798, 20
  %m798 = load i32, ptr @sub_slt_call_cell
  %mok798 = icmp eq i32 %m798, 2147483647
  %ok798 = and i1 %rok798, %mok798
  call void @check(i1 %ok798, ptr @sub_slt_call_name)
  store i32 1, ptr @sub_slt_call_cell
  %r799 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok799 = icmp eq i32 %r799, 20
  %m799 = load i32, ptr @sub_slt_call_cell
  %mok799 = icmp eq i32 %m799, 1
  %ok799 = and i1 %rok799, %mok799
  call void @check(i1 %ok799, ptr @sub_slt_call_name)
  store i32 1, ptr @sub_slt_call_cell
  %r800 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok800 = icmp eq i32 %r800, 10
  %m800 = load i32, ptr @sub_slt_call_cell
  %mok800 = icmp eq i32 %m800, -1
  %ok800 = and i1 %rok800, %mok800
  call void @check(i1 %ok800, ptr @sub_slt_call_name)
  store i32 1, ptr @sub_slt_call_cell
  %r801 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok801 = icmp eq i32 %r801, 10
  %m801 = load i32, ptr @sub_slt_call_cell
  %mok801 = icmp eq i32 %m801, -31
  %ok801 = and i1 %rok801, %mok801
  call void @check(i1 %ok801, ptr @sub_slt_call_name)
  store i32 1, ptr @sub_slt_call_cell
  %r802 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok802 = icmp eq i32 %r802, 10
  %m802 = load i32, ptr @sub_slt_call_cell
  %mok802 = icmp eq i32 %m802, -511
  %ok802 = and i1 %rok802, %mok802
  call void @check(i1 %ok802, ptr @sub_slt_call_name)
  store i32 1, ptr @sub_slt_call_cell
  %r803 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok803 = icmp eq i32 %r803, 10
  %m803 = load i32, ptr @sub_slt_call_cell
  %mok803 = icmp eq i32 %m803, -2147483646
  %ok803 = and i1 %rok803, %mok803
  call void @check(i1 %ok803, ptr @sub_slt_call_name)
  store i32 1, ptr @sub_slt_call_cell
  %r804 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok804 = icmp eq i32 %r804, 20
  %m804 = load i32, ptr @sub_slt_call_cell
  %mok804 = icmp eq i32 %m804, -2147483648
  %ok804 = and i1 %rok804, %mok804
  call void @check(i1 %ok804, ptr @sub_slt_call_name)
  store i32 2, ptr @sub_slt_call_cell
  %r805 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok805 = icmp eq i32 %r805, 20
  %m805 = load i32, ptr @sub_slt_call_cell
  %mok805 = icmp eq i32 %m805, 2
  %ok805 = and i1 %rok805, %mok805
  call void @check(i1 %ok805, ptr @sub_slt_call_name)
  store i32 2, ptr @sub_slt_call_cell
  %r806 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok806 = icmp eq i32 %r806, 20
  %m806 = load i32, ptr @sub_slt_call_cell
  %mok806 = icmp eq i32 %m806, 0
  %ok806 = and i1 %rok806, %mok806
  call void @check(i1 %ok806, ptr @sub_slt_call_name)
  store i32 2, ptr @sub_slt_call_cell
  %r807 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok807 = icmp eq i32 %r807, 10
  %m807 = load i32, ptr @sub_slt_call_cell
  %mok807 = icmp eq i32 %m807, -30
  %ok807 = and i1 %rok807, %mok807
  call void @check(i1 %ok807, ptr @sub_slt_call_name)
  store i32 2, ptr @sub_slt_call_cell
  %r808 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok808 = icmp eq i32 %r808, 10
  %m808 = load i32, ptr @sub_slt_call_cell
  %mok808 = icmp eq i32 %m808, -510
  %ok808 = and i1 %rok808, %mok808
  call void @check(i1 %ok808, ptr @sub_slt_call_name)
  store i32 2, ptr @sub_slt_call_cell
  %r809 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok809 = icmp eq i32 %r809, 10
  %m809 = load i32, ptr @sub_slt_call_cell
  %mok809 = icmp eq i32 %m809, -2147483645
  %ok809 = and i1 %rok809, %mok809
  call void @check(i1 %ok809, ptr @sub_slt_call_name)
  store i32 2, ptr @sub_slt_call_cell
  %r810 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok810 = icmp eq i32 %r810, 20
  %m810 = load i32, ptr @sub_slt_call_cell
  %mok810 = icmp eq i32 %m810, -2147483647
  %ok810 = and i1 %rok810, %mok810
  call void @check(i1 %ok810, ptr @sub_slt_call_name)
  store i32 5, ptr @sub_slt_call_cell
  %r811 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok811 = icmp eq i32 %r811, 20
  %m811 = load i32, ptr @sub_slt_call_cell
  %mok811 = icmp eq i32 %m811, 5
  %ok811 = and i1 %rok811, %mok811
  call void @check(i1 %ok811, ptr @sub_slt_call_name)
  store i32 5, ptr @sub_slt_call_cell
  %r812 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok812 = icmp eq i32 %r812, 20
  %m812 = load i32, ptr @sub_slt_call_cell
  %mok812 = icmp eq i32 %m812, 3
  %ok812 = and i1 %rok812, %mok812
  call void @check(i1 %ok812, ptr @sub_slt_call_name)
  store i32 5, ptr @sub_slt_call_cell
  %r813 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok813 = icmp eq i32 %r813, 10
  %m813 = load i32, ptr @sub_slt_call_cell
  %mok813 = icmp eq i32 %m813, -27
  %ok813 = and i1 %rok813, %mok813
  call void @check(i1 %ok813, ptr @sub_slt_call_name)
  store i32 5, ptr @sub_slt_call_cell
  %r814 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok814 = icmp eq i32 %r814, 10
  %m814 = load i32, ptr @sub_slt_call_cell
  %mok814 = icmp eq i32 %m814, -507
  %ok814 = and i1 %rok814, %mok814
  call void @check(i1 %ok814, ptr @sub_slt_call_name)
  store i32 5, ptr @sub_slt_call_cell
  %r815 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok815 = icmp eq i32 %r815, 10
  %m815 = load i32, ptr @sub_slt_call_cell
  %mok815 = icmp eq i32 %m815, -2147483642
  %ok815 = and i1 %rok815, %mok815
  call void @check(i1 %ok815, ptr @sub_slt_call_name)
  store i32 5, ptr @sub_slt_call_cell
  %r816 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok816 = icmp eq i32 %r816, 20
  %m816 = load i32, ptr @sub_slt_call_cell
  %mok816 = icmp eq i32 %m816, -2147483644
  %ok816 = and i1 %rok816, %mok816
  call void @check(i1 %ok816, ptr @sub_slt_call_name)
  store i32 32, ptr @sub_slt_call_cell
  %r817 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok817 = icmp eq i32 %r817, 20
  %m817 = load i32, ptr @sub_slt_call_cell
  %mok817 = icmp eq i32 %m817, 32
  %ok817 = and i1 %rok817, %mok817
  call void @check(i1 %ok817, ptr @sub_slt_call_name)
  store i32 32, ptr @sub_slt_call_cell
  %r818 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok818 = icmp eq i32 %r818, 20
  %m818 = load i32, ptr @sub_slt_call_cell
  %mok818 = icmp eq i32 %m818, 30
  %ok818 = and i1 %rok818, %mok818
  call void @check(i1 %ok818, ptr @sub_slt_call_name)
  store i32 32, ptr @sub_slt_call_cell
  %r819 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok819 = icmp eq i32 %r819, 20
  %m819 = load i32, ptr @sub_slt_call_cell
  %mok819 = icmp eq i32 %m819, 0
  %ok819 = and i1 %rok819, %mok819
  call void @check(i1 %ok819, ptr @sub_slt_call_name)
  store i32 32, ptr @sub_slt_call_cell
  %r820 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok820 = icmp eq i32 %r820, 10
  %m820 = load i32, ptr @sub_slt_call_cell
  %mok820 = icmp eq i32 %m820, -480
  %ok820 = and i1 %rok820, %mok820
  call void @check(i1 %ok820, ptr @sub_slt_call_name)
  store i32 32, ptr @sub_slt_call_cell
  %r821 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok821 = icmp eq i32 %r821, 10
  %m821 = load i32, ptr @sub_slt_call_cell
  %mok821 = icmp eq i32 %m821, -2147483615
  %ok821 = and i1 %rok821, %mok821
  call void @check(i1 %ok821, ptr @sub_slt_call_name)
  store i32 32, ptr @sub_slt_call_cell
  %r822 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok822 = icmp eq i32 %r822, 20
  %m822 = load i32, ptr @sub_slt_call_cell
  %mok822 = icmp eq i32 %m822, -2147483617
  %ok822 = and i1 %rok822, %mok822
  call void @check(i1 %ok822, ptr @sub_slt_call_name)
  store i32 35, ptr @sub_slt_call_cell
  %r823 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok823 = icmp eq i32 %r823, 20
  %m823 = load i32, ptr @sub_slt_call_cell
  %mok823 = icmp eq i32 %m823, 35
  %ok823 = and i1 %rok823, %mok823
  call void @check(i1 %ok823, ptr @sub_slt_call_name)
  store i32 35, ptr @sub_slt_call_cell
  %r824 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok824 = icmp eq i32 %r824, 20
  %m824 = load i32, ptr @sub_slt_call_cell
  %mok824 = icmp eq i32 %m824, 33
  %ok824 = and i1 %rok824, %mok824
  call void @check(i1 %ok824, ptr @sub_slt_call_name)
  store i32 35, ptr @sub_slt_call_cell
  %r825 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok825 = icmp eq i32 %r825, 20
  %m825 = load i32, ptr @sub_slt_call_cell
  %mok825 = icmp eq i32 %m825, 3
  %ok825 = and i1 %rok825, %mok825
  call void @check(i1 %ok825, ptr @sub_slt_call_name)
  store i32 35, ptr @sub_slt_call_cell
  %r826 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok826 = icmp eq i32 %r826, 10
  %m826 = load i32, ptr @sub_slt_call_cell
  %mok826 = icmp eq i32 %m826, -477
  %ok826 = and i1 %rok826, %mok826
  call void @check(i1 %ok826, ptr @sub_slt_call_name)
  store i32 35, ptr @sub_slt_call_cell
  %r827 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok827 = icmp eq i32 %r827, 10
  %m827 = load i32, ptr @sub_slt_call_cell
  %mok827 = icmp eq i32 %m827, -2147483612
  %ok827 = and i1 %rok827, %mok827
  call void @check(i1 %ok827, ptr @sub_slt_call_name)
  store i32 35, ptr @sub_slt_call_cell
  %r828 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok828 = icmp eq i32 %r828, 20
  %m828 = load i32, ptr @sub_slt_call_cell
  %mok828 = icmp eq i32 %m828, -2147483614
  %ok828 = and i1 %rok828, %mok828
  call void @check(i1 %ok828, ptr @sub_slt_call_name)
  store i32 512, ptr @sub_slt_call_cell
  %r829 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok829 = icmp eq i32 %r829, 20
  %m829 = load i32, ptr @sub_slt_call_cell
  %mok829 = icmp eq i32 %m829, 512
  %ok829 = and i1 %rok829, %mok829
  call void @check(i1 %ok829, ptr @sub_slt_call_name)
  store i32 512, ptr @sub_slt_call_cell
  %r830 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok830 = icmp eq i32 %r830, 20
  %m830 = load i32, ptr @sub_slt_call_cell
  %mok830 = icmp eq i32 %m830, 510
  %ok830 = and i1 %rok830, %mok830
  call void @check(i1 %ok830, ptr @sub_slt_call_name)
  store i32 512, ptr @sub_slt_call_cell
  %r831 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok831 = icmp eq i32 %r831, 20
  %m831 = load i32, ptr @sub_slt_call_cell
  %mok831 = icmp eq i32 %m831, 480
  %ok831 = and i1 %rok831, %mok831
  call void @check(i1 %ok831, ptr @sub_slt_call_name)
  store i32 512, ptr @sub_slt_call_cell
  %r832 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok832 = icmp eq i32 %r832, 20
  %m832 = load i32, ptr @sub_slt_call_cell
  %mok832 = icmp eq i32 %m832, 0
  %ok832 = and i1 %rok832, %mok832
  call void @check(i1 %ok832, ptr @sub_slt_call_name)
  store i32 512, ptr @sub_slt_call_cell
  %r833 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok833 = icmp eq i32 %r833, 10
  %m833 = load i32, ptr @sub_slt_call_cell
  %mok833 = icmp eq i32 %m833, -2147483135
  %ok833 = and i1 %rok833, %mok833
  call void @check(i1 %ok833, ptr @sub_slt_call_name)
  store i32 512, ptr @sub_slt_call_cell
  %r834 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok834 = icmp eq i32 %r834, 20
  %m834 = load i32, ptr @sub_slt_call_cell
  %mok834 = icmp eq i32 %m834, -2147483137
  %ok834 = and i1 %rok834, %mok834
  call void @check(i1 %ok834, ptr @sub_slt_call_name)
  store i32 65536, ptr @sub_slt_call_cell
  %r835 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok835 = icmp eq i32 %r835, 20
  %m835 = load i32, ptr @sub_slt_call_cell
  %mok835 = icmp eq i32 %m835, 65536
  %ok835 = and i1 %rok835, %mok835
  call void @check(i1 %ok835, ptr @sub_slt_call_name)
  store i32 65536, ptr @sub_slt_call_cell
  %r836 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok836 = icmp eq i32 %r836, 20
  %m836 = load i32, ptr @sub_slt_call_cell
  %mok836 = icmp eq i32 %m836, 65534
  %ok836 = and i1 %rok836, %mok836
  call void @check(i1 %ok836, ptr @sub_slt_call_name)
  store i32 65536, ptr @sub_slt_call_cell
  %r837 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok837 = icmp eq i32 %r837, 20
  %m837 = load i32, ptr @sub_slt_call_cell
  %mok837 = icmp eq i32 %m837, 65504
  %ok837 = and i1 %rok837, %mok837
  call void @check(i1 %ok837, ptr @sub_slt_call_name)
  store i32 65536, ptr @sub_slt_call_cell
  %r838 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok838 = icmp eq i32 %r838, 20
  %m838 = load i32, ptr @sub_slt_call_cell
  %mok838 = icmp eq i32 %m838, 65024
  %ok838 = and i1 %rok838, %mok838
  call void @check(i1 %ok838, ptr @sub_slt_call_name)
  store i32 65536, ptr @sub_slt_call_cell
  %r839 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok839 = icmp eq i32 %r839, 10
  %m839 = load i32, ptr @sub_slt_call_cell
  %mok839 = icmp eq i32 %m839, -2147418111
  %ok839 = and i1 %rok839, %mok839
  call void @check(i1 %ok839, ptr @sub_slt_call_name)
  store i32 65536, ptr @sub_slt_call_cell
  %r840 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok840 = icmp eq i32 %r840, 20
  %m840 = load i32, ptr @sub_slt_call_cell
  %mok840 = icmp eq i32 %m840, -2147418113
  %ok840 = and i1 %rok840, %mok840
  call void @check(i1 %ok840, ptr @sub_slt_call_name)
  store i32 2147483647, ptr @sub_slt_call_cell
  %r841 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok841 = icmp eq i32 %r841, 20
  %m841 = load i32, ptr @sub_slt_call_cell
  %mok841 = icmp eq i32 %m841, 2147483647
  %ok841 = and i1 %rok841, %mok841
  call void @check(i1 %ok841, ptr @sub_slt_call_name)
  store i32 2147483647, ptr @sub_slt_call_cell
  %r842 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok842 = icmp eq i32 %r842, 20
  %m842 = load i32, ptr @sub_slt_call_cell
  %mok842 = icmp eq i32 %m842, 2147483645
  %ok842 = and i1 %rok842, %mok842
  call void @check(i1 %ok842, ptr @sub_slt_call_name)
  store i32 2147483647, ptr @sub_slt_call_cell
  %r843 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok843 = icmp eq i32 %r843, 20
  %m843 = load i32, ptr @sub_slt_call_cell
  %mok843 = icmp eq i32 %m843, 2147483615
  %ok843 = and i1 %rok843, %mok843
  call void @check(i1 %ok843, ptr @sub_slt_call_name)
  store i32 2147483647, ptr @sub_slt_call_cell
  %r844 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok844 = icmp eq i32 %r844, 20
  %m844 = load i32, ptr @sub_slt_call_cell
  %mok844 = icmp eq i32 %m844, 2147483135
  %ok844 = and i1 %rok844, %mok844
  call void @check(i1 %ok844, ptr @sub_slt_call_name)
  store i32 2147483647, ptr @sub_slt_call_cell
  %r845 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok845 = icmp eq i32 %r845, 20
  %m845 = load i32, ptr @sub_slt_call_cell
  %mok845 = icmp eq i32 %m845, 0
  %ok845 = and i1 %rok845, %mok845
  call void @check(i1 %ok845, ptr @sub_slt_call_name)
  store i32 2147483647, ptr @sub_slt_call_cell
  %r846 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok846 = icmp eq i32 %r846, 20
  %m846 = load i32, ptr @sub_slt_call_cell
  %mok846 = icmp eq i32 %m846, -2
  %ok846 = and i1 %rok846, %mok846
  call void @check(i1 %ok846, ptr @sub_slt_call_name)
  store i32 -2147483648, ptr @sub_slt_call_cell
  %r847 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok847 = icmp eq i32 %r847, 10
  %m847 = load i32, ptr @sub_slt_call_cell
  %mok847 = icmp eq i32 %m847, -2147483648
  %ok847 = and i1 %rok847, %mok847
  call void @check(i1 %ok847, ptr @sub_slt_call_name)
  store i32 -2147483648, ptr @sub_slt_call_cell
  %r848 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok848 = icmp eq i32 %r848, 10
  %m848 = load i32, ptr @sub_slt_call_cell
  %mok848 = icmp eq i32 %m848, 2147483646
  %ok848 = and i1 %rok848, %mok848
  call void @check(i1 %ok848, ptr @sub_slt_call_name)
  store i32 -2147483648, ptr @sub_slt_call_cell
  %r849 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok849 = icmp eq i32 %r849, 10
  %m849 = load i32, ptr @sub_slt_call_cell
  %mok849 = icmp eq i32 %m849, 2147483616
  %ok849 = and i1 %rok849, %mok849
  call void @check(i1 %ok849, ptr @sub_slt_call_name)
  store i32 -2147483648, ptr @sub_slt_call_cell
  %r850 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok850 = icmp eq i32 %r850, 10
  %m850 = load i32, ptr @sub_slt_call_cell
  %mok850 = icmp eq i32 %m850, 2147483136
  %ok850 = and i1 %rok850, %mok850
  call void @check(i1 %ok850, ptr @sub_slt_call_name)
  store i32 -2147483648, ptr @sub_slt_call_cell
  %r851 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok851 = icmp eq i32 %r851, 10
  %m851 = load i32, ptr @sub_slt_call_cell
  %mok851 = icmp eq i32 %m851, 1
  %ok851 = and i1 %rok851, %mok851
  call void @check(i1 %ok851, ptr @sub_slt_call_name)
  store i32 -2147483648, ptr @sub_slt_call_cell
  %r852 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok852 = icmp eq i32 %r852, 10
  %m852 = load i32, ptr @sub_slt_call_cell
  %mok852 = icmp eq i32 %m852, -1
  %ok852 = and i1 %rok852, %mok852
  call void @check(i1 %ok852, ptr @sub_slt_call_name)
  store i32 -2147483647, ptr @sub_slt_call_cell
  %r853 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok853 = icmp eq i32 %r853, 10
  %m853 = load i32, ptr @sub_slt_call_cell
  %mok853 = icmp eq i32 %m853, -2147483647
  %ok853 = and i1 %rok853, %mok853
  call void @check(i1 %ok853, ptr @sub_slt_call_name)
  store i32 -2147483647, ptr @sub_slt_call_cell
  %r854 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok854 = icmp eq i32 %r854, 10
  %m854 = load i32, ptr @sub_slt_call_cell
  %mok854 = icmp eq i32 %m854, 2147483647
  %ok854 = and i1 %rok854, %mok854
  call void @check(i1 %ok854, ptr @sub_slt_call_name)
  store i32 -2147483647, ptr @sub_slt_call_cell
  %r855 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok855 = icmp eq i32 %r855, 10
  %m855 = load i32, ptr @sub_slt_call_cell
  %mok855 = icmp eq i32 %m855, 2147483617
  %ok855 = and i1 %rok855, %mok855
  call void @check(i1 %ok855, ptr @sub_slt_call_name)
  store i32 -2147483647, ptr @sub_slt_call_cell
  %r856 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok856 = icmp eq i32 %r856, 10
  %m856 = load i32, ptr @sub_slt_call_cell
  %mok856 = icmp eq i32 %m856, 2147483137
  %ok856 = and i1 %rok856, %mok856
  call void @check(i1 %ok856, ptr @sub_slt_call_name)
  store i32 -2147483647, ptr @sub_slt_call_cell
  %r857 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok857 = icmp eq i32 %r857, 10
  %m857 = load i32, ptr @sub_slt_call_cell
  %mok857 = icmp eq i32 %m857, 2
  %ok857 = and i1 %rok857, %mok857
  call void @check(i1 %ok857, ptr @sub_slt_call_name)
  store i32 -2147483647, ptr @sub_slt_call_cell
  %r858 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok858 = icmp eq i32 %r858, 20
  %m858 = load i32, ptr @sub_slt_call_cell
  %mok858 = icmp eq i32 %m858, 0
  %ok858 = and i1 %rok858, %mok858
  call void @check(i1 %ok858, ptr @sub_slt_call_name)
  store i32 -1, ptr @sub_slt_call_cell
  %r859 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 0, i1 false)
  %rok859 = icmp eq i32 %r859, 10
  %m859 = load i32, ptr @sub_slt_call_cell
  %mok859 = icmp eq i32 %m859, -1
  %ok859 = and i1 %rok859, %mok859
  call void @check(i1 %ok859, ptr @sub_slt_call_name)
  store i32 -1, ptr @sub_slt_call_cell
  %r860 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2, i1 true)
  %rok860 = icmp eq i32 %r860, 10
  %m860 = load i32, ptr @sub_slt_call_cell
  %mok860 = icmp eq i32 %m860, -3
  %ok860 = and i1 %rok860, %mok860
  call void @check(i1 %ok860, ptr @sub_slt_call_name)
  store i32 -1, ptr @sub_slt_call_cell
  %r861 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 32, i1 false)
  %rok861 = icmp eq i32 %r861, 10
  %m861 = load i32, ptr @sub_slt_call_cell
  %mok861 = icmp eq i32 %m861, -33
  %ok861 = and i1 %rok861, %mok861
  call void @check(i1 %ok861, ptr @sub_slt_call_name)
  store i32 -1, ptr @sub_slt_call_cell
  %r862 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 512, i1 true)
  %rok862 = icmp eq i32 %r862, 10
  %m862 = load i32, ptr @sub_slt_call_cell
  %mok862 = icmp eq i32 %m862, -513
  %ok862 = and i1 %rok862, %mok862
  call void @check(i1 %ok862, ptr @sub_slt_call_name)
  store i32 -1, ptr @sub_slt_call_cell
  %r863 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 2147483647, i1 false)
  %rok863 = icmp eq i32 %r863, 10
  %m863 = load i32, ptr @sub_slt_call_cell
  %mok863 = icmp eq i32 %m863, -2147483648
  %ok863 = and i1 %rok863, %mok863
  call void @check(i1 %ok863, ptr @sub_slt_call_name)
  store i32 -1, ptr @sub_slt_call_cell
  %r864 = call i32 @sub_slt_call(ptr @sub_slt_call_cell, i32 -2147483647, i1 true)
  %rok864 = icmp eq i32 %r864, 20
  %m864 = load i32, ptr @sub_slt_call_cell
  %mok864 = icmp eq i32 %m864, 2147483646
  %ok864 = and i1 %rok864, %mok864
  call void @check(i1 %ok864, ptr @sub_slt_call_name)
  store i32 0, ptr @sub_slt_join_cell
  %r865 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok865 = icmp eq i32 %r865, 20
  %m865 = load i32, ptr @sub_slt_join_cell
  %mok865 = icmp eq i32 %m865, 0
  %ok865 = and i1 %rok865, %mok865
  call void @check(i1 %ok865, ptr @sub_slt_join_name)
  store i32 0, ptr @sub_slt_join_cell
  %r866 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok866 = icmp eq i32 %r866, 10
  %m866 = load i32, ptr @sub_slt_join_cell
  %mok866 = icmp eq i32 %m866, -2
  %ok866 = and i1 %rok866, %mok866
  call void @check(i1 %ok866, ptr @sub_slt_join_name)
  store i32 0, ptr @sub_slt_join_cell
  %r867 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok867 = icmp eq i32 %r867, 10
  %m867 = load i32, ptr @sub_slt_join_cell
  %mok867 = icmp eq i32 %m867, -32
  %ok867 = and i1 %rok867, %mok867
  call void @check(i1 %ok867, ptr @sub_slt_join_name)
  store i32 0, ptr @sub_slt_join_cell
  %r868 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok868 = icmp eq i32 %r868, 10
  %m868 = load i32, ptr @sub_slt_join_cell
  %mok868 = icmp eq i32 %m868, -512
  %ok868 = and i1 %rok868, %mok868
  call void @check(i1 %ok868, ptr @sub_slt_join_name)
  store i32 0, ptr @sub_slt_join_cell
  %r869 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok869 = icmp eq i32 %r869, 10
  %m869 = load i32, ptr @sub_slt_join_cell
  %mok869 = icmp eq i32 %m869, -2147483647
  %ok869 = and i1 %rok869, %mok869
  call void @check(i1 %ok869, ptr @sub_slt_join_name)
  store i32 0, ptr @sub_slt_join_cell
  %r870 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok870 = icmp eq i32 %r870, 20
  %m870 = load i32, ptr @sub_slt_join_cell
  %mok870 = icmp eq i32 %m870, 2147483647
  %ok870 = and i1 %rok870, %mok870
  call void @check(i1 %ok870, ptr @sub_slt_join_name)
  store i32 1, ptr @sub_slt_join_cell
  %r871 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok871 = icmp eq i32 %r871, 20
  %m871 = load i32, ptr @sub_slt_join_cell
  %mok871 = icmp eq i32 %m871, 1
  %ok871 = and i1 %rok871, %mok871
  call void @check(i1 %ok871, ptr @sub_slt_join_name)
  store i32 1, ptr @sub_slt_join_cell
  %r872 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok872 = icmp eq i32 %r872, 10
  %m872 = load i32, ptr @sub_slt_join_cell
  %mok872 = icmp eq i32 %m872, -1
  %ok872 = and i1 %rok872, %mok872
  call void @check(i1 %ok872, ptr @sub_slt_join_name)
  store i32 1, ptr @sub_slt_join_cell
  %r873 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok873 = icmp eq i32 %r873, 10
  %m873 = load i32, ptr @sub_slt_join_cell
  %mok873 = icmp eq i32 %m873, -31
  %ok873 = and i1 %rok873, %mok873
  call void @check(i1 %ok873, ptr @sub_slt_join_name)
  store i32 1, ptr @sub_slt_join_cell
  %r874 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok874 = icmp eq i32 %r874, 10
  %m874 = load i32, ptr @sub_slt_join_cell
  %mok874 = icmp eq i32 %m874, -511
  %ok874 = and i1 %rok874, %mok874
  call void @check(i1 %ok874, ptr @sub_slt_join_name)
  store i32 1, ptr @sub_slt_join_cell
  %r875 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok875 = icmp eq i32 %r875, 10
  %m875 = load i32, ptr @sub_slt_join_cell
  %mok875 = icmp eq i32 %m875, -2147483646
  %ok875 = and i1 %rok875, %mok875
  call void @check(i1 %ok875, ptr @sub_slt_join_name)
  store i32 1, ptr @sub_slt_join_cell
  %r876 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok876 = icmp eq i32 %r876, 20
  %m876 = load i32, ptr @sub_slt_join_cell
  %mok876 = icmp eq i32 %m876, -2147483648
  %ok876 = and i1 %rok876, %mok876
  call void @check(i1 %ok876, ptr @sub_slt_join_name)
  store i32 2, ptr @sub_slt_join_cell
  %r877 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok877 = icmp eq i32 %r877, 20
  %m877 = load i32, ptr @sub_slt_join_cell
  %mok877 = icmp eq i32 %m877, 2
  %ok877 = and i1 %rok877, %mok877
  call void @check(i1 %ok877, ptr @sub_slt_join_name)
  store i32 2, ptr @sub_slt_join_cell
  %r878 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok878 = icmp eq i32 %r878, 20
  %m878 = load i32, ptr @sub_slt_join_cell
  %mok878 = icmp eq i32 %m878, 0
  %ok878 = and i1 %rok878, %mok878
  call void @check(i1 %ok878, ptr @sub_slt_join_name)
  store i32 2, ptr @sub_slt_join_cell
  %r879 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok879 = icmp eq i32 %r879, 10
  %m879 = load i32, ptr @sub_slt_join_cell
  %mok879 = icmp eq i32 %m879, -30
  %ok879 = and i1 %rok879, %mok879
  call void @check(i1 %ok879, ptr @sub_slt_join_name)
  store i32 2, ptr @sub_slt_join_cell
  %r880 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok880 = icmp eq i32 %r880, 10
  %m880 = load i32, ptr @sub_slt_join_cell
  %mok880 = icmp eq i32 %m880, -510
  %ok880 = and i1 %rok880, %mok880
  call void @check(i1 %ok880, ptr @sub_slt_join_name)
  store i32 2, ptr @sub_slt_join_cell
  %r881 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok881 = icmp eq i32 %r881, 10
  %m881 = load i32, ptr @sub_slt_join_cell
  %mok881 = icmp eq i32 %m881, -2147483645
  %ok881 = and i1 %rok881, %mok881
  call void @check(i1 %ok881, ptr @sub_slt_join_name)
  store i32 2, ptr @sub_slt_join_cell
  %r882 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok882 = icmp eq i32 %r882, 20
  %m882 = load i32, ptr @sub_slt_join_cell
  %mok882 = icmp eq i32 %m882, -2147483647
  %ok882 = and i1 %rok882, %mok882
  call void @check(i1 %ok882, ptr @sub_slt_join_name)
  store i32 5, ptr @sub_slt_join_cell
  %r883 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok883 = icmp eq i32 %r883, 20
  %m883 = load i32, ptr @sub_slt_join_cell
  %mok883 = icmp eq i32 %m883, 5
  %ok883 = and i1 %rok883, %mok883
  call void @check(i1 %ok883, ptr @sub_slt_join_name)
  store i32 5, ptr @sub_slt_join_cell
  %r884 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok884 = icmp eq i32 %r884, 20
  %m884 = load i32, ptr @sub_slt_join_cell
  %mok884 = icmp eq i32 %m884, 3
  %ok884 = and i1 %rok884, %mok884
  call void @check(i1 %ok884, ptr @sub_slt_join_name)
  store i32 5, ptr @sub_slt_join_cell
  %r885 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok885 = icmp eq i32 %r885, 10
  %m885 = load i32, ptr @sub_slt_join_cell
  %mok885 = icmp eq i32 %m885, -27
  %ok885 = and i1 %rok885, %mok885
  call void @check(i1 %ok885, ptr @sub_slt_join_name)
  store i32 5, ptr @sub_slt_join_cell
  %r886 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok886 = icmp eq i32 %r886, 10
  %m886 = load i32, ptr @sub_slt_join_cell
  %mok886 = icmp eq i32 %m886, -507
  %ok886 = and i1 %rok886, %mok886
  call void @check(i1 %ok886, ptr @sub_slt_join_name)
  store i32 5, ptr @sub_slt_join_cell
  %r887 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok887 = icmp eq i32 %r887, 10
  %m887 = load i32, ptr @sub_slt_join_cell
  %mok887 = icmp eq i32 %m887, -2147483642
  %ok887 = and i1 %rok887, %mok887
  call void @check(i1 %ok887, ptr @sub_slt_join_name)
  store i32 5, ptr @sub_slt_join_cell
  %r888 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok888 = icmp eq i32 %r888, 20
  %m888 = load i32, ptr @sub_slt_join_cell
  %mok888 = icmp eq i32 %m888, -2147483644
  %ok888 = and i1 %rok888, %mok888
  call void @check(i1 %ok888, ptr @sub_slt_join_name)
  store i32 32, ptr @sub_slt_join_cell
  %r889 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok889 = icmp eq i32 %r889, 20
  %m889 = load i32, ptr @sub_slt_join_cell
  %mok889 = icmp eq i32 %m889, 32
  %ok889 = and i1 %rok889, %mok889
  call void @check(i1 %ok889, ptr @sub_slt_join_name)
  store i32 32, ptr @sub_slt_join_cell
  %r890 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok890 = icmp eq i32 %r890, 20
  %m890 = load i32, ptr @sub_slt_join_cell
  %mok890 = icmp eq i32 %m890, 30
  %ok890 = and i1 %rok890, %mok890
  call void @check(i1 %ok890, ptr @sub_slt_join_name)
  store i32 32, ptr @sub_slt_join_cell
  %r891 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok891 = icmp eq i32 %r891, 20
  %m891 = load i32, ptr @sub_slt_join_cell
  %mok891 = icmp eq i32 %m891, 0
  %ok891 = and i1 %rok891, %mok891
  call void @check(i1 %ok891, ptr @sub_slt_join_name)
  store i32 32, ptr @sub_slt_join_cell
  %r892 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok892 = icmp eq i32 %r892, 10
  %m892 = load i32, ptr @sub_slt_join_cell
  %mok892 = icmp eq i32 %m892, -480
  %ok892 = and i1 %rok892, %mok892
  call void @check(i1 %ok892, ptr @sub_slt_join_name)
  store i32 32, ptr @sub_slt_join_cell
  %r893 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok893 = icmp eq i32 %r893, 10
  %m893 = load i32, ptr @sub_slt_join_cell
  %mok893 = icmp eq i32 %m893, -2147483615
  %ok893 = and i1 %rok893, %mok893
  call void @check(i1 %ok893, ptr @sub_slt_join_name)
  store i32 32, ptr @sub_slt_join_cell
  %r894 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok894 = icmp eq i32 %r894, 20
  %m894 = load i32, ptr @sub_slt_join_cell
  %mok894 = icmp eq i32 %m894, -2147483617
  %ok894 = and i1 %rok894, %mok894
  call void @check(i1 %ok894, ptr @sub_slt_join_name)
  store i32 35, ptr @sub_slt_join_cell
  %r895 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok895 = icmp eq i32 %r895, 20
  %m895 = load i32, ptr @sub_slt_join_cell
  %mok895 = icmp eq i32 %m895, 35
  %ok895 = and i1 %rok895, %mok895
  call void @check(i1 %ok895, ptr @sub_slt_join_name)
  store i32 35, ptr @sub_slt_join_cell
  %r896 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok896 = icmp eq i32 %r896, 20
  %m896 = load i32, ptr @sub_slt_join_cell
  %mok896 = icmp eq i32 %m896, 33
  %ok896 = and i1 %rok896, %mok896
  call void @check(i1 %ok896, ptr @sub_slt_join_name)
  store i32 35, ptr @sub_slt_join_cell
  %r897 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok897 = icmp eq i32 %r897, 20
  %m897 = load i32, ptr @sub_slt_join_cell
  %mok897 = icmp eq i32 %m897, 3
  %ok897 = and i1 %rok897, %mok897
  call void @check(i1 %ok897, ptr @sub_slt_join_name)
  store i32 35, ptr @sub_slt_join_cell
  %r898 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok898 = icmp eq i32 %r898, 10
  %m898 = load i32, ptr @sub_slt_join_cell
  %mok898 = icmp eq i32 %m898, -477
  %ok898 = and i1 %rok898, %mok898
  call void @check(i1 %ok898, ptr @sub_slt_join_name)
  store i32 35, ptr @sub_slt_join_cell
  %r899 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok899 = icmp eq i32 %r899, 10
  %m899 = load i32, ptr @sub_slt_join_cell
  %mok899 = icmp eq i32 %m899, -2147483612
  %ok899 = and i1 %rok899, %mok899
  call void @check(i1 %ok899, ptr @sub_slt_join_name)
  store i32 35, ptr @sub_slt_join_cell
  %r900 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok900 = icmp eq i32 %r900, 20
  %m900 = load i32, ptr @sub_slt_join_cell
  %mok900 = icmp eq i32 %m900, -2147483614
  %ok900 = and i1 %rok900, %mok900
  call void @check(i1 %ok900, ptr @sub_slt_join_name)
  store i32 512, ptr @sub_slt_join_cell
  %r901 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok901 = icmp eq i32 %r901, 20
  %m901 = load i32, ptr @sub_slt_join_cell
  %mok901 = icmp eq i32 %m901, 512
  %ok901 = and i1 %rok901, %mok901
  call void @check(i1 %ok901, ptr @sub_slt_join_name)
  store i32 512, ptr @sub_slt_join_cell
  %r902 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok902 = icmp eq i32 %r902, 20
  %m902 = load i32, ptr @sub_slt_join_cell
  %mok902 = icmp eq i32 %m902, 510
  %ok902 = and i1 %rok902, %mok902
  call void @check(i1 %ok902, ptr @sub_slt_join_name)
  store i32 512, ptr @sub_slt_join_cell
  %r903 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok903 = icmp eq i32 %r903, 20
  %m903 = load i32, ptr @sub_slt_join_cell
  %mok903 = icmp eq i32 %m903, 480
  %ok903 = and i1 %rok903, %mok903
  call void @check(i1 %ok903, ptr @sub_slt_join_name)
  store i32 512, ptr @sub_slt_join_cell
  %r904 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok904 = icmp eq i32 %r904, 20
  %m904 = load i32, ptr @sub_slt_join_cell
  %mok904 = icmp eq i32 %m904, 0
  %ok904 = and i1 %rok904, %mok904
  call void @check(i1 %ok904, ptr @sub_slt_join_name)
  store i32 512, ptr @sub_slt_join_cell
  %r905 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok905 = icmp eq i32 %r905, 10
  %m905 = load i32, ptr @sub_slt_join_cell
  %mok905 = icmp eq i32 %m905, -2147483135
  %ok905 = and i1 %rok905, %mok905
  call void @check(i1 %ok905, ptr @sub_slt_join_name)
  store i32 512, ptr @sub_slt_join_cell
  %r906 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok906 = icmp eq i32 %r906, 20
  %m906 = load i32, ptr @sub_slt_join_cell
  %mok906 = icmp eq i32 %m906, -2147483137
  %ok906 = and i1 %rok906, %mok906
  call void @check(i1 %ok906, ptr @sub_slt_join_name)
  store i32 65536, ptr @sub_slt_join_cell
  %r907 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok907 = icmp eq i32 %r907, 20
  %m907 = load i32, ptr @sub_slt_join_cell
  %mok907 = icmp eq i32 %m907, 65536
  %ok907 = and i1 %rok907, %mok907
  call void @check(i1 %ok907, ptr @sub_slt_join_name)
  store i32 65536, ptr @sub_slt_join_cell
  %r908 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok908 = icmp eq i32 %r908, 20
  %m908 = load i32, ptr @sub_slt_join_cell
  %mok908 = icmp eq i32 %m908, 65534
  %ok908 = and i1 %rok908, %mok908
  call void @check(i1 %ok908, ptr @sub_slt_join_name)
  store i32 65536, ptr @sub_slt_join_cell
  %r909 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok909 = icmp eq i32 %r909, 20
  %m909 = load i32, ptr @sub_slt_join_cell
  %mok909 = icmp eq i32 %m909, 65504
  %ok909 = and i1 %rok909, %mok909
  call void @check(i1 %ok909, ptr @sub_slt_join_name)
  store i32 65536, ptr @sub_slt_join_cell
  %r910 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok910 = icmp eq i32 %r910, 20
  %m910 = load i32, ptr @sub_slt_join_cell
  %mok910 = icmp eq i32 %m910, 65024
  %ok910 = and i1 %rok910, %mok910
  call void @check(i1 %ok910, ptr @sub_slt_join_name)
  store i32 65536, ptr @sub_slt_join_cell
  %r911 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok911 = icmp eq i32 %r911, 10
  %m911 = load i32, ptr @sub_slt_join_cell
  %mok911 = icmp eq i32 %m911, -2147418111
  %ok911 = and i1 %rok911, %mok911
  call void @check(i1 %ok911, ptr @sub_slt_join_name)
  store i32 65536, ptr @sub_slt_join_cell
  %r912 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok912 = icmp eq i32 %r912, 20
  %m912 = load i32, ptr @sub_slt_join_cell
  %mok912 = icmp eq i32 %m912, -2147418113
  %ok912 = and i1 %rok912, %mok912
  call void @check(i1 %ok912, ptr @sub_slt_join_name)
  store i32 2147483647, ptr @sub_slt_join_cell
  %r913 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok913 = icmp eq i32 %r913, 20
  %m913 = load i32, ptr @sub_slt_join_cell
  %mok913 = icmp eq i32 %m913, 2147483647
  %ok913 = and i1 %rok913, %mok913
  call void @check(i1 %ok913, ptr @sub_slt_join_name)
  store i32 2147483647, ptr @sub_slt_join_cell
  %r914 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok914 = icmp eq i32 %r914, 20
  %m914 = load i32, ptr @sub_slt_join_cell
  %mok914 = icmp eq i32 %m914, 2147483645
  %ok914 = and i1 %rok914, %mok914
  call void @check(i1 %ok914, ptr @sub_slt_join_name)
  store i32 2147483647, ptr @sub_slt_join_cell
  %r915 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok915 = icmp eq i32 %r915, 20
  %m915 = load i32, ptr @sub_slt_join_cell
  %mok915 = icmp eq i32 %m915, 2147483615
  %ok915 = and i1 %rok915, %mok915
  call void @check(i1 %ok915, ptr @sub_slt_join_name)
  store i32 2147483647, ptr @sub_slt_join_cell
  %r916 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok916 = icmp eq i32 %r916, 20
  %m916 = load i32, ptr @sub_slt_join_cell
  %mok916 = icmp eq i32 %m916, 2147483135
  %ok916 = and i1 %rok916, %mok916
  call void @check(i1 %ok916, ptr @sub_slt_join_name)
  store i32 2147483647, ptr @sub_slt_join_cell
  %r917 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok917 = icmp eq i32 %r917, 20
  %m917 = load i32, ptr @sub_slt_join_cell
  %mok917 = icmp eq i32 %m917, 0
  %ok917 = and i1 %rok917, %mok917
  call void @check(i1 %ok917, ptr @sub_slt_join_name)
  store i32 2147483647, ptr @sub_slt_join_cell
  %r918 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok918 = icmp eq i32 %r918, 20
  %m918 = load i32, ptr @sub_slt_join_cell
  %mok918 = icmp eq i32 %m918, -2
  %ok918 = and i1 %rok918, %mok918
  call void @check(i1 %ok918, ptr @sub_slt_join_name)
  store i32 -2147483648, ptr @sub_slt_join_cell
  %r919 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok919 = icmp eq i32 %r919, 10
  %m919 = load i32, ptr @sub_slt_join_cell
  %mok919 = icmp eq i32 %m919, -2147483648
  %ok919 = and i1 %rok919, %mok919
  call void @check(i1 %ok919, ptr @sub_slt_join_name)
  store i32 -2147483648, ptr @sub_slt_join_cell
  %r920 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok920 = icmp eq i32 %r920, 10
  %m920 = load i32, ptr @sub_slt_join_cell
  %mok920 = icmp eq i32 %m920, 2147483646
  %ok920 = and i1 %rok920, %mok920
  call void @check(i1 %ok920, ptr @sub_slt_join_name)
  store i32 -2147483648, ptr @sub_slt_join_cell
  %r921 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok921 = icmp eq i32 %r921, 10
  %m921 = load i32, ptr @sub_slt_join_cell
  %mok921 = icmp eq i32 %m921, 2147483616
  %ok921 = and i1 %rok921, %mok921
  call void @check(i1 %ok921, ptr @sub_slt_join_name)
  store i32 -2147483648, ptr @sub_slt_join_cell
  %r922 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok922 = icmp eq i32 %r922, 10
  %m922 = load i32, ptr @sub_slt_join_cell
  %mok922 = icmp eq i32 %m922, 2147483136
  %ok922 = and i1 %rok922, %mok922
  call void @check(i1 %ok922, ptr @sub_slt_join_name)
  store i32 -2147483648, ptr @sub_slt_join_cell
  %r923 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok923 = icmp eq i32 %r923, 10
  %m923 = load i32, ptr @sub_slt_join_cell
  %mok923 = icmp eq i32 %m923, 1
  %ok923 = and i1 %rok923, %mok923
  call void @check(i1 %ok923, ptr @sub_slt_join_name)
  store i32 -2147483648, ptr @sub_slt_join_cell
  %r924 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok924 = icmp eq i32 %r924, 10
  %m924 = load i32, ptr @sub_slt_join_cell
  %mok924 = icmp eq i32 %m924, -1
  %ok924 = and i1 %rok924, %mok924
  call void @check(i1 %ok924, ptr @sub_slt_join_name)
  store i32 -2147483647, ptr @sub_slt_join_cell
  %r925 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok925 = icmp eq i32 %r925, 10
  %m925 = load i32, ptr @sub_slt_join_cell
  %mok925 = icmp eq i32 %m925, -2147483647
  %ok925 = and i1 %rok925, %mok925
  call void @check(i1 %ok925, ptr @sub_slt_join_name)
  store i32 -2147483647, ptr @sub_slt_join_cell
  %r926 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok926 = icmp eq i32 %r926, 10
  %m926 = load i32, ptr @sub_slt_join_cell
  %mok926 = icmp eq i32 %m926, 2147483647
  %ok926 = and i1 %rok926, %mok926
  call void @check(i1 %ok926, ptr @sub_slt_join_name)
  store i32 -2147483647, ptr @sub_slt_join_cell
  %r927 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok927 = icmp eq i32 %r927, 10
  %m927 = load i32, ptr @sub_slt_join_cell
  %mok927 = icmp eq i32 %m927, 2147483617
  %ok927 = and i1 %rok927, %mok927
  call void @check(i1 %ok927, ptr @sub_slt_join_name)
  store i32 -2147483647, ptr @sub_slt_join_cell
  %r928 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok928 = icmp eq i32 %r928, 10
  %m928 = load i32, ptr @sub_slt_join_cell
  %mok928 = icmp eq i32 %m928, 2147483137
  %ok928 = and i1 %rok928, %mok928
  call void @check(i1 %ok928, ptr @sub_slt_join_name)
  store i32 -2147483647, ptr @sub_slt_join_cell
  %r929 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok929 = icmp eq i32 %r929, 10
  %m929 = load i32, ptr @sub_slt_join_cell
  %mok929 = icmp eq i32 %m929, 2
  %ok929 = and i1 %rok929, %mok929
  call void @check(i1 %ok929, ptr @sub_slt_join_name)
  store i32 -2147483647, ptr @sub_slt_join_cell
  %r930 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok930 = icmp eq i32 %r930, 20
  %m930 = load i32, ptr @sub_slt_join_cell
  %mok930 = icmp eq i32 %m930, 0
  %ok930 = and i1 %rok930, %mok930
  call void @check(i1 %ok930, ptr @sub_slt_join_name)
  store i32 -1, ptr @sub_slt_join_cell
  %r931 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 0, i1 false)
  %rok931 = icmp eq i32 %r931, 10
  %m931 = load i32, ptr @sub_slt_join_cell
  %mok931 = icmp eq i32 %m931, -1
  %ok931 = and i1 %rok931, %mok931
  call void @check(i1 %ok931, ptr @sub_slt_join_name)
  store i32 -1, ptr @sub_slt_join_cell
  %r932 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2, i1 true)
  %rok932 = icmp eq i32 %r932, 10
  %m932 = load i32, ptr @sub_slt_join_cell
  %mok932 = icmp eq i32 %m932, -3
  %ok932 = and i1 %rok932, %mok932
  call void @check(i1 %ok932, ptr @sub_slt_join_name)
  store i32 -1, ptr @sub_slt_join_cell
  %r933 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 32, i1 false)
  %rok933 = icmp eq i32 %r933, 10
  %m933 = load i32, ptr @sub_slt_join_cell
  %mok933 = icmp eq i32 %m933, -33
  %ok933 = and i1 %rok933, %mok933
  call void @check(i1 %ok933, ptr @sub_slt_join_name)
  store i32 -1, ptr @sub_slt_join_cell
  %r934 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 512, i1 true)
  %rok934 = icmp eq i32 %r934, 10
  %m934 = load i32, ptr @sub_slt_join_cell
  %mok934 = icmp eq i32 %m934, -513
  %ok934 = and i1 %rok934, %mok934
  call void @check(i1 %ok934, ptr @sub_slt_join_name)
  store i32 -1, ptr @sub_slt_join_cell
  %r935 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 2147483647, i1 false)
  %rok935 = icmp eq i32 %r935, 10
  %m935 = load i32, ptr @sub_slt_join_cell
  %mok935 = icmp eq i32 %m935, -2147483648
  %ok935 = and i1 %rok935, %mok935
  call void @check(i1 %ok935, ptr @sub_slt_join_name)
  store i32 -1, ptr @sub_slt_join_cell
  %r936 = call i32 @sub_slt_join(ptr @sub_slt_join_cell, i32 -2147483647, i1 true)
  %rok936 = icmp eq i32 %r936, 20
  %m936 = load i32, ptr @sub_slt_join_cell
  %mok936 = icmp eq i32 %m936, 2147483646
  %ok936 = and i1 %rok936, %mok936
  call void @check(i1 %ok936, ptr @sub_slt_join_name)
  store i32 0, ptr @sub_slt_byte_cell
  %r937 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok937 = icmp eq i32 %r937, 20
  %m937 = load i32, ptr @sub_slt_byte_cell
  %mok937 = icmp eq i32 %m937, 0
  %ok937 = and i1 %rok937, %mok937
  call void @check(i1 %ok937, ptr @sub_slt_byte_name)
  store i32 0, ptr @sub_slt_byte_cell
  %r938 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok938 = icmp eq i32 %r938, 10
  %m938 = load i32, ptr @sub_slt_byte_cell
  %mok938 = icmp eq i32 %m938, -2
  %ok938 = and i1 %rok938, %mok938
  call void @check(i1 %ok938, ptr @sub_slt_byte_name)
  store i32 0, ptr @sub_slt_byte_cell
  %r939 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok939 = icmp eq i32 %r939, 10
  %m939 = load i32, ptr @sub_slt_byte_cell
  %mok939 = icmp eq i32 %m939, -32
  %ok939 = and i1 %rok939, %mok939
  call void @check(i1 %ok939, ptr @sub_slt_byte_name)
  store i32 0, ptr @sub_slt_byte_cell
  %r940 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok940 = icmp eq i32 %r940, 10
  %m940 = load i32, ptr @sub_slt_byte_cell
  %mok940 = icmp eq i32 %m940, -512
  %ok940 = and i1 %rok940, %mok940
  call void @check(i1 %ok940, ptr @sub_slt_byte_name)
  store i32 0, ptr @sub_slt_byte_cell
  %r941 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok941 = icmp eq i32 %r941, 10
  %m941 = load i32, ptr @sub_slt_byte_cell
  %mok941 = icmp eq i32 %m941, -2147483647
  %ok941 = and i1 %rok941, %mok941
  call void @check(i1 %ok941, ptr @sub_slt_byte_name)
  store i32 0, ptr @sub_slt_byte_cell
  %r942 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok942 = icmp eq i32 %r942, 20
  %m942 = load i32, ptr @sub_slt_byte_cell
  %mok942 = icmp eq i32 %m942, 2147483647
  %ok942 = and i1 %rok942, %mok942
  call void @check(i1 %ok942, ptr @sub_slt_byte_name)
  store i32 1, ptr @sub_slt_byte_cell
  %r943 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok943 = icmp eq i32 %r943, 20
  %m943 = load i32, ptr @sub_slt_byte_cell
  %mok943 = icmp eq i32 %m943, 1
  %ok943 = and i1 %rok943, %mok943
  call void @check(i1 %ok943, ptr @sub_slt_byte_name)
  store i32 1, ptr @sub_slt_byte_cell
  %r944 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok944 = icmp eq i32 %r944, 10
  %m944 = load i32, ptr @sub_slt_byte_cell
  %mok944 = icmp eq i32 %m944, -1
  %ok944 = and i1 %rok944, %mok944
  call void @check(i1 %ok944, ptr @sub_slt_byte_name)
  store i32 1, ptr @sub_slt_byte_cell
  %r945 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok945 = icmp eq i32 %r945, 10
  %m945 = load i32, ptr @sub_slt_byte_cell
  %mok945 = icmp eq i32 %m945, -31
  %ok945 = and i1 %rok945, %mok945
  call void @check(i1 %ok945, ptr @sub_slt_byte_name)
  store i32 1, ptr @sub_slt_byte_cell
  %r946 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok946 = icmp eq i32 %r946, 10
  %m946 = load i32, ptr @sub_slt_byte_cell
  %mok946 = icmp eq i32 %m946, -511
  %ok946 = and i1 %rok946, %mok946
  call void @check(i1 %ok946, ptr @sub_slt_byte_name)
  store i32 1, ptr @sub_slt_byte_cell
  %r947 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok947 = icmp eq i32 %r947, 10
  %m947 = load i32, ptr @sub_slt_byte_cell
  %mok947 = icmp eq i32 %m947, -2147483646
  %ok947 = and i1 %rok947, %mok947
  call void @check(i1 %ok947, ptr @sub_slt_byte_name)
  store i32 1, ptr @sub_slt_byte_cell
  %r948 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok948 = icmp eq i32 %r948, 20
  %m948 = load i32, ptr @sub_slt_byte_cell
  %mok948 = icmp eq i32 %m948, -2147483648
  %ok948 = and i1 %rok948, %mok948
  call void @check(i1 %ok948, ptr @sub_slt_byte_name)
  store i32 2, ptr @sub_slt_byte_cell
  %r949 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok949 = icmp eq i32 %r949, 20
  %m949 = load i32, ptr @sub_slt_byte_cell
  %mok949 = icmp eq i32 %m949, 2
  %ok949 = and i1 %rok949, %mok949
  call void @check(i1 %ok949, ptr @sub_slt_byte_name)
  store i32 2, ptr @sub_slt_byte_cell
  %r950 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok950 = icmp eq i32 %r950, 20
  %m950 = load i32, ptr @sub_slt_byte_cell
  %mok950 = icmp eq i32 %m950, 0
  %ok950 = and i1 %rok950, %mok950
  call void @check(i1 %ok950, ptr @sub_slt_byte_name)
  store i32 2, ptr @sub_slt_byte_cell
  %r951 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok951 = icmp eq i32 %r951, 10
  %m951 = load i32, ptr @sub_slt_byte_cell
  %mok951 = icmp eq i32 %m951, -30
  %ok951 = and i1 %rok951, %mok951
  call void @check(i1 %ok951, ptr @sub_slt_byte_name)
  store i32 2, ptr @sub_slt_byte_cell
  %r952 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok952 = icmp eq i32 %r952, 10
  %m952 = load i32, ptr @sub_slt_byte_cell
  %mok952 = icmp eq i32 %m952, -510
  %ok952 = and i1 %rok952, %mok952
  call void @check(i1 %ok952, ptr @sub_slt_byte_name)
  store i32 2, ptr @sub_slt_byte_cell
  %r953 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok953 = icmp eq i32 %r953, 10
  %m953 = load i32, ptr @sub_slt_byte_cell
  %mok953 = icmp eq i32 %m953, -2147483645
  %ok953 = and i1 %rok953, %mok953
  call void @check(i1 %ok953, ptr @sub_slt_byte_name)
  store i32 2, ptr @sub_slt_byte_cell
  %r954 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok954 = icmp eq i32 %r954, 20
  %m954 = load i32, ptr @sub_slt_byte_cell
  %mok954 = icmp eq i32 %m954, -2147483647
  %ok954 = and i1 %rok954, %mok954
  call void @check(i1 %ok954, ptr @sub_slt_byte_name)
  store i32 5, ptr @sub_slt_byte_cell
  %r955 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok955 = icmp eq i32 %r955, 20
  %m955 = load i32, ptr @sub_slt_byte_cell
  %mok955 = icmp eq i32 %m955, 5
  %ok955 = and i1 %rok955, %mok955
  call void @check(i1 %ok955, ptr @sub_slt_byte_name)
  store i32 5, ptr @sub_slt_byte_cell
  %r956 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok956 = icmp eq i32 %r956, 20
  %m956 = load i32, ptr @sub_slt_byte_cell
  %mok956 = icmp eq i32 %m956, 3
  %ok956 = and i1 %rok956, %mok956
  call void @check(i1 %ok956, ptr @sub_slt_byte_name)
  store i32 5, ptr @sub_slt_byte_cell
  %r957 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok957 = icmp eq i32 %r957, 10
  %m957 = load i32, ptr @sub_slt_byte_cell
  %mok957 = icmp eq i32 %m957, -27
  %ok957 = and i1 %rok957, %mok957
  call void @check(i1 %ok957, ptr @sub_slt_byte_name)
  store i32 5, ptr @sub_slt_byte_cell
  %r958 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok958 = icmp eq i32 %r958, 10
  %m958 = load i32, ptr @sub_slt_byte_cell
  %mok958 = icmp eq i32 %m958, -507
  %ok958 = and i1 %rok958, %mok958
  call void @check(i1 %ok958, ptr @sub_slt_byte_name)
  store i32 5, ptr @sub_slt_byte_cell
  %r959 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok959 = icmp eq i32 %r959, 10
  %m959 = load i32, ptr @sub_slt_byte_cell
  %mok959 = icmp eq i32 %m959, -2147483642
  %ok959 = and i1 %rok959, %mok959
  call void @check(i1 %ok959, ptr @sub_slt_byte_name)
  store i32 5, ptr @sub_slt_byte_cell
  %r960 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok960 = icmp eq i32 %r960, 20
  %m960 = load i32, ptr @sub_slt_byte_cell
  %mok960 = icmp eq i32 %m960, -2147483644
  %ok960 = and i1 %rok960, %mok960
  call void @check(i1 %ok960, ptr @sub_slt_byte_name)
  store i32 32, ptr @sub_slt_byte_cell
  %r961 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok961 = icmp eq i32 %r961, 20
  %m961 = load i32, ptr @sub_slt_byte_cell
  %mok961 = icmp eq i32 %m961, 32
  %ok961 = and i1 %rok961, %mok961
  call void @check(i1 %ok961, ptr @sub_slt_byte_name)
  store i32 32, ptr @sub_slt_byte_cell
  %r962 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok962 = icmp eq i32 %r962, 20
  %m962 = load i32, ptr @sub_slt_byte_cell
  %mok962 = icmp eq i32 %m962, 30
  %ok962 = and i1 %rok962, %mok962
  call void @check(i1 %ok962, ptr @sub_slt_byte_name)
  store i32 32, ptr @sub_slt_byte_cell
  %r963 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok963 = icmp eq i32 %r963, 20
  %m963 = load i32, ptr @sub_slt_byte_cell
  %mok963 = icmp eq i32 %m963, 0
  %ok963 = and i1 %rok963, %mok963
  call void @check(i1 %ok963, ptr @sub_slt_byte_name)
  store i32 32, ptr @sub_slt_byte_cell
  %r964 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok964 = icmp eq i32 %r964, 10
  %m964 = load i32, ptr @sub_slt_byte_cell
  %mok964 = icmp eq i32 %m964, -480
  %ok964 = and i1 %rok964, %mok964
  call void @check(i1 %ok964, ptr @sub_slt_byte_name)
  store i32 32, ptr @sub_slt_byte_cell
  %r965 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok965 = icmp eq i32 %r965, 10
  %m965 = load i32, ptr @sub_slt_byte_cell
  %mok965 = icmp eq i32 %m965, -2147483615
  %ok965 = and i1 %rok965, %mok965
  call void @check(i1 %ok965, ptr @sub_slt_byte_name)
  store i32 32, ptr @sub_slt_byte_cell
  %r966 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok966 = icmp eq i32 %r966, 20
  %m966 = load i32, ptr @sub_slt_byte_cell
  %mok966 = icmp eq i32 %m966, -2147483617
  %ok966 = and i1 %rok966, %mok966
  call void @check(i1 %ok966, ptr @sub_slt_byte_name)
  store i32 35, ptr @sub_slt_byte_cell
  %r967 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok967 = icmp eq i32 %r967, 20
  %m967 = load i32, ptr @sub_slt_byte_cell
  %mok967 = icmp eq i32 %m967, 35
  %ok967 = and i1 %rok967, %mok967
  call void @check(i1 %ok967, ptr @sub_slt_byte_name)
  store i32 35, ptr @sub_slt_byte_cell
  %r968 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok968 = icmp eq i32 %r968, 20
  %m968 = load i32, ptr @sub_slt_byte_cell
  %mok968 = icmp eq i32 %m968, 33
  %ok968 = and i1 %rok968, %mok968
  call void @check(i1 %ok968, ptr @sub_slt_byte_name)
  store i32 35, ptr @sub_slt_byte_cell
  %r969 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok969 = icmp eq i32 %r969, 20
  %m969 = load i32, ptr @sub_slt_byte_cell
  %mok969 = icmp eq i32 %m969, 3
  %ok969 = and i1 %rok969, %mok969
  call void @check(i1 %ok969, ptr @sub_slt_byte_name)
  store i32 35, ptr @sub_slt_byte_cell
  %r970 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok970 = icmp eq i32 %r970, 10
  %m970 = load i32, ptr @sub_slt_byte_cell
  %mok970 = icmp eq i32 %m970, -477
  %ok970 = and i1 %rok970, %mok970
  call void @check(i1 %ok970, ptr @sub_slt_byte_name)
  store i32 35, ptr @sub_slt_byte_cell
  %r971 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok971 = icmp eq i32 %r971, 10
  %m971 = load i32, ptr @sub_slt_byte_cell
  %mok971 = icmp eq i32 %m971, -2147483612
  %ok971 = and i1 %rok971, %mok971
  call void @check(i1 %ok971, ptr @sub_slt_byte_name)
  store i32 35, ptr @sub_slt_byte_cell
  %r972 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok972 = icmp eq i32 %r972, 20
  %m972 = load i32, ptr @sub_slt_byte_cell
  %mok972 = icmp eq i32 %m972, -2147483614
  %ok972 = and i1 %rok972, %mok972
  call void @check(i1 %ok972, ptr @sub_slt_byte_name)
  store i32 512, ptr @sub_slt_byte_cell
  %r973 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok973 = icmp eq i32 %r973, 20
  %m973 = load i32, ptr @sub_slt_byte_cell
  %mok973 = icmp eq i32 %m973, 512
  %ok973 = and i1 %rok973, %mok973
  call void @check(i1 %ok973, ptr @sub_slt_byte_name)
  store i32 512, ptr @sub_slt_byte_cell
  %r974 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok974 = icmp eq i32 %r974, 20
  %m974 = load i32, ptr @sub_slt_byte_cell
  %mok974 = icmp eq i32 %m974, 510
  %ok974 = and i1 %rok974, %mok974
  call void @check(i1 %ok974, ptr @sub_slt_byte_name)
  store i32 512, ptr @sub_slt_byte_cell
  %r975 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok975 = icmp eq i32 %r975, 20
  %m975 = load i32, ptr @sub_slt_byte_cell
  %mok975 = icmp eq i32 %m975, 480
  %ok975 = and i1 %rok975, %mok975
  call void @check(i1 %ok975, ptr @sub_slt_byte_name)
  store i32 512, ptr @sub_slt_byte_cell
  %r976 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok976 = icmp eq i32 %r976, 20
  %m976 = load i32, ptr @sub_slt_byte_cell
  %mok976 = icmp eq i32 %m976, 0
  %ok976 = and i1 %rok976, %mok976
  call void @check(i1 %ok976, ptr @sub_slt_byte_name)
  store i32 512, ptr @sub_slt_byte_cell
  %r977 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok977 = icmp eq i32 %r977, 10
  %m977 = load i32, ptr @sub_slt_byte_cell
  %mok977 = icmp eq i32 %m977, -2147483135
  %ok977 = and i1 %rok977, %mok977
  call void @check(i1 %ok977, ptr @sub_slt_byte_name)
  store i32 512, ptr @sub_slt_byte_cell
  %r978 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok978 = icmp eq i32 %r978, 20
  %m978 = load i32, ptr @sub_slt_byte_cell
  %mok978 = icmp eq i32 %m978, -2147483137
  %ok978 = and i1 %rok978, %mok978
  call void @check(i1 %ok978, ptr @sub_slt_byte_name)
  store i32 65536, ptr @sub_slt_byte_cell
  %r979 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok979 = icmp eq i32 %r979, 20
  %m979 = load i32, ptr @sub_slt_byte_cell
  %mok979 = icmp eq i32 %m979, 65536
  %ok979 = and i1 %rok979, %mok979
  call void @check(i1 %ok979, ptr @sub_slt_byte_name)
  store i32 65536, ptr @sub_slt_byte_cell
  %r980 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok980 = icmp eq i32 %r980, 20
  %m980 = load i32, ptr @sub_slt_byte_cell
  %mok980 = icmp eq i32 %m980, 65534
  %ok980 = and i1 %rok980, %mok980
  call void @check(i1 %ok980, ptr @sub_slt_byte_name)
  store i32 65536, ptr @sub_slt_byte_cell
  %r981 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok981 = icmp eq i32 %r981, 20
  %m981 = load i32, ptr @sub_slt_byte_cell
  %mok981 = icmp eq i32 %m981, 65504
  %ok981 = and i1 %rok981, %mok981
  call void @check(i1 %ok981, ptr @sub_slt_byte_name)
  store i32 65536, ptr @sub_slt_byte_cell
  %r982 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok982 = icmp eq i32 %r982, 20
  %m982 = load i32, ptr @sub_slt_byte_cell
  %mok982 = icmp eq i32 %m982, 65024
  %ok982 = and i1 %rok982, %mok982
  call void @check(i1 %ok982, ptr @sub_slt_byte_name)
  store i32 65536, ptr @sub_slt_byte_cell
  %r983 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok983 = icmp eq i32 %r983, 10
  %m983 = load i32, ptr @sub_slt_byte_cell
  %mok983 = icmp eq i32 %m983, -2147418111
  %ok983 = and i1 %rok983, %mok983
  call void @check(i1 %ok983, ptr @sub_slt_byte_name)
  store i32 65536, ptr @sub_slt_byte_cell
  %r984 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok984 = icmp eq i32 %r984, 20
  %m984 = load i32, ptr @sub_slt_byte_cell
  %mok984 = icmp eq i32 %m984, -2147418113
  %ok984 = and i1 %rok984, %mok984
  call void @check(i1 %ok984, ptr @sub_slt_byte_name)
  store i32 2147483647, ptr @sub_slt_byte_cell
  %r985 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok985 = icmp eq i32 %r985, 20
  %m985 = load i32, ptr @sub_slt_byte_cell
  %mok985 = icmp eq i32 %m985, 2147483647
  %ok985 = and i1 %rok985, %mok985
  call void @check(i1 %ok985, ptr @sub_slt_byte_name)
  store i32 2147483647, ptr @sub_slt_byte_cell
  %r986 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok986 = icmp eq i32 %r986, 20
  %m986 = load i32, ptr @sub_slt_byte_cell
  %mok986 = icmp eq i32 %m986, 2147483645
  %ok986 = and i1 %rok986, %mok986
  call void @check(i1 %ok986, ptr @sub_slt_byte_name)
  store i32 2147483647, ptr @sub_slt_byte_cell
  %r987 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok987 = icmp eq i32 %r987, 20
  %m987 = load i32, ptr @sub_slt_byte_cell
  %mok987 = icmp eq i32 %m987, 2147483615
  %ok987 = and i1 %rok987, %mok987
  call void @check(i1 %ok987, ptr @sub_slt_byte_name)
  store i32 2147483647, ptr @sub_slt_byte_cell
  %r988 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok988 = icmp eq i32 %r988, 20
  %m988 = load i32, ptr @sub_slt_byte_cell
  %mok988 = icmp eq i32 %m988, 2147483135
  %ok988 = and i1 %rok988, %mok988
  call void @check(i1 %ok988, ptr @sub_slt_byte_name)
  store i32 2147483647, ptr @sub_slt_byte_cell
  %r989 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok989 = icmp eq i32 %r989, 20
  %m989 = load i32, ptr @sub_slt_byte_cell
  %mok989 = icmp eq i32 %m989, 0
  %ok989 = and i1 %rok989, %mok989
  call void @check(i1 %ok989, ptr @sub_slt_byte_name)
  store i32 2147483647, ptr @sub_slt_byte_cell
  %r990 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok990 = icmp eq i32 %r990, 20
  %m990 = load i32, ptr @sub_slt_byte_cell
  %mok990 = icmp eq i32 %m990, -2
  %ok990 = and i1 %rok990, %mok990
  call void @check(i1 %ok990, ptr @sub_slt_byte_name)
  store i32 -2147483648, ptr @sub_slt_byte_cell
  %r991 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok991 = icmp eq i32 %r991, 10
  %m991 = load i32, ptr @sub_slt_byte_cell
  %mok991 = icmp eq i32 %m991, -2147483648
  %ok991 = and i1 %rok991, %mok991
  call void @check(i1 %ok991, ptr @sub_slt_byte_name)
  store i32 -2147483648, ptr @sub_slt_byte_cell
  %r992 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok992 = icmp eq i32 %r992, 10
  %m992 = load i32, ptr @sub_slt_byte_cell
  %mok992 = icmp eq i32 %m992, 2147483646
  %ok992 = and i1 %rok992, %mok992
  call void @check(i1 %ok992, ptr @sub_slt_byte_name)
  store i32 -2147483648, ptr @sub_slt_byte_cell
  %r993 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok993 = icmp eq i32 %r993, 10
  %m993 = load i32, ptr @sub_slt_byte_cell
  %mok993 = icmp eq i32 %m993, 2147483616
  %ok993 = and i1 %rok993, %mok993
  call void @check(i1 %ok993, ptr @sub_slt_byte_name)
  store i32 -2147483648, ptr @sub_slt_byte_cell
  %r994 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok994 = icmp eq i32 %r994, 10
  %m994 = load i32, ptr @sub_slt_byte_cell
  %mok994 = icmp eq i32 %m994, 2147483136
  %ok994 = and i1 %rok994, %mok994
  call void @check(i1 %ok994, ptr @sub_slt_byte_name)
  store i32 -2147483648, ptr @sub_slt_byte_cell
  %r995 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok995 = icmp eq i32 %r995, 10
  %m995 = load i32, ptr @sub_slt_byte_cell
  %mok995 = icmp eq i32 %m995, 1
  %ok995 = and i1 %rok995, %mok995
  call void @check(i1 %ok995, ptr @sub_slt_byte_name)
  store i32 -2147483648, ptr @sub_slt_byte_cell
  %r996 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok996 = icmp eq i32 %r996, 10
  %m996 = load i32, ptr @sub_slt_byte_cell
  %mok996 = icmp eq i32 %m996, -1
  %ok996 = and i1 %rok996, %mok996
  call void @check(i1 %ok996, ptr @sub_slt_byte_name)
  store i32 -2147483647, ptr @sub_slt_byte_cell
  %r997 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok997 = icmp eq i32 %r997, 10
  %m997 = load i32, ptr @sub_slt_byte_cell
  %mok997 = icmp eq i32 %m997, -2147483647
  %ok997 = and i1 %rok997, %mok997
  call void @check(i1 %ok997, ptr @sub_slt_byte_name)
  store i32 -2147483647, ptr @sub_slt_byte_cell
  %r998 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok998 = icmp eq i32 %r998, 10
  %m998 = load i32, ptr @sub_slt_byte_cell
  %mok998 = icmp eq i32 %m998, 2147483647
  %ok998 = and i1 %rok998, %mok998
  call void @check(i1 %ok998, ptr @sub_slt_byte_name)
  store i32 -2147483647, ptr @sub_slt_byte_cell
  %r999 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok999 = icmp eq i32 %r999, 10
  %m999 = load i32, ptr @sub_slt_byte_cell
  %mok999 = icmp eq i32 %m999, 2147483617
  %ok999 = and i1 %rok999, %mok999
  call void @check(i1 %ok999, ptr @sub_slt_byte_name)
  store i32 -2147483647, ptr @sub_slt_byte_cell
  %r1000 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok1000 = icmp eq i32 %r1000, 10
  %m1000 = load i32, ptr @sub_slt_byte_cell
  %mok1000 = icmp eq i32 %m1000, 2147483137
  %ok1000 = and i1 %rok1000, %mok1000
  call void @check(i1 %ok1000, ptr @sub_slt_byte_name)
  store i32 -2147483647, ptr @sub_slt_byte_cell
  %r1001 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok1001 = icmp eq i32 %r1001, 10
  %m1001 = load i32, ptr @sub_slt_byte_cell
  %mok1001 = icmp eq i32 %m1001, 2
  %ok1001 = and i1 %rok1001, %mok1001
  call void @check(i1 %ok1001, ptr @sub_slt_byte_name)
  store i32 -2147483647, ptr @sub_slt_byte_cell
  %r1002 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok1002 = icmp eq i32 %r1002, 20
  %m1002 = load i32, ptr @sub_slt_byte_cell
  %mok1002 = icmp eq i32 %m1002, 0
  %ok1002 = and i1 %rok1002, %mok1002
  call void @check(i1 %ok1002, ptr @sub_slt_byte_name)
  store i32 -1, ptr @sub_slt_byte_cell
  %r1003 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 0, i1 false)
  %rok1003 = icmp eq i32 %r1003, 10
  %m1003 = load i32, ptr @sub_slt_byte_cell
  %mok1003 = icmp eq i32 %m1003, -1
  %ok1003 = and i1 %rok1003, %mok1003
  call void @check(i1 %ok1003, ptr @sub_slt_byte_name)
  store i32 -1, ptr @sub_slt_byte_cell
  %r1004 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2, i1 true)
  %rok1004 = icmp eq i32 %r1004, 10
  %m1004 = load i32, ptr @sub_slt_byte_cell
  %mok1004 = icmp eq i32 %m1004, -3
  %ok1004 = and i1 %rok1004, %mok1004
  call void @check(i1 %ok1004, ptr @sub_slt_byte_name)
  store i32 -1, ptr @sub_slt_byte_cell
  %r1005 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 32, i1 false)
  %rok1005 = icmp eq i32 %r1005, 10
  %m1005 = load i32, ptr @sub_slt_byte_cell
  %mok1005 = icmp eq i32 %m1005, -33
  %ok1005 = and i1 %rok1005, %mok1005
  call void @check(i1 %ok1005, ptr @sub_slt_byte_name)
  store i32 -1, ptr @sub_slt_byte_cell
  %r1006 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 512, i1 true)
  %rok1006 = icmp eq i32 %r1006, 10
  %m1006 = load i32, ptr @sub_slt_byte_cell
  %mok1006 = icmp eq i32 %m1006, -513
  %ok1006 = and i1 %rok1006, %mok1006
  call void @check(i1 %ok1006, ptr @sub_slt_byte_name)
  store i32 -1, ptr @sub_slt_byte_cell
  %r1007 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 2147483647, i1 false)
  %rok1007 = icmp eq i32 %r1007, 10
  %m1007 = load i32, ptr @sub_slt_byte_cell
  %mok1007 = icmp eq i32 %m1007, -2147483648
  %ok1007 = and i1 %rok1007, %mok1007
  call void @check(i1 %ok1007, ptr @sub_slt_byte_name)
  store i32 -1, ptr @sub_slt_byte_cell
  %r1008 = call i32 @sub_slt_byte(ptr @sub_slt_byte_cell, i32 -2147483647, i1 true)
  %rok1008 = icmp eq i32 %r1008, 20
  %m1008 = load i32, ptr @sub_slt_byte_cell
  %mok1008 = icmp eq i32 %m1008, 2147483646
  %ok1008 = and i1 %rok1008, %mok1008
  call void @check(i1 %ok1008, ptr @sub_slt_byte_name)
  store i8 0, ptr @sub_sgt_call_cell
  %r1009 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1009 = icmp eq i32 %r1009, 20
  %m1009 = load i8, ptr @sub_sgt_call_cell
  %mok1009 = icmp eq i8 %m1009, 0
  %ok1009 = and i1 %rok1009, %mok1009
  call void @check(i1 %ok1009, ptr @sub_sgt_call_name)
  store i8 0, ptr @sub_sgt_call_cell
  %r1010 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1010 = icmp eq i32 %r1010, 20
  %m1010 = load i8, ptr @sub_sgt_call_cell
  %mok1010 = icmp eq i8 %m1010, -2
  %ok1010 = and i1 %rok1010, %mok1010
  call void @check(i1 %ok1010, ptr @sub_sgt_call_name)
  store i8 0, ptr @sub_sgt_call_cell
  %r1011 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1011 = icmp eq i32 %r1011, 20
  %m1011 = load i8, ptr @sub_sgt_call_cell
  %mok1011 = icmp eq i8 %m1011, -16
  %ok1011 = and i1 %rok1011, %mok1011
  call void @check(i1 %ok1011, ptr @sub_sgt_call_name)
  store i8 0, ptr @sub_sgt_call_cell
  %r1012 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1012 = icmp eq i32 %r1012, 20
  %m1012 = load i8, ptr @sub_sgt_call_cell
  %mok1012 = icmp eq i8 %m1012, -35
  %ok1012 = and i1 %rok1012, %mok1012
  call void @check(i1 %ok1012, ptr @sub_sgt_call_name)
  store i8 0, ptr @sub_sgt_call_cell
  %r1013 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1013 = icmp eq i32 %r1013, 10
  %m1013 = load i8, ptr @sub_sgt_call_cell
  %mok1013 = icmp eq i8 %m1013, -128
  %ok1013 = and i1 %rok1013, %mok1013
  call void @check(i1 %ok1013, ptr @sub_sgt_call_name)
  store i8 0, ptr @sub_sgt_call_cell
  %r1014 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1014 = icmp eq i32 %r1014, 10
  %m1014 = load i8, ptr @sub_sgt_call_cell
  %mok1014 = icmp eq i8 %m1014, 1
  %ok1014 = and i1 %rok1014, %mok1014
  call void @check(i1 %ok1014, ptr @sub_sgt_call_name)
  store i8 1, ptr @sub_sgt_call_cell
  %r1015 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1015 = icmp eq i32 %r1015, 10
  %m1015 = load i8, ptr @sub_sgt_call_cell
  %mok1015 = icmp eq i8 %m1015, 1
  %ok1015 = and i1 %rok1015, %mok1015
  call void @check(i1 %ok1015, ptr @sub_sgt_call_name)
  store i8 1, ptr @sub_sgt_call_cell
  %r1016 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1016 = icmp eq i32 %r1016, 20
  %m1016 = load i8, ptr @sub_sgt_call_cell
  %mok1016 = icmp eq i8 %m1016, -1
  %ok1016 = and i1 %rok1016, %mok1016
  call void @check(i1 %ok1016, ptr @sub_sgt_call_name)
  store i8 1, ptr @sub_sgt_call_cell
  %r1017 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1017 = icmp eq i32 %r1017, 20
  %m1017 = load i8, ptr @sub_sgt_call_cell
  %mok1017 = icmp eq i8 %m1017, -15
  %ok1017 = and i1 %rok1017, %mok1017
  call void @check(i1 %ok1017, ptr @sub_sgt_call_name)
  store i8 1, ptr @sub_sgt_call_cell
  %r1018 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1018 = icmp eq i32 %r1018, 20
  %m1018 = load i8, ptr @sub_sgt_call_cell
  %mok1018 = icmp eq i8 %m1018, -34
  %ok1018 = and i1 %rok1018, %mok1018
  call void @check(i1 %ok1018, ptr @sub_sgt_call_name)
  store i8 1, ptr @sub_sgt_call_cell
  %r1019 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1019 = icmp eq i32 %r1019, 10
  %m1019 = load i8, ptr @sub_sgt_call_cell
  %mok1019 = icmp eq i8 %m1019, -127
  %ok1019 = and i1 %rok1019, %mok1019
  call void @check(i1 %ok1019, ptr @sub_sgt_call_name)
  store i8 1, ptr @sub_sgt_call_cell
  %r1020 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1020 = icmp eq i32 %r1020, 10
  %m1020 = load i8, ptr @sub_sgt_call_cell
  %mok1020 = icmp eq i8 %m1020, 2
  %ok1020 = and i1 %rok1020, %mok1020
  call void @check(i1 %ok1020, ptr @sub_sgt_call_name)
  store i8 2, ptr @sub_sgt_call_cell
  %r1021 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1021 = icmp eq i32 %r1021, 10
  %m1021 = load i8, ptr @sub_sgt_call_cell
  %mok1021 = icmp eq i8 %m1021, 2
  %ok1021 = and i1 %rok1021, %mok1021
  call void @check(i1 %ok1021, ptr @sub_sgt_call_name)
  store i8 2, ptr @sub_sgt_call_cell
  %r1022 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1022 = icmp eq i32 %r1022, 20
  %m1022 = load i8, ptr @sub_sgt_call_cell
  %mok1022 = icmp eq i8 %m1022, 0
  %ok1022 = and i1 %rok1022, %mok1022
  call void @check(i1 %ok1022, ptr @sub_sgt_call_name)
  store i8 2, ptr @sub_sgt_call_cell
  %r1023 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1023 = icmp eq i32 %r1023, 20
  %m1023 = load i8, ptr @sub_sgt_call_cell
  %mok1023 = icmp eq i8 %m1023, -14
  %ok1023 = and i1 %rok1023, %mok1023
  call void @check(i1 %ok1023, ptr @sub_sgt_call_name)
  store i8 2, ptr @sub_sgt_call_cell
  %r1024 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1024 = icmp eq i32 %r1024, 20
  %m1024 = load i8, ptr @sub_sgt_call_cell
  %mok1024 = icmp eq i8 %m1024, -33
  %ok1024 = and i1 %rok1024, %mok1024
  call void @check(i1 %ok1024, ptr @sub_sgt_call_name)
  store i8 2, ptr @sub_sgt_call_cell
  %r1025 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1025 = icmp eq i32 %r1025, 10
  %m1025 = load i8, ptr @sub_sgt_call_cell
  %mok1025 = icmp eq i8 %m1025, -126
  %ok1025 = and i1 %rok1025, %mok1025
  call void @check(i1 %ok1025, ptr @sub_sgt_call_name)
  store i8 2, ptr @sub_sgt_call_cell
  %r1026 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1026 = icmp eq i32 %r1026, 10
  %m1026 = load i8, ptr @sub_sgt_call_cell
  %mok1026 = icmp eq i8 %m1026, 3
  %ok1026 = and i1 %rok1026, %mok1026
  call void @check(i1 %ok1026, ptr @sub_sgt_call_name)
  store i8 5, ptr @sub_sgt_call_cell
  %r1027 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1027 = icmp eq i32 %r1027, 10
  %m1027 = load i8, ptr @sub_sgt_call_cell
  %mok1027 = icmp eq i8 %m1027, 5
  %ok1027 = and i1 %rok1027, %mok1027
  call void @check(i1 %ok1027, ptr @sub_sgt_call_name)
  store i8 5, ptr @sub_sgt_call_cell
  %r1028 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1028 = icmp eq i32 %r1028, 10
  %m1028 = load i8, ptr @sub_sgt_call_cell
  %mok1028 = icmp eq i8 %m1028, 3
  %ok1028 = and i1 %rok1028, %mok1028
  call void @check(i1 %ok1028, ptr @sub_sgt_call_name)
  store i8 5, ptr @sub_sgt_call_cell
  %r1029 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1029 = icmp eq i32 %r1029, 20
  %m1029 = load i8, ptr @sub_sgt_call_cell
  %mok1029 = icmp eq i8 %m1029, -11
  %ok1029 = and i1 %rok1029, %mok1029
  call void @check(i1 %ok1029, ptr @sub_sgt_call_name)
  store i8 5, ptr @sub_sgt_call_cell
  %r1030 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1030 = icmp eq i32 %r1030, 20
  %m1030 = load i8, ptr @sub_sgt_call_cell
  %mok1030 = icmp eq i8 %m1030, -30
  %ok1030 = and i1 %rok1030, %mok1030
  call void @check(i1 %ok1030, ptr @sub_sgt_call_name)
  store i8 5, ptr @sub_sgt_call_cell
  %r1031 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1031 = icmp eq i32 %r1031, 10
  %m1031 = load i8, ptr @sub_sgt_call_cell
  %mok1031 = icmp eq i8 %m1031, -123
  %ok1031 = and i1 %rok1031, %mok1031
  call void @check(i1 %ok1031, ptr @sub_sgt_call_name)
  store i8 5, ptr @sub_sgt_call_cell
  %r1032 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1032 = icmp eq i32 %r1032, 10
  %m1032 = load i8, ptr @sub_sgt_call_cell
  %mok1032 = icmp eq i8 %m1032, 6
  %ok1032 = and i1 %rok1032, %mok1032
  call void @check(i1 %ok1032, ptr @sub_sgt_call_name)
  store i8 16, ptr @sub_sgt_call_cell
  %r1033 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1033 = icmp eq i32 %r1033, 10
  %m1033 = load i8, ptr @sub_sgt_call_cell
  %mok1033 = icmp eq i8 %m1033, 16
  %ok1033 = and i1 %rok1033, %mok1033
  call void @check(i1 %ok1033, ptr @sub_sgt_call_name)
  store i8 16, ptr @sub_sgt_call_cell
  %r1034 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1034 = icmp eq i32 %r1034, 10
  %m1034 = load i8, ptr @sub_sgt_call_cell
  %mok1034 = icmp eq i8 %m1034, 14
  %ok1034 = and i1 %rok1034, %mok1034
  call void @check(i1 %ok1034, ptr @sub_sgt_call_name)
  store i8 16, ptr @sub_sgt_call_cell
  %r1035 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1035 = icmp eq i32 %r1035, 20
  %m1035 = load i8, ptr @sub_sgt_call_cell
  %mok1035 = icmp eq i8 %m1035, 0
  %ok1035 = and i1 %rok1035, %mok1035
  call void @check(i1 %ok1035, ptr @sub_sgt_call_name)
  store i8 16, ptr @sub_sgt_call_cell
  %r1036 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1036 = icmp eq i32 %r1036, 20
  %m1036 = load i8, ptr @sub_sgt_call_cell
  %mok1036 = icmp eq i8 %m1036, -19
  %ok1036 = and i1 %rok1036, %mok1036
  call void @check(i1 %ok1036, ptr @sub_sgt_call_name)
  store i8 16, ptr @sub_sgt_call_cell
  %r1037 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1037 = icmp eq i32 %r1037, 10
  %m1037 = load i8, ptr @sub_sgt_call_cell
  %mok1037 = icmp eq i8 %m1037, -112
  %ok1037 = and i1 %rok1037, %mok1037
  call void @check(i1 %ok1037, ptr @sub_sgt_call_name)
  store i8 16, ptr @sub_sgt_call_cell
  %r1038 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1038 = icmp eq i32 %r1038, 10
  %m1038 = load i8, ptr @sub_sgt_call_cell
  %mok1038 = icmp eq i8 %m1038, 17
  %ok1038 = and i1 %rok1038, %mok1038
  call void @check(i1 %ok1038, ptr @sub_sgt_call_name)
  store i8 32, ptr @sub_sgt_call_cell
  %r1039 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1039 = icmp eq i32 %r1039, 10
  %m1039 = load i8, ptr @sub_sgt_call_cell
  %mok1039 = icmp eq i8 %m1039, 32
  %ok1039 = and i1 %rok1039, %mok1039
  call void @check(i1 %ok1039, ptr @sub_sgt_call_name)
  store i8 32, ptr @sub_sgt_call_cell
  %r1040 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1040 = icmp eq i32 %r1040, 10
  %m1040 = load i8, ptr @sub_sgt_call_cell
  %mok1040 = icmp eq i8 %m1040, 30
  %ok1040 = and i1 %rok1040, %mok1040
  call void @check(i1 %ok1040, ptr @sub_sgt_call_name)
  store i8 32, ptr @sub_sgt_call_cell
  %r1041 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1041 = icmp eq i32 %r1041, 10
  %m1041 = load i8, ptr @sub_sgt_call_cell
  %mok1041 = icmp eq i8 %m1041, 16
  %ok1041 = and i1 %rok1041, %mok1041
  call void @check(i1 %ok1041, ptr @sub_sgt_call_name)
  store i8 32, ptr @sub_sgt_call_cell
  %r1042 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1042 = icmp eq i32 %r1042, 20
  %m1042 = load i8, ptr @sub_sgt_call_cell
  %mok1042 = icmp eq i8 %m1042, -3
  %ok1042 = and i1 %rok1042, %mok1042
  call void @check(i1 %ok1042, ptr @sub_sgt_call_name)
  store i8 32, ptr @sub_sgt_call_cell
  %r1043 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1043 = icmp eq i32 %r1043, 10
  %m1043 = load i8, ptr @sub_sgt_call_cell
  %mok1043 = icmp eq i8 %m1043, -96
  %ok1043 = and i1 %rok1043, %mok1043
  call void @check(i1 %ok1043, ptr @sub_sgt_call_name)
  store i8 32, ptr @sub_sgt_call_cell
  %r1044 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1044 = icmp eq i32 %r1044, 10
  %m1044 = load i8, ptr @sub_sgt_call_cell
  %mok1044 = icmp eq i8 %m1044, 33
  %ok1044 = and i1 %rok1044, %mok1044
  call void @check(i1 %ok1044, ptr @sub_sgt_call_name)
  store i8 35, ptr @sub_sgt_call_cell
  %r1045 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1045 = icmp eq i32 %r1045, 10
  %m1045 = load i8, ptr @sub_sgt_call_cell
  %mok1045 = icmp eq i8 %m1045, 35
  %ok1045 = and i1 %rok1045, %mok1045
  call void @check(i1 %ok1045, ptr @sub_sgt_call_name)
  store i8 35, ptr @sub_sgt_call_cell
  %r1046 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1046 = icmp eq i32 %r1046, 10
  %m1046 = load i8, ptr @sub_sgt_call_cell
  %mok1046 = icmp eq i8 %m1046, 33
  %ok1046 = and i1 %rok1046, %mok1046
  call void @check(i1 %ok1046, ptr @sub_sgt_call_name)
  store i8 35, ptr @sub_sgt_call_cell
  %r1047 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1047 = icmp eq i32 %r1047, 10
  %m1047 = load i8, ptr @sub_sgt_call_cell
  %mok1047 = icmp eq i8 %m1047, 19
  %ok1047 = and i1 %rok1047, %mok1047
  call void @check(i1 %ok1047, ptr @sub_sgt_call_name)
  store i8 35, ptr @sub_sgt_call_cell
  %r1048 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1048 = icmp eq i32 %r1048, 20
  %m1048 = load i8, ptr @sub_sgt_call_cell
  %mok1048 = icmp eq i8 %m1048, 0
  %ok1048 = and i1 %rok1048, %mok1048
  call void @check(i1 %ok1048, ptr @sub_sgt_call_name)
  store i8 35, ptr @sub_sgt_call_cell
  %r1049 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1049 = icmp eq i32 %r1049, 10
  %m1049 = load i8, ptr @sub_sgt_call_cell
  %mok1049 = icmp eq i8 %m1049, -93
  %ok1049 = and i1 %rok1049, %mok1049
  call void @check(i1 %ok1049, ptr @sub_sgt_call_name)
  store i8 35, ptr @sub_sgt_call_cell
  %r1050 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1050 = icmp eq i32 %r1050, 10
  %m1050 = load i8, ptr @sub_sgt_call_cell
  %mok1050 = icmp eq i8 %m1050, 36
  %ok1050 = and i1 %rok1050, %mok1050
  call void @check(i1 %ok1050, ptr @sub_sgt_call_name)
  store i8 127, ptr @sub_sgt_call_cell
  %r1051 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1051 = icmp eq i32 %r1051, 10
  %m1051 = load i8, ptr @sub_sgt_call_cell
  %mok1051 = icmp eq i8 %m1051, 127
  %ok1051 = and i1 %rok1051, %mok1051
  call void @check(i1 %ok1051, ptr @sub_sgt_call_name)
  store i8 127, ptr @sub_sgt_call_cell
  %r1052 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1052 = icmp eq i32 %r1052, 10
  %m1052 = load i8, ptr @sub_sgt_call_cell
  %mok1052 = icmp eq i8 %m1052, 125
  %ok1052 = and i1 %rok1052, %mok1052
  call void @check(i1 %ok1052, ptr @sub_sgt_call_name)
  store i8 127, ptr @sub_sgt_call_cell
  %r1053 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1053 = icmp eq i32 %r1053, 10
  %m1053 = load i8, ptr @sub_sgt_call_cell
  %mok1053 = icmp eq i8 %m1053, 111
  %ok1053 = and i1 %rok1053, %mok1053
  call void @check(i1 %ok1053, ptr @sub_sgt_call_name)
  store i8 127, ptr @sub_sgt_call_cell
  %r1054 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1054 = icmp eq i32 %r1054, 10
  %m1054 = load i8, ptr @sub_sgt_call_cell
  %mok1054 = icmp eq i8 %m1054, 92
  %ok1054 = and i1 %rok1054, %mok1054
  call void @check(i1 %ok1054, ptr @sub_sgt_call_name)
  store i8 127, ptr @sub_sgt_call_cell
  %r1055 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1055 = icmp eq i32 %r1055, 10
  %m1055 = load i8, ptr @sub_sgt_call_cell
  %mok1055 = icmp eq i8 %m1055, -1
  %ok1055 = and i1 %rok1055, %mok1055
  call void @check(i1 %ok1055, ptr @sub_sgt_call_name)
  store i8 127, ptr @sub_sgt_call_cell
  %r1056 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1056 = icmp eq i32 %r1056, 10
  %m1056 = load i8, ptr @sub_sgt_call_cell
  %mok1056 = icmp eq i8 %m1056, -128
  %ok1056 = and i1 %rok1056, %mok1056
  call void @check(i1 %ok1056, ptr @sub_sgt_call_name)
  store i8 -128, ptr @sub_sgt_call_cell
  %r1057 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1057 = icmp eq i32 %r1057, 20
  %m1057 = load i8, ptr @sub_sgt_call_cell
  %mok1057 = icmp eq i8 %m1057, -128
  %ok1057 = and i1 %rok1057, %mok1057
  call void @check(i1 %ok1057, ptr @sub_sgt_call_name)
  store i8 -128, ptr @sub_sgt_call_cell
  %r1058 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1058 = icmp eq i32 %r1058, 20
  %m1058 = load i8, ptr @sub_sgt_call_cell
  %mok1058 = icmp eq i8 %m1058, 126
  %ok1058 = and i1 %rok1058, %mok1058
  call void @check(i1 %ok1058, ptr @sub_sgt_call_name)
  store i8 -128, ptr @sub_sgt_call_cell
  %r1059 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1059 = icmp eq i32 %r1059, 20
  %m1059 = load i8, ptr @sub_sgt_call_cell
  %mok1059 = icmp eq i8 %m1059, 112
  %ok1059 = and i1 %rok1059, %mok1059
  call void @check(i1 %ok1059, ptr @sub_sgt_call_name)
  store i8 -128, ptr @sub_sgt_call_cell
  %r1060 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1060 = icmp eq i32 %r1060, 20
  %m1060 = load i8, ptr @sub_sgt_call_cell
  %mok1060 = icmp eq i8 %m1060, 93
  %ok1060 = and i1 %rok1060, %mok1060
  call void @check(i1 %ok1060, ptr @sub_sgt_call_name)
  store i8 -128, ptr @sub_sgt_call_cell
  %r1061 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1061 = icmp eq i32 %r1061, 20
  %m1061 = load i8, ptr @sub_sgt_call_cell
  %mok1061 = icmp eq i8 %m1061, 0
  %ok1061 = and i1 %rok1061, %mok1061
  call void @check(i1 %ok1061, ptr @sub_sgt_call_name)
  store i8 -128, ptr @sub_sgt_call_cell
  %r1062 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1062 = icmp eq i32 %r1062, 20
  %m1062 = load i8, ptr @sub_sgt_call_cell
  %mok1062 = icmp eq i8 %m1062, -127
  %ok1062 = and i1 %rok1062, %mok1062
  call void @check(i1 %ok1062, ptr @sub_sgt_call_name)
  store i8 -127, ptr @sub_sgt_call_cell
  %r1063 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1063 = icmp eq i32 %r1063, 20
  %m1063 = load i8, ptr @sub_sgt_call_cell
  %mok1063 = icmp eq i8 %m1063, -127
  %ok1063 = and i1 %rok1063, %mok1063
  call void @check(i1 %ok1063, ptr @sub_sgt_call_name)
  store i8 -127, ptr @sub_sgt_call_cell
  %r1064 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1064 = icmp eq i32 %r1064, 20
  %m1064 = load i8, ptr @sub_sgt_call_cell
  %mok1064 = icmp eq i8 %m1064, 127
  %ok1064 = and i1 %rok1064, %mok1064
  call void @check(i1 %ok1064, ptr @sub_sgt_call_name)
  store i8 -127, ptr @sub_sgt_call_cell
  %r1065 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1065 = icmp eq i32 %r1065, 20
  %m1065 = load i8, ptr @sub_sgt_call_cell
  %mok1065 = icmp eq i8 %m1065, 113
  %ok1065 = and i1 %rok1065, %mok1065
  call void @check(i1 %ok1065, ptr @sub_sgt_call_name)
  store i8 -127, ptr @sub_sgt_call_cell
  %r1066 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1066 = icmp eq i32 %r1066, 20
  %m1066 = load i8, ptr @sub_sgt_call_cell
  %mok1066 = icmp eq i8 %m1066, 94
  %ok1066 = and i1 %rok1066, %mok1066
  call void @check(i1 %ok1066, ptr @sub_sgt_call_name)
  store i8 -127, ptr @sub_sgt_call_cell
  %r1067 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1067 = icmp eq i32 %r1067, 10
  %m1067 = load i8, ptr @sub_sgt_call_cell
  %mok1067 = icmp eq i8 %m1067, 1
  %ok1067 = and i1 %rok1067, %mok1067
  call void @check(i1 %ok1067, ptr @sub_sgt_call_name)
  store i8 -127, ptr @sub_sgt_call_cell
  %r1068 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1068 = icmp eq i32 %r1068, 20
  %m1068 = load i8, ptr @sub_sgt_call_cell
  %mok1068 = icmp eq i8 %m1068, -126
  %ok1068 = and i1 %rok1068, %mok1068
  call void @check(i1 %ok1068, ptr @sub_sgt_call_name)
  store i8 -1, ptr @sub_sgt_call_cell
  %r1069 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 0, i1 false)
  %rok1069 = icmp eq i32 %r1069, 20
  %m1069 = load i8, ptr @sub_sgt_call_cell
  %mok1069 = icmp eq i8 %m1069, -1
  %ok1069 = and i1 %rok1069, %mok1069
  call void @check(i1 %ok1069, ptr @sub_sgt_call_name)
  store i8 -1, ptr @sub_sgt_call_cell
  %r1070 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 2, i1 true)
  %rok1070 = icmp eq i32 %r1070, 20
  %m1070 = load i8, ptr @sub_sgt_call_cell
  %mok1070 = icmp eq i8 %m1070, -3
  %ok1070 = and i1 %rok1070, %mok1070
  call void @check(i1 %ok1070, ptr @sub_sgt_call_name)
  store i8 -1, ptr @sub_sgt_call_cell
  %r1071 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 16, i1 false)
  %rok1071 = icmp eq i32 %r1071, 20
  %m1071 = load i8, ptr @sub_sgt_call_cell
  %mok1071 = icmp eq i8 %m1071, -17
  %ok1071 = and i1 %rok1071, %mok1071
  call void @check(i1 %ok1071, ptr @sub_sgt_call_name)
  store i8 -1, ptr @sub_sgt_call_cell
  %r1072 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 35, i1 true)
  %rok1072 = icmp eq i32 %r1072, 20
  %m1072 = load i8, ptr @sub_sgt_call_cell
  %mok1072 = icmp eq i8 %m1072, -36
  %ok1072 = and i1 %rok1072, %mok1072
  call void @check(i1 %ok1072, ptr @sub_sgt_call_name)
  store i8 -1, ptr @sub_sgt_call_cell
  %r1073 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -128, i1 false)
  %rok1073 = icmp eq i32 %r1073, 10
  %m1073 = load i8, ptr @sub_sgt_call_cell
  %mok1073 = icmp eq i8 %m1073, 127
  %ok1073 = and i1 %rok1073, %mok1073
  call void @check(i1 %ok1073, ptr @sub_sgt_call_name)
  store i8 -1, ptr @sub_sgt_call_cell
  %r1074 = call i32 @sub_sgt_call(ptr @sub_sgt_call_cell, i8 -1, i1 true)
  %rok1074 = icmp eq i32 %r1074, 20
  %m1074 = load i8, ptr @sub_sgt_call_cell
  %mok1074 = icmp eq i8 %m1074, 0
  %ok1074 = and i1 %rok1074, %mok1074
  call void @check(i1 %ok1074, ptr @sub_sgt_call_name)
  store i8 0, ptr @sub_sgt_join_cell
  %r1075 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1075 = icmp eq i32 %r1075, 20
  %m1075 = load i8, ptr @sub_sgt_join_cell
  %mok1075 = icmp eq i8 %m1075, 0
  %ok1075 = and i1 %rok1075, %mok1075
  call void @check(i1 %ok1075, ptr @sub_sgt_join_name)
  store i8 0, ptr @sub_sgt_join_cell
  %r1076 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1076 = icmp eq i32 %r1076, 20
  %m1076 = load i8, ptr @sub_sgt_join_cell
  %mok1076 = icmp eq i8 %m1076, -2
  %ok1076 = and i1 %rok1076, %mok1076
  call void @check(i1 %ok1076, ptr @sub_sgt_join_name)
  store i8 0, ptr @sub_sgt_join_cell
  %r1077 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1077 = icmp eq i32 %r1077, 20
  %m1077 = load i8, ptr @sub_sgt_join_cell
  %mok1077 = icmp eq i8 %m1077, -16
  %ok1077 = and i1 %rok1077, %mok1077
  call void @check(i1 %ok1077, ptr @sub_sgt_join_name)
  store i8 0, ptr @sub_sgt_join_cell
  %r1078 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1078 = icmp eq i32 %r1078, 20
  %m1078 = load i8, ptr @sub_sgt_join_cell
  %mok1078 = icmp eq i8 %m1078, -35
  %ok1078 = and i1 %rok1078, %mok1078
  call void @check(i1 %ok1078, ptr @sub_sgt_join_name)
  store i8 0, ptr @sub_sgt_join_cell
  %r1079 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1079 = icmp eq i32 %r1079, 10
  %m1079 = load i8, ptr @sub_sgt_join_cell
  %mok1079 = icmp eq i8 %m1079, -128
  %ok1079 = and i1 %rok1079, %mok1079
  call void @check(i1 %ok1079, ptr @sub_sgt_join_name)
  store i8 0, ptr @sub_sgt_join_cell
  %r1080 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1080 = icmp eq i32 %r1080, 10
  %m1080 = load i8, ptr @sub_sgt_join_cell
  %mok1080 = icmp eq i8 %m1080, 1
  %ok1080 = and i1 %rok1080, %mok1080
  call void @check(i1 %ok1080, ptr @sub_sgt_join_name)
  store i8 1, ptr @sub_sgt_join_cell
  %r1081 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1081 = icmp eq i32 %r1081, 10
  %m1081 = load i8, ptr @sub_sgt_join_cell
  %mok1081 = icmp eq i8 %m1081, 1
  %ok1081 = and i1 %rok1081, %mok1081
  call void @check(i1 %ok1081, ptr @sub_sgt_join_name)
  store i8 1, ptr @sub_sgt_join_cell
  %r1082 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1082 = icmp eq i32 %r1082, 20
  %m1082 = load i8, ptr @sub_sgt_join_cell
  %mok1082 = icmp eq i8 %m1082, -1
  %ok1082 = and i1 %rok1082, %mok1082
  call void @check(i1 %ok1082, ptr @sub_sgt_join_name)
  store i8 1, ptr @sub_sgt_join_cell
  %r1083 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1083 = icmp eq i32 %r1083, 20
  %m1083 = load i8, ptr @sub_sgt_join_cell
  %mok1083 = icmp eq i8 %m1083, -15
  %ok1083 = and i1 %rok1083, %mok1083
  call void @check(i1 %ok1083, ptr @sub_sgt_join_name)
  store i8 1, ptr @sub_sgt_join_cell
  %r1084 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1084 = icmp eq i32 %r1084, 20
  %m1084 = load i8, ptr @sub_sgt_join_cell
  %mok1084 = icmp eq i8 %m1084, -34
  %ok1084 = and i1 %rok1084, %mok1084
  call void @check(i1 %ok1084, ptr @sub_sgt_join_name)
  store i8 1, ptr @sub_sgt_join_cell
  %r1085 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1085 = icmp eq i32 %r1085, 10
  %m1085 = load i8, ptr @sub_sgt_join_cell
  %mok1085 = icmp eq i8 %m1085, -127
  %ok1085 = and i1 %rok1085, %mok1085
  call void @check(i1 %ok1085, ptr @sub_sgt_join_name)
  store i8 1, ptr @sub_sgt_join_cell
  %r1086 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1086 = icmp eq i32 %r1086, 10
  %m1086 = load i8, ptr @sub_sgt_join_cell
  %mok1086 = icmp eq i8 %m1086, 2
  %ok1086 = and i1 %rok1086, %mok1086
  call void @check(i1 %ok1086, ptr @sub_sgt_join_name)
  store i8 2, ptr @sub_sgt_join_cell
  %r1087 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1087 = icmp eq i32 %r1087, 10
  %m1087 = load i8, ptr @sub_sgt_join_cell
  %mok1087 = icmp eq i8 %m1087, 2
  %ok1087 = and i1 %rok1087, %mok1087
  call void @check(i1 %ok1087, ptr @sub_sgt_join_name)
  store i8 2, ptr @sub_sgt_join_cell
  %r1088 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1088 = icmp eq i32 %r1088, 20
  %m1088 = load i8, ptr @sub_sgt_join_cell
  %mok1088 = icmp eq i8 %m1088, 0
  %ok1088 = and i1 %rok1088, %mok1088
  call void @check(i1 %ok1088, ptr @sub_sgt_join_name)
  store i8 2, ptr @sub_sgt_join_cell
  %r1089 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1089 = icmp eq i32 %r1089, 20
  %m1089 = load i8, ptr @sub_sgt_join_cell
  %mok1089 = icmp eq i8 %m1089, -14
  %ok1089 = and i1 %rok1089, %mok1089
  call void @check(i1 %ok1089, ptr @sub_sgt_join_name)
  store i8 2, ptr @sub_sgt_join_cell
  %r1090 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1090 = icmp eq i32 %r1090, 20
  %m1090 = load i8, ptr @sub_sgt_join_cell
  %mok1090 = icmp eq i8 %m1090, -33
  %ok1090 = and i1 %rok1090, %mok1090
  call void @check(i1 %ok1090, ptr @sub_sgt_join_name)
  store i8 2, ptr @sub_sgt_join_cell
  %r1091 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1091 = icmp eq i32 %r1091, 10
  %m1091 = load i8, ptr @sub_sgt_join_cell
  %mok1091 = icmp eq i8 %m1091, -126
  %ok1091 = and i1 %rok1091, %mok1091
  call void @check(i1 %ok1091, ptr @sub_sgt_join_name)
  store i8 2, ptr @sub_sgt_join_cell
  %r1092 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1092 = icmp eq i32 %r1092, 10
  %m1092 = load i8, ptr @sub_sgt_join_cell
  %mok1092 = icmp eq i8 %m1092, 3
  %ok1092 = and i1 %rok1092, %mok1092
  call void @check(i1 %ok1092, ptr @sub_sgt_join_name)
  store i8 5, ptr @sub_sgt_join_cell
  %r1093 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1093 = icmp eq i32 %r1093, 10
  %m1093 = load i8, ptr @sub_sgt_join_cell
  %mok1093 = icmp eq i8 %m1093, 5
  %ok1093 = and i1 %rok1093, %mok1093
  call void @check(i1 %ok1093, ptr @sub_sgt_join_name)
  store i8 5, ptr @sub_sgt_join_cell
  %r1094 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1094 = icmp eq i32 %r1094, 10
  %m1094 = load i8, ptr @sub_sgt_join_cell
  %mok1094 = icmp eq i8 %m1094, 3
  %ok1094 = and i1 %rok1094, %mok1094
  call void @check(i1 %ok1094, ptr @sub_sgt_join_name)
  store i8 5, ptr @sub_sgt_join_cell
  %r1095 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1095 = icmp eq i32 %r1095, 20
  %m1095 = load i8, ptr @sub_sgt_join_cell
  %mok1095 = icmp eq i8 %m1095, -11
  %ok1095 = and i1 %rok1095, %mok1095
  call void @check(i1 %ok1095, ptr @sub_sgt_join_name)
  store i8 5, ptr @sub_sgt_join_cell
  %r1096 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1096 = icmp eq i32 %r1096, 20
  %m1096 = load i8, ptr @sub_sgt_join_cell
  %mok1096 = icmp eq i8 %m1096, -30
  %ok1096 = and i1 %rok1096, %mok1096
  call void @check(i1 %ok1096, ptr @sub_sgt_join_name)
  store i8 5, ptr @sub_sgt_join_cell
  %r1097 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1097 = icmp eq i32 %r1097, 10
  %m1097 = load i8, ptr @sub_sgt_join_cell
  %mok1097 = icmp eq i8 %m1097, -123
  %ok1097 = and i1 %rok1097, %mok1097
  call void @check(i1 %ok1097, ptr @sub_sgt_join_name)
  store i8 5, ptr @sub_sgt_join_cell
  %r1098 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1098 = icmp eq i32 %r1098, 10
  %m1098 = load i8, ptr @sub_sgt_join_cell
  %mok1098 = icmp eq i8 %m1098, 6
  %ok1098 = and i1 %rok1098, %mok1098
  call void @check(i1 %ok1098, ptr @sub_sgt_join_name)
  store i8 16, ptr @sub_sgt_join_cell
  %r1099 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1099 = icmp eq i32 %r1099, 10
  %m1099 = load i8, ptr @sub_sgt_join_cell
  %mok1099 = icmp eq i8 %m1099, 16
  %ok1099 = and i1 %rok1099, %mok1099
  call void @check(i1 %ok1099, ptr @sub_sgt_join_name)
  store i8 16, ptr @sub_sgt_join_cell
  %r1100 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1100 = icmp eq i32 %r1100, 10
  %m1100 = load i8, ptr @sub_sgt_join_cell
  %mok1100 = icmp eq i8 %m1100, 14
  %ok1100 = and i1 %rok1100, %mok1100
  call void @check(i1 %ok1100, ptr @sub_sgt_join_name)
  store i8 16, ptr @sub_sgt_join_cell
  %r1101 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1101 = icmp eq i32 %r1101, 20
  %m1101 = load i8, ptr @sub_sgt_join_cell
  %mok1101 = icmp eq i8 %m1101, 0
  %ok1101 = and i1 %rok1101, %mok1101
  call void @check(i1 %ok1101, ptr @sub_sgt_join_name)
  store i8 16, ptr @sub_sgt_join_cell
  %r1102 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1102 = icmp eq i32 %r1102, 20
  %m1102 = load i8, ptr @sub_sgt_join_cell
  %mok1102 = icmp eq i8 %m1102, -19
  %ok1102 = and i1 %rok1102, %mok1102
  call void @check(i1 %ok1102, ptr @sub_sgt_join_name)
  store i8 16, ptr @sub_sgt_join_cell
  %r1103 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1103 = icmp eq i32 %r1103, 10
  %m1103 = load i8, ptr @sub_sgt_join_cell
  %mok1103 = icmp eq i8 %m1103, -112
  %ok1103 = and i1 %rok1103, %mok1103
  call void @check(i1 %ok1103, ptr @sub_sgt_join_name)
  store i8 16, ptr @sub_sgt_join_cell
  %r1104 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1104 = icmp eq i32 %r1104, 10
  %m1104 = load i8, ptr @sub_sgt_join_cell
  %mok1104 = icmp eq i8 %m1104, 17
  %ok1104 = and i1 %rok1104, %mok1104
  call void @check(i1 %ok1104, ptr @sub_sgt_join_name)
  store i8 32, ptr @sub_sgt_join_cell
  %r1105 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1105 = icmp eq i32 %r1105, 10
  %m1105 = load i8, ptr @sub_sgt_join_cell
  %mok1105 = icmp eq i8 %m1105, 32
  %ok1105 = and i1 %rok1105, %mok1105
  call void @check(i1 %ok1105, ptr @sub_sgt_join_name)
  store i8 32, ptr @sub_sgt_join_cell
  %r1106 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1106 = icmp eq i32 %r1106, 10
  %m1106 = load i8, ptr @sub_sgt_join_cell
  %mok1106 = icmp eq i8 %m1106, 30
  %ok1106 = and i1 %rok1106, %mok1106
  call void @check(i1 %ok1106, ptr @sub_sgt_join_name)
  store i8 32, ptr @sub_sgt_join_cell
  %r1107 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1107 = icmp eq i32 %r1107, 10
  %m1107 = load i8, ptr @sub_sgt_join_cell
  %mok1107 = icmp eq i8 %m1107, 16
  %ok1107 = and i1 %rok1107, %mok1107
  call void @check(i1 %ok1107, ptr @sub_sgt_join_name)
  store i8 32, ptr @sub_sgt_join_cell
  %r1108 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1108 = icmp eq i32 %r1108, 20
  %m1108 = load i8, ptr @sub_sgt_join_cell
  %mok1108 = icmp eq i8 %m1108, -3
  %ok1108 = and i1 %rok1108, %mok1108
  call void @check(i1 %ok1108, ptr @sub_sgt_join_name)
  store i8 32, ptr @sub_sgt_join_cell
  %r1109 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1109 = icmp eq i32 %r1109, 10
  %m1109 = load i8, ptr @sub_sgt_join_cell
  %mok1109 = icmp eq i8 %m1109, -96
  %ok1109 = and i1 %rok1109, %mok1109
  call void @check(i1 %ok1109, ptr @sub_sgt_join_name)
  store i8 32, ptr @sub_sgt_join_cell
  %r1110 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1110 = icmp eq i32 %r1110, 10
  %m1110 = load i8, ptr @sub_sgt_join_cell
  %mok1110 = icmp eq i8 %m1110, 33
  %ok1110 = and i1 %rok1110, %mok1110
  call void @check(i1 %ok1110, ptr @sub_sgt_join_name)
  store i8 35, ptr @sub_sgt_join_cell
  %r1111 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1111 = icmp eq i32 %r1111, 10
  %m1111 = load i8, ptr @sub_sgt_join_cell
  %mok1111 = icmp eq i8 %m1111, 35
  %ok1111 = and i1 %rok1111, %mok1111
  call void @check(i1 %ok1111, ptr @sub_sgt_join_name)
  store i8 35, ptr @sub_sgt_join_cell
  %r1112 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1112 = icmp eq i32 %r1112, 10
  %m1112 = load i8, ptr @sub_sgt_join_cell
  %mok1112 = icmp eq i8 %m1112, 33
  %ok1112 = and i1 %rok1112, %mok1112
  call void @check(i1 %ok1112, ptr @sub_sgt_join_name)
  store i8 35, ptr @sub_sgt_join_cell
  %r1113 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1113 = icmp eq i32 %r1113, 10
  %m1113 = load i8, ptr @sub_sgt_join_cell
  %mok1113 = icmp eq i8 %m1113, 19
  %ok1113 = and i1 %rok1113, %mok1113
  call void @check(i1 %ok1113, ptr @sub_sgt_join_name)
  store i8 35, ptr @sub_sgt_join_cell
  %r1114 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1114 = icmp eq i32 %r1114, 20
  %m1114 = load i8, ptr @sub_sgt_join_cell
  %mok1114 = icmp eq i8 %m1114, 0
  %ok1114 = and i1 %rok1114, %mok1114
  call void @check(i1 %ok1114, ptr @sub_sgt_join_name)
  store i8 35, ptr @sub_sgt_join_cell
  %r1115 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1115 = icmp eq i32 %r1115, 10
  %m1115 = load i8, ptr @sub_sgt_join_cell
  %mok1115 = icmp eq i8 %m1115, -93
  %ok1115 = and i1 %rok1115, %mok1115
  call void @check(i1 %ok1115, ptr @sub_sgt_join_name)
  store i8 35, ptr @sub_sgt_join_cell
  %r1116 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1116 = icmp eq i32 %r1116, 10
  %m1116 = load i8, ptr @sub_sgt_join_cell
  %mok1116 = icmp eq i8 %m1116, 36
  %ok1116 = and i1 %rok1116, %mok1116
  call void @check(i1 %ok1116, ptr @sub_sgt_join_name)
  store i8 127, ptr @sub_sgt_join_cell
  %r1117 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1117 = icmp eq i32 %r1117, 10
  %m1117 = load i8, ptr @sub_sgt_join_cell
  %mok1117 = icmp eq i8 %m1117, 127
  %ok1117 = and i1 %rok1117, %mok1117
  call void @check(i1 %ok1117, ptr @sub_sgt_join_name)
  store i8 127, ptr @sub_sgt_join_cell
  %r1118 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1118 = icmp eq i32 %r1118, 10
  %m1118 = load i8, ptr @sub_sgt_join_cell
  %mok1118 = icmp eq i8 %m1118, 125
  %ok1118 = and i1 %rok1118, %mok1118
  call void @check(i1 %ok1118, ptr @sub_sgt_join_name)
  store i8 127, ptr @sub_sgt_join_cell
  %r1119 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1119 = icmp eq i32 %r1119, 10
  %m1119 = load i8, ptr @sub_sgt_join_cell
  %mok1119 = icmp eq i8 %m1119, 111
  %ok1119 = and i1 %rok1119, %mok1119
  call void @check(i1 %ok1119, ptr @sub_sgt_join_name)
  store i8 127, ptr @sub_sgt_join_cell
  %r1120 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1120 = icmp eq i32 %r1120, 10
  %m1120 = load i8, ptr @sub_sgt_join_cell
  %mok1120 = icmp eq i8 %m1120, 92
  %ok1120 = and i1 %rok1120, %mok1120
  call void @check(i1 %ok1120, ptr @sub_sgt_join_name)
  store i8 127, ptr @sub_sgt_join_cell
  %r1121 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1121 = icmp eq i32 %r1121, 10
  %m1121 = load i8, ptr @sub_sgt_join_cell
  %mok1121 = icmp eq i8 %m1121, -1
  %ok1121 = and i1 %rok1121, %mok1121
  call void @check(i1 %ok1121, ptr @sub_sgt_join_name)
  store i8 127, ptr @sub_sgt_join_cell
  %r1122 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1122 = icmp eq i32 %r1122, 10
  %m1122 = load i8, ptr @sub_sgt_join_cell
  %mok1122 = icmp eq i8 %m1122, -128
  %ok1122 = and i1 %rok1122, %mok1122
  call void @check(i1 %ok1122, ptr @sub_sgt_join_name)
  store i8 -128, ptr @sub_sgt_join_cell
  %r1123 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1123 = icmp eq i32 %r1123, 20
  %m1123 = load i8, ptr @sub_sgt_join_cell
  %mok1123 = icmp eq i8 %m1123, -128
  %ok1123 = and i1 %rok1123, %mok1123
  call void @check(i1 %ok1123, ptr @sub_sgt_join_name)
  store i8 -128, ptr @sub_sgt_join_cell
  %r1124 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1124 = icmp eq i32 %r1124, 20
  %m1124 = load i8, ptr @sub_sgt_join_cell
  %mok1124 = icmp eq i8 %m1124, 126
  %ok1124 = and i1 %rok1124, %mok1124
  call void @check(i1 %ok1124, ptr @sub_sgt_join_name)
  store i8 -128, ptr @sub_sgt_join_cell
  %r1125 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1125 = icmp eq i32 %r1125, 20
  %m1125 = load i8, ptr @sub_sgt_join_cell
  %mok1125 = icmp eq i8 %m1125, 112
  %ok1125 = and i1 %rok1125, %mok1125
  call void @check(i1 %ok1125, ptr @sub_sgt_join_name)
  store i8 -128, ptr @sub_sgt_join_cell
  %r1126 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1126 = icmp eq i32 %r1126, 20
  %m1126 = load i8, ptr @sub_sgt_join_cell
  %mok1126 = icmp eq i8 %m1126, 93
  %ok1126 = and i1 %rok1126, %mok1126
  call void @check(i1 %ok1126, ptr @sub_sgt_join_name)
  store i8 -128, ptr @sub_sgt_join_cell
  %r1127 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1127 = icmp eq i32 %r1127, 20
  %m1127 = load i8, ptr @sub_sgt_join_cell
  %mok1127 = icmp eq i8 %m1127, 0
  %ok1127 = and i1 %rok1127, %mok1127
  call void @check(i1 %ok1127, ptr @sub_sgt_join_name)
  store i8 -128, ptr @sub_sgt_join_cell
  %r1128 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1128 = icmp eq i32 %r1128, 20
  %m1128 = load i8, ptr @sub_sgt_join_cell
  %mok1128 = icmp eq i8 %m1128, -127
  %ok1128 = and i1 %rok1128, %mok1128
  call void @check(i1 %ok1128, ptr @sub_sgt_join_name)
  store i8 -127, ptr @sub_sgt_join_cell
  %r1129 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1129 = icmp eq i32 %r1129, 20
  %m1129 = load i8, ptr @sub_sgt_join_cell
  %mok1129 = icmp eq i8 %m1129, -127
  %ok1129 = and i1 %rok1129, %mok1129
  call void @check(i1 %ok1129, ptr @sub_sgt_join_name)
  store i8 -127, ptr @sub_sgt_join_cell
  %r1130 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1130 = icmp eq i32 %r1130, 20
  %m1130 = load i8, ptr @sub_sgt_join_cell
  %mok1130 = icmp eq i8 %m1130, 127
  %ok1130 = and i1 %rok1130, %mok1130
  call void @check(i1 %ok1130, ptr @sub_sgt_join_name)
  store i8 -127, ptr @sub_sgt_join_cell
  %r1131 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1131 = icmp eq i32 %r1131, 20
  %m1131 = load i8, ptr @sub_sgt_join_cell
  %mok1131 = icmp eq i8 %m1131, 113
  %ok1131 = and i1 %rok1131, %mok1131
  call void @check(i1 %ok1131, ptr @sub_sgt_join_name)
  store i8 -127, ptr @sub_sgt_join_cell
  %r1132 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1132 = icmp eq i32 %r1132, 20
  %m1132 = load i8, ptr @sub_sgt_join_cell
  %mok1132 = icmp eq i8 %m1132, 94
  %ok1132 = and i1 %rok1132, %mok1132
  call void @check(i1 %ok1132, ptr @sub_sgt_join_name)
  store i8 -127, ptr @sub_sgt_join_cell
  %r1133 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1133 = icmp eq i32 %r1133, 10
  %m1133 = load i8, ptr @sub_sgt_join_cell
  %mok1133 = icmp eq i8 %m1133, 1
  %ok1133 = and i1 %rok1133, %mok1133
  call void @check(i1 %ok1133, ptr @sub_sgt_join_name)
  store i8 -127, ptr @sub_sgt_join_cell
  %r1134 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1134 = icmp eq i32 %r1134, 20
  %m1134 = load i8, ptr @sub_sgt_join_cell
  %mok1134 = icmp eq i8 %m1134, -126
  %ok1134 = and i1 %rok1134, %mok1134
  call void @check(i1 %ok1134, ptr @sub_sgt_join_name)
  store i8 -1, ptr @sub_sgt_join_cell
  %r1135 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 0, i1 false)
  %rok1135 = icmp eq i32 %r1135, 20
  %m1135 = load i8, ptr @sub_sgt_join_cell
  %mok1135 = icmp eq i8 %m1135, -1
  %ok1135 = and i1 %rok1135, %mok1135
  call void @check(i1 %ok1135, ptr @sub_sgt_join_name)
  store i8 -1, ptr @sub_sgt_join_cell
  %r1136 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 2, i1 true)
  %rok1136 = icmp eq i32 %r1136, 20
  %m1136 = load i8, ptr @sub_sgt_join_cell
  %mok1136 = icmp eq i8 %m1136, -3
  %ok1136 = and i1 %rok1136, %mok1136
  call void @check(i1 %ok1136, ptr @sub_sgt_join_name)
  store i8 -1, ptr @sub_sgt_join_cell
  %r1137 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 16, i1 false)
  %rok1137 = icmp eq i32 %r1137, 20
  %m1137 = load i8, ptr @sub_sgt_join_cell
  %mok1137 = icmp eq i8 %m1137, -17
  %ok1137 = and i1 %rok1137, %mok1137
  call void @check(i1 %ok1137, ptr @sub_sgt_join_name)
  store i8 -1, ptr @sub_sgt_join_cell
  %r1138 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 35, i1 true)
  %rok1138 = icmp eq i32 %r1138, 20
  %m1138 = load i8, ptr @sub_sgt_join_cell
  %mok1138 = icmp eq i8 %m1138, -36
  %ok1138 = and i1 %rok1138, %mok1138
  call void @check(i1 %ok1138, ptr @sub_sgt_join_name)
  store i8 -1, ptr @sub_sgt_join_cell
  %r1139 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -128, i1 false)
  %rok1139 = icmp eq i32 %r1139, 10
  %m1139 = load i8, ptr @sub_sgt_join_cell
  %mok1139 = icmp eq i8 %m1139, 127
  %ok1139 = and i1 %rok1139, %mok1139
  call void @check(i1 %ok1139, ptr @sub_sgt_join_name)
  store i8 -1, ptr @sub_sgt_join_cell
  %r1140 = call i32 @sub_sgt_join(ptr @sub_sgt_join_cell, i8 -1, i1 true)
  %rok1140 = icmp eq i32 %r1140, 20
  %m1140 = load i8, ptr @sub_sgt_join_cell
  %mok1140 = icmp eq i8 %m1140, 0
  %ok1140 = and i1 %rok1140, %mok1140
  call void @check(i1 %ok1140, ptr @sub_sgt_join_name)
  store i32 0, ptr @or_bit_call_cell
  %r1141 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1141 = icmp eq i32 %r1141, 20
  %m1141 = load i32, ptr @or_bit_call_cell
  %mok1141 = icmp eq i32 %m1141, 32
  %ok1141 = and i1 %rok1141, %mok1141
  call void @check(i1 %ok1141, ptr @or_bit_call_name)
  store i32 0, ptr @or_bit_call_cell
  %r1142 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1142 = icmp eq i32 %r1142, 20
  %m1142 = load i32, ptr @or_bit_call_cell
  %mok1142 = icmp eq i32 %m1142, 32
  %ok1142 = and i1 %rok1142, %mok1142
  call void @check(i1 %ok1142, ptr @or_bit_call_name)
  store i32 0, ptr @or_bit_call_cell
  %r1143 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1143 = icmp eq i32 %r1143, 20
  %m1143 = load i32, ptr @or_bit_call_cell
  %mok1143 = icmp eq i32 %m1143, 32
  %ok1143 = and i1 %rok1143, %mok1143
  call void @check(i1 %ok1143, ptr @or_bit_call_name)
  store i32 0, ptr @or_bit_call_cell
  %r1144 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1144 = icmp eq i32 %r1144, 20
  %m1144 = load i32, ptr @or_bit_call_cell
  %mok1144 = icmp eq i32 %m1144, 32
  %ok1144 = and i1 %rok1144, %mok1144
  call void @check(i1 %ok1144, ptr @or_bit_call_name)
  store i32 0, ptr @or_bit_call_cell
  %r1145 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1145 = icmp eq i32 %r1145, 20
  %m1145 = load i32, ptr @or_bit_call_cell
  %mok1145 = icmp eq i32 %m1145, 32
  %ok1145 = and i1 %rok1145, %mok1145
  call void @check(i1 %ok1145, ptr @or_bit_call_name)
  store i32 0, ptr @or_bit_call_cell
  %r1146 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1146 = icmp eq i32 %r1146, 20
  %m1146 = load i32, ptr @or_bit_call_cell
  %mok1146 = icmp eq i32 %m1146, 32
  %ok1146 = and i1 %rok1146, %mok1146
  call void @check(i1 %ok1146, ptr @or_bit_call_name)
  store i32 1, ptr @or_bit_call_cell
  %r1147 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1147 = icmp eq i32 %r1147, 20
  %m1147 = load i32, ptr @or_bit_call_cell
  %mok1147 = icmp eq i32 %m1147, 33
  %ok1147 = and i1 %rok1147, %mok1147
  call void @check(i1 %ok1147, ptr @or_bit_call_name)
  store i32 1, ptr @or_bit_call_cell
  %r1148 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1148 = icmp eq i32 %r1148, 20
  %m1148 = load i32, ptr @or_bit_call_cell
  %mok1148 = icmp eq i32 %m1148, 33
  %ok1148 = and i1 %rok1148, %mok1148
  call void @check(i1 %ok1148, ptr @or_bit_call_name)
  store i32 1, ptr @or_bit_call_cell
  %r1149 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1149 = icmp eq i32 %r1149, 20
  %m1149 = load i32, ptr @or_bit_call_cell
  %mok1149 = icmp eq i32 %m1149, 33
  %ok1149 = and i1 %rok1149, %mok1149
  call void @check(i1 %ok1149, ptr @or_bit_call_name)
  store i32 1, ptr @or_bit_call_cell
  %r1150 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1150 = icmp eq i32 %r1150, 20
  %m1150 = load i32, ptr @or_bit_call_cell
  %mok1150 = icmp eq i32 %m1150, 33
  %ok1150 = and i1 %rok1150, %mok1150
  call void @check(i1 %ok1150, ptr @or_bit_call_name)
  store i32 1, ptr @or_bit_call_cell
  %r1151 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1151 = icmp eq i32 %r1151, 20
  %m1151 = load i32, ptr @or_bit_call_cell
  %mok1151 = icmp eq i32 %m1151, 33
  %ok1151 = and i1 %rok1151, %mok1151
  call void @check(i1 %ok1151, ptr @or_bit_call_name)
  store i32 1, ptr @or_bit_call_cell
  %r1152 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1152 = icmp eq i32 %r1152, 20
  %m1152 = load i32, ptr @or_bit_call_cell
  %mok1152 = icmp eq i32 %m1152, 33
  %ok1152 = and i1 %rok1152, %mok1152
  call void @check(i1 %ok1152, ptr @or_bit_call_name)
  store i32 2, ptr @or_bit_call_cell
  %r1153 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1153 = icmp eq i32 %r1153, 20
  %m1153 = load i32, ptr @or_bit_call_cell
  %mok1153 = icmp eq i32 %m1153, 34
  %ok1153 = and i1 %rok1153, %mok1153
  call void @check(i1 %ok1153, ptr @or_bit_call_name)
  store i32 2, ptr @or_bit_call_cell
  %r1154 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1154 = icmp eq i32 %r1154, 20
  %m1154 = load i32, ptr @or_bit_call_cell
  %mok1154 = icmp eq i32 %m1154, 34
  %ok1154 = and i1 %rok1154, %mok1154
  call void @check(i1 %ok1154, ptr @or_bit_call_name)
  store i32 2, ptr @or_bit_call_cell
  %r1155 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1155 = icmp eq i32 %r1155, 20
  %m1155 = load i32, ptr @or_bit_call_cell
  %mok1155 = icmp eq i32 %m1155, 34
  %ok1155 = and i1 %rok1155, %mok1155
  call void @check(i1 %ok1155, ptr @or_bit_call_name)
  store i32 2, ptr @or_bit_call_cell
  %r1156 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1156 = icmp eq i32 %r1156, 20
  %m1156 = load i32, ptr @or_bit_call_cell
  %mok1156 = icmp eq i32 %m1156, 34
  %ok1156 = and i1 %rok1156, %mok1156
  call void @check(i1 %ok1156, ptr @or_bit_call_name)
  store i32 2, ptr @or_bit_call_cell
  %r1157 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1157 = icmp eq i32 %r1157, 20
  %m1157 = load i32, ptr @or_bit_call_cell
  %mok1157 = icmp eq i32 %m1157, 34
  %ok1157 = and i1 %rok1157, %mok1157
  call void @check(i1 %ok1157, ptr @or_bit_call_name)
  store i32 2, ptr @or_bit_call_cell
  %r1158 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1158 = icmp eq i32 %r1158, 20
  %m1158 = load i32, ptr @or_bit_call_cell
  %mok1158 = icmp eq i32 %m1158, 34
  %ok1158 = and i1 %rok1158, %mok1158
  call void @check(i1 %ok1158, ptr @or_bit_call_name)
  store i32 5, ptr @or_bit_call_cell
  %r1159 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1159 = icmp eq i32 %r1159, 20
  %m1159 = load i32, ptr @or_bit_call_cell
  %mok1159 = icmp eq i32 %m1159, 37
  %ok1159 = and i1 %rok1159, %mok1159
  call void @check(i1 %ok1159, ptr @or_bit_call_name)
  store i32 5, ptr @or_bit_call_cell
  %r1160 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1160 = icmp eq i32 %r1160, 20
  %m1160 = load i32, ptr @or_bit_call_cell
  %mok1160 = icmp eq i32 %m1160, 37
  %ok1160 = and i1 %rok1160, %mok1160
  call void @check(i1 %ok1160, ptr @or_bit_call_name)
  store i32 5, ptr @or_bit_call_cell
  %r1161 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1161 = icmp eq i32 %r1161, 20
  %m1161 = load i32, ptr @or_bit_call_cell
  %mok1161 = icmp eq i32 %m1161, 37
  %ok1161 = and i1 %rok1161, %mok1161
  call void @check(i1 %ok1161, ptr @or_bit_call_name)
  store i32 5, ptr @or_bit_call_cell
  %r1162 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1162 = icmp eq i32 %r1162, 20
  %m1162 = load i32, ptr @or_bit_call_cell
  %mok1162 = icmp eq i32 %m1162, 37
  %ok1162 = and i1 %rok1162, %mok1162
  call void @check(i1 %ok1162, ptr @or_bit_call_name)
  store i32 5, ptr @or_bit_call_cell
  %r1163 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1163 = icmp eq i32 %r1163, 20
  %m1163 = load i32, ptr @or_bit_call_cell
  %mok1163 = icmp eq i32 %m1163, 37
  %ok1163 = and i1 %rok1163, %mok1163
  call void @check(i1 %ok1163, ptr @or_bit_call_name)
  store i32 5, ptr @or_bit_call_cell
  %r1164 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1164 = icmp eq i32 %r1164, 20
  %m1164 = load i32, ptr @or_bit_call_cell
  %mok1164 = icmp eq i32 %m1164, 37
  %ok1164 = and i1 %rok1164, %mok1164
  call void @check(i1 %ok1164, ptr @or_bit_call_name)
  store i32 32, ptr @or_bit_call_cell
  %r1165 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1165 = icmp eq i32 %r1165, 10
  %m1165 = load i32, ptr @or_bit_call_cell
  %mok1165 = icmp eq i32 %m1165, 32
  %ok1165 = and i1 %rok1165, %mok1165
  call void @check(i1 %ok1165, ptr @or_bit_call_name)
  store i32 32, ptr @or_bit_call_cell
  %r1166 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1166 = icmp eq i32 %r1166, 10
  %m1166 = load i32, ptr @or_bit_call_cell
  %mok1166 = icmp eq i32 %m1166, 32
  %ok1166 = and i1 %rok1166, %mok1166
  call void @check(i1 %ok1166, ptr @or_bit_call_name)
  store i32 32, ptr @or_bit_call_cell
  %r1167 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1167 = icmp eq i32 %r1167, 10
  %m1167 = load i32, ptr @or_bit_call_cell
  %mok1167 = icmp eq i32 %m1167, 32
  %ok1167 = and i1 %rok1167, %mok1167
  call void @check(i1 %ok1167, ptr @or_bit_call_name)
  store i32 32, ptr @or_bit_call_cell
  %r1168 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1168 = icmp eq i32 %r1168, 10
  %m1168 = load i32, ptr @or_bit_call_cell
  %mok1168 = icmp eq i32 %m1168, 32
  %ok1168 = and i1 %rok1168, %mok1168
  call void @check(i1 %ok1168, ptr @or_bit_call_name)
  store i32 32, ptr @or_bit_call_cell
  %r1169 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1169 = icmp eq i32 %r1169, 10
  %m1169 = load i32, ptr @or_bit_call_cell
  %mok1169 = icmp eq i32 %m1169, 32
  %ok1169 = and i1 %rok1169, %mok1169
  call void @check(i1 %ok1169, ptr @or_bit_call_name)
  store i32 32, ptr @or_bit_call_cell
  %r1170 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1170 = icmp eq i32 %r1170, 10
  %m1170 = load i32, ptr @or_bit_call_cell
  %mok1170 = icmp eq i32 %m1170, 32
  %ok1170 = and i1 %rok1170, %mok1170
  call void @check(i1 %ok1170, ptr @or_bit_call_name)
  store i32 35, ptr @or_bit_call_cell
  %r1171 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1171 = icmp eq i32 %r1171, 10
  %m1171 = load i32, ptr @or_bit_call_cell
  %mok1171 = icmp eq i32 %m1171, 35
  %ok1171 = and i1 %rok1171, %mok1171
  call void @check(i1 %ok1171, ptr @or_bit_call_name)
  store i32 35, ptr @or_bit_call_cell
  %r1172 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1172 = icmp eq i32 %r1172, 10
  %m1172 = load i32, ptr @or_bit_call_cell
  %mok1172 = icmp eq i32 %m1172, 35
  %ok1172 = and i1 %rok1172, %mok1172
  call void @check(i1 %ok1172, ptr @or_bit_call_name)
  store i32 35, ptr @or_bit_call_cell
  %r1173 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1173 = icmp eq i32 %r1173, 10
  %m1173 = load i32, ptr @or_bit_call_cell
  %mok1173 = icmp eq i32 %m1173, 35
  %ok1173 = and i1 %rok1173, %mok1173
  call void @check(i1 %ok1173, ptr @or_bit_call_name)
  store i32 35, ptr @or_bit_call_cell
  %r1174 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1174 = icmp eq i32 %r1174, 10
  %m1174 = load i32, ptr @or_bit_call_cell
  %mok1174 = icmp eq i32 %m1174, 35
  %ok1174 = and i1 %rok1174, %mok1174
  call void @check(i1 %ok1174, ptr @or_bit_call_name)
  store i32 35, ptr @or_bit_call_cell
  %r1175 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1175 = icmp eq i32 %r1175, 10
  %m1175 = load i32, ptr @or_bit_call_cell
  %mok1175 = icmp eq i32 %m1175, 35
  %ok1175 = and i1 %rok1175, %mok1175
  call void @check(i1 %ok1175, ptr @or_bit_call_name)
  store i32 35, ptr @or_bit_call_cell
  %r1176 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1176 = icmp eq i32 %r1176, 10
  %m1176 = load i32, ptr @or_bit_call_cell
  %mok1176 = icmp eq i32 %m1176, 35
  %ok1176 = and i1 %rok1176, %mok1176
  call void @check(i1 %ok1176, ptr @or_bit_call_name)
  store i32 512, ptr @or_bit_call_cell
  %r1177 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1177 = icmp eq i32 %r1177, 20
  %m1177 = load i32, ptr @or_bit_call_cell
  %mok1177 = icmp eq i32 %m1177, 544
  %ok1177 = and i1 %rok1177, %mok1177
  call void @check(i1 %ok1177, ptr @or_bit_call_name)
  store i32 512, ptr @or_bit_call_cell
  %r1178 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1178 = icmp eq i32 %r1178, 20
  %m1178 = load i32, ptr @or_bit_call_cell
  %mok1178 = icmp eq i32 %m1178, 544
  %ok1178 = and i1 %rok1178, %mok1178
  call void @check(i1 %ok1178, ptr @or_bit_call_name)
  store i32 512, ptr @or_bit_call_cell
  %r1179 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1179 = icmp eq i32 %r1179, 20
  %m1179 = load i32, ptr @or_bit_call_cell
  %mok1179 = icmp eq i32 %m1179, 544
  %ok1179 = and i1 %rok1179, %mok1179
  call void @check(i1 %ok1179, ptr @or_bit_call_name)
  store i32 512, ptr @or_bit_call_cell
  %r1180 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1180 = icmp eq i32 %r1180, 20
  %m1180 = load i32, ptr @or_bit_call_cell
  %mok1180 = icmp eq i32 %m1180, 544
  %ok1180 = and i1 %rok1180, %mok1180
  call void @check(i1 %ok1180, ptr @or_bit_call_name)
  store i32 512, ptr @or_bit_call_cell
  %r1181 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1181 = icmp eq i32 %r1181, 20
  %m1181 = load i32, ptr @or_bit_call_cell
  %mok1181 = icmp eq i32 %m1181, 544
  %ok1181 = and i1 %rok1181, %mok1181
  call void @check(i1 %ok1181, ptr @or_bit_call_name)
  store i32 512, ptr @or_bit_call_cell
  %r1182 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1182 = icmp eq i32 %r1182, 20
  %m1182 = load i32, ptr @or_bit_call_cell
  %mok1182 = icmp eq i32 %m1182, 544
  %ok1182 = and i1 %rok1182, %mok1182
  call void @check(i1 %ok1182, ptr @or_bit_call_name)
  store i32 65536, ptr @or_bit_call_cell
  %r1183 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1183 = icmp eq i32 %r1183, 20
  %m1183 = load i32, ptr @or_bit_call_cell
  %mok1183 = icmp eq i32 %m1183, 65568
  %ok1183 = and i1 %rok1183, %mok1183
  call void @check(i1 %ok1183, ptr @or_bit_call_name)
  store i32 65536, ptr @or_bit_call_cell
  %r1184 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1184 = icmp eq i32 %r1184, 20
  %m1184 = load i32, ptr @or_bit_call_cell
  %mok1184 = icmp eq i32 %m1184, 65568
  %ok1184 = and i1 %rok1184, %mok1184
  call void @check(i1 %ok1184, ptr @or_bit_call_name)
  store i32 65536, ptr @or_bit_call_cell
  %r1185 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1185 = icmp eq i32 %r1185, 20
  %m1185 = load i32, ptr @or_bit_call_cell
  %mok1185 = icmp eq i32 %m1185, 65568
  %ok1185 = and i1 %rok1185, %mok1185
  call void @check(i1 %ok1185, ptr @or_bit_call_name)
  store i32 65536, ptr @or_bit_call_cell
  %r1186 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1186 = icmp eq i32 %r1186, 20
  %m1186 = load i32, ptr @or_bit_call_cell
  %mok1186 = icmp eq i32 %m1186, 65568
  %ok1186 = and i1 %rok1186, %mok1186
  call void @check(i1 %ok1186, ptr @or_bit_call_name)
  store i32 65536, ptr @or_bit_call_cell
  %r1187 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1187 = icmp eq i32 %r1187, 20
  %m1187 = load i32, ptr @or_bit_call_cell
  %mok1187 = icmp eq i32 %m1187, 65568
  %ok1187 = and i1 %rok1187, %mok1187
  call void @check(i1 %ok1187, ptr @or_bit_call_name)
  store i32 65536, ptr @or_bit_call_cell
  %r1188 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1188 = icmp eq i32 %r1188, 20
  %m1188 = load i32, ptr @or_bit_call_cell
  %mok1188 = icmp eq i32 %m1188, 65568
  %ok1188 = and i1 %rok1188, %mok1188
  call void @check(i1 %ok1188, ptr @or_bit_call_name)
  store i32 2147483647, ptr @or_bit_call_cell
  %r1189 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1189 = icmp eq i32 %r1189, 10
  %m1189 = load i32, ptr @or_bit_call_cell
  %mok1189 = icmp eq i32 %m1189, 2147483647
  %ok1189 = and i1 %rok1189, %mok1189
  call void @check(i1 %ok1189, ptr @or_bit_call_name)
  store i32 2147483647, ptr @or_bit_call_cell
  %r1190 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1190 = icmp eq i32 %r1190, 10
  %m1190 = load i32, ptr @or_bit_call_cell
  %mok1190 = icmp eq i32 %m1190, 2147483647
  %ok1190 = and i1 %rok1190, %mok1190
  call void @check(i1 %ok1190, ptr @or_bit_call_name)
  store i32 2147483647, ptr @or_bit_call_cell
  %r1191 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1191 = icmp eq i32 %r1191, 10
  %m1191 = load i32, ptr @or_bit_call_cell
  %mok1191 = icmp eq i32 %m1191, 2147483647
  %ok1191 = and i1 %rok1191, %mok1191
  call void @check(i1 %ok1191, ptr @or_bit_call_name)
  store i32 2147483647, ptr @or_bit_call_cell
  %r1192 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1192 = icmp eq i32 %r1192, 10
  %m1192 = load i32, ptr @or_bit_call_cell
  %mok1192 = icmp eq i32 %m1192, 2147483647
  %ok1192 = and i1 %rok1192, %mok1192
  call void @check(i1 %ok1192, ptr @or_bit_call_name)
  store i32 2147483647, ptr @or_bit_call_cell
  %r1193 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1193 = icmp eq i32 %r1193, 10
  %m1193 = load i32, ptr @or_bit_call_cell
  %mok1193 = icmp eq i32 %m1193, 2147483647
  %ok1193 = and i1 %rok1193, %mok1193
  call void @check(i1 %ok1193, ptr @or_bit_call_name)
  store i32 2147483647, ptr @or_bit_call_cell
  %r1194 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1194 = icmp eq i32 %r1194, 10
  %m1194 = load i32, ptr @or_bit_call_cell
  %mok1194 = icmp eq i32 %m1194, 2147483647
  %ok1194 = and i1 %rok1194, %mok1194
  call void @check(i1 %ok1194, ptr @or_bit_call_name)
  store i32 -2147483648, ptr @or_bit_call_cell
  %r1195 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1195 = icmp eq i32 %r1195, 20
  %m1195 = load i32, ptr @or_bit_call_cell
  %mok1195 = icmp eq i32 %m1195, -2147483616
  %ok1195 = and i1 %rok1195, %mok1195
  call void @check(i1 %ok1195, ptr @or_bit_call_name)
  store i32 -2147483648, ptr @or_bit_call_cell
  %r1196 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1196 = icmp eq i32 %r1196, 20
  %m1196 = load i32, ptr @or_bit_call_cell
  %mok1196 = icmp eq i32 %m1196, -2147483616
  %ok1196 = and i1 %rok1196, %mok1196
  call void @check(i1 %ok1196, ptr @or_bit_call_name)
  store i32 -2147483648, ptr @or_bit_call_cell
  %r1197 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1197 = icmp eq i32 %r1197, 20
  %m1197 = load i32, ptr @or_bit_call_cell
  %mok1197 = icmp eq i32 %m1197, -2147483616
  %ok1197 = and i1 %rok1197, %mok1197
  call void @check(i1 %ok1197, ptr @or_bit_call_name)
  store i32 -2147483648, ptr @or_bit_call_cell
  %r1198 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1198 = icmp eq i32 %r1198, 20
  %m1198 = load i32, ptr @or_bit_call_cell
  %mok1198 = icmp eq i32 %m1198, -2147483616
  %ok1198 = and i1 %rok1198, %mok1198
  call void @check(i1 %ok1198, ptr @or_bit_call_name)
  store i32 -2147483648, ptr @or_bit_call_cell
  %r1199 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1199 = icmp eq i32 %r1199, 20
  %m1199 = load i32, ptr @or_bit_call_cell
  %mok1199 = icmp eq i32 %m1199, -2147483616
  %ok1199 = and i1 %rok1199, %mok1199
  call void @check(i1 %ok1199, ptr @or_bit_call_name)
  store i32 -2147483648, ptr @or_bit_call_cell
  %r1200 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1200 = icmp eq i32 %r1200, 20
  %m1200 = load i32, ptr @or_bit_call_cell
  %mok1200 = icmp eq i32 %m1200, -2147483616
  %ok1200 = and i1 %rok1200, %mok1200
  call void @check(i1 %ok1200, ptr @or_bit_call_name)
  store i32 -2147483647, ptr @or_bit_call_cell
  %r1201 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1201 = icmp eq i32 %r1201, 20
  %m1201 = load i32, ptr @or_bit_call_cell
  %mok1201 = icmp eq i32 %m1201, -2147483615
  %ok1201 = and i1 %rok1201, %mok1201
  call void @check(i1 %ok1201, ptr @or_bit_call_name)
  store i32 -2147483647, ptr @or_bit_call_cell
  %r1202 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1202 = icmp eq i32 %r1202, 20
  %m1202 = load i32, ptr @or_bit_call_cell
  %mok1202 = icmp eq i32 %m1202, -2147483615
  %ok1202 = and i1 %rok1202, %mok1202
  call void @check(i1 %ok1202, ptr @or_bit_call_name)
  store i32 -2147483647, ptr @or_bit_call_cell
  %r1203 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1203 = icmp eq i32 %r1203, 20
  %m1203 = load i32, ptr @or_bit_call_cell
  %mok1203 = icmp eq i32 %m1203, -2147483615
  %ok1203 = and i1 %rok1203, %mok1203
  call void @check(i1 %ok1203, ptr @or_bit_call_name)
  store i32 -2147483647, ptr @or_bit_call_cell
  %r1204 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1204 = icmp eq i32 %r1204, 20
  %m1204 = load i32, ptr @or_bit_call_cell
  %mok1204 = icmp eq i32 %m1204, -2147483615
  %ok1204 = and i1 %rok1204, %mok1204
  call void @check(i1 %ok1204, ptr @or_bit_call_name)
  store i32 -2147483647, ptr @or_bit_call_cell
  %r1205 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1205 = icmp eq i32 %r1205, 20
  %m1205 = load i32, ptr @or_bit_call_cell
  %mok1205 = icmp eq i32 %m1205, -2147483615
  %ok1205 = and i1 %rok1205, %mok1205
  call void @check(i1 %ok1205, ptr @or_bit_call_name)
  store i32 -2147483647, ptr @or_bit_call_cell
  %r1206 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1206 = icmp eq i32 %r1206, 20
  %m1206 = load i32, ptr @or_bit_call_cell
  %mok1206 = icmp eq i32 %m1206, -2147483615
  %ok1206 = and i1 %rok1206, %mok1206
  call void @check(i1 %ok1206, ptr @or_bit_call_name)
  store i32 -1, ptr @or_bit_call_cell
  %r1207 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 0, i1 false)
  %rok1207 = icmp eq i32 %r1207, 10
  %m1207 = load i32, ptr @or_bit_call_cell
  %mok1207 = icmp eq i32 %m1207, -1
  %ok1207 = and i1 %rok1207, %mok1207
  call void @check(i1 %ok1207, ptr @or_bit_call_name)
  store i32 -1, ptr @or_bit_call_cell
  %r1208 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2, i1 true)
  %rok1208 = icmp eq i32 %r1208, 10
  %m1208 = load i32, ptr @or_bit_call_cell
  %mok1208 = icmp eq i32 %m1208, -1
  %ok1208 = and i1 %rok1208, %mok1208
  call void @check(i1 %ok1208, ptr @or_bit_call_name)
  store i32 -1, ptr @or_bit_call_cell
  %r1209 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 32, i1 false)
  %rok1209 = icmp eq i32 %r1209, 10
  %m1209 = load i32, ptr @or_bit_call_cell
  %mok1209 = icmp eq i32 %m1209, -1
  %ok1209 = and i1 %rok1209, %mok1209
  call void @check(i1 %ok1209, ptr @or_bit_call_name)
  store i32 -1, ptr @or_bit_call_cell
  %r1210 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 512, i1 true)
  %rok1210 = icmp eq i32 %r1210, 10
  %m1210 = load i32, ptr @or_bit_call_cell
  %mok1210 = icmp eq i32 %m1210, -1
  %ok1210 = and i1 %rok1210, %mok1210
  call void @check(i1 %ok1210, ptr @or_bit_call_name)
  store i32 -1, ptr @or_bit_call_cell
  %r1211 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 2147483647, i1 false)
  %rok1211 = icmp eq i32 %r1211, 10
  %m1211 = load i32, ptr @or_bit_call_cell
  %mok1211 = icmp eq i32 %m1211, -1
  %ok1211 = and i1 %rok1211, %mok1211
  call void @check(i1 %ok1211, ptr @or_bit_call_name)
  store i32 -1, ptr @or_bit_call_cell
  %r1212 = call i32 @or_bit_call(ptr @or_bit_call_cell, i32 -2147483647, i1 true)
  %rok1212 = icmp eq i32 %r1212, 10
  %m1212 = load i32, ptr @or_bit_call_cell
  %mok1212 = icmp eq i32 %m1212, -1
  %ok1212 = and i1 %rok1212, %mok1212
  call void @check(i1 %ok1212, ptr @or_bit_call_name)
  store i32 0, ptr @or_bit_join_cell
  %r1213 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1213 = icmp eq i32 %r1213, 20
  %m1213 = load i32, ptr @or_bit_join_cell
  %mok1213 = icmp eq i32 %m1213, 32
  %ok1213 = and i1 %rok1213, %mok1213
  call void @check(i1 %ok1213, ptr @or_bit_join_name)
  store i32 0, ptr @or_bit_join_cell
  %r1214 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1214 = icmp eq i32 %r1214, 20
  %m1214 = load i32, ptr @or_bit_join_cell
  %mok1214 = icmp eq i32 %m1214, 32
  %ok1214 = and i1 %rok1214, %mok1214
  call void @check(i1 %ok1214, ptr @or_bit_join_name)
  store i32 0, ptr @or_bit_join_cell
  %r1215 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1215 = icmp eq i32 %r1215, 20
  %m1215 = load i32, ptr @or_bit_join_cell
  %mok1215 = icmp eq i32 %m1215, 32
  %ok1215 = and i1 %rok1215, %mok1215
  call void @check(i1 %ok1215, ptr @or_bit_join_name)
  store i32 0, ptr @or_bit_join_cell
  %r1216 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1216 = icmp eq i32 %r1216, 20
  %m1216 = load i32, ptr @or_bit_join_cell
  %mok1216 = icmp eq i32 %m1216, 32
  %ok1216 = and i1 %rok1216, %mok1216
  call void @check(i1 %ok1216, ptr @or_bit_join_name)
  store i32 0, ptr @or_bit_join_cell
  %r1217 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1217 = icmp eq i32 %r1217, 20
  %m1217 = load i32, ptr @or_bit_join_cell
  %mok1217 = icmp eq i32 %m1217, 32
  %ok1217 = and i1 %rok1217, %mok1217
  call void @check(i1 %ok1217, ptr @or_bit_join_name)
  store i32 0, ptr @or_bit_join_cell
  %r1218 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1218 = icmp eq i32 %r1218, 20
  %m1218 = load i32, ptr @or_bit_join_cell
  %mok1218 = icmp eq i32 %m1218, 32
  %ok1218 = and i1 %rok1218, %mok1218
  call void @check(i1 %ok1218, ptr @or_bit_join_name)
  store i32 1, ptr @or_bit_join_cell
  %r1219 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1219 = icmp eq i32 %r1219, 20
  %m1219 = load i32, ptr @or_bit_join_cell
  %mok1219 = icmp eq i32 %m1219, 33
  %ok1219 = and i1 %rok1219, %mok1219
  call void @check(i1 %ok1219, ptr @or_bit_join_name)
  store i32 1, ptr @or_bit_join_cell
  %r1220 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1220 = icmp eq i32 %r1220, 20
  %m1220 = load i32, ptr @or_bit_join_cell
  %mok1220 = icmp eq i32 %m1220, 33
  %ok1220 = and i1 %rok1220, %mok1220
  call void @check(i1 %ok1220, ptr @or_bit_join_name)
  store i32 1, ptr @or_bit_join_cell
  %r1221 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1221 = icmp eq i32 %r1221, 20
  %m1221 = load i32, ptr @or_bit_join_cell
  %mok1221 = icmp eq i32 %m1221, 33
  %ok1221 = and i1 %rok1221, %mok1221
  call void @check(i1 %ok1221, ptr @or_bit_join_name)
  store i32 1, ptr @or_bit_join_cell
  %r1222 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1222 = icmp eq i32 %r1222, 20
  %m1222 = load i32, ptr @or_bit_join_cell
  %mok1222 = icmp eq i32 %m1222, 33
  %ok1222 = and i1 %rok1222, %mok1222
  call void @check(i1 %ok1222, ptr @or_bit_join_name)
  store i32 1, ptr @or_bit_join_cell
  %r1223 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1223 = icmp eq i32 %r1223, 20
  %m1223 = load i32, ptr @or_bit_join_cell
  %mok1223 = icmp eq i32 %m1223, 33
  %ok1223 = and i1 %rok1223, %mok1223
  call void @check(i1 %ok1223, ptr @or_bit_join_name)
  store i32 1, ptr @or_bit_join_cell
  %r1224 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1224 = icmp eq i32 %r1224, 20
  %m1224 = load i32, ptr @or_bit_join_cell
  %mok1224 = icmp eq i32 %m1224, 33
  %ok1224 = and i1 %rok1224, %mok1224
  call void @check(i1 %ok1224, ptr @or_bit_join_name)
  store i32 2, ptr @or_bit_join_cell
  %r1225 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1225 = icmp eq i32 %r1225, 20
  %m1225 = load i32, ptr @or_bit_join_cell
  %mok1225 = icmp eq i32 %m1225, 34
  %ok1225 = and i1 %rok1225, %mok1225
  call void @check(i1 %ok1225, ptr @or_bit_join_name)
  store i32 2, ptr @or_bit_join_cell
  %r1226 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1226 = icmp eq i32 %r1226, 20
  %m1226 = load i32, ptr @or_bit_join_cell
  %mok1226 = icmp eq i32 %m1226, 34
  %ok1226 = and i1 %rok1226, %mok1226
  call void @check(i1 %ok1226, ptr @or_bit_join_name)
  store i32 2, ptr @or_bit_join_cell
  %r1227 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1227 = icmp eq i32 %r1227, 20
  %m1227 = load i32, ptr @or_bit_join_cell
  %mok1227 = icmp eq i32 %m1227, 34
  %ok1227 = and i1 %rok1227, %mok1227
  call void @check(i1 %ok1227, ptr @or_bit_join_name)
  store i32 2, ptr @or_bit_join_cell
  %r1228 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1228 = icmp eq i32 %r1228, 20
  %m1228 = load i32, ptr @or_bit_join_cell
  %mok1228 = icmp eq i32 %m1228, 34
  %ok1228 = and i1 %rok1228, %mok1228
  call void @check(i1 %ok1228, ptr @or_bit_join_name)
  store i32 2, ptr @or_bit_join_cell
  %r1229 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1229 = icmp eq i32 %r1229, 20
  %m1229 = load i32, ptr @or_bit_join_cell
  %mok1229 = icmp eq i32 %m1229, 34
  %ok1229 = and i1 %rok1229, %mok1229
  call void @check(i1 %ok1229, ptr @or_bit_join_name)
  store i32 2, ptr @or_bit_join_cell
  %r1230 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1230 = icmp eq i32 %r1230, 20
  %m1230 = load i32, ptr @or_bit_join_cell
  %mok1230 = icmp eq i32 %m1230, 34
  %ok1230 = and i1 %rok1230, %mok1230
  call void @check(i1 %ok1230, ptr @or_bit_join_name)
  store i32 5, ptr @or_bit_join_cell
  %r1231 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1231 = icmp eq i32 %r1231, 20
  %m1231 = load i32, ptr @or_bit_join_cell
  %mok1231 = icmp eq i32 %m1231, 37
  %ok1231 = and i1 %rok1231, %mok1231
  call void @check(i1 %ok1231, ptr @or_bit_join_name)
  store i32 5, ptr @or_bit_join_cell
  %r1232 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1232 = icmp eq i32 %r1232, 20
  %m1232 = load i32, ptr @or_bit_join_cell
  %mok1232 = icmp eq i32 %m1232, 37
  %ok1232 = and i1 %rok1232, %mok1232
  call void @check(i1 %ok1232, ptr @or_bit_join_name)
  store i32 5, ptr @or_bit_join_cell
  %r1233 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1233 = icmp eq i32 %r1233, 20
  %m1233 = load i32, ptr @or_bit_join_cell
  %mok1233 = icmp eq i32 %m1233, 37
  %ok1233 = and i1 %rok1233, %mok1233
  call void @check(i1 %ok1233, ptr @or_bit_join_name)
  store i32 5, ptr @or_bit_join_cell
  %r1234 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1234 = icmp eq i32 %r1234, 20
  %m1234 = load i32, ptr @or_bit_join_cell
  %mok1234 = icmp eq i32 %m1234, 37
  %ok1234 = and i1 %rok1234, %mok1234
  call void @check(i1 %ok1234, ptr @or_bit_join_name)
  store i32 5, ptr @or_bit_join_cell
  %r1235 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1235 = icmp eq i32 %r1235, 20
  %m1235 = load i32, ptr @or_bit_join_cell
  %mok1235 = icmp eq i32 %m1235, 37
  %ok1235 = and i1 %rok1235, %mok1235
  call void @check(i1 %ok1235, ptr @or_bit_join_name)
  store i32 5, ptr @or_bit_join_cell
  %r1236 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1236 = icmp eq i32 %r1236, 20
  %m1236 = load i32, ptr @or_bit_join_cell
  %mok1236 = icmp eq i32 %m1236, 37
  %ok1236 = and i1 %rok1236, %mok1236
  call void @check(i1 %ok1236, ptr @or_bit_join_name)
  store i32 32, ptr @or_bit_join_cell
  %r1237 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1237 = icmp eq i32 %r1237, 10
  %m1237 = load i32, ptr @or_bit_join_cell
  %mok1237 = icmp eq i32 %m1237, 32
  %ok1237 = and i1 %rok1237, %mok1237
  call void @check(i1 %ok1237, ptr @or_bit_join_name)
  store i32 32, ptr @or_bit_join_cell
  %r1238 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1238 = icmp eq i32 %r1238, 10
  %m1238 = load i32, ptr @or_bit_join_cell
  %mok1238 = icmp eq i32 %m1238, 32
  %ok1238 = and i1 %rok1238, %mok1238
  call void @check(i1 %ok1238, ptr @or_bit_join_name)
  store i32 32, ptr @or_bit_join_cell
  %r1239 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1239 = icmp eq i32 %r1239, 10
  %m1239 = load i32, ptr @or_bit_join_cell
  %mok1239 = icmp eq i32 %m1239, 32
  %ok1239 = and i1 %rok1239, %mok1239
  call void @check(i1 %ok1239, ptr @or_bit_join_name)
  store i32 32, ptr @or_bit_join_cell
  %r1240 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1240 = icmp eq i32 %r1240, 10
  %m1240 = load i32, ptr @or_bit_join_cell
  %mok1240 = icmp eq i32 %m1240, 32
  %ok1240 = and i1 %rok1240, %mok1240
  call void @check(i1 %ok1240, ptr @or_bit_join_name)
  store i32 32, ptr @or_bit_join_cell
  %r1241 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1241 = icmp eq i32 %r1241, 10
  %m1241 = load i32, ptr @or_bit_join_cell
  %mok1241 = icmp eq i32 %m1241, 32
  %ok1241 = and i1 %rok1241, %mok1241
  call void @check(i1 %ok1241, ptr @or_bit_join_name)
  store i32 32, ptr @or_bit_join_cell
  %r1242 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1242 = icmp eq i32 %r1242, 10
  %m1242 = load i32, ptr @or_bit_join_cell
  %mok1242 = icmp eq i32 %m1242, 32
  %ok1242 = and i1 %rok1242, %mok1242
  call void @check(i1 %ok1242, ptr @or_bit_join_name)
  store i32 35, ptr @or_bit_join_cell
  %r1243 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1243 = icmp eq i32 %r1243, 10
  %m1243 = load i32, ptr @or_bit_join_cell
  %mok1243 = icmp eq i32 %m1243, 35
  %ok1243 = and i1 %rok1243, %mok1243
  call void @check(i1 %ok1243, ptr @or_bit_join_name)
  store i32 35, ptr @or_bit_join_cell
  %r1244 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1244 = icmp eq i32 %r1244, 10
  %m1244 = load i32, ptr @or_bit_join_cell
  %mok1244 = icmp eq i32 %m1244, 35
  %ok1244 = and i1 %rok1244, %mok1244
  call void @check(i1 %ok1244, ptr @or_bit_join_name)
  store i32 35, ptr @or_bit_join_cell
  %r1245 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1245 = icmp eq i32 %r1245, 10
  %m1245 = load i32, ptr @or_bit_join_cell
  %mok1245 = icmp eq i32 %m1245, 35
  %ok1245 = and i1 %rok1245, %mok1245
  call void @check(i1 %ok1245, ptr @or_bit_join_name)
  store i32 35, ptr @or_bit_join_cell
  %r1246 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1246 = icmp eq i32 %r1246, 10
  %m1246 = load i32, ptr @or_bit_join_cell
  %mok1246 = icmp eq i32 %m1246, 35
  %ok1246 = and i1 %rok1246, %mok1246
  call void @check(i1 %ok1246, ptr @or_bit_join_name)
  store i32 35, ptr @or_bit_join_cell
  %r1247 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1247 = icmp eq i32 %r1247, 10
  %m1247 = load i32, ptr @or_bit_join_cell
  %mok1247 = icmp eq i32 %m1247, 35
  %ok1247 = and i1 %rok1247, %mok1247
  call void @check(i1 %ok1247, ptr @or_bit_join_name)
  store i32 35, ptr @or_bit_join_cell
  %r1248 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1248 = icmp eq i32 %r1248, 10
  %m1248 = load i32, ptr @or_bit_join_cell
  %mok1248 = icmp eq i32 %m1248, 35
  %ok1248 = and i1 %rok1248, %mok1248
  call void @check(i1 %ok1248, ptr @or_bit_join_name)
  store i32 512, ptr @or_bit_join_cell
  %r1249 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1249 = icmp eq i32 %r1249, 20
  %m1249 = load i32, ptr @or_bit_join_cell
  %mok1249 = icmp eq i32 %m1249, 544
  %ok1249 = and i1 %rok1249, %mok1249
  call void @check(i1 %ok1249, ptr @or_bit_join_name)
  store i32 512, ptr @or_bit_join_cell
  %r1250 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1250 = icmp eq i32 %r1250, 20
  %m1250 = load i32, ptr @or_bit_join_cell
  %mok1250 = icmp eq i32 %m1250, 544
  %ok1250 = and i1 %rok1250, %mok1250
  call void @check(i1 %ok1250, ptr @or_bit_join_name)
  store i32 512, ptr @or_bit_join_cell
  %r1251 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1251 = icmp eq i32 %r1251, 20
  %m1251 = load i32, ptr @or_bit_join_cell
  %mok1251 = icmp eq i32 %m1251, 544
  %ok1251 = and i1 %rok1251, %mok1251
  call void @check(i1 %ok1251, ptr @or_bit_join_name)
  store i32 512, ptr @or_bit_join_cell
  %r1252 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1252 = icmp eq i32 %r1252, 20
  %m1252 = load i32, ptr @or_bit_join_cell
  %mok1252 = icmp eq i32 %m1252, 544
  %ok1252 = and i1 %rok1252, %mok1252
  call void @check(i1 %ok1252, ptr @or_bit_join_name)
  store i32 512, ptr @or_bit_join_cell
  %r1253 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1253 = icmp eq i32 %r1253, 20
  %m1253 = load i32, ptr @or_bit_join_cell
  %mok1253 = icmp eq i32 %m1253, 544
  %ok1253 = and i1 %rok1253, %mok1253
  call void @check(i1 %ok1253, ptr @or_bit_join_name)
  store i32 512, ptr @or_bit_join_cell
  %r1254 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1254 = icmp eq i32 %r1254, 20
  %m1254 = load i32, ptr @or_bit_join_cell
  %mok1254 = icmp eq i32 %m1254, 544
  %ok1254 = and i1 %rok1254, %mok1254
  call void @check(i1 %ok1254, ptr @or_bit_join_name)
  store i32 65536, ptr @or_bit_join_cell
  %r1255 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1255 = icmp eq i32 %r1255, 20
  %m1255 = load i32, ptr @or_bit_join_cell
  %mok1255 = icmp eq i32 %m1255, 65568
  %ok1255 = and i1 %rok1255, %mok1255
  call void @check(i1 %ok1255, ptr @or_bit_join_name)
  store i32 65536, ptr @or_bit_join_cell
  %r1256 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1256 = icmp eq i32 %r1256, 20
  %m1256 = load i32, ptr @or_bit_join_cell
  %mok1256 = icmp eq i32 %m1256, 65568
  %ok1256 = and i1 %rok1256, %mok1256
  call void @check(i1 %ok1256, ptr @or_bit_join_name)
  store i32 65536, ptr @or_bit_join_cell
  %r1257 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1257 = icmp eq i32 %r1257, 20
  %m1257 = load i32, ptr @or_bit_join_cell
  %mok1257 = icmp eq i32 %m1257, 65568
  %ok1257 = and i1 %rok1257, %mok1257
  call void @check(i1 %ok1257, ptr @or_bit_join_name)
  store i32 65536, ptr @or_bit_join_cell
  %r1258 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1258 = icmp eq i32 %r1258, 20
  %m1258 = load i32, ptr @or_bit_join_cell
  %mok1258 = icmp eq i32 %m1258, 65568
  %ok1258 = and i1 %rok1258, %mok1258
  call void @check(i1 %ok1258, ptr @or_bit_join_name)
  store i32 65536, ptr @or_bit_join_cell
  %r1259 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1259 = icmp eq i32 %r1259, 20
  %m1259 = load i32, ptr @or_bit_join_cell
  %mok1259 = icmp eq i32 %m1259, 65568
  %ok1259 = and i1 %rok1259, %mok1259
  call void @check(i1 %ok1259, ptr @or_bit_join_name)
  store i32 65536, ptr @or_bit_join_cell
  %r1260 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1260 = icmp eq i32 %r1260, 20
  %m1260 = load i32, ptr @or_bit_join_cell
  %mok1260 = icmp eq i32 %m1260, 65568
  %ok1260 = and i1 %rok1260, %mok1260
  call void @check(i1 %ok1260, ptr @or_bit_join_name)
  store i32 2147483647, ptr @or_bit_join_cell
  %r1261 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1261 = icmp eq i32 %r1261, 10
  %m1261 = load i32, ptr @or_bit_join_cell
  %mok1261 = icmp eq i32 %m1261, 2147483647
  %ok1261 = and i1 %rok1261, %mok1261
  call void @check(i1 %ok1261, ptr @or_bit_join_name)
  store i32 2147483647, ptr @or_bit_join_cell
  %r1262 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1262 = icmp eq i32 %r1262, 10
  %m1262 = load i32, ptr @or_bit_join_cell
  %mok1262 = icmp eq i32 %m1262, 2147483647
  %ok1262 = and i1 %rok1262, %mok1262
  call void @check(i1 %ok1262, ptr @or_bit_join_name)
  store i32 2147483647, ptr @or_bit_join_cell
  %r1263 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1263 = icmp eq i32 %r1263, 10
  %m1263 = load i32, ptr @or_bit_join_cell
  %mok1263 = icmp eq i32 %m1263, 2147483647
  %ok1263 = and i1 %rok1263, %mok1263
  call void @check(i1 %ok1263, ptr @or_bit_join_name)
  store i32 2147483647, ptr @or_bit_join_cell
  %r1264 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1264 = icmp eq i32 %r1264, 10
  %m1264 = load i32, ptr @or_bit_join_cell
  %mok1264 = icmp eq i32 %m1264, 2147483647
  %ok1264 = and i1 %rok1264, %mok1264
  call void @check(i1 %ok1264, ptr @or_bit_join_name)
  store i32 2147483647, ptr @or_bit_join_cell
  %r1265 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1265 = icmp eq i32 %r1265, 10
  %m1265 = load i32, ptr @or_bit_join_cell
  %mok1265 = icmp eq i32 %m1265, 2147483647
  %ok1265 = and i1 %rok1265, %mok1265
  call void @check(i1 %ok1265, ptr @or_bit_join_name)
  store i32 2147483647, ptr @or_bit_join_cell
  %r1266 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1266 = icmp eq i32 %r1266, 10
  %m1266 = load i32, ptr @or_bit_join_cell
  %mok1266 = icmp eq i32 %m1266, 2147483647
  %ok1266 = and i1 %rok1266, %mok1266
  call void @check(i1 %ok1266, ptr @or_bit_join_name)
  store i32 -2147483648, ptr @or_bit_join_cell
  %r1267 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1267 = icmp eq i32 %r1267, 20
  %m1267 = load i32, ptr @or_bit_join_cell
  %mok1267 = icmp eq i32 %m1267, -2147483616
  %ok1267 = and i1 %rok1267, %mok1267
  call void @check(i1 %ok1267, ptr @or_bit_join_name)
  store i32 -2147483648, ptr @or_bit_join_cell
  %r1268 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1268 = icmp eq i32 %r1268, 20
  %m1268 = load i32, ptr @or_bit_join_cell
  %mok1268 = icmp eq i32 %m1268, -2147483616
  %ok1268 = and i1 %rok1268, %mok1268
  call void @check(i1 %ok1268, ptr @or_bit_join_name)
  store i32 -2147483648, ptr @or_bit_join_cell
  %r1269 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1269 = icmp eq i32 %r1269, 20
  %m1269 = load i32, ptr @or_bit_join_cell
  %mok1269 = icmp eq i32 %m1269, -2147483616
  %ok1269 = and i1 %rok1269, %mok1269
  call void @check(i1 %ok1269, ptr @or_bit_join_name)
  store i32 -2147483648, ptr @or_bit_join_cell
  %r1270 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1270 = icmp eq i32 %r1270, 20
  %m1270 = load i32, ptr @or_bit_join_cell
  %mok1270 = icmp eq i32 %m1270, -2147483616
  %ok1270 = and i1 %rok1270, %mok1270
  call void @check(i1 %ok1270, ptr @or_bit_join_name)
  store i32 -2147483648, ptr @or_bit_join_cell
  %r1271 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1271 = icmp eq i32 %r1271, 20
  %m1271 = load i32, ptr @or_bit_join_cell
  %mok1271 = icmp eq i32 %m1271, -2147483616
  %ok1271 = and i1 %rok1271, %mok1271
  call void @check(i1 %ok1271, ptr @or_bit_join_name)
  store i32 -2147483648, ptr @or_bit_join_cell
  %r1272 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1272 = icmp eq i32 %r1272, 20
  %m1272 = load i32, ptr @or_bit_join_cell
  %mok1272 = icmp eq i32 %m1272, -2147483616
  %ok1272 = and i1 %rok1272, %mok1272
  call void @check(i1 %ok1272, ptr @or_bit_join_name)
  store i32 -2147483647, ptr @or_bit_join_cell
  %r1273 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1273 = icmp eq i32 %r1273, 20
  %m1273 = load i32, ptr @or_bit_join_cell
  %mok1273 = icmp eq i32 %m1273, -2147483615
  %ok1273 = and i1 %rok1273, %mok1273
  call void @check(i1 %ok1273, ptr @or_bit_join_name)
  store i32 -2147483647, ptr @or_bit_join_cell
  %r1274 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1274 = icmp eq i32 %r1274, 20
  %m1274 = load i32, ptr @or_bit_join_cell
  %mok1274 = icmp eq i32 %m1274, -2147483615
  %ok1274 = and i1 %rok1274, %mok1274
  call void @check(i1 %ok1274, ptr @or_bit_join_name)
  store i32 -2147483647, ptr @or_bit_join_cell
  %r1275 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1275 = icmp eq i32 %r1275, 20
  %m1275 = load i32, ptr @or_bit_join_cell
  %mok1275 = icmp eq i32 %m1275, -2147483615
  %ok1275 = and i1 %rok1275, %mok1275
  call void @check(i1 %ok1275, ptr @or_bit_join_name)
  store i32 -2147483647, ptr @or_bit_join_cell
  %r1276 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1276 = icmp eq i32 %r1276, 20
  %m1276 = load i32, ptr @or_bit_join_cell
  %mok1276 = icmp eq i32 %m1276, -2147483615
  %ok1276 = and i1 %rok1276, %mok1276
  call void @check(i1 %ok1276, ptr @or_bit_join_name)
  store i32 -2147483647, ptr @or_bit_join_cell
  %r1277 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1277 = icmp eq i32 %r1277, 20
  %m1277 = load i32, ptr @or_bit_join_cell
  %mok1277 = icmp eq i32 %m1277, -2147483615
  %ok1277 = and i1 %rok1277, %mok1277
  call void @check(i1 %ok1277, ptr @or_bit_join_name)
  store i32 -2147483647, ptr @or_bit_join_cell
  %r1278 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1278 = icmp eq i32 %r1278, 20
  %m1278 = load i32, ptr @or_bit_join_cell
  %mok1278 = icmp eq i32 %m1278, -2147483615
  %ok1278 = and i1 %rok1278, %mok1278
  call void @check(i1 %ok1278, ptr @or_bit_join_name)
  store i32 -1, ptr @or_bit_join_cell
  %r1279 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 0, i1 false)
  %rok1279 = icmp eq i32 %r1279, 10
  %m1279 = load i32, ptr @or_bit_join_cell
  %mok1279 = icmp eq i32 %m1279, -1
  %ok1279 = and i1 %rok1279, %mok1279
  call void @check(i1 %ok1279, ptr @or_bit_join_name)
  store i32 -1, ptr @or_bit_join_cell
  %r1280 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2, i1 true)
  %rok1280 = icmp eq i32 %r1280, 10
  %m1280 = load i32, ptr @or_bit_join_cell
  %mok1280 = icmp eq i32 %m1280, -1
  %ok1280 = and i1 %rok1280, %mok1280
  call void @check(i1 %ok1280, ptr @or_bit_join_name)
  store i32 -1, ptr @or_bit_join_cell
  %r1281 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 32, i1 false)
  %rok1281 = icmp eq i32 %r1281, 10
  %m1281 = load i32, ptr @or_bit_join_cell
  %mok1281 = icmp eq i32 %m1281, -1
  %ok1281 = and i1 %rok1281, %mok1281
  call void @check(i1 %ok1281, ptr @or_bit_join_name)
  store i32 -1, ptr @or_bit_join_cell
  %r1282 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 512, i1 true)
  %rok1282 = icmp eq i32 %r1282, 10
  %m1282 = load i32, ptr @or_bit_join_cell
  %mok1282 = icmp eq i32 %m1282, -1
  %ok1282 = and i1 %rok1282, %mok1282
  call void @check(i1 %ok1282, ptr @or_bit_join_name)
  store i32 -1, ptr @or_bit_join_cell
  %r1283 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 2147483647, i1 false)
  %rok1283 = icmp eq i32 %r1283, 10
  %m1283 = load i32, ptr @or_bit_join_cell
  %mok1283 = icmp eq i32 %m1283, -1
  %ok1283 = and i1 %rok1283, %mok1283
  call void @check(i1 %ok1283, ptr @or_bit_join_name)
  store i32 -1, ptr @or_bit_join_cell
  %r1284 = call i32 @or_bit_join(ptr @or_bit_join_cell, i32 -2147483647, i1 true)
  %rok1284 = icmp eq i32 %r1284, 10
  %m1284 = load i32, ptr @or_bit_join_cell
  %mok1284 = icmp eq i32 %m1284, -1
  %ok1284 = and i1 %rok1284, %mok1284
  call void @check(i1 %ok1284, ptr @or_bit_join_name)
  store i32 0, ptr @or_bit_twice_cell
  %r1285 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1285 = icmp eq i32 %r1285, 20
  %m1285 = load i32, ptr @or_bit_twice_cell
  %mok1285 = icmp eq i32 %m1285, 32
  %ok1285 = and i1 %rok1285, %mok1285
  call void @check(i1 %ok1285, ptr @or_bit_twice_name)
  store i32 0, ptr @or_bit_twice_cell
  %r1286 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1286 = icmp eq i32 %r1286, 20
  %m1286 = load i32, ptr @or_bit_twice_cell
  %mok1286 = icmp eq i32 %m1286, 32
  %ok1286 = and i1 %rok1286, %mok1286
  call void @check(i1 %ok1286, ptr @or_bit_twice_name)
  store i32 0, ptr @or_bit_twice_cell
  %r1287 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1287 = icmp eq i32 %r1287, 20
  %m1287 = load i32, ptr @or_bit_twice_cell
  %mok1287 = icmp eq i32 %m1287, 32
  %ok1287 = and i1 %rok1287, %mok1287
  call void @check(i1 %ok1287, ptr @or_bit_twice_name)
  store i32 0, ptr @or_bit_twice_cell
  %r1288 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1288 = icmp eq i32 %r1288, 20
  %m1288 = load i32, ptr @or_bit_twice_cell
  %mok1288 = icmp eq i32 %m1288, 32
  %ok1288 = and i1 %rok1288, %mok1288
  call void @check(i1 %ok1288, ptr @or_bit_twice_name)
  store i32 0, ptr @or_bit_twice_cell
  %r1289 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1289 = icmp eq i32 %r1289, 20
  %m1289 = load i32, ptr @or_bit_twice_cell
  %mok1289 = icmp eq i32 %m1289, 32
  %ok1289 = and i1 %rok1289, %mok1289
  call void @check(i1 %ok1289, ptr @or_bit_twice_name)
  store i32 0, ptr @or_bit_twice_cell
  %r1290 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1290 = icmp eq i32 %r1290, 20
  %m1290 = load i32, ptr @or_bit_twice_cell
  %mok1290 = icmp eq i32 %m1290, 32
  %ok1290 = and i1 %rok1290, %mok1290
  call void @check(i1 %ok1290, ptr @or_bit_twice_name)
  store i32 1, ptr @or_bit_twice_cell
  %r1291 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1291 = icmp eq i32 %r1291, 20
  %m1291 = load i32, ptr @or_bit_twice_cell
  %mok1291 = icmp eq i32 %m1291, 33
  %ok1291 = and i1 %rok1291, %mok1291
  call void @check(i1 %ok1291, ptr @or_bit_twice_name)
  store i32 1, ptr @or_bit_twice_cell
  %r1292 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1292 = icmp eq i32 %r1292, 20
  %m1292 = load i32, ptr @or_bit_twice_cell
  %mok1292 = icmp eq i32 %m1292, 33
  %ok1292 = and i1 %rok1292, %mok1292
  call void @check(i1 %ok1292, ptr @or_bit_twice_name)
  store i32 1, ptr @or_bit_twice_cell
  %r1293 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1293 = icmp eq i32 %r1293, 20
  %m1293 = load i32, ptr @or_bit_twice_cell
  %mok1293 = icmp eq i32 %m1293, 33
  %ok1293 = and i1 %rok1293, %mok1293
  call void @check(i1 %ok1293, ptr @or_bit_twice_name)
  store i32 1, ptr @or_bit_twice_cell
  %r1294 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1294 = icmp eq i32 %r1294, 20
  %m1294 = load i32, ptr @or_bit_twice_cell
  %mok1294 = icmp eq i32 %m1294, 33
  %ok1294 = and i1 %rok1294, %mok1294
  call void @check(i1 %ok1294, ptr @or_bit_twice_name)
  store i32 1, ptr @or_bit_twice_cell
  %r1295 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1295 = icmp eq i32 %r1295, 20
  %m1295 = load i32, ptr @or_bit_twice_cell
  %mok1295 = icmp eq i32 %m1295, 33
  %ok1295 = and i1 %rok1295, %mok1295
  call void @check(i1 %ok1295, ptr @or_bit_twice_name)
  store i32 1, ptr @or_bit_twice_cell
  %r1296 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1296 = icmp eq i32 %r1296, 20
  %m1296 = load i32, ptr @or_bit_twice_cell
  %mok1296 = icmp eq i32 %m1296, 33
  %ok1296 = and i1 %rok1296, %mok1296
  call void @check(i1 %ok1296, ptr @or_bit_twice_name)
  store i32 2, ptr @or_bit_twice_cell
  %r1297 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1297 = icmp eq i32 %r1297, 20
  %m1297 = load i32, ptr @or_bit_twice_cell
  %mok1297 = icmp eq i32 %m1297, 34
  %ok1297 = and i1 %rok1297, %mok1297
  call void @check(i1 %ok1297, ptr @or_bit_twice_name)
  store i32 2, ptr @or_bit_twice_cell
  %r1298 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1298 = icmp eq i32 %r1298, 20
  %m1298 = load i32, ptr @or_bit_twice_cell
  %mok1298 = icmp eq i32 %m1298, 34
  %ok1298 = and i1 %rok1298, %mok1298
  call void @check(i1 %ok1298, ptr @or_bit_twice_name)
  store i32 2, ptr @or_bit_twice_cell
  %r1299 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1299 = icmp eq i32 %r1299, 20
  %m1299 = load i32, ptr @or_bit_twice_cell
  %mok1299 = icmp eq i32 %m1299, 34
  %ok1299 = and i1 %rok1299, %mok1299
  call void @check(i1 %ok1299, ptr @or_bit_twice_name)
  store i32 2, ptr @or_bit_twice_cell
  %r1300 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1300 = icmp eq i32 %r1300, 20
  %m1300 = load i32, ptr @or_bit_twice_cell
  %mok1300 = icmp eq i32 %m1300, 34
  %ok1300 = and i1 %rok1300, %mok1300
  call void @check(i1 %ok1300, ptr @or_bit_twice_name)
  store i32 2, ptr @or_bit_twice_cell
  %r1301 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1301 = icmp eq i32 %r1301, 20
  %m1301 = load i32, ptr @or_bit_twice_cell
  %mok1301 = icmp eq i32 %m1301, 34
  %ok1301 = and i1 %rok1301, %mok1301
  call void @check(i1 %ok1301, ptr @or_bit_twice_name)
  store i32 2, ptr @or_bit_twice_cell
  %r1302 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1302 = icmp eq i32 %r1302, 20
  %m1302 = load i32, ptr @or_bit_twice_cell
  %mok1302 = icmp eq i32 %m1302, 34
  %ok1302 = and i1 %rok1302, %mok1302
  call void @check(i1 %ok1302, ptr @or_bit_twice_name)
  store i32 5, ptr @or_bit_twice_cell
  %r1303 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1303 = icmp eq i32 %r1303, 20
  %m1303 = load i32, ptr @or_bit_twice_cell
  %mok1303 = icmp eq i32 %m1303, 37
  %ok1303 = and i1 %rok1303, %mok1303
  call void @check(i1 %ok1303, ptr @or_bit_twice_name)
  store i32 5, ptr @or_bit_twice_cell
  %r1304 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1304 = icmp eq i32 %r1304, 20
  %m1304 = load i32, ptr @or_bit_twice_cell
  %mok1304 = icmp eq i32 %m1304, 37
  %ok1304 = and i1 %rok1304, %mok1304
  call void @check(i1 %ok1304, ptr @or_bit_twice_name)
  store i32 5, ptr @or_bit_twice_cell
  %r1305 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1305 = icmp eq i32 %r1305, 20
  %m1305 = load i32, ptr @or_bit_twice_cell
  %mok1305 = icmp eq i32 %m1305, 37
  %ok1305 = and i1 %rok1305, %mok1305
  call void @check(i1 %ok1305, ptr @or_bit_twice_name)
  store i32 5, ptr @or_bit_twice_cell
  %r1306 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1306 = icmp eq i32 %r1306, 20
  %m1306 = load i32, ptr @or_bit_twice_cell
  %mok1306 = icmp eq i32 %m1306, 37
  %ok1306 = and i1 %rok1306, %mok1306
  call void @check(i1 %ok1306, ptr @or_bit_twice_name)
  store i32 5, ptr @or_bit_twice_cell
  %r1307 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1307 = icmp eq i32 %r1307, 20
  %m1307 = load i32, ptr @or_bit_twice_cell
  %mok1307 = icmp eq i32 %m1307, 37
  %ok1307 = and i1 %rok1307, %mok1307
  call void @check(i1 %ok1307, ptr @or_bit_twice_name)
  store i32 5, ptr @or_bit_twice_cell
  %r1308 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1308 = icmp eq i32 %r1308, 20
  %m1308 = load i32, ptr @or_bit_twice_cell
  %mok1308 = icmp eq i32 %m1308, 37
  %ok1308 = and i1 %rok1308, %mok1308
  call void @check(i1 %ok1308, ptr @or_bit_twice_name)
  store i32 32, ptr @or_bit_twice_cell
  %r1309 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1309 = icmp eq i32 %r1309, 10
  %m1309 = load i32, ptr @or_bit_twice_cell
  %mok1309 = icmp eq i32 %m1309, 32
  %ok1309 = and i1 %rok1309, %mok1309
  call void @check(i1 %ok1309, ptr @or_bit_twice_name)
  store i32 32, ptr @or_bit_twice_cell
  %r1310 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1310 = icmp eq i32 %r1310, 10
  %m1310 = load i32, ptr @or_bit_twice_cell
  %mok1310 = icmp eq i32 %m1310, 32
  %ok1310 = and i1 %rok1310, %mok1310
  call void @check(i1 %ok1310, ptr @or_bit_twice_name)
  store i32 32, ptr @or_bit_twice_cell
  %r1311 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1311 = icmp eq i32 %r1311, 10
  %m1311 = load i32, ptr @or_bit_twice_cell
  %mok1311 = icmp eq i32 %m1311, 32
  %ok1311 = and i1 %rok1311, %mok1311
  call void @check(i1 %ok1311, ptr @or_bit_twice_name)
  store i32 32, ptr @or_bit_twice_cell
  %r1312 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1312 = icmp eq i32 %r1312, 10
  %m1312 = load i32, ptr @or_bit_twice_cell
  %mok1312 = icmp eq i32 %m1312, 32
  %ok1312 = and i1 %rok1312, %mok1312
  call void @check(i1 %ok1312, ptr @or_bit_twice_name)
  store i32 32, ptr @or_bit_twice_cell
  %r1313 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1313 = icmp eq i32 %r1313, 10
  %m1313 = load i32, ptr @or_bit_twice_cell
  %mok1313 = icmp eq i32 %m1313, 32
  %ok1313 = and i1 %rok1313, %mok1313
  call void @check(i1 %ok1313, ptr @or_bit_twice_name)
  store i32 32, ptr @or_bit_twice_cell
  %r1314 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1314 = icmp eq i32 %r1314, 10
  %m1314 = load i32, ptr @or_bit_twice_cell
  %mok1314 = icmp eq i32 %m1314, 32
  %ok1314 = and i1 %rok1314, %mok1314
  call void @check(i1 %ok1314, ptr @or_bit_twice_name)
  store i32 35, ptr @or_bit_twice_cell
  %r1315 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1315 = icmp eq i32 %r1315, 10
  %m1315 = load i32, ptr @or_bit_twice_cell
  %mok1315 = icmp eq i32 %m1315, 35
  %ok1315 = and i1 %rok1315, %mok1315
  call void @check(i1 %ok1315, ptr @or_bit_twice_name)
  store i32 35, ptr @or_bit_twice_cell
  %r1316 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1316 = icmp eq i32 %r1316, 10
  %m1316 = load i32, ptr @or_bit_twice_cell
  %mok1316 = icmp eq i32 %m1316, 35
  %ok1316 = and i1 %rok1316, %mok1316
  call void @check(i1 %ok1316, ptr @or_bit_twice_name)
  store i32 35, ptr @or_bit_twice_cell
  %r1317 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1317 = icmp eq i32 %r1317, 10
  %m1317 = load i32, ptr @or_bit_twice_cell
  %mok1317 = icmp eq i32 %m1317, 35
  %ok1317 = and i1 %rok1317, %mok1317
  call void @check(i1 %ok1317, ptr @or_bit_twice_name)
  store i32 35, ptr @or_bit_twice_cell
  %r1318 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1318 = icmp eq i32 %r1318, 10
  %m1318 = load i32, ptr @or_bit_twice_cell
  %mok1318 = icmp eq i32 %m1318, 35
  %ok1318 = and i1 %rok1318, %mok1318
  call void @check(i1 %ok1318, ptr @or_bit_twice_name)
  store i32 35, ptr @or_bit_twice_cell
  %r1319 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1319 = icmp eq i32 %r1319, 10
  %m1319 = load i32, ptr @or_bit_twice_cell
  %mok1319 = icmp eq i32 %m1319, 35
  %ok1319 = and i1 %rok1319, %mok1319
  call void @check(i1 %ok1319, ptr @or_bit_twice_name)
  store i32 35, ptr @or_bit_twice_cell
  %r1320 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1320 = icmp eq i32 %r1320, 10
  %m1320 = load i32, ptr @or_bit_twice_cell
  %mok1320 = icmp eq i32 %m1320, 35
  %ok1320 = and i1 %rok1320, %mok1320
  call void @check(i1 %ok1320, ptr @or_bit_twice_name)
  store i32 512, ptr @or_bit_twice_cell
  %r1321 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1321 = icmp eq i32 %r1321, 20
  %m1321 = load i32, ptr @or_bit_twice_cell
  %mok1321 = icmp eq i32 %m1321, 544
  %ok1321 = and i1 %rok1321, %mok1321
  call void @check(i1 %ok1321, ptr @or_bit_twice_name)
  store i32 512, ptr @or_bit_twice_cell
  %r1322 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1322 = icmp eq i32 %r1322, 20
  %m1322 = load i32, ptr @or_bit_twice_cell
  %mok1322 = icmp eq i32 %m1322, 544
  %ok1322 = and i1 %rok1322, %mok1322
  call void @check(i1 %ok1322, ptr @or_bit_twice_name)
  store i32 512, ptr @or_bit_twice_cell
  %r1323 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1323 = icmp eq i32 %r1323, 20
  %m1323 = load i32, ptr @or_bit_twice_cell
  %mok1323 = icmp eq i32 %m1323, 544
  %ok1323 = and i1 %rok1323, %mok1323
  call void @check(i1 %ok1323, ptr @or_bit_twice_name)
  store i32 512, ptr @or_bit_twice_cell
  %r1324 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1324 = icmp eq i32 %r1324, 20
  %m1324 = load i32, ptr @or_bit_twice_cell
  %mok1324 = icmp eq i32 %m1324, 544
  %ok1324 = and i1 %rok1324, %mok1324
  call void @check(i1 %ok1324, ptr @or_bit_twice_name)
  store i32 512, ptr @or_bit_twice_cell
  %r1325 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1325 = icmp eq i32 %r1325, 20
  %m1325 = load i32, ptr @or_bit_twice_cell
  %mok1325 = icmp eq i32 %m1325, 544
  %ok1325 = and i1 %rok1325, %mok1325
  call void @check(i1 %ok1325, ptr @or_bit_twice_name)
  store i32 512, ptr @or_bit_twice_cell
  %r1326 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1326 = icmp eq i32 %r1326, 20
  %m1326 = load i32, ptr @or_bit_twice_cell
  %mok1326 = icmp eq i32 %m1326, 544
  %ok1326 = and i1 %rok1326, %mok1326
  call void @check(i1 %ok1326, ptr @or_bit_twice_name)
  store i32 65536, ptr @or_bit_twice_cell
  %r1327 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1327 = icmp eq i32 %r1327, 20
  %m1327 = load i32, ptr @or_bit_twice_cell
  %mok1327 = icmp eq i32 %m1327, 65568
  %ok1327 = and i1 %rok1327, %mok1327
  call void @check(i1 %ok1327, ptr @or_bit_twice_name)
  store i32 65536, ptr @or_bit_twice_cell
  %r1328 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1328 = icmp eq i32 %r1328, 20
  %m1328 = load i32, ptr @or_bit_twice_cell
  %mok1328 = icmp eq i32 %m1328, 65568
  %ok1328 = and i1 %rok1328, %mok1328
  call void @check(i1 %ok1328, ptr @or_bit_twice_name)
  store i32 65536, ptr @or_bit_twice_cell
  %r1329 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1329 = icmp eq i32 %r1329, 20
  %m1329 = load i32, ptr @or_bit_twice_cell
  %mok1329 = icmp eq i32 %m1329, 65568
  %ok1329 = and i1 %rok1329, %mok1329
  call void @check(i1 %ok1329, ptr @or_bit_twice_name)
  store i32 65536, ptr @or_bit_twice_cell
  %r1330 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1330 = icmp eq i32 %r1330, 20
  %m1330 = load i32, ptr @or_bit_twice_cell
  %mok1330 = icmp eq i32 %m1330, 65568
  %ok1330 = and i1 %rok1330, %mok1330
  call void @check(i1 %ok1330, ptr @or_bit_twice_name)
  store i32 65536, ptr @or_bit_twice_cell
  %r1331 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1331 = icmp eq i32 %r1331, 20
  %m1331 = load i32, ptr @or_bit_twice_cell
  %mok1331 = icmp eq i32 %m1331, 65568
  %ok1331 = and i1 %rok1331, %mok1331
  call void @check(i1 %ok1331, ptr @or_bit_twice_name)
  store i32 65536, ptr @or_bit_twice_cell
  %r1332 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1332 = icmp eq i32 %r1332, 20
  %m1332 = load i32, ptr @or_bit_twice_cell
  %mok1332 = icmp eq i32 %m1332, 65568
  %ok1332 = and i1 %rok1332, %mok1332
  call void @check(i1 %ok1332, ptr @or_bit_twice_name)
  store i32 2147483647, ptr @or_bit_twice_cell
  %r1333 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1333 = icmp eq i32 %r1333, 10
  %m1333 = load i32, ptr @or_bit_twice_cell
  %mok1333 = icmp eq i32 %m1333, 2147483647
  %ok1333 = and i1 %rok1333, %mok1333
  call void @check(i1 %ok1333, ptr @or_bit_twice_name)
  store i32 2147483647, ptr @or_bit_twice_cell
  %r1334 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1334 = icmp eq i32 %r1334, 10
  %m1334 = load i32, ptr @or_bit_twice_cell
  %mok1334 = icmp eq i32 %m1334, 2147483647
  %ok1334 = and i1 %rok1334, %mok1334
  call void @check(i1 %ok1334, ptr @or_bit_twice_name)
  store i32 2147483647, ptr @or_bit_twice_cell
  %r1335 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1335 = icmp eq i32 %r1335, 10
  %m1335 = load i32, ptr @or_bit_twice_cell
  %mok1335 = icmp eq i32 %m1335, 2147483647
  %ok1335 = and i1 %rok1335, %mok1335
  call void @check(i1 %ok1335, ptr @or_bit_twice_name)
  store i32 2147483647, ptr @or_bit_twice_cell
  %r1336 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1336 = icmp eq i32 %r1336, 10
  %m1336 = load i32, ptr @or_bit_twice_cell
  %mok1336 = icmp eq i32 %m1336, 2147483647
  %ok1336 = and i1 %rok1336, %mok1336
  call void @check(i1 %ok1336, ptr @or_bit_twice_name)
  store i32 2147483647, ptr @or_bit_twice_cell
  %r1337 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1337 = icmp eq i32 %r1337, 10
  %m1337 = load i32, ptr @or_bit_twice_cell
  %mok1337 = icmp eq i32 %m1337, 2147483647
  %ok1337 = and i1 %rok1337, %mok1337
  call void @check(i1 %ok1337, ptr @or_bit_twice_name)
  store i32 2147483647, ptr @or_bit_twice_cell
  %r1338 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1338 = icmp eq i32 %r1338, 10
  %m1338 = load i32, ptr @or_bit_twice_cell
  %mok1338 = icmp eq i32 %m1338, 2147483647
  %ok1338 = and i1 %rok1338, %mok1338
  call void @check(i1 %ok1338, ptr @or_bit_twice_name)
  store i32 -2147483648, ptr @or_bit_twice_cell
  %r1339 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1339 = icmp eq i32 %r1339, 20
  %m1339 = load i32, ptr @or_bit_twice_cell
  %mok1339 = icmp eq i32 %m1339, -2147483616
  %ok1339 = and i1 %rok1339, %mok1339
  call void @check(i1 %ok1339, ptr @or_bit_twice_name)
  store i32 -2147483648, ptr @or_bit_twice_cell
  %r1340 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1340 = icmp eq i32 %r1340, 20
  %m1340 = load i32, ptr @or_bit_twice_cell
  %mok1340 = icmp eq i32 %m1340, -2147483616
  %ok1340 = and i1 %rok1340, %mok1340
  call void @check(i1 %ok1340, ptr @or_bit_twice_name)
  store i32 -2147483648, ptr @or_bit_twice_cell
  %r1341 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1341 = icmp eq i32 %r1341, 20
  %m1341 = load i32, ptr @or_bit_twice_cell
  %mok1341 = icmp eq i32 %m1341, -2147483616
  %ok1341 = and i1 %rok1341, %mok1341
  call void @check(i1 %ok1341, ptr @or_bit_twice_name)
  store i32 -2147483648, ptr @or_bit_twice_cell
  %r1342 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1342 = icmp eq i32 %r1342, 20
  %m1342 = load i32, ptr @or_bit_twice_cell
  %mok1342 = icmp eq i32 %m1342, -2147483616
  %ok1342 = and i1 %rok1342, %mok1342
  call void @check(i1 %ok1342, ptr @or_bit_twice_name)
  store i32 -2147483648, ptr @or_bit_twice_cell
  %r1343 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1343 = icmp eq i32 %r1343, 20
  %m1343 = load i32, ptr @or_bit_twice_cell
  %mok1343 = icmp eq i32 %m1343, -2147483616
  %ok1343 = and i1 %rok1343, %mok1343
  call void @check(i1 %ok1343, ptr @or_bit_twice_name)
  store i32 -2147483648, ptr @or_bit_twice_cell
  %r1344 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1344 = icmp eq i32 %r1344, 20
  %m1344 = load i32, ptr @or_bit_twice_cell
  %mok1344 = icmp eq i32 %m1344, -2147483616
  %ok1344 = and i1 %rok1344, %mok1344
  call void @check(i1 %ok1344, ptr @or_bit_twice_name)
  store i32 -2147483647, ptr @or_bit_twice_cell
  %r1345 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1345 = icmp eq i32 %r1345, 20
  %m1345 = load i32, ptr @or_bit_twice_cell
  %mok1345 = icmp eq i32 %m1345, -2147483615
  %ok1345 = and i1 %rok1345, %mok1345
  call void @check(i1 %ok1345, ptr @or_bit_twice_name)
  store i32 -2147483647, ptr @or_bit_twice_cell
  %r1346 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1346 = icmp eq i32 %r1346, 20
  %m1346 = load i32, ptr @or_bit_twice_cell
  %mok1346 = icmp eq i32 %m1346, -2147483615
  %ok1346 = and i1 %rok1346, %mok1346
  call void @check(i1 %ok1346, ptr @or_bit_twice_name)
  store i32 -2147483647, ptr @or_bit_twice_cell
  %r1347 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1347 = icmp eq i32 %r1347, 20
  %m1347 = load i32, ptr @or_bit_twice_cell
  %mok1347 = icmp eq i32 %m1347, -2147483615
  %ok1347 = and i1 %rok1347, %mok1347
  call void @check(i1 %ok1347, ptr @or_bit_twice_name)
  store i32 -2147483647, ptr @or_bit_twice_cell
  %r1348 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1348 = icmp eq i32 %r1348, 20
  %m1348 = load i32, ptr @or_bit_twice_cell
  %mok1348 = icmp eq i32 %m1348, -2147483615
  %ok1348 = and i1 %rok1348, %mok1348
  call void @check(i1 %ok1348, ptr @or_bit_twice_name)
  store i32 -2147483647, ptr @or_bit_twice_cell
  %r1349 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1349 = icmp eq i32 %r1349, 20
  %m1349 = load i32, ptr @or_bit_twice_cell
  %mok1349 = icmp eq i32 %m1349, -2147483615
  %ok1349 = and i1 %rok1349, %mok1349
  call void @check(i1 %ok1349, ptr @or_bit_twice_name)
  store i32 -2147483647, ptr @or_bit_twice_cell
  %r1350 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1350 = icmp eq i32 %r1350, 20
  %m1350 = load i32, ptr @or_bit_twice_cell
  %mok1350 = icmp eq i32 %m1350, -2147483615
  %ok1350 = and i1 %rok1350, %mok1350
  call void @check(i1 %ok1350, ptr @or_bit_twice_name)
  store i32 -1, ptr @or_bit_twice_cell
  %r1351 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 0, i1 false)
  %rok1351 = icmp eq i32 %r1351, 10
  %m1351 = load i32, ptr @or_bit_twice_cell
  %mok1351 = icmp eq i32 %m1351, -1
  %ok1351 = and i1 %rok1351, %mok1351
  call void @check(i1 %ok1351, ptr @or_bit_twice_name)
  store i32 -1, ptr @or_bit_twice_cell
  %r1352 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2, i1 true)
  %rok1352 = icmp eq i32 %r1352, 10
  %m1352 = load i32, ptr @or_bit_twice_cell
  %mok1352 = icmp eq i32 %m1352, -1
  %ok1352 = and i1 %rok1352, %mok1352
  call void @check(i1 %ok1352, ptr @or_bit_twice_name)
  store i32 -1, ptr @or_bit_twice_cell
  %r1353 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 32, i1 false)
  %rok1353 = icmp eq i32 %r1353, 10
  %m1353 = load i32, ptr @or_bit_twice_cell
  %mok1353 = icmp eq i32 %m1353, -1
  %ok1353 = and i1 %rok1353, %mok1353
  call void @check(i1 %ok1353, ptr @or_bit_twice_name)
  store i32 -1, ptr @or_bit_twice_cell
  %r1354 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 512, i1 true)
  %rok1354 = icmp eq i32 %r1354, 10
  %m1354 = load i32, ptr @or_bit_twice_cell
  %mok1354 = icmp eq i32 %m1354, -1
  %ok1354 = and i1 %rok1354, %mok1354
  call void @check(i1 %ok1354, ptr @or_bit_twice_name)
  store i32 -1, ptr @or_bit_twice_cell
  %r1355 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 2147483647, i1 false)
  %rok1355 = icmp eq i32 %r1355, 10
  %m1355 = load i32, ptr @or_bit_twice_cell
  %mok1355 = icmp eq i32 %m1355, -1
  %ok1355 = and i1 %rok1355, %mok1355
  call void @check(i1 %ok1355, ptr @or_bit_twice_name)
  store i32 -1, ptr @or_bit_twice_cell
  %r1356 = call i32 @or_bit_twice(ptr @or_bit_twice_cell, i32 -2147483647, i1 true)
  %rok1356 = icmp eq i32 %r1356, 10
  %m1356 = load i32, ptr @or_bit_twice_cell
  %mok1356 = icmp eq i32 %m1356, -1
  %ok1356 = and i1 %rok1356, %mok1356
  call void @check(i1 %ok1356, ptr @or_bit_twice_name)
  store i32 0, ptr @add_cc_o_call_cell
  %r1357 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1357 = icmp eq i32 %r1357, 20
  %m1357 = load i32, ptr @add_cc_o_call_cell
  %mok1357 = icmp eq i32 %m1357, 0
  %ok1357 = and i1 %rok1357, %mok1357
  call void @check(i1 %ok1357, ptr @add_cc_o_call_name)
  store i32 0, ptr @add_cc_o_call_cell
  %r1358 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1358 = icmp eq i32 %r1358, 20
  %m1358 = load i32, ptr @add_cc_o_call_cell
  %mok1358 = icmp eq i32 %m1358, 2
  %ok1358 = and i1 %rok1358, %mok1358
  call void @check(i1 %ok1358, ptr @add_cc_o_call_name)
  store i32 0, ptr @add_cc_o_call_cell
  %r1359 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1359 = icmp eq i32 %r1359, 20
  %m1359 = load i32, ptr @add_cc_o_call_cell
  %mok1359 = icmp eq i32 %m1359, 32
  %ok1359 = and i1 %rok1359, %mok1359
  call void @check(i1 %ok1359, ptr @add_cc_o_call_name)
  store i32 0, ptr @add_cc_o_call_cell
  %r1360 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1360 = icmp eq i32 %r1360, 20
  %m1360 = load i32, ptr @add_cc_o_call_cell
  %mok1360 = icmp eq i32 %m1360, 512
  %ok1360 = and i1 %rok1360, %mok1360
  call void @check(i1 %ok1360, ptr @add_cc_o_call_name)
  store i32 0, ptr @add_cc_o_call_cell
  %r1361 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1361 = icmp eq i32 %r1361, 20
  %m1361 = load i32, ptr @add_cc_o_call_cell
  %mok1361 = icmp eq i32 %m1361, 2147483647
  %ok1361 = and i1 %rok1361, %mok1361
  call void @check(i1 %ok1361, ptr @add_cc_o_call_name)
  store i32 0, ptr @add_cc_o_call_cell
  %r1362 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1362 = icmp eq i32 %r1362, 20
  %m1362 = load i32, ptr @add_cc_o_call_cell
  %mok1362 = icmp eq i32 %m1362, -2147483647
  %ok1362 = and i1 %rok1362, %mok1362
  call void @check(i1 %ok1362, ptr @add_cc_o_call_name)
  store i32 1, ptr @add_cc_o_call_cell
  %r1363 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1363 = icmp eq i32 %r1363, 20
  %m1363 = load i32, ptr @add_cc_o_call_cell
  %mok1363 = icmp eq i32 %m1363, 1
  %ok1363 = and i1 %rok1363, %mok1363
  call void @check(i1 %ok1363, ptr @add_cc_o_call_name)
  store i32 1, ptr @add_cc_o_call_cell
  %r1364 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1364 = icmp eq i32 %r1364, 20
  %m1364 = load i32, ptr @add_cc_o_call_cell
  %mok1364 = icmp eq i32 %m1364, 3
  %ok1364 = and i1 %rok1364, %mok1364
  call void @check(i1 %ok1364, ptr @add_cc_o_call_name)
  store i32 1, ptr @add_cc_o_call_cell
  %r1365 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1365 = icmp eq i32 %r1365, 20
  %m1365 = load i32, ptr @add_cc_o_call_cell
  %mok1365 = icmp eq i32 %m1365, 33
  %ok1365 = and i1 %rok1365, %mok1365
  call void @check(i1 %ok1365, ptr @add_cc_o_call_name)
  store i32 1, ptr @add_cc_o_call_cell
  %r1366 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1366 = icmp eq i32 %r1366, 20
  %m1366 = load i32, ptr @add_cc_o_call_cell
  %mok1366 = icmp eq i32 %m1366, 513
  %ok1366 = and i1 %rok1366, %mok1366
  call void @check(i1 %ok1366, ptr @add_cc_o_call_name)
  store i32 1, ptr @add_cc_o_call_cell
  %r1367 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1367 = icmp eq i32 %r1367, 10
  %m1367 = load i32, ptr @add_cc_o_call_cell
  %mok1367 = icmp eq i32 %m1367, -2147483648
  %ok1367 = and i1 %rok1367, %mok1367
  call void @check(i1 %ok1367, ptr @add_cc_o_call_name)
  store i32 1, ptr @add_cc_o_call_cell
  %r1368 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1368 = icmp eq i32 %r1368, 20
  %m1368 = load i32, ptr @add_cc_o_call_cell
  %mok1368 = icmp eq i32 %m1368, -2147483646
  %ok1368 = and i1 %rok1368, %mok1368
  call void @check(i1 %ok1368, ptr @add_cc_o_call_name)
  store i32 2, ptr @add_cc_o_call_cell
  %r1369 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1369 = icmp eq i32 %r1369, 20
  %m1369 = load i32, ptr @add_cc_o_call_cell
  %mok1369 = icmp eq i32 %m1369, 2
  %ok1369 = and i1 %rok1369, %mok1369
  call void @check(i1 %ok1369, ptr @add_cc_o_call_name)
  store i32 2, ptr @add_cc_o_call_cell
  %r1370 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1370 = icmp eq i32 %r1370, 20
  %m1370 = load i32, ptr @add_cc_o_call_cell
  %mok1370 = icmp eq i32 %m1370, 4
  %ok1370 = and i1 %rok1370, %mok1370
  call void @check(i1 %ok1370, ptr @add_cc_o_call_name)
  store i32 2, ptr @add_cc_o_call_cell
  %r1371 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1371 = icmp eq i32 %r1371, 20
  %m1371 = load i32, ptr @add_cc_o_call_cell
  %mok1371 = icmp eq i32 %m1371, 34
  %ok1371 = and i1 %rok1371, %mok1371
  call void @check(i1 %ok1371, ptr @add_cc_o_call_name)
  store i32 2, ptr @add_cc_o_call_cell
  %r1372 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1372 = icmp eq i32 %r1372, 20
  %m1372 = load i32, ptr @add_cc_o_call_cell
  %mok1372 = icmp eq i32 %m1372, 514
  %ok1372 = and i1 %rok1372, %mok1372
  call void @check(i1 %ok1372, ptr @add_cc_o_call_name)
  store i32 2, ptr @add_cc_o_call_cell
  %r1373 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1373 = icmp eq i32 %r1373, 10
  %m1373 = load i32, ptr @add_cc_o_call_cell
  %mok1373 = icmp eq i32 %m1373, -2147483647
  %ok1373 = and i1 %rok1373, %mok1373
  call void @check(i1 %ok1373, ptr @add_cc_o_call_name)
  store i32 2, ptr @add_cc_o_call_cell
  %r1374 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1374 = icmp eq i32 %r1374, 20
  %m1374 = load i32, ptr @add_cc_o_call_cell
  %mok1374 = icmp eq i32 %m1374, -2147483645
  %ok1374 = and i1 %rok1374, %mok1374
  call void @check(i1 %ok1374, ptr @add_cc_o_call_name)
  store i32 5, ptr @add_cc_o_call_cell
  %r1375 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1375 = icmp eq i32 %r1375, 20
  %m1375 = load i32, ptr @add_cc_o_call_cell
  %mok1375 = icmp eq i32 %m1375, 5
  %ok1375 = and i1 %rok1375, %mok1375
  call void @check(i1 %ok1375, ptr @add_cc_o_call_name)
  store i32 5, ptr @add_cc_o_call_cell
  %r1376 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1376 = icmp eq i32 %r1376, 20
  %m1376 = load i32, ptr @add_cc_o_call_cell
  %mok1376 = icmp eq i32 %m1376, 7
  %ok1376 = and i1 %rok1376, %mok1376
  call void @check(i1 %ok1376, ptr @add_cc_o_call_name)
  store i32 5, ptr @add_cc_o_call_cell
  %r1377 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1377 = icmp eq i32 %r1377, 20
  %m1377 = load i32, ptr @add_cc_o_call_cell
  %mok1377 = icmp eq i32 %m1377, 37
  %ok1377 = and i1 %rok1377, %mok1377
  call void @check(i1 %ok1377, ptr @add_cc_o_call_name)
  store i32 5, ptr @add_cc_o_call_cell
  %r1378 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1378 = icmp eq i32 %r1378, 20
  %m1378 = load i32, ptr @add_cc_o_call_cell
  %mok1378 = icmp eq i32 %m1378, 517
  %ok1378 = and i1 %rok1378, %mok1378
  call void @check(i1 %ok1378, ptr @add_cc_o_call_name)
  store i32 5, ptr @add_cc_o_call_cell
  %r1379 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1379 = icmp eq i32 %r1379, 10
  %m1379 = load i32, ptr @add_cc_o_call_cell
  %mok1379 = icmp eq i32 %m1379, -2147483644
  %ok1379 = and i1 %rok1379, %mok1379
  call void @check(i1 %ok1379, ptr @add_cc_o_call_name)
  store i32 5, ptr @add_cc_o_call_cell
  %r1380 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1380 = icmp eq i32 %r1380, 20
  %m1380 = load i32, ptr @add_cc_o_call_cell
  %mok1380 = icmp eq i32 %m1380, -2147483642
  %ok1380 = and i1 %rok1380, %mok1380
  call void @check(i1 %ok1380, ptr @add_cc_o_call_name)
  store i32 32, ptr @add_cc_o_call_cell
  %r1381 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1381 = icmp eq i32 %r1381, 20
  %m1381 = load i32, ptr @add_cc_o_call_cell
  %mok1381 = icmp eq i32 %m1381, 32
  %ok1381 = and i1 %rok1381, %mok1381
  call void @check(i1 %ok1381, ptr @add_cc_o_call_name)
  store i32 32, ptr @add_cc_o_call_cell
  %r1382 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1382 = icmp eq i32 %r1382, 20
  %m1382 = load i32, ptr @add_cc_o_call_cell
  %mok1382 = icmp eq i32 %m1382, 34
  %ok1382 = and i1 %rok1382, %mok1382
  call void @check(i1 %ok1382, ptr @add_cc_o_call_name)
  store i32 32, ptr @add_cc_o_call_cell
  %r1383 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1383 = icmp eq i32 %r1383, 20
  %m1383 = load i32, ptr @add_cc_o_call_cell
  %mok1383 = icmp eq i32 %m1383, 64
  %ok1383 = and i1 %rok1383, %mok1383
  call void @check(i1 %ok1383, ptr @add_cc_o_call_name)
  store i32 32, ptr @add_cc_o_call_cell
  %r1384 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1384 = icmp eq i32 %r1384, 20
  %m1384 = load i32, ptr @add_cc_o_call_cell
  %mok1384 = icmp eq i32 %m1384, 544
  %ok1384 = and i1 %rok1384, %mok1384
  call void @check(i1 %ok1384, ptr @add_cc_o_call_name)
  store i32 32, ptr @add_cc_o_call_cell
  %r1385 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1385 = icmp eq i32 %r1385, 10
  %m1385 = load i32, ptr @add_cc_o_call_cell
  %mok1385 = icmp eq i32 %m1385, -2147483617
  %ok1385 = and i1 %rok1385, %mok1385
  call void @check(i1 %ok1385, ptr @add_cc_o_call_name)
  store i32 32, ptr @add_cc_o_call_cell
  %r1386 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1386 = icmp eq i32 %r1386, 20
  %m1386 = load i32, ptr @add_cc_o_call_cell
  %mok1386 = icmp eq i32 %m1386, -2147483615
  %ok1386 = and i1 %rok1386, %mok1386
  call void @check(i1 %ok1386, ptr @add_cc_o_call_name)
  store i32 35, ptr @add_cc_o_call_cell
  %r1387 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1387 = icmp eq i32 %r1387, 20
  %m1387 = load i32, ptr @add_cc_o_call_cell
  %mok1387 = icmp eq i32 %m1387, 35
  %ok1387 = and i1 %rok1387, %mok1387
  call void @check(i1 %ok1387, ptr @add_cc_o_call_name)
  store i32 35, ptr @add_cc_o_call_cell
  %r1388 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1388 = icmp eq i32 %r1388, 20
  %m1388 = load i32, ptr @add_cc_o_call_cell
  %mok1388 = icmp eq i32 %m1388, 37
  %ok1388 = and i1 %rok1388, %mok1388
  call void @check(i1 %ok1388, ptr @add_cc_o_call_name)
  store i32 35, ptr @add_cc_o_call_cell
  %r1389 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1389 = icmp eq i32 %r1389, 20
  %m1389 = load i32, ptr @add_cc_o_call_cell
  %mok1389 = icmp eq i32 %m1389, 67
  %ok1389 = and i1 %rok1389, %mok1389
  call void @check(i1 %ok1389, ptr @add_cc_o_call_name)
  store i32 35, ptr @add_cc_o_call_cell
  %r1390 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1390 = icmp eq i32 %r1390, 20
  %m1390 = load i32, ptr @add_cc_o_call_cell
  %mok1390 = icmp eq i32 %m1390, 547
  %ok1390 = and i1 %rok1390, %mok1390
  call void @check(i1 %ok1390, ptr @add_cc_o_call_name)
  store i32 35, ptr @add_cc_o_call_cell
  %r1391 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1391 = icmp eq i32 %r1391, 10
  %m1391 = load i32, ptr @add_cc_o_call_cell
  %mok1391 = icmp eq i32 %m1391, -2147483614
  %ok1391 = and i1 %rok1391, %mok1391
  call void @check(i1 %ok1391, ptr @add_cc_o_call_name)
  store i32 35, ptr @add_cc_o_call_cell
  %r1392 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1392 = icmp eq i32 %r1392, 20
  %m1392 = load i32, ptr @add_cc_o_call_cell
  %mok1392 = icmp eq i32 %m1392, -2147483612
  %ok1392 = and i1 %rok1392, %mok1392
  call void @check(i1 %ok1392, ptr @add_cc_o_call_name)
  store i32 512, ptr @add_cc_o_call_cell
  %r1393 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1393 = icmp eq i32 %r1393, 20
  %m1393 = load i32, ptr @add_cc_o_call_cell
  %mok1393 = icmp eq i32 %m1393, 512
  %ok1393 = and i1 %rok1393, %mok1393
  call void @check(i1 %ok1393, ptr @add_cc_o_call_name)
  store i32 512, ptr @add_cc_o_call_cell
  %r1394 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1394 = icmp eq i32 %r1394, 20
  %m1394 = load i32, ptr @add_cc_o_call_cell
  %mok1394 = icmp eq i32 %m1394, 514
  %ok1394 = and i1 %rok1394, %mok1394
  call void @check(i1 %ok1394, ptr @add_cc_o_call_name)
  store i32 512, ptr @add_cc_o_call_cell
  %r1395 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1395 = icmp eq i32 %r1395, 20
  %m1395 = load i32, ptr @add_cc_o_call_cell
  %mok1395 = icmp eq i32 %m1395, 544
  %ok1395 = and i1 %rok1395, %mok1395
  call void @check(i1 %ok1395, ptr @add_cc_o_call_name)
  store i32 512, ptr @add_cc_o_call_cell
  %r1396 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1396 = icmp eq i32 %r1396, 20
  %m1396 = load i32, ptr @add_cc_o_call_cell
  %mok1396 = icmp eq i32 %m1396, 1024
  %ok1396 = and i1 %rok1396, %mok1396
  call void @check(i1 %ok1396, ptr @add_cc_o_call_name)
  store i32 512, ptr @add_cc_o_call_cell
  %r1397 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1397 = icmp eq i32 %r1397, 10
  %m1397 = load i32, ptr @add_cc_o_call_cell
  %mok1397 = icmp eq i32 %m1397, -2147483137
  %ok1397 = and i1 %rok1397, %mok1397
  call void @check(i1 %ok1397, ptr @add_cc_o_call_name)
  store i32 512, ptr @add_cc_o_call_cell
  %r1398 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1398 = icmp eq i32 %r1398, 20
  %m1398 = load i32, ptr @add_cc_o_call_cell
  %mok1398 = icmp eq i32 %m1398, -2147483135
  %ok1398 = and i1 %rok1398, %mok1398
  call void @check(i1 %ok1398, ptr @add_cc_o_call_name)
  store i32 65536, ptr @add_cc_o_call_cell
  %r1399 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1399 = icmp eq i32 %r1399, 20
  %m1399 = load i32, ptr @add_cc_o_call_cell
  %mok1399 = icmp eq i32 %m1399, 65536
  %ok1399 = and i1 %rok1399, %mok1399
  call void @check(i1 %ok1399, ptr @add_cc_o_call_name)
  store i32 65536, ptr @add_cc_o_call_cell
  %r1400 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1400 = icmp eq i32 %r1400, 20
  %m1400 = load i32, ptr @add_cc_o_call_cell
  %mok1400 = icmp eq i32 %m1400, 65538
  %ok1400 = and i1 %rok1400, %mok1400
  call void @check(i1 %ok1400, ptr @add_cc_o_call_name)
  store i32 65536, ptr @add_cc_o_call_cell
  %r1401 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1401 = icmp eq i32 %r1401, 20
  %m1401 = load i32, ptr @add_cc_o_call_cell
  %mok1401 = icmp eq i32 %m1401, 65568
  %ok1401 = and i1 %rok1401, %mok1401
  call void @check(i1 %ok1401, ptr @add_cc_o_call_name)
  store i32 65536, ptr @add_cc_o_call_cell
  %r1402 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1402 = icmp eq i32 %r1402, 20
  %m1402 = load i32, ptr @add_cc_o_call_cell
  %mok1402 = icmp eq i32 %m1402, 66048
  %ok1402 = and i1 %rok1402, %mok1402
  call void @check(i1 %ok1402, ptr @add_cc_o_call_name)
  store i32 65536, ptr @add_cc_o_call_cell
  %r1403 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1403 = icmp eq i32 %r1403, 10
  %m1403 = load i32, ptr @add_cc_o_call_cell
  %mok1403 = icmp eq i32 %m1403, -2147418113
  %ok1403 = and i1 %rok1403, %mok1403
  call void @check(i1 %ok1403, ptr @add_cc_o_call_name)
  store i32 65536, ptr @add_cc_o_call_cell
  %r1404 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1404 = icmp eq i32 %r1404, 20
  %m1404 = load i32, ptr @add_cc_o_call_cell
  %mok1404 = icmp eq i32 %m1404, -2147418111
  %ok1404 = and i1 %rok1404, %mok1404
  call void @check(i1 %ok1404, ptr @add_cc_o_call_name)
  store i32 2147483647, ptr @add_cc_o_call_cell
  %r1405 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1405 = icmp eq i32 %r1405, 20
  %m1405 = load i32, ptr @add_cc_o_call_cell
  %mok1405 = icmp eq i32 %m1405, 2147483647
  %ok1405 = and i1 %rok1405, %mok1405
  call void @check(i1 %ok1405, ptr @add_cc_o_call_name)
  store i32 2147483647, ptr @add_cc_o_call_cell
  %r1406 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1406 = icmp eq i32 %r1406, 10
  %m1406 = load i32, ptr @add_cc_o_call_cell
  %mok1406 = icmp eq i32 %m1406, -2147483647
  %ok1406 = and i1 %rok1406, %mok1406
  call void @check(i1 %ok1406, ptr @add_cc_o_call_name)
  store i32 2147483647, ptr @add_cc_o_call_cell
  %r1407 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1407 = icmp eq i32 %r1407, 10
  %m1407 = load i32, ptr @add_cc_o_call_cell
  %mok1407 = icmp eq i32 %m1407, -2147483617
  %ok1407 = and i1 %rok1407, %mok1407
  call void @check(i1 %ok1407, ptr @add_cc_o_call_name)
  store i32 2147483647, ptr @add_cc_o_call_cell
  %r1408 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1408 = icmp eq i32 %r1408, 10
  %m1408 = load i32, ptr @add_cc_o_call_cell
  %mok1408 = icmp eq i32 %m1408, -2147483137
  %ok1408 = and i1 %rok1408, %mok1408
  call void @check(i1 %ok1408, ptr @add_cc_o_call_name)
  store i32 2147483647, ptr @add_cc_o_call_cell
  %r1409 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1409 = icmp eq i32 %r1409, 10
  %m1409 = load i32, ptr @add_cc_o_call_cell
  %mok1409 = icmp eq i32 %m1409, -2
  %ok1409 = and i1 %rok1409, %mok1409
  call void @check(i1 %ok1409, ptr @add_cc_o_call_name)
  store i32 2147483647, ptr @add_cc_o_call_cell
  %r1410 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1410 = icmp eq i32 %r1410, 20
  %m1410 = load i32, ptr @add_cc_o_call_cell
  %mok1410 = icmp eq i32 %m1410, 0
  %ok1410 = and i1 %rok1410, %mok1410
  call void @check(i1 %ok1410, ptr @add_cc_o_call_name)
  store i32 -2147483648, ptr @add_cc_o_call_cell
  %r1411 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1411 = icmp eq i32 %r1411, 20
  %m1411 = load i32, ptr @add_cc_o_call_cell
  %mok1411 = icmp eq i32 %m1411, -2147483648
  %ok1411 = and i1 %rok1411, %mok1411
  call void @check(i1 %ok1411, ptr @add_cc_o_call_name)
  store i32 -2147483648, ptr @add_cc_o_call_cell
  %r1412 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1412 = icmp eq i32 %r1412, 20
  %m1412 = load i32, ptr @add_cc_o_call_cell
  %mok1412 = icmp eq i32 %m1412, -2147483646
  %ok1412 = and i1 %rok1412, %mok1412
  call void @check(i1 %ok1412, ptr @add_cc_o_call_name)
  store i32 -2147483648, ptr @add_cc_o_call_cell
  %r1413 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1413 = icmp eq i32 %r1413, 20
  %m1413 = load i32, ptr @add_cc_o_call_cell
  %mok1413 = icmp eq i32 %m1413, -2147483616
  %ok1413 = and i1 %rok1413, %mok1413
  call void @check(i1 %ok1413, ptr @add_cc_o_call_name)
  store i32 -2147483648, ptr @add_cc_o_call_cell
  %r1414 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1414 = icmp eq i32 %r1414, 20
  %m1414 = load i32, ptr @add_cc_o_call_cell
  %mok1414 = icmp eq i32 %m1414, -2147483136
  %ok1414 = and i1 %rok1414, %mok1414
  call void @check(i1 %ok1414, ptr @add_cc_o_call_name)
  store i32 -2147483648, ptr @add_cc_o_call_cell
  %r1415 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1415 = icmp eq i32 %r1415, 20
  %m1415 = load i32, ptr @add_cc_o_call_cell
  %mok1415 = icmp eq i32 %m1415, -1
  %ok1415 = and i1 %rok1415, %mok1415
  call void @check(i1 %ok1415, ptr @add_cc_o_call_name)
  store i32 -2147483648, ptr @add_cc_o_call_cell
  %r1416 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1416 = icmp eq i32 %r1416, 10
  %m1416 = load i32, ptr @add_cc_o_call_cell
  %mok1416 = icmp eq i32 %m1416, 1
  %ok1416 = and i1 %rok1416, %mok1416
  call void @check(i1 %ok1416, ptr @add_cc_o_call_name)
  store i32 -2147483647, ptr @add_cc_o_call_cell
  %r1417 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1417 = icmp eq i32 %r1417, 20
  %m1417 = load i32, ptr @add_cc_o_call_cell
  %mok1417 = icmp eq i32 %m1417, -2147483647
  %ok1417 = and i1 %rok1417, %mok1417
  call void @check(i1 %ok1417, ptr @add_cc_o_call_name)
  store i32 -2147483647, ptr @add_cc_o_call_cell
  %r1418 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1418 = icmp eq i32 %r1418, 20
  %m1418 = load i32, ptr @add_cc_o_call_cell
  %mok1418 = icmp eq i32 %m1418, -2147483645
  %ok1418 = and i1 %rok1418, %mok1418
  call void @check(i1 %ok1418, ptr @add_cc_o_call_name)
  store i32 -2147483647, ptr @add_cc_o_call_cell
  %r1419 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1419 = icmp eq i32 %r1419, 20
  %m1419 = load i32, ptr @add_cc_o_call_cell
  %mok1419 = icmp eq i32 %m1419, -2147483615
  %ok1419 = and i1 %rok1419, %mok1419
  call void @check(i1 %ok1419, ptr @add_cc_o_call_name)
  store i32 -2147483647, ptr @add_cc_o_call_cell
  %r1420 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1420 = icmp eq i32 %r1420, 20
  %m1420 = load i32, ptr @add_cc_o_call_cell
  %mok1420 = icmp eq i32 %m1420, -2147483135
  %ok1420 = and i1 %rok1420, %mok1420
  call void @check(i1 %ok1420, ptr @add_cc_o_call_name)
  store i32 -2147483647, ptr @add_cc_o_call_cell
  %r1421 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1421 = icmp eq i32 %r1421, 20
  %m1421 = load i32, ptr @add_cc_o_call_cell
  %mok1421 = icmp eq i32 %m1421, 0
  %ok1421 = and i1 %rok1421, %mok1421
  call void @check(i1 %ok1421, ptr @add_cc_o_call_name)
  store i32 -2147483647, ptr @add_cc_o_call_cell
  %r1422 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1422 = icmp eq i32 %r1422, 10
  %m1422 = load i32, ptr @add_cc_o_call_cell
  %mok1422 = icmp eq i32 %m1422, 2
  %ok1422 = and i1 %rok1422, %mok1422
  call void @check(i1 %ok1422, ptr @add_cc_o_call_name)
  store i32 -1, ptr @add_cc_o_call_cell
  %r1423 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 0, i1 false)
  %rok1423 = icmp eq i32 %r1423, 20
  %m1423 = load i32, ptr @add_cc_o_call_cell
  %mok1423 = icmp eq i32 %m1423, -1
  %ok1423 = and i1 %rok1423, %mok1423
  call void @check(i1 %ok1423, ptr @add_cc_o_call_name)
  store i32 -1, ptr @add_cc_o_call_cell
  %r1424 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2, i1 true)
  %rok1424 = icmp eq i32 %r1424, 20
  %m1424 = load i32, ptr @add_cc_o_call_cell
  %mok1424 = icmp eq i32 %m1424, 1
  %ok1424 = and i1 %rok1424, %mok1424
  call void @check(i1 %ok1424, ptr @add_cc_o_call_name)
  store i32 -1, ptr @add_cc_o_call_cell
  %r1425 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 32, i1 false)
  %rok1425 = icmp eq i32 %r1425, 20
  %m1425 = load i32, ptr @add_cc_o_call_cell
  %mok1425 = icmp eq i32 %m1425, 31
  %ok1425 = and i1 %rok1425, %mok1425
  call void @check(i1 %ok1425, ptr @add_cc_o_call_name)
  store i32 -1, ptr @add_cc_o_call_cell
  %r1426 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 512, i1 true)
  %rok1426 = icmp eq i32 %r1426, 20
  %m1426 = load i32, ptr @add_cc_o_call_cell
  %mok1426 = icmp eq i32 %m1426, 511
  %ok1426 = and i1 %rok1426, %mok1426
  call void @check(i1 %ok1426, ptr @add_cc_o_call_name)
  store i32 -1, ptr @add_cc_o_call_cell
  %r1427 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 2147483647, i1 false)
  %rok1427 = icmp eq i32 %r1427, 20
  %m1427 = load i32, ptr @add_cc_o_call_cell
  %mok1427 = icmp eq i32 %m1427, 2147483646
  %ok1427 = and i1 %rok1427, %mok1427
  call void @check(i1 %ok1427, ptr @add_cc_o_call_name)
  store i32 -1, ptr @add_cc_o_call_cell
  %r1428 = call i32 @add_cc_o_call(ptr @add_cc_o_call_cell, i32 -2147483647, i1 true)
  %rok1428 = icmp eq i32 %r1428, 20
  %m1428 = load i32, ptr @add_cc_o_call_cell
  %mok1428 = icmp eq i32 %m1428, -2147483648
  %ok1428 = and i1 %rok1428, %mok1428
  call void @check(i1 %ok1428, ptr @add_cc_o_call_name)
  store i32 0, ptr @add_cc_o_join_cell
  %r1429 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1429 = icmp eq i32 %r1429, 20
  %m1429 = load i32, ptr @add_cc_o_join_cell
  %mok1429 = icmp eq i32 %m1429, 0
  %ok1429 = and i1 %rok1429, %mok1429
  call void @check(i1 %ok1429, ptr @add_cc_o_join_name)
  store i32 0, ptr @add_cc_o_join_cell
  %r1430 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1430 = icmp eq i32 %r1430, 20
  %m1430 = load i32, ptr @add_cc_o_join_cell
  %mok1430 = icmp eq i32 %m1430, 2
  %ok1430 = and i1 %rok1430, %mok1430
  call void @check(i1 %ok1430, ptr @add_cc_o_join_name)
  store i32 0, ptr @add_cc_o_join_cell
  %r1431 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1431 = icmp eq i32 %r1431, 20
  %m1431 = load i32, ptr @add_cc_o_join_cell
  %mok1431 = icmp eq i32 %m1431, 32
  %ok1431 = and i1 %rok1431, %mok1431
  call void @check(i1 %ok1431, ptr @add_cc_o_join_name)
  store i32 0, ptr @add_cc_o_join_cell
  %r1432 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1432 = icmp eq i32 %r1432, 20
  %m1432 = load i32, ptr @add_cc_o_join_cell
  %mok1432 = icmp eq i32 %m1432, 512
  %ok1432 = and i1 %rok1432, %mok1432
  call void @check(i1 %ok1432, ptr @add_cc_o_join_name)
  store i32 0, ptr @add_cc_o_join_cell
  %r1433 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1433 = icmp eq i32 %r1433, 20
  %m1433 = load i32, ptr @add_cc_o_join_cell
  %mok1433 = icmp eq i32 %m1433, 2147483647
  %ok1433 = and i1 %rok1433, %mok1433
  call void @check(i1 %ok1433, ptr @add_cc_o_join_name)
  store i32 0, ptr @add_cc_o_join_cell
  %r1434 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1434 = icmp eq i32 %r1434, 20
  %m1434 = load i32, ptr @add_cc_o_join_cell
  %mok1434 = icmp eq i32 %m1434, -2147483647
  %ok1434 = and i1 %rok1434, %mok1434
  call void @check(i1 %ok1434, ptr @add_cc_o_join_name)
  store i32 1, ptr @add_cc_o_join_cell
  %r1435 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1435 = icmp eq i32 %r1435, 20
  %m1435 = load i32, ptr @add_cc_o_join_cell
  %mok1435 = icmp eq i32 %m1435, 1
  %ok1435 = and i1 %rok1435, %mok1435
  call void @check(i1 %ok1435, ptr @add_cc_o_join_name)
  store i32 1, ptr @add_cc_o_join_cell
  %r1436 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1436 = icmp eq i32 %r1436, 20
  %m1436 = load i32, ptr @add_cc_o_join_cell
  %mok1436 = icmp eq i32 %m1436, 3
  %ok1436 = and i1 %rok1436, %mok1436
  call void @check(i1 %ok1436, ptr @add_cc_o_join_name)
  store i32 1, ptr @add_cc_o_join_cell
  %r1437 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1437 = icmp eq i32 %r1437, 20
  %m1437 = load i32, ptr @add_cc_o_join_cell
  %mok1437 = icmp eq i32 %m1437, 33
  %ok1437 = and i1 %rok1437, %mok1437
  call void @check(i1 %ok1437, ptr @add_cc_o_join_name)
  store i32 1, ptr @add_cc_o_join_cell
  %r1438 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1438 = icmp eq i32 %r1438, 20
  %m1438 = load i32, ptr @add_cc_o_join_cell
  %mok1438 = icmp eq i32 %m1438, 513
  %ok1438 = and i1 %rok1438, %mok1438
  call void @check(i1 %ok1438, ptr @add_cc_o_join_name)
  store i32 1, ptr @add_cc_o_join_cell
  %r1439 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1439 = icmp eq i32 %r1439, 10
  %m1439 = load i32, ptr @add_cc_o_join_cell
  %mok1439 = icmp eq i32 %m1439, -2147483648
  %ok1439 = and i1 %rok1439, %mok1439
  call void @check(i1 %ok1439, ptr @add_cc_o_join_name)
  store i32 1, ptr @add_cc_o_join_cell
  %r1440 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1440 = icmp eq i32 %r1440, 20
  %m1440 = load i32, ptr @add_cc_o_join_cell
  %mok1440 = icmp eq i32 %m1440, -2147483646
  %ok1440 = and i1 %rok1440, %mok1440
  call void @check(i1 %ok1440, ptr @add_cc_o_join_name)
  store i32 2, ptr @add_cc_o_join_cell
  %r1441 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1441 = icmp eq i32 %r1441, 20
  %m1441 = load i32, ptr @add_cc_o_join_cell
  %mok1441 = icmp eq i32 %m1441, 2
  %ok1441 = and i1 %rok1441, %mok1441
  call void @check(i1 %ok1441, ptr @add_cc_o_join_name)
  store i32 2, ptr @add_cc_o_join_cell
  %r1442 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1442 = icmp eq i32 %r1442, 20
  %m1442 = load i32, ptr @add_cc_o_join_cell
  %mok1442 = icmp eq i32 %m1442, 4
  %ok1442 = and i1 %rok1442, %mok1442
  call void @check(i1 %ok1442, ptr @add_cc_o_join_name)
  store i32 2, ptr @add_cc_o_join_cell
  %r1443 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1443 = icmp eq i32 %r1443, 20
  %m1443 = load i32, ptr @add_cc_o_join_cell
  %mok1443 = icmp eq i32 %m1443, 34
  %ok1443 = and i1 %rok1443, %mok1443
  call void @check(i1 %ok1443, ptr @add_cc_o_join_name)
  store i32 2, ptr @add_cc_o_join_cell
  %r1444 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1444 = icmp eq i32 %r1444, 20
  %m1444 = load i32, ptr @add_cc_o_join_cell
  %mok1444 = icmp eq i32 %m1444, 514
  %ok1444 = and i1 %rok1444, %mok1444
  call void @check(i1 %ok1444, ptr @add_cc_o_join_name)
  store i32 2, ptr @add_cc_o_join_cell
  %r1445 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1445 = icmp eq i32 %r1445, 10
  %m1445 = load i32, ptr @add_cc_o_join_cell
  %mok1445 = icmp eq i32 %m1445, -2147483647
  %ok1445 = and i1 %rok1445, %mok1445
  call void @check(i1 %ok1445, ptr @add_cc_o_join_name)
  store i32 2, ptr @add_cc_o_join_cell
  %r1446 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1446 = icmp eq i32 %r1446, 20
  %m1446 = load i32, ptr @add_cc_o_join_cell
  %mok1446 = icmp eq i32 %m1446, -2147483645
  %ok1446 = and i1 %rok1446, %mok1446
  call void @check(i1 %ok1446, ptr @add_cc_o_join_name)
  store i32 5, ptr @add_cc_o_join_cell
  %r1447 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1447 = icmp eq i32 %r1447, 20
  %m1447 = load i32, ptr @add_cc_o_join_cell
  %mok1447 = icmp eq i32 %m1447, 5
  %ok1447 = and i1 %rok1447, %mok1447
  call void @check(i1 %ok1447, ptr @add_cc_o_join_name)
  store i32 5, ptr @add_cc_o_join_cell
  %r1448 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1448 = icmp eq i32 %r1448, 20
  %m1448 = load i32, ptr @add_cc_o_join_cell
  %mok1448 = icmp eq i32 %m1448, 7
  %ok1448 = and i1 %rok1448, %mok1448
  call void @check(i1 %ok1448, ptr @add_cc_o_join_name)
  store i32 5, ptr @add_cc_o_join_cell
  %r1449 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1449 = icmp eq i32 %r1449, 20
  %m1449 = load i32, ptr @add_cc_o_join_cell
  %mok1449 = icmp eq i32 %m1449, 37
  %ok1449 = and i1 %rok1449, %mok1449
  call void @check(i1 %ok1449, ptr @add_cc_o_join_name)
  store i32 5, ptr @add_cc_o_join_cell
  %r1450 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1450 = icmp eq i32 %r1450, 20
  %m1450 = load i32, ptr @add_cc_o_join_cell
  %mok1450 = icmp eq i32 %m1450, 517
  %ok1450 = and i1 %rok1450, %mok1450
  call void @check(i1 %ok1450, ptr @add_cc_o_join_name)
  store i32 5, ptr @add_cc_o_join_cell
  %r1451 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1451 = icmp eq i32 %r1451, 10
  %m1451 = load i32, ptr @add_cc_o_join_cell
  %mok1451 = icmp eq i32 %m1451, -2147483644
  %ok1451 = and i1 %rok1451, %mok1451
  call void @check(i1 %ok1451, ptr @add_cc_o_join_name)
  store i32 5, ptr @add_cc_o_join_cell
  %r1452 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1452 = icmp eq i32 %r1452, 20
  %m1452 = load i32, ptr @add_cc_o_join_cell
  %mok1452 = icmp eq i32 %m1452, -2147483642
  %ok1452 = and i1 %rok1452, %mok1452
  call void @check(i1 %ok1452, ptr @add_cc_o_join_name)
  store i32 32, ptr @add_cc_o_join_cell
  %r1453 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1453 = icmp eq i32 %r1453, 20
  %m1453 = load i32, ptr @add_cc_o_join_cell
  %mok1453 = icmp eq i32 %m1453, 32
  %ok1453 = and i1 %rok1453, %mok1453
  call void @check(i1 %ok1453, ptr @add_cc_o_join_name)
  store i32 32, ptr @add_cc_o_join_cell
  %r1454 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1454 = icmp eq i32 %r1454, 20
  %m1454 = load i32, ptr @add_cc_o_join_cell
  %mok1454 = icmp eq i32 %m1454, 34
  %ok1454 = and i1 %rok1454, %mok1454
  call void @check(i1 %ok1454, ptr @add_cc_o_join_name)
  store i32 32, ptr @add_cc_o_join_cell
  %r1455 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1455 = icmp eq i32 %r1455, 20
  %m1455 = load i32, ptr @add_cc_o_join_cell
  %mok1455 = icmp eq i32 %m1455, 64
  %ok1455 = and i1 %rok1455, %mok1455
  call void @check(i1 %ok1455, ptr @add_cc_o_join_name)
  store i32 32, ptr @add_cc_o_join_cell
  %r1456 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1456 = icmp eq i32 %r1456, 20
  %m1456 = load i32, ptr @add_cc_o_join_cell
  %mok1456 = icmp eq i32 %m1456, 544
  %ok1456 = and i1 %rok1456, %mok1456
  call void @check(i1 %ok1456, ptr @add_cc_o_join_name)
  store i32 32, ptr @add_cc_o_join_cell
  %r1457 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1457 = icmp eq i32 %r1457, 10
  %m1457 = load i32, ptr @add_cc_o_join_cell
  %mok1457 = icmp eq i32 %m1457, -2147483617
  %ok1457 = and i1 %rok1457, %mok1457
  call void @check(i1 %ok1457, ptr @add_cc_o_join_name)
  store i32 32, ptr @add_cc_o_join_cell
  %r1458 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1458 = icmp eq i32 %r1458, 20
  %m1458 = load i32, ptr @add_cc_o_join_cell
  %mok1458 = icmp eq i32 %m1458, -2147483615
  %ok1458 = and i1 %rok1458, %mok1458
  call void @check(i1 %ok1458, ptr @add_cc_o_join_name)
  store i32 35, ptr @add_cc_o_join_cell
  %r1459 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1459 = icmp eq i32 %r1459, 20
  %m1459 = load i32, ptr @add_cc_o_join_cell
  %mok1459 = icmp eq i32 %m1459, 35
  %ok1459 = and i1 %rok1459, %mok1459
  call void @check(i1 %ok1459, ptr @add_cc_o_join_name)
  store i32 35, ptr @add_cc_o_join_cell
  %r1460 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1460 = icmp eq i32 %r1460, 20
  %m1460 = load i32, ptr @add_cc_o_join_cell
  %mok1460 = icmp eq i32 %m1460, 37
  %ok1460 = and i1 %rok1460, %mok1460
  call void @check(i1 %ok1460, ptr @add_cc_o_join_name)
  store i32 35, ptr @add_cc_o_join_cell
  %r1461 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1461 = icmp eq i32 %r1461, 20
  %m1461 = load i32, ptr @add_cc_o_join_cell
  %mok1461 = icmp eq i32 %m1461, 67
  %ok1461 = and i1 %rok1461, %mok1461
  call void @check(i1 %ok1461, ptr @add_cc_o_join_name)
  store i32 35, ptr @add_cc_o_join_cell
  %r1462 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1462 = icmp eq i32 %r1462, 20
  %m1462 = load i32, ptr @add_cc_o_join_cell
  %mok1462 = icmp eq i32 %m1462, 547
  %ok1462 = and i1 %rok1462, %mok1462
  call void @check(i1 %ok1462, ptr @add_cc_o_join_name)
  store i32 35, ptr @add_cc_o_join_cell
  %r1463 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1463 = icmp eq i32 %r1463, 10
  %m1463 = load i32, ptr @add_cc_o_join_cell
  %mok1463 = icmp eq i32 %m1463, -2147483614
  %ok1463 = and i1 %rok1463, %mok1463
  call void @check(i1 %ok1463, ptr @add_cc_o_join_name)
  store i32 35, ptr @add_cc_o_join_cell
  %r1464 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1464 = icmp eq i32 %r1464, 20
  %m1464 = load i32, ptr @add_cc_o_join_cell
  %mok1464 = icmp eq i32 %m1464, -2147483612
  %ok1464 = and i1 %rok1464, %mok1464
  call void @check(i1 %ok1464, ptr @add_cc_o_join_name)
  store i32 512, ptr @add_cc_o_join_cell
  %r1465 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1465 = icmp eq i32 %r1465, 20
  %m1465 = load i32, ptr @add_cc_o_join_cell
  %mok1465 = icmp eq i32 %m1465, 512
  %ok1465 = and i1 %rok1465, %mok1465
  call void @check(i1 %ok1465, ptr @add_cc_o_join_name)
  store i32 512, ptr @add_cc_o_join_cell
  %r1466 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1466 = icmp eq i32 %r1466, 20
  %m1466 = load i32, ptr @add_cc_o_join_cell
  %mok1466 = icmp eq i32 %m1466, 514
  %ok1466 = and i1 %rok1466, %mok1466
  call void @check(i1 %ok1466, ptr @add_cc_o_join_name)
  store i32 512, ptr @add_cc_o_join_cell
  %r1467 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1467 = icmp eq i32 %r1467, 20
  %m1467 = load i32, ptr @add_cc_o_join_cell
  %mok1467 = icmp eq i32 %m1467, 544
  %ok1467 = and i1 %rok1467, %mok1467
  call void @check(i1 %ok1467, ptr @add_cc_o_join_name)
  store i32 512, ptr @add_cc_o_join_cell
  %r1468 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1468 = icmp eq i32 %r1468, 20
  %m1468 = load i32, ptr @add_cc_o_join_cell
  %mok1468 = icmp eq i32 %m1468, 1024
  %ok1468 = and i1 %rok1468, %mok1468
  call void @check(i1 %ok1468, ptr @add_cc_o_join_name)
  store i32 512, ptr @add_cc_o_join_cell
  %r1469 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1469 = icmp eq i32 %r1469, 10
  %m1469 = load i32, ptr @add_cc_o_join_cell
  %mok1469 = icmp eq i32 %m1469, -2147483137
  %ok1469 = and i1 %rok1469, %mok1469
  call void @check(i1 %ok1469, ptr @add_cc_o_join_name)
  store i32 512, ptr @add_cc_o_join_cell
  %r1470 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1470 = icmp eq i32 %r1470, 20
  %m1470 = load i32, ptr @add_cc_o_join_cell
  %mok1470 = icmp eq i32 %m1470, -2147483135
  %ok1470 = and i1 %rok1470, %mok1470
  call void @check(i1 %ok1470, ptr @add_cc_o_join_name)
  store i32 65536, ptr @add_cc_o_join_cell
  %r1471 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1471 = icmp eq i32 %r1471, 20
  %m1471 = load i32, ptr @add_cc_o_join_cell
  %mok1471 = icmp eq i32 %m1471, 65536
  %ok1471 = and i1 %rok1471, %mok1471
  call void @check(i1 %ok1471, ptr @add_cc_o_join_name)
  store i32 65536, ptr @add_cc_o_join_cell
  %r1472 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1472 = icmp eq i32 %r1472, 20
  %m1472 = load i32, ptr @add_cc_o_join_cell
  %mok1472 = icmp eq i32 %m1472, 65538
  %ok1472 = and i1 %rok1472, %mok1472
  call void @check(i1 %ok1472, ptr @add_cc_o_join_name)
  store i32 65536, ptr @add_cc_o_join_cell
  %r1473 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1473 = icmp eq i32 %r1473, 20
  %m1473 = load i32, ptr @add_cc_o_join_cell
  %mok1473 = icmp eq i32 %m1473, 65568
  %ok1473 = and i1 %rok1473, %mok1473
  call void @check(i1 %ok1473, ptr @add_cc_o_join_name)
  store i32 65536, ptr @add_cc_o_join_cell
  %r1474 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1474 = icmp eq i32 %r1474, 20
  %m1474 = load i32, ptr @add_cc_o_join_cell
  %mok1474 = icmp eq i32 %m1474, 66048
  %ok1474 = and i1 %rok1474, %mok1474
  call void @check(i1 %ok1474, ptr @add_cc_o_join_name)
  store i32 65536, ptr @add_cc_o_join_cell
  %r1475 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1475 = icmp eq i32 %r1475, 10
  %m1475 = load i32, ptr @add_cc_o_join_cell
  %mok1475 = icmp eq i32 %m1475, -2147418113
  %ok1475 = and i1 %rok1475, %mok1475
  call void @check(i1 %ok1475, ptr @add_cc_o_join_name)
  store i32 65536, ptr @add_cc_o_join_cell
  %r1476 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1476 = icmp eq i32 %r1476, 20
  %m1476 = load i32, ptr @add_cc_o_join_cell
  %mok1476 = icmp eq i32 %m1476, -2147418111
  %ok1476 = and i1 %rok1476, %mok1476
  call void @check(i1 %ok1476, ptr @add_cc_o_join_name)
  store i32 2147483647, ptr @add_cc_o_join_cell
  %r1477 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1477 = icmp eq i32 %r1477, 20
  %m1477 = load i32, ptr @add_cc_o_join_cell
  %mok1477 = icmp eq i32 %m1477, 2147483647
  %ok1477 = and i1 %rok1477, %mok1477
  call void @check(i1 %ok1477, ptr @add_cc_o_join_name)
  store i32 2147483647, ptr @add_cc_o_join_cell
  %r1478 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1478 = icmp eq i32 %r1478, 10
  %m1478 = load i32, ptr @add_cc_o_join_cell
  %mok1478 = icmp eq i32 %m1478, -2147483647
  %ok1478 = and i1 %rok1478, %mok1478
  call void @check(i1 %ok1478, ptr @add_cc_o_join_name)
  store i32 2147483647, ptr @add_cc_o_join_cell
  %r1479 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1479 = icmp eq i32 %r1479, 10
  %m1479 = load i32, ptr @add_cc_o_join_cell
  %mok1479 = icmp eq i32 %m1479, -2147483617
  %ok1479 = and i1 %rok1479, %mok1479
  call void @check(i1 %ok1479, ptr @add_cc_o_join_name)
  store i32 2147483647, ptr @add_cc_o_join_cell
  %r1480 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1480 = icmp eq i32 %r1480, 10
  %m1480 = load i32, ptr @add_cc_o_join_cell
  %mok1480 = icmp eq i32 %m1480, -2147483137
  %ok1480 = and i1 %rok1480, %mok1480
  call void @check(i1 %ok1480, ptr @add_cc_o_join_name)
  store i32 2147483647, ptr @add_cc_o_join_cell
  %r1481 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1481 = icmp eq i32 %r1481, 10
  %m1481 = load i32, ptr @add_cc_o_join_cell
  %mok1481 = icmp eq i32 %m1481, -2
  %ok1481 = and i1 %rok1481, %mok1481
  call void @check(i1 %ok1481, ptr @add_cc_o_join_name)
  store i32 2147483647, ptr @add_cc_o_join_cell
  %r1482 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1482 = icmp eq i32 %r1482, 20
  %m1482 = load i32, ptr @add_cc_o_join_cell
  %mok1482 = icmp eq i32 %m1482, 0
  %ok1482 = and i1 %rok1482, %mok1482
  call void @check(i1 %ok1482, ptr @add_cc_o_join_name)
  store i32 -2147483648, ptr @add_cc_o_join_cell
  %r1483 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1483 = icmp eq i32 %r1483, 20
  %m1483 = load i32, ptr @add_cc_o_join_cell
  %mok1483 = icmp eq i32 %m1483, -2147483648
  %ok1483 = and i1 %rok1483, %mok1483
  call void @check(i1 %ok1483, ptr @add_cc_o_join_name)
  store i32 -2147483648, ptr @add_cc_o_join_cell
  %r1484 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1484 = icmp eq i32 %r1484, 20
  %m1484 = load i32, ptr @add_cc_o_join_cell
  %mok1484 = icmp eq i32 %m1484, -2147483646
  %ok1484 = and i1 %rok1484, %mok1484
  call void @check(i1 %ok1484, ptr @add_cc_o_join_name)
  store i32 -2147483648, ptr @add_cc_o_join_cell
  %r1485 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1485 = icmp eq i32 %r1485, 20
  %m1485 = load i32, ptr @add_cc_o_join_cell
  %mok1485 = icmp eq i32 %m1485, -2147483616
  %ok1485 = and i1 %rok1485, %mok1485
  call void @check(i1 %ok1485, ptr @add_cc_o_join_name)
  store i32 -2147483648, ptr @add_cc_o_join_cell
  %r1486 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1486 = icmp eq i32 %r1486, 20
  %m1486 = load i32, ptr @add_cc_o_join_cell
  %mok1486 = icmp eq i32 %m1486, -2147483136
  %ok1486 = and i1 %rok1486, %mok1486
  call void @check(i1 %ok1486, ptr @add_cc_o_join_name)
  store i32 -2147483648, ptr @add_cc_o_join_cell
  %r1487 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1487 = icmp eq i32 %r1487, 20
  %m1487 = load i32, ptr @add_cc_o_join_cell
  %mok1487 = icmp eq i32 %m1487, -1
  %ok1487 = and i1 %rok1487, %mok1487
  call void @check(i1 %ok1487, ptr @add_cc_o_join_name)
  store i32 -2147483648, ptr @add_cc_o_join_cell
  %r1488 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1488 = icmp eq i32 %r1488, 10
  %m1488 = load i32, ptr @add_cc_o_join_cell
  %mok1488 = icmp eq i32 %m1488, 1
  %ok1488 = and i1 %rok1488, %mok1488
  call void @check(i1 %ok1488, ptr @add_cc_o_join_name)
  store i32 -2147483647, ptr @add_cc_o_join_cell
  %r1489 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1489 = icmp eq i32 %r1489, 20
  %m1489 = load i32, ptr @add_cc_o_join_cell
  %mok1489 = icmp eq i32 %m1489, -2147483647
  %ok1489 = and i1 %rok1489, %mok1489
  call void @check(i1 %ok1489, ptr @add_cc_o_join_name)
  store i32 -2147483647, ptr @add_cc_o_join_cell
  %r1490 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1490 = icmp eq i32 %r1490, 20
  %m1490 = load i32, ptr @add_cc_o_join_cell
  %mok1490 = icmp eq i32 %m1490, -2147483645
  %ok1490 = and i1 %rok1490, %mok1490
  call void @check(i1 %ok1490, ptr @add_cc_o_join_name)
  store i32 -2147483647, ptr @add_cc_o_join_cell
  %r1491 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1491 = icmp eq i32 %r1491, 20
  %m1491 = load i32, ptr @add_cc_o_join_cell
  %mok1491 = icmp eq i32 %m1491, -2147483615
  %ok1491 = and i1 %rok1491, %mok1491
  call void @check(i1 %ok1491, ptr @add_cc_o_join_name)
  store i32 -2147483647, ptr @add_cc_o_join_cell
  %r1492 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1492 = icmp eq i32 %r1492, 20
  %m1492 = load i32, ptr @add_cc_o_join_cell
  %mok1492 = icmp eq i32 %m1492, -2147483135
  %ok1492 = and i1 %rok1492, %mok1492
  call void @check(i1 %ok1492, ptr @add_cc_o_join_name)
  store i32 -2147483647, ptr @add_cc_o_join_cell
  %r1493 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1493 = icmp eq i32 %r1493, 20
  %m1493 = load i32, ptr @add_cc_o_join_cell
  %mok1493 = icmp eq i32 %m1493, 0
  %ok1493 = and i1 %rok1493, %mok1493
  call void @check(i1 %ok1493, ptr @add_cc_o_join_name)
  store i32 -2147483647, ptr @add_cc_o_join_cell
  %r1494 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1494 = icmp eq i32 %r1494, 10
  %m1494 = load i32, ptr @add_cc_o_join_cell
  %mok1494 = icmp eq i32 %m1494, 2
  %ok1494 = and i1 %rok1494, %mok1494
  call void @check(i1 %ok1494, ptr @add_cc_o_join_name)
  store i32 -1, ptr @add_cc_o_join_cell
  %r1495 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 0, i1 false)
  %rok1495 = icmp eq i32 %r1495, 20
  %m1495 = load i32, ptr @add_cc_o_join_cell
  %mok1495 = icmp eq i32 %m1495, -1
  %ok1495 = and i1 %rok1495, %mok1495
  call void @check(i1 %ok1495, ptr @add_cc_o_join_name)
  store i32 -1, ptr @add_cc_o_join_cell
  %r1496 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2, i1 true)
  %rok1496 = icmp eq i32 %r1496, 20
  %m1496 = load i32, ptr @add_cc_o_join_cell
  %mok1496 = icmp eq i32 %m1496, 1
  %ok1496 = and i1 %rok1496, %mok1496
  call void @check(i1 %ok1496, ptr @add_cc_o_join_name)
  store i32 -1, ptr @add_cc_o_join_cell
  %r1497 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 32, i1 false)
  %rok1497 = icmp eq i32 %r1497, 20
  %m1497 = load i32, ptr @add_cc_o_join_cell
  %mok1497 = icmp eq i32 %m1497, 31
  %ok1497 = and i1 %rok1497, %mok1497
  call void @check(i1 %ok1497, ptr @add_cc_o_join_name)
  store i32 -1, ptr @add_cc_o_join_cell
  %r1498 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 512, i1 true)
  %rok1498 = icmp eq i32 %r1498, 20
  %m1498 = load i32, ptr @add_cc_o_join_cell
  %mok1498 = icmp eq i32 %m1498, 511
  %ok1498 = and i1 %rok1498, %mok1498
  call void @check(i1 %ok1498, ptr @add_cc_o_join_name)
  store i32 -1, ptr @add_cc_o_join_cell
  %r1499 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 2147483647, i1 false)
  %rok1499 = icmp eq i32 %r1499, 20
  %m1499 = load i32, ptr @add_cc_o_join_cell
  %mok1499 = icmp eq i32 %m1499, 2147483646
  %ok1499 = and i1 %rok1499, %mok1499
  call void @check(i1 %ok1499, ptr @add_cc_o_join_name)
  store i32 -1, ptr @add_cc_o_join_cell
  %r1500 = call i32 @add_cc_o_join(ptr @add_cc_o_join_cell, i32 -2147483647, i1 true)
  %rok1500 = icmp eq i32 %r1500, 20
  %m1500 = load i32, ptr @add_cc_o_join_cell
  %mok1500 = icmp eq i32 %m1500, -2147483648
  %ok1500 = and i1 %rok1500, %mok1500
  call void @check(i1 %ok1500, ptr @add_cc_o_join_name)
  store i32 0, ptr @add_cc_o_byte_cell
  %r1501 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1501 = icmp eq i32 %r1501, 20
  %m1501 = load i32, ptr @add_cc_o_byte_cell
  %mok1501 = icmp eq i32 %m1501, 0
  %ok1501 = and i1 %rok1501, %mok1501
  call void @check(i1 %ok1501, ptr @add_cc_o_byte_name)
  store i32 0, ptr @add_cc_o_byte_cell
  %r1502 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1502 = icmp eq i32 %r1502, 20
  %m1502 = load i32, ptr @add_cc_o_byte_cell
  %mok1502 = icmp eq i32 %m1502, 2
  %ok1502 = and i1 %rok1502, %mok1502
  call void @check(i1 %ok1502, ptr @add_cc_o_byte_name)
  store i32 0, ptr @add_cc_o_byte_cell
  %r1503 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1503 = icmp eq i32 %r1503, 20
  %m1503 = load i32, ptr @add_cc_o_byte_cell
  %mok1503 = icmp eq i32 %m1503, 32
  %ok1503 = and i1 %rok1503, %mok1503
  call void @check(i1 %ok1503, ptr @add_cc_o_byte_name)
  store i32 0, ptr @add_cc_o_byte_cell
  %r1504 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1504 = icmp eq i32 %r1504, 20
  %m1504 = load i32, ptr @add_cc_o_byte_cell
  %mok1504 = icmp eq i32 %m1504, 512
  %ok1504 = and i1 %rok1504, %mok1504
  call void @check(i1 %ok1504, ptr @add_cc_o_byte_name)
  store i32 0, ptr @add_cc_o_byte_cell
  %r1505 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1505 = icmp eq i32 %r1505, 20
  %m1505 = load i32, ptr @add_cc_o_byte_cell
  %mok1505 = icmp eq i32 %m1505, 2147483647
  %ok1505 = and i1 %rok1505, %mok1505
  call void @check(i1 %ok1505, ptr @add_cc_o_byte_name)
  store i32 0, ptr @add_cc_o_byte_cell
  %r1506 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1506 = icmp eq i32 %r1506, 20
  %m1506 = load i32, ptr @add_cc_o_byte_cell
  %mok1506 = icmp eq i32 %m1506, -2147483647
  %ok1506 = and i1 %rok1506, %mok1506
  call void @check(i1 %ok1506, ptr @add_cc_o_byte_name)
  store i32 1, ptr @add_cc_o_byte_cell
  %r1507 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1507 = icmp eq i32 %r1507, 20
  %m1507 = load i32, ptr @add_cc_o_byte_cell
  %mok1507 = icmp eq i32 %m1507, 1
  %ok1507 = and i1 %rok1507, %mok1507
  call void @check(i1 %ok1507, ptr @add_cc_o_byte_name)
  store i32 1, ptr @add_cc_o_byte_cell
  %r1508 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1508 = icmp eq i32 %r1508, 20
  %m1508 = load i32, ptr @add_cc_o_byte_cell
  %mok1508 = icmp eq i32 %m1508, 3
  %ok1508 = and i1 %rok1508, %mok1508
  call void @check(i1 %ok1508, ptr @add_cc_o_byte_name)
  store i32 1, ptr @add_cc_o_byte_cell
  %r1509 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1509 = icmp eq i32 %r1509, 20
  %m1509 = load i32, ptr @add_cc_o_byte_cell
  %mok1509 = icmp eq i32 %m1509, 33
  %ok1509 = and i1 %rok1509, %mok1509
  call void @check(i1 %ok1509, ptr @add_cc_o_byte_name)
  store i32 1, ptr @add_cc_o_byte_cell
  %r1510 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1510 = icmp eq i32 %r1510, 20
  %m1510 = load i32, ptr @add_cc_o_byte_cell
  %mok1510 = icmp eq i32 %m1510, 513
  %ok1510 = and i1 %rok1510, %mok1510
  call void @check(i1 %ok1510, ptr @add_cc_o_byte_name)
  store i32 1, ptr @add_cc_o_byte_cell
  %r1511 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1511 = icmp eq i32 %r1511, 10
  %m1511 = load i32, ptr @add_cc_o_byte_cell
  %mok1511 = icmp eq i32 %m1511, -2147483648
  %ok1511 = and i1 %rok1511, %mok1511
  call void @check(i1 %ok1511, ptr @add_cc_o_byte_name)
  store i32 1, ptr @add_cc_o_byte_cell
  %r1512 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1512 = icmp eq i32 %r1512, 20
  %m1512 = load i32, ptr @add_cc_o_byte_cell
  %mok1512 = icmp eq i32 %m1512, -2147483646
  %ok1512 = and i1 %rok1512, %mok1512
  call void @check(i1 %ok1512, ptr @add_cc_o_byte_name)
  store i32 2, ptr @add_cc_o_byte_cell
  %r1513 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1513 = icmp eq i32 %r1513, 20
  %m1513 = load i32, ptr @add_cc_o_byte_cell
  %mok1513 = icmp eq i32 %m1513, 2
  %ok1513 = and i1 %rok1513, %mok1513
  call void @check(i1 %ok1513, ptr @add_cc_o_byte_name)
  store i32 2, ptr @add_cc_o_byte_cell
  %r1514 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1514 = icmp eq i32 %r1514, 20
  %m1514 = load i32, ptr @add_cc_o_byte_cell
  %mok1514 = icmp eq i32 %m1514, 4
  %ok1514 = and i1 %rok1514, %mok1514
  call void @check(i1 %ok1514, ptr @add_cc_o_byte_name)
  store i32 2, ptr @add_cc_o_byte_cell
  %r1515 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1515 = icmp eq i32 %r1515, 20
  %m1515 = load i32, ptr @add_cc_o_byte_cell
  %mok1515 = icmp eq i32 %m1515, 34
  %ok1515 = and i1 %rok1515, %mok1515
  call void @check(i1 %ok1515, ptr @add_cc_o_byte_name)
  store i32 2, ptr @add_cc_o_byte_cell
  %r1516 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1516 = icmp eq i32 %r1516, 20
  %m1516 = load i32, ptr @add_cc_o_byte_cell
  %mok1516 = icmp eq i32 %m1516, 514
  %ok1516 = and i1 %rok1516, %mok1516
  call void @check(i1 %ok1516, ptr @add_cc_o_byte_name)
  store i32 2, ptr @add_cc_o_byte_cell
  %r1517 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1517 = icmp eq i32 %r1517, 10
  %m1517 = load i32, ptr @add_cc_o_byte_cell
  %mok1517 = icmp eq i32 %m1517, -2147483647
  %ok1517 = and i1 %rok1517, %mok1517
  call void @check(i1 %ok1517, ptr @add_cc_o_byte_name)
  store i32 2, ptr @add_cc_o_byte_cell
  %r1518 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1518 = icmp eq i32 %r1518, 20
  %m1518 = load i32, ptr @add_cc_o_byte_cell
  %mok1518 = icmp eq i32 %m1518, -2147483645
  %ok1518 = and i1 %rok1518, %mok1518
  call void @check(i1 %ok1518, ptr @add_cc_o_byte_name)
  store i32 5, ptr @add_cc_o_byte_cell
  %r1519 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1519 = icmp eq i32 %r1519, 20
  %m1519 = load i32, ptr @add_cc_o_byte_cell
  %mok1519 = icmp eq i32 %m1519, 5
  %ok1519 = and i1 %rok1519, %mok1519
  call void @check(i1 %ok1519, ptr @add_cc_o_byte_name)
  store i32 5, ptr @add_cc_o_byte_cell
  %r1520 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1520 = icmp eq i32 %r1520, 20
  %m1520 = load i32, ptr @add_cc_o_byte_cell
  %mok1520 = icmp eq i32 %m1520, 7
  %ok1520 = and i1 %rok1520, %mok1520
  call void @check(i1 %ok1520, ptr @add_cc_o_byte_name)
  store i32 5, ptr @add_cc_o_byte_cell
  %r1521 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1521 = icmp eq i32 %r1521, 20
  %m1521 = load i32, ptr @add_cc_o_byte_cell
  %mok1521 = icmp eq i32 %m1521, 37
  %ok1521 = and i1 %rok1521, %mok1521
  call void @check(i1 %ok1521, ptr @add_cc_o_byte_name)
  store i32 5, ptr @add_cc_o_byte_cell
  %r1522 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1522 = icmp eq i32 %r1522, 20
  %m1522 = load i32, ptr @add_cc_o_byte_cell
  %mok1522 = icmp eq i32 %m1522, 517
  %ok1522 = and i1 %rok1522, %mok1522
  call void @check(i1 %ok1522, ptr @add_cc_o_byte_name)
  store i32 5, ptr @add_cc_o_byte_cell
  %r1523 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1523 = icmp eq i32 %r1523, 10
  %m1523 = load i32, ptr @add_cc_o_byte_cell
  %mok1523 = icmp eq i32 %m1523, -2147483644
  %ok1523 = and i1 %rok1523, %mok1523
  call void @check(i1 %ok1523, ptr @add_cc_o_byte_name)
  store i32 5, ptr @add_cc_o_byte_cell
  %r1524 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1524 = icmp eq i32 %r1524, 20
  %m1524 = load i32, ptr @add_cc_o_byte_cell
  %mok1524 = icmp eq i32 %m1524, -2147483642
  %ok1524 = and i1 %rok1524, %mok1524
  call void @check(i1 %ok1524, ptr @add_cc_o_byte_name)
  store i32 32, ptr @add_cc_o_byte_cell
  %r1525 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1525 = icmp eq i32 %r1525, 20
  %m1525 = load i32, ptr @add_cc_o_byte_cell
  %mok1525 = icmp eq i32 %m1525, 32
  %ok1525 = and i1 %rok1525, %mok1525
  call void @check(i1 %ok1525, ptr @add_cc_o_byte_name)
  store i32 32, ptr @add_cc_o_byte_cell
  %r1526 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1526 = icmp eq i32 %r1526, 20
  %m1526 = load i32, ptr @add_cc_o_byte_cell
  %mok1526 = icmp eq i32 %m1526, 34
  %ok1526 = and i1 %rok1526, %mok1526
  call void @check(i1 %ok1526, ptr @add_cc_o_byte_name)
  store i32 32, ptr @add_cc_o_byte_cell
  %r1527 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1527 = icmp eq i32 %r1527, 20
  %m1527 = load i32, ptr @add_cc_o_byte_cell
  %mok1527 = icmp eq i32 %m1527, 64
  %ok1527 = and i1 %rok1527, %mok1527
  call void @check(i1 %ok1527, ptr @add_cc_o_byte_name)
  store i32 32, ptr @add_cc_o_byte_cell
  %r1528 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1528 = icmp eq i32 %r1528, 20
  %m1528 = load i32, ptr @add_cc_o_byte_cell
  %mok1528 = icmp eq i32 %m1528, 544
  %ok1528 = and i1 %rok1528, %mok1528
  call void @check(i1 %ok1528, ptr @add_cc_o_byte_name)
  store i32 32, ptr @add_cc_o_byte_cell
  %r1529 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1529 = icmp eq i32 %r1529, 10
  %m1529 = load i32, ptr @add_cc_o_byte_cell
  %mok1529 = icmp eq i32 %m1529, -2147483617
  %ok1529 = and i1 %rok1529, %mok1529
  call void @check(i1 %ok1529, ptr @add_cc_o_byte_name)
  store i32 32, ptr @add_cc_o_byte_cell
  %r1530 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1530 = icmp eq i32 %r1530, 20
  %m1530 = load i32, ptr @add_cc_o_byte_cell
  %mok1530 = icmp eq i32 %m1530, -2147483615
  %ok1530 = and i1 %rok1530, %mok1530
  call void @check(i1 %ok1530, ptr @add_cc_o_byte_name)
  store i32 35, ptr @add_cc_o_byte_cell
  %r1531 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1531 = icmp eq i32 %r1531, 20
  %m1531 = load i32, ptr @add_cc_o_byte_cell
  %mok1531 = icmp eq i32 %m1531, 35
  %ok1531 = and i1 %rok1531, %mok1531
  call void @check(i1 %ok1531, ptr @add_cc_o_byte_name)
  store i32 35, ptr @add_cc_o_byte_cell
  %r1532 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1532 = icmp eq i32 %r1532, 20
  %m1532 = load i32, ptr @add_cc_o_byte_cell
  %mok1532 = icmp eq i32 %m1532, 37
  %ok1532 = and i1 %rok1532, %mok1532
  call void @check(i1 %ok1532, ptr @add_cc_o_byte_name)
  store i32 35, ptr @add_cc_o_byte_cell
  %r1533 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1533 = icmp eq i32 %r1533, 20
  %m1533 = load i32, ptr @add_cc_o_byte_cell
  %mok1533 = icmp eq i32 %m1533, 67
  %ok1533 = and i1 %rok1533, %mok1533
  call void @check(i1 %ok1533, ptr @add_cc_o_byte_name)
  store i32 35, ptr @add_cc_o_byte_cell
  %r1534 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1534 = icmp eq i32 %r1534, 20
  %m1534 = load i32, ptr @add_cc_o_byte_cell
  %mok1534 = icmp eq i32 %m1534, 547
  %ok1534 = and i1 %rok1534, %mok1534
  call void @check(i1 %ok1534, ptr @add_cc_o_byte_name)
  store i32 35, ptr @add_cc_o_byte_cell
  %r1535 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1535 = icmp eq i32 %r1535, 10
  %m1535 = load i32, ptr @add_cc_o_byte_cell
  %mok1535 = icmp eq i32 %m1535, -2147483614
  %ok1535 = and i1 %rok1535, %mok1535
  call void @check(i1 %ok1535, ptr @add_cc_o_byte_name)
  store i32 35, ptr @add_cc_o_byte_cell
  %r1536 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1536 = icmp eq i32 %r1536, 20
  %m1536 = load i32, ptr @add_cc_o_byte_cell
  %mok1536 = icmp eq i32 %m1536, -2147483612
  %ok1536 = and i1 %rok1536, %mok1536
  call void @check(i1 %ok1536, ptr @add_cc_o_byte_name)
  store i32 512, ptr @add_cc_o_byte_cell
  %r1537 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1537 = icmp eq i32 %r1537, 20
  %m1537 = load i32, ptr @add_cc_o_byte_cell
  %mok1537 = icmp eq i32 %m1537, 512
  %ok1537 = and i1 %rok1537, %mok1537
  call void @check(i1 %ok1537, ptr @add_cc_o_byte_name)
  store i32 512, ptr @add_cc_o_byte_cell
  %r1538 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1538 = icmp eq i32 %r1538, 20
  %m1538 = load i32, ptr @add_cc_o_byte_cell
  %mok1538 = icmp eq i32 %m1538, 514
  %ok1538 = and i1 %rok1538, %mok1538
  call void @check(i1 %ok1538, ptr @add_cc_o_byte_name)
  store i32 512, ptr @add_cc_o_byte_cell
  %r1539 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1539 = icmp eq i32 %r1539, 20
  %m1539 = load i32, ptr @add_cc_o_byte_cell
  %mok1539 = icmp eq i32 %m1539, 544
  %ok1539 = and i1 %rok1539, %mok1539
  call void @check(i1 %ok1539, ptr @add_cc_o_byte_name)
  store i32 512, ptr @add_cc_o_byte_cell
  %r1540 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1540 = icmp eq i32 %r1540, 20
  %m1540 = load i32, ptr @add_cc_o_byte_cell
  %mok1540 = icmp eq i32 %m1540, 1024
  %ok1540 = and i1 %rok1540, %mok1540
  call void @check(i1 %ok1540, ptr @add_cc_o_byte_name)
  store i32 512, ptr @add_cc_o_byte_cell
  %r1541 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1541 = icmp eq i32 %r1541, 10
  %m1541 = load i32, ptr @add_cc_o_byte_cell
  %mok1541 = icmp eq i32 %m1541, -2147483137
  %ok1541 = and i1 %rok1541, %mok1541
  call void @check(i1 %ok1541, ptr @add_cc_o_byte_name)
  store i32 512, ptr @add_cc_o_byte_cell
  %r1542 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1542 = icmp eq i32 %r1542, 20
  %m1542 = load i32, ptr @add_cc_o_byte_cell
  %mok1542 = icmp eq i32 %m1542, -2147483135
  %ok1542 = and i1 %rok1542, %mok1542
  call void @check(i1 %ok1542, ptr @add_cc_o_byte_name)
  store i32 65536, ptr @add_cc_o_byte_cell
  %r1543 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1543 = icmp eq i32 %r1543, 20
  %m1543 = load i32, ptr @add_cc_o_byte_cell
  %mok1543 = icmp eq i32 %m1543, 65536
  %ok1543 = and i1 %rok1543, %mok1543
  call void @check(i1 %ok1543, ptr @add_cc_o_byte_name)
  store i32 65536, ptr @add_cc_o_byte_cell
  %r1544 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1544 = icmp eq i32 %r1544, 20
  %m1544 = load i32, ptr @add_cc_o_byte_cell
  %mok1544 = icmp eq i32 %m1544, 65538
  %ok1544 = and i1 %rok1544, %mok1544
  call void @check(i1 %ok1544, ptr @add_cc_o_byte_name)
  store i32 65536, ptr @add_cc_o_byte_cell
  %r1545 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1545 = icmp eq i32 %r1545, 20
  %m1545 = load i32, ptr @add_cc_o_byte_cell
  %mok1545 = icmp eq i32 %m1545, 65568
  %ok1545 = and i1 %rok1545, %mok1545
  call void @check(i1 %ok1545, ptr @add_cc_o_byte_name)
  store i32 65536, ptr @add_cc_o_byte_cell
  %r1546 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1546 = icmp eq i32 %r1546, 20
  %m1546 = load i32, ptr @add_cc_o_byte_cell
  %mok1546 = icmp eq i32 %m1546, 66048
  %ok1546 = and i1 %rok1546, %mok1546
  call void @check(i1 %ok1546, ptr @add_cc_o_byte_name)
  store i32 65536, ptr @add_cc_o_byte_cell
  %r1547 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1547 = icmp eq i32 %r1547, 10
  %m1547 = load i32, ptr @add_cc_o_byte_cell
  %mok1547 = icmp eq i32 %m1547, -2147418113
  %ok1547 = and i1 %rok1547, %mok1547
  call void @check(i1 %ok1547, ptr @add_cc_o_byte_name)
  store i32 65536, ptr @add_cc_o_byte_cell
  %r1548 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1548 = icmp eq i32 %r1548, 20
  %m1548 = load i32, ptr @add_cc_o_byte_cell
  %mok1548 = icmp eq i32 %m1548, -2147418111
  %ok1548 = and i1 %rok1548, %mok1548
  call void @check(i1 %ok1548, ptr @add_cc_o_byte_name)
  store i32 2147483647, ptr @add_cc_o_byte_cell
  %r1549 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1549 = icmp eq i32 %r1549, 20
  %m1549 = load i32, ptr @add_cc_o_byte_cell
  %mok1549 = icmp eq i32 %m1549, 2147483647
  %ok1549 = and i1 %rok1549, %mok1549
  call void @check(i1 %ok1549, ptr @add_cc_o_byte_name)
  store i32 2147483647, ptr @add_cc_o_byte_cell
  %r1550 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1550 = icmp eq i32 %r1550, 10
  %m1550 = load i32, ptr @add_cc_o_byte_cell
  %mok1550 = icmp eq i32 %m1550, -2147483647
  %ok1550 = and i1 %rok1550, %mok1550
  call void @check(i1 %ok1550, ptr @add_cc_o_byte_name)
  store i32 2147483647, ptr @add_cc_o_byte_cell
  %r1551 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1551 = icmp eq i32 %r1551, 10
  %m1551 = load i32, ptr @add_cc_o_byte_cell
  %mok1551 = icmp eq i32 %m1551, -2147483617
  %ok1551 = and i1 %rok1551, %mok1551
  call void @check(i1 %ok1551, ptr @add_cc_o_byte_name)
  store i32 2147483647, ptr @add_cc_o_byte_cell
  %r1552 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1552 = icmp eq i32 %r1552, 10
  %m1552 = load i32, ptr @add_cc_o_byte_cell
  %mok1552 = icmp eq i32 %m1552, -2147483137
  %ok1552 = and i1 %rok1552, %mok1552
  call void @check(i1 %ok1552, ptr @add_cc_o_byte_name)
  store i32 2147483647, ptr @add_cc_o_byte_cell
  %r1553 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1553 = icmp eq i32 %r1553, 10
  %m1553 = load i32, ptr @add_cc_o_byte_cell
  %mok1553 = icmp eq i32 %m1553, -2
  %ok1553 = and i1 %rok1553, %mok1553
  call void @check(i1 %ok1553, ptr @add_cc_o_byte_name)
  store i32 2147483647, ptr @add_cc_o_byte_cell
  %r1554 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1554 = icmp eq i32 %r1554, 20
  %m1554 = load i32, ptr @add_cc_o_byte_cell
  %mok1554 = icmp eq i32 %m1554, 0
  %ok1554 = and i1 %rok1554, %mok1554
  call void @check(i1 %ok1554, ptr @add_cc_o_byte_name)
  store i32 -2147483648, ptr @add_cc_o_byte_cell
  %r1555 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1555 = icmp eq i32 %r1555, 20
  %m1555 = load i32, ptr @add_cc_o_byte_cell
  %mok1555 = icmp eq i32 %m1555, -2147483648
  %ok1555 = and i1 %rok1555, %mok1555
  call void @check(i1 %ok1555, ptr @add_cc_o_byte_name)
  store i32 -2147483648, ptr @add_cc_o_byte_cell
  %r1556 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1556 = icmp eq i32 %r1556, 20
  %m1556 = load i32, ptr @add_cc_o_byte_cell
  %mok1556 = icmp eq i32 %m1556, -2147483646
  %ok1556 = and i1 %rok1556, %mok1556
  call void @check(i1 %ok1556, ptr @add_cc_o_byte_name)
  store i32 -2147483648, ptr @add_cc_o_byte_cell
  %r1557 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1557 = icmp eq i32 %r1557, 20
  %m1557 = load i32, ptr @add_cc_o_byte_cell
  %mok1557 = icmp eq i32 %m1557, -2147483616
  %ok1557 = and i1 %rok1557, %mok1557
  call void @check(i1 %ok1557, ptr @add_cc_o_byte_name)
  store i32 -2147483648, ptr @add_cc_o_byte_cell
  %r1558 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1558 = icmp eq i32 %r1558, 20
  %m1558 = load i32, ptr @add_cc_o_byte_cell
  %mok1558 = icmp eq i32 %m1558, -2147483136
  %ok1558 = and i1 %rok1558, %mok1558
  call void @check(i1 %ok1558, ptr @add_cc_o_byte_name)
  store i32 -2147483648, ptr @add_cc_o_byte_cell
  %r1559 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1559 = icmp eq i32 %r1559, 20
  %m1559 = load i32, ptr @add_cc_o_byte_cell
  %mok1559 = icmp eq i32 %m1559, -1
  %ok1559 = and i1 %rok1559, %mok1559
  call void @check(i1 %ok1559, ptr @add_cc_o_byte_name)
  store i32 -2147483648, ptr @add_cc_o_byte_cell
  %r1560 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1560 = icmp eq i32 %r1560, 10
  %m1560 = load i32, ptr @add_cc_o_byte_cell
  %mok1560 = icmp eq i32 %m1560, 1
  %ok1560 = and i1 %rok1560, %mok1560
  call void @check(i1 %ok1560, ptr @add_cc_o_byte_name)
  store i32 -2147483647, ptr @add_cc_o_byte_cell
  %r1561 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1561 = icmp eq i32 %r1561, 20
  %m1561 = load i32, ptr @add_cc_o_byte_cell
  %mok1561 = icmp eq i32 %m1561, -2147483647
  %ok1561 = and i1 %rok1561, %mok1561
  call void @check(i1 %ok1561, ptr @add_cc_o_byte_name)
  store i32 -2147483647, ptr @add_cc_o_byte_cell
  %r1562 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1562 = icmp eq i32 %r1562, 20
  %m1562 = load i32, ptr @add_cc_o_byte_cell
  %mok1562 = icmp eq i32 %m1562, -2147483645
  %ok1562 = and i1 %rok1562, %mok1562
  call void @check(i1 %ok1562, ptr @add_cc_o_byte_name)
  store i32 -2147483647, ptr @add_cc_o_byte_cell
  %r1563 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1563 = icmp eq i32 %r1563, 20
  %m1563 = load i32, ptr @add_cc_o_byte_cell
  %mok1563 = icmp eq i32 %m1563, -2147483615
  %ok1563 = and i1 %rok1563, %mok1563
  call void @check(i1 %ok1563, ptr @add_cc_o_byte_name)
  store i32 -2147483647, ptr @add_cc_o_byte_cell
  %r1564 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1564 = icmp eq i32 %r1564, 20
  %m1564 = load i32, ptr @add_cc_o_byte_cell
  %mok1564 = icmp eq i32 %m1564, -2147483135
  %ok1564 = and i1 %rok1564, %mok1564
  call void @check(i1 %ok1564, ptr @add_cc_o_byte_name)
  store i32 -2147483647, ptr @add_cc_o_byte_cell
  %r1565 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1565 = icmp eq i32 %r1565, 20
  %m1565 = load i32, ptr @add_cc_o_byte_cell
  %mok1565 = icmp eq i32 %m1565, 0
  %ok1565 = and i1 %rok1565, %mok1565
  call void @check(i1 %ok1565, ptr @add_cc_o_byte_name)
  store i32 -2147483647, ptr @add_cc_o_byte_cell
  %r1566 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1566 = icmp eq i32 %r1566, 10
  %m1566 = load i32, ptr @add_cc_o_byte_cell
  %mok1566 = icmp eq i32 %m1566, 2
  %ok1566 = and i1 %rok1566, %mok1566
  call void @check(i1 %ok1566, ptr @add_cc_o_byte_name)
  store i32 -1, ptr @add_cc_o_byte_cell
  %r1567 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 0, i1 false)
  %rok1567 = icmp eq i32 %r1567, 20
  %m1567 = load i32, ptr @add_cc_o_byte_cell
  %mok1567 = icmp eq i32 %m1567, -1
  %ok1567 = and i1 %rok1567, %mok1567
  call void @check(i1 %ok1567, ptr @add_cc_o_byte_name)
  store i32 -1, ptr @add_cc_o_byte_cell
  %r1568 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2, i1 true)
  %rok1568 = icmp eq i32 %r1568, 20
  %m1568 = load i32, ptr @add_cc_o_byte_cell
  %mok1568 = icmp eq i32 %m1568, 1
  %ok1568 = and i1 %rok1568, %mok1568
  call void @check(i1 %ok1568, ptr @add_cc_o_byte_name)
  store i32 -1, ptr @add_cc_o_byte_cell
  %r1569 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 32, i1 false)
  %rok1569 = icmp eq i32 %r1569, 20
  %m1569 = load i32, ptr @add_cc_o_byte_cell
  %mok1569 = icmp eq i32 %m1569, 31
  %ok1569 = and i1 %rok1569, %mok1569
  call void @check(i1 %ok1569, ptr @add_cc_o_byte_name)
  store i32 -1, ptr @add_cc_o_byte_cell
  %r1570 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 512, i1 true)
  %rok1570 = icmp eq i32 %r1570, 20
  %m1570 = load i32, ptr @add_cc_o_byte_cell
  %mok1570 = icmp eq i32 %m1570, 511
  %ok1570 = and i1 %rok1570, %mok1570
  call void @check(i1 %ok1570, ptr @add_cc_o_byte_name)
  store i32 -1, ptr @add_cc_o_byte_cell
  %r1571 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 2147483647, i1 false)
  %rok1571 = icmp eq i32 %r1571, 20
  %m1571 = load i32, ptr @add_cc_o_byte_cell
  %mok1571 = icmp eq i32 %m1571, 2147483646
  %ok1571 = and i1 %rok1571, %mok1571
  call void @check(i1 %ok1571, ptr @add_cc_o_byte_name)
  store i32 -1, ptr @add_cc_o_byte_cell
  %r1572 = call i32 @add_cc_o_byte(ptr @add_cc_o_byte_cell, i32 -2147483647, i1 true)
  %rok1572 = icmp eq i32 %r1572, 20
  %m1572 = load i32, ptr @add_cc_o_byte_cell
  %mok1572 = icmp eq i32 %m1572, -2147483648
  %ok1572 = and i1 %rok1572, %mok1572
  call void @check(i1 %ok1572, ptr @add_cc_o_byte_name)
  store i64 0, ptr @sub_cc_p_call_cell
  %r1573 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1573 = icmp eq i32 %r1573, 10
  %m1573 = load i64, ptr @sub_cc_p_call_cell
  %mok1573 = icmp eq i64 %m1573, 0
  %ok1573 = and i1 %rok1573, %mok1573
  call void @check(i1 %ok1573, ptr @sub_cc_p_call_name)
  store i64 0, ptr @sub_cc_p_call_cell
  %r1574 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1574 = icmp eq i32 %r1574, 20
  %m1574 = load i64, ptr @sub_cc_p_call_cell
  %mok1574 = icmp eq i64 %m1574, -2
  %ok1574 = and i1 %rok1574, %mok1574
  call void @check(i1 %ok1574, ptr @sub_cc_p_call_name)
  store i64 0, ptr @sub_cc_p_call_cell
  %r1575 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1575 = icmp eq i32 %r1575, 20
  %m1575 = load i64, ptr @sub_cc_p_call_cell
  %mok1575 = icmp eq i64 %m1575, -32
  %ok1575 = and i1 %rok1575, %mok1575
  call void @check(i1 %ok1575, ptr @sub_cc_p_call_name)
  store i64 0, ptr @sub_cc_p_call_cell
  %r1576 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1576 = icmp eq i32 %r1576, 10
  %m1576 = load i64, ptr @sub_cc_p_call_cell
  %mok1576 = icmp eq i64 %m1576, -512
  %ok1576 = and i1 %rok1576, %mok1576
  call void @check(i1 %ok1576, ptr @sub_cc_p_call_name)
  store i64 0, ptr @sub_cc_p_call_cell
  %r1577 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1577 = icmp eq i32 %r1577, 20
  %m1577 = load i64, ptr @sub_cc_p_call_cell
  %mok1577 = icmp eq i64 %m1577, -9223372036854775807
  %ok1577 = and i1 %rok1577, %mok1577
  call void @check(i1 %ok1577, ptr @sub_cc_p_call_name)
  store i64 0, ptr @sub_cc_p_call_cell
  %r1578 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1578 = icmp eq i32 %r1578, 10
  %m1578 = load i64, ptr @sub_cc_p_call_cell
  %mok1578 = icmp eq i64 %m1578, 9223372036854775807
  %ok1578 = and i1 %rok1578, %mok1578
  call void @check(i1 %ok1578, ptr @sub_cc_p_call_name)
  store i64 1, ptr @sub_cc_p_call_cell
  %r1579 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1579 = icmp eq i32 %r1579, 20
  %m1579 = load i64, ptr @sub_cc_p_call_cell
  %mok1579 = icmp eq i64 %m1579, 1
  %ok1579 = and i1 %rok1579, %mok1579
  call void @check(i1 %ok1579, ptr @sub_cc_p_call_name)
  store i64 1, ptr @sub_cc_p_call_cell
  %r1580 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1580 = icmp eq i32 %r1580, 10
  %m1580 = load i64, ptr @sub_cc_p_call_cell
  %mok1580 = icmp eq i64 %m1580, -1
  %ok1580 = and i1 %rok1580, %mok1580
  call void @check(i1 %ok1580, ptr @sub_cc_p_call_name)
  store i64 1, ptr @sub_cc_p_call_cell
  %r1581 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1581 = icmp eq i32 %r1581, 10
  %m1581 = load i64, ptr @sub_cc_p_call_cell
  %mok1581 = icmp eq i64 %m1581, -31
  %ok1581 = and i1 %rok1581, %mok1581
  call void @check(i1 %ok1581, ptr @sub_cc_p_call_name)
  store i64 1, ptr @sub_cc_p_call_cell
  %r1582 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1582 = icmp eq i32 %r1582, 20
  %m1582 = load i64, ptr @sub_cc_p_call_cell
  %mok1582 = icmp eq i64 %m1582, -511
  %ok1582 = and i1 %rok1582, %mok1582
  call void @check(i1 %ok1582, ptr @sub_cc_p_call_name)
  store i64 1, ptr @sub_cc_p_call_cell
  %r1583 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1583 = icmp eq i32 %r1583, 20
  %m1583 = load i64, ptr @sub_cc_p_call_cell
  %mok1583 = icmp eq i64 %m1583, -9223372036854775806
  %ok1583 = and i1 %rok1583, %mok1583
  call void @check(i1 %ok1583, ptr @sub_cc_p_call_name)
  store i64 1, ptr @sub_cc_p_call_cell
  %r1584 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1584 = icmp eq i32 %r1584, 10
  %m1584 = load i64, ptr @sub_cc_p_call_cell
  %mok1584 = icmp eq i64 %m1584, -9223372036854775808
  %ok1584 = and i1 %rok1584, %mok1584
  call void @check(i1 %ok1584, ptr @sub_cc_p_call_name)
  store i64 2, ptr @sub_cc_p_call_cell
  %r1585 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1585 = icmp eq i32 %r1585, 20
  %m1585 = load i64, ptr @sub_cc_p_call_cell
  %mok1585 = icmp eq i64 %m1585, 2
  %ok1585 = and i1 %rok1585, %mok1585
  call void @check(i1 %ok1585, ptr @sub_cc_p_call_name)
  store i64 2, ptr @sub_cc_p_call_cell
  %r1586 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1586 = icmp eq i32 %r1586, 10
  %m1586 = load i64, ptr @sub_cc_p_call_cell
  %mok1586 = icmp eq i64 %m1586, 0
  %ok1586 = and i1 %rok1586, %mok1586
  call void @check(i1 %ok1586, ptr @sub_cc_p_call_name)
  store i64 2, ptr @sub_cc_p_call_cell
  %r1587 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1587 = icmp eq i32 %r1587, 10
  %m1587 = load i64, ptr @sub_cc_p_call_cell
  %mok1587 = icmp eq i64 %m1587, -30
  %ok1587 = and i1 %rok1587, %mok1587
  call void @check(i1 %ok1587, ptr @sub_cc_p_call_name)
  store i64 2, ptr @sub_cc_p_call_cell
  %r1588 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1588 = icmp eq i32 %r1588, 20
  %m1588 = load i64, ptr @sub_cc_p_call_cell
  %mok1588 = icmp eq i64 %m1588, -510
  %ok1588 = and i1 %rok1588, %mok1588
  call void @check(i1 %ok1588, ptr @sub_cc_p_call_name)
  store i64 2, ptr @sub_cc_p_call_cell
  %r1589 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1589 = icmp eq i32 %r1589, 10
  %m1589 = load i64, ptr @sub_cc_p_call_cell
  %mok1589 = icmp eq i64 %m1589, -9223372036854775805
  %ok1589 = and i1 %rok1589, %mok1589
  call void @check(i1 %ok1589, ptr @sub_cc_p_call_name)
  store i64 2, ptr @sub_cc_p_call_cell
  %r1590 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1590 = icmp eq i32 %r1590, 20
  %m1590 = load i64, ptr @sub_cc_p_call_cell
  %mok1590 = icmp eq i64 %m1590, -9223372036854775807
  %ok1590 = and i1 %rok1590, %mok1590
  call void @check(i1 %ok1590, ptr @sub_cc_p_call_name)
  store i64 5, ptr @sub_cc_p_call_cell
  %r1591 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1591 = icmp eq i32 %r1591, 10
  %m1591 = load i64, ptr @sub_cc_p_call_cell
  %mok1591 = icmp eq i64 %m1591, 5
  %ok1591 = and i1 %rok1591, %mok1591
  call void @check(i1 %ok1591, ptr @sub_cc_p_call_name)
  store i64 5, ptr @sub_cc_p_call_cell
  %r1592 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1592 = icmp eq i32 %r1592, 10
  %m1592 = load i64, ptr @sub_cc_p_call_cell
  %mok1592 = icmp eq i64 %m1592, 3
  %ok1592 = and i1 %rok1592, %mok1592
  call void @check(i1 %ok1592, ptr @sub_cc_p_call_name)
  store i64 5, ptr @sub_cc_p_call_cell
  %r1593 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1593 = icmp eq i32 %r1593, 20
  %m1593 = load i64, ptr @sub_cc_p_call_cell
  %mok1593 = icmp eq i64 %m1593, -27
  %ok1593 = and i1 %rok1593, %mok1593
  call void @check(i1 %ok1593, ptr @sub_cc_p_call_name)
  store i64 5, ptr @sub_cc_p_call_cell
  %r1594 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1594 = icmp eq i32 %r1594, 10
  %m1594 = load i64, ptr @sub_cc_p_call_cell
  %mok1594 = icmp eq i64 %m1594, -507
  %ok1594 = and i1 %rok1594, %mok1594
  call void @check(i1 %ok1594, ptr @sub_cc_p_call_name)
  store i64 5, ptr @sub_cc_p_call_cell
  %r1595 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1595 = icmp eq i32 %r1595, 10
  %m1595 = load i64, ptr @sub_cc_p_call_cell
  %mok1595 = icmp eq i64 %m1595, -9223372036854775802
  %ok1595 = and i1 %rok1595, %mok1595
  call void @check(i1 %ok1595, ptr @sub_cc_p_call_name)
  store i64 5, ptr @sub_cc_p_call_cell
  %r1596 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1596 = icmp eq i32 %r1596, 20
  %m1596 = load i64, ptr @sub_cc_p_call_cell
  %mok1596 = icmp eq i64 %m1596, -9223372036854775804
  %ok1596 = and i1 %rok1596, %mok1596
  call void @check(i1 %ok1596, ptr @sub_cc_p_call_name)
  store i64 32, ptr @sub_cc_p_call_cell
  %r1597 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1597 = icmp eq i32 %r1597, 20
  %m1597 = load i64, ptr @sub_cc_p_call_cell
  %mok1597 = icmp eq i64 %m1597, 32
  %ok1597 = and i1 %rok1597, %mok1597
  call void @check(i1 %ok1597, ptr @sub_cc_p_call_name)
  store i64 32, ptr @sub_cc_p_call_cell
  %r1598 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1598 = icmp eq i32 %r1598, 10
  %m1598 = load i64, ptr @sub_cc_p_call_cell
  %mok1598 = icmp eq i64 %m1598, 30
  %ok1598 = and i1 %rok1598, %mok1598
  call void @check(i1 %ok1598, ptr @sub_cc_p_call_name)
  store i64 32, ptr @sub_cc_p_call_cell
  %r1599 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1599 = icmp eq i32 %r1599, 10
  %m1599 = load i64, ptr @sub_cc_p_call_cell
  %mok1599 = icmp eq i64 %m1599, 0
  %ok1599 = and i1 %rok1599, %mok1599
  call void @check(i1 %ok1599, ptr @sub_cc_p_call_name)
  store i64 32, ptr @sub_cc_p_call_cell
  %r1600 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1600 = icmp eq i32 %r1600, 20
  %m1600 = load i64, ptr @sub_cc_p_call_cell
  %mok1600 = icmp eq i64 %m1600, -480
  %ok1600 = and i1 %rok1600, %mok1600
  call void @check(i1 %ok1600, ptr @sub_cc_p_call_name)
  store i64 32, ptr @sub_cc_p_call_cell
  %r1601 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1601 = icmp eq i32 %r1601, 10
  %m1601 = load i64, ptr @sub_cc_p_call_cell
  %mok1601 = icmp eq i64 %m1601, -9223372036854775775
  %ok1601 = and i1 %rok1601, %mok1601
  call void @check(i1 %ok1601, ptr @sub_cc_p_call_name)
  store i64 32, ptr @sub_cc_p_call_cell
  %r1602 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1602 = icmp eq i32 %r1602, 20
  %m1602 = load i64, ptr @sub_cc_p_call_cell
  %mok1602 = icmp eq i64 %m1602, -9223372036854775777
  %ok1602 = and i1 %rok1602, %mok1602
  call void @check(i1 %ok1602, ptr @sub_cc_p_call_name)
  store i64 35, ptr @sub_cc_p_call_cell
  %r1603 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1603 = icmp eq i32 %r1603, 20
  %m1603 = load i64, ptr @sub_cc_p_call_cell
  %mok1603 = icmp eq i64 %m1603, 35
  %ok1603 = and i1 %rok1603, %mok1603
  call void @check(i1 %ok1603, ptr @sub_cc_p_call_name)
  store i64 35, ptr @sub_cc_p_call_cell
  %r1604 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1604 = icmp eq i32 %r1604, 10
  %m1604 = load i64, ptr @sub_cc_p_call_cell
  %mok1604 = icmp eq i64 %m1604, 33
  %ok1604 = and i1 %rok1604, %mok1604
  call void @check(i1 %ok1604, ptr @sub_cc_p_call_name)
  store i64 35, ptr @sub_cc_p_call_cell
  %r1605 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1605 = icmp eq i32 %r1605, 10
  %m1605 = load i64, ptr @sub_cc_p_call_cell
  %mok1605 = icmp eq i64 %m1605, 3
  %ok1605 = and i1 %rok1605, %mok1605
  call void @check(i1 %ok1605, ptr @sub_cc_p_call_name)
  store i64 35, ptr @sub_cc_p_call_cell
  %r1606 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1606 = icmp eq i32 %r1606, 20
  %m1606 = load i64, ptr @sub_cc_p_call_cell
  %mok1606 = icmp eq i64 %m1606, -477
  %ok1606 = and i1 %rok1606, %mok1606
  call void @check(i1 %ok1606, ptr @sub_cc_p_call_name)
  store i64 35, ptr @sub_cc_p_call_cell
  %r1607 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1607 = icmp eq i32 %r1607, 10
  %m1607 = load i64, ptr @sub_cc_p_call_cell
  %mok1607 = icmp eq i64 %m1607, -9223372036854775772
  %ok1607 = and i1 %rok1607, %mok1607
  call void @check(i1 %ok1607, ptr @sub_cc_p_call_name)
  store i64 35, ptr @sub_cc_p_call_cell
  %r1608 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1608 = icmp eq i32 %r1608, 10
  %m1608 = load i64, ptr @sub_cc_p_call_cell
  %mok1608 = icmp eq i64 %m1608, -9223372036854775774
  %ok1608 = and i1 %rok1608, %mok1608
  call void @check(i1 %ok1608, ptr @sub_cc_p_call_name)
  store i64 512, ptr @sub_cc_p_call_cell
  %r1609 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1609 = icmp eq i32 %r1609, 10
  %m1609 = load i64, ptr @sub_cc_p_call_cell
  %mok1609 = icmp eq i64 %m1609, 512
  %ok1609 = and i1 %rok1609, %mok1609
  call void @check(i1 %ok1609, ptr @sub_cc_p_call_name)
  store i64 512, ptr @sub_cc_p_call_cell
  %r1610 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1610 = icmp eq i32 %r1610, 20
  %m1610 = load i64, ptr @sub_cc_p_call_cell
  %mok1610 = icmp eq i64 %m1610, 510
  %ok1610 = and i1 %rok1610, %mok1610
  call void @check(i1 %ok1610, ptr @sub_cc_p_call_name)
  store i64 512, ptr @sub_cc_p_call_cell
  %r1611 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1611 = icmp eq i32 %r1611, 20
  %m1611 = load i64, ptr @sub_cc_p_call_cell
  %mok1611 = icmp eq i64 %m1611, 480
  %ok1611 = and i1 %rok1611, %mok1611
  call void @check(i1 %ok1611, ptr @sub_cc_p_call_name)
  store i64 512, ptr @sub_cc_p_call_cell
  %r1612 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1612 = icmp eq i32 %r1612, 10
  %m1612 = load i64, ptr @sub_cc_p_call_cell
  %mok1612 = icmp eq i64 %m1612, 0
  %ok1612 = and i1 %rok1612, %mok1612
  call void @check(i1 %ok1612, ptr @sub_cc_p_call_name)
  store i64 512, ptr @sub_cc_p_call_cell
  %r1613 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1613 = icmp eq i32 %r1613, 20
  %m1613 = load i64, ptr @sub_cc_p_call_cell
  %mok1613 = icmp eq i64 %m1613, -9223372036854775295
  %ok1613 = and i1 %rok1613, %mok1613
  call void @check(i1 %ok1613, ptr @sub_cc_p_call_name)
  store i64 512, ptr @sub_cc_p_call_cell
  %r1614 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1614 = icmp eq i32 %r1614, 10
  %m1614 = load i64, ptr @sub_cc_p_call_cell
  %mok1614 = icmp eq i64 %m1614, -9223372036854775297
  %ok1614 = and i1 %rok1614, %mok1614
  call void @check(i1 %ok1614, ptr @sub_cc_p_call_name)
  store i64 4294967296, ptr @sub_cc_p_call_cell
  %r1615 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1615 = icmp eq i32 %r1615, 10
  %m1615 = load i64, ptr @sub_cc_p_call_cell
  %mok1615 = icmp eq i64 %m1615, 4294967296
  %ok1615 = and i1 %rok1615, %mok1615
  call void @check(i1 %ok1615, ptr @sub_cc_p_call_name)
  store i64 4294967296, ptr @sub_cc_p_call_cell
  %r1616 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1616 = icmp eq i32 %r1616, 20
  %m1616 = load i64, ptr @sub_cc_p_call_cell
  %mok1616 = icmp eq i64 %m1616, 4294967294
  %ok1616 = and i1 %rok1616, %mok1616
  call void @check(i1 %ok1616, ptr @sub_cc_p_call_name)
  store i64 4294967296, ptr @sub_cc_p_call_cell
  %r1617 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1617 = icmp eq i32 %r1617, 20
  %m1617 = load i64, ptr @sub_cc_p_call_cell
  %mok1617 = icmp eq i64 %m1617, 4294967264
  %ok1617 = and i1 %rok1617, %mok1617
  call void @check(i1 %ok1617, ptr @sub_cc_p_call_name)
  store i64 4294967296, ptr @sub_cc_p_call_cell
  %r1618 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1618 = icmp eq i32 %r1618, 10
  %m1618 = load i64, ptr @sub_cc_p_call_cell
  %mok1618 = icmp eq i64 %m1618, 4294966784
  %ok1618 = and i1 %rok1618, %mok1618
  call void @check(i1 %ok1618, ptr @sub_cc_p_call_name)
  store i64 4294967296, ptr @sub_cc_p_call_cell
  %r1619 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1619 = icmp eq i32 %r1619, 20
  %m1619 = load i64, ptr @sub_cc_p_call_cell
  %mok1619 = icmp eq i64 %m1619, -9223372032559808511
  %ok1619 = and i1 %rok1619, %mok1619
  call void @check(i1 %ok1619, ptr @sub_cc_p_call_name)
  store i64 4294967296, ptr @sub_cc_p_call_cell
  %r1620 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1620 = icmp eq i32 %r1620, 10
  %m1620 = load i64, ptr @sub_cc_p_call_cell
  %mok1620 = icmp eq i64 %m1620, -9223372032559808513
  %ok1620 = and i1 %rok1620, %mok1620
  call void @check(i1 %ok1620, ptr @sub_cc_p_call_name)
  store i64 9223372036854775807, ptr @sub_cc_p_call_cell
  %r1621 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1621 = icmp eq i32 %r1621, 10
  %m1621 = load i64, ptr @sub_cc_p_call_cell
  %mok1621 = icmp eq i64 %m1621, 9223372036854775807
  %ok1621 = and i1 %rok1621, %mok1621
  call void @check(i1 %ok1621, ptr @sub_cc_p_call_name)
  store i64 9223372036854775807, ptr @sub_cc_p_call_cell
  %r1622 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1622 = icmp eq i32 %r1622, 20
  %m1622 = load i64, ptr @sub_cc_p_call_cell
  %mok1622 = icmp eq i64 %m1622, 9223372036854775805
  %ok1622 = and i1 %rok1622, %mok1622
  call void @check(i1 %ok1622, ptr @sub_cc_p_call_name)
  store i64 9223372036854775807, ptr @sub_cc_p_call_cell
  %r1623 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1623 = icmp eq i32 %r1623, 20
  %m1623 = load i64, ptr @sub_cc_p_call_cell
  %mok1623 = icmp eq i64 %m1623, 9223372036854775775
  %ok1623 = and i1 %rok1623, %mok1623
  call void @check(i1 %ok1623, ptr @sub_cc_p_call_name)
  store i64 9223372036854775807, ptr @sub_cc_p_call_cell
  %r1624 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1624 = icmp eq i32 %r1624, 10
  %m1624 = load i64, ptr @sub_cc_p_call_cell
  %mok1624 = icmp eq i64 %m1624, 9223372036854775295
  %ok1624 = and i1 %rok1624, %mok1624
  call void @check(i1 %ok1624, ptr @sub_cc_p_call_name)
  store i64 9223372036854775807, ptr @sub_cc_p_call_cell
  %r1625 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1625 = icmp eq i32 %r1625, 10
  %m1625 = load i64, ptr @sub_cc_p_call_cell
  %mok1625 = icmp eq i64 %m1625, 0
  %ok1625 = and i1 %rok1625, %mok1625
  call void @check(i1 %ok1625, ptr @sub_cc_p_call_name)
  store i64 9223372036854775807, ptr @sub_cc_p_call_cell
  %r1626 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1626 = icmp eq i32 %r1626, 20
  %m1626 = load i64, ptr @sub_cc_p_call_cell
  %mok1626 = icmp eq i64 %m1626, -2
  %ok1626 = and i1 %rok1626, %mok1626
  call void @check(i1 %ok1626, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_call_cell
  %r1627 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1627 = icmp eq i32 %r1627, 10
  %m1627 = load i64, ptr @sub_cc_p_call_cell
  %mok1627 = icmp eq i64 %m1627, -9223372036854775808
  %ok1627 = and i1 %rok1627, %mok1627
  call void @check(i1 %ok1627, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_call_cell
  %r1628 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1628 = icmp eq i32 %r1628, 20
  %m1628 = load i64, ptr @sub_cc_p_call_cell
  %mok1628 = icmp eq i64 %m1628, 9223372036854775806
  %ok1628 = and i1 %rok1628, %mok1628
  call void @check(i1 %ok1628, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_call_cell
  %r1629 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1629 = icmp eq i32 %r1629, 20
  %m1629 = load i64, ptr @sub_cc_p_call_cell
  %mok1629 = icmp eq i64 %m1629, 9223372036854775776
  %ok1629 = and i1 %rok1629, %mok1629
  call void @check(i1 %ok1629, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_call_cell
  %r1630 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1630 = icmp eq i32 %r1630, 10
  %m1630 = load i64, ptr @sub_cc_p_call_cell
  %mok1630 = icmp eq i64 %m1630, 9223372036854775296
  %ok1630 = and i1 %rok1630, %mok1630
  call void @check(i1 %ok1630, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_call_cell
  %r1631 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1631 = icmp eq i32 %r1631, 20
  %m1631 = load i64, ptr @sub_cc_p_call_cell
  %mok1631 = icmp eq i64 %m1631, 1
  %ok1631 = and i1 %rok1631, %mok1631
  call void @check(i1 %ok1631, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_call_cell
  %r1632 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1632 = icmp eq i32 %r1632, 10
  %m1632 = load i64, ptr @sub_cc_p_call_cell
  %mok1632 = icmp eq i64 %m1632, -1
  %ok1632 = and i1 %rok1632, %mok1632
  call void @check(i1 %ok1632, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_call_cell
  %r1633 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1633 = icmp eq i32 %r1633, 20
  %m1633 = load i64, ptr @sub_cc_p_call_cell
  %mok1633 = icmp eq i64 %m1633, -9223372036854775807
  %ok1633 = and i1 %rok1633, %mok1633
  call void @check(i1 %ok1633, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_call_cell
  %r1634 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1634 = icmp eq i32 %r1634, 10
  %m1634 = load i64, ptr @sub_cc_p_call_cell
  %mok1634 = icmp eq i64 %m1634, 9223372036854775807
  %ok1634 = and i1 %rok1634, %mok1634
  call void @check(i1 %ok1634, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_call_cell
  %r1635 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1635 = icmp eq i32 %r1635, 10
  %m1635 = load i64, ptr @sub_cc_p_call_cell
  %mok1635 = icmp eq i64 %m1635, 9223372036854775777
  %ok1635 = and i1 %rok1635, %mok1635
  call void @check(i1 %ok1635, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_call_cell
  %r1636 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1636 = icmp eq i32 %r1636, 20
  %m1636 = load i64, ptr @sub_cc_p_call_cell
  %mok1636 = icmp eq i64 %m1636, 9223372036854775297
  %ok1636 = and i1 %rok1636, %mok1636
  call void @check(i1 %ok1636, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_call_cell
  %r1637 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1637 = icmp eq i32 %r1637, 20
  %m1637 = load i64, ptr @sub_cc_p_call_cell
  %mok1637 = icmp eq i64 %m1637, 2
  %ok1637 = and i1 %rok1637, %mok1637
  call void @check(i1 %ok1637, ptr @sub_cc_p_call_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_call_cell
  %r1638 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1638 = icmp eq i32 %r1638, 10
  %m1638 = load i64, ptr @sub_cc_p_call_cell
  %mok1638 = icmp eq i64 %m1638, 0
  %ok1638 = and i1 %rok1638, %mok1638
  call void @check(i1 %ok1638, ptr @sub_cc_p_call_name)
  store i64 -1, ptr @sub_cc_p_call_cell
  %r1639 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 0, i1 false)
  %rok1639 = icmp eq i32 %r1639, 10
  %m1639 = load i64, ptr @sub_cc_p_call_cell
  %mok1639 = icmp eq i64 %m1639, -1
  %ok1639 = and i1 %rok1639, %mok1639
  call void @check(i1 %ok1639, ptr @sub_cc_p_call_name)
  store i64 -1, ptr @sub_cc_p_call_cell
  %r1640 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 2, i1 true)
  %rok1640 = icmp eq i32 %r1640, 20
  %m1640 = load i64, ptr @sub_cc_p_call_cell
  %mok1640 = icmp eq i64 %m1640, -3
  %ok1640 = and i1 %rok1640, %mok1640
  call void @check(i1 %ok1640, ptr @sub_cc_p_call_name)
  store i64 -1, ptr @sub_cc_p_call_cell
  %r1641 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 32, i1 false)
  %rok1641 = icmp eq i32 %r1641, 20
  %m1641 = load i64, ptr @sub_cc_p_call_cell
  %mok1641 = icmp eq i64 %m1641, -33
  %ok1641 = and i1 %rok1641, %mok1641
  call void @check(i1 %ok1641, ptr @sub_cc_p_call_name)
  store i64 -1, ptr @sub_cc_p_call_cell
  %r1642 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 512, i1 true)
  %rok1642 = icmp eq i32 %r1642, 10
  %m1642 = load i64, ptr @sub_cc_p_call_cell
  %mok1642 = icmp eq i64 %m1642, -513
  %ok1642 = and i1 %rok1642, %mok1642
  call void @check(i1 %ok1642, ptr @sub_cc_p_call_name)
  store i64 -1, ptr @sub_cc_p_call_cell
  %r1643 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 9223372036854775807, i1 false)
  %rok1643 = icmp eq i32 %r1643, 10
  %m1643 = load i64, ptr @sub_cc_p_call_cell
  %mok1643 = icmp eq i64 %m1643, -9223372036854775808
  %ok1643 = and i1 %rok1643, %mok1643
  call void @check(i1 %ok1643, ptr @sub_cc_p_call_name)
  store i64 -1, ptr @sub_cc_p_call_cell
  %r1644 = call i32 @sub_cc_p_call(ptr @sub_cc_p_call_cell, i64 -9223372036854775807, i1 true)
  %rok1644 = icmp eq i32 %r1644, 20
  %m1644 = load i64, ptr @sub_cc_p_call_cell
  %mok1644 = icmp eq i64 %m1644, 9223372036854775806
  %ok1644 = and i1 %rok1644, %mok1644
  call void @check(i1 %ok1644, ptr @sub_cc_p_call_name)
  store i64 0, ptr @sub_cc_p_join_cell
  %r1645 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1645 = icmp eq i32 %r1645, 10
  %m1645 = load i64, ptr @sub_cc_p_join_cell
  %mok1645 = icmp eq i64 %m1645, 0
  %ok1645 = and i1 %rok1645, %mok1645
  call void @check(i1 %ok1645, ptr @sub_cc_p_join_name)
  store i64 0, ptr @sub_cc_p_join_cell
  %r1646 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1646 = icmp eq i32 %r1646, 20
  %m1646 = load i64, ptr @sub_cc_p_join_cell
  %mok1646 = icmp eq i64 %m1646, -2
  %ok1646 = and i1 %rok1646, %mok1646
  call void @check(i1 %ok1646, ptr @sub_cc_p_join_name)
  store i64 0, ptr @sub_cc_p_join_cell
  %r1647 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1647 = icmp eq i32 %r1647, 20
  %m1647 = load i64, ptr @sub_cc_p_join_cell
  %mok1647 = icmp eq i64 %m1647, -32
  %ok1647 = and i1 %rok1647, %mok1647
  call void @check(i1 %ok1647, ptr @sub_cc_p_join_name)
  store i64 0, ptr @sub_cc_p_join_cell
  %r1648 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1648 = icmp eq i32 %r1648, 10
  %m1648 = load i64, ptr @sub_cc_p_join_cell
  %mok1648 = icmp eq i64 %m1648, -512
  %ok1648 = and i1 %rok1648, %mok1648
  call void @check(i1 %ok1648, ptr @sub_cc_p_join_name)
  store i64 0, ptr @sub_cc_p_join_cell
  %r1649 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1649 = icmp eq i32 %r1649, 20
  %m1649 = load i64, ptr @sub_cc_p_join_cell
  %mok1649 = icmp eq i64 %m1649, -9223372036854775807
  %ok1649 = and i1 %rok1649, %mok1649
  call void @check(i1 %ok1649, ptr @sub_cc_p_join_name)
  store i64 0, ptr @sub_cc_p_join_cell
  %r1650 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1650 = icmp eq i32 %r1650, 10
  %m1650 = load i64, ptr @sub_cc_p_join_cell
  %mok1650 = icmp eq i64 %m1650, 9223372036854775807
  %ok1650 = and i1 %rok1650, %mok1650
  call void @check(i1 %ok1650, ptr @sub_cc_p_join_name)
  store i64 1, ptr @sub_cc_p_join_cell
  %r1651 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1651 = icmp eq i32 %r1651, 20
  %m1651 = load i64, ptr @sub_cc_p_join_cell
  %mok1651 = icmp eq i64 %m1651, 1
  %ok1651 = and i1 %rok1651, %mok1651
  call void @check(i1 %ok1651, ptr @sub_cc_p_join_name)
  store i64 1, ptr @sub_cc_p_join_cell
  %r1652 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1652 = icmp eq i32 %r1652, 10
  %m1652 = load i64, ptr @sub_cc_p_join_cell
  %mok1652 = icmp eq i64 %m1652, -1
  %ok1652 = and i1 %rok1652, %mok1652
  call void @check(i1 %ok1652, ptr @sub_cc_p_join_name)
  store i64 1, ptr @sub_cc_p_join_cell
  %r1653 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1653 = icmp eq i32 %r1653, 10
  %m1653 = load i64, ptr @sub_cc_p_join_cell
  %mok1653 = icmp eq i64 %m1653, -31
  %ok1653 = and i1 %rok1653, %mok1653
  call void @check(i1 %ok1653, ptr @sub_cc_p_join_name)
  store i64 1, ptr @sub_cc_p_join_cell
  %r1654 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1654 = icmp eq i32 %r1654, 20
  %m1654 = load i64, ptr @sub_cc_p_join_cell
  %mok1654 = icmp eq i64 %m1654, -511
  %ok1654 = and i1 %rok1654, %mok1654
  call void @check(i1 %ok1654, ptr @sub_cc_p_join_name)
  store i64 1, ptr @sub_cc_p_join_cell
  %r1655 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1655 = icmp eq i32 %r1655, 20
  %m1655 = load i64, ptr @sub_cc_p_join_cell
  %mok1655 = icmp eq i64 %m1655, -9223372036854775806
  %ok1655 = and i1 %rok1655, %mok1655
  call void @check(i1 %ok1655, ptr @sub_cc_p_join_name)
  store i64 1, ptr @sub_cc_p_join_cell
  %r1656 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1656 = icmp eq i32 %r1656, 10
  %m1656 = load i64, ptr @sub_cc_p_join_cell
  %mok1656 = icmp eq i64 %m1656, -9223372036854775808
  %ok1656 = and i1 %rok1656, %mok1656
  call void @check(i1 %ok1656, ptr @sub_cc_p_join_name)
  store i64 2, ptr @sub_cc_p_join_cell
  %r1657 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1657 = icmp eq i32 %r1657, 20
  %m1657 = load i64, ptr @sub_cc_p_join_cell
  %mok1657 = icmp eq i64 %m1657, 2
  %ok1657 = and i1 %rok1657, %mok1657
  call void @check(i1 %ok1657, ptr @sub_cc_p_join_name)
  store i64 2, ptr @sub_cc_p_join_cell
  %r1658 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1658 = icmp eq i32 %r1658, 10
  %m1658 = load i64, ptr @sub_cc_p_join_cell
  %mok1658 = icmp eq i64 %m1658, 0
  %ok1658 = and i1 %rok1658, %mok1658
  call void @check(i1 %ok1658, ptr @sub_cc_p_join_name)
  store i64 2, ptr @sub_cc_p_join_cell
  %r1659 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1659 = icmp eq i32 %r1659, 10
  %m1659 = load i64, ptr @sub_cc_p_join_cell
  %mok1659 = icmp eq i64 %m1659, -30
  %ok1659 = and i1 %rok1659, %mok1659
  call void @check(i1 %ok1659, ptr @sub_cc_p_join_name)
  store i64 2, ptr @sub_cc_p_join_cell
  %r1660 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1660 = icmp eq i32 %r1660, 20
  %m1660 = load i64, ptr @sub_cc_p_join_cell
  %mok1660 = icmp eq i64 %m1660, -510
  %ok1660 = and i1 %rok1660, %mok1660
  call void @check(i1 %ok1660, ptr @sub_cc_p_join_name)
  store i64 2, ptr @sub_cc_p_join_cell
  %r1661 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1661 = icmp eq i32 %r1661, 10
  %m1661 = load i64, ptr @sub_cc_p_join_cell
  %mok1661 = icmp eq i64 %m1661, -9223372036854775805
  %ok1661 = and i1 %rok1661, %mok1661
  call void @check(i1 %ok1661, ptr @sub_cc_p_join_name)
  store i64 2, ptr @sub_cc_p_join_cell
  %r1662 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1662 = icmp eq i32 %r1662, 20
  %m1662 = load i64, ptr @sub_cc_p_join_cell
  %mok1662 = icmp eq i64 %m1662, -9223372036854775807
  %ok1662 = and i1 %rok1662, %mok1662
  call void @check(i1 %ok1662, ptr @sub_cc_p_join_name)
  store i64 5, ptr @sub_cc_p_join_cell
  %r1663 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1663 = icmp eq i32 %r1663, 10
  %m1663 = load i64, ptr @sub_cc_p_join_cell
  %mok1663 = icmp eq i64 %m1663, 5
  %ok1663 = and i1 %rok1663, %mok1663
  call void @check(i1 %ok1663, ptr @sub_cc_p_join_name)
  store i64 5, ptr @sub_cc_p_join_cell
  %r1664 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1664 = icmp eq i32 %r1664, 10
  %m1664 = load i64, ptr @sub_cc_p_join_cell
  %mok1664 = icmp eq i64 %m1664, 3
  %ok1664 = and i1 %rok1664, %mok1664
  call void @check(i1 %ok1664, ptr @sub_cc_p_join_name)
  store i64 5, ptr @sub_cc_p_join_cell
  %r1665 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1665 = icmp eq i32 %r1665, 20
  %m1665 = load i64, ptr @sub_cc_p_join_cell
  %mok1665 = icmp eq i64 %m1665, -27
  %ok1665 = and i1 %rok1665, %mok1665
  call void @check(i1 %ok1665, ptr @sub_cc_p_join_name)
  store i64 5, ptr @sub_cc_p_join_cell
  %r1666 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1666 = icmp eq i32 %r1666, 10
  %m1666 = load i64, ptr @sub_cc_p_join_cell
  %mok1666 = icmp eq i64 %m1666, -507
  %ok1666 = and i1 %rok1666, %mok1666
  call void @check(i1 %ok1666, ptr @sub_cc_p_join_name)
  store i64 5, ptr @sub_cc_p_join_cell
  %r1667 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1667 = icmp eq i32 %r1667, 10
  %m1667 = load i64, ptr @sub_cc_p_join_cell
  %mok1667 = icmp eq i64 %m1667, -9223372036854775802
  %ok1667 = and i1 %rok1667, %mok1667
  call void @check(i1 %ok1667, ptr @sub_cc_p_join_name)
  store i64 5, ptr @sub_cc_p_join_cell
  %r1668 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1668 = icmp eq i32 %r1668, 20
  %m1668 = load i64, ptr @sub_cc_p_join_cell
  %mok1668 = icmp eq i64 %m1668, -9223372036854775804
  %ok1668 = and i1 %rok1668, %mok1668
  call void @check(i1 %ok1668, ptr @sub_cc_p_join_name)
  store i64 32, ptr @sub_cc_p_join_cell
  %r1669 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1669 = icmp eq i32 %r1669, 20
  %m1669 = load i64, ptr @sub_cc_p_join_cell
  %mok1669 = icmp eq i64 %m1669, 32
  %ok1669 = and i1 %rok1669, %mok1669
  call void @check(i1 %ok1669, ptr @sub_cc_p_join_name)
  store i64 32, ptr @sub_cc_p_join_cell
  %r1670 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1670 = icmp eq i32 %r1670, 10
  %m1670 = load i64, ptr @sub_cc_p_join_cell
  %mok1670 = icmp eq i64 %m1670, 30
  %ok1670 = and i1 %rok1670, %mok1670
  call void @check(i1 %ok1670, ptr @sub_cc_p_join_name)
  store i64 32, ptr @sub_cc_p_join_cell
  %r1671 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1671 = icmp eq i32 %r1671, 10
  %m1671 = load i64, ptr @sub_cc_p_join_cell
  %mok1671 = icmp eq i64 %m1671, 0
  %ok1671 = and i1 %rok1671, %mok1671
  call void @check(i1 %ok1671, ptr @sub_cc_p_join_name)
  store i64 32, ptr @sub_cc_p_join_cell
  %r1672 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1672 = icmp eq i32 %r1672, 20
  %m1672 = load i64, ptr @sub_cc_p_join_cell
  %mok1672 = icmp eq i64 %m1672, -480
  %ok1672 = and i1 %rok1672, %mok1672
  call void @check(i1 %ok1672, ptr @sub_cc_p_join_name)
  store i64 32, ptr @sub_cc_p_join_cell
  %r1673 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1673 = icmp eq i32 %r1673, 10
  %m1673 = load i64, ptr @sub_cc_p_join_cell
  %mok1673 = icmp eq i64 %m1673, -9223372036854775775
  %ok1673 = and i1 %rok1673, %mok1673
  call void @check(i1 %ok1673, ptr @sub_cc_p_join_name)
  store i64 32, ptr @sub_cc_p_join_cell
  %r1674 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1674 = icmp eq i32 %r1674, 20
  %m1674 = load i64, ptr @sub_cc_p_join_cell
  %mok1674 = icmp eq i64 %m1674, -9223372036854775777
  %ok1674 = and i1 %rok1674, %mok1674
  call void @check(i1 %ok1674, ptr @sub_cc_p_join_name)
  store i64 35, ptr @sub_cc_p_join_cell
  %r1675 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1675 = icmp eq i32 %r1675, 20
  %m1675 = load i64, ptr @sub_cc_p_join_cell
  %mok1675 = icmp eq i64 %m1675, 35
  %ok1675 = and i1 %rok1675, %mok1675
  call void @check(i1 %ok1675, ptr @sub_cc_p_join_name)
  store i64 35, ptr @sub_cc_p_join_cell
  %r1676 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1676 = icmp eq i32 %r1676, 10
  %m1676 = load i64, ptr @sub_cc_p_join_cell
  %mok1676 = icmp eq i64 %m1676, 33
  %ok1676 = and i1 %rok1676, %mok1676
  call void @check(i1 %ok1676, ptr @sub_cc_p_join_name)
  store i64 35, ptr @sub_cc_p_join_cell
  %r1677 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1677 = icmp eq i32 %r1677, 10
  %m1677 = load i64, ptr @sub_cc_p_join_cell
  %mok1677 = icmp eq i64 %m1677, 3
  %ok1677 = and i1 %rok1677, %mok1677
  call void @check(i1 %ok1677, ptr @sub_cc_p_join_name)
  store i64 35, ptr @sub_cc_p_join_cell
  %r1678 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1678 = icmp eq i32 %r1678, 20
  %m1678 = load i64, ptr @sub_cc_p_join_cell
  %mok1678 = icmp eq i64 %m1678, -477
  %ok1678 = and i1 %rok1678, %mok1678
  call void @check(i1 %ok1678, ptr @sub_cc_p_join_name)
  store i64 35, ptr @sub_cc_p_join_cell
  %r1679 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1679 = icmp eq i32 %r1679, 10
  %m1679 = load i64, ptr @sub_cc_p_join_cell
  %mok1679 = icmp eq i64 %m1679, -9223372036854775772
  %ok1679 = and i1 %rok1679, %mok1679
  call void @check(i1 %ok1679, ptr @sub_cc_p_join_name)
  store i64 35, ptr @sub_cc_p_join_cell
  %r1680 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1680 = icmp eq i32 %r1680, 10
  %m1680 = load i64, ptr @sub_cc_p_join_cell
  %mok1680 = icmp eq i64 %m1680, -9223372036854775774
  %ok1680 = and i1 %rok1680, %mok1680
  call void @check(i1 %ok1680, ptr @sub_cc_p_join_name)
  store i64 512, ptr @sub_cc_p_join_cell
  %r1681 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1681 = icmp eq i32 %r1681, 10
  %m1681 = load i64, ptr @sub_cc_p_join_cell
  %mok1681 = icmp eq i64 %m1681, 512
  %ok1681 = and i1 %rok1681, %mok1681
  call void @check(i1 %ok1681, ptr @sub_cc_p_join_name)
  store i64 512, ptr @sub_cc_p_join_cell
  %r1682 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1682 = icmp eq i32 %r1682, 20
  %m1682 = load i64, ptr @sub_cc_p_join_cell
  %mok1682 = icmp eq i64 %m1682, 510
  %ok1682 = and i1 %rok1682, %mok1682
  call void @check(i1 %ok1682, ptr @sub_cc_p_join_name)
  store i64 512, ptr @sub_cc_p_join_cell
  %r1683 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1683 = icmp eq i32 %r1683, 20
  %m1683 = load i64, ptr @sub_cc_p_join_cell
  %mok1683 = icmp eq i64 %m1683, 480
  %ok1683 = and i1 %rok1683, %mok1683
  call void @check(i1 %ok1683, ptr @sub_cc_p_join_name)
  store i64 512, ptr @sub_cc_p_join_cell
  %r1684 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1684 = icmp eq i32 %r1684, 10
  %m1684 = load i64, ptr @sub_cc_p_join_cell
  %mok1684 = icmp eq i64 %m1684, 0
  %ok1684 = and i1 %rok1684, %mok1684
  call void @check(i1 %ok1684, ptr @sub_cc_p_join_name)
  store i64 512, ptr @sub_cc_p_join_cell
  %r1685 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1685 = icmp eq i32 %r1685, 20
  %m1685 = load i64, ptr @sub_cc_p_join_cell
  %mok1685 = icmp eq i64 %m1685, -9223372036854775295
  %ok1685 = and i1 %rok1685, %mok1685
  call void @check(i1 %ok1685, ptr @sub_cc_p_join_name)
  store i64 512, ptr @sub_cc_p_join_cell
  %r1686 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1686 = icmp eq i32 %r1686, 10
  %m1686 = load i64, ptr @sub_cc_p_join_cell
  %mok1686 = icmp eq i64 %m1686, -9223372036854775297
  %ok1686 = and i1 %rok1686, %mok1686
  call void @check(i1 %ok1686, ptr @sub_cc_p_join_name)
  store i64 4294967296, ptr @sub_cc_p_join_cell
  %r1687 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1687 = icmp eq i32 %r1687, 10
  %m1687 = load i64, ptr @sub_cc_p_join_cell
  %mok1687 = icmp eq i64 %m1687, 4294967296
  %ok1687 = and i1 %rok1687, %mok1687
  call void @check(i1 %ok1687, ptr @sub_cc_p_join_name)
  store i64 4294967296, ptr @sub_cc_p_join_cell
  %r1688 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1688 = icmp eq i32 %r1688, 20
  %m1688 = load i64, ptr @sub_cc_p_join_cell
  %mok1688 = icmp eq i64 %m1688, 4294967294
  %ok1688 = and i1 %rok1688, %mok1688
  call void @check(i1 %ok1688, ptr @sub_cc_p_join_name)
  store i64 4294967296, ptr @sub_cc_p_join_cell
  %r1689 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1689 = icmp eq i32 %r1689, 20
  %m1689 = load i64, ptr @sub_cc_p_join_cell
  %mok1689 = icmp eq i64 %m1689, 4294967264
  %ok1689 = and i1 %rok1689, %mok1689
  call void @check(i1 %ok1689, ptr @sub_cc_p_join_name)
  store i64 4294967296, ptr @sub_cc_p_join_cell
  %r1690 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1690 = icmp eq i32 %r1690, 10
  %m1690 = load i64, ptr @sub_cc_p_join_cell
  %mok1690 = icmp eq i64 %m1690, 4294966784
  %ok1690 = and i1 %rok1690, %mok1690
  call void @check(i1 %ok1690, ptr @sub_cc_p_join_name)
  store i64 4294967296, ptr @sub_cc_p_join_cell
  %r1691 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1691 = icmp eq i32 %r1691, 20
  %m1691 = load i64, ptr @sub_cc_p_join_cell
  %mok1691 = icmp eq i64 %m1691, -9223372032559808511
  %ok1691 = and i1 %rok1691, %mok1691
  call void @check(i1 %ok1691, ptr @sub_cc_p_join_name)
  store i64 4294967296, ptr @sub_cc_p_join_cell
  %r1692 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1692 = icmp eq i32 %r1692, 10
  %m1692 = load i64, ptr @sub_cc_p_join_cell
  %mok1692 = icmp eq i64 %m1692, -9223372032559808513
  %ok1692 = and i1 %rok1692, %mok1692
  call void @check(i1 %ok1692, ptr @sub_cc_p_join_name)
  store i64 9223372036854775807, ptr @sub_cc_p_join_cell
  %r1693 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1693 = icmp eq i32 %r1693, 10
  %m1693 = load i64, ptr @sub_cc_p_join_cell
  %mok1693 = icmp eq i64 %m1693, 9223372036854775807
  %ok1693 = and i1 %rok1693, %mok1693
  call void @check(i1 %ok1693, ptr @sub_cc_p_join_name)
  store i64 9223372036854775807, ptr @sub_cc_p_join_cell
  %r1694 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1694 = icmp eq i32 %r1694, 20
  %m1694 = load i64, ptr @sub_cc_p_join_cell
  %mok1694 = icmp eq i64 %m1694, 9223372036854775805
  %ok1694 = and i1 %rok1694, %mok1694
  call void @check(i1 %ok1694, ptr @sub_cc_p_join_name)
  store i64 9223372036854775807, ptr @sub_cc_p_join_cell
  %r1695 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1695 = icmp eq i32 %r1695, 20
  %m1695 = load i64, ptr @sub_cc_p_join_cell
  %mok1695 = icmp eq i64 %m1695, 9223372036854775775
  %ok1695 = and i1 %rok1695, %mok1695
  call void @check(i1 %ok1695, ptr @sub_cc_p_join_name)
  store i64 9223372036854775807, ptr @sub_cc_p_join_cell
  %r1696 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1696 = icmp eq i32 %r1696, 10
  %m1696 = load i64, ptr @sub_cc_p_join_cell
  %mok1696 = icmp eq i64 %m1696, 9223372036854775295
  %ok1696 = and i1 %rok1696, %mok1696
  call void @check(i1 %ok1696, ptr @sub_cc_p_join_name)
  store i64 9223372036854775807, ptr @sub_cc_p_join_cell
  %r1697 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1697 = icmp eq i32 %r1697, 10
  %m1697 = load i64, ptr @sub_cc_p_join_cell
  %mok1697 = icmp eq i64 %m1697, 0
  %ok1697 = and i1 %rok1697, %mok1697
  call void @check(i1 %ok1697, ptr @sub_cc_p_join_name)
  store i64 9223372036854775807, ptr @sub_cc_p_join_cell
  %r1698 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1698 = icmp eq i32 %r1698, 20
  %m1698 = load i64, ptr @sub_cc_p_join_cell
  %mok1698 = icmp eq i64 %m1698, -2
  %ok1698 = and i1 %rok1698, %mok1698
  call void @check(i1 %ok1698, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_join_cell
  %r1699 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1699 = icmp eq i32 %r1699, 10
  %m1699 = load i64, ptr @sub_cc_p_join_cell
  %mok1699 = icmp eq i64 %m1699, -9223372036854775808
  %ok1699 = and i1 %rok1699, %mok1699
  call void @check(i1 %ok1699, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_join_cell
  %r1700 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1700 = icmp eq i32 %r1700, 20
  %m1700 = load i64, ptr @sub_cc_p_join_cell
  %mok1700 = icmp eq i64 %m1700, 9223372036854775806
  %ok1700 = and i1 %rok1700, %mok1700
  call void @check(i1 %ok1700, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_join_cell
  %r1701 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1701 = icmp eq i32 %r1701, 20
  %m1701 = load i64, ptr @sub_cc_p_join_cell
  %mok1701 = icmp eq i64 %m1701, 9223372036854775776
  %ok1701 = and i1 %rok1701, %mok1701
  call void @check(i1 %ok1701, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_join_cell
  %r1702 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1702 = icmp eq i32 %r1702, 10
  %m1702 = load i64, ptr @sub_cc_p_join_cell
  %mok1702 = icmp eq i64 %m1702, 9223372036854775296
  %ok1702 = and i1 %rok1702, %mok1702
  call void @check(i1 %ok1702, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_join_cell
  %r1703 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1703 = icmp eq i32 %r1703, 20
  %m1703 = load i64, ptr @sub_cc_p_join_cell
  %mok1703 = icmp eq i64 %m1703, 1
  %ok1703 = and i1 %rok1703, %mok1703
  call void @check(i1 %ok1703, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775808, ptr @sub_cc_p_join_cell
  %r1704 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1704 = icmp eq i32 %r1704, 10
  %m1704 = load i64, ptr @sub_cc_p_join_cell
  %mok1704 = icmp eq i64 %m1704, -1
  %ok1704 = and i1 %rok1704, %mok1704
  call void @check(i1 %ok1704, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_join_cell
  %r1705 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1705 = icmp eq i32 %r1705, 20
  %m1705 = load i64, ptr @sub_cc_p_join_cell
  %mok1705 = icmp eq i64 %m1705, -9223372036854775807
  %ok1705 = and i1 %rok1705, %mok1705
  call void @check(i1 %ok1705, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_join_cell
  %r1706 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1706 = icmp eq i32 %r1706, 10
  %m1706 = load i64, ptr @sub_cc_p_join_cell
  %mok1706 = icmp eq i64 %m1706, 9223372036854775807
  %ok1706 = and i1 %rok1706, %mok1706
  call void @check(i1 %ok1706, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_join_cell
  %r1707 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1707 = icmp eq i32 %r1707, 10
  %m1707 = load i64, ptr @sub_cc_p_join_cell
  %mok1707 = icmp eq i64 %m1707, 9223372036854775777
  %ok1707 = and i1 %rok1707, %mok1707
  call void @check(i1 %ok1707, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_join_cell
  %r1708 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1708 = icmp eq i32 %r1708, 20
  %m1708 = load i64, ptr @sub_cc_p_join_cell
  %mok1708 = icmp eq i64 %m1708, 9223372036854775297
  %ok1708 = and i1 %rok1708, %mok1708
  call void @check(i1 %ok1708, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_join_cell
  %r1709 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1709 = icmp eq i32 %r1709, 20
  %m1709 = load i64, ptr @sub_cc_p_join_cell
  %mok1709 = icmp eq i64 %m1709, 2
  %ok1709 = and i1 %rok1709, %mok1709
  call void @check(i1 %ok1709, ptr @sub_cc_p_join_name)
  store i64 -9223372036854775807, ptr @sub_cc_p_join_cell
  %r1710 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1710 = icmp eq i32 %r1710, 10
  %m1710 = load i64, ptr @sub_cc_p_join_cell
  %mok1710 = icmp eq i64 %m1710, 0
  %ok1710 = and i1 %rok1710, %mok1710
  call void @check(i1 %ok1710, ptr @sub_cc_p_join_name)
  store i64 -1, ptr @sub_cc_p_join_cell
  %r1711 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 0, i1 false)
  %rok1711 = icmp eq i32 %r1711, 10
  %m1711 = load i64, ptr @sub_cc_p_join_cell
  %mok1711 = icmp eq i64 %m1711, -1
  %ok1711 = and i1 %rok1711, %mok1711
  call void @check(i1 %ok1711, ptr @sub_cc_p_join_name)
  store i64 -1, ptr @sub_cc_p_join_cell
  %r1712 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 2, i1 true)
  %rok1712 = icmp eq i32 %r1712, 20
  %m1712 = load i64, ptr @sub_cc_p_join_cell
  %mok1712 = icmp eq i64 %m1712, -3
  %ok1712 = and i1 %rok1712, %mok1712
  call void @check(i1 %ok1712, ptr @sub_cc_p_join_name)
  store i64 -1, ptr @sub_cc_p_join_cell
  %r1713 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 32, i1 false)
  %rok1713 = icmp eq i32 %r1713, 20
  %m1713 = load i64, ptr @sub_cc_p_join_cell
  %mok1713 = icmp eq i64 %m1713, -33
  %ok1713 = and i1 %rok1713, %mok1713
  call void @check(i1 %ok1713, ptr @sub_cc_p_join_name)
  store i64 -1, ptr @sub_cc_p_join_cell
  %r1714 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 512, i1 true)
  %rok1714 = icmp eq i32 %r1714, 10
  %m1714 = load i64, ptr @sub_cc_p_join_cell
  %mok1714 = icmp eq i64 %m1714, -513
  %ok1714 = and i1 %rok1714, %mok1714
  call void @check(i1 %ok1714, ptr @sub_cc_p_join_name)
  store i64 -1, ptr @sub_cc_p_join_cell
  %r1715 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 9223372036854775807, i1 false)
  %rok1715 = icmp eq i32 %r1715, 10
  %m1715 = load i64, ptr @sub_cc_p_join_cell
  %mok1715 = icmp eq i64 %m1715, -9223372036854775808
  %ok1715 = and i1 %rok1715, %mok1715
  call void @check(i1 %ok1715, ptr @sub_cc_p_join_name)
  store i64 -1, ptr @sub_cc_p_join_cell
  %r1716 = call i32 @sub_cc_p_join(ptr @sub_cc_p_join_cell, i64 -9223372036854775807, i1 true)
  %rok1716 = icmp eq i32 %r1716, 20
  %m1716 = load i64, ptr @sub_cc_p_join_cell
  %mok1716 = icmp eq i64 %m1716, 9223372036854775806
  %ok1716 = and i1 %rok1716, %mok1716
  call void @check(i1 %ok1716, ptr @sub_cc_p_join_name)
  store i16 0, ptr @and_cc_e_call_cell
  %r1717 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1717 = icmp eq i32 %r1717, 10
  %m1717 = load i16, ptr @and_cc_e_call_cell
  %mok1717 = icmp eq i16 %m1717, 0
  %ok1717 = and i1 %rok1717, %mok1717
  call void @check(i1 %ok1717, ptr @and_cc_e_call_name)
  store i16 0, ptr @and_cc_e_call_cell
  %r1718 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1718 = icmp eq i32 %r1718, 10
  %m1718 = load i16, ptr @and_cc_e_call_cell
  %mok1718 = icmp eq i16 %m1718, 0
  %ok1718 = and i1 %rok1718, %mok1718
  call void @check(i1 %ok1718, ptr @and_cc_e_call_name)
  store i16 0, ptr @and_cc_e_call_cell
  %r1719 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1719 = icmp eq i32 %r1719, 10
  %m1719 = load i16, ptr @and_cc_e_call_cell
  %mok1719 = icmp eq i16 %m1719, 0
  %ok1719 = and i1 %rok1719, %mok1719
  call void @check(i1 %ok1719, ptr @and_cc_e_call_name)
  store i16 0, ptr @and_cc_e_call_cell
  %r1720 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1720 = icmp eq i32 %r1720, 10
  %m1720 = load i16, ptr @and_cc_e_call_cell
  %mok1720 = icmp eq i16 %m1720, 0
  %ok1720 = and i1 %rok1720, %mok1720
  call void @check(i1 %ok1720, ptr @and_cc_e_call_name)
  store i16 0, ptr @and_cc_e_call_cell
  %r1721 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1721 = icmp eq i32 %r1721, 10
  %m1721 = load i16, ptr @and_cc_e_call_cell
  %mok1721 = icmp eq i16 %m1721, 0
  %ok1721 = and i1 %rok1721, %mok1721
  call void @check(i1 %ok1721, ptr @and_cc_e_call_name)
  store i16 0, ptr @and_cc_e_call_cell
  %r1722 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1722 = icmp eq i32 %r1722, 10
  %m1722 = load i16, ptr @and_cc_e_call_cell
  %mok1722 = icmp eq i16 %m1722, 0
  %ok1722 = and i1 %rok1722, %mok1722
  call void @check(i1 %ok1722, ptr @and_cc_e_call_name)
  store i16 1, ptr @and_cc_e_call_cell
  %r1723 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1723 = icmp eq i32 %r1723, 10
  %m1723 = load i16, ptr @and_cc_e_call_cell
  %mok1723 = icmp eq i16 %m1723, 0
  %ok1723 = and i1 %rok1723, %mok1723
  call void @check(i1 %ok1723, ptr @and_cc_e_call_name)
  store i16 1, ptr @and_cc_e_call_cell
  %r1724 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1724 = icmp eq i32 %r1724, 10
  %m1724 = load i16, ptr @and_cc_e_call_cell
  %mok1724 = icmp eq i16 %m1724, 0
  %ok1724 = and i1 %rok1724, %mok1724
  call void @check(i1 %ok1724, ptr @and_cc_e_call_name)
  store i16 1, ptr @and_cc_e_call_cell
  %r1725 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1725 = icmp eq i32 %r1725, 10
  %m1725 = load i16, ptr @and_cc_e_call_cell
  %mok1725 = icmp eq i16 %m1725, 0
  %ok1725 = and i1 %rok1725, %mok1725
  call void @check(i1 %ok1725, ptr @and_cc_e_call_name)
  store i16 1, ptr @and_cc_e_call_cell
  %r1726 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1726 = icmp eq i32 %r1726, 10
  %m1726 = load i16, ptr @and_cc_e_call_cell
  %mok1726 = icmp eq i16 %m1726, 0
  %ok1726 = and i1 %rok1726, %mok1726
  call void @check(i1 %ok1726, ptr @and_cc_e_call_name)
  store i16 1, ptr @and_cc_e_call_cell
  %r1727 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1727 = icmp eq i32 %r1727, 20
  %m1727 = load i16, ptr @and_cc_e_call_cell
  %mok1727 = icmp eq i16 %m1727, 1
  %ok1727 = and i1 %rok1727, %mok1727
  call void @check(i1 %ok1727, ptr @and_cc_e_call_name)
  store i16 1, ptr @and_cc_e_call_cell
  %r1728 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1728 = icmp eq i32 %r1728, 20
  %m1728 = load i16, ptr @and_cc_e_call_cell
  %mok1728 = icmp eq i16 %m1728, 1
  %ok1728 = and i1 %rok1728, %mok1728
  call void @check(i1 %ok1728, ptr @and_cc_e_call_name)
  store i16 2, ptr @and_cc_e_call_cell
  %r1729 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1729 = icmp eq i32 %r1729, 10
  %m1729 = load i16, ptr @and_cc_e_call_cell
  %mok1729 = icmp eq i16 %m1729, 0
  %ok1729 = and i1 %rok1729, %mok1729
  call void @check(i1 %ok1729, ptr @and_cc_e_call_name)
  store i16 2, ptr @and_cc_e_call_cell
  %r1730 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1730 = icmp eq i32 %r1730, 20
  %m1730 = load i16, ptr @and_cc_e_call_cell
  %mok1730 = icmp eq i16 %m1730, 2
  %ok1730 = and i1 %rok1730, %mok1730
  call void @check(i1 %ok1730, ptr @and_cc_e_call_name)
  store i16 2, ptr @and_cc_e_call_cell
  %r1731 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1731 = icmp eq i32 %r1731, 10
  %m1731 = load i16, ptr @and_cc_e_call_cell
  %mok1731 = icmp eq i16 %m1731, 0
  %ok1731 = and i1 %rok1731, %mok1731
  call void @check(i1 %ok1731, ptr @and_cc_e_call_name)
  store i16 2, ptr @and_cc_e_call_cell
  %r1732 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1732 = icmp eq i32 %r1732, 10
  %m1732 = load i16, ptr @and_cc_e_call_cell
  %mok1732 = icmp eq i16 %m1732, 0
  %ok1732 = and i1 %rok1732, %mok1732
  call void @check(i1 %ok1732, ptr @and_cc_e_call_name)
  store i16 2, ptr @and_cc_e_call_cell
  %r1733 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1733 = icmp eq i32 %r1733, 20
  %m1733 = load i16, ptr @and_cc_e_call_cell
  %mok1733 = icmp eq i16 %m1733, 2
  %ok1733 = and i1 %rok1733, %mok1733
  call void @check(i1 %ok1733, ptr @and_cc_e_call_name)
  store i16 2, ptr @and_cc_e_call_cell
  %r1734 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1734 = icmp eq i32 %r1734, 10
  %m1734 = load i16, ptr @and_cc_e_call_cell
  %mok1734 = icmp eq i16 %m1734, 0
  %ok1734 = and i1 %rok1734, %mok1734
  call void @check(i1 %ok1734, ptr @and_cc_e_call_name)
  store i16 5, ptr @and_cc_e_call_cell
  %r1735 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1735 = icmp eq i32 %r1735, 10
  %m1735 = load i16, ptr @and_cc_e_call_cell
  %mok1735 = icmp eq i16 %m1735, 0
  %ok1735 = and i1 %rok1735, %mok1735
  call void @check(i1 %ok1735, ptr @and_cc_e_call_name)
  store i16 5, ptr @and_cc_e_call_cell
  %r1736 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1736 = icmp eq i32 %r1736, 10
  %m1736 = load i16, ptr @and_cc_e_call_cell
  %mok1736 = icmp eq i16 %m1736, 0
  %ok1736 = and i1 %rok1736, %mok1736
  call void @check(i1 %ok1736, ptr @and_cc_e_call_name)
  store i16 5, ptr @and_cc_e_call_cell
  %r1737 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1737 = icmp eq i32 %r1737, 10
  %m1737 = load i16, ptr @and_cc_e_call_cell
  %mok1737 = icmp eq i16 %m1737, 0
  %ok1737 = and i1 %rok1737, %mok1737
  call void @check(i1 %ok1737, ptr @and_cc_e_call_name)
  store i16 5, ptr @and_cc_e_call_cell
  %r1738 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1738 = icmp eq i32 %r1738, 10
  %m1738 = load i16, ptr @and_cc_e_call_cell
  %mok1738 = icmp eq i16 %m1738, 0
  %ok1738 = and i1 %rok1738, %mok1738
  call void @check(i1 %ok1738, ptr @and_cc_e_call_name)
  store i16 5, ptr @and_cc_e_call_cell
  %r1739 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1739 = icmp eq i32 %r1739, 20
  %m1739 = load i16, ptr @and_cc_e_call_cell
  %mok1739 = icmp eq i16 %m1739, 5
  %ok1739 = and i1 %rok1739, %mok1739
  call void @check(i1 %ok1739, ptr @and_cc_e_call_name)
  store i16 5, ptr @and_cc_e_call_cell
  %r1740 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1740 = icmp eq i32 %r1740, 20
  %m1740 = load i16, ptr @and_cc_e_call_cell
  %mok1740 = icmp eq i16 %m1740, 1
  %ok1740 = and i1 %rok1740, %mok1740
  call void @check(i1 %ok1740, ptr @and_cc_e_call_name)
  store i16 32, ptr @and_cc_e_call_cell
  %r1741 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1741 = icmp eq i32 %r1741, 10
  %m1741 = load i16, ptr @and_cc_e_call_cell
  %mok1741 = icmp eq i16 %m1741, 0
  %ok1741 = and i1 %rok1741, %mok1741
  call void @check(i1 %ok1741, ptr @and_cc_e_call_name)
  store i16 32, ptr @and_cc_e_call_cell
  %r1742 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1742 = icmp eq i32 %r1742, 10
  %m1742 = load i16, ptr @and_cc_e_call_cell
  %mok1742 = icmp eq i16 %m1742, 0
  %ok1742 = and i1 %rok1742, %mok1742
  call void @check(i1 %ok1742, ptr @and_cc_e_call_name)
  store i16 32, ptr @and_cc_e_call_cell
  %r1743 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1743 = icmp eq i32 %r1743, 20
  %m1743 = load i16, ptr @and_cc_e_call_cell
  %mok1743 = icmp eq i16 %m1743, 32
  %ok1743 = and i1 %rok1743, %mok1743
  call void @check(i1 %ok1743, ptr @and_cc_e_call_name)
  store i16 32, ptr @and_cc_e_call_cell
  %r1744 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1744 = icmp eq i32 %r1744, 10
  %m1744 = load i16, ptr @and_cc_e_call_cell
  %mok1744 = icmp eq i16 %m1744, 0
  %ok1744 = and i1 %rok1744, %mok1744
  call void @check(i1 %ok1744, ptr @and_cc_e_call_name)
  store i16 32, ptr @and_cc_e_call_cell
  %r1745 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1745 = icmp eq i32 %r1745, 20
  %m1745 = load i16, ptr @and_cc_e_call_cell
  %mok1745 = icmp eq i16 %m1745, 32
  %ok1745 = and i1 %rok1745, %mok1745
  call void @check(i1 %ok1745, ptr @and_cc_e_call_name)
  store i16 32, ptr @and_cc_e_call_cell
  %r1746 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1746 = icmp eq i32 %r1746, 10
  %m1746 = load i16, ptr @and_cc_e_call_cell
  %mok1746 = icmp eq i16 %m1746, 0
  %ok1746 = and i1 %rok1746, %mok1746
  call void @check(i1 %ok1746, ptr @and_cc_e_call_name)
  store i16 35, ptr @and_cc_e_call_cell
  %r1747 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1747 = icmp eq i32 %r1747, 10
  %m1747 = load i16, ptr @and_cc_e_call_cell
  %mok1747 = icmp eq i16 %m1747, 0
  %ok1747 = and i1 %rok1747, %mok1747
  call void @check(i1 %ok1747, ptr @and_cc_e_call_name)
  store i16 35, ptr @and_cc_e_call_cell
  %r1748 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1748 = icmp eq i32 %r1748, 20
  %m1748 = load i16, ptr @and_cc_e_call_cell
  %mok1748 = icmp eq i16 %m1748, 2
  %ok1748 = and i1 %rok1748, %mok1748
  call void @check(i1 %ok1748, ptr @and_cc_e_call_name)
  store i16 35, ptr @and_cc_e_call_cell
  %r1749 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1749 = icmp eq i32 %r1749, 20
  %m1749 = load i16, ptr @and_cc_e_call_cell
  %mok1749 = icmp eq i16 %m1749, 32
  %ok1749 = and i1 %rok1749, %mok1749
  call void @check(i1 %ok1749, ptr @and_cc_e_call_name)
  store i16 35, ptr @and_cc_e_call_cell
  %r1750 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1750 = icmp eq i32 %r1750, 10
  %m1750 = load i16, ptr @and_cc_e_call_cell
  %mok1750 = icmp eq i16 %m1750, 0
  %ok1750 = and i1 %rok1750, %mok1750
  call void @check(i1 %ok1750, ptr @and_cc_e_call_name)
  store i16 35, ptr @and_cc_e_call_cell
  %r1751 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1751 = icmp eq i32 %r1751, 20
  %m1751 = load i16, ptr @and_cc_e_call_cell
  %mok1751 = icmp eq i16 %m1751, 35
  %ok1751 = and i1 %rok1751, %mok1751
  call void @check(i1 %ok1751, ptr @and_cc_e_call_name)
  store i16 35, ptr @and_cc_e_call_cell
  %r1752 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1752 = icmp eq i32 %r1752, 20
  %m1752 = load i16, ptr @and_cc_e_call_cell
  %mok1752 = icmp eq i16 %m1752, 1
  %ok1752 = and i1 %rok1752, %mok1752
  call void @check(i1 %ok1752, ptr @and_cc_e_call_name)
  store i16 256, ptr @and_cc_e_call_cell
  %r1753 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1753 = icmp eq i32 %r1753, 10
  %m1753 = load i16, ptr @and_cc_e_call_cell
  %mok1753 = icmp eq i16 %m1753, 0
  %ok1753 = and i1 %rok1753, %mok1753
  call void @check(i1 %ok1753, ptr @and_cc_e_call_name)
  store i16 256, ptr @and_cc_e_call_cell
  %r1754 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1754 = icmp eq i32 %r1754, 10
  %m1754 = load i16, ptr @and_cc_e_call_cell
  %mok1754 = icmp eq i16 %m1754, 0
  %ok1754 = and i1 %rok1754, %mok1754
  call void @check(i1 %ok1754, ptr @and_cc_e_call_name)
  store i16 256, ptr @and_cc_e_call_cell
  %r1755 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1755 = icmp eq i32 %r1755, 10
  %m1755 = load i16, ptr @and_cc_e_call_cell
  %mok1755 = icmp eq i16 %m1755, 0
  %ok1755 = and i1 %rok1755, %mok1755
  call void @check(i1 %ok1755, ptr @and_cc_e_call_name)
  store i16 256, ptr @and_cc_e_call_cell
  %r1756 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1756 = icmp eq i32 %r1756, 20
  %m1756 = load i16, ptr @and_cc_e_call_cell
  %mok1756 = icmp eq i16 %m1756, 256
  %ok1756 = and i1 %rok1756, %mok1756
  call void @check(i1 %ok1756, ptr @and_cc_e_call_name)
  store i16 256, ptr @and_cc_e_call_cell
  %r1757 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1757 = icmp eq i32 %r1757, 20
  %m1757 = load i16, ptr @and_cc_e_call_cell
  %mok1757 = icmp eq i16 %m1757, 256
  %ok1757 = and i1 %rok1757, %mok1757
  call void @check(i1 %ok1757, ptr @and_cc_e_call_name)
  store i16 256, ptr @and_cc_e_call_cell
  %r1758 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1758 = icmp eq i32 %r1758, 10
  %m1758 = load i16, ptr @and_cc_e_call_cell
  %mok1758 = icmp eq i16 %m1758, 0
  %ok1758 = and i1 %rok1758, %mok1758
  call void @check(i1 %ok1758, ptr @and_cc_e_call_name)
  store i16 512, ptr @and_cc_e_call_cell
  %r1759 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1759 = icmp eq i32 %r1759, 10
  %m1759 = load i16, ptr @and_cc_e_call_cell
  %mok1759 = icmp eq i16 %m1759, 0
  %ok1759 = and i1 %rok1759, %mok1759
  call void @check(i1 %ok1759, ptr @and_cc_e_call_name)
  store i16 512, ptr @and_cc_e_call_cell
  %r1760 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1760 = icmp eq i32 %r1760, 10
  %m1760 = load i16, ptr @and_cc_e_call_cell
  %mok1760 = icmp eq i16 %m1760, 0
  %ok1760 = and i1 %rok1760, %mok1760
  call void @check(i1 %ok1760, ptr @and_cc_e_call_name)
  store i16 512, ptr @and_cc_e_call_cell
  %r1761 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1761 = icmp eq i32 %r1761, 10
  %m1761 = load i16, ptr @and_cc_e_call_cell
  %mok1761 = icmp eq i16 %m1761, 0
  %ok1761 = and i1 %rok1761, %mok1761
  call void @check(i1 %ok1761, ptr @and_cc_e_call_name)
  store i16 512, ptr @and_cc_e_call_cell
  %r1762 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1762 = icmp eq i32 %r1762, 10
  %m1762 = load i16, ptr @and_cc_e_call_cell
  %mok1762 = icmp eq i16 %m1762, 0
  %ok1762 = and i1 %rok1762, %mok1762
  call void @check(i1 %ok1762, ptr @and_cc_e_call_name)
  store i16 512, ptr @and_cc_e_call_cell
  %r1763 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1763 = icmp eq i32 %r1763, 20
  %m1763 = load i16, ptr @and_cc_e_call_cell
  %mok1763 = icmp eq i16 %m1763, 512
  %ok1763 = and i1 %rok1763, %mok1763
  call void @check(i1 %ok1763, ptr @and_cc_e_call_name)
  store i16 512, ptr @and_cc_e_call_cell
  %r1764 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1764 = icmp eq i32 %r1764, 10
  %m1764 = load i16, ptr @and_cc_e_call_cell
  %mok1764 = icmp eq i16 %m1764, 0
  %ok1764 = and i1 %rok1764, %mok1764
  call void @check(i1 %ok1764, ptr @and_cc_e_call_name)
  store i16 32767, ptr @and_cc_e_call_cell
  %r1765 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1765 = icmp eq i32 %r1765, 10
  %m1765 = load i16, ptr @and_cc_e_call_cell
  %mok1765 = icmp eq i16 %m1765, 0
  %ok1765 = and i1 %rok1765, %mok1765
  call void @check(i1 %ok1765, ptr @and_cc_e_call_name)
  store i16 32767, ptr @and_cc_e_call_cell
  %r1766 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1766 = icmp eq i32 %r1766, 20
  %m1766 = load i16, ptr @and_cc_e_call_cell
  %mok1766 = icmp eq i16 %m1766, 2
  %ok1766 = and i1 %rok1766, %mok1766
  call void @check(i1 %ok1766, ptr @and_cc_e_call_name)
  store i16 32767, ptr @and_cc_e_call_cell
  %r1767 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1767 = icmp eq i32 %r1767, 20
  %m1767 = load i16, ptr @and_cc_e_call_cell
  %mok1767 = icmp eq i16 %m1767, 32
  %ok1767 = and i1 %rok1767, %mok1767
  call void @check(i1 %ok1767, ptr @and_cc_e_call_name)
  store i16 32767, ptr @and_cc_e_call_cell
  %r1768 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1768 = icmp eq i32 %r1768, 20
  %m1768 = load i16, ptr @and_cc_e_call_cell
  %mok1768 = icmp eq i16 %m1768, 256
  %ok1768 = and i1 %rok1768, %mok1768
  call void @check(i1 %ok1768, ptr @and_cc_e_call_name)
  store i16 32767, ptr @and_cc_e_call_cell
  %r1769 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1769 = icmp eq i32 %r1769, 20
  %m1769 = load i16, ptr @and_cc_e_call_cell
  %mok1769 = icmp eq i16 %m1769, 32767
  %ok1769 = and i1 %rok1769, %mok1769
  call void @check(i1 %ok1769, ptr @and_cc_e_call_name)
  store i16 32767, ptr @and_cc_e_call_cell
  %r1770 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1770 = icmp eq i32 %r1770, 20
  %m1770 = load i16, ptr @and_cc_e_call_cell
  %mok1770 = icmp eq i16 %m1770, 1
  %ok1770 = and i1 %rok1770, %mok1770
  call void @check(i1 %ok1770, ptr @and_cc_e_call_name)
  store i16 -32768, ptr @and_cc_e_call_cell
  %r1771 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1771 = icmp eq i32 %r1771, 10
  %m1771 = load i16, ptr @and_cc_e_call_cell
  %mok1771 = icmp eq i16 %m1771, 0
  %ok1771 = and i1 %rok1771, %mok1771
  call void @check(i1 %ok1771, ptr @and_cc_e_call_name)
  store i16 -32768, ptr @and_cc_e_call_cell
  %r1772 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1772 = icmp eq i32 %r1772, 10
  %m1772 = load i16, ptr @and_cc_e_call_cell
  %mok1772 = icmp eq i16 %m1772, 0
  %ok1772 = and i1 %rok1772, %mok1772
  call void @check(i1 %ok1772, ptr @and_cc_e_call_name)
  store i16 -32768, ptr @and_cc_e_call_cell
  %r1773 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1773 = icmp eq i32 %r1773, 10
  %m1773 = load i16, ptr @and_cc_e_call_cell
  %mok1773 = icmp eq i16 %m1773, 0
  %ok1773 = and i1 %rok1773, %mok1773
  call void @check(i1 %ok1773, ptr @and_cc_e_call_name)
  store i16 -32768, ptr @and_cc_e_call_cell
  %r1774 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1774 = icmp eq i32 %r1774, 10
  %m1774 = load i16, ptr @and_cc_e_call_cell
  %mok1774 = icmp eq i16 %m1774, 0
  %ok1774 = and i1 %rok1774, %mok1774
  call void @check(i1 %ok1774, ptr @and_cc_e_call_name)
  store i16 -32768, ptr @and_cc_e_call_cell
  %r1775 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1775 = icmp eq i32 %r1775, 10
  %m1775 = load i16, ptr @and_cc_e_call_cell
  %mok1775 = icmp eq i16 %m1775, 0
  %ok1775 = and i1 %rok1775, %mok1775
  call void @check(i1 %ok1775, ptr @and_cc_e_call_name)
  store i16 -32768, ptr @and_cc_e_call_cell
  %r1776 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1776 = icmp eq i32 %r1776, 20
  %m1776 = load i16, ptr @and_cc_e_call_cell
  %mok1776 = icmp eq i16 %m1776, -32768
  %ok1776 = and i1 %rok1776, %mok1776
  call void @check(i1 %ok1776, ptr @and_cc_e_call_name)
  store i16 -32767, ptr @and_cc_e_call_cell
  %r1777 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1777 = icmp eq i32 %r1777, 10
  %m1777 = load i16, ptr @and_cc_e_call_cell
  %mok1777 = icmp eq i16 %m1777, 0
  %ok1777 = and i1 %rok1777, %mok1777
  call void @check(i1 %ok1777, ptr @and_cc_e_call_name)
  store i16 -32767, ptr @and_cc_e_call_cell
  %r1778 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1778 = icmp eq i32 %r1778, 10
  %m1778 = load i16, ptr @and_cc_e_call_cell
  %mok1778 = icmp eq i16 %m1778, 0
  %ok1778 = and i1 %rok1778, %mok1778
  call void @check(i1 %ok1778, ptr @and_cc_e_call_name)
  store i16 -32767, ptr @and_cc_e_call_cell
  %r1779 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1779 = icmp eq i32 %r1779, 10
  %m1779 = load i16, ptr @and_cc_e_call_cell
  %mok1779 = icmp eq i16 %m1779, 0
  %ok1779 = and i1 %rok1779, %mok1779
  call void @check(i1 %ok1779, ptr @and_cc_e_call_name)
  store i16 -32767, ptr @and_cc_e_call_cell
  %r1780 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1780 = icmp eq i32 %r1780, 10
  %m1780 = load i16, ptr @and_cc_e_call_cell
  %mok1780 = icmp eq i16 %m1780, 0
  %ok1780 = and i1 %rok1780, %mok1780
  call void @check(i1 %ok1780, ptr @and_cc_e_call_name)
  store i16 -32767, ptr @and_cc_e_call_cell
  %r1781 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1781 = icmp eq i32 %r1781, 20
  %m1781 = load i16, ptr @and_cc_e_call_cell
  %mok1781 = icmp eq i16 %m1781, 1
  %ok1781 = and i1 %rok1781, %mok1781
  call void @check(i1 %ok1781, ptr @and_cc_e_call_name)
  store i16 -32767, ptr @and_cc_e_call_cell
  %r1782 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1782 = icmp eq i32 %r1782, 20
  %m1782 = load i16, ptr @and_cc_e_call_cell
  %mok1782 = icmp eq i16 %m1782, -32767
  %ok1782 = and i1 %rok1782, %mok1782
  call void @check(i1 %ok1782, ptr @and_cc_e_call_name)
  store i16 -1, ptr @and_cc_e_call_cell
  %r1783 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 0, i1 false)
  %rok1783 = icmp eq i32 %r1783, 10
  %m1783 = load i16, ptr @and_cc_e_call_cell
  %mok1783 = icmp eq i16 %m1783, 0
  %ok1783 = and i1 %rok1783, %mok1783
  call void @check(i1 %ok1783, ptr @and_cc_e_call_name)
  store i16 -1, ptr @and_cc_e_call_cell
  %r1784 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 2, i1 true)
  %rok1784 = icmp eq i32 %r1784, 20
  %m1784 = load i16, ptr @and_cc_e_call_cell
  %mok1784 = icmp eq i16 %m1784, 2
  %ok1784 = and i1 %rok1784, %mok1784
  call void @check(i1 %ok1784, ptr @and_cc_e_call_name)
  store i16 -1, ptr @and_cc_e_call_cell
  %r1785 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32, i1 false)
  %rok1785 = icmp eq i32 %r1785, 20
  %m1785 = load i16, ptr @and_cc_e_call_cell
  %mok1785 = icmp eq i16 %m1785, 32
  %ok1785 = and i1 %rok1785, %mok1785
  call void @check(i1 %ok1785, ptr @and_cc_e_call_name)
  store i16 -1, ptr @and_cc_e_call_cell
  %r1786 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 256, i1 true)
  %rok1786 = icmp eq i32 %r1786, 20
  %m1786 = load i16, ptr @and_cc_e_call_cell
  %mok1786 = icmp eq i16 %m1786, 256
  %ok1786 = and i1 %rok1786, %mok1786
  call void @check(i1 %ok1786, ptr @and_cc_e_call_name)
  store i16 -1, ptr @and_cc_e_call_cell
  %r1787 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 32767, i1 false)
  %rok1787 = icmp eq i32 %r1787, 20
  %m1787 = load i16, ptr @and_cc_e_call_cell
  %mok1787 = icmp eq i16 %m1787, 32767
  %ok1787 = and i1 %rok1787, %mok1787
  call void @check(i1 %ok1787, ptr @and_cc_e_call_name)
  store i16 -1, ptr @and_cc_e_call_cell
  %r1788 = call i32 @and_cc_e_call(ptr @and_cc_e_call_cell, i16 -32767, i1 true)
  %rok1788 = icmp eq i32 %r1788, 20
  %m1788 = load i16, ptr @and_cc_e_call_cell
  %mok1788 = icmp eq i16 %m1788, -32767
  %ok1788 = and i1 %rok1788, %mok1788
  call void @check(i1 %ok1788, ptr @and_cc_e_call_name)
  store i16 0, ptr @and_cc_e_join_cell
  %r1789 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1789 = icmp eq i32 %r1789, 10
  %m1789 = load i16, ptr @and_cc_e_join_cell
  %mok1789 = icmp eq i16 %m1789, 0
  %ok1789 = and i1 %rok1789, %mok1789
  call void @check(i1 %ok1789, ptr @and_cc_e_join_name)
  store i16 0, ptr @and_cc_e_join_cell
  %r1790 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1790 = icmp eq i32 %r1790, 10
  %m1790 = load i16, ptr @and_cc_e_join_cell
  %mok1790 = icmp eq i16 %m1790, 0
  %ok1790 = and i1 %rok1790, %mok1790
  call void @check(i1 %ok1790, ptr @and_cc_e_join_name)
  store i16 0, ptr @and_cc_e_join_cell
  %r1791 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1791 = icmp eq i32 %r1791, 10
  %m1791 = load i16, ptr @and_cc_e_join_cell
  %mok1791 = icmp eq i16 %m1791, 0
  %ok1791 = and i1 %rok1791, %mok1791
  call void @check(i1 %ok1791, ptr @and_cc_e_join_name)
  store i16 0, ptr @and_cc_e_join_cell
  %r1792 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1792 = icmp eq i32 %r1792, 10
  %m1792 = load i16, ptr @and_cc_e_join_cell
  %mok1792 = icmp eq i16 %m1792, 0
  %ok1792 = and i1 %rok1792, %mok1792
  call void @check(i1 %ok1792, ptr @and_cc_e_join_name)
  store i16 0, ptr @and_cc_e_join_cell
  %r1793 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1793 = icmp eq i32 %r1793, 10
  %m1793 = load i16, ptr @and_cc_e_join_cell
  %mok1793 = icmp eq i16 %m1793, 0
  %ok1793 = and i1 %rok1793, %mok1793
  call void @check(i1 %ok1793, ptr @and_cc_e_join_name)
  store i16 0, ptr @and_cc_e_join_cell
  %r1794 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1794 = icmp eq i32 %r1794, 10
  %m1794 = load i16, ptr @and_cc_e_join_cell
  %mok1794 = icmp eq i16 %m1794, 0
  %ok1794 = and i1 %rok1794, %mok1794
  call void @check(i1 %ok1794, ptr @and_cc_e_join_name)
  store i16 1, ptr @and_cc_e_join_cell
  %r1795 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1795 = icmp eq i32 %r1795, 10
  %m1795 = load i16, ptr @and_cc_e_join_cell
  %mok1795 = icmp eq i16 %m1795, 0
  %ok1795 = and i1 %rok1795, %mok1795
  call void @check(i1 %ok1795, ptr @and_cc_e_join_name)
  store i16 1, ptr @and_cc_e_join_cell
  %r1796 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1796 = icmp eq i32 %r1796, 10
  %m1796 = load i16, ptr @and_cc_e_join_cell
  %mok1796 = icmp eq i16 %m1796, 0
  %ok1796 = and i1 %rok1796, %mok1796
  call void @check(i1 %ok1796, ptr @and_cc_e_join_name)
  store i16 1, ptr @and_cc_e_join_cell
  %r1797 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1797 = icmp eq i32 %r1797, 10
  %m1797 = load i16, ptr @and_cc_e_join_cell
  %mok1797 = icmp eq i16 %m1797, 0
  %ok1797 = and i1 %rok1797, %mok1797
  call void @check(i1 %ok1797, ptr @and_cc_e_join_name)
  store i16 1, ptr @and_cc_e_join_cell
  %r1798 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1798 = icmp eq i32 %r1798, 10
  %m1798 = load i16, ptr @and_cc_e_join_cell
  %mok1798 = icmp eq i16 %m1798, 0
  %ok1798 = and i1 %rok1798, %mok1798
  call void @check(i1 %ok1798, ptr @and_cc_e_join_name)
  store i16 1, ptr @and_cc_e_join_cell
  %r1799 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1799 = icmp eq i32 %r1799, 20
  %m1799 = load i16, ptr @and_cc_e_join_cell
  %mok1799 = icmp eq i16 %m1799, 1
  %ok1799 = and i1 %rok1799, %mok1799
  call void @check(i1 %ok1799, ptr @and_cc_e_join_name)
  store i16 1, ptr @and_cc_e_join_cell
  %r1800 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1800 = icmp eq i32 %r1800, 20
  %m1800 = load i16, ptr @and_cc_e_join_cell
  %mok1800 = icmp eq i16 %m1800, 1
  %ok1800 = and i1 %rok1800, %mok1800
  call void @check(i1 %ok1800, ptr @and_cc_e_join_name)
  store i16 2, ptr @and_cc_e_join_cell
  %r1801 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1801 = icmp eq i32 %r1801, 10
  %m1801 = load i16, ptr @and_cc_e_join_cell
  %mok1801 = icmp eq i16 %m1801, 0
  %ok1801 = and i1 %rok1801, %mok1801
  call void @check(i1 %ok1801, ptr @and_cc_e_join_name)
  store i16 2, ptr @and_cc_e_join_cell
  %r1802 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1802 = icmp eq i32 %r1802, 20
  %m1802 = load i16, ptr @and_cc_e_join_cell
  %mok1802 = icmp eq i16 %m1802, 2
  %ok1802 = and i1 %rok1802, %mok1802
  call void @check(i1 %ok1802, ptr @and_cc_e_join_name)
  store i16 2, ptr @and_cc_e_join_cell
  %r1803 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1803 = icmp eq i32 %r1803, 10
  %m1803 = load i16, ptr @and_cc_e_join_cell
  %mok1803 = icmp eq i16 %m1803, 0
  %ok1803 = and i1 %rok1803, %mok1803
  call void @check(i1 %ok1803, ptr @and_cc_e_join_name)
  store i16 2, ptr @and_cc_e_join_cell
  %r1804 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1804 = icmp eq i32 %r1804, 10
  %m1804 = load i16, ptr @and_cc_e_join_cell
  %mok1804 = icmp eq i16 %m1804, 0
  %ok1804 = and i1 %rok1804, %mok1804
  call void @check(i1 %ok1804, ptr @and_cc_e_join_name)
  store i16 2, ptr @and_cc_e_join_cell
  %r1805 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1805 = icmp eq i32 %r1805, 20
  %m1805 = load i16, ptr @and_cc_e_join_cell
  %mok1805 = icmp eq i16 %m1805, 2
  %ok1805 = and i1 %rok1805, %mok1805
  call void @check(i1 %ok1805, ptr @and_cc_e_join_name)
  store i16 2, ptr @and_cc_e_join_cell
  %r1806 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1806 = icmp eq i32 %r1806, 10
  %m1806 = load i16, ptr @and_cc_e_join_cell
  %mok1806 = icmp eq i16 %m1806, 0
  %ok1806 = and i1 %rok1806, %mok1806
  call void @check(i1 %ok1806, ptr @and_cc_e_join_name)
  store i16 5, ptr @and_cc_e_join_cell
  %r1807 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1807 = icmp eq i32 %r1807, 10
  %m1807 = load i16, ptr @and_cc_e_join_cell
  %mok1807 = icmp eq i16 %m1807, 0
  %ok1807 = and i1 %rok1807, %mok1807
  call void @check(i1 %ok1807, ptr @and_cc_e_join_name)
  store i16 5, ptr @and_cc_e_join_cell
  %r1808 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1808 = icmp eq i32 %r1808, 10
  %m1808 = load i16, ptr @and_cc_e_join_cell
  %mok1808 = icmp eq i16 %m1808, 0
  %ok1808 = and i1 %rok1808, %mok1808
  call void @check(i1 %ok1808, ptr @and_cc_e_join_name)
  store i16 5, ptr @and_cc_e_join_cell
  %r1809 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1809 = icmp eq i32 %r1809, 10
  %m1809 = load i16, ptr @and_cc_e_join_cell
  %mok1809 = icmp eq i16 %m1809, 0
  %ok1809 = and i1 %rok1809, %mok1809
  call void @check(i1 %ok1809, ptr @and_cc_e_join_name)
  store i16 5, ptr @and_cc_e_join_cell
  %r1810 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1810 = icmp eq i32 %r1810, 10
  %m1810 = load i16, ptr @and_cc_e_join_cell
  %mok1810 = icmp eq i16 %m1810, 0
  %ok1810 = and i1 %rok1810, %mok1810
  call void @check(i1 %ok1810, ptr @and_cc_e_join_name)
  store i16 5, ptr @and_cc_e_join_cell
  %r1811 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1811 = icmp eq i32 %r1811, 20
  %m1811 = load i16, ptr @and_cc_e_join_cell
  %mok1811 = icmp eq i16 %m1811, 5
  %ok1811 = and i1 %rok1811, %mok1811
  call void @check(i1 %ok1811, ptr @and_cc_e_join_name)
  store i16 5, ptr @and_cc_e_join_cell
  %r1812 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1812 = icmp eq i32 %r1812, 20
  %m1812 = load i16, ptr @and_cc_e_join_cell
  %mok1812 = icmp eq i16 %m1812, 1
  %ok1812 = and i1 %rok1812, %mok1812
  call void @check(i1 %ok1812, ptr @and_cc_e_join_name)
  store i16 32, ptr @and_cc_e_join_cell
  %r1813 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1813 = icmp eq i32 %r1813, 10
  %m1813 = load i16, ptr @and_cc_e_join_cell
  %mok1813 = icmp eq i16 %m1813, 0
  %ok1813 = and i1 %rok1813, %mok1813
  call void @check(i1 %ok1813, ptr @and_cc_e_join_name)
  store i16 32, ptr @and_cc_e_join_cell
  %r1814 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1814 = icmp eq i32 %r1814, 10
  %m1814 = load i16, ptr @and_cc_e_join_cell
  %mok1814 = icmp eq i16 %m1814, 0
  %ok1814 = and i1 %rok1814, %mok1814
  call void @check(i1 %ok1814, ptr @and_cc_e_join_name)
  store i16 32, ptr @and_cc_e_join_cell
  %r1815 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1815 = icmp eq i32 %r1815, 20
  %m1815 = load i16, ptr @and_cc_e_join_cell
  %mok1815 = icmp eq i16 %m1815, 32
  %ok1815 = and i1 %rok1815, %mok1815
  call void @check(i1 %ok1815, ptr @and_cc_e_join_name)
  store i16 32, ptr @and_cc_e_join_cell
  %r1816 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1816 = icmp eq i32 %r1816, 10
  %m1816 = load i16, ptr @and_cc_e_join_cell
  %mok1816 = icmp eq i16 %m1816, 0
  %ok1816 = and i1 %rok1816, %mok1816
  call void @check(i1 %ok1816, ptr @and_cc_e_join_name)
  store i16 32, ptr @and_cc_e_join_cell
  %r1817 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1817 = icmp eq i32 %r1817, 20
  %m1817 = load i16, ptr @and_cc_e_join_cell
  %mok1817 = icmp eq i16 %m1817, 32
  %ok1817 = and i1 %rok1817, %mok1817
  call void @check(i1 %ok1817, ptr @and_cc_e_join_name)
  store i16 32, ptr @and_cc_e_join_cell
  %r1818 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1818 = icmp eq i32 %r1818, 10
  %m1818 = load i16, ptr @and_cc_e_join_cell
  %mok1818 = icmp eq i16 %m1818, 0
  %ok1818 = and i1 %rok1818, %mok1818
  call void @check(i1 %ok1818, ptr @and_cc_e_join_name)
  store i16 35, ptr @and_cc_e_join_cell
  %r1819 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1819 = icmp eq i32 %r1819, 10
  %m1819 = load i16, ptr @and_cc_e_join_cell
  %mok1819 = icmp eq i16 %m1819, 0
  %ok1819 = and i1 %rok1819, %mok1819
  call void @check(i1 %ok1819, ptr @and_cc_e_join_name)
  store i16 35, ptr @and_cc_e_join_cell
  %r1820 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1820 = icmp eq i32 %r1820, 20
  %m1820 = load i16, ptr @and_cc_e_join_cell
  %mok1820 = icmp eq i16 %m1820, 2
  %ok1820 = and i1 %rok1820, %mok1820
  call void @check(i1 %ok1820, ptr @and_cc_e_join_name)
  store i16 35, ptr @and_cc_e_join_cell
  %r1821 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1821 = icmp eq i32 %r1821, 20
  %m1821 = load i16, ptr @and_cc_e_join_cell
  %mok1821 = icmp eq i16 %m1821, 32
  %ok1821 = and i1 %rok1821, %mok1821
  call void @check(i1 %ok1821, ptr @and_cc_e_join_name)
  store i16 35, ptr @and_cc_e_join_cell
  %r1822 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1822 = icmp eq i32 %r1822, 10
  %m1822 = load i16, ptr @and_cc_e_join_cell
  %mok1822 = icmp eq i16 %m1822, 0
  %ok1822 = and i1 %rok1822, %mok1822
  call void @check(i1 %ok1822, ptr @and_cc_e_join_name)
  store i16 35, ptr @and_cc_e_join_cell
  %r1823 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1823 = icmp eq i32 %r1823, 20
  %m1823 = load i16, ptr @and_cc_e_join_cell
  %mok1823 = icmp eq i16 %m1823, 35
  %ok1823 = and i1 %rok1823, %mok1823
  call void @check(i1 %ok1823, ptr @and_cc_e_join_name)
  store i16 35, ptr @and_cc_e_join_cell
  %r1824 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1824 = icmp eq i32 %r1824, 20
  %m1824 = load i16, ptr @and_cc_e_join_cell
  %mok1824 = icmp eq i16 %m1824, 1
  %ok1824 = and i1 %rok1824, %mok1824
  call void @check(i1 %ok1824, ptr @and_cc_e_join_name)
  store i16 256, ptr @and_cc_e_join_cell
  %r1825 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1825 = icmp eq i32 %r1825, 10
  %m1825 = load i16, ptr @and_cc_e_join_cell
  %mok1825 = icmp eq i16 %m1825, 0
  %ok1825 = and i1 %rok1825, %mok1825
  call void @check(i1 %ok1825, ptr @and_cc_e_join_name)
  store i16 256, ptr @and_cc_e_join_cell
  %r1826 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1826 = icmp eq i32 %r1826, 10
  %m1826 = load i16, ptr @and_cc_e_join_cell
  %mok1826 = icmp eq i16 %m1826, 0
  %ok1826 = and i1 %rok1826, %mok1826
  call void @check(i1 %ok1826, ptr @and_cc_e_join_name)
  store i16 256, ptr @and_cc_e_join_cell
  %r1827 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1827 = icmp eq i32 %r1827, 10
  %m1827 = load i16, ptr @and_cc_e_join_cell
  %mok1827 = icmp eq i16 %m1827, 0
  %ok1827 = and i1 %rok1827, %mok1827
  call void @check(i1 %ok1827, ptr @and_cc_e_join_name)
  store i16 256, ptr @and_cc_e_join_cell
  %r1828 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1828 = icmp eq i32 %r1828, 20
  %m1828 = load i16, ptr @and_cc_e_join_cell
  %mok1828 = icmp eq i16 %m1828, 256
  %ok1828 = and i1 %rok1828, %mok1828
  call void @check(i1 %ok1828, ptr @and_cc_e_join_name)
  store i16 256, ptr @and_cc_e_join_cell
  %r1829 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1829 = icmp eq i32 %r1829, 20
  %m1829 = load i16, ptr @and_cc_e_join_cell
  %mok1829 = icmp eq i16 %m1829, 256
  %ok1829 = and i1 %rok1829, %mok1829
  call void @check(i1 %ok1829, ptr @and_cc_e_join_name)
  store i16 256, ptr @and_cc_e_join_cell
  %r1830 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1830 = icmp eq i32 %r1830, 10
  %m1830 = load i16, ptr @and_cc_e_join_cell
  %mok1830 = icmp eq i16 %m1830, 0
  %ok1830 = and i1 %rok1830, %mok1830
  call void @check(i1 %ok1830, ptr @and_cc_e_join_name)
  store i16 512, ptr @and_cc_e_join_cell
  %r1831 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1831 = icmp eq i32 %r1831, 10
  %m1831 = load i16, ptr @and_cc_e_join_cell
  %mok1831 = icmp eq i16 %m1831, 0
  %ok1831 = and i1 %rok1831, %mok1831
  call void @check(i1 %ok1831, ptr @and_cc_e_join_name)
  store i16 512, ptr @and_cc_e_join_cell
  %r1832 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1832 = icmp eq i32 %r1832, 10
  %m1832 = load i16, ptr @and_cc_e_join_cell
  %mok1832 = icmp eq i16 %m1832, 0
  %ok1832 = and i1 %rok1832, %mok1832
  call void @check(i1 %ok1832, ptr @and_cc_e_join_name)
  store i16 512, ptr @and_cc_e_join_cell
  %r1833 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1833 = icmp eq i32 %r1833, 10
  %m1833 = load i16, ptr @and_cc_e_join_cell
  %mok1833 = icmp eq i16 %m1833, 0
  %ok1833 = and i1 %rok1833, %mok1833
  call void @check(i1 %ok1833, ptr @and_cc_e_join_name)
  store i16 512, ptr @and_cc_e_join_cell
  %r1834 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1834 = icmp eq i32 %r1834, 10
  %m1834 = load i16, ptr @and_cc_e_join_cell
  %mok1834 = icmp eq i16 %m1834, 0
  %ok1834 = and i1 %rok1834, %mok1834
  call void @check(i1 %ok1834, ptr @and_cc_e_join_name)
  store i16 512, ptr @and_cc_e_join_cell
  %r1835 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1835 = icmp eq i32 %r1835, 20
  %m1835 = load i16, ptr @and_cc_e_join_cell
  %mok1835 = icmp eq i16 %m1835, 512
  %ok1835 = and i1 %rok1835, %mok1835
  call void @check(i1 %ok1835, ptr @and_cc_e_join_name)
  store i16 512, ptr @and_cc_e_join_cell
  %r1836 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1836 = icmp eq i32 %r1836, 10
  %m1836 = load i16, ptr @and_cc_e_join_cell
  %mok1836 = icmp eq i16 %m1836, 0
  %ok1836 = and i1 %rok1836, %mok1836
  call void @check(i1 %ok1836, ptr @and_cc_e_join_name)
  store i16 32767, ptr @and_cc_e_join_cell
  %r1837 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1837 = icmp eq i32 %r1837, 10
  %m1837 = load i16, ptr @and_cc_e_join_cell
  %mok1837 = icmp eq i16 %m1837, 0
  %ok1837 = and i1 %rok1837, %mok1837
  call void @check(i1 %ok1837, ptr @and_cc_e_join_name)
  store i16 32767, ptr @and_cc_e_join_cell
  %r1838 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1838 = icmp eq i32 %r1838, 20
  %m1838 = load i16, ptr @and_cc_e_join_cell
  %mok1838 = icmp eq i16 %m1838, 2
  %ok1838 = and i1 %rok1838, %mok1838
  call void @check(i1 %ok1838, ptr @and_cc_e_join_name)
  store i16 32767, ptr @and_cc_e_join_cell
  %r1839 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1839 = icmp eq i32 %r1839, 20
  %m1839 = load i16, ptr @and_cc_e_join_cell
  %mok1839 = icmp eq i16 %m1839, 32
  %ok1839 = and i1 %rok1839, %mok1839
  call void @check(i1 %ok1839, ptr @and_cc_e_join_name)
  store i16 32767, ptr @and_cc_e_join_cell
  %r1840 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1840 = icmp eq i32 %r1840, 20
  %m1840 = load i16, ptr @and_cc_e_join_cell
  %mok1840 = icmp eq i16 %m1840, 256
  %ok1840 = and i1 %rok1840, %mok1840
  call void @check(i1 %ok1840, ptr @and_cc_e_join_name)
  store i16 32767, ptr @and_cc_e_join_cell
  %r1841 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1841 = icmp eq i32 %r1841, 20
  %m1841 = load i16, ptr @and_cc_e_join_cell
  %mok1841 = icmp eq i16 %m1841, 32767
  %ok1841 = and i1 %rok1841, %mok1841
  call void @check(i1 %ok1841, ptr @and_cc_e_join_name)
  store i16 32767, ptr @and_cc_e_join_cell
  %r1842 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1842 = icmp eq i32 %r1842, 20
  %m1842 = load i16, ptr @and_cc_e_join_cell
  %mok1842 = icmp eq i16 %m1842, 1
  %ok1842 = and i1 %rok1842, %mok1842
  call void @check(i1 %ok1842, ptr @and_cc_e_join_name)
  store i16 -32768, ptr @and_cc_e_join_cell
  %r1843 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1843 = icmp eq i32 %r1843, 10
  %m1843 = load i16, ptr @and_cc_e_join_cell
  %mok1843 = icmp eq i16 %m1843, 0
  %ok1843 = and i1 %rok1843, %mok1843
  call void @check(i1 %ok1843, ptr @and_cc_e_join_name)
  store i16 -32768, ptr @and_cc_e_join_cell
  %r1844 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1844 = icmp eq i32 %r1844, 10
  %m1844 = load i16, ptr @and_cc_e_join_cell
  %mok1844 = icmp eq i16 %m1844, 0
  %ok1844 = and i1 %rok1844, %mok1844
  call void @check(i1 %ok1844, ptr @and_cc_e_join_name)
  store i16 -32768, ptr @and_cc_e_join_cell
  %r1845 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1845 = icmp eq i32 %r1845, 10
  %m1845 = load i16, ptr @and_cc_e_join_cell
  %mok1845 = icmp eq i16 %m1845, 0
  %ok1845 = and i1 %rok1845, %mok1845
  call void @check(i1 %ok1845, ptr @and_cc_e_join_name)
  store i16 -32768, ptr @and_cc_e_join_cell
  %r1846 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1846 = icmp eq i32 %r1846, 10
  %m1846 = load i16, ptr @and_cc_e_join_cell
  %mok1846 = icmp eq i16 %m1846, 0
  %ok1846 = and i1 %rok1846, %mok1846
  call void @check(i1 %ok1846, ptr @and_cc_e_join_name)
  store i16 -32768, ptr @and_cc_e_join_cell
  %r1847 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1847 = icmp eq i32 %r1847, 10
  %m1847 = load i16, ptr @and_cc_e_join_cell
  %mok1847 = icmp eq i16 %m1847, 0
  %ok1847 = and i1 %rok1847, %mok1847
  call void @check(i1 %ok1847, ptr @and_cc_e_join_name)
  store i16 -32768, ptr @and_cc_e_join_cell
  %r1848 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1848 = icmp eq i32 %r1848, 20
  %m1848 = load i16, ptr @and_cc_e_join_cell
  %mok1848 = icmp eq i16 %m1848, -32768
  %ok1848 = and i1 %rok1848, %mok1848
  call void @check(i1 %ok1848, ptr @and_cc_e_join_name)
  store i16 -32767, ptr @and_cc_e_join_cell
  %r1849 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1849 = icmp eq i32 %r1849, 10
  %m1849 = load i16, ptr @and_cc_e_join_cell
  %mok1849 = icmp eq i16 %m1849, 0
  %ok1849 = and i1 %rok1849, %mok1849
  call void @check(i1 %ok1849, ptr @and_cc_e_join_name)
  store i16 -32767, ptr @and_cc_e_join_cell
  %r1850 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1850 = icmp eq i32 %r1850, 10
  %m1850 = load i16, ptr @and_cc_e_join_cell
  %mok1850 = icmp eq i16 %m1850, 0
  %ok1850 = and i1 %rok1850, %mok1850
  call void @check(i1 %ok1850, ptr @and_cc_e_join_name)
  store i16 -32767, ptr @and_cc_e_join_cell
  %r1851 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1851 = icmp eq i32 %r1851, 10
  %m1851 = load i16, ptr @and_cc_e_join_cell
  %mok1851 = icmp eq i16 %m1851, 0
  %ok1851 = and i1 %rok1851, %mok1851
  call void @check(i1 %ok1851, ptr @and_cc_e_join_name)
  store i16 -32767, ptr @and_cc_e_join_cell
  %r1852 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1852 = icmp eq i32 %r1852, 10
  %m1852 = load i16, ptr @and_cc_e_join_cell
  %mok1852 = icmp eq i16 %m1852, 0
  %ok1852 = and i1 %rok1852, %mok1852
  call void @check(i1 %ok1852, ptr @and_cc_e_join_name)
  store i16 -32767, ptr @and_cc_e_join_cell
  %r1853 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1853 = icmp eq i32 %r1853, 20
  %m1853 = load i16, ptr @and_cc_e_join_cell
  %mok1853 = icmp eq i16 %m1853, 1
  %ok1853 = and i1 %rok1853, %mok1853
  call void @check(i1 %ok1853, ptr @and_cc_e_join_name)
  store i16 -32767, ptr @and_cc_e_join_cell
  %r1854 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1854 = icmp eq i32 %r1854, 20
  %m1854 = load i16, ptr @and_cc_e_join_cell
  %mok1854 = icmp eq i16 %m1854, -32767
  %ok1854 = and i1 %rok1854, %mok1854
  call void @check(i1 %ok1854, ptr @and_cc_e_join_name)
  store i16 -1, ptr @and_cc_e_join_cell
  %r1855 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 0, i1 false)
  %rok1855 = icmp eq i32 %r1855, 10
  %m1855 = load i16, ptr @and_cc_e_join_cell
  %mok1855 = icmp eq i16 %m1855, 0
  %ok1855 = and i1 %rok1855, %mok1855
  call void @check(i1 %ok1855, ptr @and_cc_e_join_name)
  store i16 -1, ptr @and_cc_e_join_cell
  %r1856 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 2, i1 true)
  %rok1856 = icmp eq i32 %r1856, 20
  %m1856 = load i16, ptr @and_cc_e_join_cell
  %mok1856 = icmp eq i16 %m1856, 2
  %ok1856 = and i1 %rok1856, %mok1856
  call void @check(i1 %ok1856, ptr @and_cc_e_join_name)
  store i16 -1, ptr @and_cc_e_join_cell
  %r1857 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32, i1 false)
  %rok1857 = icmp eq i32 %r1857, 20
  %m1857 = load i16, ptr @and_cc_e_join_cell
  %mok1857 = icmp eq i16 %m1857, 32
  %ok1857 = and i1 %rok1857, %mok1857
  call void @check(i1 %ok1857, ptr @and_cc_e_join_name)
  store i16 -1, ptr @and_cc_e_join_cell
  %r1858 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 256, i1 true)
  %rok1858 = icmp eq i32 %r1858, 20
  %m1858 = load i16, ptr @and_cc_e_join_cell
  %mok1858 = icmp eq i16 %m1858, 256
  %ok1858 = and i1 %rok1858, %mok1858
  call void @check(i1 %ok1858, ptr @and_cc_e_join_name)
  store i16 -1, ptr @and_cc_e_join_cell
  %r1859 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 32767, i1 false)
  %rok1859 = icmp eq i32 %r1859, 20
  %m1859 = load i16, ptr @and_cc_e_join_cell
  %mok1859 = icmp eq i16 %m1859, 32767
  %ok1859 = and i1 %rok1859, %mok1859
  call void @check(i1 %ok1859, ptr @and_cc_e_join_name)
  store i16 -1, ptr @and_cc_e_join_cell
  %r1860 = call i32 @and_cc_e_join(ptr @and_cc_e_join_cell, i16 -32767, i1 true)
  %rok1860 = icmp eq i32 %r1860, 20
  %m1860 = load i16, ptr @and_cc_e_join_cell
  %mok1860 = icmp eq i16 %m1860, -32767
  %ok1860 = and i1 %rok1860, %mok1860
  call void @check(i1 %ok1860, ptr @and_cc_e_join_name)
  store i16 0, ptr @and_cc_e_twice_cell
  %r1861 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1861 = icmp eq i32 %r1861, 10
  %m1861 = load i16, ptr @and_cc_e_twice_cell
  %mok1861 = icmp eq i16 %m1861, 0
  %ok1861 = and i1 %rok1861, %mok1861
  call void @check(i1 %ok1861, ptr @and_cc_e_twice_name)
  store i16 0, ptr @and_cc_e_twice_cell
  %r1862 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1862 = icmp eq i32 %r1862, 10
  %m1862 = load i16, ptr @and_cc_e_twice_cell
  %mok1862 = icmp eq i16 %m1862, 0
  %ok1862 = and i1 %rok1862, %mok1862
  call void @check(i1 %ok1862, ptr @and_cc_e_twice_name)
  store i16 0, ptr @and_cc_e_twice_cell
  %r1863 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1863 = icmp eq i32 %r1863, 10
  %m1863 = load i16, ptr @and_cc_e_twice_cell
  %mok1863 = icmp eq i16 %m1863, 0
  %ok1863 = and i1 %rok1863, %mok1863
  call void @check(i1 %ok1863, ptr @and_cc_e_twice_name)
  store i16 0, ptr @and_cc_e_twice_cell
  %r1864 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1864 = icmp eq i32 %r1864, 10
  %m1864 = load i16, ptr @and_cc_e_twice_cell
  %mok1864 = icmp eq i16 %m1864, 0
  %ok1864 = and i1 %rok1864, %mok1864
  call void @check(i1 %ok1864, ptr @and_cc_e_twice_name)
  store i16 0, ptr @and_cc_e_twice_cell
  %r1865 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1865 = icmp eq i32 %r1865, 10
  %m1865 = load i16, ptr @and_cc_e_twice_cell
  %mok1865 = icmp eq i16 %m1865, 0
  %ok1865 = and i1 %rok1865, %mok1865
  call void @check(i1 %ok1865, ptr @and_cc_e_twice_name)
  store i16 0, ptr @and_cc_e_twice_cell
  %r1866 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1866 = icmp eq i32 %r1866, 10
  %m1866 = load i16, ptr @and_cc_e_twice_cell
  %mok1866 = icmp eq i16 %m1866, 0
  %ok1866 = and i1 %rok1866, %mok1866
  call void @check(i1 %ok1866, ptr @and_cc_e_twice_name)
  store i16 1, ptr @and_cc_e_twice_cell
  %r1867 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1867 = icmp eq i32 %r1867, 10
  %m1867 = load i16, ptr @and_cc_e_twice_cell
  %mok1867 = icmp eq i16 %m1867, 0
  %ok1867 = and i1 %rok1867, %mok1867
  call void @check(i1 %ok1867, ptr @and_cc_e_twice_name)
  store i16 1, ptr @and_cc_e_twice_cell
  %r1868 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1868 = icmp eq i32 %r1868, 10
  %m1868 = load i16, ptr @and_cc_e_twice_cell
  %mok1868 = icmp eq i16 %m1868, 0
  %ok1868 = and i1 %rok1868, %mok1868
  call void @check(i1 %ok1868, ptr @and_cc_e_twice_name)
  store i16 1, ptr @and_cc_e_twice_cell
  %r1869 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1869 = icmp eq i32 %r1869, 10
  %m1869 = load i16, ptr @and_cc_e_twice_cell
  %mok1869 = icmp eq i16 %m1869, 0
  %ok1869 = and i1 %rok1869, %mok1869
  call void @check(i1 %ok1869, ptr @and_cc_e_twice_name)
  store i16 1, ptr @and_cc_e_twice_cell
  %r1870 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1870 = icmp eq i32 %r1870, 10
  %m1870 = load i16, ptr @and_cc_e_twice_cell
  %mok1870 = icmp eq i16 %m1870, 0
  %ok1870 = and i1 %rok1870, %mok1870
  call void @check(i1 %ok1870, ptr @and_cc_e_twice_name)
  store i16 1, ptr @and_cc_e_twice_cell
  %r1871 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1871 = icmp eq i32 %r1871, 20
  %m1871 = load i16, ptr @and_cc_e_twice_cell
  %mok1871 = icmp eq i16 %m1871, 1
  %ok1871 = and i1 %rok1871, %mok1871
  call void @check(i1 %ok1871, ptr @and_cc_e_twice_name)
  store i16 1, ptr @and_cc_e_twice_cell
  %r1872 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1872 = icmp eq i32 %r1872, 20
  %m1872 = load i16, ptr @and_cc_e_twice_cell
  %mok1872 = icmp eq i16 %m1872, 1
  %ok1872 = and i1 %rok1872, %mok1872
  call void @check(i1 %ok1872, ptr @and_cc_e_twice_name)
  store i16 2, ptr @and_cc_e_twice_cell
  %r1873 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1873 = icmp eq i32 %r1873, 10
  %m1873 = load i16, ptr @and_cc_e_twice_cell
  %mok1873 = icmp eq i16 %m1873, 0
  %ok1873 = and i1 %rok1873, %mok1873
  call void @check(i1 %ok1873, ptr @and_cc_e_twice_name)
  store i16 2, ptr @and_cc_e_twice_cell
  %r1874 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1874 = icmp eq i32 %r1874, 20
  %m1874 = load i16, ptr @and_cc_e_twice_cell
  %mok1874 = icmp eq i16 %m1874, 2
  %ok1874 = and i1 %rok1874, %mok1874
  call void @check(i1 %ok1874, ptr @and_cc_e_twice_name)
  store i16 2, ptr @and_cc_e_twice_cell
  %r1875 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1875 = icmp eq i32 %r1875, 10
  %m1875 = load i16, ptr @and_cc_e_twice_cell
  %mok1875 = icmp eq i16 %m1875, 0
  %ok1875 = and i1 %rok1875, %mok1875
  call void @check(i1 %ok1875, ptr @and_cc_e_twice_name)
  store i16 2, ptr @and_cc_e_twice_cell
  %r1876 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1876 = icmp eq i32 %r1876, 10
  %m1876 = load i16, ptr @and_cc_e_twice_cell
  %mok1876 = icmp eq i16 %m1876, 0
  %ok1876 = and i1 %rok1876, %mok1876
  call void @check(i1 %ok1876, ptr @and_cc_e_twice_name)
  store i16 2, ptr @and_cc_e_twice_cell
  %r1877 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1877 = icmp eq i32 %r1877, 20
  %m1877 = load i16, ptr @and_cc_e_twice_cell
  %mok1877 = icmp eq i16 %m1877, 2
  %ok1877 = and i1 %rok1877, %mok1877
  call void @check(i1 %ok1877, ptr @and_cc_e_twice_name)
  store i16 2, ptr @and_cc_e_twice_cell
  %r1878 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1878 = icmp eq i32 %r1878, 10
  %m1878 = load i16, ptr @and_cc_e_twice_cell
  %mok1878 = icmp eq i16 %m1878, 0
  %ok1878 = and i1 %rok1878, %mok1878
  call void @check(i1 %ok1878, ptr @and_cc_e_twice_name)
  store i16 5, ptr @and_cc_e_twice_cell
  %r1879 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1879 = icmp eq i32 %r1879, 10
  %m1879 = load i16, ptr @and_cc_e_twice_cell
  %mok1879 = icmp eq i16 %m1879, 0
  %ok1879 = and i1 %rok1879, %mok1879
  call void @check(i1 %ok1879, ptr @and_cc_e_twice_name)
  store i16 5, ptr @and_cc_e_twice_cell
  %r1880 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1880 = icmp eq i32 %r1880, 10
  %m1880 = load i16, ptr @and_cc_e_twice_cell
  %mok1880 = icmp eq i16 %m1880, 0
  %ok1880 = and i1 %rok1880, %mok1880
  call void @check(i1 %ok1880, ptr @and_cc_e_twice_name)
  store i16 5, ptr @and_cc_e_twice_cell
  %r1881 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1881 = icmp eq i32 %r1881, 10
  %m1881 = load i16, ptr @and_cc_e_twice_cell
  %mok1881 = icmp eq i16 %m1881, 0
  %ok1881 = and i1 %rok1881, %mok1881
  call void @check(i1 %ok1881, ptr @and_cc_e_twice_name)
  store i16 5, ptr @and_cc_e_twice_cell
  %r1882 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1882 = icmp eq i32 %r1882, 10
  %m1882 = load i16, ptr @and_cc_e_twice_cell
  %mok1882 = icmp eq i16 %m1882, 0
  %ok1882 = and i1 %rok1882, %mok1882
  call void @check(i1 %ok1882, ptr @and_cc_e_twice_name)
  store i16 5, ptr @and_cc_e_twice_cell
  %r1883 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1883 = icmp eq i32 %r1883, 20
  %m1883 = load i16, ptr @and_cc_e_twice_cell
  %mok1883 = icmp eq i16 %m1883, 5
  %ok1883 = and i1 %rok1883, %mok1883
  call void @check(i1 %ok1883, ptr @and_cc_e_twice_name)
  store i16 5, ptr @and_cc_e_twice_cell
  %r1884 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1884 = icmp eq i32 %r1884, 20
  %m1884 = load i16, ptr @and_cc_e_twice_cell
  %mok1884 = icmp eq i16 %m1884, 1
  %ok1884 = and i1 %rok1884, %mok1884
  call void @check(i1 %ok1884, ptr @and_cc_e_twice_name)
  store i16 32, ptr @and_cc_e_twice_cell
  %r1885 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1885 = icmp eq i32 %r1885, 10
  %m1885 = load i16, ptr @and_cc_e_twice_cell
  %mok1885 = icmp eq i16 %m1885, 0
  %ok1885 = and i1 %rok1885, %mok1885
  call void @check(i1 %ok1885, ptr @and_cc_e_twice_name)
  store i16 32, ptr @and_cc_e_twice_cell
  %r1886 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1886 = icmp eq i32 %r1886, 10
  %m1886 = load i16, ptr @and_cc_e_twice_cell
  %mok1886 = icmp eq i16 %m1886, 0
  %ok1886 = and i1 %rok1886, %mok1886
  call void @check(i1 %ok1886, ptr @and_cc_e_twice_name)
  store i16 32, ptr @and_cc_e_twice_cell
  %r1887 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1887 = icmp eq i32 %r1887, 20
  %m1887 = load i16, ptr @and_cc_e_twice_cell
  %mok1887 = icmp eq i16 %m1887, 32
  %ok1887 = and i1 %rok1887, %mok1887
  call void @check(i1 %ok1887, ptr @and_cc_e_twice_name)
  store i16 32, ptr @and_cc_e_twice_cell
  %r1888 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1888 = icmp eq i32 %r1888, 10
  %m1888 = load i16, ptr @and_cc_e_twice_cell
  %mok1888 = icmp eq i16 %m1888, 0
  %ok1888 = and i1 %rok1888, %mok1888
  call void @check(i1 %ok1888, ptr @and_cc_e_twice_name)
  store i16 32, ptr @and_cc_e_twice_cell
  %r1889 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1889 = icmp eq i32 %r1889, 20
  %m1889 = load i16, ptr @and_cc_e_twice_cell
  %mok1889 = icmp eq i16 %m1889, 32
  %ok1889 = and i1 %rok1889, %mok1889
  call void @check(i1 %ok1889, ptr @and_cc_e_twice_name)
  store i16 32, ptr @and_cc_e_twice_cell
  %r1890 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1890 = icmp eq i32 %r1890, 10
  %m1890 = load i16, ptr @and_cc_e_twice_cell
  %mok1890 = icmp eq i16 %m1890, 0
  %ok1890 = and i1 %rok1890, %mok1890
  call void @check(i1 %ok1890, ptr @and_cc_e_twice_name)
  store i16 35, ptr @and_cc_e_twice_cell
  %r1891 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1891 = icmp eq i32 %r1891, 10
  %m1891 = load i16, ptr @and_cc_e_twice_cell
  %mok1891 = icmp eq i16 %m1891, 0
  %ok1891 = and i1 %rok1891, %mok1891
  call void @check(i1 %ok1891, ptr @and_cc_e_twice_name)
  store i16 35, ptr @and_cc_e_twice_cell
  %r1892 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1892 = icmp eq i32 %r1892, 20
  %m1892 = load i16, ptr @and_cc_e_twice_cell
  %mok1892 = icmp eq i16 %m1892, 2
  %ok1892 = and i1 %rok1892, %mok1892
  call void @check(i1 %ok1892, ptr @and_cc_e_twice_name)
  store i16 35, ptr @and_cc_e_twice_cell
  %r1893 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1893 = icmp eq i32 %r1893, 20
  %m1893 = load i16, ptr @and_cc_e_twice_cell
  %mok1893 = icmp eq i16 %m1893, 32
  %ok1893 = and i1 %rok1893, %mok1893
  call void @check(i1 %ok1893, ptr @and_cc_e_twice_name)
  store i16 35, ptr @and_cc_e_twice_cell
  %r1894 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1894 = icmp eq i32 %r1894, 10
  %m1894 = load i16, ptr @and_cc_e_twice_cell
  %mok1894 = icmp eq i16 %m1894, 0
  %ok1894 = and i1 %rok1894, %mok1894
  call void @check(i1 %ok1894, ptr @and_cc_e_twice_name)
  store i16 35, ptr @and_cc_e_twice_cell
  %r1895 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1895 = icmp eq i32 %r1895, 20
  %m1895 = load i16, ptr @and_cc_e_twice_cell
  %mok1895 = icmp eq i16 %m1895, 35
  %ok1895 = and i1 %rok1895, %mok1895
  call void @check(i1 %ok1895, ptr @and_cc_e_twice_name)
  store i16 35, ptr @and_cc_e_twice_cell
  %r1896 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1896 = icmp eq i32 %r1896, 20
  %m1896 = load i16, ptr @and_cc_e_twice_cell
  %mok1896 = icmp eq i16 %m1896, 1
  %ok1896 = and i1 %rok1896, %mok1896
  call void @check(i1 %ok1896, ptr @and_cc_e_twice_name)
  store i16 256, ptr @and_cc_e_twice_cell
  %r1897 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1897 = icmp eq i32 %r1897, 10
  %m1897 = load i16, ptr @and_cc_e_twice_cell
  %mok1897 = icmp eq i16 %m1897, 0
  %ok1897 = and i1 %rok1897, %mok1897
  call void @check(i1 %ok1897, ptr @and_cc_e_twice_name)
  store i16 256, ptr @and_cc_e_twice_cell
  %r1898 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1898 = icmp eq i32 %r1898, 10
  %m1898 = load i16, ptr @and_cc_e_twice_cell
  %mok1898 = icmp eq i16 %m1898, 0
  %ok1898 = and i1 %rok1898, %mok1898
  call void @check(i1 %ok1898, ptr @and_cc_e_twice_name)
  store i16 256, ptr @and_cc_e_twice_cell
  %r1899 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1899 = icmp eq i32 %r1899, 10
  %m1899 = load i16, ptr @and_cc_e_twice_cell
  %mok1899 = icmp eq i16 %m1899, 0
  %ok1899 = and i1 %rok1899, %mok1899
  call void @check(i1 %ok1899, ptr @and_cc_e_twice_name)
  store i16 256, ptr @and_cc_e_twice_cell
  %r1900 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1900 = icmp eq i32 %r1900, 20
  %m1900 = load i16, ptr @and_cc_e_twice_cell
  %mok1900 = icmp eq i16 %m1900, 256
  %ok1900 = and i1 %rok1900, %mok1900
  call void @check(i1 %ok1900, ptr @and_cc_e_twice_name)
  store i16 256, ptr @and_cc_e_twice_cell
  %r1901 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1901 = icmp eq i32 %r1901, 20
  %m1901 = load i16, ptr @and_cc_e_twice_cell
  %mok1901 = icmp eq i16 %m1901, 256
  %ok1901 = and i1 %rok1901, %mok1901
  call void @check(i1 %ok1901, ptr @and_cc_e_twice_name)
  store i16 256, ptr @and_cc_e_twice_cell
  %r1902 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1902 = icmp eq i32 %r1902, 10
  %m1902 = load i16, ptr @and_cc_e_twice_cell
  %mok1902 = icmp eq i16 %m1902, 0
  %ok1902 = and i1 %rok1902, %mok1902
  call void @check(i1 %ok1902, ptr @and_cc_e_twice_name)
  store i16 512, ptr @and_cc_e_twice_cell
  %r1903 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1903 = icmp eq i32 %r1903, 10
  %m1903 = load i16, ptr @and_cc_e_twice_cell
  %mok1903 = icmp eq i16 %m1903, 0
  %ok1903 = and i1 %rok1903, %mok1903
  call void @check(i1 %ok1903, ptr @and_cc_e_twice_name)
  store i16 512, ptr @and_cc_e_twice_cell
  %r1904 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1904 = icmp eq i32 %r1904, 10
  %m1904 = load i16, ptr @and_cc_e_twice_cell
  %mok1904 = icmp eq i16 %m1904, 0
  %ok1904 = and i1 %rok1904, %mok1904
  call void @check(i1 %ok1904, ptr @and_cc_e_twice_name)
  store i16 512, ptr @and_cc_e_twice_cell
  %r1905 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1905 = icmp eq i32 %r1905, 10
  %m1905 = load i16, ptr @and_cc_e_twice_cell
  %mok1905 = icmp eq i16 %m1905, 0
  %ok1905 = and i1 %rok1905, %mok1905
  call void @check(i1 %ok1905, ptr @and_cc_e_twice_name)
  store i16 512, ptr @and_cc_e_twice_cell
  %r1906 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1906 = icmp eq i32 %r1906, 10
  %m1906 = load i16, ptr @and_cc_e_twice_cell
  %mok1906 = icmp eq i16 %m1906, 0
  %ok1906 = and i1 %rok1906, %mok1906
  call void @check(i1 %ok1906, ptr @and_cc_e_twice_name)
  store i16 512, ptr @and_cc_e_twice_cell
  %r1907 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1907 = icmp eq i32 %r1907, 20
  %m1907 = load i16, ptr @and_cc_e_twice_cell
  %mok1907 = icmp eq i16 %m1907, 512
  %ok1907 = and i1 %rok1907, %mok1907
  call void @check(i1 %ok1907, ptr @and_cc_e_twice_name)
  store i16 512, ptr @and_cc_e_twice_cell
  %r1908 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1908 = icmp eq i32 %r1908, 10
  %m1908 = load i16, ptr @and_cc_e_twice_cell
  %mok1908 = icmp eq i16 %m1908, 0
  %ok1908 = and i1 %rok1908, %mok1908
  call void @check(i1 %ok1908, ptr @and_cc_e_twice_name)
  store i16 32767, ptr @and_cc_e_twice_cell
  %r1909 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1909 = icmp eq i32 %r1909, 10
  %m1909 = load i16, ptr @and_cc_e_twice_cell
  %mok1909 = icmp eq i16 %m1909, 0
  %ok1909 = and i1 %rok1909, %mok1909
  call void @check(i1 %ok1909, ptr @and_cc_e_twice_name)
  store i16 32767, ptr @and_cc_e_twice_cell
  %r1910 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1910 = icmp eq i32 %r1910, 20
  %m1910 = load i16, ptr @and_cc_e_twice_cell
  %mok1910 = icmp eq i16 %m1910, 2
  %ok1910 = and i1 %rok1910, %mok1910
  call void @check(i1 %ok1910, ptr @and_cc_e_twice_name)
  store i16 32767, ptr @and_cc_e_twice_cell
  %r1911 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1911 = icmp eq i32 %r1911, 20
  %m1911 = load i16, ptr @and_cc_e_twice_cell
  %mok1911 = icmp eq i16 %m1911, 32
  %ok1911 = and i1 %rok1911, %mok1911
  call void @check(i1 %ok1911, ptr @and_cc_e_twice_name)
  store i16 32767, ptr @and_cc_e_twice_cell
  %r1912 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1912 = icmp eq i32 %r1912, 20
  %m1912 = load i16, ptr @and_cc_e_twice_cell
  %mok1912 = icmp eq i16 %m1912, 256
  %ok1912 = and i1 %rok1912, %mok1912
  call void @check(i1 %ok1912, ptr @and_cc_e_twice_name)
  store i16 32767, ptr @and_cc_e_twice_cell
  %r1913 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1913 = icmp eq i32 %r1913, 20
  %m1913 = load i16, ptr @and_cc_e_twice_cell
  %mok1913 = icmp eq i16 %m1913, 32767
  %ok1913 = and i1 %rok1913, %mok1913
  call void @check(i1 %ok1913, ptr @and_cc_e_twice_name)
  store i16 32767, ptr @and_cc_e_twice_cell
  %r1914 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1914 = icmp eq i32 %r1914, 20
  %m1914 = load i16, ptr @and_cc_e_twice_cell
  %mok1914 = icmp eq i16 %m1914, 1
  %ok1914 = and i1 %rok1914, %mok1914
  call void @check(i1 %ok1914, ptr @and_cc_e_twice_name)
  store i16 -32768, ptr @and_cc_e_twice_cell
  %r1915 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1915 = icmp eq i32 %r1915, 10
  %m1915 = load i16, ptr @and_cc_e_twice_cell
  %mok1915 = icmp eq i16 %m1915, 0
  %ok1915 = and i1 %rok1915, %mok1915
  call void @check(i1 %ok1915, ptr @and_cc_e_twice_name)
  store i16 -32768, ptr @and_cc_e_twice_cell
  %r1916 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1916 = icmp eq i32 %r1916, 10
  %m1916 = load i16, ptr @and_cc_e_twice_cell
  %mok1916 = icmp eq i16 %m1916, 0
  %ok1916 = and i1 %rok1916, %mok1916
  call void @check(i1 %ok1916, ptr @and_cc_e_twice_name)
  store i16 -32768, ptr @and_cc_e_twice_cell
  %r1917 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1917 = icmp eq i32 %r1917, 10
  %m1917 = load i16, ptr @and_cc_e_twice_cell
  %mok1917 = icmp eq i16 %m1917, 0
  %ok1917 = and i1 %rok1917, %mok1917
  call void @check(i1 %ok1917, ptr @and_cc_e_twice_name)
  store i16 -32768, ptr @and_cc_e_twice_cell
  %r1918 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1918 = icmp eq i32 %r1918, 10
  %m1918 = load i16, ptr @and_cc_e_twice_cell
  %mok1918 = icmp eq i16 %m1918, 0
  %ok1918 = and i1 %rok1918, %mok1918
  call void @check(i1 %ok1918, ptr @and_cc_e_twice_name)
  store i16 -32768, ptr @and_cc_e_twice_cell
  %r1919 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1919 = icmp eq i32 %r1919, 10
  %m1919 = load i16, ptr @and_cc_e_twice_cell
  %mok1919 = icmp eq i16 %m1919, 0
  %ok1919 = and i1 %rok1919, %mok1919
  call void @check(i1 %ok1919, ptr @and_cc_e_twice_name)
  store i16 -32768, ptr @and_cc_e_twice_cell
  %r1920 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1920 = icmp eq i32 %r1920, 20
  %m1920 = load i16, ptr @and_cc_e_twice_cell
  %mok1920 = icmp eq i16 %m1920, -32768
  %ok1920 = and i1 %rok1920, %mok1920
  call void @check(i1 %ok1920, ptr @and_cc_e_twice_name)
  store i16 -32767, ptr @and_cc_e_twice_cell
  %r1921 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1921 = icmp eq i32 %r1921, 10
  %m1921 = load i16, ptr @and_cc_e_twice_cell
  %mok1921 = icmp eq i16 %m1921, 0
  %ok1921 = and i1 %rok1921, %mok1921
  call void @check(i1 %ok1921, ptr @and_cc_e_twice_name)
  store i16 -32767, ptr @and_cc_e_twice_cell
  %r1922 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1922 = icmp eq i32 %r1922, 10
  %m1922 = load i16, ptr @and_cc_e_twice_cell
  %mok1922 = icmp eq i16 %m1922, 0
  %ok1922 = and i1 %rok1922, %mok1922
  call void @check(i1 %ok1922, ptr @and_cc_e_twice_name)
  store i16 -32767, ptr @and_cc_e_twice_cell
  %r1923 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1923 = icmp eq i32 %r1923, 10
  %m1923 = load i16, ptr @and_cc_e_twice_cell
  %mok1923 = icmp eq i16 %m1923, 0
  %ok1923 = and i1 %rok1923, %mok1923
  call void @check(i1 %ok1923, ptr @and_cc_e_twice_name)
  store i16 -32767, ptr @and_cc_e_twice_cell
  %r1924 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1924 = icmp eq i32 %r1924, 10
  %m1924 = load i16, ptr @and_cc_e_twice_cell
  %mok1924 = icmp eq i16 %m1924, 0
  %ok1924 = and i1 %rok1924, %mok1924
  call void @check(i1 %ok1924, ptr @and_cc_e_twice_name)
  store i16 -32767, ptr @and_cc_e_twice_cell
  %r1925 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1925 = icmp eq i32 %r1925, 20
  %m1925 = load i16, ptr @and_cc_e_twice_cell
  %mok1925 = icmp eq i16 %m1925, 1
  %ok1925 = and i1 %rok1925, %mok1925
  call void @check(i1 %ok1925, ptr @and_cc_e_twice_name)
  store i16 -32767, ptr @and_cc_e_twice_cell
  %r1926 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1926 = icmp eq i32 %r1926, 20
  %m1926 = load i16, ptr @and_cc_e_twice_cell
  %mok1926 = icmp eq i16 %m1926, -32767
  %ok1926 = and i1 %rok1926, %mok1926
  call void @check(i1 %ok1926, ptr @and_cc_e_twice_name)
  store i16 -1, ptr @and_cc_e_twice_cell
  %r1927 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 0, i1 false)
  %rok1927 = icmp eq i32 %r1927, 10
  %m1927 = load i16, ptr @and_cc_e_twice_cell
  %mok1927 = icmp eq i16 %m1927, 0
  %ok1927 = and i1 %rok1927, %mok1927
  call void @check(i1 %ok1927, ptr @and_cc_e_twice_name)
  store i16 -1, ptr @and_cc_e_twice_cell
  %r1928 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 2, i1 true)
  %rok1928 = icmp eq i32 %r1928, 20
  %m1928 = load i16, ptr @and_cc_e_twice_cell
  %mok1928 = icmp eq i16 %m1928, 2
  %ok1928 = and i1 %rok1928, %mok1928
  call void @check(i1 %ok1928, ptr @and_cc_e_twice_name)
  store i16 -1, ptr @and_cc_e_twice_cell
  %r1929 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32, i1 false)
  %rok1929 = icmp eq i32 %r1929, 20
  %m1929 = load i16, ptr @and_cc_e_twice_cell
  %mok1929 = icmp eq i16 %m1929, 32
  %ok1929 = and i1 %rok1929, %mok1929
  call void @check(i1 %ok1929, ptr @and_cc_e_twice_name)
  store i16 -1, ptr @and_cc_e_twice_cell
  %r1930 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 256, i1 true)
  %rok1930 = icmp eq i32 %r1930, 20
  %m1930 = load i16, ptr @and_cc_e_twice_cell
  %mok1930 = icmp eq i16 %m1930, 256
  %ok1930 = and i1 %rok1930, %mok1930
  call void @check(i1 %ok1930, ptr @and_cc_e_twice_name)
  store i16 -1, ptr @and_cc_e_twice_cell
  %r1931 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 32767, i1 false)
  %rok1931 = icmp eq i32 %r1931, 20
  %m1931 = load i16, ptr @and_cc_e_twice_cell
  %mok1931 = icmp eq i16 %m1931, 32767
  %ok1931 = and i1 %rok1931, %mok1931
  call void @check(i1 %ok1931, ptr @and_cc_e_twice_name)
  store i16 -1, ptr @and_cc_e_twice_cell
  %r1932 = call i32 @and_cc_e_twice(ptr @and_cc_e_twice_cell, i16 -32767, i1 true)
  %rok1932 = icmp eq i32 %r1932, 20
  %m1932 = load i16, ptr @and_cc_e_twice_cell
  %mok1932 = icmp eq i16 %m1932, -32767
  %ok1932 = and i1 %rok1932, %mok1932
  call void @check(i1 %ok1932, ptr @and_cc_e_twice_name)
  store i8 0, ptr @or_cc_ns_call_cell
  %r1933 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1933 = icmp eq i32 %r1933, 10
  %m1933 = load i8, ptr @or_cc_ns_call_cell
  %mok1933 = icmp eq i8 %m1933, 0
  %ok1933 = and i1 %rok1933, %mok1933
  call void @check(i1 %ok1933, ptr @or_cc_ns_call_name)
  store i8 0, ptr @or_cc_ns_call_cell
  %r1934 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1934 = icmp eq i32 %r1934, 10
  %m1934 = load i8, ptr @or_cc_ns_call_cell
  %mok1934 = icmp eq i8 %m1934, 2
  %ok1934 = and i1 %rok1934, %mok1934
  call void @check(i1 %ok1934, ptr @or_cc_ns_call_name)
  store i8 0, ptr @or_cc_ns_call_cell
  %r1935 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1935 = icmp eq i32 %r1935, 10
  %m1935 = load i8, ptr @or_cc_ns_call_cell
  %mok1935 = icmp eq i8 %m1935, 16
  %ok1935 = and i1 %rok1935, %mok1935
  call void @check(i1 %ok1935, ptr @or_cc_ns_call_name)
  store i8 0, ptr @or_cc_ns_call_cell
  %r1936 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1936 = icmp eq i32 %r1936, 10
  %m1936 = load i8, ptr @or_cc_ns_call_cell
  %mok1936 = icmp eq i8 %m1936, 35
  %ok1936 = and i1 %rok1936, %mok1936
  call void @check(i1 %ok1936, ptr @or_cc_ns_call_name)
  store i8 0, ptr @or_cc_ns_call_cell
  %r1937 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1937 = icmp eq i32 %r1937, 20
  %m1937 = load i8, ptr @or_cc_ns_call_cell
  %mok1937 = icmp eq i8 %m1937, -128
  %ok1937 = and i1 %rok1937, %mok1937
  call void @check(i1 %ok1937, ptr @or_cc_ns_call_name)
  store i8 0, ptr @or_cc_ns_call_cell
  %r1938 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1938 = icmp eq i32 %r1938, 20
  %m1938 = load i8, ptr @or_cc_ns_call_cell
  %mok1938 = icmp eq i8 %m1938, -1
  %ok1938 = and i1 %rok1938, %mok1938
  call void @check(i1 %ok1938, ptr @or_cc_ns_call_name)
  store i8 1, ptr @or_cc_ns_call_cell
  %r1939 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1939 = icmp eq i32 %r1939, 10
  %m1939 = load i8, ptr @or_cc_ns_call_cell
  %mok1939 = icmp eq i8 %m1939, 1
  %ok1939 = and i1 %rok1939, %mok1939
  call void @check(i1 %ok1939, ptr @or_cc_ns_call_name)
  store i8 1, ptr @or_cc_ns_call_cell
  %r1940 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1940 = icmp eq i32 %r1940, 10
  %m1940 = load i8, ptr @or_cc_ns_call_cell
  %mok1940 = icmp eq i8 %m1940, 3
  %ok1940 = and i1 %rok1940, %mok1940
  call void @check(i1 %ok1940, ptr @or_cc_ns_call_name)
  store i8 1, ptr @or_cc_ns_call_cell
  %r1941 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1941 = icmp eq i32 %r1941, 10
  %m1941 = load i8, ptr @or_cc_ns_call_cell
  %mok1941 = icmp eq i8 %m1941, 17
  %ok1941 = and i1 %rok1941, %mok1941
  call void @check(i1 %ok1941, ptr @or_cc_ns_call_name)
  store i8 1, ptr @or_cc_ns_call_cell
  %r1942 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1942 = icmp eq i32 %r1942, 10
  %m1942 = load i8, ptr @or_cc_ns_call_cell
  %mok1942 = icmp eq i8 %m1942, 35
  %ok1942 = and i1 %rok1942, %mok1942
  call void @check(i1 %ok1942, ptr @or_cc_ns_call_name)
  store i8 1, ptr @or_cc_ns_call_cell
  %r1943 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1943 = icmp eq i32 %r1943, 20
  %m1943 = load i8, ptr @or_cc_ns_call_cell
  %mok1943 = icmp eq i8 %m1943, -127
  %ok1943 = and i1 %rok1943, %mok1943
  call void @check(i1 %ok1943, ptr @or_cc_ns_call_name)
  store i8 1, ptr @or_cc_ns_call_cell
  %r1944 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1944 = icmp eq i32 %r1944, 20
  %m1944 = load i8, ptr @or_cc_ns_call_cell
  %mok1944 = icmp eq i8 %m1944, -1
  %ok1944 = and i1 %rok1944, %mok1944
  call void @check(i1 %ok1944, ptr @or_cc_ns_call_name)
  store i8 2, ptr @or_cc_ns_call_cell
  %r1945 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1945 = icmp eq i32 %r1945, 10
  %m1945 = load i8, ptr @or_cc_ns_call_cell
  %mok1945 = icmp eq i8 %m1945, 2
  %ok1945 = and i1 %rok1945, %mok1945
  call void @check(i1 %ok1945, ptr @or_cc_ns_call_name)
  store i8 2, ptr @or_cc_ns_call_cell
  %r1946 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1946 = icmp eq i32 %r1946, 10
  %m1946 = load i8, ptr @or_cc_ns_call_cell
  %mok1946 = icmp eq i8 %m1946, 2
  %ok1946 = and i1 %rok1946, %mok1946
  call void @check(i1 %ok1946, ptr @or_cc_ns_call_name)
  store i8 2, ptr @or_cc_ns_call_cell
  %r1947 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1947 = icmp eq i32 %r1947, 10
  %m1947 = load i8, ptr @or_cc_ns_call_cell
  %mok1947 = icmp eq i8 %m1947, 18
  %ok1947 = and i1 %rok1947, %mok1947
  call void @check(i1 %ok1947, ptr @or_cc_ns_call_name)
  store i8 2, ptr @or_cc_ns_call_cell
  %r1948 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1948 = icmp eq i32 %r1948, 10
  %m1948 = load i8, ptr @or_cc_ns_call_cell
  %mok1948 = icmp eq i8 %m1948, 35
  %ok1948 = and i1 %rok1948, %mok1948
  call void @check(i1 %ok1948, ptr @or_cc_ns_call_name)
  store i8 2, ptr @or_cc_ns_call_cell
  %r1949 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1949 = icmp eq i32 %r1949, 20
  %m1949 = load i8, ptr @or_cc_ns_call_cell
  %mok1949 = icmp eq i8 %m1949, -126
  %ok1949 = and i1 %rok1949, %mok1949
  call void @check(i1 %ok1949, ptr @or_cc_ns_call_name)
  store i8 2, ptr @or_cc_ns_call_cell
  %r1950 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1950 = icmp eq i32 %r1950, 20
  %m1950 = load i8, ptr @or_cc_ns_call_cell
  %mok1950 = icmp eq i8 %m1950, -1
  %ok1950 = and i1 %rok1950, %mok1950
  call void @check(i1 %ok1950, ptr @or_cc_ns_call_name)
  store i8 5, ptr @or_cc_ns_call_cell
  %r1951 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1951 = icmp eq i32 %r1951, 10
  %m1951 = load i8, ptr @or_cc_ns_call_cell
  %mok1951 = icmp eq i8 %m1951, 5
  %ok1951 = and i1 %rok1951, %mok1951
  call void @check(i1 %ok1951, ptr @or_cc_ns_call_name)
  store i8 5, ptr @or_cc_ns_call_cell
  %r1952 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1952 = icmp eq i32 %r1952, 10
  %m1952 = load i8, ptr @or_cc_ns_call_cell
  %mok1952 = icmp eq i8 %m1952, 7
  %ok1952 = and i1 %rok1952, %mok1952
  call void @check(i1 %ok1952, ptr @or_cc_ns_call_name)
  store i8 5, ptr @or_cc_ns_call_cell
  %r1953 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1953 = icmp eq i32 %r1953, 10
  %m1953 = load i8, ptr @or_cc_ns_call_cell
  %mok1953 = icmp eq i8 %m1953, 21
  %ok1953 = and i1 %rok1953, %mok1953
  call void @check(i1 %ok1953, ptr @or_cc_ns_call_name)
  store i8 5, ptr @or_cc_ns_call_cell
  %r1954 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1954 = icmp eq i32 %r1954, 10
  %m1954 = load i8, ptr @or_cc_ns_call_cell
  %mok1954 = icmp eq i8 %m1954, 39
  %ok1954 = and i1 %rok1954, %mok1954
  call void @check(i1 %ok1954, ptr @or_cc_ns_call_name)
  store i8 5, ptr @or_cc_ns_call_cell
  %r1955 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1955 = icmp eq i32 %r1955, 20
  %m1955 = load i8, ptr @or_cc_ns_call_cell
  %mok1955 = icmp eq i8 %m1955, -123
  %ok1955 = and i1 %rok1955, %mok1955
  call void @check(i1 %ok1955, ptr @or_cc_ns_call_name)
  store i8 5, ptr @or_cc_ns_call_cell
  %r1956 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1956 = icmp eq i32 %r1956, 20
  %m1956 = load i8, ptr @or_cc_ns_call_cell
  %mok1956 = icmp eq i8 %m1956, -1
  %ok1956 = and i1 %rok1956, %mok1956
  call void @check(i1 %ok1956, ptr @or_cc_ns_call_name)
  store i8 16, ptr @or_cc_ns_call_cell
  %r1957 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1957 = icmp eq i32 %r1957, 10
  %m1957 = load i8, ptr @or_cc_ns_call_cell
  %mok1957 = icmp eq i8 %m1957, 16
  %ok1957 = and i1 %rok1957, %mok1957
  call void @check(i1 %ok1957, ptr @or_cc_ns_call_name)
  store i8 16, ptr @or_cc_ns_call_cell
  %r1958 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1958 = icmp eq i32 %r1958, 10
  %m1958 = load i8, ptr @or_cc_ns_call_cell
  %mok1958 = icmp eq i8 %m1958, 18
  %ok1958 = and i1 %rok1958, %mok1958
  call void @check(i1 %ok1958, ptr @or_cc_ns_call_name)
  store i8 16, ptr @or_cc_ns_call_cell
  %r1959 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1959 = icmp eq i32 %r1959, 10
  %m1959 = load i8, ptr @or_cc_ns_call_cell
  %mok1959 = icmp eq i8 %m1959, 16
  %ok1959 = and i1 %rok1959, %mok1959
  call void @check(i1 %ok1959, ptr @or_cc_ns_call_name)
  store i8 16, ptr @or_cc_ns_call_cell
  %r1960 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1960 = icmp eq i32 %r1960, 10
  %m1960 = load i8, ptr @or_cc_ns_call_cell
  %mok1960 = icmp eq i8 %m1960, 51
  %ok1960 = and i1 %rok1960, %mok1960
  call void @check(i1 %ok1960, ptr @or_cc_ns_call_name)
  store i8 16, ptr @or_cc_ns_call_cell
  %r1961 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1961 = icmp eq i32 %r1961, 20
  %m1961 = load i8, ptr @or_cc_ns_call_cell
  %mok1961 = icmp eq i8 %m1961, -112
  %ok1961 = and i1 %rok1961, %mok1961
  call void @check(i1 %ok1961, ptr @or_cc_ns_call_name)
  store i8 16, ptr @or_cc_ns_call_cell
  %r1962 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1962 = icmp eq i32 %r1962, 20
  %m1962 = load i8, ptr @or_cc_ns_call_cell
  %mok1962 = icmp eq i8 %m1962, -1
  %ok1962 = and i1 %rok1962, %mok1962
  call void @check(i1 %ok1962, ptr @or_cc_ns_call_name)
  store i8 32, ptr @or_cc_ns_call_cell
  %r1963 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1963 = icmp eq i32 %r1963, 10
  %m1963 = load i8, ptr @or_cc_ns_call_cell
  %mok1963 = icmp eq i8 %m1963, 32
  %ok1963 = and i1 %rok1963, %mok1963
  call void @check(i1 %ok1963, ptr @or_cc_ns_call_name)
  store i8 32, ptr @or_cc_ns_call_cell
  %r1964 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1964 = icmp eq i32 %r1964, 10
  %m1964 = load i8, ptr @or_cc_ns_call_cell
  %mok1964 = icmp eq i8 %m1964, 34
  %ok1964 = and i1 %rok1964, %mok1964
  call void @check(i1 %ok1964, ptr @or_cc_ns_call_name)
  store i8 32, ptr @or_cc_ns_call_cell
  %r1965 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1965 = icmp eq i32 %r1965, 10
  %m1965 = load i8, ptr @or_cc_ns_call_cell
  %mok1965 = icmp eq i8 %m1965, 48
  %ok1965 = and i1 %rok1965, %mok1965
  call void @check(i1 %ok1965, ptr @or_cc_ns_call_name)
  store i8 32, ptr @or_cc_ns_call_cell
  %r1966 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1966 = icmp eq i32 %r1966, 10
  %m1966 = load i8, ptr @or_cc_ns_call_cell
  %mok1966 = icmp eq i8 %m1966, 35
  %ok1966 = and i1 %rok1966, %mok1966
  call void @check(i1 %ok1966, ptr @or_cc_ns_call_name)
  store i8 32, ptr @or_cc_ns_call_cell
  %r1967 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1967 = icmp eq i32 %r1967, 20
  %m1967 = load i8, ptr @or_cc_ns_call_cell
  %mok1967 = icmp eq i8 %m1967, -96
  %ok1967 = and i1 %rok1967, %mok1967
  call void @check(i1 %ok1967, ptr @or_cc_ns_call_name)
  store i8 32, ptr @or_cc_ns_call_cell
  %r1968 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1968 = icmp eq i32 %r1968, 20
  %m1968 = load i8, ptr @or_cc_ns_call_cell
  %mok1968 = icmp eq i8 %m1968, -1
  %ok1968 = and i1 %rok1968, %mok1968
  call void @check(i1 %ok1968, ptr @or_cc_ns_call_name)
  store i8 35, ptr @or_cc_ns_call_cell
  %r1969 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1969 = icmp eq i32 %r1969, 10
  %m1969 = load i8, ptr @or_cc_ns_call_cell
  %mok1969 = icmp eq i8 %m1969, 35
  %ok1969 = and i1 %rok1969, %mok1969
  call void @check(i1 %ok1969, ptr @or_cc_ns_call_name)
  store i8 35, ptr @or_cc_ns_call_cell
  %r1970 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1970 = icmp eq i32 %r1970, 10
  %m1970 = load i8, ptr @or_cc_ns_call_cell
  %mok1970 = icmp eq i8 %m1970, 35
  %ok1970 = and i1 %rok1970, %mok1970
  call void @check(i1 %ok1970, ptr @or_cc_ns_call_name)
  store i8 35, ptr @or_cc_ns_call_cell
  %r1971 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1971 = icmp eq i32 %r1971, 10
  %m1971 = load i8, ptr @or_cc_ns_call_cell
  %mok1971 = icmp eq i8 %m1971, 51
  %ok1971 = and i1 %rok1971, %mok1971
  call void @check(i1 %ok1971, ptr @or_cc_ns_call_name)
  store i8 35, ptr @or_cc_ns_call_cell
  %r1972 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1972 = icmp eq i32 %r1972, 10
  %m1972 = load i8, ptr @or_cc_ns_call_cell
  %mok1972 = icmp eq i8 %m1972, 35
  %ok1972 = and i1 %rok1972, %mok1972
  call void @check(i1 %ok1972, ptr @or_cc_ns_call_name)
  store i8 35, ptr @or_cc_ns_call_cell
  %r1973 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1973 = icmp eq i32 %r1973, 20
  %m1973 = load i8, ptr @or_cc_ns_call_cell
  %mok1973 = icmp eq i8 %m1973, -93
  %ok1973 = and i1 %rok1973, %mok1973
  call void @check(i1 %ok1973, ptr @or_cc_ns_call_name)
  store i8 35, ptr @or_cc_ns_call_cell
  %r1974 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1974 = icmp eq i32 %r1974, 20
  %m1974 = load i8, ptr @or_cc_ns_call_cell
  %mok1974 = icmp eq i8 %m1974, -1
  %ok1974 = and i1 %rok1974, %mok1974
  call void @check(i1 %ok1974, ptr @or_cc_ns_call_name)
  store i8 127, ptr @or_cc_ns_call_cell
  %r1975 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1975 = icmp eq i32 %r1975, 10
  %m1975 = load i8, ptr @or_cc_ns_call_cell
  %mok1975 = icmp eq i8 %m1975, 127
  %ok1975 = and i1 %rok1975, %mok1975
  call void @check(i1 %ok1975, ptr @or_cc_ns_call_name)
  store i8 127, ptr @or_cc_ns_call_cell
  %r1976 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1976 = icmp eq i32 %r1976, 10
  %m1976 = load i8, ptr @or_cc_ns_call_cell
  %mok1976 = icmp eq i8 %m1976, 127
  %ok1976 = and i1 %rok1976, %mok1976
  call void @check(i1 %ok1976, ptr @or_cc_ns_call_name)
  store i8 127, ptr @or_cc_ns_call_cell
  %r1977 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1977 = icmp eq i32 %r1977, 10
  %m1977 = load i8, ptr @or_cc_ns_call_cell
  %mok1977 = icmp eq i8 %m1977, 127
  %ok1977 = and i1 %rok1977, %mok1977
  call void @check(i1 %ok1977, ptr @or_cc_ns_call_name)
  store i8 127, ptr @or_cc_ns_call_cell
  %r1978 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1978 = icmp eq i32 %r1978, 10
  %m1978 = load i8, ptr @or_cc_ns_call_cell
  %mok1978 = icmp eq i8 %m1978, 127
  %ok1978 = and i1 %rok1978, %mok1978
  call void @check(i1 %ok1978, ptr @or_cc_ns_call_name)
  store i8 127, ptr @or_cc_ns_call_cell
  %r1979 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1979 = icmp eq i32 %r1979, 20
  %m1979 = load i8, ptr @or_cc_ns_call_cell
  %mok1979 = icmp eq i8 %m1979, -1
  %ok1979 = and i1 %rok1979, %mok1979
  call void @check(i1 %ok1979, ptr @or_cc_ns_call_name)
  store i8 127, ptr @or_cc_ns_call_cell
  %r1980 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1980 = icmp eq i32 %r1980, 20
  %m1980 = load i8, ptr @or_cc_ns_call_cell
  %mok1980 = icmp eq i8 %m1980, -1
  %ok1980 = and i1 %rok1980, %mok1980
  call void @check(i1 %ok1980, ptr @or_cc_ns_call_name)
  store i8 -128, ptr @or_cc_ns_call_cell
  %r1981 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1981 = icmp eq i32 %r1981, 20
  %m1981 = load i8, ptr @or_cc_ns_call_cell
  %mok1981 = icmp eq i8 %m1981, -128
  %ok1981 = and i1 %rok1981, %mok1981
  call void @check(i1 %ok1981, ptr @or_cc_ns_call_name)
  store i8 -128, ptr @or_cc_ns_call_cell
  %r1982 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1982 = icmp eq i32 %r1982, 20
  %m1982 = load i8, ptr @or_cc_ns_call_cell
  %mok1982 = icmp eq i8 %m1982, -126
  %ok1982 = and i1 %rok1982, %mok1982
  call void @check(i1 %ok1982, ptr @or_cc_ns_call_name)
  store i8 -128, ptr @or_cc_ns_call_cell
  %r1983 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1983 = icmp eq i32 %r1983, 20
  %m1983 = load i8, ptr @or_cc_ns_call_cell
  %mok1983 = icmp eq i8 %m1983, -112
  %ok1983 = and i1 %rok1983, %mok1983
  call void @check(i1 %ok1983, ptr @or_cc_ns_call_name)
  store i8 -128, ptr @or_cc_ns_call_cell
  %r1984 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1984 = icmp eq i32 %r1984, 20
  %m1984 = load i8, ptr @or_cc_ns_call_cell
  %mok1984 = icmp eq i8 %m1984, -93
  %ok1984 = and i1 %rok1984, %mok1984
  call void @check(i1 %ok1984, ptr @or_cc_ns_call_name)
  store i8 -128, ptr @or_cc_ns_call_cell
  %r1985 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1985 = icmp eq i32 %r1985, 20
  %m1985 = load i8, ptr @or_cc_ns_call_cell
  %mok1985 = icmp eq i8 %m1985, -128
  %ok1985 = and i1 %rok1985, %mok1985
  call void @check(i1 %ok1985, ptr @or_cc_ns_call_name)
  store i8 -128, ptr @or_cc_ns_call_cell
  %r1986 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1986 = icmp eq i32 %r1986, 20
  %m1986 = load i8, ptr @or_cc_ns_call_cell
  %mok1986 = icmp eq i8 %m1986, -1
  %ok1986 = and i1 %rok1986, %mok1986
  call void @check(i1 %ok1986, ptr @or_cc_ns_call_name)
  store i8 -127, ptr @or_cc_ns_call_cell
  %r1987 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1987 = icmp eq i32 %r1987, 20
  %m1987 = load i8, ptr @or_cc_ns_call_cell
  %mok1987 = icmp eq i8 %m1987, -127
  %ok1987 = and i1 %rok1987, %mok1987
  call void @check(i1 %ok1987, ptr @or_cc_ns_call_name)
  store i8 -127, ptr @or_cc_ns_call_cell
  %r1988 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1988 = icmp eq i32 %r1988, 20
  %m1988 = load i8, ptr @or_cc_ns_call_cell
  %mok1988 = icmp eq i8 %m1988, -125
  %ok1988 = and i1 %rok1988, %mok1988
  call void @check(i1 %ok1988, ptr @or_cc_ns_call_name)
  store i8 -127, ptr @or_cc_ns_call_cell
  %r1989 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1989 = icmp eq i32 %r1989, 20
  %m1989 = load i8, ptr @or_cc_ns_call_cell
  %mok1989 = icmp eq i8 %m1989, -111
  %ok1989 = and i1 %rok1989, %mok1989
  call void @check(i1 %ok1989, ptr @or_cc_ns_call_name)
  store i8 -127, ptr @or_cc_ns_call_cell
  %r1990 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1990 = icmp eq i32 %r1990, 20
  %m1990 = load i8, ptr @or_cc_ns_call_cell
  %mok1990 = icmp eq i8 %m1990, -93
  %ok1990 = and i1 %rok1990, %mok1990
  call void @check(i1 %ok1990, ptr @or_cc_ns_call_name)
  store i8 -127, ptr @or_cc_ns_call_cell
  %r1991 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1991 = icmp eq i32 %r1991, 20
  %m1991 = load i8, ptr @or_cc_ns_call_cell
  %mok1991 = icmp eq i8 %m1991, -127
  %ok1991 = and i1 %rok1991, %mok1991
  call void @check(i1 %ok1991, ptr @or_cc_ns_call_name)
  store i8 -127, ptr @or_cc_ns_call_cell
  %r1992 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1992 = icmp eq i32 %r1992, 20
  %m1992 = load i8, ptr @or_cc_ns_call_cell
  %mok1992 = icmp eq i8 %m1992, -1
  %ok1992 = and i1 %rok1992, %mok1992
  call void @check(i1 %ok1992, ptr @or_cc_ns_call_name)
  store i8 -1, ptr @or_cc_ns_call_cell
  %r1993 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 0, i1 false)
  %rok1993 = icmp eq i32 %r1993, 20
  %m1993 = load i8, ptr @or_cc_ns_call_cell
  %mok1993 = icmp eq i8 %m1993, -1
  %ok1993 = and i1 %rok1993, %mok1993
  call void @check(i1 %ok1993, ptr @or_cc_ns_call_name)
  store i8 -1, ptr @or_cc_ns_call_cell
  %r1994 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 2, i1 true)
  %rok1994 = icmp eq i32 %r1994, 20
  %m1994 = load i8, ptr @or_cc_ns_call_cell
  %mok1994 = icmp eq i8 %m1994, -1
  %ok1994 = and i1 %rok1994, %mok1994
  call void @check(i1 %ok1994, ptr @or_cc_ns_call_name)
  store i8 -1, ptr @or_cc_ns_call_cell
  %r1995 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 16, i1 false)
  %rok1995 = icmp eq i32 %r1995, 20
  %m1995 = load i8, ptr @or_cc_ns_call_cell
  %mok1995 = icmp eq i8 %m1995, -1
  %ok1995 = and i1 %rok1995, %mok1995
  call void @check(i1 %ok1995, ptr @or_cc_ns_call_name)
  store i8 -1, ptr @or_cc_ns_call_cell
  %r1996 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 35, i1 true)
  %rok1996 = icmp eq i32 %r1996, 20
  %m1996 = load i8, ptr @or_cc_ns_call_cell
  %mok1996 = icmp eq i8 %m1996, -1
  %ok1996 = and i1 %rok1996, %mok1996
  call void @check(i1 %ok1996, ptr @or_cc_ns_call_name)
  store i8 -1, ptr @or_cc_ns_call_cell
  %r1997 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -128, i1 false)
  %rok1997 = icmp eq i32 %r1997, 20
  %m1997 = load i8, ptr @or_cc_ns_call_cell
  %mok1997 = icmp eq i8 %m1997, -1
  %ok1997 = and i1 %rok1997, %mok1997
  call void @check(i1 %ok1997, ptr @or_cc_ns_call_name)
  store i8 -1, ptr @or_cc_ns_call_cell
  %r1998 = call i32 @or_cc_ns_call(ptr @or_cc_ns_call_cell, i8 -1, i1 true)
  %rok1998 = icmp eq i32 %r1998, 20
  %m1998 = load i8, ptr @or_cc_ns_call_cell
  %mok1998 = icmp eq i8 %m1998, -1
  %ok1998 = and i1 %rok1998, %mok1998
  call void @check(i1 %ok1998, ptr @or_cc_ns_call_name)
  store i8 0, ptr @or_cc_ns_join_cell
  %r1999 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok1999 = icmp eq i32 %r1999, 10
  %m1999 = load i8, ptr @or_cc_ns_join_cell
  %mok1999 = icmp eq i8 %m1999, 0
  %ok1999 = and i1 %rok1999, %mok1999
  call void @check(i1 %ok1999, ptr @or_cc_ns_join_name)
  store i8 0, ptr @or_cc_ns_join_cell
  %r2000 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2000 = icmp eq i32 %r2000, 10
  %m2000 = load i8, ptr @or_cc_ns_join_cell
  %mok2000 = icmp eq i8 %m2000, 2
  %ok2000 = and i1 %rok2000, %mok2000
  call void @check(i1 %ok2000, ptr @or_cc_ns_join_name)
  store i8 0, ptr @or_cc_ns_join_cell
  %r2001 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2001 = icmp eq i32 %r2001, 10
  %m2001 = load i8, ptr @or_cc_ns_join_cell
  %mok2001 = icmp eq i8 %m2001, 16
  %ok2001 = and i1 %rok2001, %mok2001
  call void @check(i1 %ok2001, ptr @or_cc_ns_join_name)
  store i8 0, ptr @or_cc_ns_join_cell
  %r2002 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2002 = icmp eq i32 %r2002, 10
  %m2002 = load i8, ptr @or_cc_ns_join_cell
  %mok2002 = icmp eq i8 %m2002, 35
  %ok2002 = and i1 %rok2002, %mok2002
  call void @check(i1 %ok2002, ptr @or_cc_ns_join_name)
  store i8 0, ptr @or_cc_ns_join_cell
  %r2003 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2003 = icmp eq i32 %r2003, 20
  %m2003 = load i8, ptr @or_cc_ns_join_cell
  %mok2003 = icmp eq i8 %m2003, -128
  %ok2003 = and i1 %rok2003, %mok2003
  call void @check(i1 %ok2003, ptr @or_cc_ns_join_name)
  store i8 0, ptr @or_cc_ns_join_cell
  %r2004 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2004 = icmp eq i32 %r2004, 20
  %m2004 = load i8, ptr @or_cc_ns_join_cell
  %mok2004 = icmp eq i8 %m2004, -1
  %ok2004 = and i1 %rok2004, %mok2004
  call void @check(i1 %ok2004, ptr @or_cc_ns_join_name)
  store i8 1, ptr @or_cc_ns_join_cell
  %r2005 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok2005 = icmp eq i32 %r2005, 10
  %m2005 = load i8, ptr @or_cc_ns_join_cell
  %mok2005 = icmp eq i8 %m2005, 1
  %ok2005 = and i1 %rok2005, %mok2005
  call void @check(i1 %ok2005, ptr @or_cc_ns_join_name)
  store i8 1, ptr @or_cc_ns_join_cell
  %r2006 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2006 = icmp eq i32 %r2006, 10
  %m2006 = load i8, ptr @or_cc_ns_join_cell
  %mok2006 = icmp eq i8 %m2006, 3
  %ok2006 = and i1 %rok2006, %mok2006
  call void @check(i1 %ok2006, ptr @or_cc_ns_join_name)
  store i8 1, ptr @or_cc_ns_join_cell
  %r2007 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2007 = icmp eq i32 %r2007, 10
  %m2007 = load i8, ptr @or_cc_ns_join_cell
  %mok2007 = icmp eq i8 %m2007, 17
  %ok2007 = and i1 %rok2007, %mok2007
  call void @check(i1 %ok2007, ptr @or_cc_ns_join_name)
  store i8 1, ptr @or_cc_ns_join_cell
  %r2008 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2008 = icmp eq i32 %r2008, 10
  %m2008 = load i8, ptr @or_cc_ns_join_cell
  %mok2008 = icmp eq i8 %m2008, 35
  %ok2008 = and i1 %rok2008, %mok2008
  call void @check(i1 %ok2008, ptr @or_cc_ns_join_name)
  store i8 1, ptr @or_cc_ns_join_cell
  %r2009 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2009 = icmp eq i32 %r2009, 20
  %m2009 = load i8, ptr @or_cc_ns_join_cell
  %mok2009 = icmp eq i8 %m2009, -127
  %ok2009 = and i1 %rok2009, %mok2009
  call void @check(i1 %ok2009, ptr @or_cc_ns_join_name)
  store i8 1, ptr @or_cc_ns_join_cell
  %r2010 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2010 = icmp eq i32 %r2010, 20
  %m2010 = load i8, ptr @or_cc_ns_join_cell
  %mok2010 = icmp eq i8 %m2010, -1
  %ok2010 = and i1 %rok2010, %mok2010
  call void @check(i1 %ok2010, ptr @or_cc_ns_join_name)
  store i8 2, ptr @or_cc_ns_join_cell
  %r2011 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok2011 = icmp eq i32 %r2011, 10
  %m2011 = load i8, ptr @or_cc_ns_join_cell
  %mok2011 = icmp eq i8 %m2011, 2
  %ok2011 = and i1 %rok2011, %mok2011
  call void @check(i1 %ok2011, ptr @or_cc_ns_join_name)
  store i8 2, ptr @or_cc_ns_join_cell
  %r2012 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2012 = icmp eq i32 %r2012, 10
  %m2012 = load i8, ptr @or_cc_ns_join_cell
  %mok2012 = icmp eq i8 %m2012, 2
  %ok2012 = and i1 %rok2012, %mok2012
  call void @check(i1 %ok2012, ptr @or_cc_ns_join_name)
  store i8 2, ptr @or_cc_ns_join_cell
  %r2013 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2013 = icmp eq i32 %r2013, 10
  %m2013 = load i8, ptr @or_cc_ns_join_cell
  %mok2013 = icmp eq i8 %m2013, 18
  %ok2013 = and i1 %rok2013, %mok2013
  call void @check(i1 %ok2013, ptr @or_cc_ns_join_name)
  store i8 2, ptr @or_cc_ns_join_cell
  %r2014 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2014 = icmp eq i32 %r2014, 10
  %m2014 = load i8, ptr @or_cc_ns_join_cell
  %mok2014 = icmp eq i8 %m2014, 35
  %ok2014 = and i1 %rok2014, %mok2014
  call void @check(i1 %ok2014, ptr @or_cc_ns_join_name)
  store i8 2, ptr @or_cc_ns_join_cell
  %r2015 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2015 = icmp eq i32 %r2015, 20
  %m2015 = load i8, ptr @or_cc_ns_join_cell
  %mok2015 = icmp eq i8 %m2015, -126
  %ok2015 = and i1 %rok2015, %mok2015
  call void @check(i1 %ok2015, ptr @or_cc_ns_join_name)
  store i8 2, ptr @or_cc_ns_join_cell
  %r2016 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2016 = icmp eq i32 %r2016, 20
  %m2016 = load i8, ptr @or_cc_ns_join_cell
  %mok2016 = icmp eq i8 %m2016, -1
  %ok2016 = and i1 %rok2016, %mok2016
  call void @check(i1 %ok2016, ptr @or_cc_ns_join_name)
  store i8 5, ptr @or_cc_ns_join_cell
  %r2017 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok2017 = icmp eq i32 %r2017, 10
  %m2017 = load i8, ptr @or_cc_ns_join_cell
  %mok2017 = icmp eq i8 %m2017, 5
  %ok2017 = and i1 %rok2017, %mok2017
  call void @check(i1 %ok2017, ptr @or_cc_ns_join_name)
  store i8 5, ptr @or_cc_ns_join_cell
  %r2018 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2018 = icmp eq i32 %r2018, 10
  %m2018 = load i8, ptr @or_cc_ns_join_cell
  %mok2018 = icmp eq i8 %m2018, 7
  %ok2018 = and i1 %rok2018, %mok2018
  call void @check(i1 %ok2018, ptr @or_cc_ns_join_name)
  store i8 5, ptr @or_cc_ns_join_cell
  %r2019 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2019 = icmp eq i32 %r2019, 10
  %m2019 = load i8, ptr @or_cc_ns_join_cell
  %mok2019 = icmp eq i8 %m2019, 21
  %ok2019 = and i1 %rok2019, %mok2019
  call void @check(i1 %ok2019, ptr @or_cc_ns_join_name)
  store i8 5, ptr @or_cc_ns_join_cell
  %r2020 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2020 = icmp eq i32 %r2020, 10
  %m2020 = load i8, ptr @or_cc_ns_join_cell
  %mok2020 = icmp eq i8 %m2020, 39
  %ok2020 = and i1 %rok2020, %mok2020
  call void @check(i1 %ok2020, ptr @or_cc_ns_join_name)
  store i8 5, ptr @or_cc_ns_join_cell
  %r2021 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2021 = icmp eq i32 %r2021, 20
  %m2021 = load i8, ptr @or_cc_ns_join_cell
  %mok2021 = icmp eq i8 %m2021, -123
  %ok2021 = and i1 %rok2021, %mok2021
  call void @check(i1 %ok2021, ptr @or_cc_ns_join_name)
  store i8 5, ptr @or_cc_ns_join_cell
  %r2022 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2022 = icmp eq i32 %r2022, 20
  %m2022 = load i8, ptr @or_cc_ns_join_cell
  %mok2022 = icmp eq i8 %m2022, -1
  %ok2022 = and i1 %rok2022, %mok2022
  call void @check(i1 %ok2022, ptr @or_cc_ns_join_name)
  store i8 16, ptr @or_cc_ns_join_cell
  %r2023 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok2023 = icmp eq i32 %r2023, 10
  %m2023 = load i8, ptr @or_cc_ns_join_cell
  %mok2023 = icmp eq i8 %m2023, 16
  %ok2023 = and i1 %rok2023, %mok2023
  call void @check(i1 %ok2023, ptr @or_cc_ns_join_name)
  store i8 16, ptr @or_cc_ns_join_cell
  %r2024 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2024 = icmp eq i32 %r2024, 10
  %m2024 = load i8, ptr @or_cc_ns_join_cell
  %mok2024 = icmp eq i8 %m2024, 18
  %ok2024 = and i1 %rok2024, %mok2024
  call void @check(i1 %ok2024, ptr @or_cc_ns_join_name)
  store i8 16, ptr @or_cc_ns_join_cell
  %r2025 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2025 = icmp eq i32 %r2025, 10
  %m2025 = load i8, ptr @or_cc_ns_join_cell
  %mok2025 = icmp eq i8 %m2025, 16
  %ok2025 = and i1 %rok2025, %mok2025
  call void @check(i1 %ok2025, ptr @or_cc_ns_join_name)
  store i8 16, ptr @or_cc_ns_join_cell
  %r2026 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2026 = icmp eq i32 %r2026, 10
  %m2026 = load i8, ptr @or_cc_ns_join_cell
  %mok2026 = icmp eq i8 %m2026, 51
  %ok2026 = and i1 %rok2026, %mok2026
  call void @check(i1 %ok2026, ptr @or_cc_ns_join_name)
  store i8 16, ptr @or_cc_ns_join_cell
  %r2027 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2027 = icmp eq i32 %r2027, 20
  %m2027 = load i8, ptr @or_cc_ns_join_cell
  %mok2027 = icmp eq i8 %m2027, -112
  %ok2027 = and i1 %rok2027, %mok2027
  call void @check(i1 %ok2027, ptr @or_cc_ns_join_name)
  store i8 16, ptr @or_cc_ns_join_cell
  %r2028 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2028 = icmp eq i32 %r2028, 20
  %m2028 = load i8, ptr @or_cc_ns_join_cell
  %mok2028 = icmp eq i8 %m2028, -1
  %ok2028 = and i1 %rok2028, %mok2028
  call void @check(i1 %ok2028, ptr @or_cc_ns_join_name)
  store i8 32, ptr @or_cc_ns_join_cell
  %r2029 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok2029 = icmp eq i32 %r2029, 10
  %m2029 = load i8, ptr @or_cc_ns_join_cell
  %mok2029 = icmp eq i8 %m2029, 32
  %ok2029 = and i1 %rok2029, %mok2029
  call void @check(i1 %ok2029, ptr @or_cc_ns_join_name)
  store i8 32, ptr @or_cc_ns_join_cell
  %r2030 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2030 = icmp eq i32 %r2030, 10
  %m2030 = load i8, ptr @or_cc_ns_join_cell
  %mok2030 = icmp eq i8 %m2030, 34
  %ok2030 = and i1 %rok2030, %mok2030
  call void @check(i1 %ok2030, ptr @or_cc_ns_join_name)
  store i8 32, ptr @or_cc_ns_join_cell
  %r2031 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2031 = icmp eq i32 %r2031, 10
  %m2031 = load i8, ptr @or_cc_ns_join_cell
  %mok2031 = icmp eq i8 %m2031, 48
  %ok2031 = and i1 %rok2031, %mok2031
  call void @check(i1 %ok2031, ptr @or_cc_ns_join_name)
  store i8 32, ptr @or_cc_ns_join_cell
  %r2032 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2032 = icmp eq i32 %r2032, 10
  %m2032 = load i8, ptr @or_cc_ns_join_cell
  %mok2032 = icmp eq i8 %m2032, 35
  %ok2032 = and i1 %rok2032, %mok2032
  call void @check(i1 %ok2032, ptr @or_cc_ns_join_name)
  store i8 32, ptr @or_cc_ns_join_cell
  %r2033 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2033 = icmp eq i32 %r2033, 20
  %m2033 = load i8, ptr @or_cc_ns_join_cell
  %mok2033 = icmp eq i8 %m2033, -96
  %ok2033 = and i1 %rok2033, %mok2033
  call void @check(i1 %ok2033, ptr @or_cc_ns_join_name)
  store i8 32, ptr @or_cc_ns_join_cell
  %r2034 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2034 = icmp eq i32 %r2034, 20
  %m2034 = load i8, ptr @or_cc_ns_join_cell
  %mok2034 = icmp eq i8 %m2034, -1
  %ok2034 = and i1 %rok2034, %mok2034
  call void @check(i1 %ok2034, ptr @or_cc_ns_join_name)
  store i8 35, ptr @or_cc_ns_join_cell
  %r2035 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok2035 = icmp eq i32 %r2035, 10
  %m2035 = load i8, ptr @or_cc_ns_join_cell
  %mok2035 = icmp eq i8 %m2035, 35
  %ok2035 = and i1 %rok2035, %mok2035
  call void @check(i1 %ok2035, ptr @or_cc_ns_join_name)
  store i8 35, ptr @or_cc_ns_join_cell
  %r2036 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2036 = icmp eq i32 %r2036, 10
  %m2036 = load i8, ptr @or_cc_ns_join_cell
  %mok2036 = icmp eq i8 %m2036, 35
  %ok2036 = and i1 %rok2036, %mok2036
  call void @check(i1 %ok2036, ptr @or_cc_ns_join_name)
  store i8 35, ptr @or_cc_ns_join_cell
  %r2037 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2037 = icmp eq i32 %r2037, 10
  %m2037 = load i8, ptr @or_cc_ns_join_cell
  %mok2037 = icmp eq i8 %m2037, 51
  %ok2037 = and i1 %rok2037, %mok2037
  call void @check(i1 %ok2037, ptr @or_cc_ns_join_name)
  store i8 35, ptr @or_cc_ns_join_cell
  %r2038 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2038 = icmp eq i32 %r2038, 10
  %m2038 = load i8, ptr @or_cc_ns_join_cell
  %mok2038 = icmp eq i8 %m2038, 35
  %ok2038 = and i1 %rok2038, %mok2038
  call void @check(i1 %ok2038, ptr @or_cc_ns_join_name)
  store i8 35, ptr @or_cc_ns_join_cell
  %r2039 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2039 = icmp eq i32 %r2039, 20
  %m2039 = load i8, ptr @or_cc_ns_join_cell
  %mok2039 = icmp eq i8 %m2039, -93
  %ok2039 = and i1 %rok2039, %mok2039
  call void @check(i1 %ok2039, ptr @or_cc_ns_join_name)
  store i8 35, ptr @or_cc_ns_join_cell
  %r2040 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2040 = icmp eq i32 %r2040, 20
  %m2040 = load i8, ptr @or_cc_ns_join_cell
  %mok2040 = icmp eq i8 %m2040, -1
  %ok2040 = and i1 %rok2040, %mok2040
  call void @check(i1 %ok2040, ptr @or_cc_ns_join_name)
  store i8 127, ptr @or_cc_ns_join_cell
  %r2041 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok2041 = icmp eq i32 %r2041, 10
  %m2041 = load i8, ptr @or_cc_ns_join_cell
  %mok2041 = icmp eq i8 %m2041, 127
  %ok2041 = and i1 %rok2041, %mok2041
  call void @check(i1 %ok2041, ptr @or_cc_ns_join_name)
  store i8 127, ptr @or_cc_ns_join_cell
  %r2042 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2042 = icmp eq i32 %r2042, 10
  %m2042 = load i8, ptr @or_cc_ns_join_cell
  %mok2042 = icmp eq i8 %m2042, 127
  %ok2042 = and i1 %rok2042, %mok2042
  call void @check(i1 %ok2042, ptr @or_cc_ns_join_name)
  store i8 127, ptr @or_cc_ns_join_cell
  %r2043 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2043 = icmp eq i32 %r2043, 10
  %m2043 = load i8, ptr @or_cc_ns_join_cell
  %mok2043 = icmp eq i8 %m2043, 127
  %ok2043 = and i1 %rok2043, %mok2043
  call void @check(i1 %ok2043, ptr @or_cc_ns_join_name)
  store i8 127, ptr @or_cc_ns_join_cell
  %r2044 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2044 = icmp eq i32 %r2044, 10
  %m2044 = load i8, ptr @or_cc_ns_join_cell
  %mok2044 = icmp eq i8 %m2044, 127
  %ok2044 = and i1 %rok2044, %mok2044
  call void @check(i1 %ok2044, ptr @or_cc_ns_join_name)
  store i8 127, ptr @or_cc_ns_join_cell
  %r2045 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2045 = icmp eq i32 %r2045, 20
  %m2045 = load i8, ptr @or_cc_ns_join_cell
  %mok2045 = icmp eq i8 %m2045, -1
  %ok2045 = and i1 %rok2045, %mok2045
  call void @check(i1 %ok2045, ptr @or_cc_ns_join_name)
  store i8 127, ptr @or_cc_ns_join_cell
  %r2046 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2046 = icmp eq i32 %r2046, 20
  %m2046 = load i8, ptr @or_cc_ns_join_cell
  %mok2046 = icmp eq i8 %m2046, -1
  %ok2046 = and i1 %rok2046, %mok2046
  call void @check(i1 %ok2046, ptr @or_cc_ns_join_name)
  store i8 -128, ptr @or_cc_ns_join_cell
  %r2047 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok2047 = icmp eq i32 %r2047, 20
  %m2047 = load i8, ptr @or_cc_ns_join_cell
  %mok2047 = icmp eq i8 %m2047, -128
  %ok2047 = and i1 %rok2047, %mok2047
  call void @check(i1 %ok2047, ptr @or_cc_ns_join_name)
  store i8 -128, ptr @or_cc_ns_join_cell
  %r2048 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2048 = icmp eq i32 %r2048, 20
  %m2048 = load i8, ptr @or_cc_ns_join_cell
  %mok2048 = icmp eq i8 %m2048, -126
  %ok2048 = and i1 %rok2048, %mok2048
  call void @check(i1 %ok2048, ptr @or_cc_ns_join_name)
  store i8 -128, ptr @or_cc_ns_join_cell
  %r2049 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2049 = icmp eq i32 %r2049, 20
  %m2049 = load i8, ptr @or_cc_ns_join_cell
  %mok2049 = icmp eq i8 %m2049, -112
  %ok2049 = and i1 %rok2049, %mok2049
  call void @check(i1 %ok2049, ptr @or_cc_ns_join_name)
  store i8 -128, ptr @or_cc_ns_join_cell
  %r2050 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2050 = icmp eq i32 %r2050, 20
  %m2050 = load i8, ptr @or_cc_ns_join_cell
  %mok2050 = icmp eq i8 %m2050, -93
  %ok2050 = and i1 %rok2050, %mok2050
  call void @check(i1 %ok2050, ptr @or_cc_ns_join_name)
  store i8 -128, ptr @or_cc_ns_join_cell
  %r2051 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2051 = icmp eq i32 %r2051, 20
  %m2051 = load i8, ptr @or_cc_ns_join_cell
  %mok2051 = icmp eq i8 %m2051, -128
  %ok2051 = and i1 %rok2051, %mok2051
  call void @check(i1 %ok2051, ptr @or_cc_ns_join_name)
  store i8 -128, ptr @or_cc_ns_join_cell
  %r2052 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2052 = icmp eq i32 %r2052, 20
  %m2052 = load i8, ptr @or_cc_ns_join_cell
  %mok2052 = icmp eq i8 %m2052, -1
  %ok2052 = and i1 %rok2052, %mok2052
  call void @check(i1 %ok2052, ptr @or_cc_ns_join_name)
  store i8 -127, ptr @or_cc_ns_join_cell
  %r2053 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok2053 = icmp eq i32 %r2053, 20
  %m2053 = load i8, ptr @or_cc_ns_join_cell
  %mok2053 = icmp eq i8 %m2053, -127
  %ok2053 = and i1 %rok2053, %mok2053
  call void @check(i1 %ok2053, ptr @or_cc_ns_join_name)
  store i8 -127, ptr @or_cc_ns_join_cell
  %r2054 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2054 = icmp eq i32 %r2054, 20
  %m2054 = load i8, ptr @or_cc_ns_join_cell
  %mok2054 = icmp eq i8 %m2054, -125
  %ok2054 = and i1 %rok2054, %mok2054
  call void @check(i1 %ok2054, ptr @or_cc_ns_join_name)
  store i8 -127, ptr @or_cc_ns_join_cell
  %r2055 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2055 = icmp eq i32 %r2055, 20
  %m2055 = load i8, ptr @or_cc_ns_join_cell
  %mok2055 = icmp eq i8 %m2055, -111
  %ok2055 = and i1 %rok2055, %mok2055
  call void @check(i1 %ok2055, ptr @or_cc_ns_join_name)
  store i8 -127, ptr @or_cc_ns_join_cell
  %r2056 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2056 = icmp eq i32 %r2056, 20
  %m2056 = load i8, ptr @or_cc_ns_join_cell
  %mok2056 = icmp eq i8 %m2056, -93
  %ok2056 = and i1 %rok2056, %mok2056
  call void @check(i1 %ok2056, ptr @or_cc_ns_join_name)
  store i8 -127, ptr @or_cc_ns_join_cell
  %r2057 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2057 = icmp eq i32 %r2057, 20
  %m2057 = load i8, ptr @or_cc_ns_join_cell
  %mok2057 = icmp eq i8 %m2057, -127
  %ok2057 = and i1 %rok2057, %mok2057
  call void @check(i1 %ok2057, ptr @or_cc_ns_join_name)
  store i8 -127, ptr @or_cc_ns_join_cell
  %r2058 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2058 = icmp eq i32 %r2058, 20
  %m2058 = load i8, ptr @or_cc_ns_join_cell
  %mok2058 = icmp eq i8 %m2058, -1
  %ok2058 = and i1 %rok2058, %mok2058
  call void @check(i1 %ok2058, ptr @or_cc_ns_join_name)
  store i8 -1, ptr @or_cc_ns_join_cell
  %r2059 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 0, i1 false)
  %rok2059 = icmp eq i32 %r2059, 20
  %m2059 = load i8, ptr @or_cc_ns_join_cell
  %mok2059 = icmp eq i8 %m2059, -1
  %ok2059 = and i1 %rok2059, %mok2059
  call void @check(i1 %ok2059, ptr @or_cc_ns_join_name)
  store i8 -1, ptr @or_cc_ns_join_cell
  %r2060 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 2, i1 true)
  %rok2060 = icmp eq i32 %r2060, 20
  %m2060 = load i8, ptr @or_cc_ns_join_cell
  %mok2060 = icmp eq i8 %m2060, -1
  %ok2060 = and i1 %rok2060, %mok2060
  call void @check(i1 %ok2060, ptr @or_cc_ns_join_name)
  store i8 -1, ptr @or_cc_ns_join_cell
  %r2061 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 16, i1 false)
  %rok2061 = icmp eq i32 %r2061, 20
  %m2061 = load i8, ptr @or_cc_ns_join_cell
  %mok2061 = icmp eq i8 %m2061, -1
  %ok2061 = and i1 %rok2061, %mok2061
  call void @check(i1 %ok2061, ptr @or_cc_ns_join_name)
  store i8 -1, ptr @or_cc_ns_join_cell
  %r2062 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 35, i1 true)
  %rok2062 = icmp eq i32 %r2062, 20
  %m2062 = load i8, ptr @or_cc_ns_join_cell
  %mok2062 = icmp eq i8 %m2062, -1
  %ok2062 = and i1 %rok2062, %mok2062
  call void @check(i1 %ok2062, ptr @or_cc_ns_join_name)
  store i8 -1, ptr @or_cc_ns_join_cell
  %r2063 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -128, i1 false)
  %rok2063 = icmp eq i32 %r2063, 20
  %m2063 = load i8, ptr @or_cc_ns_join_cell
  %mok2063 = icmp eq i8 %m2063, -1
  %ok2063 = and i1 %rok2063, %mok2063
  call void @check(i1 %ok2063, ptr @or_cc_ns_join_name)
  store i8 -1, ptr @or_cc_ns_join_cell
  %r2064 = call i32 @or_cc_ns_join(ptr @or_cc_ns_join_cell, i8 -1, i1 true)
  %rok2064 = icmp eq i32 %r2064, 20
  %m2064 = load i8, ptr @or_cc_ns_join_cell
  %mok2064 = icmp eq i8 %m2064, -1
  %ok2064 = and i1 %rok2064, %mok2064
  call void @check(i1 %ok2064, ptr @or_cc_ns_join_name)
  store i8 0, ptr @or_cc_ns_byte_cell
  %r2065 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2065 = icmp eq i32 %r2065, 10
  %m2065 = load i8, ptr @or_cc_ns_byte_cell
  %mok2065 = icmp eq i8 %m2065, 0
  %ok2065 = and i1 %rok2065, %mok2065
  call void @check(i1 %ok2065, ptr @or_cc_ns_byte_name)
  store i8 0, ptr @or_cc_ns_byte_cell
  %r2066 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2066 = icmp eq i32 %r2066, 10
  %m2066 = load i8, ptr @or_cc_ns_byte_cell
  %mok2066 = icmp eq i8 %m2066, 2
  %ok2066 = and i1 %rok2066, %mok2066
  call void @check(i1 %ok2066, ptr @or_cc_ns_byte_name)
  store i8 0, ptr @or_cc_ns_byte_cell
  %r2067 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2067 = icmp eq i32 %r2067, 10
  %m2067 = load i8, ptr @or_cc_ns_byte_cell
  %mok2067 = icmp eq i8 %m2067, 16
  %ok2067 = and i1 %rok2067, %mok2067
  call void @check(i1 %ok2067, ptr @or_cc_ns_byte_name)
  store i8 0, ptr @or_cc_ns_byte_cell
  %r2068 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2068 = icmp eq i32 %r2068, 10
  %m2068 = load i8, ptr @or_cc_ns_byte_cell
  %mok2068 = icmp eq i8 %m2068, 35
  %ok2068 = and i1 %rok2068, %mok2068
  call void @check(i1 %ok2068, ptr @or_cc_ns_byte_name)
  store i8 0, ptr @or_cc_ns_byte_cell
  %r2069 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2069 = icmp eq i32 %r2069, 20
  %m2069 = load i8, ptr @or_cc_ns_byte_cell
  %mok2069 = icmp eq i8 %m2069, -128
  %ok2069 = and i1 %rok2069, %mok2069
  call void @check(i1 %ok2069, ptr @or_cc_ns_byte_name)
  store i8 0, ptr @or_cc_ns_byte_cell
  %r2070 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2070 = icmp eq i32 %r2070, 20
  %m2070 = load i8, ptr @or_cc_ns_byte_cell
  %mok2070 = icmp eq i8 %m2070, -1
  %ok2070 = and i1 %rok2070, %mok2070
  call void @check(i1 %ok2070, ptr @or_cc_ns_byte_name)
  store i8 1, ptr @or_cc_ns_byte_cell
  %r2071 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2071 = icmp eq i32 %r2071, 10
  %m2071 = load i8, ptr @or_cc_ns_byte_cell
  %mok2071 = icmp eq i8 %m2071, 1
  %ok2071 = and i1 %rok2071, %mok2071
  call void @check(i1 %ok2071, ptr @or_cc_ns_byte_name)
  store i8 1, ptr @or_cc_ns_byte_cell
  %r2072 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2072 = icmp eq i32 %r2072, 10
  %m2072 = load i8, ptr @or_cc_ns_byte_cell
  %mok2072 = icmp eq i8 %m2072, 3
  %ok2072 = and i1 %rok2072, %mok2072
  call void @check(i1 %ok2072, ptr @or_cc_ns_byte_name)
  store i8 1, ptr @or_cc_ns_byte_cell
  %r2073 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2073 = icmp eq i32 %r2073, 10
  %m2073 = load i8, ptr @or_cc_ns_byte_cell
  %mok2073 = icmp eq i8 %m2073, 17
  %ok2073 = and i1 %rok2073, %mok2073
  call void @check(i1 %ok2073, ptr @or_cc_ns_byte_name)
  store i8 1, ptr @or_cc_ns_byte_cell
  %r2074 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2074 = icmp eq i32 %r2074, 10
  %m2074 = load i8, ptr @or_cc_ns_byte_cell
  %mok2074 = icmp eq i8 %m2074, 35
  %ok2074 = and i1 %rok2074, %mok2074
  call void @check(i1 %ok2074, ptr @or_cc_ns_byte_name)
  store i8 1, ptr @or_cc_ns_byte_cell
  %r2075 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2075 = icmp eq i32 %r2075, 20
  %m2075 = load i8, ptr @or_cc_ns_byte_cell
  %mok2075 = icmp eq i8 %m2075, -127
  %ok2075 = and i1 %rok2075, %mok2075
  call void @check(i1 %ok2075, ptr @or_cc_ns_byte_name)
  store i8 1, ptr @or_cc_ns_byte_cell
  %r2076 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2076 = icmp eq i32 %r2076, 20
  %m2076 = load i8, ptr @or_cc_ns_byte_cell
  %mok2076 = icmp eq i8 %m2076, -1
  %ok2076 = and i1 %rok2076, %mok2076
  call void @check(i1 %ok2076, ptr @or_cc_ns_byte_name)
  store i8 2, ptr @or_cc_ns_byte_cell
  %r2077 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2077 = icmp eq i32 %r2077, 10
  %m2077 = load i8, ptr @or_cc_ns_byte_cell
  %mok2077 = icmp eq i8 %m2077, 2
  %ok2077 = and i1 %rok2077, %mok2077
  call void @check(i1 %ok2077, ptr @or_cc_ns_byte_name)
  store i8 2, ptr @or_cc_ns_byte_cell
  %r2078 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2078 = icmp eq i32 %r2078, 10
  %m2078 = load i8, ptr @or_cc_ns_byte_cell
  %mok2078 = icmp eq i8 %m2078, 2
  %ok2078 = and i1 %rok2078, %mok2078
  call void @check(i1 %ok2078, ptr @or_cc_ns_byte_name)
  store i8 2, ptr @or_cc_ns_byte_cell
  %r2079 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2079 = icmp eq i32 %r2079, 10
  %m2079 = load i8, ptr @or_cc_ns_byte_cell
  %mok2079 = icmp eq i8 %m2079, 18
  %ok2079 = and i1 %rok2079, %mok2079
  call void @check(i1 %ok2079, ptr @or_cc_ns_byte_name)
  store i8 2, ptr @or_cc_ns_byte_cell
  %r2080 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2080 = icmp eq i32 %r2080, 10
  %m2080 = load i8, ptr @or_cc_ns_byte_cell
  %mok2080 = icmp eq i8 %m2080, 35
  %ok2080 = and i1 %rok2080, %mok2080
  call void @check(i1 %ok2080, ptr @or_cc_ns_byte_name)
  store i8 2, ptr @or_cc_ns_byte_cell
  %r2081 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2081 = icmp eq i32 %r2081, 20
  %m2081 = load i8, ptr @or_cc_ns_byte_cell
  %mok2081 = icmp eq i8 %m2081, -126
  %ok2081 = and i1 %rok2081, %mok2081
  call void @check(i1 %ok2081, ptr @or_cc_ns_byte_name)
  store i8 2, ptr @or_cc_ns_byte_cell
  %r2082 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2082 = icmp eq i32 %r2082, 20
  %m2082 = load i8, ptr @or_cc_ns_byte_cell
  %mok2082 = icmp eq i8 %m2082, -1
  %ok2082 = and i1 %rok2082, %mok2082
  call void @check(i1 %ok2082, ptr @or_cc_ns_byte_name)
  store i8 5, ptr @or_cc_ns_byte_cell
  %r2083 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2083 = icmp eq i32 %r2083, 10
  %m2083 = load i8, ptr @or_cc_ns_byte_cell
  %mok2083 = icmp eq i8 %m2083, 5
  %ok2083 = and i1 %rok2083, %mok2083
  call void @check(i1 %ok2083, ptr @or_cc_ns_byte_name)
  store i8 5, ptr @or_cc_ns_byte_cell
  %r2084 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2084 = icmp eq i32 %r2084, 10
  %m2084 = load i8, ptr @or_cc_ns_byte_cell
  %mok2084 = icmp eq i8 %m2084, 7
  %ok2084 = and i1 %rok2084, %mok2084
  call void @check(i1 %ok2084, ptr @or_cc_ns_byte_name)
  store i8 5, ptr @or_cc_ns_byte_cell
  %r2085 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2085 = icmp eq i32 %r2085, 10
  %m2085 = load i8, ptr @or_cc_ns_byte_cell
  %mok2085 = icmp eq i8 %m2085, 21
  %ok2085 = and i1 %rok2085, %mok2085
  call void @check(i1 %ok2085, ptr @or_cc_ns_byte_name)
  store i8 5, ptr @or_cc_ns_byte_cell
  %r2086 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2086 = icmp eq i32 %r2086, 10
  %m2086 = load i8, ptr @or_cc_ns_byte_cell
  %mok2086 = icmp eq i8 %m2086, 39
  %ok2086 = and i1 %rok2086, %mok2086
  call void @check(i1 %ok2086, ptr @or_cc_ns_byte_name)
  store i8 5, ptr @or_cc_ns_byte_cell
  %r2087 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2087 = icmp eq i32 %r2087, 20
  %m2087 = load i8, ptr @or_cc_ns_byte_cell
  %mok2087 = icmp eq i8 %m2087, -123
  %ok2087 = and i1 %rok2087, %mok2087
  call void @check(i1 %ok2087, ptr @or_cc_ns_byte_name)
  store i8 5, ptr @or_cc_ns_byte_cell
  %r2088 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2088 = icmp eq i32 %r2088, 20
  %m2088 = load i8, ptr @or_cc_ns_byte_cell
  %mok2088 = icmp eq i8 %m2088, -1
  %ok2088 = and i1 %rok2088, %mok2088
  call void @check(i1 %ok2088, ptr @or_cc_ns_byte_name)
  store i8 16, ptr @or_cc_ns_byte_cell
  %r2089 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2089 = icmp eq i32 %r2089, 10
  %m2089 = load i8, ptr @or_cc_ns_byte_cell
  %mok2089 = icmp eq i8 %m2089, 16
  %ok2089 = and i1 %rok2089, %mok2089
  call void @check(i1 %ok2089, ptr @or_cc_ns_byte_name)
  store i8 16, ptr @or_cc_ns_byte_cell
  %r2090 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2090 = icmp eq i32 %r2090, 10
  %m2090 = load i8, ptr @or_cc_ns_byte_cell
  %mok2090 = icmp eq i8 %m2090, 18
  %ok2090 = and i1 %rok2090, %mok2090
  call void @check(i1 %ok2090, ptr @or_cc_ns_byte_name)
  store i8 16, ptr @or_cc_ns_byte_cell
  %r2091 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2091 = icmp eq i32 %r2091, 10
  %m2091 = load i8, ptr @or_cc_ns_byte_cell
  %mok2091 = icmp eq i8 %m2091, 16
  %ok2091 = and i1 %rok2091, %mok2091
  call void @check(i1 %ok2091, ptr @or_cc_ns_byte_name)
  store i8 16, ptr @or_cc_ns_byte_cell
  %r2092 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2092 = icmp eq i32 %r2092, 10
  %m2092 = load i8, ptr @or_cc_ns_byte_cell
  %mok2092 = icmp eq i8 %m2092, 51
  %ok2092 = and i1 %rok2092, %mok2092
  call void @check(i1 %ok2092, ptr @or_cc_ns_byte_name)
  store i8 16, ptr @or_cc_ns_byte_cell
  %r2093 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2093 = icmp eq i32 %r2093, 20
  %m2093 = load i8, ptr @or_cc_ns_byte_cell
  %mok2093 = icmp eq i8 %m2093, -112
  %ok2093 = and i1 %rok2093, %mok2093
  call void @check(i1 %ok2093, ptr @or_cc_ns_byte_name)
  store i8 16, ptr @or_cc_ns_byte_cell
  %r2094 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2094 = icmp eq i32 %r2094, 20
  %m2094 = load i8, ptr @or_cc_ns_byte_cell
  %mok2094 = icmp eq i8 %m2094, -1
  %ok2094 = and i1 %rok2094, %mok2094
  call void @check(i1 %ok2094, ptr @or_cc_ns_byte_name)
  store i8 32, ptr @or_cc_ns_byte_cell
  %r2095 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2095 = icmp eq i32 %r2095, 10
  %m2095 = load i8, ptr @or_cc_ns_byte_cell
  %mok2095 = icmp eq i8 %m2095, 32
  %ok2095 = and i1 %rok2095, %mok2095
  call void @check(i1 %ok2095, ptr @or_cc_ns_byte_name)
  store i8 32, ptr @or_cc_ns_byte_cell
  %r2096 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2096 = icmp eq i32 %r2096, 10
  %m2096 = load i8, ptr @or_cc_ns_byte_cell
  %mok2096 = icmp eq i8 %m2096, 34
  %ok2096 = and i1 %rok2096, %mok2096
  call void @check(i1 %ok2096, ptr @or_cc_ns_byte_name)
  store i8 32, ptr @or_cc_ns_byte_cell
  %r2097 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2097 = icmp eq i32 %r2097, 10
  %m2097 = load i8, ptr @or_cc_ns_byte_cell
  %mok2097 = icmp eq i8 %m2097, 48
  %ok2097 = and i1 %rok2097, %mok2097
  call void @check(i1 %ok2097, ptr @or_cc_ns_byte_name)
  store i8 32, ptr @or_cc_ns_byte_cell
  %r2098 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2098 = icmp eq i32 %r2098, 10
  %m2098 = load i8, ptr @or_cc_ns_byte_cell
  %mok2098 = icmp eq i8 %m2098, 35
  %ok2098 = and i1 %rok2098, %mok2098
  call void @check(i1 %ok2098, ptr @or_cc_ns_byte_name)
  store i8 32, ptr @or_cc_ns_byte_cell
  %r2099 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2099 = icmp eq i32 %r2099, 20
  %m2099 = load i8, ptr @or_cc_ns_byte_cell
  %mok2099 = icmp eq i8 %m2099, -96
  %ok2099 = and i1 %rok2099, %mok2099
  call void @check(i1 %ok2099, ptr @or_cc_ns_byte_name)
  store i8 32, ptr @or_cc_ns_byte_cell
  %r2100 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2100 = icmp eq i32 %r2100, 20
  %m2100 = load i8, ptr @or_cc_ns_byte_cell
  %mok2100 = icmp eq i8 %m2100, -1
  %ok2100 = and i1 %rok2100, %mok2100
  call void @check(i1 %ok2100, ptr @or_cc_ns_byte_name)
  store i8 35, ptr @or_cc_ns_byte_cell
  %r2101 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2101 = icmp eq i32 %r2101, 10
  %m2101 = load i8, ptr @or_cc_ns_byte_cell
  %mok2101 = icmp eq i8 %m2101, 35
  %ok2101 = and i1 %rok2101, %mok2101
  call void @check(i1 %ok2101, ptr @or_cc_ns_byte_name)
  store i8 35, ptr @or_cc_ns_byte_cell
  %r2102 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2102 = icmp eq i32 %r2102, 10
  %m2102 = load i8, ptr @or_cc_ns_byte_cell
  %mok2102 = icmp eq i8 %m2102, 35
  %ok2102 = and i1 %rok2102, %mok2102
  call void @check(i1 %ok2102, ptr @or_cc_ns_byte_name)
  store i8 35, ptr @or_cc_ns_byte_cell
  %r2103 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2103 = icmp eq i32 %r2103, 10
  %m2103 = load i8, ptr @or_cc_ns_byte_cell
  %mok2103 = icmp eq i8 %m2103, 51
  %ok2103 = and i1 %rok2103, %mok2103
  call void @check(i1 %ok2103, ptr @or_cc_ns_byte_name)
  store i8 35, ptr @or_cc_ns_byte_cell
  %r2104 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2104 = icmp eq i32 %r2104, 10
  %m2104 = load i8, ptr @or_cc_ns_byte_cell
  %mok2104 = icmp eq i8 %m2104, 35
  %ok2104 = and i1 %rok2104, %mok2104
  call void @check(i1 %ok2104, ptr @or_cc_ns_byte_name)
  store i8 35, ptr @or_cc_ns_byte_cell
  %r2105 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2105 = icmp eq i32 %r2105, 20
  %m2105 = load i8, ptr @or_cc_ns_byte_cell
  %mok2105 = icmp eq i8 %m2105, -93
  %ok2105 = and i1 %rok2105, %mok2105
  call void @check(i1 %ok2105, ptr @or_cc_ns_byte_name)
  store i8 35, ptr @or_cc_ns_byte_cell
  %r2106 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2106 = icmp eq i32 %r2106, 20
  %m2106 = load i8, ptr @or_cc_ns_byte_cell
  %mok2106 = icmp eq i8 %m2106, -1
  %ok2106 = and i1 %rok2106, %mok2106
  call void @check(i1 %ok2106, ptr @or_cc_ns_byte_name)
  store i8 127, ptr @or_cc_ns_byte_cell
  %r2107 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2107 = icmp eq i32 %r2107, 10
  %m2107 = load i8, ptr @or_cc_ns_byte_cell
  %mok2107 = icmp eq i8 %m2107, 127
  %ok2107 = and i1 %rok2107, %mok2107
  call void @check(i1 %ok2107, ptr @or_cc_ns_byte_name)
  store i8 127, ptr @or_cc_ns_byte_cell
  %r2108 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2108 = icmp eq i32 %r2108, 10
  %m2108 = load i8, ptr @or_cc_ns_byte_cell
  %mok2108 = icmp eq i8 %m2108, 127
  %ok2108 = and i1 %rok2108, %mok2108
  call void @check(i1 %ok2108, ptr @or_cc_ns_byte_name)
  store i8 127, ptr @or_cc_ns_byte_cell
  %r2109 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2109 = icmp eq i32 %r2109, 10
  %m2109 = load i8, ptr @or_cc_ns_byte_cell
  %mok2109 = icmp eq i8 %m2109, 127
  %ok2109 = and i1 %rok2109, %mok2109
  call void @check(i1 %ok2109, ptr @or_cc_ns_byte_name)
  store i8 127, ptr @or_cc_ns_byte_cell
  %r2110 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2110 = icmp eq i32 %r2110, 10
  %m2110 = load i8, ptr @or_cc_ns_byte_cell
  %mok2110 = icmp eq i8 %m2110, 127
  %ok2110 = and i1 %rok2110, %mok2110
  call void @check(i1 %ok2110, ptr @or_cc_ns_byte_name)
  store i8 127, ptr @or_cc_ns_byte_cell
  %r2111 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2111 = icmp eq i32 %r2111, 20
  %m2111 = load i8, ptr @or_cc_ns_byte_cell
  %mok2111 = icmp eq i8 %m2111, -1
  %ok2111 = and i1 %rok2111, %mok2111
  call void @check(i1 %ok2111, ptr @or_cc_ns_byte_name)
  store i8 127, ptr @or_cc_ns_byte_cell
  %r2112 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2112 = icmp eq i32 %r2112, 20
  %m2112 = load i8, ptr @or_cc_ns_byte_cell
  %mok2112 = icmp eq i8 %m2112, -1
  %ok2112 = and i1 %rok2112, %mok2112
  call void @check(i1 %ok2112, ptr @or_cc_ns_byte_name)
  store i8 -128, ptr @or_cc_ns_byte_cell
  %r2113 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2113 = icmp eq i32 %r2113, 20
  %m2113 = load i8, ptr @or_cc_ns_byte_cell
  %mok2113 = icmp eq i8 %m2113, -128
  %ok2113 = and i1 %rok2113, %mok2113
  call void @check(i1 %ok2113, ptr @or_cc_ns_byte_name)
  store i8 -128, ptr @or_cc_ns_byte_cell
  %r2114 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2114 = icmp eq i32 %r2114, 20
  %m2114 = load i8, ptr @or_cc_ns_byte_cell
  %mok2114 = icmp eq i8 %m2114, -126
  %ok2114 = and i1 %rok2114, %mok2114
  call void @check(i1 %ok2114, ptr @or_cc_ns_byte_name)
  store i8 -128, ptr @or_cc_ns_byte_cell
  %r2115 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2115 = icmp eq i32 %r2115, 20
  %m2115 = load i8, ptr @or_cc_ns_byte_cell
  %mok2115 = icmp eq i8 %m2115, -112
  %ok2115 = and i1 %rok2115, %mok2115
  call void @check(i1 %ok2115, ptr @or_cc_ns_byte_name)
  store i8 -128, ptr @or_cc_ns_byte_cell
  %r2116 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2116 = icmp eq i32 %r2116, 20
  %m2116 = load i8, ptr @or_cc_ns_byte_cell
  %mok2116 = icmp eq i8 %m2116, -93
  %ok2116 = and i1 %rok2116, %mok2116
  call void @check(i1 %ok2116, ptr @or_cc_ns_byte_name)
  store i8 -128, ptr @or_cc_ns_byte_cell
  %r2117 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2117 = icmp eq i32 %r2117, 20
  %m2117 = load i8, ptr @or_cc_ns_byte_cell
  %mok2117 = icmp eq i8 %m2117, -128
  %ok2117 = and i1 %rok2117, %mok2117
  call void @check(i1 %ok2117, ptr @or_cc_ns_byte_name)
  store i8 -128, ptr @or_cc_ns_byte_cell
  %r2118 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2118 = icmp eq i32 %r2118, 20
  %m2118 = load i8, ptr @or_cc_ns_byte_cell
  %mok2118 = icmp eq i8 %m2118, -1
  %ok2118 = and i1 %rok2118, %mok2118
  call void @check(i1 %ok2118, ptr @or_cc_ns_byte_name)
  store i8 -127, ptr @or_cc_ns_byte_cell
  %r2119 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2119 = icmp eq i32 %r2119, 20
  %m2119 = load i8, ptr @or_cc_ns_byte_cell
  %mok2119 = icmp eq i8 %m2119, -127
  %ok2119 = and i1 %rok2119, %mok2119
  call void @check(i1 %ok2119, ptr @or_cc_ns_byte_name)
  store i8 -127, ptr @or_cc_ns_byte_cell
  %r2120 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2120 = icmp eq i32 %r2120, 20
  %m2120 = load i8, ptr @or_cc_ns_byte_cell
  %mok2120 = icmp eq i8 %m2120, -125
  %ok2120 = and i1 %rok2120, %mok2120
  call void @check(i1 %ok2120, ptr @or_cc_ns_byte_name)
  store i8 -127, ptr @or_cc_ns_byte_cell
  %r2121 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2121 = icmp eq i32 %r2121, 20
  %m2121 = load i8, ptr @or_cc_ns_byte_cell
  %mok2121 = icmp eq i8 %m2121, -111
  %ok2121 = and i1 %rok2121, %mok2121
  call void @check(i1 %ok2121, ptr @or_cc_ns_byte_name)
  store i8 -127, ptr @or_cc_ns_byte_cell
  %r2122 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2122 = icmp eq i32 %r2122, 20
  %m2122 = load i8, ptr @or_cc_ns_byte_cell
  %mok2122 = icmp eq i8 %m2122, -93
  %ok2122 = and i1 %rok2122, %mok2122
  call void @check(i1 %ok2122, ptr @or_cc_ns_byte_name)
  store i8 -127, ptr @or_cc_ns_byte_cell
  %r2123 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2123 = icmp eq i32 %r2123, 20
  %m2123 = load i8, ptr @or_cc_ns_byte_cell
  %mok2123 = icmp eq i8 %m2123, -127
  %ok2123 = and i1 %rok2123, %mok2123
  call void @check(i1 %ok2123, ptr @or_cc_ns_byte_name)
  store i8 -127, ptr @or_cc_ns_byte_cell
  %r2124 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2124 = icmp eq i32 %r2124, 20
  %m2124 = load i8, ptr @or_cc_ns_byte_cell
  %mok2124 = icmp eq i8 %m2124, -1
  %ok2124 = and i1 %rok2124, %mok2124
  call void @check(i1 %ok2124, ptr @or_cc_ns_byte_name)
  store i8 -1, ptr @or_cc_ns_byte_cell
  %r2125 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 0, i1 false)
  %rok2125 = icmp eq i32 %r2125, 20
  %m2125 = load i8, ptr @or_cc_ns_byte_cell
  %mok2125 = icmp eq i8 %m2125, -1
  %ok2125 = and i1 %rok2125, %mok2125
  call void @check(i1 %ok2125, ptr @or_cc_ns_byte_name)
  store i8 -1, ptr @or_cc_ns_byte_cell
  %r2126 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 2, i1 true)
  %rok2126 = icmp eq i32 %r2126, 20
  %m2126 = load i8, ptr @or_cc_ns_byte_cell
  %mok2126 = icmp eq i8 %m2126, -1
  %ok2126 = and i1 %rok2126, %mok2126
  call void @check(i1 %ok2126, ptr @or_cc_ns_byte_name)
  store i8 -1, ptr @or_cc_ns_byte_cell
  %r2127 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 16, i1 false)
  %rok2127 = icmp eq i32 %r2127, 20
  %m2127 = load i8, ptr @or_cc_ns_byte_cell
  %mok2127 = icmp eq i8 %m2127, -1
  %ok2127 = and i1 %rok2127, %mok2127
  call void @check(i1 %ok2127, ptr @or_cc_ns_byte_name)
  store i8 -1, ptr @or_cc_ns_byte_cell
  %r2128 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 35, i1 true)
  %rok2128 = icmp eq i32 %r2128, 20
  %m2128 = load i8, ptr @or_cc_ns_byte_cell
  %mok2128 = icmp eq i8 %m2128, -1
  %ok2128 = and i1 %rok2128, %mok2128
  call void @check(i1 %ok2128, ptr @or_cc_ns_byte_name)
  store i8 -1, ptr @or_cc_ns_byte_cell
  %r2129 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -128, i1 false)
  %rok2129 = icmp eq i32 %r2129, 20
  %m2129 = load i8, ptr @or_cc_ns_byte_cell
  %mok2129 = icmp eq i8 %m2129, -1
  %ok2129 = and i1 %rok2129, %mok2129
  call void @check(i1 %ok2129, ptr @or_cc_ns_byte_name)
  store i8 -1, ptr @or_cc_ns_byte_cell
  %r2130 = call i32 @or_cc_ns_byte(ptr @or_cc_ns_byte_cell, i8 -1, i1 true)
  %rok2130 = icmp eq i32 %r2130, 20
  %m2130 = load i8, ptr @or_cc_ns_byte_cell
  %mok2130 = icmp eq i8 %m2130, -1
  %ok2130 = and i1 %rok2130, %mok2130
  call void @check(i1 %ok2130, ptr @or_cc_ns_byte_name)
  store i32 0, ptr @xor_cc_le_call_cell
  %r2131 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2131 = icmp eq i32 %r2131, 10
  %m2131 = load i32, ptr @xor_cc_le_call_cell
  %mok2131 = icmp eq i32 %m2131, 0
  %ok2131 = and i1 %rok2131, %mok2131
  call void @check(i1 %ok2131, ptr @xor_cc_le_call_name)
  store i32 0, ptr @xor_cc_le_call_cell
  %r2132 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2132 = icmp eq i32 %r2132, 20
  %m2132 = load i32, ptr @xor_cc_le_call_cell
  %mok2132 = icmp eq i32 %m2132, 2
  %ok2132 = and i1 %rok2132, %mok2132
  call void @check(i1 %ok2132, ptr @xor_cc_le_call_name)
  store i32 0, ptr @xor_cc_le_call_cell
  %r2133 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2133 = icmp eq i32 %r2133, 20
  %m2133 = load i32, ptr @xor_cc_le_call_cell
  %mok2133 = icmp eq i32 %m2133, 32
  %ok2133 = and i1 %rok2133, %mok2133
  call void @check(i1 %ok2133, ptr @xor_cc_le_call_name)
  store i32 0, ptr @xor_cc_le_call_cell
  %r2134 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2134 = icmp eq i32 %r2134, 20
  %m2134 = load i32, ptr @xor_cc_le_call_cell
  %mok2134 = icmp eq i32 %m2134, 512
  %ok2134 = and i1 %rok2134, %mok2134
  call void @check(i1 %ok2134, ptr @xor_cc_le_call_name)
  store i32 0, ptr @xor_cc_le_call_cell
  %r2135 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2135 = icmp eq i32 %r2135, 20
  %m2135 = load i32, ptr @xor_cc_le_call_cell
  %mok2135 = icmp eq i32 %m2135, 2147483647
  %ok2135 = and i1 %rok2135, %mok2135
  call void @check(i1 %ok2135, ptr @xor_cc_le_call_name)
  store i32 0, ptr @xor_cc_le_call_cell
  %r2136 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2136 = icmp eq i32 %r2136, 10
  %m2136 = load i32, ptr @xor_cc_le_call_cell
  %mok2136 = icmp eq i32 %m2136, -2147483647
  %ok2136 = and i1 %rok2136, %mok2136
  call void @check(i1 %ok2136, ptr @xor_cc_le_call_name)
  store i32 1, ptr @xor_cc_le_call_cell
  %r2137 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2137 = icmp eq i32 %r2137, 20
  %m2137 = load i32, ptr @xor_cc_le_call_cell
  %mok2137 = icmp eq i32 %m2137, 1
  %ok2137 = and i1 %rok2137, %mok2137
  call void @check(i1 %ok2137, ptr @xor_cc_le_call_name)
  store i32 1, ptr @xor_cc_le_call_cell
  %r2138 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2138 = icmp eq i32 %r2138, 20
  %m2138 = load i32, ptr @xor_cc_le_call_cell
  %mok2138 = icmp eq i32 %m2138, 3
  %ok2138 = and i1 %rok2138, %mok2138
  call void @check(i1 %ok2138, ptr @xor_cc_le_call_name)
  store i32 1, ptr @xor_cc_le_call_cell
  %r2139 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2139 = icmp eq i32 %r2139, 20
  %m2139 = load i32, ptr @xor_cc_le_call_cell
  %mok2139 = icmp eq i32 %m2139, 33
  %ok2139 = and i1 %rok2139, %mok2139
  call void @check(i1 %ok2139, ptr @xor_cc_le_call_name)
  store i32 1, ptr @xor_cc_le_call_cell
  %r2140 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2140 = icmp eq i32 %r2140, 20
  %m2140 = load i32, ptr @xor_cc_le_call_cell
  %mok2140 = icmp eq i32 %m2140, 513
  %ok2140 = and i1 %rok2140, %mok2140
  call void @check(i1 %ok2140, ptr @xor_cc_le_call_name)
  store i32 1, ptr @xor_cc_le_call_cell
  %r2141 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2141 = icmp eq i32 %r2141, 20
  %m2141 = load i32, ptr @xor_cc_le_call_cell
  %mok2141 = icmp eq i32 %m2141, 2147483646
  %ok2141 = and i1 %rok2141, %mok2141
  call void @check(i1 %ok2141, ptr @xor_cc_le_call_name)
  store i32 1, ptr @xor_cc_le_call_cell
  %r2142 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2142 = icmp eq i32 %r2142, 10
  %m2142 = load i32, ptr @xor_cc_le_call_cell
  %mok2142 = icmp eq i32 %m2142, -2147483648
  %ok2142 = and i1 %rok2142, %mok2142
  call void @check(i1 %ok2142, ptr @xor_cc_le_call_name)
  store i32 2, ptr @xor_cc_le_call_cell
  %r2143 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2143 = icmp eq i32 %r2143, 20
  %m2143 = load i32, ptr @xor_cc_le_call_cell
  %mok2143 = icmp eq i32 %m2143, 2
  %ok2143 = and i1 %rok2143, %mok2143
  call void @check(i1 %ok2143, ptr @xor_cc_le_call_name)
  store i32 2, ptr @xor_cc_le_call_cell
  %r2144 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2144 = icmp eq i32 %r2144, 10
  %m2144 = load i32, ptr @xor_cc_le_call_cell
  %mok2144 = icmp eq i32 %m2144, 0
  %ok2144 = and i1 %rok2144, %mok2144
  call void @check(i1 %ok2144, ptr @xor_cc_le_call_name)
  store i32 2, ptr @xor_cc_le_call_cell
  %r2145 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2145 = icmp eq i32 %r2145, 20
  %m2145 = load i32, ptr @xor_cc_le_call_cell
  %mok2145 = icmp eq i32 %m2145, 34
  %ok2145 = and i1 %rok2145, %mok2145
  call void @check(i1 %ok2145, ptr @xor_cc_le_call_name)
  store i32 2, ptr @xor_cc_le_call_cell
  %r2146 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2146 = icmp eq i32 %r2146, 20
  %m2146 = load i32, ptr @xor_cc_le_call_cell
  %mok2146 = icmp eq i32 %m2146, 514
  %ok2146 = and i1 %rok2146, %mok2146
  call void @check(i1 %ok2146, ptr @xor_cc_le_call_name)
  store i32 2, ptr @xor_cc_le_call_cell
  %r2147 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2147 = icmp eq i32 %r2147, 20
  %m2147 = load i32, ptr @xor_cc_le_call_cell
  %mok2147 = icmp eq i32 %m2147, 2147483645
  %ok2147 = and i1 %rok2147, %mok2147
  call void @check(i1 %ok2147, ptr @xor_cc_le_call_name)
  store i32 2, ptr @xor_cc_le_call_cell
  %r2148 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2148 = icmp eq i32 %r2148, 10
  %m2148 = load i32, ptr @xor_cc_le_call_cell
  %mok2148 = icmp eq i32 %m2148, -2147483645
  %ok2148 = and i1 %rok2148, %mok2148
  call void @check(i1 %ok2148, ptr @xor_cc_le_call_name)
  store i32 5, ptr @xor_cc_le_call_cell
  %r2149 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2149 = icmp eq i32 %r2149, 20
  %m2149 = load i32, ptr @xor_cc_le_call_cell
  %mok2149 = icmp eq i32 %m2149, 5
  %ok2149 = and i1 %rok2149, %mok2149
  call void @check(i1 %ok2149, ptr @xor_cc_le_call_name)
  store i32 5, ptr @xor_cc_le_call_cell
  %r2150 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2150 = icmp eq i32 %r2150, 20
  %m2150 = load i32, ptr @xor_cc_le_call_cell
  %mok2150 = icmp eq i32 %m2150, 7
  %ok2150 = and i1 %rok2150, %mok2150
  call void @check(i1 %ok2150, ptr @xor_cc_le_call_name)
  store i32 5, ptr @xor_cc_le_call_cell
  %r2151 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2151 = icmp eq i32 %r2151, 20
  %m2151 = load i32, ptr @xor_cc_le_call_cell
  %mok2151 = icmp eq i32 %m2151, 37
  %ok2151 = and i1 %rok2151, %mok2151
  call void @check(i1 %ok2151, ptr @xor_cc_le_call_name)
  store i32 5, ptr @xor_cc_le_call_cell
  %r2152 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2152 = icmp eq i32 %r2152, 20
  %m2152 = load i32, ptr @xor_cc_le_call_cell
  %mok2152 = icmp eq i32 %m2152, 517
  %ok2152 = and i1 %rok2152, %mok2152
  call void @check(i1 %ok2152, ptr @xor_cc_le_call_name)
  store i32 5, ptr @xor_cc_le_call_cell
  %r2153 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2153 = icmp eq i32 %r2153, 20
  %m2153 = load i32, ptr @xor_cc_le_call_cell
  %mok2153 = icmp eq i32 %m2153, 2147483642
  %ok2153 = and i1 %rok2153, %mok2153
  call void @check(i1 %ok2153, ptr @xor_cc_le_call_name)
  store i32 5, ptr @xor_cc_le_call_cell
  %r2154 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2154 = icmp eq i32 %r2154, 10
  %m2154 = load i32, ptr @xor_cc_le_call_cell
  %mok2154 = icmp eq i32 %m2154, -2147483644
  %ok2154 = and i1 %rok2154, %mok2154
  call void @check(i1 %ok2154, ptr @xor_cc_le_call_name)
  store i32 32, ptr @xor_cc_le_call_cell
  %r2155 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2155 = icmp eq i32 %r2155, 20
  %m2155 = load i32, ptr @xor_cc_le_call_cell
  %mok2155 = icmp eq i32 %m2155, 32
  %ok2155 = and i1 %rok2155, %mok2155
  call void @check(i1 %ok2155, ptr @xor_cc_le_call_name)
  store i32 32, ptr @xor_cc_le_call_cell
  %r2156 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2156 = icmp eq i32 %r2156, 20
  %m2156 = load i32, ptr @xor_cc_le_call_cell
  %mok2156 = icmp eq i32 %m2156, 34
  %ok2156 = and i1 %rok2156, %mok2156
  call void @check(i1 %ok2156, ptr @xor_cc_le_call_name)
  store i32 32, ptr @xor_cc_le_call_cell
  %r2157 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2157 = icmp eq i32 %r2157, 10
  %m2157 = load i32, ptr @xor_cc_le_call_cell
  %mok2157 = icmp eq i32 %m2157, 0
  %ok2157 = and i1 %rok2157, %mok2157
  call void @check(i1 %ok2157, ptr @xor_cc_le_call_name)
  store i32 32, ptr @xor_cc_le_call_cell
  %r2158 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2158 = icmp eq i32 %r2158, 20
  %m2158 = load i32, ptr @xor_cc_le_call_cell
  %mok2158 = icmp eq i32 %m2158, 544
  %ok2158 = and i1 %rok2158, %mok2158
  call void @check(i1 %ok2158, ptr @xor_cc_le_call_name)
  store i32 32, ptr @xor_cc_le_call_cell
  %r2159 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2159 = icmp eq i32 %r2159, 20
  %m2159 = load i32, ptr @xor_cc_le_call_cell
  %mok2159 = icmp eq i32 %m2159, 2147483615
  %ok2159 = and i1 %rok2159, %mok2159
  call void @check(i1 %ok2159, ptr @xor_cc_le_call_name)
  store i32 32, ptr @xor_cc_le_call_cell
  %r2160 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2160 = icmp eq i32 %r2160, 10
  %m2160 = load i32, ptr @xor_cc_le_call_cell
  %mok2160 = icmp eq i32 %m2160, -2147483615
  %ok2160 = and i1 %rok2160, %mok2160
  call void @check(i1 %ok2160, ptr @xor_cc_le_call_name)
  store i32 35, ptr @xor_cc_le_call_cell
  %r2161 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2161 = icmp eq i32 %r2161, 20
  %m2161 = load i32, ptr @xor_cc_le_call_cell
  %mok2161 = icmp eq i32 %m2161, 35
  %ok2161 = and i1 %rok2161, %mok2161
  call void @check(i1 %ok2161, ptr @xor_cc_le_call_name)
  store i32 35, ptr @xor_cc_le_call_cell
  %r2162 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2162 = icmp eq i32 %r2162, 20
  %m2162 = load i32, ptr @xor_cc_le_call_cell
  %mok2162 = icmp eq i32 %m2162, 33
  %ok2162 = and i1 %rok2162, %mok2162
  call void @check(i1 %ok2162, ptr @xor_cc_le_call_name)
  store i32 35, ptr @xor_cc_le_call_cell
  %r2163 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2163 = icmp eq i32 %r2163, 20
  %m2163 = load i32, ptr @xor_cc_le_call_cell
  %mok2163 = icmp eq i32 %m2163, 3
  %ok2163 = and i1 %rok2163, %mok2163
  call void @check(i1 %ok2163, ptr @xor_cc_le_call_name)
  store i32 35, ptr @xor_cc_le_call_cell
  %r2164 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2164 = icmp eq i32 %r2164, 20
  %m2164 = load i32, ptr @xor_cc_le_call_cell
  %mok2164 = icmp eq i32 %m2164, 547
  %ok2164 = and i1 %rok2164, %mok2164
  call void @check(i1 %ok2164, ptr @xor_cc_le_call_name)
  store i32 35, ptr @xor_cc_le_call_cell
  %r2165 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2165 = icmp eq i32 %r2165, 20
  %m2165 = load i32, ptr @xor_cc_le_call_cell
  %mok2165 = icmp eq i32 %m2165, 2147483612
  %ok2165 = and i1 %rok2165, %mok2165
  call void @check(i1 %ok2165, ptr @xor_cc_le_call_name)
  store i32 35, ptr @xor_cc_le_call_cell
  %r2166 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2166 = icmp eq i32 %r2166, 10
  %m2166 = load i32, ptr @xor_cc_le_call_cell
  %mok2166 = icmp eq i32 %m2166, -2147483614
  %ok2166 = and i1 %rok2166, %mok2166
  call void @check(i1 %ok2166, ptr @xor_cc_le_call_name)
  store i32 512, ptr @xor_cc_le_call_cell
  %r2167 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2167 = icmp eq i32 %r2167, 20
  %m2167 = load i32, ptr @xor_cc_le_call_cell
  %mok2167 = icmp eq i32 %m2167, 512
  %ok2167 = and i1 %rok2167, %mok2167
  call void @check(i1 %ok2167, ptr @xor_cc_le_call_name)
  store i32 512, ptr @xor_cc_le_call_cell
  %r2168 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2168 = icmp eq i32 %r2168, 20
  %m2168 = load i32, ptr @xor_cc_le_call_cell
  %mok2168 = icmp eq i32 %m2168, 514
  %ok2168 = and i1 %rok2168, %mok2168
  call void @check(i1 %ok2168, ptr @xor_cc_le_call_name)
  store i32 512, ptr @xor_cc_le_call_cell
  %r2169 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2169 = icmp eq i32 %r2169, 20
  %m2169 = load i32, ptr @xor_cc_le_call_cell
  %mok2169 = icmp eq i32 %m2169, 544
  %ok2169 = and i1 %rok2169, %mok2169
  call void @check(i1 %ok2169, ptr @xor_cc_le_call_name)
  store i32 512, ptr @xor_cc_le_call_cell
  %r2170 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2170 = icmp eq i32 %r2170, 10
  %m2170 = load i32, ptr @xor_cc_le_call_cell
  %mok2170 = icmp eq i32 %m2170, 0
  %ok2170 = and i1 %rok2170, %mok2170
  call void @check(i1 %ok2170, ptr @xor_cc_le_call_name)
  store i32 512, ptr @xor_cc_le_call_cell
  %r2171 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2171 = icmp eq i32 %r2171, 20
  %m2171 = load i32, ptr @xor_cc_le_call_cell
  %mok2171 = icmp eq i32 %m2171, 2147483135
  %ok2171 = and i1 %rok2171, %mok2171
  call void @check(i1 %ok2171, ptr @xor_cc_le_call_name)
  store i32 512, ptr @xor_cc_le_call_cell
  %r2172 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2172 = icmp eq i32 %r2172, 10
  %m2172 = load i32, ptr @xor_cc_le_call_cell
  %mok2172 = icmp eq i32 %m2172, -2147483135
  %ok2172 = and i1 %rok2172, %mok2172
  call void @check(i1 %ok2172, ptr @xor_cc_le_call_name)
  store i32 65536, ptr @xor_cc_le_call_cell
  %r2173 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2173 = icmp eq i32 %r2173, 20
  %m2173 = load i32, ptr @xor_cc_le_call_cell
  %mok2173 = icmp eq i32 %m2173, 65536
  %ok2173 = and i1 %rok2173, %mok2173
  call void @check(i1 %ok2173, ptr @xor_cc_le_call_name)
  store i32 65536, ptr @xor_cc_le_call_cell
  %r2174 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2174 = icmp eq i32 %r2174, 20
  %m2174 = load i32, ptr @xor_cc_le_call_cell
  %mok2174 = icmp eq i32 %m2174, 65538
  %ok2174 = and i1 %rok2174, %mok2174
  call void @check(i1 %ok2174, ptr @xor_cc_le_call_name)
  store i32 65536, ptr @xor_cc_le_call_cell
  %r2175 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2175 = icmp eq i32 %r2175, 20
  %m2175 = load i32, ptr @xor_cc_le_call_cell
  %mok2175 = icmp eq i32 %m2175, 65568
  %ok2175 = and i1 %rok2175, %mok2175
  call void @check(i1 %ok2175, ptr @xor_cc_le_call_name)
  store i32 65536, ptr @xor_cc_le_call_cell
  %r2176 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2176 = icmp eq i32 %r2176, 20
  %m2176 = load i32, ptr @xor_cc_le_call_cell
  %mok2176 = icmp eq i32 %m2176, 66048
  %ok2176 = and i1 %rok2176, %mok2176
  call void @check(i1 %ok2176, ptr @xor_cc_le_call_name)
  store i32 65536, ptr @xor_cc_le_call_cell
  %r2177 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2177 = icmp eq i32 %r2177, 20
  %m2177 = load i32, ptr @xor_cc_le_call_cell
  %mok2177 = icmp eq i32 %m2177, 2147418111
  %ok2177 = and i1 %rok2177, %mok2177
  call void @check(i1 %ok2177, ptr @xor_cc_le_call_name)
  store i32 65536, ptr @xor_cc_le_call_cell
  %r2178 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2178 = icmp eq i32 %r2178, 10
  %m2178 = load i32, ptr @xor_cc_le_call_cell
  %mok2178 = icmp eq i32 %m2178, -2147418111
  %ok2178 = and i1 %rok2178, %mok2178
  call void @check(i1 %ok2178, ptr @xor_cc_le_call_name)
  store i32 2147483647, ptr @xor_cc_le_call_cell
  %r2179 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2179 = icmp eq i32 %r2179, 20
  %m2179 = load i32, ptr @xor_cc_le_call_cell
  %mok2179 = icmp eq i32 %m2179, 2147483647
  %ok2179 = and i1 %rok2179, %mok2179
  call void @check(i1 %ok2179, ptr @xor_cc_le_call_name)
  store i32 2147483647, ptr @xor_cc_le_call_cell
  %r2180 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2180 = icmp eq i32 %r2180, 20
  %m2180 = load i32, ptr @xor_cc_le_call_cell
  %mok2180 = icmp eq i32 %m2180, 2147483645
  %ok2180 = and i1 %rok2180, %mok2180
  call void @check(i1 %ok2180, ptr @xor_cc_le_call_name)
  store i32 2147483647, ptr @xor_cc_le_call_cell
  %r2181 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2181 = icmp eq i32 %r2181, 20
  %m2181 = load i32, ptr @xor_cc_le_call_cell
  %mok2181 = icmp eq i32 %m2181, 2147483615
  %ok2181 = and i1 %rok2181, %mok2181
  call void @check(i1 %ok2181, ptr @xor_cc_le_call_name)
  store i32 2147483647, ptr @xor_cc_le_call_cell
  %r2182 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2182 = icmp eq i32 %r2182, 20
  %m2182 = load i32, ptr @xor_cc_le_call_cell
  %mok2182 = icmp eq i32 %m2182, 2147483135
  %ok2182 = and i1 %rok2182, %mok2182
  call void @check(i1 %ok2182, ptr @xor_cc_le_call_name)
  store i32 2147483647, ptr @xor_cc_le_call_cell
  %r2183 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2183 = icmp eq i32 %r2183, 10
  %m2183 = load i32, ptr @xor_cc_le_call_cell
  %mok2183 = icmp eq i32 %m2183, 0
  %ok2183 = and i1 %rok2183, %mok2183
  call void @check(i1 %ok2183, ptr @xor_cc_le_call_name)
  store i32 2147483647, ptr @xor_cc_le_call_cell
  %r2184 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2184 = icmp eq i32 %r2184, 10
  %m2184 = load i32, ptr @xor_cc_le_call_cell
  %mok2184 = icmp eq i32 %m2184, -2
  %ok2184 = and i1 %rok2184, %mok2184
  call void @check(i1 %ok2184, ptr @xor_cc_le_call_name)
  store i32 -2147483648, ptr @xor_cc_le_call_cell
  %r2185 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2185 = icmp eq i32 %r2185, 10
  %m2185 = load i32, ptr @xor_cc_le_call_cell
  %mok2185 = icmp eq i32 %m2185, -2147483648
  %ok2185 = and i1 %rok2185, %mok2185
  call void @check(i1 %ok2185, ptr @xor_cc_le_call_name)
  store i32 -2147483648, ptr @xor_cc_le_call_cell
  %r2186 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2186 = icmp eq i32 %r2186, 10
  %m2186 = load i32, ptr @xor_cc_le_call_cell
  %mok2186 = icmp eq i32 %m2186, -2147483646
  %ok2186 = and i1 %rok2186, %mok2186
  call void @check(i1 %ok2186, ptr @xor_cc_le_call_name)
  store i32 -2147483648, ptr @xor_cc_le_call_cell
  %r2187 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2187 = icmp eq i32 %r2187, 10
  %m2187 = load i32, ptr @xor_cc_le_call_cell
  %mok2187 = icmp eq i32 %m2187, -2147483616
  %ok2187 = and i1 %rok2187, %mok2187
  call void @check(i1 %ok2187, ptr @xor_cc_le_call_name)
  store i32 -2147483648, ptr @xor_cc_le_call_cell
  %r2188 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2188 = icmp eq i32 %r2188, 10
  %m2188 = load i32, ptr @xor_cc_le_call_cell
  %mok2188 = icmp eq i32 %m2188, -2147483136
  %ok2188 = and i1 %rok2188, %mok2188
  call void @check(i1 %ok2188, ptr @xor_cc_le_call_name)
  store i32 -2147483648, ptr @xor_cc_le_call_cell
  %r2189 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2189 = icmp eq i32 %r2189, 10
  %m2189 = load i32, ptr @xor_cc_le_call_cell
  %mok2189 = icmp eq i32 %m2189, -1
  %ok2189 = and i1 %rok2189, %mok2189
  call void @check(i1 %ok2189, ptr @xor_cc_le_call_name)
  store i32 -2147483648, ptr @xor_cc_le_call_cell
  %r2190 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2190 = icmp eq i32 %r2190, 20
  %m2190 = load i32, ptr @xor_cc_le_call_cell
  %mok2190 = icmp eq i32 %m2190, 1
  %ok2190 = and i1 %rok2190, %mok2190
  call void @check(i1 %ok2190, ptr @xor_cc_le_call_name)
  store i32 -2147483647, ptr @xor_cc_le_call_cell
  %r2191 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2191 = icmp eq i32 %r2191, 10
  %m2191 = load i32, ptr @xor_cc_le_call_cell
  %mok2191 = icmp eq i32 %m2191, -2147483647
  %ok2191 = and i1 %rok2191, %mok2191
  call void @check(i1 %ok2191, ptr @xor_cc_le_call_name)
  store i32 -2147483647, ptr @xor_cc_le_call_cell
  %r2192 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2192 = icmp eq i32 %r2192, 10
  %m2192 = load i32, ptr @xor_cc_le_call_cell
  %mok2192 = icmp eq i32 %m2192, -2147483645
  %ok2192 = and i1 %rok2192, %mok2192
  call void @check(i1 %ok2192, ptr @xor_cc_le_call_name)
  store i32 -2147483647, ptr @xor_cc_le_call_cell
  %r2193 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2193 = icmp eq i32 %r2193, 10
  %m2193 = load i32, ptr @xor_cc_le_call_cell
  %mok2193 = icmp eq i32 %m2193, -2147483615
  %ok2193 = and i1 %rok2193, %mok2193
  call void @check(i1 %ok2193, ptr @xor_cc_le_call_name)
  store i32 -2147483647, ptr @xor_cc_le_call_cell
  %r2194 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2194 = icmp eq i32 %r2194, 10
  %m2194 = load i32, ptr @xor_cc_le_call_cell
  %mok2194 = icmp eq i32 %m2194, -2147483135
  %ok2194 = and i1 %rok2194, %mok2194
  call void @check(i1 %ok2194, ptr @xor_cc_le_call_name)
  store i32 -2147483647, ptr @xor_cc_le_call_cell
  %r2195 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2195 = icmp eq i32 %r2195, 10
  %m2195 = load i32, ptr @xor_cc_le_call_cell
  %mok2195 = icmp eq i32 %m2195, -2
  %ok2195 = and i1 %rok2195, %mok2195
  call void @check(i1 %ok2195, ptr @xor_cc_le_call_name)
  store i32 -2147483647, ptr @xor_cc_le_call_cell
  %r2196 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2196 = icmp eq i32 %r2196, 10
  %m2196 = load i32, ptr @xor_cc_le_call_cell
  %mok2196 = icmp eq i32 %m2196, 0
  %ok2196 = and i1 %rok2196, %mok2196
  call void @check(i1 %ok2196, ptr @xor_cc_le_call_name)
  store i32 -1, ptr @xor_cc_le_call_cell
  %r2197 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 0, i1 false)
  %rok2197 = icmp eq i32 %r2197, 10
  %m2197 = load i32, ptr @xor_cc_le_call_cell
  %mok2197 = icmp eq i32 %m2197, -1
  %ok2197 = and i1 %rok2197, %mok2197
  call void @check(i1 %ok2197, ptr @xor_cc_le_call_name)
  store i32 -1, ptr @xor_cc_le_call_cell
  %r2198 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2, i1 true)
  %rok2198 = icmp eq i32 %r2198, 10
  %m2198 = load i32, ptr @xor_cc_le_call_cell
  %mok2198 = icmp eq i32 %m2198, -3
  %ok2198 = and i1 %rok2198, %mok2198
  call void @check(i1 %ok2198, ptr @xor_cc_le_call_name)
  store i32 -1, ptr @xor_cc_le_call_cell
  %r2199 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 32, i1 false)
  %rok2199 = icmp eq i32 %r2199, 10
  %m2199 = load i32, ptr @xor_cc_le_call_cell
  %mok2199 = icmp eq i32 %m2199, -33
  %ok2199 = and i1 %rok2199, %mok2199
  call void @check(i1 %ok2199, ptr @xor_cc_le_call_name)
  store i32 -1, ptr @xor_cc_le_call_cell
  %r2200 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 512, i1 true)
  %rok2200 = icmp eq i32 %r2200, 10
  %m2200 = load i32, ptr @xor_cc_le_call_cell
  %mok2200 = icmp eq i32 %m2200, -513
  %ok2200 = and i1 %rok2200, %mok2200
  call void @check(i1 %ok2200, ptr @xor_cc_le_call_name)
  store i32 -1, ptr @xor_cc_le_call_cell
  %r2201 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 2147483647, i1 false)
  %rok2201 = icmp eq i32 %r2201, 10
  %m2201 = load i32, ptr @xor_cc_le_call_cell
  %mok2201 = icmp eq i32 %m2201, -2147483648
  %ok2201 = and i1 %rok2201, %mok2201
  call void @check(i1 %ok2201, ptr @xor_cc_le_call_name)
  store i32 -1, ptr @xor_cc_le_call_cell
  %r2202 = call i32 @xor_cc_le_call(ptr @xor_cc_le_call_cell, i32 -2147483647, i1 true)
  %rok2202 = icmp eq i32 %r2202, 20
  %m2202 = load i32, ptr @xor_cc_le_call_cell
  %mok2202 = icmp eq i32 %m2202, 2147483646
  %ok2202 = and i1 %rok2202, %mok2202
  call void @check(i1 %ok2202, ptr @xor_cc_le_call_name)
  store i32 0, ptr @xor_cc_le_join_cell
  %r2203 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2203 = icmp eq i32 %r2203, 10
  %m2203 = load i32, ptr @xor_cc_le_join_cell
  %mok2203 = icmp eq i32 %m2203, 0
  %ok2203 = and i1 %rok2203, %mok2203
  call void @check(i1 %ok2203, ptr @xor_cc_le_join_name)
  store i32 0, ptr @xor_cc_le_join_cell
  %r2204 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2204 = icmp eq i32 %r2204, 20
  %m2204 = load i32, ptr @xor_cc_le_join_cell
  %mok2204 = icmp eq i32 %m2204, 2
  %ok2204 = and i1 %rok2204, %mok2204
  call void @check(i1 %ok2204, ptr @xor_cc_le_join_name)
  store i32 0, ptr @xor_cc_le_join_cell
  %r2205 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2205 = icmp eq i32 %r2205, 20
  %m2205 = load i32, ptr @xor_cc_le_join_cell
  %mok2205 = icmp eq i32 %m2205, 32
  %ok2205 = and i1 %rok2205, %mok2205
  call void @check(i1 %ok2205, ptr @xor_cc_le_join_name)
  store i32 0, ptr @xor_cc_le_join_cell
  %r2206 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2206 = icmp eq i32 %r2206, 20
  %m2206 = load i32, ptr @xor_cc_le_join_cell
  %mok2206 = icmp eq i32 %m2206, 512
  %ok2206 = and i1 %rok2206, %mok2206
  call void @check(i1 %ok2206, ptr @xor_cc_le_join_name)
  store i32 0, ptr @xor_cc_le_join_cell
  %r2207 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2207 = icmp eq i32 %r2207, 20
  %m2207 = load i32, ptr @xor_cc_le_join_cell
  %mok2207 = icmp eq i32 %m2207, 2147483647
  %ok2207 = and i1 %rok2207, %mok2207
  call void @check(i1 %ok2207, ptr @xor_cc_le_join_name)
  store i32 0, ptr @xor_cc_le_join_cell
  %r2208 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2208 = icmp eq i32 %r2208, 10
  %m2208 = load i32, ptr @xor_cc_le_join_cell
  %mok2208 = icmp eq i32 %m2208, -2147483647
  %ok2208 = and i1 %rok2208, %mok2208
  call void @check(i1 %ok2208, ptr @xor_cc_le_join_name)
  store i32 1, ptr @xor_cc_le_join_cell
  %r2209 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2209 = icmp eq i32 %r2209, 20
  %m2209 = load i32, ptr @xor_cc_le_join_cell
  %mok2209 = icmp eq i32 %m2209, 1
  %ok2209 = and i1 %rok2209, %mok2209
  call void @check(i1 %ok2209, ptr @xor_cc_le_join_name)
  store i32 1, ptr @xor_cc_le_join_cell
  %r2210 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2210 = icmp eq i32 %r2210, 20
  %m2210 = load i32, ptr @xor_cc_le_join_cell
  %mok2210 = icmp eq i32 %m2210, 3
  %ok2210 = and i1 %rok2210, %mok2210
  call void @check(i1 %ok2210, ptr @xor_cc_le_join_name)
  store i32 1, ptr @xor_cc_le_join_cell
  %r2211 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2211 = icmp eq i32 %r2211, 20
  %m2211 = load i32, ptr @xor_cc_le_join_cell
  %mok2211 = icmp eq i32 %m2211, 33
  %ok2211 = and i1 %rok2211, %mok2211
  call void @check(i1 %ok2211, ptr @xor_cc_le_join_name)
  store i32 1, ptr @xor_cc_le_join_cell
  %r2212 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2212 = icmp eq i32 %r2212, 20
  %m2212 = load i32, ptr @xor_cc_le_join_cell
  %mok2212 = icmp eq i32 %m2212, 513
  %ok2212 = and i1 %rok2212, %mok2212
  call void @check(i1 %ok2212, ptr @xor_cc_le_join_name)
  store i32 1, ptr @xor_cc_le_join_cell
  %r2213 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2213 = icmp eq i32 %r2213, 20
  %m2213 = load i32, ptr @xor_cc_le_join_cell
  %mok2213 = icmp eq i32 %m2213, 2147483646
  %ok2213 = and i1 %rok2213, %mok2213
  call void @check(i1 %ok2213, ptr @xor_cc_le_join_name)
  store i32 1, ptr @xor_cc_le_join_cell
  %r2214 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2214 = icmp eq i32 %r2214, 10
  %m2214 = load i32, ptr @xor_cc_le_join_cell
  %mok2214 = icmp eq i32 %m2214, -2147483648
  %ok2214 = and i1 %rok2214, %mok2214
  call void @check(i1 %ok2214, ptr @xor_cc_le_join_name)
  store i32 2, ptr @xor_cc_le_join_cell
  %r2215 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2215 = icmp eq i32 %r2215, 20
  %m2215 = load i32, ptr @xor_cc_le_join_cell
  %mok2215 = icmp eq i32 %m2215, 2
  %ok2215 = and i1 %rok2215, %mok2215
  call void @check(i1 %ok2215, ptr @xor_cc_le_join_name)
  store i32 2, ptr @xor_cc_le_join_cell
  %r2216 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2216 = icmp eq i32 %r2216, 10
  %m2216 = load i32, ptr @xor_cc_le_join_cell
  %mok2216 = icmp eq i32 %m2216, 0
  %ok2216 = and i1 %rok2216, %mok2216
  call void @check(i1 %ok2216, ptr @xor_cc_le_join_name)
  store i32 2, ptr @xor_cc_le_join_cell
  %r2217 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2217 = icmp eq i32 %r2217, 20
  %m2217 = load i32, ptr @xor_cc_le_join_cell
  %mok2217 = icmp eq i32 %m2217, 34
  %ok2217 = and i1 %rok2217, %mok2217
  call void @check(i1 %ok2217, ptr @xor_cc_le_join_name)
  store i32 2, ptr @xor_cc_le_join_cell
  %r2218 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2218 = icmp eq i32 %r2218, 20
  %m2218 = load i32, ptr @xor_cc_le_join_cell
  %mok2218 = icmp eq i32 %m2218, 514
  %ok2218 = and i1 %rok2218, %mok2218
  call void @check(i1 %ok2218, ptr @xor_cc_le_join_name)
  store i32 2, ptr @xor_cc_le_join_cell
  %r2219 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2219 = icmp eq i32 %r2219, 20
  %m2219 = load i32, ptr @xor_cc_le_join_cell
  %mok2219 = icmp eq i32 %m2219, 2147483645
  %ok2219 = and i1 %rok2219, %mok2219
  call void @check(i1 %ok2219, ptr @xor_cc_le_join_name)
  store i32 2, ptr @xor_cc_le_join_cell
  %r2220 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2220 = icmp eq i32 %r2220, 10
  %m2220 = load i32, ptr @xor_cc_le_join_cell
  %mok2220 = icmp eq i32 %m2220, -2147483645
  %ok2220 = and i1 %rok2220, %mok2220
  call void @check(i1 %ok2220, ptr @xor_cc_le_join_name)
  store i32 5, ptr @xor_cc_le_join_cell
  %r2221 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2221 = icmp eq i32 %r2221, 20
  %m2221 = load i32, ptr @xor_cc_le_join_cell
  %mok2221 = icmp eq i32 %m2221, 5
  %ok2221 = and i1 %rok2221, %mok2221
  call void @check(i1 %ok2221, ptr @xor_cc_le_join_name)
  store i32 5, ptr @xor_cc_le_join_cell
  %r2222 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2222 = icmp eq i32 %r2222, 20
  %m2222 = load i32, ptr @xor_cc_le_join_cell
  %mok2222 = icmp eq i32 %m2222, 7
  %ok2222 = and i1 %rok2222, %mok2222
  call void @check(i1 %ok2222, ptr @xor_cc_le_join_name)
  store i32 5, ptr @xor_cc_le_join_cell
  %r2223 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2223 = icmp eq i32 %r2223, 20
  %m2223 = load i32, ptr @xor_cc_le_join_cell
  %mok2223 = icmp eq i32 %m2223, 37
  %ok2223 = and i1 %rok2223, %mok2223
  call void @check(i1 %ok2223, ptr @xor_cc_le_join_name)
  store i32 5, ptr @xor_cc_le_join_cell
  %r2224 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2224 = icmp eq i32 %r2224, 20
  %m2224 = load i32, ptr @xor_cc_le_join_cell
  %mok2224 = icmp eq i32 %m2224, 517
  %ok2224 = and i1 %rok2224, %mok2224
  call void @check(i1 %ok2224, ptr @xor_cc_le_join_name)
  store i32 5, ptr @xor_cc_le_join_cell
  %r2225 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2225 = icmp eq i32 %r2225, 20
  %m2225 = load i32, ptr @xor_cc_le_join_cell
  %mok2225 = icmp eq i32 %m2225, 2147483642
  %ok2225 = and i1 %rok2225, %mok2225
  call void @check(i1 %ok2225, ptr @xor_cc_le_join_name)
  store i32 5, ptr @xor_cc_le_join_cell
  %r2226 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2226 = icmp eq i32 %r2226, 10
  %m2226 = load i32, ptr @xor_cc_le_join_cell
  %mok2226 = icmp eq i32 %m2226, -2147483644
  %ok2226 = and i1 %rok2226, %mok2226
  call void @check(i1 %ok2226, ptr @xor_cc_le_join_name)
  store i32 32, ptr @xor_cc_le_join_cell
  %r2227 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2227 = icmp eq i32 %r2227, 20
  %m2227 = load i32, ptr @xor_cc_le_join_cell
  %mok2227 = icmp eq i32 %m2227, 32
  %ok2227 = and i1 %rok2227, %mok2227
  call void @check(i1 %ok2227, ptr @xor_cc_le_join_name)
  store i32 32, ptr @xor_cc_le_join_cell
  %r2228 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2228 = icmp eq i32 %r2228, 20
  %m2228 = load i32, ptr @xor_cc_le_join_cell
  %mok2228 = icmp eq i32 %m2228, 34
  %ok2228 = and i1 %rok2228, %mok2228
  call void @check(i1 %ok2228, ptr @xor_cc_le_join_name)
  store i32 32, ptr @xor_cc_le_join_cell
  %r2229 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2229 = icmp eq i32 %r2229, 10
  %m2229 = load i32, ptr @xor_cc_le_join_cell
  %mok2229 = icmp eq i32 %m2229, 0
  %ok2229 = and i1 %rok2229, %mok2229
  call void @check(i1 %ok2229, ptr @xor_cc_le_join_name)
  store i32 32, ptr @xor_cc_le_join_cell
  %r2230 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2230 = icmp eq i32 %r2230, 20
  %m2230 = load i32, ptr @xor_cc_le_join_cell
  %mok2230 = icmp eq i32 %m2230, 544
  %ok2230 = and i1 %rok2230, %mok2230
  call void @check(i1 %ok2230, ptr @xor_cc_le_join_name)
  store i32 32, ptr @xor_cc_le_join_cell
  %r2231 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2231 = icmp eq i32 %r2231, 20
  %m2231 = load i32, ptr @xor_cc_le_join_cell
  %mok2231 = icmp eq i32 %m2231, 2147483615
  %ok2231 = and i1 %rok2231, %mok2231
  call void @check(i1 %ok2231, ptr @xor_cc_le_join_name)
  store i32 32, ptr @xor_cc_le_join_cell
  %r2232 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2232 = icmp eq i32 %r2232, 10
  %m2232 = load i32, ptr @xor_cc_le_join_cell
  %mok2232 = icmp eq i32 %m2232, -2147483615
  %ok2232 = and i1 %rok2232, %mok2232
  call void @check(i1 %ok2232, ptr @xor_cc_le_join_name)
  store i32 35, ptr @xor_cc_le_join_cell
  %r2233 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2233 = icmp eq i32 %r2233, 20
  %m2233 = load i32, ptr @xor_cc_le_join_cell
  %mok2233 = icmp eq i32 %m2233, 35
  %ok2233 = and i1 %rok2233, %mok2233
  call void @check(i1 %ok2233, ptr @xor_cc_le_join_name)
  store i32 35, ptr @xor_cc_le_join_cell
  %r2234 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2234 = icmp eq i32 %r2234, 20
  %m2234 = load i32, ptr @xor_cc_le_join_cell
  %mok2234 = icmp eq i32 %m2234, 33
  %ok2234 = and i1 %rok2234, %mok2234
  call void @check(i1 %ok2234, ptr @xor_cc_le_join_name)
  store i32 35, ptr @xor_cc_le_join_cell
  %r2235 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2235 = icmp eq i32 %r2235, 20
  %m2235 = load i32, ptr @xor_cc_le_join_cell
  %mok2235 = icmp eq i32 %m2235, 3
  %ok2235 = and i1 %rok2235, %mok2235
  call void @check(i1 %ok2235, ptr @xor_cc_le_join_name)
  store i32 35, ptr @xor_cc_le_join_cell
  %r2236 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2236 = icmp eq i32 %r2236, 20
  %m2236 = load i32, ptr @xor_cc_le_join_cell
  %mok2236 = icmp eq i32 %m2236, 547
  %ok2236 = and i1 %rok2236, %mok2236
  call void @check(i1 %ok2236, ptr @xor_cc_le_join_name)
  store i32 35, ptr @xor_cc_le_join_cell
  %r2237 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2237 = icmp eq i32 %r2237, 20
  %m2237 = load i32, ptr @xor_cc_le_join_cell
  %mok2237 = icmp eq i32 %m2237, 2147483612
  %ok2237 = and i1 %rok2237, %mok2237
  call void @check(i1 %ok2237, ptr @xor_cc_le_join_name)
  store i32 35, ptr @xor_cc_le_join_cell
  %r2238 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2238 = icmp eq i32 %r2238, 10
  %m2238 = load i32, ptr @xor_cc_le_join_cell
  %mok2238 = icmp eq i32 %m2238, -2147483614
  %ok2238 = and i1 %rok2238, %mok2238
  call void @check(i1 %ok2238, ptr @xor_cc_le_join_name)
  store i32 512, ptr @xor_cc_le_join_cell
  %r2239 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2239 = icmp eq i32 %r2239, 20
  %m2239 = load i32, ptr @xor_cc_le_join_cell
  %mok2239 = icmp eq i32 %m2239, 512
  %ok2239 = and i1 %rok2239, %mok2239
  call void @check(i1 %ok2239, ptr @xor_cc_le_join_name)
  store i32 512, ptr @xor_cc_le_join_cell
  %r2240 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2240 = icmp eq i32 %r2240, 20
  %m2240 = load i32, ptr @xor_cc_le_join_cell
  %mok2240 = icmp eq i32 %m2240, 514
  %ok2240 = and i1 %rok2240, %mok2240
  call void @check(i1 %ok2240, ptr @xor_cc_le_join_name)
  store i32 512, ptr @xor_cc_le_join_cell
  %r2241 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2241 = icmp eq i32 %r2241, 20
  %m2241 = load i32, ptr @xor_cc_le_join_cell
  %mok2241 = icmp eq i32 %m2241, 544
  %ok2241 = and i1 %rok2241, %mok2241
  call void @check(i1 %ok2241, ptr @xor_cc_le_join_name)
  store i32 512, ptr @xor_cc_le_join_cell
  %r2242 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2242 = icmp eq i32 %r2242, 10
  %m2242 = load i32, ptr @xor_cc_le_join_cell
  %mok2242 = icmp eq i32 %m2242, 0
  %ok2242 = and i1 %rok2242, %mok2242
  call void @check(i1 %ok2242, ptr @xor_cc_le_join_name)
  store i32 512, ptr @xor_cc_le_join_cell
  %r2243 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2243 = icmp eq i32 %r2243, 20
  %m2243 = load i32, ptr @xor_cc_le_join_cell
  %mok2243 = icmp eq i32 %m2243, 2147483135
  %ok2243 = and i1 %rok2243, %mok2243
  call void @check(i1 %ok2243, ptr @xor_cc_le_join_name)
  store i32 512, ptr @xor_cc_le_join_cell
  %r2244 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2244 = icmp eq i32 %r2244, 10
  %m2244 = load i32, ptr @xor_cc_le_join_cell
  %mok2244 = icmp eq i32 %m2244, -2147483135
  %ok2244 = and i1 %rok2244, %mok2244
  call void @check(i1 %ok2244, ptr @xor_cc_le_join_name)
  store i32 65536, ptr @xor_cc_le_join_cell
  %r2245 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2245 = icmp eq i32 %r2245, 20
  %m2245 = load i32, ptr @xor_cc_le_join_cell
  %mok2245 = icmp eq i32 %m2245, 65536
  %ok2245 = and i1 %rok2245, %mok2245
  call void @check(i1 %ok2245, ptr @xor_cc_le_join_name)
  store i32 65536, ptr @xor_cc_le_join_cell
  %r2246 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2246 = icmp eq i32 %r2246, 20
  %m2246 = load i32, ptr @xor_cc_le_join_cell
  %mok2246 = icmp eq i32 %m2246, 65538
  %ok2246 = and i1 %rok2246, %mok2246
  call void @check(i1 %ok2246, ptr @xor_cc_le_join_name)
  store i32 65536, ptr @xor_cc_le_join_cell
  %r2247 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2247 = icmp eq i32 %r2247, 20
  %m2247 = load i32, ptr @xor_cc_le_join_cell
  %mok2247 = icmp eq i32 %m2247, 65568
  %ok2247 = and i1 %rok2247, %mok2247
  call void @check(i1 %ok2247, ptr @xor_cc_le_join_name)
  store i32 65536, ptr @xor_cc_le_join_cell
  %r2248 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2248 = icmp eq i32 %r2248, 20
  %m2248 = load i32, ptr @xor_cc_le_join_cell
  %mok2248 = icmp eq i32 %m2248, 66048
  %ok2248 = and i1 %rok2248, %mok2248
  call void @check(i1 %ok2248, ptr @xor_cc_le_join_name)
  store i32 65536, ptr @xor_cc_le_join_cell
  %r2249 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2249 = icmp eq i32 %r2249, 20
  %m2249 = load i32, ptr @xor_cc_le_join_cell
  %mok2249 = icmp eq i32 %m2249, 2147418111
  %ok2249 = and i1 %rok2249, %mok2249
  call void @check(i1 %ok2249, ptr @xor_cc_le_join_name)
  store i32 65536, ptr @xor_cc_le_join_cell
  %r2250 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2250 = icmp eq i32 %r2250, 10
  %m2250 = load i32, ptr @xor_cc_le_join_cell
  %mok2250 = icmp eq i32 %m2250, -2147418111
  %ok2250 = and i1 %rok2250, %mok2250
  call void @check(i1 %ok2250, ptr @xor_cc_le_join_name)
  store i32 2147483647, ptr @xor_cc_le_join_cell
  %r2251 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2251 = icmp eq i32 %r2251, 20
  %m2251 = load i32, ptr @xor_cc_le_join_cell
  %mok2251 = icmp eq i32 %m2251, 2147483647
  %ok2251 = and i1 %rok2251, %mok2251
  call void @check(i1 %ok2251, ptr @xor_cc_le_join_name)
  store i32 2147483647, ptr @xor_cc_le_join_cell
  %r2252 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2252 = icmp eq i32 %r2252, 20
  %m2252 = load i32, ptr @xor_cc_le_join_cell
  %mok2252 = icmp eq i32 %m2252, 2147483645
  %ok2252 = and i1 %rok2252, %mok2252
  call void @check(i1 %ok2252, ptr @xor_cc_le_join_name)
  store i32 2147483647, ptr @xor_cc_le_join_cell
  %r2253 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2253 = icmp eq i32 %r2253, 20
  %m2253 = load i32, ptr @xor_cc_le_join_cell
  %mok2253 = icmp eq i32 %m2253, 2147483615
  %ok2253 = and i1 %rok2253, %mok2253
  call void @check(i1 %ok2253, ptr @xor_cc_le_join_name)
  store i32 2147483647, ptr @xor_cc_le_join_cell
  %r2254 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2254 = icmp eq i32 %r2254, 20
  %m2254 = load i32, ptr @xor_cc_le_join_cell
  %mok2254 = icmp eq i32 %m2254, 2147483135
  %ok2254 = and i1 %rok2254, %mok2254
  call void @check(i1 %ok2254, ptr @xor_cc_le_join_name)
  store i32 2147483647, ptr @xor_cc_le_join_cell
  %r2255 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2255 = icmp eq i32 %r2255, 10
  %m2255 = load i32, ptr @xor_cc_le_join_cell
  %mok2255 = icmp eq i32 %m2255, 0
  %ok2255 = and i1 %rok2255, %mok2255
  call void @check(i1 %ok2255, ptr @xor_cc_le_join_name)
  store i32 2147483647, ptr @xor_cc_le_join_cell
  %r2256 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2256 = icmp eq i32 %r2256, 10
  %m2256 = load i32, ptr @xor_cc_le_join_cell
  %mok2256 = icmp eq i32 %m2256, -2
  %ok2256 = and i1 %rok2256, %mok2256
  call void @check(i1 %ok2256, ptr @xor_cc_le_join_name)
  store i32 -2147483648, ptr @xor_cc_le_join_cell
  %r2257 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2257 = icmp eq i32 %r2257, 10
  %m2257 = load i32, ptr @xor_cc_le_join_cell
  %mok2257 = icmp eq i32 %m2257, -2147483648
  %ok2257 = and i1 %rok2257, %mok2257
  call void @check(i1 %ok2257, ptr @xor_cc_le_join_name)
  store i32 -2147483648, ptr @xor_cc_le_join_cell
  %r2258 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2258 = icmp eq i32 %r2258, 10
  %m2258 = load i32, ptr @xor_cc_le_join_cell
  %mok2258 = icmp eq i32 %m2258, -2147483646
  %ok2258 = and i1 %rok2258, %mok2258
  call void @check(i1 %ok2258, ptr @xor_cc_le_join_name)
  store i32 -2147483648, ptr @xor_cc_le_join_cell
  %r2259 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2259 = icmp eq i32 %r2259, 10
  %m2259 = load i32, ptr @xor_cc_le_join_cell
  %mok2259 = icmp eq i32 %m2259, -2147483616
  %ok2259 = and i1 %rok2259, %mok2259
  call void @check(i1 %ok2259, ptr @xor_cc_le_join_name)
  store i32 -2147483648, ptr @xor_cc_le_join_cell
  %r2260 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2260 = icmp eq i32 %r2260, 10
  %m2260 = load i32, ptr @xor_cc_le_join_cell
  %mok2260 = icmp eq i32 %m2260, -2147483136
  %ok2260 = and i1 %rok2260, %mok2260
  call void @check(i1 %ok2260, ptr @xor_cc_le_join_name)
  store i32 -2147483648, ptr @xor_cc_le_join_cell
  %r2261 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2261 = icmp eq i32 %r2261, 10
  %m2261 = load i32, ptr @xor_cc_le_join_cell
  %mok2261 = icmp eq i32 %m2261, -1
  %ok2261 = and i1 %rok2261, %mok2261
  call void @check(i1 %ok2261, ptr @xor_cc_le_join_name)
  store i32 -2147483648, ptr @xor_cc_le_join_cell
  %r2262 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2262 = icmp eq i32 %r2262, 20
  %m2262 = load i32, ptr @xor_cc_le_join_cell
  %mok2262 = icmp eq i32 %m2262, 1
  %ok2262 = and i1 %rok2262, %mok2262
  call void @check(i1 %ok2262, ptr @xor_cc_le_join_name)
  store i32 -2147483647, ptr @xor_cc_le_join_cell
  %r2263 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2263 = icmp eq i32 %r2263, 10
  %m2263 = load i32, ptr @xor_cc_le_join_cell
  %mok2263 = icmp eq i32 %m2263, -2147483647
  %ok2263 = and i1 %rok2263, %mok2263
  call void @check(i1 %ok2263, ptr @xor_cc_le_join_name)
  store i32 -2147483647, ptr @xor_cc_le_join_cell
  %r2264 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2264 = icmp eq i32 %r2264, 10
  %m2264 = load i32, ptr @xor_cc_le_join_cell
  %mok2264 = icmp eq i32 %m2264, -2147483645
  %ok2264 = and i1 %rok2264, %mok2264
  call void @check(i1 %ok2264, ptr @xor_cc_le_join_name)
  store i32 -2147483647, ptr @xor_cc_le_join_cell
  %r2265 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2265 = icmp eq i32 %r2265, 10
  %m2265 = load i32, ptr @xor_cc_le_join_cell
  %mok2265 = icmp eq i32 %m2265, -2147483615
  %ok2265 = and i1 %rok2265, %mok2265
  call void @check(i1 %ok2265, ptr @xor_cc_le_join_name)
  store i32 -2147483647, ptr @xor_cc_le_join_cell
  %r2266 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2266 = icmp eq i32 %r2266, 10
  %m2266 = load i32, ptr @xor_cc_le_join_cell
  %mok2266 = icmp eq i32 %m2266, -2147483135
  %ok2266 = and i1 %rok2266, %mok2266
  call void @check(i1 %ok2266, ptr @xor_cc_le_join_name)
  store i32 -2147483647, ptr @xor_cc_le_join_cell
  %r2267 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2267 = icmp eq i32 %r2267, 10
  %m2267 = load i32, ptr @xor_cc_le_join_cell
  %mok2267 = icmp eq i32 %m2267, -2
  %ok2267 = and i1 %rok2267, %mok2267
  call void @check(i1 %ok2267, ptr @xor_cc_le_join_name)
  store i32 -2147483647, ptr @xor_cc_le_join_cell
  %r2268 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2268 = icmp eq i32 %r2268, 10
  %m2268 = load i32, ptr @xor_cc_le_join_cell
  %mok2268 = icmp eq i32 %m2268, 0
  %ok2268 = and i1 %rok2268, %mok2268
  call void @check(i1 %ok2268, ptr @xor_cc_le_join_name)
  store i32 -1, ptr @xor_cc_le_join_cell
  %r2269 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 0, i1 false)
  %rok2269 = icmp eq i32 %r2269, 10
  %m2269 = load i32, ptr @xor_cc_le_join_cell
  %mok2269 = icmp eq i32 %m2269, -1
  %ok2269 = and i1 %rok2269, %mok2269
  call void @check(i1 %ok2269, ptr @xor_cc_le_join_name)
  store i32 -1, ptr @xor_cc_le_join_cell
  %r2270 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2, i1 true)
  %rok2270 = icmp eq i32 %r2270, 10
  %m2270 = load i32, ptr @xor_cc_le_join_cell
  %mok2270 = icmp eq i32 %m2270, -3
  %ok2270 = and i1 %rok2270, %mok2270
  call void @check(i1 %ok2270, ptr @xor_cc_le_join_name)
  store i32 -1, ptr @xor_cc_le_join_cell
  %r2271 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 32, i1 false)
  %rok2271 = icmp eq i32 %r2271, 10
  %m2271 = load i32, ptr @xor_cc_le_join_cell
  %mok2271 = icmp eq i32 %m2271, -33
  %ok2271 = and i1 %rok2271, %mok2271
  call void @check(i1 %ok2271, ptr @xor_cc_le_join_name)
  store i32 -1, ptr @xor_cc_le_join_cell
  %r2272 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 512, i1 true)
  %rok2272 = icmp eq i32 %r2272, 10
  %m2272 = load i32, ptr @xor_cc_le_join_cell
  %mok2272 = icmp eq i32 %m2272, -513
  %ok2272 = and i1 %rok2272, %mok2272
  call void @check(i1 %ok2272, ptr @xor_cc_le_join_name)
  store i32 -1, ptr @xor_cc_le_join_cell
  %r2273 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 2147483647, i1 false)
  %rok2273 = icmp eq i32 %r2273, 10
  %m2273 = load i32, ptr @xor_cc_le_join_cell
  %mok2273 = icmp eq i32 %m2273, -2147483648
  %ok2273 = and i1 %rok2273, %mok2273
  call void @check(i1 %ok2273, ptr @xor_cc_le_join_name)
  store i32 -1, ptr @xor_cc_le_join_cell
  %r2274 = call i32 @xor_cc_le_join(ptr @xor_cc_le_join_cell, i32 -2147483647, i1 true)
  %rok2274 = icmp eq i32 %r2274, 20
  %m2274 = load i32, ptr @xor_cc_le_join_cell
  %mok2274 = icmp eq i32 %m2274, 2147483646
  %ok2274 = and i1 %rok2274, %mok2274
  call void @check(i1 %ok2274, ptr @xor_cc_le_join_name)
  store i64 0, ptr @bts_rm_call_cell
  %r2275 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2275 = icmp eq i32 %r2275, 20
  %m2275 = load i64, ptr @bts_rm_call_cell
  %mok2275 = icmp eq i64 %m2275, 1
  %ok2275 = and i1 %rok2275, %mok2275
  call void @check(i1 %ok2275, ptr @bts_rm_call_name)
  store i64 0, ptr @bts_rm_call_cell
  %r2276 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2276 = icmp eq i32 %r2276, 20
  %m2276 = load i64, ptr @bts_rm_call_cell
  %mok2276 = icmp eq i64 %m2276, 4
  %ok2276 = and i1 %rok2276, %mok2276
  call void @check(i1 %ok2276, ptr @bts_rm_call_name)
  store i64 0, ptr @bts_rm_call_cell
  %r2277 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2277 = icmp eq i32 %r2277, 20
  %m2277 = load i64, ptr @bts_rm_call_cell
  %mok2277 = icmp eq i64 %m2277, 4294967296
  %ok2277 = and i1 %rok2277, %mok2277
  call void @check(i1 %ok2277, ptr @bts_rm_call_name)
  store i64 0, ptr @bts_rm_call_cell
  %r2278 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2278 = icmp eq i32 %r2278, 20
  %m2278 = load i64, ptr @bts_rm_call_cell
  %mok2278 = icmp eq i64 %m2278, 1
  %ok2278 = and i1 %rok2278, %mok2278
  call void @check(i1 %ok2278, ptr @bts_rm_call_name)
  store i64 0, ptr @bts_rm_call_cell
  %r2279 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2279 = icmp eq i32 %r2279, 20
  %m2279 = load i64, ptr @bts_rm_call_cell
  %mok2279 = icmp eq i64 %m2279, -9223372036854775808
  %ok2279 = and i1 %rok2279, %mok2279
  call void @check(i1 %ok2279, ptr @bts_rm_call_name)
  store i64 0, ptr @bts_rm_call_cell
  %r2280 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2280 = icmp eq i32 %r2280, 20
  %m2280 = load i64, ptr @bts_rm_call_cell
  %mok2280 = icmp eq i64 %m2280, 2
  %ok2280 = and i1 %rok2280, %mok2280
  call void @check(i1 %ok2280, ptr @bts_rm_call_name)
  store i64 1, ptr @bts_rm_call_cell
  %r2281 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2281 = icmp eq i32 %r2281, 10
  %m2281 = load i64, ptr @bts_rm_call_cell
  %mok2281 = icmp eq i64 %m2281, 1
  %ok2281 = and i1 %rok2281, %mok2281
  call void @check(i1 %ok2281, ptr @bts_rm_call_name)
  store i64 1, ptr @bts_rm_call_cell
  %r2282 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2282 = icmp eq i32 %r2282, 20
  %m2282 = load i64, ptr @bts_rm_call_cell
  %mok2282 = icmp eq i64 %m2282, 5
  %ok2282 = and i1 %rok2282, %mok2282
  call void @check(i1 %ok2282, ptr @bts_rm_call_name)
  store i64 1, ptr @bts_rm_call_cell
  %r2283 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2283 = icmp eq i32 %r2283, 20
  %m2283 = load i64, ptr @bts_rm_call_cell
  %mok2283 = icmp eq i64 %m2283, 4294967297
  %ok2283 = and i1 %rok2283, %mok2283
  call void @check(i1 %ok2283, ptr @bts_rm_call_name)
  store i64 1, ptr @bts_rm_call_cell
  %r2284 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2284 = icmp eq i32 %r2284, 10
  %m2284 = load i64, ptr @bts_rm_call_cell
  %mok2284 = icmp eq i64 %m2284, 1
  %ok2284 = and i1 %rok2284, %mok2284
  call void @check(i1 %ok2284, ptr @bts_rm_call_name)
  store i64 1, ptr @bts_rm_call_cell
  %r2285 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2285 = icmp eq i32 %r2285, 20
  %m2285 = load i64, ptr @bts_rm_call_cell
  %mok2285 = icmp eq i64 %m2285, -9223372036854775807
  %ok2285 = and i1 %rok2285, %mok2285
  call void @check(i1 %ok2285, ptr @bts_rm_call_name)
  store i64 1, ptr @bts_rm_call_cell
  %r2286 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2286 = icmp eq i32 %r2286, 20
  %m2286 = load i64, ptr @bts_rm_call_cell
  %mok2286 = icmp eq i64 %m2286, 3
  %ok2286 = and i1 %rok2286, %mok2286
  call void @check(i1 %ok2286, ptr @bts_rm_call_name)
  store i64 2, ptr @bts_rm_call_cell
  %r2287 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2287 = icmp eq i32 %r2287, 20
  %m2287 = load i64, ptr @bts_rm_call_cell
  %mok2287 = icmp eq i64 %m2287, 3
  %ok2287 = and i1 %rok2287, %mok2287
  call void @check(i1 %ok2287, ptr @bts_rm_call_name)
  store i64 2, ptr @bts_rm_call_cell
  %r2288 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2288 = icmp eq i32 %r2288, 20
  %m2288 = load i64, ptr @bts_rm_call_cell
  %mok2288 = icmp eq i64 %m2288, 6
  %ok2288 = and i1 %rok2288, %mok2288
  call void @check(i1 %ok2288, ptr @bts_rm_call_name)
  store i64 2, ptr @bts_rm_call_cell
  %r2289 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2289 = icmp eq i32 %r2289, 20
  %m2289 = load i64, ptr @bts_rm_call_cell
  %mok2289 = icmp eq i64 %m2289, 4294967298
  %ok2289 = and i1 %rok2289, %mok2289
  call void @check(i1 %ok2289, ptr @bts_rm_call_name)
  store i64 2, ptr @bts_rm_call_cell
  %r2290 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2290 = icmp eq i32 %r2290, 20
  %m2290 = load i64, ptr @bts_rm_call_cell
  %mok2290 = icmp eq i64 %m2290, 3
  %ok2290 = and i1 %rok2290, %mok2290
  call void @check(i1 %ok2290, ptr @bts_rm_call_name)
  store i64 2, ptr @bts_rm_call_cell
  %r2291 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2291 = icmp eq i32 %r2291, 20
  %m2291 = load i64, ptr @bts_rm_call_cell
  %mok2291 = icmp eq i64 %m2291, -9223372036854775806
  %ok2291 = and i1 %rok2291, %mok2291
  call void @check(i1 %ok2291, ptr @bts_rm_call_name)
  store i64 2, ptr @bts_rm_call_cell
  %r2292 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2292 = icmp eq i32 %r2292, 10
  %m2292 = load i64, ptr @bts_rm_call_cell
  %mok2292 = icmp eq i64 %m2292, 2
  %ok2292 = and i1 %rok2292, %mok2292
  call void @check(i1 %ok2292, ptr @bts_rm_call_name)
  store i64 5, ptr @bts_rm_call_cell
  %r2293 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2293 = icmp eq i32 %r2293, 10
  %m2293 = load i64, ptr @bts_rm_call_cell
  %mok2293 = icmp eq i64 %m2293, 5
  %ok2293 = and i1 %rok2293, %mok2293
  call void @check(i1 %ok2293, ptr @bts_rm_call_name)
  store i64 5, ptr @bts_rm_call_cell
  %r2294 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2294 = icmp eq i32 %r2294, 10
  %m2294 = load i64, ptr @bts_rm_call_cell
  %mok2294 = icmp eq i64 %m2294, 5
  %ok2294 = and i1 %rok2294, %mok2294
  call void @check(i1 %ok2294, ptr @bts_rm_call_name)
  store i64 5, ptr @bts_rm_call_cell
  %r2295 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2295 = icmp eq i32 %r2295, 20
  %m2295 = load i64, ptr @bts_rm_call_cell
  %mok2295 = icmp eq i64 %m2295, 4294967301
  %ok2295 = and i1 %rok2295, %mok2295
  call void @check(i1 %ok2295, ptr @bts_rm_call_name)
  store i64 5, ptr @bts_rm_call_cell
  %r2296 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2296 = icmp eq i32 %r2296, 10
  %m2296 = load i64, ptr @bts_rm_call_cell
  %mok2296 = icmp eq i64 %m2296, 5
  %ok2296 = and i1 %rok2296, %mok2296
  call void @check(i1 %ok2296, ptr @bts_rm_call_name)
  store i64 5, ptr @bts_rm_call_cell
  %r2297 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2297 = icmp eq i32 %r2297, 20
  %m2297 = load i64, ptr @bts_rm_call_cell
  %mok2297 = icmp eq i64 %m2297, -9223372036854775803
  %ok2297 = and i1 %rok2297, %mok2297
  call void @check(i1 %ok2297, ptr @bts_rm_call_name)
  store i64 5, ptr @bts_rm_call_cell
  %r2298 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2298 = icmp eq i32 %r2298, 20
  %m2298 = load i64, ptr @bts_rm_call_cell
  %mok2298 = icmp eq i64 %m2298, 7
  %ok2298 = and i1 %rok2298, %mok2298
  call void @check(i1 %ok2298, ptr @bts_rm_call_name)
  store i64 32, ptr @bts_rm_call_cell
  %r2299 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2299 = icmp eq i32 %r2299, 20
  %m2299 = load i64, ptr @bts_rm_call_cell
  %mok2299 = icmp eq i64 %m2299, 33
  %ok2299 = and i1 %rok2299, %mok2299
  call void @check(i1 %ok2299, ptr @bts_rm_call_name)
  store i64 32, ptr @bts_rm_call_cell
  %r2300 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2300 = icmp eq i32 %r2300, 20
  %m2300 = load i64, ptr @bts_rm_call_cell
  %mok2300 = icmp eq i64 %m2300, 36
  %ok2300 = and i1 %rok2300, %mok2300
  call void @check(i1 %ok2300, ptr @bts_rm_call_name)
  store i64 32, ptr @bts_rm_call_cell
  %r2301 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2301 = icmp eq i32 %r2301, 20
  %m2301 = load i64, ptr @bts_rm_call_cell
  %mok2301 = icmp eq i64 %m2301, 4294967328
  %ok2301 = and i1 %rok2301, %mok2301
  call void @check(i1 %ok2301, ptr @bts_rm_call_name)
  store i64 32, ptr @bts_rm_call_cell
  %r2302 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2302 = icmp eq i32 %r2302, 20
  %m2302 = load i64, ptr @bts_rm_call_cell
  %mok2302 = icmp eq i64 %m2302, 33
  %ok2302 = and i1 %rok2302, %mok2302
  call void @check(i1 %ok2302, ptr @bts_rm_call_name)
  store i64 32, ptr @bts_rm_call_cell
  %r2303 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2303 = icmp eq i32 %r2303, 20
  %m2303 = load i64, ptr @bts_rm_call_cell
  %mok2303 = icmp eq i64 %m2303, -9223372036854775776
  %ok2303 = and i1 %rok2303, %mok2303
  call void @check(i1 %ok2303, ptr @bts_rm_call_name)
  store i64 32, ptr @bts_rm_call_cell
  %r2304 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2304 = icmp eq i32 %r2304, 20
  %m2304 = load i64, ptr @bts_rm_call_cell
  %mok2304 = icmp eq i64 %m2304, 34
  %ok2304 = and i1 %rok2304, %mok2304
  call void @check(i1 %ok2304, ptr @bts_rm_call_name)
  store i64 35, ptr @bts_rm_call_cell
  %r2305 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2305 = icmp eq i32 %r2305, 10
  %m2305 = load i64, ptr @bts_rm_call_cell
  %mok2305 = icmp eq i64 %m2305, 35
  %ok2305 = and i1 %rok2305, %mok2305
  call void @check(i1 %ok2305, ptr @bts_rm_call_name)
  store i64 35, ptr @bts_rm_call_cell
  %r2306 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2306 = icmp eq i32 %r2306, 20
  %m2306 = load i64, ptr @bts_rm_call_cell
  %mok2306 = icmp eq i64 %m2306, 39
  %ok2306 = and i1 %rok2306, %mok2306
  call void @check(i1 %ok2306, ptr @bts_rm_call_name)
  store i64 35, ptr @bts_rm_call_cell
  %r2307 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2307 = icmp eq i32 %r2307, 20
  %m2307 = load i64, ptr @bts_rm_call_cell
  %mok2307 = icmp eq i64 %m2307, 4294967331
  %ok2307 = and i1 %rok2307, %mok2307
  call void @check(i1 %ok2307, ptr @bts_rm_call_name)
  store i64 35, ptr @bts_rm_call_cell
  %r2308 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2308 = icmp eq i32 %r2308, 10
  %m2308 = load i64, ptr @bts_rm_call_cell
  %mok2308 = icmp eq i64 %m2308, 35
  %ok2308 = and i1 %rok2308, %mok2308
  call void @check(i1 %ok2308, ptr @bts_rm_call_name)
  store i64 35, ptr @bts_rm_call_cell
  %r2309 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2309 = icmp eq i32 %r2309, 20
  %m2309 = load i64, ptr @bts_rm_call_cell
  %mok2309 = icmp eq i64 %m2309, -9223372036854775773
  %ok2309 = and i1 %rok2309, %mok2309
  call void @check(i1 %ok2309, ptr @bts_rm_call_name)
  store i64 35, ptr @bts_rm_call_cell
  %r2310 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2310 = icmp eq i32 %r2310, 10
  %m2310 = load i64, ptr @bts_rm_call_cell
  %mok2310 = icmp eq i64 %m2310, 35
  %ok2310 = and i1 %rok2310, %mok2310
  call void @check(i1 %ok2310, ptr @bts_rm_call_name)
  store i64 512, ptr @bts_rm_call_cell
  %r2311 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2311 = icmp eq i32 %r2311, 20
  %m2311 = load i64, ptr @bts_rm_call_cell
  %mok2311 = icmp eq i64 %m2311, 513
  %ok2311 = and i1 %rok2311, %mok2311
  call void @check(i1 %ok2311, ptr @bts_rm_call_name)
  store i64 512, ptr @bts_rm_call_cell
  %r2312 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2312 = icmp eq i32 %r2312, 20
  %m2312 = load i64, ptr @bts_rm_call_cell
  %mok2312 = icmp eq i64 %m2312, 516
  %ok2312 = and i1 %rok2312, %mok2312
  call void @check(i1 %ok2312, ptr @bts_rm_call_name)
  store i64 512, ptr @bts_rm_call_cell
  %r2313 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2313 = icmp eq i32 %r2313, 20
  %m2313 = load i64, ptr @bts_rm_call_cell
  %mok2313 = icmp eq i64 %m2313, 4294967808
  %ok2313 = and i1 %rok2313, %mok2313
  call void @check(i1 %ok2313, ptr @bts_rm_call_name)
  store i64 512, ptr @bts_rm_call_cell
  %r2314 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2314 = icmp eq i32 %r2314, 20
  %m2314 = load i64, ptr @bts_rm_call_cell
  %mok2314 = icmp eq i64 %m2314, 513
  %ok2314 = and i1 %rok2314, %mok2314
  call void @check(i1 %ok2314, ptr @bts_rm_call_name)
  store i64 512, ptr @bts_rm_call_cell
  %r2315 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2315 = icmp eq i32 %r2315, 20
  %m2315 = load i64, ptr @bts_rm_call_cell
  %mok2315 = icmp eq i64 %m2315, -9223372036854775296
  %ok2315 = and i1 %rok2315, %mok2315
  call void @check(i1 %ok2315, ptr @bts_rm_call_name)
  store i64 512, ptr @bts_rm_call_cell
  %r2316 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2316 = icmp eq i32 %r2316, 20
  %m2316 = load i64, ptr @bts_rm_call_cell
  %mok2316 = icmp eq i64 %m2316, 514
  %ok2316 = and i1 %rok2316, %mok2316
  call void @check(i1 %ok2316, ptr @bts_rm_call_name)
  store i64 4294967296, ptr @bts_rm_call_cell
  %r2317 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2317 = icmp eq i32 %r2317, 20
  %m2317 = load i64, ptr @bts_rm_call_cell
  %mok2317 = icmp eq i64 %m2317, 4294967297
  %ok2317 = and i1 %rok2317, %mok2317
  call void @check(i1 %ok2317, ptr @bts_rm_call_name)
  store i64 4294967296, ptr @bts_rm_call_cell
  %r2318 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2318 = icmp eq i32 %r2318, 20
  %m2318 = load i64, ptr @bts_rm_call_cell
  %mok2318 = icmp eq i64 %m2318, 4294967300
  %ok2318 = and i1 %rok2318, %mok2318
  call void @check(i1 %ok2318, ptr @bts_rm_call_name)
  store i64 4294967296, ptr @bts_rm_call_cell
  %r2319 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2319 = icmp eq i32 %r2319, 10
  %m2319 = load i64, ptr @bts_rm_call_cell
  %mok2319 = icmp eq i64 %m2319, 4294967296
  %ok2319 = and i1 %rok2319, %mok2319
  call void @check(i1 %ok2319, ptr @bts_rm_call_name)
  store i64 4294967296, ptr @bts_rm_call_cell
  %r2320 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2320 = icmp eq i32 %r2320, 20
  %m2320 = load i64, ptr @bts_rm_call_cell
  %mok2320 = icmp eq i64 %m2320, 4294967297
  %ok2320 = and i1 %rok2320, %mok2320
  call void @check(i1 %ok2320, ptr @bts_rm_call_name)
  store i64 4294967296, ptr @bts_rm_call_cell
  %r2321 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2321 = icmp eq i32 %r2321, 20
  %m2321 = load i64, ptr @bts_rm_call_cell
  %mok2321 = icmp eq i64 %m2321, -9223372032559808512
  %ok2321 = and i1 %rok2321, %mok2321
  call void @check(i1 %ok2321, ptr @bts_rm_call_name)
  store i64 4294967296, ptr @bts_rm_call_cell
  %r2322 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2322 = icmp eq i32 %r2322, 20
  %m2322 = load i64, ptr @bts_rm_call_cell
  %mok2322 = icmp eq i64 %m2322, 4294967298
  %ok2322 = and i1 %rok2322, %mok2322
  call void @check(i1 %ok2322, ptr @bts_rm_call_name)
  store i64 9223372036854775807, ptr @bts_rm_call_cell
  %r2323 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2323 = icmp eq i32 %r2323, 10
  %m2323 = load i64, ptr @bts_rm_call_cell
  %mok2323 = icmp eq i64 %m2323, 9223372036854775807
  %ok2323 = and i1 %rok2323, %mok2323
  call void @check(i1 %ok2323, ptr @bts_rm_call_name)
  store i64 9223372036854775807, ptr @bts_rm_call_cell
  %r2324 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2324 = icmp eq i32 %r2324, 10
  %m2324 = load i64, ptr @bts_rm_call_cell
  %mok2324 = icmp eq i64 %m2324, 9223372036854775807
  %ok2324 = and i1 %rok2324, %mok2324
  call void @check(i1 %ok2324, ptr @bts_rm_call_name)
  store i64 9223372036854775807, ptr @bts_rm_call_cell
  %r2325 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2325 = icmp eq i32 %r2325, 10
  %m2325 = load i64, ptr @bts_rm_call_cell
  %mok2325 = icmp eq i64 %m2325, 9223372036854775807
  %ok2325 = and i1 %rok2325, %mok2325
  call void @check(i1 %ok2325, ptr @bts_rm_call_name)
  store i64 9223372036854775807, ptr @bts_rm_call_cell
  %r2326 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2326 = icmp eq i32 %r2326, 10
  %m2326 = load i64, ptr @bts_rm_call_cell
  %mok2326 = icmp eq i64 %m2326, 9223372036854775807
  %ok2326 = and i1 %rok2326, %mok2326
  call void @check(i1 %ok2326, ptr @bts_rm_call_name)
  store i64 9223372036854775807, ptr @bts_rm_call_cell
  %r2327 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2327 = icmp eq i32 %r2327, 20
  %m2327 = load i64, ptr @bts_rm_call_cell
  %mok2327 = icmp eq i64 %m2327, -1
  %ok2327 = and i1 %rok2327, %mok2327
  call void @check(i1 %ok2327, ptr @bts_rm_call_name)
  store i64 9223372036854775807, ptr @bts_rm_call_cell
  %r2328 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2328 = icmp eq i32 %r2328, 10
  %m2328 = load i64, ptr @bts_rm_call_cell
  %mok2328 = icmp eq i64 %m2328, 9223372036854775807
  %ok2328 = and i1 %rok2328, %mok2328
  call void @check(i1 %ok2328, ptr @bts_rm_call_name)
  store i64 -9223372036854775808, ptr @bts_rm_call_cell
  %r2329 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2329 = icmp eq i32 %r2329, 20
  %m2329 = load i64, ptr @bts_rm_call_cell
  %mok2329 = icmp eq i64 %m2329, -9223372036854775807
  %ok2329 = and i1 %rok2329, %mok2329
  call void @check(i1 %ok2329, ptr @bts_rm_call_name)
  store i64 -9223372036854775808, ptr @bts_rm_call_cell
  %r2330 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2330 = icmp eq i32 %r2330, 20
  %m2330 = load i64, ptr @bts_rm_call_cell
  %mok2330 = icmp eq i64 %m2330, -9223372036854775804
  %ok2330 = and i1 %rok2330, %mok2330
  call void @check(i1 %ok2330, ptr @bts_rm_call_name)
  store i64 -9223372036854775808, ptr @bts_rm_call_cell
  %r2331 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2331 = icmp eq i32 %r2331, 20
  %m2331 = load i64, ptr @bts_rm_call_cell
  %mok2331 = icmp eq i64 %m2331, -9223372032559808512
  %ok2331 = and i1 %rok2331, %mok2331
  call void @check(i1 %ok2331, ptr @bts_rm_call_name)
  store i64 -9223372036854775808, ptr @bts_rm_call_cell
  %r2332 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2332 = icmp eq i32 %r2332, 20
  %m2332 = load i64, ptr @bts_rm_call_cell
  %mok2332 = icmp eq i64 %m2332, -9223372036854775807
  %ok2332 = and i1 %rok2332, %mok2332
  call void @check(i1 %ok2332, ptr @bts_rm_call_name)
  store i64 -9223372036854775808, ptr @bts_rm_call_cell
  %r2333 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2333 = icmp eq i32 %r2333, 10
  %m2333 = load i64, ptr @bts_rm_call_cell
  %mok2333 = icmp eq i64 %m2333, -9223372036854775808
  %ok2333 = and i1 %rok2333, %mok2333
  call void @check(i1 %ok2333, ptr @bts_rm_call_name)
  store i64 -9223372036854775808, ptr @bts_rm_call_cell
  %r2334 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2334 = icmp eq i32 %r2334, 20
  %m2334 = load i64, ptr @bts_rm_call_cell
  %mok2334 = icmp eq i64 %m2334, -9223372036854775806
  %ok2334 = and i1 %rok2334, %mok2334
  call void @check(i1 %ok2334, ptr @bts_rm_call_name)
  store i64 -9223372036854775807, ptr @bts_rm_call_cell
  %r2335 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2335 = icmp eq i32 %r2335, 10
  %m2335 = load i64, ptr @bts_rm_call_cell
  %mok2335 = icmp eq i64 %m2335, -9223372036854775807
  %ok2335 = and i1 %rok2335, %mok2335
  call void @check(i1 %ok2335, ptr @bts_rm_call_name)
  store i64 -9223372036854775807, ptr @bts_rm_call_cell
  %r2336 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2336 = icmp eq i32 %r2336, 20
  %m2336 = load i64, ptr @bts_rm_call_cell
  %mok2336 = icmp eq i64 %m2336, -9223372036854775803
  %ok2336 = and i1 %rok2336, %mok2336
  call void @check(i1 %ok2336, ptr @bts_rm_call_name)
  store i64 -9223372036854775807, ptr @bts_rm_call_cell
  %r2337 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2337 = icmp eq i32 %r2337, 20
  %m2337 = load i64, ptr @bts_rm_call_cell
  %mok2337 = icmp eq i64 %m2337, -9223372032559808511
  %ok2337 = and i1 %rok2337, %mok2337
  call void @check(i1 %ok2337, ptr @bts_rm_call_name)
  store i64 -9223372036854775807, ptr @bts_rm_call_cell
  %r2338 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2338 = icmp eq i32 %r2338, 10
  %m2338 = load i64, ptr @bts_rm_call_cell
  %mok2338 = icmp eq i64 %m2338, -9223372036854775807
  %ok2338 = and i1 %rok2338, %mok2338
  call void @check(i1 %ok2338, ptr @bts_rm_call_name)
  store i64 -9223372036854775807, ptr @bts_rm_call_cell
  %r2339 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2339 = icmp eq i32 %r2339, 10
  %m2339 = load i64, ptr @bts_rm_call_cell
  %mok2339 = icmp eq i64 %m2339, -9223372036854775807
  %ok2339 = and i1 %rok2339, %mok2339
  call void @check(i1 %ok2339, ptr @bts_rm_call_name)
  store i64 -9223372036854775807, ptr @bts_rm_call_cell
  %r2340 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2340 = icmp eq i32 %r2340, 20
  %m2340 = load i64, ptr @bts_rm_call_cell
  %mok2340 = icmp eq i64 %m2340, -9223372036854775805
  %ok2340 = and i1 %rok2340, %mok2340
  call void @check(i1 %ok2340, ptr @bts_rm_call_name)
  store i64 -1, ptr @bts_rm_call_cell
  %r2341 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 0, i1 false)
  %rok2341 = icmp eq i32 %r2341, 10
  %m2341 = load i64, ptr @bts_rm_call_cell
  %mok2341 = icmp eq i64 %m2341, -1
  %ok2341 = and i1 %rok2341, %mok2341
  call void @check(i1 %ok2341, ptr @bts_rm_call_name)
  store i64 -1, ptr @bts_rm_call_cell
  %r2342 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 2, i1 true)
  %rok2342 = icmp eq i32 %r2342, 10
  %m2342 = load i64, ptr @bts_rm_call_cell
  %mok2342 = icmp eq i64 %m2342, -1
  %ok2342 = and i1 %rok2342, %mok2342
  call void @check(i1 %ok2342, ptr @bts_rm_call_name)
  store i64 -1, ptr @bts_rm_call_cell
  %r2343 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 32, i1 false)
  %rok2343 = icmp eq i32 %r2343, 10
  %m2343 = load i64, ptr @bts_rm_call_cell
  %mok2343 = icmp eq i64 %m2343, -1
  %ok2343 = and i1 %rok2343, %mok2343
  call void @check(i1 %ok2343, ptr @bts_rm_call_name)
  store i64 -1, ptr @bts_rm_call_cell
  %r2344 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 512, i1 true)
  %rok2344 = icmp eq i32 %r2344, 10
  %m2344 = load i64, ptr @bts_rm_call_cell
  %mok2344 = icmp eq i64 %m2344, -1
  %ok2344 = and i1 %rok2344, %mok2344
  call void @check(i1 %ok2344, ptr @bts_rm_call_name)
  store i64 -1, ptr @bts_rm_call_cell
  %r2345 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 9223372036854775807, i1 false)
  %rok2345 = icmp eq i32 %r2345, 10
  %m2345 = load i64, ptr @bts_rm_call_cell
  %mok2345 = icmp eq i64 %m2345, -1
  %ok2345 = and i1 %rok2345, %mok2345
  call void @check(i1 %ok2345, ptr @bts_rm_call_name)
  store i64 -1, ptr @bts_rm_call_cell
  %r2346 = call i32 @bts_rm_call(ptr @bts_rm_call_cell, i64 -9223372036854775807, i1 true)
  %rok2346 = icmp eq i32 %r2346, 10
  %m2346 = load i64, ptr @bts_rm_call_cell
  %mok2346 = icmp eq i64 %m2346, -1
  %ok2346 = and i1 %rok2346, %mok2346
  call void @check(i1 %ok2346, ptr @bts_rm_call_name)
  store i64 0, ptr @bts_rm_join_cell
  %r2347 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2347 = icmp eq i32 %r2347, 20
  %m2347 = load i64, ptr @bts_rm_join_cell
  %mok2347 = icmp eq i64 %m2347, 1
  %ok2347 = and i1 %rok2347, %mok2347
  call void @check(i1 %ok2347, ptr @bts_rm_join_name)
  store i64 0, ptr @bts_rm_join_cell
  %r2348 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2348 = icmp eq i32 %r2348, 20
  %m2348 = load i64, ptr @bts_rm_join_cell
  %mok2348 = icmp eq i64 %m2348, 4
  %ok2348 = and i1 %rok2348, %mok2348
  call void @check(i1 %ok2348, ptr @bts_rm_join_name)
  store i64 0, ptr @bts_rm_join_cell
  %r2349 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2349 = icmp eq i32 %r2349, 20
  %m2349 = load i64, ptr @bts_rm_join_cell
  %mok2349 = icmp eq i64 %m2349, 4294967296
  %ok2349 = and i1 %rok2349, %mok2349
  call void @check(i1 %ok2349, ptr @bts_rm_join_name)
  store i64 0, ptr @bts_rm_join_cell
  %r2350 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2350 = icmp eq i32 %r2350, 20
  %m2350 = load i64, ptr @bts_rm_join_cell
  %mok2350 = icmp eq i64 %m2350, 1
  %ok2350 = and i1 %rok2350, %mok2350
  call void @check(i1 %ok2350, ptr @bts_rm_join_name)
  store i64 0, ptr @bts_rm_join_cell
  %r2351 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2351 = icmp eq i32 %r2351, 20
  %m2351 = load i64, ptr @bts_rm_join_cell
  %mok2351 = icmp eq i64 %m2351, -9223372036854775808
  %ok2351 = and i1 %rok2351, %mok2351
  call void @check(i1 %ok2351, ptr @bts_rm_join_name)
  store i64 0, ptr @bts_rm_join_cell
  %r2352 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2352 = icmp eq i32 %r2352, 20
  %m2352 = load i64, ptr @bts_rm_join_cell
  %mok2352 = icmp eq i64 %m2352, 2
  %ok2352 = and i1 %rok2352, %mok2352
  call void @check(i1 %ok2352, ptr @bts_rm_join_name)
  store i64 1, ptr @bts_rm_join_cell
  %r2353 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2353 = icmp eq i32 %r2353, 10
  %m2353 = load i64, ptr @bts_rm_join_cell
  %mok2353 = icmp eq i64 %m2353, 1
  %ok2353 = and i1 %rok2353, %mok2353
  call void @check(i1 %ok2353, ptr @bts_rm_join_name)
  store i64 1, ptr @bts_rm_join_cell
  %r2354 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2354 = icmp eq i32 %r2354, 20
  %m2354 = load i64, ptr @bts_rm_join_cell
  %mok2354 = icmp eq i64 %m2354, 5
  %ok2354 = and i1 %rok2354, %mok2354
  call void @check(i1 %ok2354, ptr @bts_rm_join_name)
  store i64 1, ptr @bts_rm_join_cell
  %r2355 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2355 = icmp eq i32 %r2355, 20
  %m2355 = load i64, ptr @bts_rm_join_cell
  %mok2355 = icmp eq i64 %m2355, 4294967297
  %ok2355 = and i1 %rok2355, %mok2355
  call void @check(i1 %ok2355, ptr @bts_rm_join_name)
  store i64 1, ptr @bts_rm_join_cell
  %r2356 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2356 = icmp eq i32 %r2356, 10
  %m2356 = load i64, ptr @bts_rm_join_cell
  %mok2356 = icmp eq i64 %m2356, 1
  %ok2356 = and i1 %rok2356, %mok2356
  call void @check(i1 %ok2356, ptr @bts_rm_join_name)
  store i64 1, ptr @bts_rm_join_cell
  %r2357 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2357 = icmp eq i32 %r2357, 20
  %m2357 = load i64, ptr @bts_rm_join_cell
  %mok2357 = icmp eq i64 %m2357, -9223372036854775807
  %ok2357 = and i1 %rok2357, %mok2357
  call void @check(i1 %ok2357, ptr @bts_rm_join_name)
  store i64 1, ptr @bts_rm_join_cell
  %r2358 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2358 = icmp eq i32 %r2358, 20
  %m2358 = load i64, ptr @bts_rm_join_cell
  %mok2358 = icmp eq i64 %m2358, 3
  %ok2358 = and i1 %rok2358, %mok2358
  call void @check(i1 %ok2358, ptr @bts_rm_join_name)
  store i64 2, ptr @bts_rm_join_cell
  %r2359 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2359 = icmp eq i32 %r2359, 20
  %m2359 = load i64, ptr @bts_rm_join_cell
  %mok2359 = icmp eq i64 %m2359, 3
  %ok2359 = and i1 %rok2359, %mok2359
  call void @check(i1 %ok2359, ptr @bts_rm_join_name)
  store i64 2, ptr @bts_rm_join_cell
  %r2360 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2360 = icmp eq i32 %r2360, 20
  %m2360 = load i64, ptr @bts_rm_join_cell
  %mok2360 = icmp eq i64 %m2360, 6
  %ok2360 = and i1 %rok2360, %mok2360
  call void @check(i1 %ok2360, ptr @bts_rm_join_name)
  store i64 2, ptr @bts_rm_join_cell
  %r2361 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2361 = icmp eq i32 %r2361, 20
  %m2361 = load i64, ptr @bts_rm_join_cell
  %mok2361 = icmp eq i64 %m2361, 4294967298
  %ok2361 = and i1 %rok2361, %mok2361
  call void @check(i1 %ok2361, ptr @bts_rm_join_name)
  store i64 2, ptr @bts_rm_join_cell
  %r2362 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2362 = icmp eq i32 %r2362, 20
  %m2362 = load i64, ptr @bts_rm_join_cell
  %mok2362 = icmp eq i64 %m2362, 3
  %ok2362 = and i1 %rok2362, %mok2362
  call void @check(i1 %ok2362, ptr @bts_rm_join_name)
  store i64 2, ptr @bts_rm_join_cell
  %r2363 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2363 = icmp eq i32 %r2363, 20
  %m2363 = load i64, ptr @bts_rm_join_cell
  %mok2363 = icmp eq i64 %m2363, -9223372036854775806
  %ok2363 = and i1 %rok2363, %mok2363
  call void @check(i1 %ok2363, ptr @bts_rm_join_name)
  store i64 2, ptr @bts_rm_join_cell
  %r2364 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2364 = icmp eq i32 %r2364, 10
  %m2364 = load i64, ptr @bts_rm_join_cell
  %mok2364 = icmp eq i64 %m2364, 2
  %ok2364 = and i1 %rok2364, %mok2364
  call void @check(i1 %ok2364, ptr @bts_rm_join_name)
  store i64 5, ptr @bts_rm_join_cell
  %r2365 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2365 = icmp eq i32 %r2365, 10
  %m2365 = load i64, ptr @bts_rm_join_cell
  %mok2365 = icmp eq i64 %m2365, 5
  %ok2365 = and i1 %rok2365, %mok2365
  call void @check(i1 %ok2365, ptr @bts_rm_join_name)
  store i64 5, ptr @bts_rm_join_cell
  %r2366 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2366 = icmp eq i32 %r2366, 10
  %m2366 = load i64, ptr @bts_rm_join_cell
  %mok2366 = icmp eq i64 %m2366, 5
  %ok2366 = and i1 %rok2366, %mok2366
  call void @check(i1 %ok2366, ptr @bts_rm_join_name)
  store i64 5, ptr @bts_rm_join_cell
  %r2367 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2367 = icmp eq i32 %r2367, 20
  %m2367 = load i64, ptr @bts_rm_join_cell
  %mok2367 = icmp eq i64 %m2367, 4294967301
  %ok2367 = and i1 %rok2367, %mok2367
  call void @check(i1 %ok2367, ptr @bts_rm_join_name)
  store i64 5, ptr @bts_rm_join_cell
  %r2368 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2368 = icmp eq i32 %r2368, 10
  %m2368 = load i64, ptr @bts_rm_join_cell
  %mok2368 = icmp eq i64 %m2368, 5
  %ok2368 = and i1 %rok2368, %mok2368
  call void @check(i1 %ok2368, ptr @bts_rm_join_name)
  store i64 5, ptr @bts_rm_join_cell
  %r2369 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2369 = icmp eq i32 %r2369, 20
  %m2369 = load i64, ptr @bts_rm_join_cell
  %mok2369 = icmp eq i64 %m2369, -9223372036854775803
  %ok2369 = and i1 %rok2369, %mok2369
  call void @check(i1 %ok2369, ptr @bts_rm_join_name)
  store i64 5, ptr @bts_rm_join_cell
  %r2370 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2370 = icmp eq i32 %r2370, 20
  %m2370 = load i64, ptr @bts_rm_join_cell
  %mok2370 = icmp eq i64 %m2370, 7
  %ok2370 = and i1 %rok2370, %mok2370
  call void @check(i1 %ok2370, ptr @bts_rm_join_name)
  store i64 32, ptr @bts_rm_join_cell
  %r2371 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2371 = icmp eq i32 %r2371, 20
  %m2371 = load i64, ptr @bts_rm_join_cell
  %mok2371 = icmp eq i64 %m2371, 33
  %ok2371 = and i1 %rok2371, %mok2371
  call void @check(i1 %ok2371, ptr @bts_rm_join_name)
  store i64 32, ptr @bts_rm_join_cell
  %r2372 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2372 = icmp eq i32 %r2372, 20
  %m2372 = load i64, ptr @bts_rm_join_cell
  %mok2372 = icmp eq i64 %m2372, 36
  %ok2372 = and i1 %rok2372, %mok2372
  call void @check(i1 %ok2372, ptr @bts_rm_join_name)
  store i64 32, ptr @bts_rm_join_cell
  %r2373 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2373 = icmp eq i32 %r2373, 20
  %m2373 = load i64, ptr @bts_rm_join_cell
  %mok2373 = icmp eq i64 %m2373, 4294967328
  %ok2373 = and i1 %rok2373, %mok2373
  call void @check(i1 %ok2373, ptr @bts_rm_join_name)
  store i64 32, ptr @bts_rm_join_cell
  %r2374 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2374 = icmp eq i32 %r2374, 20
  %m2374 = load i64, ptr @bts_rm_join_cell
  %mok2374 = icmp eq i64 %m2374, 33
  %ok2374 = and i1 %rok2374, %mok2374
  call void @check(i1 %ok2374, ptr @bts_rm_join_name)
  store i64 32, ptr @bts_rm_join_cell
  %r2375 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2375 = icmp eq i32 %r2375, 20
  %m2375 = load i64, ptr @bts_rm_join_cell
  %mok2375 = icmp eq i64 %m2375, -9223372036854775776
  %ok2375 = and i1 %rok2375, %mok2375
  call void @check(i1 %ok2375, ptr @bts_rm_join_name)
  store i64 32, ptr @bts_rm_join_cell
  %r2376 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2376 = icmp eq i32 %r2376, 20
  %m2376 = load i64, ptr @bts_rm_join_cell
  %mok2376 = icmp eq i64 %m2376, 34
  %ok2376 = and i1 %rok2376, %mok2376
  call void @check(i1 %ok2376, ptr @bts_rm_join_name)
  store i64 35, ptr @bts_rm_join_cell
  %r2377 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2377 = icmp eq i32 %r2377, 10
  %m2377 = load i64, ptr @bts_rm_join_cell
  %mok2377 = icmp eq i64 %m2377, 35
  %ok2377 = and i1 %rok2377, %mok2377
  call void @check(i1 %ok2377, ptr @bts_rm_join_name)
  store i64 35, ptr @bts_rm_join_cell
  %r2378 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2378 = icmp eq i32 %r2378, 20
  %m2378 = load i64, ptr @bts_rm_join_cell
  %mok2378 = icmp eq i64 %m2378, 39
  %ok2378 = and i1 %rok2378, %mok2378
  call void @check(i1 %ok2378, ptr @bts_rm_join_name)
  store i64 35, ptr @bts_rm_join_cell
  %r2379 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2379 = icmp eq i32 %r2379, 20
  %m2379 = load i64, ptr @bts_rm_join_cell
  %mok2379 = icmp eq i64 %m2379, 4294967331
  %ok2379 = and i1 %rok2379, %mok2379
  call void @check(i1 %ok2379, ptr @bts_rm_join_name)
  store i64 35, ptr @bts_rm_join_cell
  %r2380 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2380 = icmp eq i32 %r2380, 10
  %m2380 = load i64, ptr @bts_rm_join_cell
  %mok2380 = icmp eq i64 %m2380, 35
  %ok2380 = and i1 %rok2380, %mok2380
  call void @check(i1 %ok2380, ptr @bts_rm_join_name)
  store i64 35, ptr @bts_rm_join_cell
  %r2381 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2381 = icmp eq i32 %r2381, 20
  %m2381 = load i64, ptr @bts_rm_join_cell
  %mok2381 = icmp eq i64 %m2381, -9223372036854775773
  %ok2381 = and i1 %rok2381, %mok2381
  call void @check(i1 %ok2381, ptr @bts_rm_join_name)
  store i64 35, ptr @bts_rm_join_cell
  %r2382 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2382 = icmp eq i32 %r2382, 10
  %m2382 = load i64, ptr @bts_rm_join_cell
  %mok2382 = icmp eq i64 %m2382, 35
  %ok2382 = and i1 %rok2382, %mok2382
  call void @check(i1 %ok2382, ptr @bts_rm_join_name)
  store i64 512, ptr @bts_rm_join_cell
  %r2383 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2383 = icmp eq i32 %r2383, 20
  %m2383 = load i64, ptr @bts_rm_join_cell
  %mok2383 = icmp eq i64 %m2383, 513
  %ok2383 = and i1 %rok2383, %mok2383
  call void @check(i1 %ok2383, ptr @bts_rm_join_name)
  store i64 512, ptr @bts_rm_join_cell
  %r2384 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2384 = icmp eq i32 %r2384, 20
  %m2384 = load i64, ptr @bts_rm_join_cell
  %mok2384 = icmp eq i64 %m2384, 516
  %ok2384 = and i1 %rok2384, %mok2384
  call void @check(i1 %ok2384, ptr @bts_rm_join_name)
  store i64 512, ptr @bts_rm_join_cell
  %r2385 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2385 = icmp eq i32 %r2385, 20
  %m2385 = load i64, ptr @bts_rm_join_cell
  %mok2385 = icmp eq i64 %m2385, 4294967808
  %ok2385 = and i1 %rok2385, %mok2385
  call void @check(i1 %ok2385, ptr @bts_rm_join_name)
  store i64 512, ptr @bts_rm_join_cell
  %r2386 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2386 = icmp eq i32 %r2386, 20
  %m2386 = load i64, ptr @bts_rm_join_cell
  %mok2386 = icmp eq i64 %m2386, 513
  %ok2386 = and i1 %rok2386, %mok2386
  call void @check(i1 %ok2386, ptr @bts_rm_join_name)
  store i64 512, ptr @bts_rm_join_cell
  %r2387 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2387 = icmp eq i32 %r2387, 20
  %m2387 = load i64, ptr @bts_rm_join_cell
  %mok2387 = icmp eq i64 %m2387, -9223372036854775296
  %ok2387 = and i1 %rok2387, %mok2387
  call void @check(i1 %ok2387, ptr @bts_rm_join_name)
  store i64 512, ptr @bts_rm_join_cell
  %r2388 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2388 = icmp eq i32 %r2388, 20
  %m2388 = load i64, ptr @bts_rm_join_cell
  %mok2388 = icmp eq i64 %m2388, 514
  %ok2388 = and i1 %rok2388, %mok2388
  call void @check(i1 %ok2388, ptr @bts_rm_join_name)
  store i64 4294967296, ptr @bts_rm_join_cell
  %r2389 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2389 = icmp eq i32 %r2389, 20
  %m2389 = load i64, ptr @bts_rm_join_cell
  %mok2389 = icmp eq i64 %m2389, 4294967297
  %ok2389 = and i1 %rok2389, %mok2389
  call void @check(i1 %ok2389, ptr @bts_rm_join_name)
  store i64 4294967296, ptr @bts_rm_join_cell
  %r2390 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2390 = icmp eq i32 %r2390, 20
  %m2390 = load i64, ptr @bts_rm_join_cell
  %mok2390 = icmp eq i64 %m2390, 4294967300
  %ok2390 = and i1 %rok2390, %mok2390
  call void @check(i1 %ok2390, ptr @bts_rm_join_name)
  store i64 4294967296, ptr @bts_rm_join_cell
  %r2391 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2391 = icmp eq i32 %r2391, 10
  %m2391 = load i64, ptr @bts_rm_join_cell
  %mok2391 = icmp eq i64 %m2391, 4294967296
  %ok2391 = and i1 %rok2391, %mok2391
  call void @check(i1 %ok2391, ptr @bts_rm_join_name)
  store i64 4294967296, ptr @bts_rm_join_cell
  %r2392 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2392 = icmp eq i32 %r2392, 20
  %m2392 = load i64, ptr @bts_rm_join_cell
  %mok2392 = icmp eq i64 %m2392, 4294967297
  %ok2392 = and i1 %rok2392, %mok2392
  call void @check(i1 %ok2392, ptr @bts_rm_join_name)
  store i64 4294967296, ptr @bts_rm_join_cell
  %r2393 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2393 = icmp eq i32 %r2393, 20
  %m2393 = load i64, ptr @bts_rm_join_cell
  %mok2393 = icmp eq i64 %m2393, -9223372032559808512
  %ok2393 = and i1 %rok2393, %mok2393
  call void @check(i1 %ok2393, ptr @bts_rm_join_name)
  store i64 4294967296, ptr @bts_rm_join_cell
  %r2394 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2394 = icmp eq i32 %r2394, 20
  %m2394 = load i64, ptr @bts_rm_join_cell
  %mok2394 = icmp eq i64 %m2394, 4294967298
  %ok2394 = and i1 %rok2394, %mok2394
  call void @check(i1 %ok2394, ptr @bts_rm_join_name)
  store i64 9223372036854775807, ptr @bts_rm_join_cell
  %r2395 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2395 = icmp eq i32 %r2395, 10
  %m2395 = load i64, ptr @bts_rm_join_cell
  %mok2395 = icmp eq i64 %m2395, 9223372036854775807
  %ok2395 = and i1 %rok2395, %mok2395
  call void @check(i1 %ok2395, ptr @bts_rm_join_name)
  store i64 9223372036854775807, ptr @bts_rm_join_cell
  %r2396 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2396 = icmp eq i32 %r2396, 10
  %m2396 = load i64, ptr @bts_rm_join_cell
  %mok2396 = icmp eq i64 %m2396, 9223372036854775807
  %ok2396 = and i1 %rok2396, %mok2396
  call void @check(i1 %ok2396, ptr @bts_rm_join_name)
  store i64 9223372036854775807, ptr @bts_rm_join_cell
  %r2397 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2397 = icmp eq i32 %r2397, 10
  %m2397 = load i64, ptr @bts_rm_join_cell
  %mok2397 = icmp eq i64 %m2397, 9223372036854775807
  %ok2397 = and i1 %rok2397, %mok2397
  call void @check(i1 %ok2397, ptr @bts_rm_join_name)
  store i64 9223372036854775807, ptr @bts_rm_join_cell
  %r2398 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2398 = icmp eq i32 %r2398, 10
  %m2398 = load i64, ptr @bts_rm_join_cell
  %mok2398 = icmp eq i64 %m2398, 9223372036854775807
  %ok2398 = and i1 %rok2398, %mok2398
  call void @check(i1 %ok2398, ptr @bts_rm_join_name)
  store i64 9223372036854775807, ptr @bts_rm_join_cell
  %r2399 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2399 = icmp eq i32 %r2399, 20
  %m2399 = load i64, ptr @bts_rm_join_cell
  %mok2399 = icmp eq i64 %m2399, -1
  %ok2399 = and i1 %rok2399, %mok2399
  call void @check(i1 %ok2399, ptr @bts_rm_join_name)
  store i64 9223372036854775807, ptr @bts_rm_join_cell
  %r2400 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2400 = icmp eq i32 %r2400, 10
  %m2400 = load i64, ptr @bts_rm_join_cell
  %mok2400 = icmp eq i64 %m2400, 9223372036854775807
  %ok2400 = and i1 %rok2400, %mok2400
  call void @check(i1 %ok2400, ptr @bts_rm_join_name)
  store i64 -9223372036854775808, ptr @bts_rm_join_cell
  %r2401 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2401 = icmp eq i32 %r2401, 20
  %m2401 = load i64, ptr @bts_rm_join_cell
  %mok2401 = icmp eq i64 %m2401, -9223372036854775807
  %ok2401 = and i1 %rok2401, %mok2401
  call void @check(i1 %ok2401, ptr @bts_rm_join_name)
  store i64 -9223372036854775808, ptr @bts_rm_join_cell
  %r2402 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2402 = icmp eq i32 %r2402, 20
  %m2402 = load i64, ptr @bts_rm_join_cell
  %mok2402 = icmp eq i64 %m2402, -9223372036854775804
  %ok2402 = and i1 %rok2402, %mok2402
  call void @check(i1 %ok2402, ptr @bts_rm_join_name)
  store i64 -9223372036854775808, ptr @bts_rm_join_cell
  %r2403 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2403 = icmp eq i32 %r2403, 20
  %m2403 = load i64, ptr @bts_rm_join_cell
  %mok2403 = icmp eq i64 %m2403, -9223372032559808512
  %ok2403 = and i1 %rok2403, %mok2403
  call void @check(i1 %ok2403, ptr @bts_rm_join_name)
  store i64 -9223372036854775808, ptr @bts_rm_join_cell
  %r2404 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2404 = icmp eq i32 %r2404, 20
  %m2404 = load i64, ptr @bts_rm_join_cell
  %mok2404 = icmp eq i64 %m2404, -9223372036854775807
  %ok2404 = and i1 %rok2404, %mok2404
  call void @check(i1 %ok2404, ptr @bts_rm_join_name)
  store i64 -9223372036854775808, ptr @bts_rm_join_cell
  %r2405 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2405 = icmp eq i32 %r2405, 10
  %m2405 = load i64, ptr @bts_rm_join_cell
  %mok2405 = icmp eq i64 %m2405, -9223372036854775808
  %ok2405 = and i1 %rok2405, %mok2405
  call void @check(i1 %ok2405, ptr @bts_rm_join_name)
  store i64 -9223372036854775808, ptr @bts_rm_join_cell
  %r2406 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2406 = icmp eq i32 %r2406, 20
  %m2406 = load i64, ptr @bts_rm_join_cell
  %mok2406 = icmp eq i64 %m2406, -9223372036854775806
  %ok2406 = and i1 %rok2406, %mok2406
  call void @check(i1 %ok2406, ptr @bts_rm_join_name)
  store i64 -9223372036854775807, ptr @bts_rm_join_cell
  %r2407 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2407 = icmp eq i32 %r2407, 10
  %m2407 = load i64, ptr @bts_rm_join_cell
  %mok2407 = icmp eq i64 %m2407, -9223372036854775807
  %ok2407 = and i1 %rok2407, %mok2407
  call void @check(i1 %ok2407, ptr @bts_rm_join_name)
  store i64 -9223372036854775807, ptr @bts_rm_join_cell
  %r2408 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2408 = icmp eq i32 %r2408, 20
  %m2408 = load i64, ptr @bts_rm_join_cell
  %mok2408 = icmp eq i64 %m2408, -9223372036854775803
  %ok2408 = and i1 %rok2408, %mok2408
  call void @check(i1 %ok2408, ptr @bts_rm_join_name)
  store i64 -9223372036854775807, ptr @bts_rm_join_cell
  %r2409 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2409 = icmp eq i32 %r2409, 20
  %m2409 = load i64, ptr @bts_rm_join_cell
  %mok2409 = icmp eq i64 %m2409, -9223372032559808511
  %ok2409 = and i1 %rok2409, %mok2409
  call void @check(i1 %ok2409, ptr @bts_rm_join_name)
  store i64 -9223372036854775807, ptr @bts_rm_join_cell
  %r2410 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2410 = icmp eq i32 %r2410, 10
  %m2410 = load i64, ptr @bts_rm_join_cell
  %mok2410 = icmp eq i64 %m2410, -9223372036854775807
  %ok2410 = and i1 %rok2410, %mok2410
  call void @check(i1 %ok2410, ptr @bts_rm_join_name)
  store i64 -9223372036854775807, ptr @bts_rm_join_cell
  %r2411 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2411 = icmp eq i32 %r2411, 10
  %m2411 = load i64, ptr @bts_rm_join_cell
  %mok2411 = icmp eq i64 %m2411, -9223372036854775807
  %ok2411 = and i1 %rok2411, %mok2411
  call void @check(i1 %ok2411, ptr @bts_rm_join_name)
  store i64 -9223372036854775807, ptr @bts_rm_join_cell
  %r2412 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2412 = icmp eq i32 %r2412, 20
  %m2412 = load i64, ptr @bts_rm_join_cell
  %mok2412 = icmp eq i64 %m2412, -9223372036854775805
  %ok2412 = and i1 %rok2412, %mok2412
  call void @check(i1 %ok2412, ptr @bts_rm_join_name)
  store i64 -1, ptr @bts_rm_join_cell
  %r2413 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 0, i1 false)
  %rok2413 = icmp eq i32 %r2413, 10
  %m2413 = load i64, ptr @bts_rm_join_cell
  %mok2413 = icmp eq i64 %m2413, -1
  %ok2413 = and i1 %rok2413, %mok2413
  call void @check(i1 %ok2413, ptr @bts_rm_join_name)
  store i64 -1, ptr @bts_rm_join_cell
  %r2414 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 2, i1 true)
  %rok2414 = icmp eq i32 %r2414, 10
  %m2414 = load i64, ptr @bts_rm_join_cell
  %mok2414 = icmp eq i64 %m2414, -1
  %ok2414 = and i1 %rok2414, %mok2414
  call void @check(i1 %ok2414, ptr @bts_rm_join_name)
  store i64 -1, ptr @bts_rm_join_cell
  %r2415 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 32, i1 false)
  %rok2415 = icmp eq i32 %r2415, 10
  %m2415 = load i64, ptr @bts_rm_join_cell
  %mok2415 = icmp eq i64 %m2415, -1
  %ok2415 = and i1 %rok2415, %mok2415
  call void @check(i1 %ok2415, ptr @bts_rm_join_name)
  store i64 -1, ptr @bts_rm_join_cell
  %r2416 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 512, i1 true)
  %rok2416 = icmp eq i32 %r2416, 10
  %m2416 = load i64, ptr @bts_rm_join_cell
  %mok2416 = icmp eq i64 %m2416, -1
  %ok2416 = and i1 %rok2416, %mok2416
  call void @check(i1 %ok2416, ptr @bts_rm_join_name)
  store i64 -1, ptr @bts_rm_join_cell
  %r2417 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 9223372036854775807, i1 false)
  %rok2417 = icmp eq i32 %r2417, 10
  %m2417 = load i64, ptr @bts_rm_join_cell
  %mok2417 = icmp eq i64 %m2417, -1
  %ok2417 = and i1 %rok2417, %mok2417
  call void @check(i1 %ok2417, ptr @bts_rm_join_name)
  store i64 -1, ptr @bts_rm_join_cell
  %r2418 = call i32 @bts_rm_join(ptr @bts_rm_join_cell, i64 -9223372036854775807, i1 true)
  %rok2418 = icmp eq i32 %r2418, 10
  %m2418 = load i64, ptr @bts_rm_join_cell
  %mok2418 = icmp eq i64 %m2418, -1
  %ok2418 = and i1 %rok2418, %mok2418
  call void @check(i1 %ok2418, ptr @bts_rm_join_name)
  store i64 0, ptr @bts_rm_twice_cell
  %r2419 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2419 = icmp eq i32 %r2419, 20
  %m2419 = load i64, ptr @bts_rm_twice_cell
  %mok2419 = icmp eq i64 %m2419, 1
  %ok2419 = and i1 %rok2419, %mok2419
  call void @check(i1 %ok2419, ptr @bts_rm_twice_name)
  store i64 0, ptr @bts_rm_twice_cell
  %r2420 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2420 = icmp eq i32 %r2420, 20
  %m2420 = load i64, ptr @bts_rm_twice_cell
  %mok2420 = icmp eq i64 %m2420, 4
  %ok2420 = and i1 %rok2420, %mok2420
  call void @check(i1 %ok2420, ptr @bts_rm_twice_name)
  store i64 0, ptr @bts_rm_twice_cell
  %r2421 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2421 = icmp eq i32 %r2421, 20
  %m2421 = load i64, ptr @bts_rm_twice_cell
  %mok2421 = icmp eq i64 %m2421, 4294967296
  %ok2421 = and i1 %rok2421, %mok2421
  call void @check(i1 %ok2421, ptr @bts_rm_twice_name)
  store i64 0, ptr @bts_rm_twice_cell
  %r2422 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2422 = icmp eq i32 %r2422, 20
  %m2422 = load i64, ptr @bts_rm_twice_cell
  %mok2422 = icmp eq i64 %m2422, 1
  %ok2422 = and i1 %rok2422, %mok2422
  call void @check(i1 %ok2422, ptr @bts_rm_twice_name)
  store i64 0, ptr @bts_rm_twice_cell
  %r2423 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2423 = icmp eq i32 %r2423, 20
  %m2423 = load i64, ptr @bts_rm_twice_cell
  %mok2423 = icmp eq i64 %m2423, -9223372036854775808
  %ok2423 = and i1 %rok2423, %mok2423
  call void @check(i1 %ok2423, ptr @bts_rm_twice_name)
  store i64 0, ptr @bts_rm_twice_cell
  %r2424 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2424 = icmp eq i32 %r2424, 20
  %m2424 = load i64, ptr @bts_rm_twice_cell
  %mok2424 = icmp eq i64 %m2424, 2
  %ok2424 = and i1 %rok2424, %mok2424
  call void @check(i1 %ok2424, ptr @bts_rm_twice_name)
  store i64 1, ptr @bts_rm_twice_cell
  %r2425 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2425 = icmp eq i32 %r2425, 10
  %m2425 = load i64, ptr @bts_rm_twice_cell
  %mok2425 = icmp eq i64 %m2425, 1
  %ok2425 = and i1 %rok2425, %mok2425
  call void @check(i1 %ok2425, ptr @bts_rm_twice_name)
  store i64 1, ptr @bts_rm_twice_cell
  %r2426 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2426 = icmp eq i32 %r2426, 20
  %m2426 = load i64, ptr @bts_rm_twice_cell
  %mok2426 = icmp eq i64 %m2426, 5
  %ok2426 = and i1 %rok2426, %mok2426
  call void @check(i1 %ok2426, ptr @bts_rm_twice_name)
  store i64 1, ptr @bts_rm_twice_cell
  %r2427 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2427 = icmp eq i32 %r2427, 20
  %m2427 = load i64, ptr @bts_rm_twice_cell
  %mok2427 = icmp eq i64 %m2427, 4294967297
  %ok2427 = and i1 %rok2427, %mok2427
  call void @check(i1 %ok2427, ptr @bts_rm_twice_name)
  store i64 1, ptr @bts_rm_twice_cell
  %r2428 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2428 = icmp eq i32 %r2428, 10
  %m2428 = load i64, ptr @bts_rm_twice_cell
  %mok2428 = icmp eq i64 %m2428, 1
  %ok2428 = and i1 %rok2428, %mok2428
  call void @check(i1 %ok2428, ptr @bts_rm_twice_name)
  store i64 1, ptr @bts_rm_twice_cell
  %r2429 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2429 = icmp eq i32 %r2429, 20
  %m2429 = load i64, ptr @bts_rm_twice_cell
  %mok2429 = icmp eq i64 %m2429, -9223372036854775807
  %ok2429 = and i1 %rok2429, %mok2429
  call void @check(i1 %ok2429, ptr @bts_rm_twice_name)
  store i64 1, ptr @bts_rm_twice_cell
  %r2430 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2430 = icmp eq i32 %r2430, 20
  %m2430 = load i64, ptr @bts_rm_twice_cell
  %mok2430 = icmp eq i64 %m2430, 3
  %ok2430 = and i1 %rok2430, %mok2430
  call void @check(i1 %ok2430, ptr @bts_rm_twice_name)
  store i64 2, ptr @bts_rm_twice_cell
  %r2431 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2431 = icmp eq i32 %r2431, 20
  %m2431 = load i64, ptr @bts_rm_twice_cell
  %mok2431 = icmp eq i64 %m2431, 3
  %ok2431 = and i1 %rok2431, %mok2431
  call void @check(i1 %ok2431, ptr @bts_rm_twice_name)
  store i64 2, ptr @bts_rm_twice_cell
  %r2432 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2432 = icmp eq i32 %r2432, 20
  %m2432 = load i64, ptr @bts_rm_twice_cell
  %mok2432 = icmp eq i64 %m2432, 6
  %ok2432 = and i1 %rok2432, %mok2432
  call void @check(i1 %ok2432, ptr @bts_rm_twice_name)
  store i64 2, ptr @bts_rm_twice_cell
  %r2433 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2433 = icmp eq i32 %r2433, 20
  %m2433 = load i64, ptr @bts_rm_twice_cell
  %mok2433 = icmp eq i64 %m2433, 4294967298
  %ok2433 = and i1 %rok2433, %mok2433
  call void @check(i1 %ok2433, ptr @bts_rm_twice_name)
  store i64 2, ptr @bts_rm_twice_cell
  %r2434 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2434 = icmp eq i32 %r2434, 20
  %m2434 = load i64, ptr @bts_rm_twice_cell
  %mok2434 = icmp eq i64 %m2434, 3
  %ok2434 = and i1 %rok2434, %mok2434
  call void @check(i1 %ok2434, ptr @bts_rm_twice_name)
  store i64 2, ptr @bts_rm_twice_cell
  %r2435 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2435 = icmp eq i32 %r2435, 20
  %m2435 = load i64, ptr @bts_rm_twice_cell
  %mok2435 = icmp eq i64 %m2435, -9223372036854775806
  %ok2435 = and i1 %rok2435, %mok2435
  call void @check(i1 %ok2435, ptr @bts_rm_twice_name)
  store i64 2, ptr @bts_rm_twice_cell
  %r2436 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2436 = icmp eq i32 %r2436, 10
  %m2436 = load i64, ptr @bts_rm_twice_cell
  %mok2436 = icmp eq i64 %m2436, 2
  %ok2436 = and i1 %rok2436, %mok2436
  call void @check(i1 %ok2436, ptr @bts_rm_twice_name)
  store i64 5, ptr @bts_rm_twice_cell
  %r2437 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2437 = icmp eq i32 %r2437, 10
  %m2437 = load i64, ptr @bts_rm_twice_cell
  %mok2437 = icmp eq i64 %m2437, 5
  %ok2437 = and i1 %rok2437, %mok2437
  call void @check(i1 %ok2437, ptr @bts_rm_twice_name)
  store i64 5, ptr @bts_rm_twice_cell
  %r2438 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2438 = icmp eq i32 %r2438, 10
  %m2438 = load i64, ptr @bts_rm_twice_cell
  %mok2438 = icmp eq i64 %m2438, 5
  %ok2438 = and i1 %rok2438, %mok2438
  call void @check(i1 %ok2438, ptr @bts_rm_twice_name)
  store i64 5, ptr @bts_rm_twice_cell
  %r2439 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2439 = icmp eq i32 %r2439, 20
  %m2439 = load i64, ptr @bts_rm_twice_cell
  %mok2439 = icmp eq i64 %m2439, 4294967301
  %ok2439 = and i1 %rok2439, %mok2439
  call void @check(i1 %ok2439, ptr @bts_rm_twice_name)
  store i64 5, ptr @bts_rm_twice_cell
  %r2440 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2440 = icmp eq i32 %r2440, 10
  %m2440 = load i64, ptr @bts_rm_twice_cell
  %mok2440 = icmp eq i64 %m2440, 5
  %ok2440 = and i1 %rok2440, %mok2440
  call void @check(i1 %ok2440, ptr @bts_rm_twice_name)
  store i64 5, ptr @bts_rm_twice_cell
  %r2441 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2441 = icmp eq i32 %r2441, 20
  %m2441 = load i64, ptr @bts_rm_twice_cell
  %mok2441 = icmp eq i64 %m2441, -9223372036854775803
  %ok2441 = and i1 %rok2441, %mok2441
  call void @check(i1 %ok2441, ptr @bts_rm_twice_name)
  store i64 5, ptr @bts_rm_twice_cell
  %r2442 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2442 = icmp eq i32 %r2442, 20
  %m2442 = load i64, ptr @bts_rm_twice_cell
  %mok2442 = icmp eq i64 %m2442, 7
  %ok2442 = and i1 %rok2442, %mok2442
  call void @check(i1 %ok2442, ptr @bts_rm_twice_name)
  store i64 32, ptr @bts_rm_twice_cell
  %r2443 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2443 = icmp eq i32 %r2443, 20
  %m2443 = load i64, ptr @bts_rm_twice_cell
  %mok2443 = icmp eq i64 %m2443, 33
  %ok2443 = and i1 %rok2443, %mok2443
  call void @check(i1 %ok2443, ptr @bts_rm_twice_name)
  store i64 32, ptr @bts_rm_twice_cell
  %r2444 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2444 = icmp eq i32 %r2444, 20
  %m2444 = load i64, ptr @bts_rm_twice_cell
  %mok2444 = icmp eq i64 %m2444, 36
  %ok2444 = and i1 %rok2444, %mok2444
  call void @check(i1 %ok2444, ptr @bts_rm_twice_name)
  store i64 32, ptr @bts_rm_twice_cell
  %r2445 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2445 = icmp eq i32 %r2445, 20
  %m2445 = load i64, ptr @bts_rm_twice_cell
  %mok2445 = icmp eq i64 %m2445, 4294967328
  %ok2445 = and i1 %rok2445, %mok2445
  call void @check(i1 %ok2445, ptr @bts_rm_twice_name)
  store i64 32, ptr @bts_rm_twice_cell
  %r2446 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2446 = icmp eq i32 %r2446, 20
  %m2446 = load i64, ptr @bts_rm_twice_cell
  %mok2446 = icmp eq i64 %m2446, 33
  %ok2446 = and i1 %rok2446, %mok2446
  call void @check(i1 %ok2446, ptr @bts_rm_twice_name)
  store i64 32, ptr @bts_rm_twice_cell
  %r2447 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2447 = icmp eq i32 %r2447, 20
  %m2447 = load i64, ptr @bts_rm_twice_cell
  %mok2447 = icmp eq i64 %m2447, -9223372036854775776
  %ok2447 = and i1 %rok2447, %mok2447
  call void @check(i1 %ok2447, ptr @bts_rm_twice_name)
  store i64 32, ptr @bts_rm_twice_cell
  %r2448 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2448 = icmp eq i32 %r2448, 20
  %m2448 = load i64, ptr @bts_rm_twice_cell
  %mok2448 = icmp eq i64 %m2448, 34
  %ok2448 = and i1 %rok2448, %mok2448
  call void @check(i1 %ok2448, ptr @bts_rm_twice_name)
  store i64 35, ptr @bts_rm_twice_cell
  %r2449 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2449 = icmp eq i32 %r2449, 10
  %m2449 = load i64, ptr @bts_rm_twice_cell
  %mok2449 = icmp eq i64 %m2449, 35
  %ok2449 = and i1 %rok2449, %mok2449
  call void @check(i1 %ok2449, ptr @bts_rm_twice_name)
  store i64 35, ptr @bts_rm_twice_cell
  %r2450 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2450 = icmp eq i32 %r2450, 20
  %m2450 = load i64, ptr @bts_rm_twice_cell
  %mok2450 = icmp eq i64 %m2450, 39
  %ok2450 = and i1 %rok2450, %mok2450
  call void @check(i1 %ok2450, ptr @bts_rm_twice_name)
  store i64 35, ptr @bts_rm_twice_cell
  %r2451 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2451 = icmp eq i32 %r2451, 20
  %m2451 = load i64, ptr @bts_rm_twice_cell
  %mok2451 = icmp eq i64 %m2451, 4294967331
  %ok2451 = and i1 %rok2451, %mok2451
  call void @check(i1 %ok2451, ptr @bts_rm_twice_name)
  store i64 35, ptr @bts_rm_twice_cell
  %r2452 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2452 = icmp eq i32 %r2452, 10
  %m2452 = load i64, ptr @bts_rm_twice_cell
  %mok2452 = icmp eq i64 %m2452, 35
  %ok2452 = and i1 %rok2452, %mok2452
  call void @check(i1 %ok2452, ptr @bts_rm_twice_name)
  store i64 35, ptr @bts_rm_twice_cell
  %r2453 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2453 = icmp eq i32 %r2453, 20
  %m2453 = load i64, ptr @bts_rm_twice_cell
  %mok2453 = icmp eq i64 %m2453, -9223372036854775773
  %ok2453 = and i1 %rok2453, %mok2453
  call void @check(i1 %ok2453, ptr @bts_rm_twice_name)
  store i64 35, ptr @bts_rm_twice_cell
  %r2454 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2454 = icmp eq i32 %r2454, 10
  %m2454 = load i64, ptr @bts_rm_twice_cell
  %mok2454 = icmp eq i64 %m2454, 35
  %ok2454 = and i1 %rok2454, %mok2454
  call void @check(i1 %ok2454, ptr @bts_rm_twice_name)
  store i64 512, ptr @bts_rm_twice_cell
  %r2455 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2455 = icmp eq i32 %r2455, 20
  %m2455 = load i64, ptr @bts_rm_twice_cell
  %mok2455 = icmp eq i64 %m2455, 513
  %ok2455 = and i1 %rok2455, %mok2455
  call void @check(i1 %ok2455, ptr @bts_rm_twice_name)
  store i64 512, ptr @bts_rm_twice_cell
  %r2456 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2456 = icmp eq i32 %r2456, 20
  %m2456 = load i64, ptr @bts_rm_twice_cell
  %mok2456 = icmp eq i64 %m2456, 516
  %ok2456 = and i1 %rok2456, %mok2456
  call void @check(i1 %ok2456, ptr @bts_rm_twice_name)
  store i64 512, ptr @bts_rm_twice_cell
  %r2457 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2457 = icmp eq i32 %r2457, 20
  %m2457 = load i64, ptr @bts_rm_twice_cell
  %mok2457 = icmp eq i64 %m2457, 4294967808
  %ok2457 = and i1 %rok2457, %mok2457
  call void @check(i1 %ok2457, ptr @bts_rm_twice_name)
  store i64 512, ptr @bts_rm_twice_cell
  %r2458 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2458 = icmp eq i32 %r2458, 20
  %m2458 = load i64, ptr @bts_rm_twice_cell
  %mok2458 = icmp eq i64 %m2458, 513
  %ok2458 = and i1 %rok2458, %mok2458
  call void @check(i1 %ok2458, ptr @bts_rm_twice_name)
  store i64 512, ptr @bts_rm_twice_cell
  %r2459 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2459 = icmp eq i32 %r2459, 20
  %m2459 = load i64, ptr @bts_rm_twice_cell
  %mok2459 = icmp eq i64 %m2459, -9223372036854775296
  %ok2459 = and i1 %rok2459, %mok2459
  call void @check(i1 %ok2459, ptr @bts_rm_twice_name)
  store i64 512, ptr @bts_rm_twice_cell
  %r2460 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2460 = icmp eq i32 %r2460, 20
  %m2460 = load i64, ptr @bts_rm_twice_cell
  %mok2460 = icmp eq i64 %m2460, 514
  %ok2460 = and i1 %rok2460, %mok2460
  call void @check(i1 %ok2460, ptr @bts_rm_twice_name)
  store i64 4294967296, ptr @bts_rm_twice_cell
  %r2461 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2461 = icmp eq i32 %r2461, 20
  %m2461 = load i64, ptr @bts_rm_twice_cell
  %mok2461 = icmp eq i64 %m2461, 4294967297
  %ok2461 = and i1 %rok2461, %mok2461
  call void @check(i1 %ok2461, ptr @bts_rm_twice_name)
  store i64 4294967296, ptr @bts_rm_twice_cell
  %r2462 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2462 = icmp eq i32 %r2462, 20
  %m2462 = load i64, ptr @bts_rm_twice_cell
  %mok2462 = icmp eq i64 %m2462, 4294967300
  %ok2462 = and i1 %rok2462, %mok2462
  call void @check(i1 %ok2462, ptr @bts_rm_twice_name)
  store i64 4294967296, ptr @bts_rm_twice_cell
  %r2463 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2463 = icmp eq i32 %r2463, 10
  %m2463 = load i64, ptr @bts_rm_twice_cell
  %mok2463 = icmp eq i64 %m2463, 4294967296
  %ok2463 = and i1 %rok2463, %mok2463
  call void @check(i1 %ok2463, ptr @bts_rm_twice_name)
  store i64 4294967296, ptr @bts_rm_twice_cell
  %r2464 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2464 = icmp eq i32 %r2464, 20
  %m2464 = load i64, ptr @bts_rm_twice_cell
  %mok2464 = icmp eq i64 %m2464, 4294967297
  %ok2464 = and i1 %rok2464, %mok2464
  call void @check(i1 %ok2464, ptr @bts_rm_twice_name)
  store i64 4294967296, ptr @bts_rm_twice_cell
  %r2465 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2465 = icmp eq i32 %r2465, 20
  %m2465 = load i64, ptr @bts_rm_twice_cell
  %mok2465 = icmp eq i64 %m2465, -9223372032559808512
  %ok2465 = and i1 %rok2465, %mok2465
  call void @check(i1 %ok2465, ptr @bts_rm_twice_name)
  store i64 4294967296, ptr @bts_rm_twice_cell
  %r2466 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2466 = icmp eq i32 %r2466, 20
  %m2466 = load i64, ptr @bts_rm_twice_cell
  %mok2466 = icmp eq i64 %m2466, 4294967298
  %ok2466 = and i1 %rok2466, %mok2466
  call void @check(i1 %ok2466, ptr @bts_rm_twice_name)
  store i64 9223372036854775807, ptr @bts_rm_twice_cell
  %r2467 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2467 = icmp eq i32 %r2467, 10
  %m2467 = load i64, ptr @bts_rm_twice_cell
  %mok2467 = icmp eq i64 %m2467, 9223372036854775807
  %ok2467 = and i1 %rok2467, %mok2467
  call void @check(i1 %ok2467, ptr @bts_rm_twice_name)
  store i64 9223372036854775807, ptr @bts_rm_twice_cell
  %r2468 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2468 = icmp eq i32 %r2468, 10
  %m2468 = load i64, ptr @bts_rm_twice_cell
  %mok2468 = icmp eq i64 %m2468, 9223372036854775807
  %ok2468 = and i1 %rok2468, %mok2468
  call void @check(i1 %ok2468, ptr @bts_rm_twice_name)
  store i64 9223372036854775807, ptr @bts_rm_twice_cell
  %r2469 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2469 = icmp eq i32 %r2469, 10
  %m2469 = load i64, ptr @bts_rm_twice_cell
  %mok2469 = icmp eq i64 %m2469, 9223372036854775807
  %ok2469 = and i1 %rok2469, %mok2469
  call void @check(i1 %ok2469, ptr @bts_rm_twice_name)
  store i64 9223372036854775807, ptr @bts_rm_twice_cell
  %r2470 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2470 = icmp eq i32 %r2470, 10
  %m2470 = load i64, ptr @bts_rm_twice_cell
  %mok2470 = icmp eq i64 %m2470, 9223372036854775807
  %ok2470 = and i1 %rok2470, %mok2470
  call void @check(i1 %ok2470, ptr @bts_rm_twice_name)
  store i64 9223372036854775807, ptr @bts_rm_twice_cell
  %r2471 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2471 = icmp eq i32 %r2471, 20
  %m2471 = load i64, ptr @bts_rm_twice_cell
  %mok2471 = icmp eq i64 %m2471, -1
  %ok2471 = and i1 %rok2471, %mok2471
  call void @check(i1 %ok2471, ptr @bts_rm_twice_name)
  store i64 9223372036854775807, ptr @bts_rm_twice_cell
  %r2472 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2472 = icmp eq i32 %r2472, 10
  %m2472 = load i64, ptr @bts_rm_twice_cell
  %mok2472 = icmp eq i64 %m2472, 9223372036854775807
  %ok2472 = and i1 %rok2472, %mok2472
  call void @check(i1 %ok2472, ptr @bts_rm_twice_name)
  store i64 -9223372036854775808, ptr @bts_rm_twice_cell
  %r2473 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2473 = icmp eq i32 %r2473, 20
  %m2473 = load i64, ptr @bts_rm_twice_cell
  %mok2473 = icmp eq i64 %m2473, -9223372036854775807
  %ok2473 = and i1 %rok2473, %mok2473
  call void @check(i1 %ok2473, ptr @bts_rm_twice_name)
  store i64 -9223372036854775808, ptr @bts_rm_twice_cell
  %r2474 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2474 = icmp eq i32 %r2474, 20
  %m2474 = load i64, ptr @bts_rm_twice_cell
  %mok2474 = icmp eq i64 %m2474, -9223372036854775804
  %ok2474 = and i1 %rok2474, %mok2474
  call void @check(i1 %ok2474, ptr @bts_rm_twice_name)
  store i64 -9223372036854775808, ptr @bts_rm_twice_cell
  %r2475 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2475 = icmp eq i32 %r2475, 20
  %m2475 = load i64, ptr @bts_rm_twice_cell
  %mok2475 = icmp eq i64 %m2475, -9223372032559808512
  %ok2475 = and i1 %rok2475, %mok2475
  call void @check(i1 %ok2475, ptr @bts_rm_twice_name)
  store i64 -9223372036854775808, ptr @bts_rm_twice_cell
  %r2476 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2476 = icmp eq i32 %r2476, 20
  %m2476 = load i64, ptr @bts_rm_twice_cell
  %mok2476 = icmp eq i64 %m2476, -9223372036854775807
  %ok2476 = and i1 %rok2476, %mok2476
  call void @check(i1 %ok2476, ptr @bts_rm_twice_name)
  store i64 -9223372036854775808, ptr @bts_rm_twice_cell
  %r2477 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2477 = icmp eq i32 %r2477, 10
  %m2477 = load i64, ptr @bts_rm_twice_cell
  %mok2477 = icmp eq i64 %m2477, -9223372036854775808
  %ok2477 = and i1 %rok2477, %mok2477
  call void @check(i1 %ok2477, ptr @bts_rm_twice_name)
  store i64 -9223372036854775808, ptr @bts_rm_twice_cell
  %r2478 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2478 = icmp eq i32 %r2478, 20
  %m2478 = load i64, ptr @bts_rm_twice_cell
  %mok2478 = icmp eq i64 %m2478, -9223372036854775806
  %ok2478 = and i1 %rok2478, %mok2478
  call void @check(i1 %ok2478, ptr @bts_rm_twice_name)
  store i64 -9223372036854775807, ptr @bts_rm_twice_cell
  %r2479 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2479 = icmp eq i32 %r2479, 10
  %m2479 = load i64, ptr @bts_rm_twice_cell
  %mok2479 = icmp eq i64 %m2479, -9223372036854775807
  %ok2479 = and i1 %rok2479, %mok2479
  call void @check(i1 %ok2479, ptr @bts_rm_twice_name)
  store i64 -9223372036854775807, ptr @bts_rm_twice_cell
  %r2480 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2480 = icmp eq i32 %r2480, 20
  %m2480 = load i64, ptr @bts_rm_twice_cell
  %mok2480 = icmp eq i64 %m2480, -9223372036854775803
  %ok2480 = and i1 %rok2480, %mok2480
  call void @check(i1 %ok2480, ptr @bts_rm_twice_name)
  store i64 -9223372036854775807, ptr @bts_rm_twice_cell
  %r2481 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2481 = icmp eq i32 %r2481, 20
  %m2481 = load i64, ptr @bts_rm_twice_cell
  %mok2481 = icmp eq i64 %m2481, -9223372032559808511
  %ok2481 = and i1 %rok2481, %mok2481
  call void @check(i1 %ok2481, ptr @bts_rm_twice_name)
  store i64 -9223372036854775807, ptr @bts_rm_twice_cell
  %r2482 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2482 = icmp eq i32 %r2482, 10
  %m2482 = load i64, ptr @bts_rm_twice_cell
  %mok2482 = icmp eq i64 %m2482, -9223372036854775807
  %ok2482 = and i1 %rok2482, %mok2482
  call void @check(i1 %ok2482, ptr @bts_rm_twice_name)
  store i64 -9223372036854775807, ptr @bts_rm_twice_cell
  %r2483 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2483 = icmp eq i32 %r2483, 10
  %m2483 = load i64, ptr @bts_rm_twice_cell
  %mok2483 = icmp eq i64 %m2483, -9223372036854775807
  %ok2483 = and i1 %rok2483, %mok2483
  call void @check(i1 %ok2483, ptr @bts_rm_twice_name)
  store i64 -9223372036854775807, ptr @bts_rm_twice_cell
  %r2484 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2484 = icmp eq i32 %r2484, 20
  %m2484 = load i64, ptr @bts_rm_twice_cell
  %mok2484 = icmp eq i64 %m2484, -9223372036854775805
  %ok2484 = and i1 %rok2484, %mok2484
  call void @check(i1 %ok2484, ptr @bts_rm_twice_name)
  store i64 -1, ptr @bts_rm_twice_cell
  %r2485 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 0, i1 false)
  %rok2485 = icmp eq i32 %r2485, 10
  %m2485 = load i64, ptr @bts_rm_twice_cell
  %mok2485 = icmp eq i64 %m2485, -1
  %ok2485 = and i1 %rok2485, %mok2485
  call void @check(i1 %ok2485, ptr @bts_rm_twice_name)
  store i64 -1, ptr @bts_rm_twice_cell
  %r2486 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 2, i1 true)
  %rok2486 = icmp eq i32 %r2486, 10
  %m2486 = load i64, ptr @bts_rm_twice_cell
  %mok2486 = icmp eq i64 %m2486, -1
  %ok2486 = and i1 %rok2486, %mok2486
  call void @check(i1 %ok2486, ptr @bts_rm_twice_name)
  store i64 -1, ptr @bts_rm_twice_cell
  %r2487 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 32, i1 false)
  %rok2487 = icmp eq i32 %r2487, 10
  %m2487 = load i64, ptr @bts_rm_twice_cell
  %mok2487 = icmp eq i64 %m2487, -1
  %ok2487 = and i1 %rok2487, %mok2487
  call void @check(i1 %ok2487, ptr @bts_rm_twice_name)
  store i64 -1, ptr @bts_rm_twice_cell
  %r2488 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 512, i1 true)
  %rok2488 = icmp eq i32 %r2488, 10
  %m2488 = load i64, ptr @bts_rm_twice_cell
  %mok2488 = icmp eq i64 %m2488, -1
  %ok2488 = and i1 %rok2488, %mok2488
  call void @check(i1 %ok2488, ptr @bts_rm_twice_name)
  store i64 -1, ptr @bts_rm_twice_cell
  %r2489 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 9223372036854775807, i1 false)
  %rok2489 = icmp eq i32 %r2489, 10
  %m2489 = load i64, ptr @bts_rm_twice_cell
  %mok2489 = icmp eq i64 %m2489, -1
  %ok2489 = and i1 %rok2489, %mok2489
  call void @check(i1 %ok2489, ptr @bts_rm_twice_name)
  store i64 -1, ptr @bts_rm_twice_cell
  %r2490 = call i32 @bts_rm_twice(ptr @bts_rm_twice_cell, i64 -9223372036854775807, i1 true)
  %rok2490 = icmp eq i32 %r2490, 10
  %m2490 = load i64, ptr @bts_rm_twice_cell
  %mok2490 = icmp eq i64 %m2490, -1
  %ok2490 = and i1 %rok2490, %mok2490
  call void @check(i1 %ok2490, ptr @bts_rm_twice_name)
  store i32 0, ptr @btr_rm_call_cell
  %r2491 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2491 = icmp eq i32 %r2491, 10
  %m2491 = load i32, ptr @btr_rm_call_cell
  %mok2491 = icmp eq i32 %m2491, 0
  %ok2491 = and i1 %rok2491, %mok2491
  call void @check(i1 %ok2491, ptr @btr_rm_call_name)
  store i32 0, ptr @btr_rm_call_cell
  %r2492 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2492 = icmp eq i32 %r2492, 10
  %m2492 = load i32, ptr @btr_rm_call_cell
  %mok2492 = icmp eq i32 %m2492, 0
  %ok2492 = and i1 %rok2492, %mok2492
  call void @check(i1 %ok2492, ptr @btr_rm_call_name)
  store i32 0, ptr @btr_rm_call_cell
  %r2493 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2493 = icmp eq i32 %r2493, 10
  %m2493 = load i32, ptr @btr_rm_call_cell
  %mok2493 = icmp eq i32 %m2493, 0
  %ok2493 = and i1 %rok2493, %mok2493
  call void @check(i1 %ok2493, ptr @btr_rm_call_name)
  store i32 0, ptr @btr_rm_call_cell
  %r2494 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2494 = icmp eq i32 %r2494, 10
  %m2494 = load i32, ptr @btr_rm_call_cell
  %mok2494 = icmp eq i32 %m2494, 0
  %ok2494 = and i1 %rok2494, %mok2494
  call void @check(i1 %ok2494, ptr @btr_rm_call_name)
  store i32 0, ptr @btr_rm_call_cell
  %r2495 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2495 = icmp eq i32 %r2495, 10
  %m2495 = load i32, ptr @btr_rm_call_cell
  %mok2495 = icmp eq i32 %m2495, 0
  %ok2495 = and i1 %rok2495, %mok2495
  call void @check(i1 %ok2495, ptr @btr_rm_call_name)
  store i32 0, ptr @btr_rm_call_cell
  %r2496 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2496 = icmp eq i32 %r2496, 10
  %m2496 = load i32, ptr @btr_rm_call_cell
  %mok2496 = icmp eq i32 %m2496, 0
  %ok2496 = and i1 %rok2496, %mok2496
  call void @check(i1 %ok2496, ptr @btr_rm_call_name)
  store i32 1, ptr @btr_rm_call_cell
  %r2497 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2497 = icmp eq i32 %r2497, 20
  %m2497 = load i32, ptr @btr_rm_call_cell
  %mok2497 = icmp eq i32 %m2497, 0
  %ok2497 = and i1 %rok2497, %mok2497
  call void @check(i1 %ok2497, ptr @btr_rm_call_name)
  store i32 1, ptr @btr_rm_call_cell
  %r2498 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2498 = icmp eq i32 %r2498, 10
  %m2498 = load i32, ptr @btr_rm_call_cell
  %mok2498 = icmp eq i32 %m2498, 1
  %ok2498 = and i1 %rok2498, %mok2498
  call void @check(i1 %ok2498, ptr @btr_rm_call_name)
  store i32 1, ptr @btr_rm_call_cell
  %r2499 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2499 = icmp eq i32 %r2499, 20
  %m2499 = load i32, ptr @btr_rm_call_cell
  %mok2499 = icmp eq i32 %m2499, 0
  %ok2499 = and i1 %rok2499, %mok2499
  call void @check(i1 %ok2499, ptr @btr_rm_call_name)
  store i32 1, ptr @btr_rm_call_cell
  %r2500 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2500 = icmp eq i32 %r2500, 20
  %m2500 = load i32, ptr @btr_rm_call_cell
  %mok2500 = icmp eq i32 %m2500, 0
  %ok2500 = and i1 %rok2500, %mok2500
  call void @check(i1 %ok2500, ptr @btr_rm_call_name)
  store i32 1, ptr @btr_rm_call_cell
  %r2501 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2501 = icmp eq i32 %r2501, 10
  %m2501 = load i32, ptr @btr_rm_call_cell
  %mok2501 = icmp eq i32 %m2501, 1
  %ok2501 = and i1 %rok2501, %mok2501
  call void @check(i1 %ok2501, ptr @btr_rm_call_name)
  store i32 1, ptr @btr_rm_call_cell
  %r2502 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2502 = icmp eq i32 %r2502, 10
  %m2502 = load i32, ptr @btr_rm_call_cell
  %mok2502 = icmp eq i32 %m2502, 1
  %ok2502 = and i1 %rok2502, %mok2502
  call void @check(i1 %ok2502, ptr @btr_rm_call_name)
  store i32 2, ptr @btr_rm_call_cell
  %r2503 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2503 = icmp eq i32 %r2503, 10
  %m2503 = load i32, ptr @btr_rm_call_cell
  %mok2503 = icmp eq i32 %m2503, 2
  %ok2503 = and i1 %rok2503, %mok2503
  call void @check(i1 %ok2503, ptr @btr_rm_call_name)
  store i32 2, ptr @btr_rm_call_cell
  %r2504 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2504 = icmp eq i32 %r2504, 10
  %m2504 = load i32, ptr @btr_rm_call_cell
  %mok2504 = icmp eq i32 %m2504, 2
  %ok2504 = and i1 %rok2504, %mok2504
  call void @check(i1 %ok2504, ptr @btr_rm_call_name)
  store i32 2, ptr @btr_rm_call_cell
  %r2505 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2505 = icmp eq i32 %r2505, 10
  %m2505 = load i32, ptr @btr_rm_call_cell
  %mok2505 = icmp eq i32 %m2505, 2
  %ok2505 = and i1 %rok2505, %mok2505
  call void @check(i1 %ok2505, ptr @btr_rm_call_name)
  store i32 2, ptr @btr_rm_call_cell
  %r2506 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2506 = icmp eq i32 %r2506, 10
  %m2506 = load i32, ptr @btr_rm_call_cell
  %mok2506 = icmp eq i32 %m2506, 2
  %ok2506 = and i1 %rok2506, %mok2506
  call void @check(i1 %ok2506, ptr @btr_rm_call_name)
  store i32 2, ptr @btr_rm_call_cell
  %r2507 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2507 = icmp eq i32 %r2507, 10
  %m2507 = load i32, ptr @btr_rm_call_cell
  %mok2507 = icmp eq i32 %m2507, 2
  %ok2507 = and i1 %rok2507, %mok2507
  call void @check(i1 %ok2507, ptr @btr_rm_call_name)
  store i32 2, ptr @btr_rm_call_cell
  %r2508 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2508 = icmp eq i32 %r2508, 20
  %m2508 = load i32, ptr @btr_rm_call_cell
  %mok2508 = icmp eq i32 %m2508, 0
  %ok2508 = and i1 %rok2508, %mok2508
  call void @check(i1 %ok2508, ptr @btr_rm_call_name)
  store i32 5, ptr @btr_rm_call_cell
  %r2509 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2509 = icmp eq i32 %r2509, 20
  %m2509 = load i32, ptr @btr_rm_call_cell
  %mok2509 = icmp eq i32 %m2509, 4
  %ok2509 = and i1 %rok2509, %mok2509
  call void @check(i1 %ok2509, ptr @btr_rm_call_name)
  store i32 5, ptr @btr_rm_call_cell
  %r2510 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2510 = icmp eq i32 %r2510, 20
  %m2510 = load i32, ptr @btr_rm_call_cell
  %mok2510 = icmp eq i32 %m2510, 1
  %ok2510 = and i1 %rok2510, %mok2510
  call void @check(i1 %ok2510, ptr @btr_rm_call_name)
  store i32 5, ptr @btr_rm_call_cell
  %r2511 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2511 = icmp eq i32 %r2511, 20
  %m2511 = load i32, ptr @btr_rm_call_cell
  %mok2511 = icmp eq i32 %m2511, 4
  %ok2511 = and i1 %rok2511, %mok2511
  call void @check(i1 %ok2511, ptr @btr_rm_call_name)
  store i32 5, ptr @btr_rm_call_cell
  %r2512 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2512 = icmp eq i32 %r2512, 20
  %m2512 = load i32, ptr @btr_rm_call_cell
  %mok2512 = icmp eq i32 %m2512, 4
  %ok2512 = and i1 %rok2512, %mok2512
  call void @check(i1 %ok2512, ptr @btr_rm_call_name)
  store i32 5, ptr @btr_rm_call_cell
  %r2513 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2513 = icmp eq i32 %r2513, 10
  %m2513 = load i32, ptr @btr_rm_call_cell
  %mok2513 = icmp eq i32 %m2513, 5
  %ok2513 = and i1 %rok2513, %mok2513
  call void @check(i1 %ok2513, ptr @btr_rm_call_name)
  store i32 5, ptr @btr_rm_call_cell
  %r2514 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2514 = icmp eq i32 %r2514, 10
  %m2514 = load i32, ptr @btr_rm_call_cell
  %mok2514 = icmp eq i32 %m2514, 5
  %ok2514 = and i1 %rok2514, %mok2514
  call void @check(i1 %ok2514, ptr @btr_rm_call_name)
  store i32 32, ptr @btr_rm_call_cell
  %r2515 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2515 = icmp eq i32 %r2515, 10
  %m2515 = load i32, ptr @btr_rm_call_cell
  %mok2515 = icmp eq i32 %m2515, 32
  %ok2515 = and i1 %rok2515, %mok2515
  call void @check(i1 %ok2515, ptr @btr_rm_call_name)
  store i32 32, ptr @btr_rm_call_cell
  %r2516 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2516 = icmp eq i32 %r2516, 10
  %m2516 = load i32, ptr @btr_rm_call_cell
  %mok2516 = icmp eq i32 %m2516, 32
  %ok2516 = and i1 %rok2516, %mok2516
  call void @check(i1 %ok2516, ptr @btr_rm_call_name)
  store i32 32, ptr @btr_rm_call_cell
  %r2517 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2517 = icmp eq i32 %r2517, 10
  %m2517 = load i32, ptr @btr_rm_call_cell
  %mok2517 = icmp eq i32 %m2517, 32
  %ok2517 = and i1 %rok2517, %mok2517
  call void @check(i1 %ok2517, ptr @btr_rm_call_name)
  store i32 32, ptr @btr_rm_call_cell
  %r2518 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2518 = icmp eq i32 %r2518, 10
  %m2518 = load i32, ptr @btr_rm_call_cell
  %mok2518 = icmp eq i32 %m2518, 32
  %ok2518 = and i1 %rok2518, %mok2518
  call void @check(i1 %ok2518, ptr @btr_rm_call_name)
  store i32 32, ptr @btr_rm_call_cell
  %r2519 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2519 = icmp eq i32 %r2519, 10
  %m2519 = load i32, ptr @btr_rm_call_cell
  %mok2519 = icmp eq i32 %m2519, 32
  %ok2519 = and i1 %rok2519, %mok2519
  call void @check(i1 %ok2519, ptr @btr_rm_call_name)
  store i32 32, ptr @btr_rm_call_cell
  %r2520 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2520 = icmp eq i32 %r2520, 10
  %m2520 = load i32, ptr @btr_rm_call_cell
  %mok2520 = icmp eq i32 %m2520, 32
  %ok2520 = and i1 %rok2520, %mok2520
  call void @check(i1 %ok2520, ptr @btr_rm_call_name)
  store i32 35, ptr @btr_rm_call_cell
  %r2521 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2521 = icmp eq i32 %r2521, 20
  %m2521 = load i32, ptr @btr_rm_call_cell
  %mok2521 = icmp eq i32 %m2521, 34
  %ok2521 = and i1 %rok2521, %mok2521
  call void @check(i1 %ok2521, ptr @btr_rm_call_name)
  store i32 35, ptr @btr_rm_call_cell
  %r2522 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2522 = icmp eq i32 %r2522, 10
  %m2522 = load i32, ptr @btr_rm_call_cell
  %mok2522 = icmp eq i32 %m2522, 35
  %ok2522 = and i1 %rok2522, %mok2522
  call void @check(i1 %ok2522, ptr @btr_rm_call_name)
  store i32 35, ptr @btr_rm_call_cell
  %r2523 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2523 = icmp eq i32 %r2523, 20
  %m2523 = load i32, ptr @btr_rm_call_cell
  %mok2523 = icmp eq i32 %m2523, 34
  %ok2523 = and i1 %rok2523, %mok2523
  call void @check(i1 %ok2523, ptr @btr_rm_call_name)
  store i32 35, ptr @btr_rm_call_cell
  %r2524 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2524 = icmp eq i32 %r2524, 20
  %m2524 = load i32, ptr @btr_rm_call_cell
  %mok2524 = icmp eq i32 %m2524, 34
  %ok2524 = and i1 %rok2524, %mok2524
  call void @check(i1 %ok2524, ptr @btr_rm_call_name)
  store i32 35, ptr @btr_rm_call_cell
  %r2525 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2525 = icmp eq i32 %r2525, 10
  %m2525 = load i32, ptr @btr_rm_call_cell
  %mok2525 = icmp eq i32 %m2525, 35
  %ok2525 = and i1 %rok2525, %mok2525
  call void @check(i1 %ok2525, ptr @btr_rm_call_name)
  store i32 35, ptr @btr_rm_call_cell
  %r2526 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2526 = icmp eq i32 %r2526, 20
  %m2526 = load i32, ptr @btr_rm_call_cell
  %mok2526 = icmp eq i32 %m2526, 33
  %ok2526 = and i1 %rok2526, %mok2526
  call void @check(i1 %ok2526, ptr @btr_rm_call_name)
  store i32 512, ptr @btr_rm_call_cell
  %r2527 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2527 = icmp eq i32 %r2527, 10
  %m2527 = load i32, ptr @btr_rm_call_cell
  %mok2527 = icmp eq i32 %m2527, 512
  %ok2527 = and i1 %rok2527, %mok2527
  call void @check(i1 %ok2527, ptr @btr_rm_call_name)
  store i32 512, ptr @btr_rm_call_cell
  %r2528 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2528 = icmp eq i32 %r2528, 10
  %m2528 = load i32, ptr @btr_rm_call_cell
  %mok2528 = icmp eq i32 %m2528, 512
  %ok2528 = and i1 %rok2528, %mok2528
  call void @check(i1 %ok2528, ptr @btr_rm_call_name)
  store i32 512, ptr @btr_rm_call_cell
  %r2529 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2529 = icmp eq i32 %r2529, 10
  %m2529 = load i32, ptr @btr_rm_call_cell
  %mok2529 = icmp eq i32 %m2529, 512
  %ok2529 = and i1 %rok2529, %mok2529
  call void @check(i1 %ok2529, ptr @btr_rm_call_name)
  store i32 512, ptr @btr_rm_call_cell
  %r2530 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2530 = icmp eq i32 %r2530, 10
  %m2530 = load i32, ptr @btr_rm_call_cell
  %mok2530 = icmp eq i32 %m2530, 512
  %ok2530 = and i1 %rok2530, %mok2530
  call void @check(i1 %ok2530, ptr @btr_rm_call_name)
  store i32 512, ptr @btr_rm_call_cell
  %r2531 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2531 = icmp eq i32 %r2531, 10
  %m2531 = load i32, ptr @btr_rm_call_cell
  %mok2531 = icmp eq i32 %m2531, 512
  %ok2531 = and i1 %rok2531, %mok2531
  call void @check(i1 %ok2531, ptr @btr_rm_call_name)
  store i32 512, ptr @btr_rm_call_cell
  %r2532 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2532 = icmp eq i32 %r2532, 10
  %m2532 = load i32, ptr @btr_rm_call_cell
  %mok2532 = icmp eq i32 %m2532, 512
  %ok2532 = and i1 %rok2532, %mok2532
  call void @check(i1 %ok2532, ptr @btr_rm_call_name)
  store i32 65536, ptr @btr_rm_call_cell
  %r2533 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2533 = icmp eq i32 %r2533, 10
  %m2533 = load i32, ptr @btr_rm_call_cell
  %mok2533 = icmp eq i32 %m2533, 65536
  %ok2533 = and i1 %rok2533, %mok2533
  call void @check(i1 %ok2533, ptr @btr_rm_call_name)
  store i32 65536, ptr @btr_rm_call_cell
  %r2534 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2534 = icmp eq i32 %r2534, 10
  %m2534 = load i32, ptr @btr_rm_call_cell
  %mok2534 = icmp eq i32 %m2534, 65536
  %ok2534 = and i1 %rok2534, %mok2534
  call void @check(i1 %ok2534, ptr @btr_rm_call_name)
  store i32 65536, ptr @btr_rm_call_cell
  %r2535 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2535 = icmp eq i32 %r2535, 10
  %m2535 = load i32, ptr @btr_rm_call_cell
  %mok2535 = icmp eq i32 %m2535, 65536
  %ok2535 = and i1 %rok2535, %mok2535
  call void @check(i1 %ok2535, ptr @btr_rm_call_name)
  store i32 65536, ptr @btr_rm_call_cell
  %r2536 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2536 = icmp eq i32 %r2536, 10
  %m2536 = load i32, ptr @btr_rm_call_cell
  %mok2536 = icmp eq i32 %m2536, 65536
  %ok2536 = and i1 %rok2536, %mok2536
  call void @check(i1 %ok2536, ptr @btr_rm_call_name)
  store i32 65536, ptr @btr_rm_call_cell
  %r2537 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2537 = icmp eq i32 %r2537, 10
  %m2537 = load i32, ptr @btr_rm_call_cell
  %mok2537 = icmp eq i32 %m2537, 65536
  %ok2537 = and i1 %rok2537, %mok2537
  call void @check(i1 %ok2537, ptr @btr_rm_call_name)
  store i32 65536, ptr @btr_rm_call_cell
  %r2538 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2538 = icmp eq i32 %r2538, 10
  %m2538 = load i32, ptr @btr_rm_call_cell
  %mok2538 = icmp eq i32 %m2538, 65536
  %ok2538 = and i1 %rok2538, %mok2538
  call void @check(i1 %ok2538, ptr @btr_rm_call_name)
  store i32 2147483647, ptr @btr_rm_call_cell
  %r2539 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2539 = icmp eq i32 %r2539, 20
  %m2539 = load i32, ptr @btr_rm_call_cell
  %mok2539 = icmp eq i32 %m2539, 2147483646
  %ok2539 = and i1 %rok2539, %mok2539
  call void @check(i1 %ok2539, ptr @btr_rm_call_name)
  store i32 2147483647, ptr @btr_rm_call_cell
  %r2540 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2540 = icmp eq i32 %r2540, 20
  %m2540 = load i32, ptr @btr_rm_call_cell
  %mok2540 = icmp eq i32 %m2540, 2147483643
  %ok2540 = and i1 %rok2540, %mok2540
  call void @check(i1 %ok2540, ptr @btr_rm_call_name)
  store i32 2147483647, ptr @btr_rm_call_cell
  %r2541 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2541 = icmp eq i32 %r2541, 20
  %m2541 = load i32, ptr @btr_rm_call_cell
  %mok2541 = icmp eq i32 %m2541, 2147483646
  %ok2541 = and i1 %rok2541, %mok2541
  call void @check(i1 %ok2541, ptr @btr_rm_call_name)
  store i32 2147483647, ptr @btr_rm_call_cell
  %r2542 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2542 = icmp eq i32 %r2542, 20
  %m2542 = load i32, ptr @btr_rm_call_cell
  %mok2542 = icmp eq i32 %m2542, 2147483646
  %ok2542 = and i1 %rok2542, %mok2542
  call void @check(i1 %ok2542, ptr @btr_rm_call_name)
  store i32 2147483647, ptr @btr_rm_call_cell
  %r2543 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2543 = icmp eq i32 %r2543, 10
  %m2543 = load i32, ptr @btr_rm_call_cell
  %mok2543 = icmp eq i32 %m2543, 2147483647
  %ok2543 = and i1 %rok2543, %mok2543
  call void @check(i1 %ok2543, ptr @btr_rm_call_name)
  store i32 2147483647, ptr @btr_rm_call_cell
  %r2544 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2544 = icmp eq i32 %r2544, 20
  %m2544 = load i32, ptr @btr_rm_call_cell
  %mok2544 = icmp eq i32 %m2544, 2147483645
  %ok2544 = and i1 %rok2544, %mok2544
  call void @check(i1 %ok2544, ptr @btr_rm_call_name)
  store i32 -2147483648, ptr @btr_rm_call_cell
  %r2545 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2545 = icmp eq i32 %r2545, 10
  %m2545 = load i32, ptr @btr_rm_call_cell
  %mok2545 = icmp eq i32 %m2545, -2147483648
  %ok2545 = and i1 %rok2545, %mok2545
  call void @check(i1 %ok2545, ptr @btr_rm_call_name)
  store i32 -2147483648, ptr @btr_rm_call_cell
  %r2546 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2546 = icmp eq i32 %r2546, 10
  %m2546 = load i32, ptr @btr_rm_call_cell
  %mok2546 = icmp eq i32 %m2546, -2147483648
  %ok2546 = and i1 %rok2546, %mok2546
  call void @check(i1 %ok2546, ptr @btr_rm_call_name)
  store i32 -2147483648, ptr @btr_rm_call_cell
  %r2547 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2547 = icmp eq i32 %r2547, 10
  %m2547 = load i32, ptr @btr_rm_call_cell
  %mok2547 = icmp eq i32 %m2547, -2147483648
  %ok2547 = and i1 %rok2547, %mok2547
  call void @check(i1 %ok2547, ptr @btr_rm_call_name)
  store i32 -2147483648, ptr @btr_rm_call_cell
  %r2548 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2548 = icmp eq i32 %r2548, 10
  %m2548 = load i32, ptr @btr_rm_call_cell
  %mok2548 = icmp eq i32 %m2548, -2147483648
  %ok2548 = and i1 %rok2548, %mok2548
  call void @check(i1 %ok2548, ptr @btr_rm_call_name)
  store i32 -2147483648, ptr @btr_rm_call_cell
  %r2549 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2549 = icmp eq i32 %r2549, 20
  %m2549 = load i32, ptr @btr_rm_call_cell
  %mok2549 = icmp eq i32 %m2549, 0
  %ok2549 = and i1 %rok2549, %mok2549
  call void @check(i1 %ok2549, ptr @btr_rm_call_name)
  store i32 -2147483648, ptr @btr_rm_call_cell
  %r2550 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2550 = icmp eq i32 %r2550, 10
  %m2550 = load i32, ptr @btr_rm_call_cell
  %mok2550 = icmp eq i32 %m2550, -2147483648
  %ok2550 = and i1 %rok2550, %mok2550
  call void @check(i1 %ok2550, ptr @btr_rm_call_name)
  store i32 -2147483647, ptr @btr_rm_call_cell
  %r2551 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2551 = icmp eq i32 %r2551, 20
  %m2551 = load i32, ptr @btr_rm_call_cell
  %mok2551 = icmp eq i32 %m2551, -2147483648
  %ok2551 = and i1 %rok2551, %mok2551
  call void @check(i1 %ok2551, ptr @btr_rm_call_name)
  store i32 -2147483647, ptr @btr_rm_call_cell
  %r2552 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2552 = icmp eq i32 %r2552, 10
  %m2552 = load i32, ptr @btr_rm_call_cell
  %mok2552 = icmp eq i32 %m2552, -2147483647
  %ok2552 = and i1 %rok2552, %mok2552
  call void @check(i1 %ok2552, ptr @btr_rm_call_name)
  store i32 -2147483647, ptr @btr_rm_call_cell
  %r2553 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2553 = icmp eq i32 %r2553, 20
  %m2553 = load i32, ptr @btr_rm_call_cell
  %mok2553 = icmp eq i32 %m2553, -2147483648
  %ok2553 = and i1 %rok2553, %mok2553
  call void @check(i1 %ok2553, ptr @btr_rm_call_name)
  store i32 -2147483647, ptr @btr_rm_call_cell
  %r2554 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2554 = icmp eq i32 %r2554, 20
  %m2554 = load i32, ptr @btr_rm_call_cell
  %mok2554 = icmp eq i32 %m2554, -2147483648
  %ok2554 = and i1 %rok2554, %mok2554
  call void @check(i1 %ok2554, ptr @btr_rm_call_name)
  store i32 -2147483647, ptr @btr_rm_call_cell
  %r2555 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2555 = icmp eq i32 %r2555, 20
  %m2555 = load i32, ptr @btr_rm_call_cell
  %mok2555 = icmp eq i32 %m2555, 1
  %ok2555 = and i1 %rok2555, %mok2555
  call void @check(i1 %ok2555, ptr @btr_rm_call_name)
  store i32 -2147483647, ptr @btr_rm_call_cell
  %r2556 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2556 = icmp eq i32 %r2556, 10
  %m2556 = load i32, ptr @btr_rm_call_cell
  %mok2556 = icmp eq i32 %m2556, -2147483647
  %ok2556 = and i1 %rok2556, %mok2556
  call void @check(i1 %ok2556, ptr @btr_rm_call_name)
  store i32 -1, ptr @btr_rm_call_cell
  %r2557 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 0, i1 false)
  %rok2557 = icmp eq i32 %r2557, 20
  %m2557 = load i32, ptr @btr_rm_call_cell
  %mok2557 = icmp eq i32 %m2557, -2
  %ok2557 = and i1 %rok2557, %mok2557
  call void @check(i1 %ok2557, ptr @btr_rm_call_name)
  store i32 -1, ptr @btr_rm_call_cell
  %r2558 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2, i1 true)
  %rok2558 = icmp eq i32 %r2558, 20
  %m2558 = load i32, ptr @btr_rm_call_cell
  %mok2558 = icmp eq i32 %m2558, -5
  %ok2558 = and i1 %rok2558, %mok2558
  call void @check(i1 %ok2558, ptr @btr_rm_call_name)
  store i32 -1, ptr @btr_rm_call_cell
  %r2559 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 32, i1 false)
  %rok2559 = icmp eq i32 %r2559, 20
  %m2559 = load i32, ptr @btr_rm_call_cell
  %mok2559 = icmp eq i32 %m2559, -2
  %ok2559 = and i1 %rok2559, %mok2559
  call void @check(i1 %ok2559, ptr @btr_rm_call_name)
  store i32 -1, ptr @btr_rm_call_cell
  %r2560 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 512, i1 true)
  %rok2560 = icmp eq i32 %r2560, 20
  %m2560 = load i32, ptr @btr_rm_call_cell
  %mok2560 = icmp eq i32 %m2560, -2
  %ok2560 = and i1 %rok2560, %mok2560
  call void @check(i1 %ok2560, ptr @btr_rm_call_name)
  store i32 -1, ptr @btr_rm_call_cell
  %r2561 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 2147483647, i1 false)
  %rok2561 = icmp eq i32 %r2561, 20
  %m2561 = load i32, ptr @btr_rm_call_cell
  %mok2561 = icmp eq i32 %m2561, 2147483647
  %ok2561 = and i1 %rok2561, %mok2561
  call void @check(i1 %ok2561, ptr @btr_rm_call_name)
  store i32 -1, ptr @btr_rm_call_cell
  %r2562 = call i32 @btr_rm_call(ptr @btr_rm_call_cell, i32 -2147483647, i1 true)
  %rok2562 = icmp eq i32 %r2562, 20
  %m2562 = load i32, ptr @btr_rm_call_cell
  %mok2562 = icmp eq i32 %m2562, -3
  %ok2562 = and i1 %rok2562, %mok2562
  call void @check(i1 %ok2562, ptr @btr_rm_call_name)
  store i32 0, ptr @btr_rm_join_cell
  %r2563 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2563 = icmp eq i32 %r2563, 10
  %m2563 = load i32, ptr @btr_rm_join_cell
  %mok2563 = icmp eq i32 %m2563, 0
  %ok2563 = and i1 %rok2563, %mok2563
  call void @check(i1 %ok2563, ptr @btr_rm_join_name)
  store i32 0, ptr @btr_rm_join_cell
  %r2564 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2564 = icmp eq i32 %r2564, 10
  %m2564 = load i32, ptr @btr_rm_join_cell
  %mok2564 = icmp eq i32 %m2564, 0
  %ok2564 = and i1 %rok2564, %mok2564
  call void @check(i1 %ok2564, ptr @btr_rm_join_name)
  store i32 0, ptr @btr_rm_join_cell
  %r2565 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2565 = icmp eq i32 %r2565, 10
  %m2565 = load i32, ptr @btr_rm_join_cell
  %mok2565 = icmp eq i32 %m2565, 0
  %ok2565 = and i1 %rok2565, %mok2565
  call void @check(i1 %ok2565, ptr @btr_rm_join_name)
  store i32 0, ptr @btr_rm_join_cell
  %r2566 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2566 = icmp eq i32 %r2566, 10
  %m2566 = load i32, ptr @btr_rm_join_cell
  %mok2566 = icmp eq i32 %m2566, 0
  %ok2566 = and i1 %rok2566, %mok2566
  call void @check(i1 %ok2566, ptr @btr_rm_join_name)
  store i32 0, ptr @btr_rm_join_cell
  %r2567 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2567 = icmp eq i32 %r2567, 10
  %m2567 = load i32, ptr @btr_rm_join_cell
  %mok2567 = icmp eq i32 %m2567, 0
  %ok2567 = and i1 %rok2567, %mok2567
  call void @check(i1 %ok2567, ptr @btr_rm_join_name)
  store i32 0, ptr @btr_rm_join_cell
  %r2568 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2568 = icmp eq i32 %r2568, 10
  %m2568 = load i32, ptr @btr_rm_join_cell
  %mok2568 = icmp eq i32 %m2568, 0
  %ok2568 = and i1 %rok2568, %mok2568
  call void @check(i1 %ok2568, ptr @btr_rm_join_name)
  store i32 1, ptr @btr_rm_join_cell
  %r2569 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2569 = icmp eq i32 %r2569, 20
  %m2569 = load i32, ptr @btr_rm_join_cell
  %mok2569 = icmp eq i32 %m2569, 0
  %ok2569 = and i1 %rok2569, %mok2569
  call void @check(i1 %ok2569, ptr @btr_rm_join_name)
  store i32 1, ptr @btr_rm_join_cell
  %r2570 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2570 = icmp eq i32 %r2570, 10
  %m2570 = load i32, ptr @btr_rm_join_cell
  %mok2570 = icmp eq i32 %m2570, 1
  %ok2570 = and i1 %rok2570, %mok2570
  call void @check(i1 %ok2570, ptr @btr_rm_join_name)
  store i32 1, ptr @btr_rm_join_cell
  %r2571 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2571 = icmp eq i32 %r2571, 20
  %m2571 = load i32, ptr @btr_rm_join_cell
  %mok2571 = icmp eq i32 %m2571, 0
  %ok2571 = and i1 %rok2571, %mok2571
  call void @check(i1 %ok2571, ptr @btr_rm_join_name)
  store i32 1, ptr @btr_rm_join_cell
  %r2572 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2572 = icmp eq i32 %r2572, 20
  %m2572 = load i32, ptr @btr_rm_join_cell
  %mok2572 = icmp eq i32 %m2572, 0
  %ok2572 = and i1 %rok2572, %mok2572
  call void @check(i1 %ok2572, ptr @btr_rm_join_name)
  store i32 1, ptr @btr_rm_join_cell
  %r2573 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2573 = icmp eq i32 %r2573, 10
  %m2573 = load i32, ptr @btr_rm_join_cell
  %mok2573 = icmp eq i32 %m2573, 1
  %ok2573 = and i1 %rok2573, %mok2573
  call void @check(i1 %ok2573, ptr @btr_rm_join_name)
  store i32 1, ptr @btr_rm_join_cell
  %r2574 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2574 = icmp eq i32 %r2574, 10
  %m2574 = load i32, ptr @btr_rm_join_cell
  %mok2574 = icmp eq i32 %m2574, 1
  %ok2574 = and i1 %rok2574, %mok2574
  call void @check(i1 %ok2574, ptr @btr_rm_join_name)
  store i32 2, ptr @btr_rm_join_cell
  %r2575 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2575 = icmp eq i32 %r2575, 10
  %m2575 = load i32, ptr @btr_rm_join_cell
  %mok2575 = icmp eq i32 %m2575, 2
  %ok2575 = and i1 %rok2575, %mok2575
  call void @check(i1 %ok2575, ptr @btr_rm_join_name)
  store i32 2, ptr @btr_rm_join_cell
  %r2576 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2576 = icmp eq i32 %r2576, 10
  %m2576 = load i32, ptr @btr_rm_join_cell
  %mok2576 = icmp eq i32 %m2576, 2
  %ok2576 = and i1 %rok2576, %mok2576
  call void @check(i1 %ok2576, ptr @btr_rm_join_name)
  store i32 2, ptr @btr_rm_join_cell
  %r2577 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2577 = icmp eq i32 %r2577, 10
  %m2577 = load i32, ptr @btr_rm_join_cell
  %mok2577 = icmp eq i32 %m2577, 2
  %ok2577 = and i1 %rok2577, %mok2577
  call void @check(i1 %ok2577, ptr @btr_rm_join_name)
  store i32 2, ptr @btr_rm_join_cell
  %r2578 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2578 = icmp eq i32 %r2578, 10
  %m2578 = load i32, ptr @btr_rm_join_cell
  %mok2578 = icmp eq i32 %m2578, 2
  %ok2578 = and i1 %rok2578, %mok2578
  call void @check(i1 %ok2578, ptr @btr_rm_join_name)
  store i32 2, ptr @btr_rm_join_cell
  %r2579 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2579 = icmp eq i32 %r2579, 10
  %m2579 = load i32, ptr @btr_rm_join_cell
  %mok2579 = icmp eq i32 %m2579, 2
  %ok2579 = and i1 %rok2579, %mok2579
  call void @check(i1 %ok2579, ptr @btr_rm_join_name)
  store i32 2, ptr @btr_rm_join_cell
  %r2580 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2580 = icmp eq i32 %r2580, 20
  %m2580 = load i32, ptr @btr_rm_join_cell
  %mok2580 = icmp eq i32 %m2580, 0
  %ok2580 = and i1 %rok2580, %mok2580
  call void @check(i1 %ok2580, ptr @btr_rm_join_name)
  store i32 5, ptr @btr_rm_join_cell
  %r2581 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2581 = icmp eq i32 %r2581, 20
  %m2581 = load i32, ptr @btr_rm_join_cell
  %mok2581 = icmp eq i32 %m2581, 4
  %ok2581 = and i1 %rok2581, %mok2581
  call void @check(i1 %ok2581, ptr @btr_rm_join_name)
  store i32 5, ptr @btr_rm_join_cell
  %r2582 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2582 = icmp eq i32 %r2582, 20
  %m2582 = load i32, ptr @btr_rm_join_cell
  %mok2582 = icmp eq i32 %m2582, 1
  %ok2582 = and i1 %rok2582, %mok2582
  call void @check(i1 %ok2582, ptr @btr_rm_join_name)
  store i32 5, ptr @btr_rm_join_cell
  %r2583 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2583 = icmp eq i32 %r2583, 20
  %m2583 = load i32, ptr @btr_rm_join_cell
  %mok2583 = icmp eq i32 %m2583, 4
  %ok2583 = and i1 %rok2583, %mok2583
  call void @check(i1 %ok2583, ptr @btr_rm_join_name)
  store i32 5, ptr @btr_rm_join_cell
  %r2584 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2584 = icmp eq i32 %r2584, 20
  %m2584 = load i32, ptr @btr_rm_join_cell
  %mok2584 = icmp eq i32 %m2584, 4
  %ok2584 = and i1 %rok2584, %mok2584
  call void @check(i1 %ok2584, ptr @btr_rm_join_name)
  store i32 5, ptr @btr_rm_join_cell
  %r2585 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2585 = icmp eq i32 %r2585, 10
  %m2585 = load i32, ptr @btr_rm_join_cell
  %mok2585 = icmp eq i32 %m2585, 5
  %ok2585 = and i1 %rok2585, %mok2585
  call void @check(i1 %ok2585, ptr @btr_rm_join_name)
  store i32 5, ptr @btr_rm_join_cell
  %r2586 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2586 = icmp eq i32 %r2586, 10
  %m2586 = load i32, ptr @btr_rm_join_cell
  %mok2586 = icmp eq i32 %m2586, 5
  %ok2586 = and i1 %rok2586, %mok2586
  call void @check(i1 %ok2586, ptr @btr_rm_join_name)
  store i32 32, ptr @btr_rm_join_cell
  %r2587 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2587 = icmp eq i32 %r2587, 10
  %m2587 = load i32, ptr @btr_rm_join_cell
  %mok2587 = icmp eq i32 %m2587, 32
  %ok2587 = and i1 %rok2587, %mok2587
  call void @check(i1 %ok2587, ptr @btr_rm_join_name)
  store i32 32, ptr @btr_rm_join_cell
  %r2588 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2588 = icmp eq i32 %r2588, 10
  %m2588 = load i32, ptr @btr_rm_join_cell
  %mok2588 = icmp eq i32 %m2588, 32
  %ok2588 = and i1 %rok2588, %mok2588
  call void @check(i1 %ok2588, ptr @btr_rm_join_name)
  store i32 32, ptr @btr_rm_join_cell
  %r2589 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2589 = icmp eq i32 %r2589, 10
  %m2589 = load i32, ptr @btr_rm_join_cell
  %mok2589 = icmp eq i32 %m2589, 32
  %ok2589 = and i1 %rok2589, %mok2589
  call void @check(i1 %ok2589, ptr @btr_rm_join_name)
  store i32 32, ptr @btr_rm_join_cell
  %r2590 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2590 = icmp eq i32 %r2590, 10
  %m2590 = load i32, ptr @btr_rm_join_cell
  %mok2590 = icmp eq i32 %m2590, 32
  %ok2590 = and i1 %rok2590, %mok2590
  call void @check(i1 %ok2590, ptr @btr_rm_join_name)
  store i32 32, ptr @btr_rm_join_cell
  %r2591 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2591 = icmp eq i32 %r2591, 10
  %m2591 = load i32, ptr @btr_rm_join_cell
  %mok2591 = icmp eq i32 %m2591, 32
  %ok2591 = and i1 %rok2591, %mok2591
  call void @check(i1 %ok2591, ptr @btr_rm_join_name)
  store i32 32, ptr @btr_rm_join_cell
  %r2592 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2592 = icmp eq i32 %r2592, 10
  %m2592 = load i32, ptr @btr_rm_join_cell
  %mok2592 = icmp eq i32 %m2592, 32
  %ok2592 = and i1 %rok2592, %mok2592
  call void @check(i1 %ok2592, ptr @btr_rm_join_name)
  store i32 35, ptr @btr_rm_join_cell
  %r2593 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2593 = icmp eq i32 %r2593, 20
  %m2593 = load i32, ptr @btr_rm_join_cell
  %mok2593 = icmp eq i32 %m2593, 34
  %ok2593 = and i1 %rok2593, %mok2593
  call void @check(i1 %ok2593, ptr @btr_rm_join_name)
  store i32 35, ptr @btr_rm_join_cell
  %r2594 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2594 = icmp eq i32 %r2594, 10
  %m2594 = load i32, ptr @btr_rm_join_cell
  %mok2594 = icmp eq i32 %m2594, 35
  %ok2594 = and i1 %rok2594, %mok2594
  call void @check(i1 %ok2594, ptr @btr_rm_join_name)
  store i32 35, ptr @btr_rm_join_cell
  %r2595 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2595 = icmp eq i32 %r2595, 20
  %m2595 = load i32, ptr @btr_rm_join_cell
  %mok2595 = icmp eq i32 %m2595, 34
  %ok2595 = and i1 %rok2595, %mok2595
  call void @check(i1 %ok2595, ptr @btr_rm_join_name)
  store i32 35, ptr @btr_rm_join_cell
  %r2596 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2596 = icmp eq i32 %r2596, 20
  %m2596 = load i32, ptr @btr_rm_join_cell
  %mok2596 = icmp eq i32 %m2596, 34
  %ok2596 = and i1 %rok2596, %mok2596
  call void @check(i1 %ok2596, ptr @btr_rm_join_name)
  store i32 35, ptr @btr_rm_join_cell
  %r2597 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2597 = icmp eq i32 %r2597, 10
  %m2597 = load i32, ptr @btr_rm_join_cell
  %mok2597 = icmp eq i32 %m2597, 35
  %ok2597 = and i1 %rok2597, %mok2597
  call void @check(i1 %ok2597, ptr @btr_rm_join_name)
  store i32 35, ptr @btr_rm_join_cell
  %r2598 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2598 = icmp eq i32 %r2598, 20
  %m2598 = load i32, ptr @btr_rm_join_cell
  %mok2598 = icmp eq i32 %m2598, 33
  %ok2598 = and i1 %rok2598, %mok2598
  call void @check(i1 %ok2598, ptr @btr_rm_join_name)
  store i32 512, ptr @btr_rm_join_cell
  %r2599 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2599 = icmp eq i32 %r2599, 10
  %m2599 = load i32, ptr @btr_rm_join_cell
  %mok2599 = icmp eq i32 %m2599, 512
  %ok2599 = and i1 %rok2599, %mok2599
  call void @check(i1 %ok2599, ptr @btr_rm_join_name)
  store i32 512, ptr @btr_rm_join_cell
  %r2600 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2600 = icmp eq i32 %r2600, 10
  %m2600 = load i32, ptr @btr_rm_join_cell
  %mok2600 = icmp eq i32 %m2600, 512
  %ok2600 = and i1 %rok2600, %mok2600
  call void @check(i1 %ok2600, ptr @btr_rm_join_name)
  store i32 512, ptr @btr_rm_join_cell
  %r2601 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2601 = icmp eq i32 %r2601, 10
  %m2601 = load i32, ptr @btr_rm_join_cell
  %mok2601 = icmp eq i32 %m2601, 512
  %ok2601 = and i1 %rok2601, %mok2601
  call void @check(i1 %ok2601, ptr @btr_rm_join_name)
  store i32 512, ptr @btr_rm_join_cell
  %r2602 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2602 = icmp eq i32 %r2602, 10
  %m2602 = load i32, ptr @btr_rm_join_cell
  %mok2602 = icmp eq i32 %m2602, 512
  %ok2602 = and i1 %rok2602, %mok2602
  call void @check(i1 %ok2602, ptr @btr_rm_join_name)
  store i32 512, ptr @btr_rm_join_cell
  %r2603 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2603 = icmp eq i32 %r2603, 10
  %m2603 = load i32, ptr @btr_rm_join_cell
  %mok2603 = icmp eq i32 %m2603, 512
  %ok2603 = and i1 %rok2603, %mok2603
  call void @check(i1 %ok2603, ptr @btr_rm_join_name)
  store i32 512, ptr @btr_rm_join_cell
  %r2604 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2604 = icmp eq i32 %r2604, 10
  %m2604 = load i32, ptr @btr_rm_join_cell
  %mok2604 = icmp eq i32 %m2604, 512
  %ok2604 = and i1 %rok2604, %mok2604
  call void @check(i1 %ok2604, ptr @btr_rm_join_name)
  store i32 65536, ptr @btr_rm_join_cell
  %r2605 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2605 = icmp eq i32 %r2605, 10
  %m2605 = load i32, ptr @btr_rm_join_cell
  %mok2605 = icmp eq i32 %m2605, 65536
  %ok2605 = and i1 %rok2605, %mok2605
  call void @check(i1 %ok2605, ptr @btr_rm_join_name)
  store i32 65536, ptr @btr_rm_join_cell
  %r2606 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2606 = icmp eq i32 %r2606, 10
  %m2606 = load i32, ptr @btr_rm_join_cell
  %mok2606 = icmp eq i32 %m2606, 65536
  %ok2606 = and i1 %rok2606, %mok2606
  call void @check(i1 %ok2606, ptr @btr_rm_join_name)
  store i32 65536, ptr @btr_rm_join_cell
  %r2607 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2607 = icmp eq i32 %r2607, 10
  %m2607 = load i32, ptr @btr_rm_join_cell
  %mok2607 = icmp eq i32 %m2607, 65536
  %ok2607 = and i1 %rok2607, %mok2607
  call void @check(i1 %ok2607, ptr @btr_rm_join_name)
  store i32 65536, ptr @btr_rm_join_cell
  %r2608 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2608 = icmp eq i32 %r2608, 10
  %m2608 = load i32, ptr @btr_rm_join_cell
  %mok2608 = icmp eq i32 %m2608, 65536
  %ok2608 = and i1 %rok2608, %mok2608
  call void @check(i1 %ok2608, ptr @btr_rm_join_name)
  store i32 65536, ptr @btr_rm_join_cell
  %r2609 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2609 = icmp eq i32 %r2609, 10
  %m2609 = load i32, ptr @btr_rm_join_cell
  %mok2609 = icmp eq i32 %m2609, 65536
  %ok2609 = and i1 %rok2609, %mok2609
  call void @check(i1 %ok2609, ptr @btr_rm_join_name)
  store i32 65536, ptr @btr_rm_join_cell
  %r2610 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2610 = icmp eq i32 %r2610, 10
  %m2610 = load i32, ptr @btr_rm_join_cell
  %mok2610 = icmp eq i32 %m2610, 65536
  %ok2610 = and i1 %rok2610, %mok2610
  call void @check(i1 %ok2610, ptr @btr_rm_join_name)
  store i32 2147483647, ptr @btr_rm_join_cell
  %r2611 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2611 = icmp eq i32 %r2611, 20
  %m2611 = load i32, ptr @btr_rm_join_cell
  %mok2611 = icmp eq i32 %m2611, 2147483646
  %ok2611 = and i1 %rok2611, %mok2611
  call void @check(i1 %ok2611, ptr @btr_rm_join_name)
  store i32 2147483647, ptr @btr_rm_join_cell
  %r2612 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2612 = icmp eq i32 %r2612, 20
  %m2612 = load i32, ptr @btr_rm_join_cell
  %mok2612 = icmp eq i32 %m2612, 2147483643
  %ok2612 = and i1 %rok2612, %mok2612
  call void @check(i1 %ok2612, ptr @btr_rm_join_name)
  store i32 2147483647, ptr @btr_rm_join_cell
  %r2613 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2613 = icmp eq i32 %r2613, 20
  %m2613 = load i32, ptr @btr_rm_join_cell
  %mok2613 = icmp eq i32 %m2613, 2147483646
  %ok2613 = and i1 %rok2613, %mok2613
  call void @check(i1 %ok2613, ptr @btr_rm_join_name)
  store i32 2147483647, ptr @btr_rm_join_cell
  %r2614 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2614 = icmp eq i32 %r2614, 20
  %m2614 = load i32, ptr @btr_rm_join_cell
  %mok2614 = icmp eq i32 %m2614, 2147483646
  %ok2614 = and i1 %rok2614, %mok2614
  call void @check(i1 %ok2614, ptr @btr_rm_join_name)
  store i32 2147483647, ptr @btr_rm_join_cell
  %r2615 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2615 = icmp eq i32 %r2615, 10
  %m2615 = load i32, ptr @btr_rm_join_cell
  %mok2615 = icmp eq i32 %m2615, 2147483647
  %ok2615 = and i1 %rok2615, %mok2615
  call void @check(i1 %ok2615, ptr @btr_rm_join_name)
  store i32 2147483647, ptr @btr_rm_join_cell
  %r2616 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2616 = icmp eq i32 %r2616, 20
  %m2616 = load i32, ptr @btr_rm_join_cell
  %mok2616 = icmp eq i32 %m2616, 2147483645
  %ok2616 = and i1 %rok2616, %mok2616
  call void @check(i1 %ok2616, ptr @btr_rm_join_name)
  store i32 -2147483648, ptr @btr_rm_join_cell
  %r2617 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2617 = icmp eq i32 %r2617, 10
  %m2617 = load i32, ptr @btr_rm_join_cell
  %mok2617 = icmp eq i32 %m2617, -2147483648
  %ok2617 = and i1 %rok2617, %mok2617
  call void @check(i1 %ok2617, ptr @btr_rm_join_name)
  store i32 -2147483648, ptr @btr_rm_join_cell
  %r2618 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2618 = icmp eq i32 %r2618, 10
  %m2618 = load i32, ptr @btr_rm_join_cell
  %mok2618 = icmp eq i32 %m2618, -2147483648
  %ok2618 = and i1 %rok2618, %mok2618
  call void @check(i1 %ok2618, ptr @btr_rm_join_name)
  store i32 -2147483648, ptr @btr_rm_join_cell
  %r2619 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2619 = icmp eq i32 %r2619, 10
  %m2619 = load i32, ptr @btr_rm_join_cell
  %mok2619 = icmp eq i32 %m2619, -2147483648
  %ok2619 = and i1 %rok2619, %mok2619
  call void @check(i1 %ok2619, ptr @btr_rm_join_name)
  store i32 -2147483648, ptr @btr_rm_join_cell
  %r2620 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2620 = icmp eq i32 %r2620, 10
  %m2620 = load i32, ptr @btr_rm_join_cell
  %mok2620 = icmp eq i32 %m2620, -2147483648
  %ok2620 = and i1 %rok2620, %mok2620
  call void @check(i1 %ok2620, ptr @btr_rm_join_name)
  store i32 -2147483648, ptr @btr_rm_join_cell
  %r2621 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2621 = icmp eq i32 %r2621, 20
  %m2621 = load i32, ptr @btr_rm_join_cell
  %mok2621 = icmp eq i32 %m2621, 0
  %ok2621 = and i1 %rok2621, %mok2621
  call void @check(i1 %ok2621, ptr @btr_rm_join_name)
  store i32 -2147483648, ptr @btr_rm_join_cell
  %r2622 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2622 = icmp eq i32 %r2622, 10
  %m2622 = load i32, ptr @btr_rm_join_cell
  %mok2622 = icmp eq i32 %m2622, -2147483648
  %ok2622 = and i1 %rok2622, %mok2622
  call void @check(i1 %ok2622, ptr @btr_rm_join_name)
  store i32 -2147483647, ptr @btr_rm_join_cell
  %r2623 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2623 = icmp eq i32 %r2623, 20
  %m2623 = load i32, ptr @btr_rm_join_cell
  %mok2623 = icmp eq i32 %m2623, -2147483648
  %ok2623 = and i1 %rok2623, %mok2623
  call void @check(i1 %ok2623, ptr @btr_rm_join_name)
  store i32 -2147483647, ptr @btr_rm_join_cell
  %r2624 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2624 = icmp eq i32 %r2624, 10
  %m2624 = load i32, ptr @btr_rm_join_cell
  %mok2624 = icmp eq i32 %m2624, -2147483647
  %ok2624 = and i1 %rok2624, %mok2624
  call void @check(i1 %ok2624, ptr @btr_rm_join_name)
  store i32 -2147483647, ptr @btr_rm_join_cell
  %r2625 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2625 = icmp eq i32 %r2625, 20
  %m2625 = load i32, ptr @btr_rm_join_cell
  %mok2625 = icmp eq i32 %m2625, -2147483648
  %ok2625 = and i1 %rok2625, %mok2625
  call void @check(i1 %ok2625, ptr @btr_rm_join_name)
  store i32 -2147483647, ptr @btr_rm_join_cell
  %r2626 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2626 = icmp eq i32 %r2626, 20
  %m2626 = load i32, ptr @btr_rm_join_cell
  %mok2626 = icmp eq i32 %m2626, -2147483648
  %ok2626 = and i1 %rok2626, %mok2626
  call void @check(i1 %ok2626, ptr @btr_rm_join_name)
  store i32 -2147483647, ptr @btr_rm_join_cell
  %r2627 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2627 = icmp eq i32 %r2627, 20
  %m2627 = load i32, ptr @btr_rm_join_cell
  %mok2627 = icmp eq i32 %m2627, 1
  %ok2627 = and i1 %rok2627, %mok2627
  call void @check(i1 %ok2627, ptr @btr_rm_join_name)
  store i32 -2147483647, ptr @btr_rm_join_cell
  %r2628 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2628 = icmp eq i32 %r2628, 10
  %m2628 = load i32, ptr @btr_rm_join_cell
  %mok2628 = icmp eq i32 %m2628, -2147483647
  %ok2628 = and i1 %rok2628, %mok2628
  call void @check(i1 %ok2628, ptr @btr_rm_join_name)
  store i32 -1, ptr @btr_rm_join_cell
  %r2629 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 0, i1 false)
  %rok2629 = icmp eq i32 %r2629, 20
  %m2629 = load i32, ptr @btr_rm_join_cell
  %mok2629 = icmp eq i32 %m2629, -2
  %ok2629 = and i1 %rok2629, %mok2629
  call void @check(i1 %ok2629, ptr @btr_rm_join_name)
  store i32 -1, ptr @btr_rm_join_cell
  %r2630 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2, i1 true)
  %rok2630 = icmp eq i32 %r2630, 20
  %m2630 = load i32, ptr @btr_rm_join_cell
  %mok2630 = icmp eq i32 %m2630, -5
  %ok2630 = and i1 %rok2630, %mok2630
  call void @check(i1 %ok2630, ptr @btr_rm_join_name)
  store i32 -1, ptr @btr_rm_join_cell
  %r2631 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 32, i1 false)
  %rok2631 = icmp eq i32 %r2631, 20
  %m2631 = load i32, ptr @btr_rm_join_cell
  %mok2631 = icmp eq i32 %m2631, -2
  %ok2631 = and i1 %rok2631, %mok2631
  call void @check(i1 %ok2631, ptr @btr_rm_join_name)
  store i32 -1, ptr @btr_rm_join_cell
  %r2632 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 512, i1 true)
  %rok2632 = icmp eq i32 %r2632, 20
  %m2632 = load i32, ptr @btr_rm_join_cell
  %mok2632 = icmp eq i32 %m2632, -2
  %ok2632 = and i1 %rok2632, %mok2632
  call void @check(i1 %ok2632, ptr @btr_rm_join_name)
  store i32 -1, ptr @btr_rm_join_cell
  %r2633 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 2147483647, i1 false)
  %rok2633 = icmp eq i32 %r2633, 20
  %m2633 = load i32, ptr @btr_rm_join_cell
  %mok2633 = icmp eq i32 %m2633, 2147483647
  %ok2633 = and i1 %rok2633, %mok2633
  call void @check(i1 %ok2633, ptr @btr_rm_join_name)
  store i32 -1, ptr @btr_rm_join_cell
  %r2634 = call i32 @btr_rm_join(ptr @btr_rm_join_cell, i32 -2147483647, i1 true)
  %rok2634 = icmp eq i32 %r2634, 20
  %m2634 = load i32, ptr @btr_rm_join_cell
  %mok2634 = icmp eq i32 %m2634, -3
  %ok2634 = and i1 %rok2634, %mok2634
  call void @check(i1 %ok2634, ptr @btr_rm_join_name)
  store i32 0, ptr @btr_rm_byte_cell
  %r2635 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2635 = icmp eq i32 %r2635, 10
  %m2635 = load i32, ptr @btr_rm_byte_cell
  %mok2635 = icmp eq i32 %m2635, 0
  %ok2635 = and i1 %rok2635, %mok2635
  call void @check(i1 %ok2635, ptr @btr_rm_byte_name)
  store i32 0, ptr @btr_rm_byte_cell
  %r2636 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2636 = icmp eq i32 %r2636, 10
  %m2636 = load i32, ptr @btr_rm_byte_cell
  %mok2636 = icmp eq i32 %m2636, 0
  %ok2636 = and i1 %rok2636, %mok2636
  call void @check(i1 %ok2636, ptr @btr_rm_byte_name)
  store i32 0, ptr @btr_rm_byte_cell
  %r2637 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2637 = icmp eq i32 %r2637, 10
  %m2637 = load i32, ptr @btr_rm_byte_cell
  %mok2637 = icmp eq i32 %m2637, 0
  %ok2637 = and i1 %rok2637, %mok2637
  call void @check(i1 %ok2637, ptr @btr_rm_byte_name)
  store i32 0, ptr @btr_rm_byte_cell
  %r2638 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2638 = icmp eq i32 %r2638, 10
  %m2638 = load i32, ptr @btr_rm_byte_cell
  %mok2638 = icmp eq i32 %m2638, 0
  %ok2638 = and i1 %rok2638, %mok2638
  call void @check(i1 %ok2638, ptr @btr_rm_byte_name)
  store i32 0, ptr @btr_rm_byte_cell
  %r2639 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2639 = icmp eq i32 %r2639, 10
  %m2639 = load i32, ptr @btr_rm_byte_cell
  %mok2639 = icmp eq i32 %m2639, 0
  %ok2639 = and i1 %rok2639, %mok2639
  call void @check(i1 %ok2639, ptr @btr_rm_byte_name)
  store i32 0, ptr @btr_rm_byte_cell
  %r2640 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2640 = icmp eq i32 %r2640, 10
  %m2640 = load i32, ptr @btr_rm_byte_cell
  %mok2640 = icmp eq i32 %m2640, 0
  %ok2640 = and i1 %rok2640, %mok2640
  call void @check(i1 %ok2640, ptr @btr_rm_byte_name)
  store i32 1, ptr @btr_rm_byte_cell
  %r2641 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2641 = icmp eq i32 %r2641, 20
  %m2641 = load i32, ptr @btr_rm_byte_cell
  %mok2641 = icmp eq i32 %m2641, 0
  %ok2641 = and i1 %rok2641, %mok2641
  call void @check(i1 %ok2641, ptr @btr_rm_byte_name)
  store i32 1, ptr @btr_rm_byte_cell
  %r2642 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2642 = icmp eq i32 %r2642, 10
  %m2642 = load i32, ptr @btr_rm_byte_cell
  %mok2642 = icmp eq i32 %m2642, 1
  %ok2642 = and i1 %rok2642, %mok2642
  call void @check(i1 %ok2642, ptr @btr_rm_byte_name)
  store i32 1, ptr @btr_rm_byte_cell
  %r2643 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2643 = icmp eq i32 %r2643, 20
  %m2643 = load i32, ptr @btr_rm_byte_cell
  %mok2643 = icmp eq i32 %m2643, 0
  %ok2643 = and i1 %rok2643, %mok2643
  call void @check(i1 %ok2643, ptr @btr_rm_byte_name)
  store i32 1, ptr @btr_rm_byte_cell
  %r2644 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2644 = icmp eq i32 %r2644, 20
  %m2644 = load i32, ptr @btr_rm_byte_cell
  %mok2644 = icmp eq i32 %m2644, 0
  %ok2644 = and i1 %rok2644, %mok2644
  call void @check(i1 %ok2644, ptr @btr_rm_byte_name)
  store i32 1, ptr @btr_rm_byte_cell
  %r2645 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2645 = icmp eq i32 %r2645, 10
  %m2645 = load i32, ptr @btr_rm_byte_cell
  %mok2645 = icmp eq i32 %m2645, 1
  %ok2645 = and i1 %rok2645, %mok2645
  call void @check(i1 %ok2645, ptr @btr_rm_byte_name)
  store i32 1, ptr @btr_rm_byte_cell
  %r2646 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2646 = icmp eq i32 %r2646, 10
  %m2646 = load i32, ptr @btr_rm_byte_cell
  %mok2646 = icmp eq i32 %m2646, 1
  %ok2646 = and i1 %rok2646, %mok2646
  call void @check(i1 %ok2646, ptr @btr_rm_byte_name)
  store i32 2, ptr @btr_rm_byte_cell
  %r2647 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2647 = icmp eq i32 %r2647, 10
  %m2647 = load i32, ptr @btr_rm_byte_cell
  %mok2647 = icmp eq i32 %m2647, 2
  %ok2647 = and i1 %rok2647, %mok2647
  call void @check(i1 %ok2647, ptr @btr_rm_byte_name)
  store i32 2, ptr @btr_rm_byte_cell
  %r2648 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2648 = icmp eq i32 %r2648, 10
  %m2648 = load i32, ptr @btr_rm_byte_cell
  %mok2648 = icmp eq i32 %m2648, 2
  %ok2648 = and i1 %rok2648, %mok2648
  call void @check(i1 %ok2648, ptr @btr_rm_byte_name)
  store i32 2, ptr @btr_rm_byte_cell
  %r2649 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2649 = icmp eq i32 %r2649, 10
  %m2649 = load i32, ptr @btr_rm_byte_cell
  %mok2649 = icmp eq i32 %m2649, 2
  %ok2649 = and i1 %rok2649, %mok2649
  call void @check(i1 %ok2649, ptr @btr_rm_byte_name)
  store i32 2, ptr @btr_rm_byte_cell
  %r2650 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2650 = icmp eq i32 %r2650, 10
  %m2650 = load i32, ptr @btr_rm_byte_cell
  %mok2650 = icmp eq i32 %m2650, 2
  %ok2650 = and i1 %rok2650, %mok2650
  call void @check(i1 %ok2650, ptr @btr_rm_byte_name)
  store i32 2, ptr @btr_rm_byte_cell
  %r2651 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2651 = icmp eq i32 %r2651, 10
  %m2651 = load i32, ptr @btr_rm_byte_cell
  %mok2651 = icmp eq i32 %m2651, 2
  %ok2651 = and i1 %rok2651, %mok2651
  call void @check(i1 %ok2651, ptr @btr_rm_byte_name)
  store i32 2, ptr @btr_rm_byte_cell
  %r2652 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2652 = icmp eq i32 %r2652, 20
  %m2652 = load i32, ptr @btr_rm_byte_cell
  %mok2652 = icmp eq i32 %m2652, 0
  %ok2652 = and i1 %rok2652, %mok2652
  call void @check(i1 %ok2652, ptr @btr_rm_byte_name)
  store i32 5, ptr @btr_rm_byte_cell
  %r2653 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2653 = icmp eq i32 %r2653, 20
  %m2653 = load i32, ptr @btr_rm_byte_cell
  %mok2653 = icmp eq i32 %m2653, 4
  %ok2653 = and i1 %rok2653, %mok2653
  call void @check(i1 %ok2653, ptr @btr_rm_byte_name)
  store i32 5, ptr @btr_rm_byte_cell
  %r2654 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2654 = icmp eq i32 %r2654, 20
  %m2654 = load i32, ptr @btr_rm_byte_cell
  %mok2654 = icmp eq i32 %m2654, 1
  %ok2654 = and i1 %rok2654, %mok2654
  call void @check(i1 %ok2654, ptr @btr_rm_byte_name)
  store i32 5, ptr @btr_rm_byte_cell
  %r2655 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2655 = icmp eq i32 %r2655, 20
  %m2655 = load i32, ptr @btr_rm_byte_cell
  %mok2655 = icmp eq i32 %m2655, 4
  %ok2655 = and i1 %rok2655, %mok2655
  call void @check(i1 %ok2655, ptr @btr_rm_byte_name)
  store i32 5, ptr @btr_rm_byte_cell
  %r2656 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2656 = icmp eq i32 %r2656, 20
  %m2656 = load i32, ptr @btr_rm_byte_cell
  %mok2656 = icmp eq i32 %m2656, 4
  %ok2656 = and i1 %rok2656, %mok2656
  call void @check(i1 %ok2656, ptr @btr_rm_byte_name)
  store i32 5, ptr @btr_rm_byte_cell
  %r2657 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2657 = icmp eq i32 %r2657, 10
  %m2657 = load i32, ptr @btr_rm_byte_cell
  %mok2657 = icmp eq i32 %m2657, 5
  %ok2657 = and i1 %rok2657, %mok2657
  call void @check(i1 %ok2657, ptr @btr_rm_byte_name)
  store i32 5, ptr @btr_rm_byte_cell
  %r2658 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2658 = icmp eq i32 %r2658, 10
  %m2658 = load i32, ptr @btr_rm_byte_cell
  %mok2658 = icmp eq i32 %m2658, 5
  %ok2658 = and i1 %rok2658, %mok2658
  call void @check(i1 %ok2658, ptr @btr_rm_byte_name)
  store i32 32, ptr @btr_rm_byte_cell
  %r2659 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2659 = icmp eq i32 %r2659, 10
  %m2659 = load i32, ptr @btr_rm_byte_cell
  %mok2659 = icmp eq i32 %m2659, 32
  %ok2659 = and i1 %rok2659, %mok2659
  call void @check(i1 %ok2659, ptr @btr_rm_byte_name)
  store i32 32, ptr @btr_rm_byte_cell
  %r2660 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2660 = icmp eq i32 %r2660, 10
  %m2660 = load i32, ptr @btr_rm_byte_cell
  %mok2660 = icmp eq i32 %m2660, 32
  %ok2660 = and i1 %rok2660, %mok2660
  call void @check(i1 %ok2660, ptr @btr_rm_byte_name)
  store i32 32, ptr @btr_rm_byte_cell
  %r2661 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2661 = icmp eq i32 %r2661, 10
  %m2661 = load i32, ptr @btr_rm_byte_cell
  %mok2661 = icmp eq i32 %m2661, 32
  %ok2661 = and i1 %rok2661, %mok2661
  call void @check(i1 %ok2661, ptr @btr_rm_byte_name)
  store i32 32, ptr @btr_rm_byte_cell
  %r2662 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2662 = icmp eq i32 %r2662, 10
  %m2662 = load i32, ptr @btr_rm_byte_cell
  %mok2662 = icmp eq i32 %m2662, 32
  %ok2662 = and i1 %rok2662, %mok2662
  call void @check(i1 %ok2662, ptr @btr_rm_byte_name)
  store i32 32, ptr @btr_rm_byte_cell
  %r2663 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2663 = icmp eq i32 %r2663, 10
  %m2663 = load i32, ptr @btr_rm_byte_cell
  %mok2663 = icmp eq i32 %m2663, 32
  %ok2663 = and i1 %rok2663, %mok2663
  call void @check(i1 %ok2663, ptr @btr_rm_byte_name)
  store i32 32, ptr @btr_rm_byte_cell
  %r2664 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2664 = icmp eq i32 %r2664, 10
  %m2664 = load i32, ptr @btr_rm_byte_cell
  %mok2664 = icmp eq i32 %m2664, 32
  %ok2664 = and i1 %rok2664, %mok2664
  call void @check(i1 %ok2664, ptr @btr_rm_byte_name)
  store i32 35, ptr @btr_rm_byte_cell
  %r2665 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2665 = icmp eq i32 %r2665, 20
  %m2665 = load i32, ptr @btr_rm_byte_cell
  %mok2665 = icmp eq i32 %m2665, 34
  %ok2665 = and i1 %rok2665, %mok2665
  call void @check(i1 %ok2665, ptr @btr_rm_byte_name)
  store i32 35, ptr @btr_rm_byte_cell
  %r2666 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2666 = icmp eq i32 %r2666, 10
  %m2666 = load i32, ptr @btr_rm_byte_cell
  %mok2666 = icmp eq i32 %m2666, 35
  %ok2666 = and i1 %rok2666, %mok2666
  call void @check(i1 %ok2666, ptr @btr_rm_byte_name)
  store i32 35, ptr @btr_rm_byte_cell
  %r2667 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2667 = icmp eq i32 %r2667, 20
  %m2667 = load i32, ptr @btr_rm_byte_cell
  %mok2667 = icmp eq i32 %m2667, 34
  %ok2667 = and i1 %rok2667, %mok2667
  call void @check(i1 %ok2667, ptr @btr_rm_byte_name)
  store i32 35, ptr @btr_rm_byte_cell
  %r2668 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2668 = icmp eq i32 %r2668, 20
  %m2668 = load i32, ptr @btr_rm_byte_cell
  %mok2668 = icmp eq i32 %m2668, 34
  %ok2668 = and i1 %rok2668, %mok2668
  call void @check(i1 %ok2668, ptr @btr_rm_byte_name)
  store i32 35, ptr @btr_rm_byte_cell
  %r2669 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2669 = icmp eq i32 %r2669, 10
  %m2669 = load i32, ptr @btr_rm_byte_cell
  %mok2669 = icmp eq i32 %m2669, 35
  %ok2669 = and i1 %rok2669, %mok2669
  call void @check(i1 %ok2669, ptr @btr_rm_byte_name)
  store i32 35, ptr @btr_rm_byte_cell
  %r2670 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2670 = icmp eq i32 %r2670, 20
  %m2670 = load i32, ptr @btr_rm_byte_cell
  %mok2670 = icmp eq i32 %m2670, 33
  %ok2670 = and i1 %rok2670, %mok2670
  call void @check(i1 %ok2670, ptr @btr_rm_byte_name)
  store i32 512, ptr @btr_rm_byte_cell
  %r2671 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2671 = icmp eq i32 %r2671, 10
  %m2671 = load i32, ptr @btr_rm_byte_cell
  %mok2671 = icmp eq i32 %m2671, 512
  %ok2671 = and i1 %rok2671, %mok2671
  call void @check(i1 %ok2671, ptr @btr_rm_byte_name)
  store i32 512, ptr @btr_rm_byte_cell
  %r2672 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2672 = icmp eq i32 %r2672, 10
  %m2672 = load i32, ptr @btr_rm_byte_cell
  %mok2672 = icmp eq i32 %m2672, 512
  %ok2672 = and i1 %rok2672, %mok2672
  call void @check(i1 %ok2672, ptr @btr_rm_byte_name)
  store i32 512, ptr @btr_rm_byte_cell
  %r2673 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2673 = icmp eq i32 %r2673, 10
  %m2673 = load i32, ptr @btr_rm_byte_cell
  %mok2673 = icmp eq i32 %m2673, 512
  %ok2673 = and i1 %rok2673, %mok2673
  call void @check(i1 %ok2673, ptr @btr_rm_byte_name)
  store i32 512, ptr @btr_rm_byte_cell
  %r2674 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2674 = icmp eq i32 %r2674, 10
  %m2674 = load i32, ptr @btr_rm_byte_cell
  %mok2674 = icmp eq i32 %m2674, 512
  %ok2674 = and i1 %rok2674, %mok2674
  call void @check(i1 %ok2674, ptr @btr_rm_byte_name)
  store i32 512, ptr @btr_rm_byte_cell
  %r2675 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2675 = icmp eq i32 %r2675, 10
  %m2675 = load i32, ptr @btr_rm_byte_cell
  %mok2675 = icmp eq i32 %m2675, 512
  %ok2675 = and i1 %rok2675, %mok2675
  call void @check(i1 %ok2675, ptr @btr_rm_byte_name)
  store i32 512, ptr @btr_rm_byte_cell
  %r2676 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2676 = icmp eq i32 %r2676, 10
  %m2676 = load i32, ptr @btr_rm_byte_cell
  %mok2676 = icmp eq i32 %m2676, 512
  %ok2676 = and i1 %rok2676, %mok2676
  call void @check(i1 %ok2676, ptr @btr_rm_byte_name)
  store i32 65536, ptr @btr_rm_byte_cell
  %r2677 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2677 = icmp eq i32 %r2677, 10
  %m2677 = load i32, ptr @btr_rm_byte_cell
  %mok2677 = icmp eq i32 %m2677, 65536
  %ok2677 = and i1 %rok2677, %mok2677
  call void @check(i1 %ok2677, ptr @btr_rm_byte_name)
  store i32 65536, ptr @btr_rm_byte_cell
  %r2678 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2678 = icmp eq i32 %r2678, 10
  %m2678 = load i32, ptr @btr_rm_byte_cell
  %mok2678 = icmp eq i32 %m2678, 65536
  %ok2678 = and i1 %rok2678, %mok2678
  call void @check(i1 %ok2678, ptr @btr_rm_byte_name)
  store i32 65536, ptr @btr_rm_byte_cell
  %r2679 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2679 = icmp eq i32 %r2679, 10
  %m2679 = load i32, ptr @btr_rm_byte_cell
  %mok2679 = icmp eq i32 %m2679, 65536
  %ok2679 = and i1 %rok2679, %mok2679
  call void @check(i1 %ok2679, ptr @btr_rm_byte_name)
  store i32 65536, ptr @btr_rm_byte_cell
  %r2680 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2680 = icmp eq i32 %r2680, 10
  %m2680 = load i32, ptr @btr_rm_byte_cell
  %mok2680 = icmp eq i32 %m2680, 65536
  %ok2680 = and i1 %rok2680, %mok2680
  call void @check(i1 %ok2680, ptr @btr_rm_byte_name)
  store i32 65536, ptr @btr_rm_byte_cell
  %r2681 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2681 = icmp eq i32 %r2681, 10
  %m2681 = load i32, ptr @btr_rm_byte_cell
  %mok2681 = icmp eq i32 %m2681, 65536
  %ok2681 = and i1 %rok2681, %mok2681
  call void @check(i1 %ok2681, ptr @btr_rm_byte_name)
  store i32 65536, ptr @btr_rm_byte_cell
  %r2682 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2682 = icmp eq i32 %r2682, 10
  %m2682 = load i32, ptr @btr_rm_byte_cell
  %mok2682 = icmp eq i32 %m2682, 65536
  %ok2682 = and i1 %rok2682, %mok2682
  call void @check(i1 %ok2682, ptr @btr_rm_byte_name)
  store i32 2147483647, ptr @btr_rm_byte_cell
  %r2683 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2683 = icmp eq i32 %r2683, 20
  %m2683 = load i32, ptr @btr_rm_byte_cell
  %mok2683 = icmp eq i32 %m2683, 2147483646
  %ok2683 = and i1 %rok2683, %mok2683
  call void @check(i1 %ok2683, ptr @btr_rm_byte_name)
  store i32 2147483647, ptr @btr_rm_byte_cell
  %r2684 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2684 = icmp eq i32 %r2684, 20
  %m2684 = load i32, ptr @btr_rm_byte_cell
  %mok2684 = icmp eq i32 %m2684, 2147483643
  %ok2684 = and i1 %rok2684, %mok2684
  call void @check(i1 %ok2684, ptr @btr_rm_byte_name)
  store i32 2147483647, ptr @btr_rm_byte_cell
  %r2685 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2685 = icmp eq i32 %r2685, 20
  %m2685 = load i32, ptr @btr_rm_byte_cell
  %mok2685 = icmp eq i32 %m2685, 2147483646
  %ok2685 = and i1 %rok2685, %mok2685
  call void @check(i1 %ok2685, ptr @btr_rm_byte_name)
  store i32 2147483647, ptr @btr_rm_byte_cell
  %r2686 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2686 = icmp eq i32 %r2686, 20
  %m2686 = load i32, ptr @btr_rm_byte_cell
  %mok2686 = icmp eq i32 %m2686, 2147483646
  %ok2686 = and i1 %rok2686, %mok2686
  call void @check(i1 %ok2686, ptr @btr_rm_byte_name)
  store i32 2147483647, ptr @btr_rm_byte_cell
  %r2687 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2687 = icmp eq i32 %r2687, 10
  %m2687 = load i32, ptr @btr_rm_byte_cell
  %mok2687 = icmp eq i32 %m2687, 2147483647
  %ok2687 = and i1 %rok2687, %mok2687
  call void @check(i1 %ok2687, ptr @btr_rm_byte_name)
  store i32 2147483647, ptr @btr_rm_byte_cell
  %r2688 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2688 = icmp eq i32 %r2688, 20
  %m2688 = load i32, ptr @btr_rm_byte_cell
  %mok2688 = icmp eq i32 %m2688, 2147483645
  %ok2688 = and i1 %rok2688, %mok2688
  call void @check(i1 %ok2688, ptr @btr_rm_byte_name)
  store i32 -2147483648, ptr @btr_rm_byte_cell
  %r2689 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2689 = icmp eq i32 %r2689, 10
  %m2689 = load i32, ptr @btr_rm_byte_cell
  %mok2689 = icmp eq i32 %m2689, -2147483648
  %ok2689 = and i1 %rok2689, %mok2689
  call void @check(i1 %ok2689, ptr @btr_rm_byte_name)
  store i32 -2147483648, ptr @btr_rm_byte_cell
  %r2690 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2690 = icmp eq i32 %r2690, 10
  %m2690 = load i32, ptr @btr_rm_byte_cell
  %mok2690 = icmp eq i32 %m2690, -2147483648
  %ok2690 = and i1 %rok2690, %mok2690
  call void @check(i1 %ok2690, ptr @btr_rm_byte_name)
  store i32 -2147483648, ptr @btr_rm_byte_cell
  %r2691 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2691 = icmp eq i32 %r2691, 10
  %m2691 = load i32, ptr @btr_rm_byte_cell
  %mok2691 = icmp eq i32 %m2691, -2147483648
  %ok2691 = and i1 %rok2691, %mok2691
  call void @check(i1 %ok2691, ptr @btr_rm_byte_name)
  store i32 -2147483648, ptr @btr_rm_byte_cell
  %r2692 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2692 = icmp eq i32 %r2692, 10
  %m2692 = load i32, ptr @btr_rm_byte_cell
  %mok2692 = icmp eq i32 %m2692, -2147483648
  %ok2692 = and i1 %rok2692, %mok2692
  call void @check(i1 %ok2692, ptr @btr_rm_byte_name)
  store i32 -2147483648, ptr @btr_rm_byte_cell
  %r2693 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2693 = icmp eq i32 %r2693, 20
  %m2693 = load i32, ptr @btr_rm_byte_cell
  %mok2693 = icmp eq i32 %m2693, 0
  %ok2693 = and i1 %rok2693, %mok2693
  call void @check(i1 %ok2693, ptr @btr_rm_byte_name)
  store i32 -2147483648, ptr @btr_rm_byte_cell
  %r2694 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2694 = icmp eq i32 %r2694, 10
  %m2694 = load i32, ptr @btr_rm_byte_cell
  %mok2694 = icmp eq i32 %m2694, -2147483648
  %ok2694 = and i1 %rok2694, %mok2694
  call void @check(i1 %ok2694, ptr @btr_rm_byte_name)
  store i32 -2147483647, ptr @btr_rm_byte_cell
  %r2695 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2695 = icmp eq i32 %r2695, 20
  %m2695 = load i32, ptr @btr_rm_byte_cell
  %mok2695 = icmp eq i32 %m2695, -2147483648
  %ok2695 = and i1 %rok2695, %mok2695
  call void @check(i1 %ok2695, ptr @btr_rm_byte_name)
  store i32 -2147483647, ptr @btr_rm_byte_cell
  %r2696 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2696 = icmp eq i32 %r2696, 10
  %m2696 = load i32, ptr @btr_rm_byte_cell
  %mok2696 = icmp eq i32 %m2696, -2147483647
  %ok2696 = and i1 %rok2696, %mok2696
  call void @check(i1 %ok2696, ptr @btr_rm_byte_name)
  store i32 -2147483647, ptr @btr_rm_byte_cell
  %r2697 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2697 = icmp eq i32 %r2697, 20
  %m2697 = load i32, ptr @btr_rm_byte_cell
  %mok2697 = icmp eq i32 %m2697, -2147483648
  %ok2697 = and i1 %rok2697, %mok2697
  call void @check(i1 %ok2697, ptr @btr_rm_byte_name)
  store i32 -2147483647, ptr @btr_rm_byte_cell
  %r2698 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2698 = icmp eq i32 %r2698, 20
  %m2698 = load i32, ptr @btr_rm_byte_cell
  %mok2698 = icmp eq i32 %m2698, -2147483648
  %ok2698 = and i1 %rok2698, %mok2698
  call void @check(i1 %ok2698, ptr @btr_rm_byte_name)
  store i32 -2147483647, ptr @btr_rm_byte_cell
  %r2699 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2699 = icmp eq i32 %r2699, 20
  %m2699 = load i32, ptr @btr_rm_byte_cell
  %mok2699 = icmp eq i32 %m2699, 1
  %ok2699 = and i1 %rok2699, %mok2699
  call void @check(i1 %ok2699, ptr @btr_rm_byte_name)
  store i32 -2147483647, ptr @btr_rm_byte_cell
  %r2700 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2700 = icmp eq i32 %r2700, 10
  %m2700 = load i32, ptr @btr_rm_byte_cell
  %mok2700 = icmp eq i32 %m2700, -2147483647
  %ok2700 = and i1 %rok2700, %mok2700
  call void @check(i1 %ok2700, ptr @btr_rm_byte_name)
  store i32 -1, ptr @btr_rm_byte_cell
  %r2701 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 0, i1 false)
  %rok2701 = icmp eq i32 %r2701, 20
  %m2701 = load i32, ptr @btr_rm_byte_cell
  %mok2701 = icmp eq i32 %m2701, -2
  %ok2701 = and i1 %rok2701, %mok2701
  call void @check(i1 %ok2701, ptr @btr_rm_byte_name)
  store i32 -1, ptr @btr_rm_byte_cell
  %r2702 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2, i1 true)
  %rok2702 = icmp eq i32 %r2702, 20
  %m2702 = load i32, ptr @btr_rm_byte_cell
  %mok2702 = icmp eq i32 %m2702, -5
  %ok2702 = and i1 %rok2702, %mok2702
  call void @check(i1 %ok2702, ptr @btr_rm_byte_name)
  store i32 -1, ptr @btr_rm_byte_cell
  %r2703 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 32, i1 false)
  %rok2703 = icmp eq i32 %r2703, 20
  %m2703 = load i32, ptr @btr_rm_byte_cell
  %mok2703 = icmp eq i32 %m2703, -2
  %ok2703 = and i1 %rok2703, %mok2703
  call void @check(i1 %ok2703, ptr @btr_rm_byte_name)
  store i32 -1, ptr @btr_rm_byte_cell
  %r2704 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 512, i1 true)
  %rok2704 = icmp eq i32 %r2704, 20
  %m2704 = load i32, ptr @btr_rm_byte_cell
  %mok2704 = icmp eq i32 %m2704, -2
  %ok2704 = and i1 %rok2704, %mok2704
  call void @check(i1 %ok2704, ptr @btr_rm_byte_name)
  store i32 -1, ptr @btr_rm_byte_cell
  %r2705 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 2147483647, i1 false)
  %rok2705 = icmp eq i32 %r2705, 20
  %m2705 = load i32, ptr @btr_rm_byte_cell
  %mok2705 = icmp eq i32 %m2705, 2147483647
  %ok2705 = and i1 %rok2705, %mok2705
  call void @check(i1 %ok2705, ptr @btr_rm_byte_name)
  store i32 -1, ptr @btr_rm_byte_cell
  %r2706 = call i32 @btr_rm_byte(ptr @btr_rm_byte_cell, i32 -2147483647, i1 true)
  %rok2706 = icmp eq i32 %r2706, 20
  %m2706 = load i32, ptr @btr_rm_byte_cell
  %mok2706 = icmp eq i32 %m2706, -3
  %ok2706 = and i1 %rok2706, %mok2706
  call void @check(i1 %ok2706, ptr @btr_rm_byte_name)
  store i16 0, ptr @btc_imm_call_cell
  %r2707 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2707 = icmp eq i32 %r2707, 20
  %m2707 = load i16, ptr @btc_imm_call_cell
  %mok2707 = icmp eq i16 %m2707, 512
  %ok2707 = and i1 %rok2707, %mok2707
  call void @check(i1 %ok2707, ptr @btc_imm_call_name)
  store i16 0, ptr @btc_imm_call_cell
  %r2708 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2708 = icmp eq i32 %r2708, 20
  %m2708 = load i16, ptr @btc_imm_call_cell
  %mok2708 = icmp eq i16 %m2708, 512
  %ok2708 = and i1 %rok2708, %mok2708
  call void @check(i1 %ok2708, ptr @btc_imm_call_name)
  store i16 0, ptr @btc_imm_call_cell
  %r2709 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2709 = icmp eq i32 %r2709, 20
  %m2709 = load i16, ptr @btc_imm_call_cell
  %mok2709 = icmp eq i16 %m2709, 512
  %ok2709 = and i1 %rok2709, %mok2709
  call void @check(i1 %ok2709, ptr @btc_imm_call_name)
  store i16 0, ptr @btc_imm_call_cell
  %r2710 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2710 = icmp eq i32 %r2710, 20
  %m2710 = load i16, ptr @btc_imm_call_cell
  %mok2710 = icmp eq i16 %m2710, 512
  %ok2710 = and i1 %rok2710, %mok2710
  call void @check(i1 %ok2710, ptr @btc_imm_call_name)
  store i16 0, ptr @btc_imm_call_cell
  %r2711 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2711 = icmp eq i32 %r2711, 20
  %m2711 = load i16, ptr @btc_imm_call_cell
  %mok2711 = icmp eq i16 %m2711, 512
  %ok2711 = and i1 %rok2711, %mok2711
  call void @check(i1 %ok2711, ptr @btc_imm_call_name)
  store i16 0, ptr @btc_imm_call_cell
  %r2712 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2712 = icmp eq i32 %r2712, 20
  %m2712 = load i16, ptr @btc_imm_call_cell
  %mok2712 = icmp eq i16 %m2712, 512
  %ok2712 = and i1 %rok2712, %mok2712
  call void @check(i1 %ok2712, ptr @btc_imm_call_name)
  store i16 1, ptr @btc_imm_call_cell
  %r2713 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2713 = icmp eq i32 %r2713, 20
  %m2713 = load i16, ptr @btc_imm_call_cell
  %mok2713 = icmp eq i16 %m2713, 513
  %ok2713 = and i1 %rok2713, %mok2713
  call void @check(i1 %ok2713, ptr @btc_imm_call_name)
  store i16 1, ptr @btc_imm_call_cell
  %r2714 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2714 = icmp eq i32 %r2714, 20
  %m2714 = load i16, ptr @btc_imm_call_cell
  %mok2714 = icmp eq i16 %m2714, 513
  %ok2714 = and i1 %rok2714, %mok2714
  call void @check(i1 %ok2714, ptr @btc_imm_call_name)
  store i16 1, ptr @btc_imm_call_cell
  %r2715 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2715 = icmp eq i32 %r2715, 20
  %m2715 = load i16, ptr @btc_imm_call_cell
  %mok2715 = icmp eq i16 %m2715, 513
  %ok2715 = and i1 %rok2715, %mok2715
  call void @check(i1 %ok2715, ptr @btc_imm_call_name)
  store i16 1, ptr @btc_imm_call_cell
  %r2716 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2716 = icmp eq i32 %r2716, 20
  %m2716 = load i16, ptr @btc_imm_call_cell
  %mok2716 = icmp eq i16 %m2716, 513
  %ok2716 = and i1 %rok2716, %mok2716
  call void @check(i1 %ok2716, ptr @btc_imm_call_name)
  store i16 1, ptr @btc_imm_call_cell
  %r2717 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2717 = icmp eq i32 %r2717, 20
  %m2717 = load i16, ptr @btc_imm_call_cell
  %mok2717 = icmp eq i16 %m2717, 513
  %ok2717 = and i1 %rok2717, %mok2717
  call void @check(i1 %ok2717, ptr @btc_imm_call_name)
  store i16 1, ptr @btc_imm_call_cell
  %r2718 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2718 = icmp eq i32 %r2718, 20
  %m2718 = load i16, ptr @btc_imm_call_cell
  %mok2718 = icmp eq i16 %m2718, 513
  %ok2718 = and i1 %rok2718, %mok2718
  call void @check(i1 %ok2718, ptr @btc_imm_call_name)
  store i16 2, ptr @btc_imm_call_cell
  %r2719 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2719 = icmp eq i32 %r2719, 20
  %m2719 = load i16, ptr @btc_imm_call_cell
  %mok2719 = icmp eq i16 %m2719, 514
  %ok2719 = and i1 %rok2719, %mok2719
  call void @check(i1 %ok2719, ptr @btc_imm_call_name)
  store i16 2, ptr @btc_imm_call_cell
  %r2720 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2720 = icmp eq i32 %r2720, 20
  %m2720 = load i16, ptr @btc_imm_call_cell
  %mok2720 = icmp eq i16 %m2720, 514
  %ok2720 = and i1 %rok2720, %mok2720
  call void @check(i1 %ok2720, ptr @btc_imm_call_name)
  store i16 2, ptr @btc_imm_call_cell
  %r2721 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2721 = icmp eq i32 %r2721, 20
  %m2721 = load i16, ptr @btc_imm_call_cell
  %mok2721 = icmp eq i16 %m2721, 514
  %ok2721 = and i1 %rok2721, %mok2721
  call void @check(i1 %ok2721, ptr @btc_imm_call_name)
  store i16 2, ptr @btc_imm_call_cell
  %r2722 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2722 = icmp eq i32 %r2722, 20
  %m2722 = load i16, ptr @btc_imm_call_cell
  %mok2722 = icmp eq i16 %m2722, 514
  %ok2722 = and i1 %rok2722, %mok2722
  call void @check(i1 %ok2722, ptr @btc_imm_call_name)
  store i16 2, ptr @btc_imm_call_cell
  %r2723 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2723 = icmp eq i32 %r2723, 20
  %m2723 = load i16, ptr @btc_imm_call_cell
  %mok2723 = icmp eq i16 %m2723, 514
  %ok2723 = and i1 %rok2723, %mok2723
  call void @check(i1 %ok2723, ptr @btc_imm_call_name)
  store i16 2, ptr @btc_imm_call_cell
  %r2724 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2724 = icmp eq i32 %r2724, 20
  %m2724 = load i16, ptr @btc_imm_call_cell
  %mok2724 = icmp eq i16 %m2724, 514
  %ok2724 = and i1 %rok2724, %mok2724
  call void @check(i1 %ok2724, ptr @btc_imm_call_name)
  store i16 5, ptr @btc_imm_call_cell
  %r2725 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2725 = icmp eq i32 %r2725, 20
  %m2725 = load i16, ptr @btc_imm_call_cell
  %mok2725 = icmp eq i16 %m2725, 517
  %ok2725 = and i1 %rok2725, %mok2725
  call void @check(i1 %ok2725, ptr @btc_imm_call_name)
  store i16 5, ptr @btc_imm_call_cell
  %r2726 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2726 = icmp eq i32 %r2726, 20
  %m2726 = load i16, ptr @btc_imm_call_cell
  %mok2726 = icmp eq i16 %m2726, 517
  %ok2726 = and i1 %rok2726, %mok2726
  call void @check(i1 %ok2726, ptr @btc_imm_call_name)
  store i16 5, ptr @btc_imm_call_cell
  %r2727 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2727 = icmp eq i32 %r2727, 20
  %m2727 = load i16, ptr @btc_imm_call_cell
  %mok2727 = icmp eq i16 %m2727, 517
  %ok2727 = and i1 %rok2727, %mok2727
  call void @check(i1 %ok2727, ptr @btc_imm_call_name)
  store i16 5, ptr @btc_imm_call_cell
  %r2728 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2728 = icmp eq i32 %r2728, 20
  %m2728 = load i16, ptr @btc_imm_call_cell
  %mok2728 = icmp eq i16 %m2728, 517
  %ok2728 = and i1 %rok2728, %mok2728
  call void @check(i1 %ok2728, ptr @btc_imm_call_name)
  store i16 5, ptr @btc_imm_call_cell
  %r2729 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2729 = icmp eq i32 %r2729, 20
  %m2729 = load i16, ptr @btc_imm_call_cell
  %mok2729 = icmp eq i16 %m2729, 517
  %ok2729 = and i1 %rok2729, %mok2729
  call void @check(i1 %ok2729, ptr @btc_imm_call_name)
  store i16 5, ptr @btc_imm_call_cell
  %r2730 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2730 = icmp eq i32 %r2730, 20
  %m2730 = load i16, ptr @btc_imm_call_cell
  %mok2730 = icmp eq i16 %m2730, 517
  %ok2730 = and i1 %rok2730, %mok2730
  call void @check(i1 %ok2730, ptr @btc_imm_call_name)
  store i16 32, ptr @btc_imm_call_cell
  %r2731 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2731 = icmp eq i32 %r2731, 20
  %m2731 = load i16, ptr @btc_imm_call_cell
  %mok2731 = icmp eq i16 %m2731, 544
  %ok2731 = and i1 %rok2731, %mok2731
  call void @check(i1 %ok2731, ptr @btc_imm_call_name)
  store i16 32, ptr @btc_imm_call_cell
  %r2732 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2732 = icmp eq i32 %r2732, 20
  %m2732 = load i16, ptr @btc_imm_call_cell
  %mok2732 = icmp eq i16 %m2732, 544
  %ok2732 = and i1 %rok2732, %mok2732
  call void @check(i1 %ok2732, ptr @btc_imm_call_name)
  store i16 32, ptr @btc_imm_call_cell
  %r2733 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2733 = icmp eq i32 %r2733, 20
  %m2733 = load i16, ptr @btc_imm_call_cell
  %mok2733 = icmp eq i16 %m2733, 544
  %ok2733 = and i1 %rok2733, %mok2733
  call void @check(i1 %ok2733, ptr @btc_imm_call_name)
  store i16 32, ptr @btc_imm_call_cell
  %r2734 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2734 = icmp eq i32 %r2734, 20
  %m2734 = load i16, ptr @btc_imm_call_cell
  %mok2734 = icmp eq i16 %m2734, 544
  %ok2734 = and i1 %rok2734, %mok2734
  call void @check(i1 %ok2734, ptr @btc_imm_call_name)
  store i16 32, ptr @btc_imm_call_cell
  %r2735 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2735 = icmp eq i32 %r2735, 20
  %m2735 = load i16, ptr @btc_imm_call_cell
  %mok2735 = icmp eq i16 %m2735, 544
  %ok2735 = and i1 %rok2735, %mok2735
  call void @check(i1 %ok2735, ptr @btc_imm_call_name)
  store i16 32, ptr @btc_imm_call_cell
  %r2736 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2736 = icmp eq i32 %r2736, 20
  %m2736 = load i16, ptr @btc_imm_call_cell
  %mok2736 = icmp eq i16 %m2736, 544
  %ok2736 = and i1 %rok2736, %mok2736
  call void @check(i1 %ok2736, ptr @btc_imm_call_name)
  store i16 35, ptr @btc_imm_call_cell
  %r2737 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2737 = icmp eq i32 %r2737, 20
  %m2737 = load i16, ptr @btc_imm_call_cell
  %mok2737 = icmp eq i16 %m2737, 547
  %ok2737 = and i1 %rok2737, %mok2737
  call void @check(i1 %ok2737, ptr @btc_imm_call_name)
  store i16 35, ptr @btc_imm_call_cell
  %r2738 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2738 = icmp eq i32 %r2738, 20
  %m2738 = load i16, ptr @btc_imm_call_cell
  %mok2738 = icmp eq i16 %m2738, 547
  %ok2738 = and i1 %rok2738, %mok2738
  call void @check(i1 %ok2738, ptr @btc_imm_call_name)
  store i16 35, ptr @btc_imm_call_cell
  %r2739 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2739 = icmp eq i32 %r2739, 20
  %m2739 = load i16, ptr @btc_imm_call_cell
  %mok2739 = icmp eq i16 %m2739, 547
  %ok2739 = and i1 %rok2739, %mok2739
  call void @check(i1 %ok2739, ptr @btc_imm_call_name)
  store i16 35, ptr @btc_imm_call_cell
  %r2740 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2740 = icmp eq i32 %r2740, 20
  %m2740 = load i16, ptr @btc_imm_call_cell
  %mok2740 = icmp eq i16 %m2740, 547
  %ok2740 = and i1 %rok2740, %mok2740
  call void @check(i1 %ok2740, ptr @btc_imm_call_name)
  store i16 35, ptr @btc_imm_call_cell
  %r2741 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2741 = icmp eq i32 %r2741, 20
  %m2741 = load i16, ptr @btc_imm_call_cell
  %mok2741 = icmp eq i16 %m2741, 547
  %ok2741 = and i1 %rok2741, %mok2741
  call void @check(i1 %ok2741, ptr @btc_imm_call_name)
  store i16 35, ptr @btc_imm_call_cell
  %r2742 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2742 = icmp eq i32 %r2742, 20
  %m2742 = load i16, ptr @btc_imm_call_cell
  %mok2742 = icmp eq i16 %m2742, 547
  %ok2742 = and i1 %rok2742, %mok2742
  call void @check(i1 %ok2742, ptr @btc_imm_call_name)
  store i16 256, ptr @btc_imm_call_cell
  %r2743 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2743 = icmp eq i32 %r2743, 20
  %m2743 = load i16, ptr @btc_imm_call_cell
  %mok2743 = icmp eq i16 %m2743, 768
  %ok2743 = and i1 %rok2743, %mok2743
  call void @check(i1 %ok2743, ptr @btc_imm_call_name)
  store i16 256, ptr @btc_imm_call_cell
  %r2744 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2744 = icmp eq i32 %r2744, 20
  %m2744 = load i16, ptr @btc_imm_call_cell
  %mok2744 = icmp eq i16 %m2744, 768
  %ok2744 = and i1 %rok2744, %mok2744
  call void @check(i1 %ok2744, ptr @btc_imm_call_name)
  store i16 256, ptr @btc_imm_call_cell
  %r2745 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2745 = icmp eq i32 %r2745, 20
  %m2745 = load i16, ptr @btc_imm_call_cell
  %mok2745 = icmp eq i16 %m2745, 768
  %ok2745 = and i1 %rok2745, %mok2745
  call void @check(i1 %ok2745, ptr @btc_imm_call_name)
  store i16 256, ptr @btc_imm_call_cell
  %r2746 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2746 = icmp eq i32 %r2746, 20
  %m2746 = load i16, ptr @btc_imm_call_cell
  %mok2746 = icmp eq i16 %m2746, 768
  %ok2746 = and i1 %rok2746, %mok2746
  call void @check(i1 %ok2746, ptr @btc_imm_call_name)
  store i16 256, ptr @btc_imm_call_cell
  %r2747 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2747 = icmp eq i32 %r2747, 20
  %m2747 = load i16, ptr @btc_imm_call_cell
  %mok2747 = icmp eq i16 %m2747, 768
  %ok2747 = and i1 %rok2747, %mok2747
  call void @check(i1 %ok2747, ptr @btc_imm_call_name)
  store i16 256, ptr @btc_imm_call_cell
  %r2748 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2748 = icmp eq i32 %r2748, 20
  %m2748 = load i16, ptr @btc_imm_call_cell
  %mok2748 = icmp eq i16 %m2748, 768
  %ok2748 = and i1 %rok2748, %mok2748
  call void @check(i1 %ok2748, ptr @btc_imm_call_name)
  store i16 512, ptr @btc_imm_call_cell
  %r2749 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2749 = icmp eq i32 %r2749, 10
  %m2749 = load i16, ptr @btc_imm_call_cell
  %mok2749 = icmp eq i16 %m2749, 0
  %ok2749 = and i1 %rok2749, %mok2749
  call void @check(i1 %ok2749, ptr @btc_imm_call_name)
  store i16 512, ptr @btc_imm_call_cell
  %r2750 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2750 = icmp eq i32 %r2750, 10
  %m2750 = load i16, ptr @btc_imm_call_cell
  %mok2750 = icmp eq i16 %m2750, 0
  %ok2750 = and i1 %rok2750, %mok2750
  call void @check(i1 %ok2750, ptr @btc_imm_call_name)
  store i16 512, ptr @btc_imm_call_cell
  %r2751 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2751 = icmp eq i32 %r2751, 10
  %m2751 = load i16, ptr @btc_imm_call_cell
  %mok2751 = icmp eq i16 %m2751, 0
  %ok2751 = and i1 %rok2751, %mok2751
  call void @check(i1 %ok2751, ptr @btc_imm_call_name)
  store i16 512, ptr @btc_imm_call_cell
  %r2752 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2752 = icmp eq i32 %r2752, 10
  %m2752 = load i16, ptr @btc_imm_call_cell
  %mok2752 = icmp eq i16 %m2752, 0
  %ok2752 = and i1 %rok2752, %mok2752
  call void @check(i1 %ok2752, ptr @btc_imm_call_name)
  store i16 512, ptr @btc_imm_call_cell
  %r2753 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2753 = icmp eq i32 %r2753, 10
  %m2753 = load i16, ptr @btc_imm_call_cell
  %mok2753 = icmp eq i16 %m2753, 0
  %ok2753 = and i1 %rok2753, %mok2753
  call void @check(i1 %ok2753, ptr @btc_imm_call_name)
  store i16 512, ptr @btc_imm_call_cell
  %r2754 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2754 = icmp eq i32 %r2754, 10
  %m2754 = load i16, ptr @btc_imm_call_cell
  %mok2754 = icmp eq i16 %m2754, 0
  %ok2754 = and i1 %rok2754, %mok2754
  call void @check(i1 %ok2754, ptr @btc_imm_call_name)
  store i16 32767, ptr @btc_imm_call_cell
  %r2755 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2755 = icmp eq i32 %r2755, 10
  %m2755 = load i16, ptr @btc_imm_call_cell
  %mok2755 = icmp eq i16 %m2755, 32255
  %ok2755 = and i1 %rok2755, %mok2755
  call void @check(i1 %ok2755, ptr @btc_imm_call_name)
  store i16 32767, ptr @btc_imm_call_cell
  %r2756 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2756 = icmp eq i32 %r2756, 10
  %m2756 = load i16, ptr @btc_imm_call_cell
  %mok2756 = icmp eq i16 %m2756, 32255
  %ok2756 = and i1 %rok2756, %mok2756
  call void @check(i1 %ok2756, ptr @btc_imm_call_name)
  store i16 32767, ptr @btc_imm_call_cell
  %r2757 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2757 = icmp eq i32 %r2757, 10
  %m2757 = load i16, ptr @btc_imm_call_cell
  %mok2757 = icmp eq i16 %m2757, 32255
  %ok2757 = and i1 %rok2757, %mok2757
  call void @check(i1 %ok2757, ptr @btc_imm_call_name)
  store i16 32767, ptr @btc_imm_call_cell
  %r2758 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2758 = icmp eq i32 %r2758, 10
  %m2758 = load i16, ptr @btc_imm_call_cell
  %mok2758 = icmp eq i16 %m2758, 32255
  %ok2758 = and i1 %rok2758, %mok2758
  call void @check(i1 %ok2758, ptr @btc_imm_call_name)
  store i16 32767, ptr @btc_imm_call_cell
  %r2759 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2759 = icmp eq i32 %r2759, 10
  %m2759 = load i16, ptr @btc_imm_call_cell
  %mok2759 = icmp eq i16 %m2759, 32255
  %ok2759 = and i1 %rok2759, %mok2759
  call void @check(i1 %ok2759, ptr @btc_imm_call_name)
  store i16 32767, ptr @btc_imm_call_cell
  %r2760 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2760 = icmp eq i32 %r2760, 10
  %m2760 = load i16, ptr @btc_imm_call_cell
  %mok2760 = icmp eq i16 %m2760, 32255
  %ok2760 = and i1 %rok2760, %mok2760
  call void @check(i1 %ok2760, ptr @btc_imm_call_name)
  store i16 -32768, ptr @btc_imm_call_cell
  %r2761 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2761 = icmp eq i32 %r2761, 20
  %m2761 = load i16, ptr @btc_imm_call_cell
  %mok2761 = icmp eq i16 %m2761, -32256
  %ok2761 = and i1 %rok2761, %mok2761
  call void @check(i1 %ok2761, ptr @btc_imm_call_name)
  store i16 -32768, ptr @btc_imm_call_cell
  %r2762 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2762 = icmp eq i32 %r2762, 20
  %m2762 = load i16, ptr @btc_imm_call_cell
  %mok2762 = icmp eq i16 %m2762, -32256
  %ok2762 = and i1 %rok2762, %mok2762
  call void @check(i1 %ok2762, ptr @btc_imm_call_name)
  store i16 -32768, ptr @btc_imm_call_cell
  %r2763 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2763 = icmp eq i32 %r2763, 20
  %m2763 = load i16, ptr @btc_imm_call_cell
  %mok2763 = icmp eq i16 %m2763, -32256
  %ok2763 = and i1 %rok2763, %mok2763
  call void @check(i1 %ok2763, ptr @btc_imm_call_name)
  store i16 -32768, ptr @btc_imm_call_cell
  %r2764 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2764 = icmp eq i32 %r2764, 20
  %m2764 = load i16, ptr @btc_imm_call_cell
  %mok2764 = icmp eq i16 %m2764, -32256
  %ok2764 = and i1 %rok2764, %mok2764
  call void @check(i1 %ok2764, ptr @btc_imm_call_name)
  store i16 -32768, ptr @btc_imm_call_cell
  %r2765 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2765 = icmp eq i32 %r2765, 20
  %m2765 = load i16, ptr @btc_imm_call_cell
  %mok2765 = icmp eq i16 %m2765, -32256
  %ok2765 = and i1 %rok2765, %mok2765
  call void @check(i1 %ok2765, ptr @btc_imm_call_name)
  store i16 -32768, ptr @btc_imm_call_cell
  %r2766 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2766 = icmp eq i32 %r2766, 20
  %m2766 = load i16, ptr @btc_imm_call_cell
  %mok2766 = icmp eq i16 %m2766, -32256
  %ok2766 = and i1 %rok2766, %mok2766
  call void @check(i1 %ok2766, ptr @btc_imm_call_name)
  store i16 -32767, ptr @btc_imm_call_cell
  %r2767 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2767 = icmp eq i32 %r2767, 20
  %m2767 = load i16, ptr @btc_imm_call_cell
  %mok2767 = icmp eq i16 %m2767, -32255
  %ok2767 = and i1 %rok2767, %mok2767
  call void @check(i1 %ok2767, ptr @btc_imm_call_name)
  store i16 -32767, ptr @btc_imm_call_cell
  %r2768 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2768 = icmp eq i32 %r2768, 20
  %m2768 = load i16, ptr @btc_imm_call_cell
  %mok2768 = icmp eq i16 %m2768, -32255
  %ok2768 = and i1 %rok2768, %mok2768
  call void @check(i1 %ok2768, ptr @btc_imm_call_name)
  store i16 -32767, ptr @btc_imm_call_cell
  %r2769 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2769 = icmp eq i32 %r2769, 20
  %m2769 = load i16, ptr @btc_imm_call_cell
  %mok2769 = icmp eq i16 %m2769, -32255
  %ok2769 = and i1 %rok2769, %mok2769
  call void @check(i1 %ok2769, ptr @btc_imm_call_name)
  store i16 -32767, ptr @btc_imm_call_cell
  %r2770 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2770 = icmp eq i32 %r2770, 20
  %m2770 = load i16, ptr @btc_imm_call_cell
  %mok2770 = icmp eq i16 %m2770, -32255
  %ok2770 = and i1 %rok2770, %mok2770
  call void @check(i1 %ok2770, ptr @btc_imm_call_name)
  store i16 -32767, ptr @btc_imm_call_cell
  %r2771 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2771 = icmp eq i32 %r2771, 20
  %m2771 = load i16, ptr @btc_imm_call_cell
  %mok2771 = icmp eq i16 %m2771, -32255
  %ok2771 = and i1 %rok2771, %mok2771
  call void @check(i1 %ok2771, ptr @btc_imm_call_name)
  store i16 -32767, ptr @btc_imm_call_cell
  %r2772 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2772 = icmp eq i32 %r2772, 20
  %m2772 = load i16, ptr @btc_imm_call_cell
  %mok2772 = icmp eq i16 %m2772, -32255
  %ok2772 = and i1 %rok2772, %mok2772
  call void @check(i1 %ok2772, ptr @btc_imm_call_name)
  store i16 -1, ptr @btc_imm_call_cell
  %r2773 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 0, i1 false)
  %rok2773 = icmp eq i32 %r2773, 10
  %m2773 = load i16, ptr @btc_imm_call_cell
  %mok2773 = icmp eq i16 %m2773, -513
  %ok2773 = and i1 %rok2773, %mok2773
  call void @check(i1 %ok2773, ptr @btc_imm_call_name)
  store i16 -1, ptr @btc_imm_call_cell
  %r2774 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 2, i1 true)
  %rok2774 = icmp eq i32 %r2774, 10
  %m2774 = load i16, ptr @btc_imm_call_cell
  %mok2774 = icmp eq i16 %m2774, -513
  %ok2774 = and i1 %rok2774, %mok2774
  call void @check(i1 %ok2774, ptr @btc_imm_call_name)
  store i16 -1, ptr @btc_imm_call_cell
  %r2775 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32, i1 false)
  %rok2775 = icmp eq i32 %r2775, 10
  %m2775 = load i16, ptr @btc_imm_call_cell
  %mok2775 = icmp eq i16 %m2775, -513
  %ok2775 = and i1 %rok2775, %mok2775
  call void @check(i1 %ok2775, ptr @btc_imm_call_name)
  store i16 -1, ptr @btc_imm_call_cell
  %r2776 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 256, i1 true)
  %rok2776 = icmp eq i32 %r2776, 10
  %m2776 = load i16, ptr @btc_imm_call_cell
  %mok2776 = icmp eq i16 %m2776, -513
  %ok2776 = and i1 %rok2776, %mok2776
  call void @check(i1 %ok2776, ptr @btc_imm_call_name)
  store i16 -1, ptr @btc_imm_call_cell
  %r2777 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 32767, i1 false)
  %rok2777 = icmp eq i32 %r2777, 10
  %m2777 = load i16, ptr @btc_imm_call_cell
  %mok2777 = icmp eq i16 %m2777, -513
  %ok2777 = and i1 %rok2777, %mok2777
  call void @check(i1 %ok2777, ptr @btc_imm_call_name)
  store i16 -1, ptr @btc_imm_call_cell
  %r2778 = call i32 @btc_imm_call(ptr @btc_imm_call_cell, i16 -32767, i1 true)
  %rok2778 = icmp eq i32 %r2778, 10
  %m2778 = load i16, ptr @btc_imm_call_cell
  %mok2778 = icmp eq i16 %m2778, -513
  %ok2778 = and i1 %rok2778, %mok2778
  call void @check(i1 %ok2778, ptr @btc_imm_call_name)
  store i16 0, ptr @btc_imm_join_cell
  %r2779 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2779 = icmp eq i32 %r2779, 20
  %m2779 = load i16, ptr @btc_imm_join_cell
  %mok2779 = icmp eq i16 %m2779, 512
  %ok2779 = and i1 %rok2779, %mok2779
  call void @check(i1 %ok2779, ptr @btc_imm_join_name)
  store i16 0, ptr @btc_imm_join_cell
  %r2780 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2780 = icmp eq i32 %r2780, 20
  %m2780 = load i16, ptr @btc_imm_join_cell
  %mok2780 = icmp eq i16 %m2780, 512
  %ok2780 = and i1 %rok2780, %mok2780
  call void @check(i1 %ok2780, ptr @btc_imm_join_name)
  store i16 0, ptr @btc_imm_join_cell
  %r2781 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2781 = icmp eq i32 %r2781, 20
  %m2781 = load i16, ptr @btc_imm_join_cell
  %mok2781 = icmp eq i16 %m2781, 512
  %ok2781 = and i1 %rok2781, %mok2781
  call void @check(i1 %ok2781, ptr @btc_imm_join_name)
  store i16 0, ptr @btc_imm_join_cell
  %r2782 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2782 = icmp eq i32 %r2782, 20
  %m2782 = load i16, ptr @btc_imm_join_cell
  %mok2782 = icmp eq i16 %m2782, 512
  %ok2782 = and i1 %rok2782, %mok2782
  call void @check(i1 %ok2782, ptr @btc_imm_join_name)
  store i16 0, ptr @btc_imm_join_cell
  %r2783 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2783 = icmp eq i32 %r2783, 20
  %m2783 = load i16, ptr @btc_imm_join_cell
  %mok2783 = icmp eq i16 %m2783, 512
  %ok2783 = and i1 %rok2783, %mok2783
  call void @check(i1 %ok2783, ptr @btc_imm_join_name)
  store i16 0, ptr @btc_imm_join_cell
  %r2784 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2784 = icmp eq i32 %r2784, 20
  %m2784 = load i16, ptr @btc_imm_join_cell
  %mok2784 = icmp eq i16 %m2784, 512
  %ok2784 = and i1 %rok2784, %mok2784
  call void @check(i1 %ok2784, ptr @btc_imm_join_name)
  store i16 1, ptr @btc_imm_join_cell
  %r2785 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2785 = icmp eq i32 %r2785, 20
  %m2785 = load i16, ptr @btc_imm_join_cell
  %mok2785 = icmp eq i16 %m2785, 513
  %ok2785 = and i1 %rok2785, %mok2785
  call void @check(i1 %ok2785, ptr @btc_imm_join_name)
  store i16 1, ptr @btc_imm_join_cell
  %r2786 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2786 = icmp eq i32 %r2786, 20
  %m2786 = load i16, ptr @btc_imm_join_cell
  %mok2786 = icmp eq i16 %m2786, 513
  %ok2786 = and i1 %rok2786, %mok2786
  call void @check(i1 %ok2786, ptr @btc_imm_join_name)
  store i16 1, ptr @btc_imm_join_cell
  %r2787 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2787 = icmp eq i32 %r2787, 20
  %m2787 = load i16, ptr @btc_imm_join_cell
  %mok2787 = icmp eq i16 %m2787, 513
  %ok2787 = and i1 %rok2787, %mok2787
  call void @check(i1 %ok2787, ptr @btc_imm_join_name)
  store i16 1, ptr @btc_imm_join_cell
  %r2788 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2788 = icmp eq i32 %r2788, 20
  %m2788 = load i16, ptr @btc_imm_join_cell
  %mok2788 = icmp eq i16 %m2788, 513
  %ok2788 = and i1 %rok2788, %mok2788
  call void @check(i1 %ok2788, ptr @btc_imm_join_name)
  store i16 1, ptr @btc_imm_join_cell
  %r2789 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2789 = icmp eq i32 %r2789, 20
  %m2789 = load i16, ptr @btc_imm_join_cell
  %mok2789 = icmp eq i16 %m2789, 513
  %ok2789 = and i1 %rok2789, %mok2789
  call void @check(i1 %ok2789, ptr @btc_imm_join_name)
  store i16 1, ptr @btc_imm_join_cell
  %r2790 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2790 = icmp eq i32 %r2790, 20
  %m2790 = load i16, ptr @btc_imm_join_cell
  %mok2790 = icmp eq i16 %m2790, 513
  %ok2790 = and i1 %rok2790, %mok2790
  call void @check(i1 %ok2790, ptr @btc_imm_join_name)
  store i16 2, ptr @btc_imm_join_cell
  %r2791 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2791 = icmp eq i32 %r2791, 20
  %m2791 = load i16, ptr @btc_imm_join_cell
  %mok2791 = icmp eq i16 %m2791, 514
  %ok2791 = and i1 %rok2791, %mok2791
  call void @check(i1 %ok2791, ptr @btc_imm_join_name)
  store i16 2, ptr @btc_imm_join_cell
  %r2792 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2792 = icmp eq i32 %r2792, 20
  %m2792 = load i16, ptr @btc_imm_join_cell
  %mok2792 = icmp eq i16 %m2792, 514
  %ok2792 = and i1 %rok2792, %mok2792
  call void @check(i1 %ok2792, ptr @btc_imm_join_name)
  store i16 2, ptr @btc_imm_join_cell
  %r2793 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2793 = icmp eq i32 %r2793, 20
  %m2793 = load i16, ptr @btc_imm_join_cell
  %mok2793 = icmp eq i16 %m2793, 514
  %ok2793 = and i1 %rok2793, %mok2793
  call void @check(i1 %ok2793, ptr @btc_imm_join_name)
  store i16 2, ptr @btc_imm_join_cell
  %r2794 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2794 = icmp eq i32 %r2794, 20
  %m2794 = load i16, ptr @btc_imm_join_cell
  %mok2794 = icmp eq i16 %m2794, 514
  %ok2794 = and i1 %rok2794, %mok2794
  call void @check(i1 %ok2794, ptr @btc_imm_join_name)
  store i16 2, ptr @btc_imm_join_cell
  %r2795 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2795 = icmp eq i32 %r2795, 20
  %m2795 = load i16, ptr @btc_imm_join_cell
  %mok2795 = icmp eq i16 %m2795, 514
  %ok2795 = and i1 %rok2795, %mok2795
  call void @check(i1 %ok2795, ptr @btc_imm_join_name)
  store i16 2, ptr @btc_imm_join_cell
  %r2796 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2796 = icmp eq i32 %r2796, 20
  %m2796 = load i16, ptr @btc_imm_join_cell
  %mok2796 = icmp eq i16 %m2796, 514
  %ok2796 = and i1 %rok2796, %mok2796
  call void @check(i1 %ok2796, ptr @btc_imm_join_name)
  store i16 5, ptr @btc_imm_join_cell
  %r2797 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2797 = icmp eq i32 %r2797, 20
  %m2797 = load i16, ptr @btc_imm_join_cell
  %mok2797 = icmp eq i16 %m2797, 517
  %ok2797 = and i1 %rok2797, %mok2797
  call void @check(i1 %ok2797, ptr @btc_imm_join_name)
  store i16 5, ptr @btc_imm_join_cell
  %r2798 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2798 = icmp eq i32 %r2798, 20
  %m2798 = load i16, ptr @btc_imm_join_cell
  %mok2798 = icmp eq i16 %m2798, 517
  %ok2798 = and i1 %rok2798, %mok2798
  call void @check(i1 %ok2798, ptr @btc_imm_join_name)
  store i16 5, ptr @btc_imm_join_cell
  %r2799 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2799 = icmp eq i32 %r2799, 20
  %m2799 = load i16, ptr @btc_imm_join_cell
  %mok2799 = icmp eq i16 %m2799, 517
  %ok2799 = and i1 %rok2799, %mok2799
  call void @check(i1 %ok2799, ptr @btc_imm_join_name)
  store i16 5, ptr @btc_imm_join_cell
  %r2800 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2800 = icmp eq i32 %r2800, 20
  %m2800 = load i16, ptr @btc_imm_join_cell
  %mok2800 = icmp eq i16 %m2800, 517
  %ok2800 = and i1 %rok2800, %mok2800
  call void @check(i1 %ok2800, ptr @btc_imm_join_name)
  store i16 5, ptr @btc_imm_join_cell
  %r2801 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2801 = icmp eq i32 %r2801, 20
  %m2801 = load i16, ptr @btc_imm_join_cell
  %mok2801 = icmp eq i16 %m2801, 517
  %ok2801 = and i1 %rok2801, %mok2801
  call void @check(i1 %ok2801, ptr @btc_imm_join_name)
  store i16 5, ptr @btc_imm_join_cell
  %r2802 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2802 = icmp eq i32 %r2802, 20
  %m2802 = load i16, ptr @btc_imm_join_cell
  %mok2802 = icmp eq i16 %m2802, 517
  %ok2802 = and i1 %rok2802, %mok2802
  call void @check(i1 %ok2802, ptr @btc_imm_join_name)
  store i16 32, ptr @btc_imm_join_cell
  %r2803 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2803 = icmp eq i32 %r2803, 20
  %m2803 = load i16, ptr @btc_imm_join_cell
  %mok2803 = icmp eq i16 %m2803, 544
  %ok2803 = and i1 %rok2803, %mok2803
  call void @check(i1 %ok2803, ptr @btc_imm_join_name)
  store i16 32, ptr @btc_imm_join_cell
  %r2804 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2804 = icmp eq i32 %r2804, 20
  %m2804 = load i16, ptr @btc_imm_join_cell
  %mok2804 = icmp eq i16 %m2804, 544
  %ok2804 = and i1 %rok2804, %mok2804
  call void @check(i1 %ok2804, ptr @btc_imm_join_name)
  store i16 32, ptr @btc_imm_join_cell
  %r2805 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2805 = icmp eq i32 %r2805, 20
  %m2805 = load i16, ptr @btc_imm_join_cell
  %mok2805 = icmp eq i16 %m2805, 544
  %ok2805 = and i1 %rok2805, %mok2805
  call void @check(i1 %ok2805, ptr @btc_imm_join_name)
  store i16 32, ptr @btc_imm_join_cell
  %r2806 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2806 = icmp eq i32 %r2806, 20
  %m2806 = load i16, ptr @btc_imm_join_cell
  %mok2806 = icmp eq i16 %m2806, 544
  %ok2806 = and i1 %rok2806, %mok2806
  call void @check(i1 %ok2806, ptr @btc_imm_join_name)
  store i16 32, ptr @btc_imm_join_cell
  %r2807 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2807 = icmp eq i32 %r2807, 20
  %m2807 = load i16, ptr @btc_imm_join_cell
  %mok2807 = icmp eq i16 %m2807, 544
  %ok2807 = and i1 %rok2807, %mok2807
  call void @check(i1 %ok2807, ptr @btc_imm_join_name)
  store i16 32, ptr @btc_imm_join_cell
  %r2808 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2808 = icmp eq i32 %r2808, 20
  %m2808 = load i16, ptr @btc_imm_join_cell
  %mok2808 = icmp eq i16 %m2808, 544
  %ok2808 = and i1 %rok2808, %mok2808
  call void @check(i1 %ok2808, ptr @btc_imm_join_name)
  store i16 35, ptr @btc_imm_join_cell
  %r2809 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2809 = icmp eq i32 %r2809, 20
  %m2809 = load i16, ptr @btc_imm_join_cell
  %mok2809 = icmp eq i16 %m2809, 547
  %ok2809 = and i1 %rok2809, %mok2809
  call void @check(i1 %ok2809, ptr @btc_imm_join_name)
  store i16 35, ptr @btc_imm_join_cell
  %r2810 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2810 = icmp eq i32 %r2810, 20
  %m2810 = load i16, ptr @btc_imm_join_cell
  %mok2810 = icmp eq i16 %m2810, 547
  %ok2810 = and i1 %rok2810, %mok2810
  call void @check(i1 %ok2810, ptr @btc_imm_join_name)
  store i16 35, ptr @btc_imm_join_cell
  %r2811 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2811 = icmp eq i32 %r2811, 20
  %m2811 = load i16, ptr @btc_imm_join_cell
  %mok2811 = icmp eq i16 %m2811, 547
  %ok2811 = and i1 %rok2811, %mok2811
  call void @check(i1 %ok2811, ptr @btc_imm_join_name)
  store i16 35, ptr @btc_imm_join_cell
  %r2812 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2812 = icmp eq i32 %r2812, 20
  %m2812 = load i16, ptr @btc_imm_join_cell
  %mok2812 = icmp eq i16 %m2812, 547
  %ok2812 = and i1 %rok2812, %mok2812
  call void @check(i1 %ok2812, ptr @btc_imm_join_name)
  store i16 35, ptr @btc_imm_join_cell
  %r2813 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2813 = icmp eq i32 %r2813, 20
  %m2813 = load i16, ptr @btc_imm_join_cell
  %mok2813 = icmp eq i16 %m2813, 547
  %ok2813 = and i1 %rok2813, %mok2813
  call void @check(i1 %ok2813, ptr @btc_imm_join_name)
  store i16 35, ptr @btc_imm_join_cell
  %r2814 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2814 = icmp eq i32 %r2814, 20
  %m2814 = load i16, ptr @btc_imm_join_cell
  %mok2814 = icmp eq i16 %m2814, 547
  %ok2814 = and i1 %rok2814, %mok2814
  call void @check(i1 %ok2814, ptr @btc_imm_join_name)
  store i16 256, ptr @btc_imm_join_cell
  %r2815 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2815 = icmp eq i32 %r2815, 20
  %m2815 = load i16, ptr @btc_imm_join_cell
  %mok2815 = icmp eq i16 %m2815, 768
  %ok2815 = and i1 %rok2815, %mok2815
  call void @check(i1 %ok2815, ptr @btc_imm_join_name)
  store i16 256, ptr @btc_imm_join_cell
  %r2816 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2816 = icmp eq i32 %r2816, 20
  %m2816 = load i16, ptr @btc_imm_join_cell
  %mok2816 = icmp eq i16 %m2816, 768
  %ok2816 = and i1 %rok2816, %mok2816
  call void @check(i1 %ok2816, ptr @btc_imm_join_name)
  store i16 256, ptr @btc_imm_join_cell
  %r2817 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2817 = icmp eq i32 %r2817, 20
  %m2817 = load i16, ptr @btc_imm_join_cell
  %mok2817 = icmp eq i16 %m2817, 768
  %ok2817 = and i1 %rok2817, %mok2817
  call void @check(i1 %ok2817, ptr @btc_imm_join_name)
  store i16 256, ptr @btc_imm_join_cell
  %r2818 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2818 = icmp eq i32 %r2818, 20
  %m2818 = load i16, ptr @btc_imm_join_cell
  %mok2818 = icmp eq i16 %m2818, 768
  %ok2818 = and i1 %rok2818, %mok2818
  call void @check(i1 %ok2818, ptr @btc_imm_join_name)
  store i16 256, ptr @btc_imm_join_cell
  %r2819 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2819 = icmp eq i32 %r2819, 20
  %m2819 = load i16, ptr @btc_imm_join_cell
  %mok2819 = icmp eq i16 %m2819, 768
  %ok2819 = and i1 %rok2819, %mok2819
  call void @check(i1 %ok2819, ptr @btc_imm_join_name)
  store i16 256, ptr @btc_imm_join_cell
  %r2820 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2820 = icmp eq i32 %r2820, 20
  %m2820 = load i16, ptr @btc_imm_join_cell
  %mok2820 = icmp eq i16 %m2820, 768
  %ok2820 = and i1 %rok2820, %mok2820
  call void @check(i1 %ok2820, ptr @btc_imm_join_name)
  store i16 512, ptr @btc_imm_join_cell
  %r2821 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2821 = icmp eq i32 %r2821, 10
  %m2821 = load i16, ptr @btc_imm_join_cell
  %mok2821 = icmp eq i16 %m2821, 0
  %ok2821 = and i1 %rok2821, %mok2821
  call void @check(i1 %ok2821, ptr @btc_imm_join_name)
  store i16 512, ptr @btc_imm_join_cell
  %r2822 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2822 = icmp eq i32 %r2822, 10
  %m2822 = load i16, ptr @btc_imm_join_cell
  %mok2822 = icmp eq i16 %m2822, 0
  %ok2822 = and i1 %rok2822, %mok2822
  call void @check(i1 %ok2822, ptr @btc_imm_join_name)
  store i16 512, ptr @btc_imm_join_cell
  %r2823 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2823 = icmp eq i32 %r2823, 10
  %m2823 = load i16, ptr @btc_imm_join_cell
  %mok2823 = icmp eq i16 %m2823, 0
  %ok2823 = and i1 %rok2823, %mok2823
  call void @check(i1 %ok2823, ptr @btc_imm_join_name)
  store i16 512, ptr @btc_imm_join_cell
  %r2824 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2824 = icmp eq i32 %r2824, 10
  %m2824 = load i16, ptr @btc_imm_join_cell
  %mok2824 = icmp eq i16 %m2824, 0
  %ok2824 = and i1 %rok2824, %mok2824
  call void @check(i1 %ok2824, ptr @btc_imm_join_name)
  store i16 512, ptr @btc_imm_join_cell
  %r2825 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2825 = icmp eq i32 %r2825, 10
  %m2825 = load i16, ptr @btc_imm_join_cell
  %mok2825 = icmp eq i16 %m2825, 0
  %ok2825 = and i1 %rok2825, %mok2825
  call void @check(i1 %ok2825, ptr @btc_imm_join_name)
  store i16 512, ptr @btc_imm_join_cell
  %r2826 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2826 = icmp eq i32 %r2826, 10
  %m2826 = load i16, ptr @btc_imm_join_cell
  %mok2826 = icmp eq i16 %m2826, 0
  %ok2826 = and i1 %rok2826, %mok2826
  call void @check(i1 %ok2826, ptr @btc_imm_join_name)
  store i16 32767, ptr @btc_imm_join_cell
  %r2827 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2827 = icmp eq i32 %r2827, 10
  %m2827 = load i16, ptr @btc_imm_join_cell
  %mok2827 = icmp eq i16 %m2827, 32255
  %ok2827 = and i1 %rok2827, %mok2827
  call void @check(i1 %ok2827, ptr @btc_imm_join_name)
  store i16 32767, ptr @btc_imm_join_cell
  %r2828 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2828 = icmp eq i32 %r2828, 10
  %m2828 = load i16, ptr @btc_imm_join_cell
  %mok2828 = icmp eq i16 %m2828, 32255
  %ok2828 = and i1 %rok2828, %mok2828
  call void @check(i1 %ok2828, ptr @btc_imm_join_name)
  store i16 32767, ptr @btc_imm_join_cell
  %r2829 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2829 = icmp eq i32 %r2829, 10
  %m2829 = load i16, ptr @btc_imm_join_cell
  %mok2829 = icmp eq i16 %m2829, 32255
  %ok2829 = and i1 %rok2829, %mok2829
  call void @check(i1 %ok2829, ptr @btc_imm_join_name)
  store i16 32767, ptr @btc_imm_join_cell
  %r2830 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2830 = icmp eq i32 %r2830, 10
  %m2830 = load i16, ptr @btc_imm_join_cell
  %mok2830 = icmp eq i16 %m2830, 32255
  %ok2830 = and i1 %rok2830, %mok2830
  call void @check(i1 %ok2830, ptr @btc_imm_join_name)
  store i16 32767, ptr @btc_imm_join_cell
  %r2831 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2831 = icmp eq i32 %r2831, 10
  %m2831 = load i16, ptr @btc_imm_join_cell
  %mok2831 = icmp eq i16 %m2831, 32255
  %ok2831 = and i1 %rok2831, %mok2831
  call void @check(i1 %ok2831, ptr @btc_imm_join_name)
  store i16 32767, ptr @btc_imm_join_cell
  %r2832 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2832 = icmp eq i32 %r2832, 10
  %m2832 = load i16, ptr @btc_imm_join_cell
  %mok2832 = icmp eq i16 %m2832, 32255
  %ok2832 = and i1 %rok2832, %mok2832
  call void @check(i1 %ok2832, ptr @btc_imm_join_name)
  store i16 -32768, ptr @btc_imm_join_cell
  %r2833 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2833 = icmp eq i32 %r2833, 20
  %m2833 = load i16, ptr @btc_imm_join_cell
  %mok2833 = icmp eq i16 %m2833, -32256
  %ok2833 = and i1 %rok2833, %mok2833
  call void @check(i1 %ok2833, ptr @btc_imm_join_name)
  store i16 -32768, ptr @btc_imm_join_cell
  %r2834 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2834 = icmp eq i32 %r2834, 20
  %m2834 = load i16, ptr @btc_imm_join_cell
  %mok2834 = icmp eq i16 %m2834, -32256
  %ok2834 = and i1 %rok2834, %mok2834
  call void @check(i1 %ok2834, ptr @btc_imm_join_name)
  store i16 -32768, ptr @btc_imm_join_cell
  %r2835 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2835 = icmp eq i32 %r2835, 20
  %m2835 = load i16, ptr @btc_imm_join_cell
  %mok2835 = icmp eq i16 %m2835, -32256
  %ok2835 = and i1 %rok2835, %mok2835
  call void @check(i1 %ok2835, ptr @btc_imm_join_name)
  store i16 -32768, ptr @btc_imm_join_cell
  %r2836 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2836 = icmp eq i32 %r2836, 20
  %m2836 = load i16, ptr @btc_imm_join_cell
  %mok2836 = icmp eq i16 %m2836, -32256
  %ok2836 = and i1 %rok2836, %mok2836
  call void @check(i1 %ok2836, ptr @btc_imm_join_name)
  store i16 -32768, ptr @btc_imm_join_cell
  %r2837 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2837 = icmp eq i32 %r2837, 20
  %m2837 = load i16, ptr @btc_imm_join_cell
  %mok2837 = icmp eq i16 %m2837, -32256
  %ok2837 = and i1 %rok2837, %mok2837
  call void @check(i1 %ok2837, ptr @btc_imm_join_name)
  store i16 -32768, ptr @btc_imm_join_cell
  %r2838 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2838 = icmp eq i32 %r2838, 20
  %m2838 = load i16, ptr @btc_imm_join_cell
  %mok2838 = icmp eq i16 %m2838, -32256
  %ok2838 = and i1 %rok2838, %mok2838
  call void @check(i1 %ok2838, ptr @btc_imm_join_name)
  store i16 -32767, ptr @btc_imm_join_cell
  %r2839 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2839 = icmp eq i32 %r2839, 20
  %m2839 = load i16, ptr @btc_imm_join_cell
  %mok2839 = icmp eq i16 %m2839, -32255
  %ok2839 = and i1 %rok2839, %mok2839
  call void @check(i1 %ok2839, ptr @btc_imm_join_name)
  store i16 -32767, ptr @btc_imm_join_cell
  %r2840 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2840 = icmp eq i32 %r2840, 20
  %m2840 = load i16, ptr @btc_imm_join_cell
  %mok2840 = icmp eq i16 %m2840, -32255
  %ok2840 = and i1 %rok2840, %mok2840
  call void @check(i1 %ok2840, ptr @btc_imm_join_name)
  store i16 -32767, ptr @btc_imm_join_cell
  %r2841 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2841 = icmp eq i32 %r2841, 20
  %m2841 = load i16, ptr @btc_imm_join_cell
  %mok2841 = icmp eq i16 %m2841, -32255
  %ok2841 = and i1 %rok2841, %mok2841
  call void @check(i1 %ok2841, ptr @btc_imm_join_name)
  store i16 -32767, ptr @btc_imm_join_cell
  %r2842 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2842 = icmp eq i32 %r2842, 20
  %m2842 = load i16, ptr @btc_imm_join_cell
  %mok2842 = icmp eq i16 %m2842, -32255
  %ok2842 = and i1 %rok2842, %mok2842
  call void @check(i1 %ok2842, ptr @btc_imm_join_name)
  store i16 -32767, ptr @btc_imm_join_cell
  %r2843 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2843 = icmp eq i32 %r2843, 20
  %m2843 = load i16, ptr @btc_imm_join_cell
  %mok2843 = icmp eq i16 %m2843, -32255
  %ok2843 = and i1 %rok2843, %mok2843
  call void @check(i1 %ok2843, ptr @btc_imm_join_name)
  store i16 -32767, ptr @btc_imm_join_cell
  %r2844 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2844 = icmp eq i32 %r2844, 20
  %m2844 = load i16, ptr @btc_imm_join_cell
  %mok2844 = icmp eq i16 %m2844, -32255
  %ok2844 = and i1 %rok2844, %mok2844
  call void @check(i1 %ok2844, ptr @btc_imm_join_name)
  store i16 -1, ptr @btc_imm_join_cell
  %r2845 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 0, i1 false)
  %rok2845 = icmp eq i32 %r2845, 10
  %m2845 = load i16, ptr @btc_imm_join_cell
  %mok2845 = icmp eq i16 %m2845, -513
  %ok2845 = and i1 %rok2845, %mok2845
  call void @check(i1 %ok2845, ptr @btc_imm_join_name)
  store i16 -1, ptr @btc_imm_join_cell
  %r2846 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 2, i1 true)
  %rok2846 = icmp eq i32 %r2846, 10
  %m2846 = load i16, ptr @btc_imm_join_cell
  %mok2846 = icmp eq i16 %m2846, -513
  %ok2846 = and i1 %rok2846, %mok2846
  call void @check(i1 %ok2846, ptr @btc_imm_join_name)
  store i16 -1, ptr @btc_imm_join_cell
  %r2847 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32, i1 false)
  %rok2847 = icmp eq i32 %r2847, 10
  %m2847 = load i16, ptr @btc_imm_join_cell
  %mok2847 = icmp eq i16 %m2847, -513
  %ok2847 = and i1 %rok2847, %mok2847
  call void @check(i1 %ok2847, ptr @btc_imm_join_name)
  store i16 -1, ptr @btc_imm_join_cell
  %r2848 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 256, i1 true)
  %rok2848 = icmp eq i32 %r2848, 10
  %m2848 = load i16, ptr @btc_imm_join_cell
  %mok2848 = icmp eq i16 %m2848, -513
  %ok2848 = and i1 %rok2848, %mok2848
  call void @check(i1 %ok2848, ptr @btc_imm_join_name)
  store i16 -1, ptr @btc_imm_join_cell
  %r2849 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 32767, i1 false)
  %rok2849 = icmp eq i32 %r2849, 10
  %m2849 = load i16, ptr @btc_imm_join_cell
  %mok2849 = icmp eq i16 %m2849, -513
  %ok2849 = and i1 %rok2849, %mok2849
  call void @check(i1 %ok2849, ptr @btc_imm_join_name)
  store i16 -1, ptr @btc_imm_join_cell
  %r2850 = call i32 @btc_imm_join(ptr @btc_imm_join_cell, i16 -32767, i1 true)
  %rok2850 = icmp eq i32 %r2850, 10
  %m2850 = load i16, ptr @btc_imm_join_cell
  %mok2850 = icmp eq i16 %m2850, -513
  %ok2850 = and i1 %rok2850, %mok2850
  call void @check(i1 %ok2850, ptr @btc_imm_join_name)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
