; Execution checker for atomic_bit_tests.ll: each function on memory
; patterns and bit positions, against results computed beforehand.
; A failed case prints the function's name; main returns the failures.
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
declare i1 @or_test_i16(ptr)
@or_test_i16_name = private constant [12 x i8] c"or_test_i16\00"
declare i16 @or_value_i16(ptr)
@or_value_i16_name = private constant [13 x i8] c"or_value_i16\00"
declare i16 @or_variable_i16(ptr, i16)
@or_variable_i16_name = private constant [16 x i8] c"or_variable_i16\00"
declare i1 @or_test_i32(ptr)
@or_test_i32_name = private constant [12 x i8] c"or_test_i32\00"
declare i32 @or_value_i32(ptr)
@or_value_i32_name = private constant [13 x i8] c"or_value_i32\00"
declare i32 @or_variable_i32(ptr, i32)
@or_variable_i32_name = private constant [16 x i8] c"or_variable_i32\00"
declare i1 @or_test_i64(ptr)
@or_test_i64_name = private constant [12 x i8] c"or_test_i64\00"
declare i64 @or_value_i64(ptr)
@or_value_i64_name = private constant [13 x i8] c"or_value_i64\00"
declare i64 @or_variable_i64(ptr, i64)
@or_variable_i64_name = private constant [16 x i8] c"or_variable_i64\00"
declare i1 @and_test_i16(ptr)
@and_test_i16_name = private constant [13 x i8] c"and_test_i16\00"
declare i16 @and_value_i16(ptr)
@and_value_i16_name = private constant [14 x i8] c"and_value_i16\00"
declare i16 @and_variable_i16(ptr, i16)
@and_variable_i16_name = private constant [17 x i8] c"and_variable_i16\00"
declare i1 @and_test_i32(ptr)
@and_test_i32_name = private constant [13 x i8] c"and_test_i32\00"
declare i32 @and_value_i32(ptr)
@and_value_i32_name = private constant [14 x i8] c"and_value_i32\00"
declare i32 @and_variable_i32(ptr, i32)
@and_variable_i32_name = private constant [17 x i8] c"and_variable_i32\00"
declare i1 @and_test_i64(ptr)
@and_test_i64_name = private constant [13 x i8] c"and_test_i64\00"
declare i64 @and_value_i64(ptr)
@and_value_i64_name = private constant [14 x i8] c"and_value_i64\00"
declare i64 @and_variable_i64(ptr, i64)
@and_variable_i64_name = private constant [17 x i8] c"and_variable_i64\00"
declare i1 @xor_test_i16(ptr)
@xor_test_i16_name = private constant [13 x i8] c"xor_test_i16\00"
declare i16 @xor_value_i16(ptr)
@xor_value_i16_name = private constant [14 x i8] c"xor_value_i16\00"
declare i16 @xor_variable_i16(ptr, i16)
@xor_variable_i16_name = private constant [17 x i8] c"xor_variable_i16\00"
declare i1 @xor_test_i32(ptr)
@xor_test_i32_name = private constant [13 x i8] c"xor_test_i32\00"
declare i32 @xor_value_i32(ptr)
@xor_value_i32_name = private constant [14 x i8] c"xor_value_i32\00"
declare i32 @xor_variable_i32(ptr, i32)
@xor_variable_i32_name = private constant [17 x i8] c"xor_variable_i32\00"
declare i1 @xor_test_i64(ptr)
@xor_test_i64_name = private constant [13 x i8] c"xor_test_i64\00"
declare i64 @xor_value_i64(ptr)
@xor_value_i64_name = private constant [14 x i8] c"xor_value_i64\00"
declare i64 @xor_variable_i64(ptr, i64)
@xor_variable_i64_name = private constant [17 x i8] c"xor_variable_i64\00"
declare i64 @bts_intrinsic_i64(ptr)
@bts_intrinsic_i64_name = private constant [18 x i8] c"bts_intrinsic_i64\00"
declare i8 @bts_rm_i64(ptr, i64)
@bts_rm_i64_name = private constant [11 x i8] c"bts_rm_i64\00"
declare i32 @btr_intrinsic_i32(ptr)
@btr_intrinsic_i32_name = private constant [18 x i8] c"btr_intrinsic_i32\00"
declare i8 @btr_rm_i32(ptr, i32)
@btr_rm_i32_name = private constant [11 x i8] c"btr_rm_i32\00"
declare i16 @btc_intrinsic_i16(ptr)
@btc_intrinsic_i16_name = private constant [18 x i8] c"btc_intrinsic_i16\00"
declare i8 @btc_rm_i16(ptr, i16)
@btc_rm_i16_name = private constant [11 x i8] c"btc_rm_i16\00"
declare i32 @or_branch_i32(ptr)
@or_branch_i32_name = private constant [14 x i8] c"or_branch_i32\00"
declare i32 @or_other_reader_i32(ptr)
@or_other_reader_i32_name = private constant [20 x i8] c"or_other_reader_i32\00"
declare i32 @xor_sign_old_i32(ptr)
@xor_sign_old_i32_name = private constant [17 x i8] c"xor_sign_old_i32\00"
declare i8 @or_byte_i8(ptr)
@or_byte_i8_name = private constant [11 x i8] c"or_byte_i8\00"

define i32 @main() {
  store i16 0, ptr @cell_i16
  %r1 = call i1 @or_test_i16(ptr @cell_i16)
  %m1 = load i16, ptr @cell_i16
  %rok1 = icmp eq i1 %r1, false
  %mok1 = icmp eq i16 %m1, -32768
  %ok1 = and i1 %rok1, %mok1
  call void @check(i1 %ok1, ptr @or_test_i16_name)
  store i16 -1, ptr @cell_i16
  %r2 = call i1 @or_test_i16(ptr @cell_i16)
  %m2 = load i16, ptr @cell_i16
  %rok2 = icmp eq i1 %r2, true
  %mok2 = icmp eq i16 %m2, -1
  %ok2 = and i1 %rok2, %mok2
  call void @check(i1 %ok2, ptr @or_test_i16_name)
  store i16 23130, ptr @cell_i16
  %r3 = call i1 @or_test_i16(ptr @cell_i16)
  %m3 = load i16, ptr @cell_i16
  %rok3 = icmp eq i1 %r3, false
  %mok3 = icmp eq i16 %m3, -9638
  %ok3 = and i1 %rok3, %mok3
  call void @check(i1 %ok3, ptr @or_test_i16_name)
  store i16 -32768, ptr @cell_i16
  %r4 = call i1 @or_test_i16(ptr @cell_i16)
  %m4 = load i16, ptr @cell_i16
  %rok4 = icmp eq i1 %r4, true
  %mok4 = icmp eq i16 %m4, -32768
  %ok4 = and i1 %rok4, %mok4
  call void @check(i1 %ok4, ptr @or_test_i16_name)
  store i16 1, ptr @cell_i16
  %r5 = call i1 @or_test_i16(ptr @cell_i16)
  %m5 = load i16, ptr @cell_i16
  %rok5 = icmp eq i1 %r5, false
  %mok5 = icmp eq i16 %m5, -32767
  %ok5 = and i1 %rok5, %mok5
  call void @check(i1 %ok5, ptr @or_test_i16_name)
  store i16 0, ptr @cell_i16
  %r6 = call i16 @or_value_i16(ptr @cell_i16)
  %m6 = load i16, ptr @cell_i16
  %rok6 = icmp eq i16 %r6, 0
  %mok6 = icmp eq i16 %m6, -32768
  %ok6 = and i1 %rok6, %mok6
  call void @check(i1 %ok6, ptr @or_value_i16_name)
  store i16 -1, ptr @cell_i16
  %r7 = call i16 @or_value_i16(ptr @cell_i16)
  %m7 = load i16, ptr @cell_i16
  %rok7 = icmp eq i16 %r7, -32768
  %mok7 = icmp eq i16 %m7, -1
  %ok7 = and i1 %rok7, %mok7
  call void @check(i1 %ok7, ptr @or_value_i16_name)
  store i16 23130, ptr @cell_i16
  %r8 = call i16 @or_value_i16(ptr @cell_i16)
  %m8 = load i16, ptr @cell_i16
  %rok8 = icmp eq i16 %r8, 0
  %mok8 = icmp eq i16 %m8, -9638
  %ok8 = and i1 %rok8, %mok8
  call void @check(i1 %ok8, ptr @or_value_i16_name)
  store i16 -32768, ptr @cell_i16
  %r9 = call i16 @or_value_i16(ptr @cell_i16)
  %m9 = load i16, ptr @cell_i16
  %rok9 = icmp eq i16 %r9, -32768
  %mok9 = icmp eq i16 %m9, -32768
  %ok9 = and i1 %rok9, %mok9
  call void @check(i1 %ok9, ptr @or_value_i16_name)
  store i16 1, ptr @cell_i16
  %r10 = call i16 @or_value_i16(ptr @cell_i16)
  %m10 = load i16, ptr @cell_i16
  %rok10 = icmp eq i16 %r10, 0
  %mok10 = icmp eq i16 %m10, -32767
  %ok10 = and i1 %rok10, %mok10
  call void @check(i1 %ok10, ptr @or_value_i16_name)
  store i16 0, ptr @cell_i16
  %r11 = call i16 @or_variable_i16(ptr @cell_i16, i16 0)
  %m11 = load i16, ptr @cell_i16
  %rok11 = icmp eq i16 %r11, -1
  %mok11 = icmp eq i16 %m11, 1
  %ok11 = and i1 %rok11, %mok11
  call void @check(i1 %ok11, ptr @or_variable_i16_name)
  store i16 0, ptr @cell_i16
  %r12 = call i16 @or_variable_i16(ptr @cell_i16, i16 1)
  %m12 = load i16, ptr @cell_i16
  %rok12 = icmp eq i16 %r12, -1
  %mok12 = icmp eq i16 %m12, 2
  %ok12 = and i1 %rok12, %mok12
  call void @check(i1 %ok12, ptr @or_variable_i16_name)
  store i16 0, ptr @cell_i16
  %r13 = call i16 @or_variable_i16(ptr @cell_i16, i16 8)
  %m13 = load i16, ptr @cell_i16
  %rok13 = icmp eq i16 %r13, -1
  %mok13 = icmp eq i16 %m13, 256
  %ok13 = and i1 %rok13, %mok13
  call void @check(i1 %ok13, ptr @or_variable_i16_name)
  store i16 0, ptr @cell_i16
  %r14 = call i16 @or_variable_i16(ptr @cell_i16, i16 15)
  %m14 = load i16, ptr @cell_i16
  %rok14 = icmp eq i16 %r14, -1
  %mok14 = icmp eq i16 %m14, -32768
  %ok14 = and i1 %rok14, %mok14
  call void @check(i1 %ok14, ptr @or_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r15 = call i16 @or_variable_i16(ptr @cell_i16, i16 0)
  %m15 = load i16, ptr @cell_i16
  %rok15 = icmp eq i16 %r15, 1
  %mok15 = icmp eq i16 %m15, -1
  %ok15 = and i1 %rok15, %mok15
  call void @check(i1 %ok15, ptr @or_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r16 = call i16 @or_variable_i16(ptr @cell_i16, i16 1)
  %m16 = load i16, ptr @cell_i16
  %rok16 = icmp eq i16 %r16, 2
  %mok16 = icmp eq i16 %m16, -1
  %ok16 = and i1 %rok16, %mok16
  call void @check(i1 %ok16, ptr @or_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r17 = call i16 @or_variable_i16(ptr @cell_i16, i16 8)
  %m17 = load i16, ptr @cell_i16
  %rok17 = icmp eq i16 %r17, 256
  %mok17 = icmp eq i16 %m17, -1
  %ok17 = and i1 %rok17, %mok17
  call void @check(i1 %ok17, ptr @or_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r18 = call i16 @or_variable_i16(ptr @cell_i16, i16 15)
  %m18 = load i16, ptr @cell_i16
  %rok18 = icmp eq i16 %r18, -32768
  %mok18 = icmp eq i16 %m18, -1
  %ok18 = and i1 %rok18, %mok18
  call void @check(i1 %ok18, ptr @or_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r19 = call i16 @or_variable_i16(ptr @cell_i16, i16 0)
  %m19 = load i16, ptr @cell_i16
  %rok19 = icmp eq i16 %r19, -1
  %mok19 = icmp eq i16 %m19, 23131
  %ok19 = and i1 %rok19, %mok19
  call void @check(i1 %ok19, ptr @or_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r20 = call i16 @or_variable_i16(ptr @cell_i16, i16 1)
  %m20 = load i16, ptr @cell_i16
  %rok20 = icmp eq i16 %r20, 2
  %mok20 = icmp eq i16 %m20, 23130
  %ok20 = and i1 %rok20, %mok20
  call void @check(i1 %ok20, ptr @or_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r21 = call i16 @or_variable_i16(ptr @cell_i16, i16 8)
  %m21 = load i16, ptr @cell_i16
  %rok21 = icmp eq i16 %r21, -1
  %mok21 = icmp eq i16 %m21, 23386
  %ok21 = and i1 %rok21, %mok21
  call void @check(i1 %ok21, ptr @or_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r22 = call i16 @or_variable_i16(ptr @cell_i16, i16 15)
  %m22 = load i16, ptr @cell_i16
  %rok22 = icmp eq i16 %r22, -1
  %mok22 = icmp eq i16 %m22, -9638
  %ok22 = and i1 %rok22, %mok22
  call void @check(i1 %ok22, ptr @or_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r23 = call i16 @or_variable_i16(ptr @cell_i16, i16 0)
  %m23 = load i16, ptr @cell_i16
  %rok23 = icmp eq i16 %r23, -1
  %mok23 = icmp eq i16 %m23, -32767
  %ok23 = and i1 %rok23, %mok23
  call void @check(i1 %ok23, ptr @or_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r24 = call i16 @or_variable_i16(ptr @cell_i16, i16 1)
  %m24 = load i16, ptr @cell_i16
  %rok24 = icmp eq i16 %r24, -1
  %mok24 = icmp eq i16 %m24, -32766
  %ok24 = and i1 %rok24, %mok24
  call void @check(i1 %ok24, ptr @or_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r25 = call i16 @or_variable_i16(ptr @cell_i16, i16 8)
  %m25 = load i16, ptr @cell_i16
  %rok25 = icmp eq i16 %r25, -1
  %mok25 = icmp eq i16 %m25, -32512
  %ok25 = and i1 %rok25, %mok25
  call void @check(i1 %ok25, ptr @or_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r26 = call i16 @or_variable_i16(ptr @cell_i16, i16 15)
  %m26 = load i16, ptr @cell_i16
  %rok26 = icmp eq i16 %r26, -32768
  %mok26 = icmp eq i16 %m26, -32768
  %ok26 = and i1 %rok26, %mok26
  call void @check(i1 %ok26, ptr @or_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r27 = call i16 @or_variable_i16(ptr @cell_i16, i16 0)
  %m27 = load i16, ptr @cell_i16
  %rok27 = icmp eq i16 %r27, 1
  %mok27 = icmp eq i16 %m27, 1
  %ok27 = and i1 %rok27, %mok27
  call void @check(i1 %ok27, ptr @or_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r28 = call i16 @or_variable_i16(ptr @cell_i16, i16 1)
  %m28 = load i16, ptr @cell_i16
  %rok28 = icmp eq i16 %r28, -1
  %mok28 = icmp eq i16 %m28, 3
  %ok28 = and i1 %rok28, %mok28
  call void @check(i1 %ok28, ptr @or_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r29 = call i16 @or_variable_i16(ptr @cell_i16, i16 8)
  %m29 = load i16, ptr @cell_i16
  %rok29 = icmp eq i16 %r29, -1
  %mok29 = icmp eq i16 %m29, 257
  %ok29 = and i1 %rok29, %mok29
  call void @check(i1 %ok29, ptr @or_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r30 = call i16 @or_variable_i16(ptr @cell_i16, i16 15)
  %m30 = load i16, ptr @cell_i16
  %rok30 = icmp eq i16 %r30, -1
  %mok30 = icmp eq i16 %m30, -32767
  %ok30 = and i1 %rok30, %mok30
  call void @check(i1 %ok30, ptr @or_variable_i16_name)
  store i32 0, ptr @cell_i32
  %r31 = call i1 @or_test_i32(ptr @cell_i32)
  %m31 = load i32, ptr @cell_i32
  %rok31 = icmp eq i1 %r31, false
  %mok31 = icmp eq i32 %m31, 16
  %ok31 = and i1 %rok31, %mok31
  call void @check(i1 %ok31, ptr @or_test_i32_name)
  store i32 -1, ptr @cell_i32
  %r32 = call i1 @or_test_i32(ptr @cell_i32)
  %m32 = load i32, ptr @cell_i32
  %rok32 = icmp eq i1 %r32, true
  %mok32 = icmp eq i32 %m32, -1
  %ok32 = and i1 %rok32, %mok32
  call void @check(i1 %ok32, ptr @or_test_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r33 = call i1 @or_test_i32(ptr @cell_i32)
  %m33 = load i32, ptr @cell_i32
  %rok33 = icmp eq i1 %r33, true
  %mok33 = icmp eq i32 %m33, 1515870810
  %ok33 = and i1 %rok33, %mok33
  call void @check(i1 %ok33, ptr @or_test_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r34 = call i1 @or_test_i32(ptr @cell_i32)
  %m34 = load i32, ptr @cell_i32
  %rok34 = icmp eq i1 %r34, false
  %mok34 = icmp eq i32 %m34, -2147483632
  %ok34 = and i1 %rok34, %mok34
  call void @check(i1 %ok34, ptr @or_test_i32_name)
  store i32 1, ptr @cell_i32
  %r35 = call i1 @or_test_i32(ptr @cell_i32)
  %m35 = load i32, ptr @cell_i32
  %rok35 = icmp eq i1 %r35, false
  %mok35 = icmp eq i32 %m35, 17
  %ok35 = and i1 %rok35, %mok35
  call void @check(i1 %ok35, ptr @or_test_i32_name)
  store i32 0, ptr @cell_i32
  %r36 = call i32 @or_value_i32(ptr @cell_i32)
  %m36 = load i32, ptr @cell_i32
  %rok36 = icmp eq i32 %r36, 0
  %mok36 = icmp eq i32 %m36, 16
  %ok36 = and i1 %rok36, %mok36
  call void @check(i1 %ok36, ptr @or_value_i32_name)
  store i32 -1, ptr @cell_i32
  %r37 = call i32 @or_value_i32(ptr @cell_i32)
  %m37 = load i32, ptr @cell_i32
  %rok37 = icmp eq i32 %r37, 16
  %mok37 = icmp eq i32 %m37, -1
  %ok37 = and i1 %rok37, %mok37
  call void @check(i1 %ok37, ptr @or_value_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r38 = call i32 @or_value_i32(ptr @cell_i32)
  %m38 = load i32, ptr @cell_i32
  %rok38 = icmp eq i32 %r38, 16
  %mok38 = icmp eq i32 %m38, 1515870810
  %ok38 = and i1 %rok38, %mok38
  call void @check(i1 %ok38, ptr @or_value_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r39 = call i32 @or_value_i32(ptr @cell_i32)
  %m39 = load i32, ptr @cell_i32
  %rok39 = icmp eq i32 %r39, 0
  %mok39 = icmp eq i32 %m39, -2147483632
  %ok39 = and i1 %rok39, %mok39
  call void @check(i1 %ok39, ptr @or_value_i32_name)
  store i32 1, ptr @cell_i32
  %r40 = call i32 @or_value_i32(ptr @cell_i32)
  %m40 = load i32, ptr @cell_i32
  %rok40 = icmp eq i32 %r40, 0
  %mok40 = icmp eq i32 %m40, 17
  %ok40 = and i1 %rok40, %mok40
  call void @check(i1 %ok40, ptr @or_value_i32_name)
  store i32 0, ptr @cell_i32
  %r41 = call i32 @or_variable_i32(ptr @cell_i32, i32 0)
  %m41 = load i32, ptr @cell_i32
  %rok41 = icmp eq i32 %r41, -1
  %mok41 = icmp eq i32 %m41, 1
  %ok41 = and i1 %rok41, %mok41
  call void @check(i1 %ok41, ptr @or_variable_i32_name)
  store i32 0, ptr @cell_i32
  %r42 = call i32 @or_variable_i32(ptr @cell_i32, i32 1)
  %m42 = load i32, ptr @cell_i32
  %rok42 = icmp eq i32 %r42, -1
  %mok42 = icmp eq i32 %m42, 2
  %ok42 = and i1 %rok42, %mok42
  call void @check(i1 %ok42, ptr @or_variable_i32_name)
  store i32 0, ptr @cell_i32
  %r43 = call i32 @or_variable_i32(ptr @cell_i32, i32 16)
  %m43 = load i32, ptr @cell_i32
  %rok43 = icmp eq i32 %r43, -1
  %mok43 = icmp eq i32 %m43, 65536
  %ok43 = and i1 %rok43, %mok43
  call void @check(i1 %ok43, ptr @or_variable_i32_name)
  store i32 0, ptr @cell_i32
  %r44 = call i32 @or_variable_i32(ptr @cell_i32, i32 31)
  %m44 = load i32, ptr @cell_i32
  %rok44 = icmp eq i32 %r44, -1
  %mok44 = icmp eq i32 %m44, -2147483648
  %ok44 = and i1 %rok44, %mok44
  call void @check(i1 %ok44, ptr @or_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r45 = call i32 @or_variable_i32(ptr @cell_i32, i32 0)
  %m45 = load i32, ptr @cell_i32
  %rok45 = icmp eq i32 %r45, 1
  %mok45 = icmp eq i32 %m45, -1
  %ok45 = and i1 %rok45, %mok45
  call void @check(i1 %ok45, ptr @or_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r46 = call i32 @or_variable_i32(ptr @cell_i32, i32 1)
  %m46 = load i32, ptr @cell_i32
  %rok46 = icmp eq i32 %r46, 2
  %mok46 = icmp eq i32 %m46, -1
  %ok46 = and i1 %rok46, %mok46
  call void @check(i1 %ok46, ptr @or_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r47 = call i32 @or_variable_i32(ptr @cell_i32, i32 16)
  %m47 = load i32, ptr @cell_i32
  %rok47 = icmp eq i32 %r47, 65536
  %mok47 = icmp eq i32 %m47, -1
  %ok47 = and i1 %rok47, %mok47
  call void @check(i1 %ok47, ptr @or_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r48 = call i32 @or_variable_i32(ptr @cell_i32, i32 31)
  %m48 = load i32, ptr @cell_i32
  %rok48 = icmp eq i32 %r48, -2147483648
  %mok48 = icmp eq i32 %m48, -1
  %ok48 = and i1 %rok48, %mok48
  call void @check(i1 %ok48, ptr @or_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r49 = call i32 @or_variable_i32(ptr @cell_i32, i32 0)
  %m49 = load i32, ptr @cell_i32
  %rok49 = icmp eq i32 %r49, -1
  %mok49 = icmp eq i32 %m49, 1515870811
  %ok49 = and i1 %rok49, %mok49
  call void @check(i1 %ok49, ptr @or_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r50 = call i32 @or_variable_i32(ptr @cell_i32, i32 1)
  %m50 = load i32, ptr @cell_i32
  %rok50 = icmp eq i32 %r50, 2
  %mok50 = icmp eq i32 %m50, 1515870810
  %ok50 = and i1 %rok50, %mok50
  call void @check(i1 %ok50, ptr @or_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r51 = call i32 @or_variable_i32(ptr @cell_i32, i32 16)
  %m51 = load i32, ptr @cell_i32
  %rok51 = icmp eq i32 %r51, -1
  %mok51 = icmp eq i32 %m51, 1515936346
  %ok51 = and i1 %rok51, %mok51
  call void @check(i1 %ok51, ptr @or_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r52 = call i32 @or_variable_i32(ptr @cell_i32, i32 31)
  %m52 = load i32, ptr @cell_i32
  %rok52 = icmp eq i32 %r52, -1
  %mok52 = icmp eq i32 %m52, -631612838
  %ok52 = and i1 %rok52, %mok52
  call void @check(i1 %ok52, ptr @or_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r53 = call i32 @or_variable_i32(ptr @cell_i32, i32 0)
  %m53 = load i32, ptr @cell_i32
  %rok53 = icmp eq i32 %r53, -1
  %mok53 = icmp eq i32 %m53, -2147483647
  %ok53 = and i1 %rok53, %mok53
  call void @check(i1 %ok53, ptr @or_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r54 = call i32 @or_variable_i32(ptr @cell_i32, i32 1)
  %m54 = load i32, ptr @cell_i32
  %rok54 = icmp eq i32 %r54, -1
  %mok54 = icmp eq i32 %m54, -2147483646
  %ok54 = and i1 %rok54, %mok54
  call void @check(i1 %ok54, ptr @or_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r55 = call i32 @or_variable_i32(ptr @cell_i32, i32 16)
  %m55 = load i32, ptr @cell_i32
  %rok55 = icmp eq i32 %r55, -1
  %mok55 = icmp eq i32 %m55, -2147418112
  %ok55 = and i1 %rok55, %mok55
  call void @check(i1 %ok55, ptr @or_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r56 = call i32 @or_variable_i32(ptr @cell_i32, i32 31)
  %m56 = load i32, ptr @cell_i32
  %rok56 = icmp eq i32 %r56, -2147483648
  %mok56 = icmp eq i32 %m56, -2147483648
  %ok56 = and i1 %rok56, %mok56
  call void @check(i1 %ok56, ptr @or_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r57 = call i32 @or_variable_i32(ptr @cell_i32, i32 0)
  %m57 = load i32, ptr @cell_i32
  %rok57 = icmp eq i32 %r57, 1
  %mok57 = icmp eq i32 %m57, 1
  %ok57 = and i1 %rok57, %mok57
  call void @check(i1 %ok57, ptr @or_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r58 = call i32 @or_variable_i32(ptr @cell_i32, i32 1)
  %m58 = load i32, ptr @cell_i32
  %rok58 = icmp eq i32 %r58, -1
  %mok58 = icmp eq i32 %m58, 3
  %ok58 = and i1 %rok58, %mok58
  call void @check(i1 %ok58, ptr @or_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r59 = call i32 @or_variable_i32(ptr @cell_i32, i32 16)
  %m59 = load i32, ptr @cell_i32
  %rok59 = icmp eq i32 %r59, -1
  %mok59 = icmp eq i32 %m59, 65537
  %ok59 = and i1 %rok59, %mok59
  call void @check(i1 %ok59, ptr @or_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r60 = call i32 @or_variable_i32(ptr @cell_i32, i32 31)
  %m60 = load i32, ptr @cell_i32
  %rok60 = icmp eq i32 %r60, -1
  %mok60 = icmp eq i32 %m60, -2147483647
  %ok60 = and i1 %rok60, %mok60
  call void @check(i1 %ok60, ptr @or_variable_i32_name)
  store i64 0, ptr @cell_i64
  %r61 = call i1 @or_test_i64(ptr @cell_i64)
  %m61 = load i64, ptr @cell_i64
  %rok61 = icmp eq i1 %r61, false
  %mok61 = icmp eq i64 %m61, -9223372036854775808
  %ok61 = and i1 %rok61, %mok61
  call void @check(i1 %ok61, ptr @or_test_i64_name)
  store i64 -1, ptr @cell_i64
  %r62 = call i1 @or_test_i64(ptr @cell_i64)
  %m62 = load i64, ptr @cell_i64
  %rok62 = icmp eq i1 %r62, true
  %mok62 = icmp eq i64 %m62, -1
  %ok62 = and i1 %rok62, %mok62
  call void @check(i1 %ok62, ptr @or_test_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r63 = call i1 @or_test_i64(ptr @cell_i64)
  %m63 = load i64, ptr @cell_i64
  %rok63 = icmp eq i1 %r63, false
  %mok63 = icmp eq i64 %m63, -2712756481427875238
  %ok63 = and i1 %rok63, %mok63
  call void @check(i1 %ok63, ptr @or_test_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r64 = call i1 @or_test_i64(ptr @cell_i64)
  %m64 = load i64, ptr @cell_i64
  %rok64 = icmp eq i1 %r64, true
  %mok64 = icmp eq i64 %m64, -9223372036854775808
  %ok64 = and i1 %rok64, %mok64
  call void @check(i1 %ok64, ptr @or_test_i64_name)
  store i64 1, ptr @cell_i64
  %r65 = call i1 @or_test_i64(ptr @cell_i64)
  %m65 = load i64, ptr @cell_i64
  %rok65 = icmp eq i1 %r65, false
  %mok65 = icmp eq i64 %m65, -9223372036854775807
  %ok65 = and i1 %rok65, %mok65
  call void @check(i1 %ok65, ptr @or_test_i64_name)
  store i64 0, ptr @cell_i64
  %r66 = call i64 @or_value_i64(ptr @cell_i64)
  %m66 = load i64, ptr @cell_i64
  %rok66 = icmp eq i64 %r66, 0
  %mok66 = icmp eq i64 %m66, -9223372036854775808
  %ok66 = and i1 %rok66, %mok66
  call void @check(i1 %ok66, ptr @or_value_i64_name)
  store i64 -1, ptr @cell_i64
  %r67 = call i64 @or_value_i64(ptr @cell_i64)
  %m67 = load i64, ptr @cell_i64
  %rok67 = icmp eq i64 %r67, -9223372036854775808
  %mok67 = icmp eq i64 %m67, -1
  %ok67 = and i1 %rok67, %mok67
  call void @check(i1 %ok67, ptr @or_value_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r68 = call i64 @or_value_i64(ptr @cell_i64)
  %m68 = load i64, ptr @cell_i64
  %rok68 = icmp eq i64 %r68, 0
  %mok68 = icmp eq i64 %m68, -2712756481427875238
  %ok68 = and i1 %rok68, %mok68
  call void @check(i1 %ok68, ptr @or_value_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r69 = call i64 @or_value_i64(ptr @cell_i64)
  %m69 = load i64, ptr @cell_i64
  %rok69 = icmp eq i64 %r69, -9223372036854775808
  %mok69 = icmp eq i64 %m69, -9223372036854775808
  %ok69 = and i1 %rok69, %mok69
  call void @check(i1 %ok69, ptr @or_value_i64_name)
  store i64 1, ptr @cell_i64
  %r70 = call i64 @or_value_i64(ptr @cell_i64)
  %m70 = load i64, ptr @cell_i64
  %rok70 = icmp eq i64 %r70, 0
  %mok70 = icmp eq i64 %m70, -9223372036854775807
  %ok70 = and i1 %rok70, %mok70
  call void @check(i1 %ok70, ptr @or_value_i64_name)
  store i64 0, ptr @cell_i64
  %r71 = call i64 @or_variable_i64(ptr @cell_i64, i64 0)
  %m71 = load i64, ptr @cell_i64
  %rok71 = icmp eq i64 %r71, -1
  %mok71 = icmp eq i64 %m71, 1
  %ok71 = and i1 %rok71, %mok71
  call void @check(i1 %ok71, ptr @or_variable_i64_name)
  store i64 0, ptr @cell_i64
  %r72 = call i64 @or_variable_i64(ptr @cell_i64, i64 1)
  %m72 = load i64, ptr @cell_i64
  %rok72 = icmp eq i64 %r72, -1
  %mok72 = icmp eq i64 %m72, 2
  %ok72 = and i1 %rok72, %mok72
  call void @check(i1 %ok72, ptr @or_variable_i64_name)
  store i64 0, ptr @cell_i64
  %r73 = call i64 @or_variable_i64(ptr @cell_i64, i64 32)
  %m73 = load i64, ptr @cell_i64
  %rok73 = icmp eq i64 %r73, -1
  %mok73 = icmp eq i64 %m73, 4294967296
  %ok73 = and i1 %rok73, %mok73
  call void @check(i1 %ok73, ptr @or_variable_i64_name)
  store i64 0, ptr @cell_i64
  %r74 = call i64 @or_variable_i64(ptr @cell_i64, i64 63)
  %m74 = load i64, ptr @cell_i64
  %rok74 = icmp eq i64 %r74, -1
  %mok74 = icmp eq i64 %m74, -9223372036854775808
  %ok74 = and i1 %rok74, %mok74
  call void @check(i1 %ok74, ptr @or_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r75 = call i64 @or_variable_i64(ptr @cell_i64, i64 0)
  %m75 = load i64, ptr @cell_i64
  %rok75 = icmp eq i64 %r75, 1
  %mok75 = icmp eq i64 %m75, -1
  %ok75 = and i1 %rok75, %mok75
  call void @check(i1 %ok75, ptr @or_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r76 = call i64 @or_variable_i64(ptr @cell_i64, i64 1)
  %m76 = load i64, ptr @cell_i64
  %rok76 = icmp eq i64 %r76, 2
  %mok76 = icmp eq i64 %m76, -1
  %ok76 = and i1 %rok76, %mok76
  call void @check(i1 %ok76, ptr @or_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r77 = call i64 @or_variable_i64(ptr @cell_i64, i64 32)
  %m77 = load i64, ptr @cell_i64
  %rok77 = icmp eq i64 %r77, 4294967296
  %mok77 = icmp eq i64 %m77, -1
  %ok77 = and i1 %rok77, %mok77
  call void @check(i1 %ok77, ptr @or_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r78 = call i64 @or_variable_i64(ptr @cell_i64, i64 63)
  %m78 = load i64, ptr @cell_i64
  %rok78 = icmp eq i64 %r78, -9223372036854775808
  %mok78 = icmp eq i64 %m78, -1
  %ok78 = and i1 %rok78, %mok78
  call void @check(i1 %ok78, ptr @or_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r79 = call i64 @or_variable_i64(ptr @cell_i64, i64 0)
  %m79 = load i64, ptr @cell_i64
  %rok79 = icmp eq i64 %r79, -1
  %mok79 = icmp eq i64 %m79, 6510615555426900571
  %ok79 = and i1 %rok79, %mok79
  call void @check(i1 %ok79, ptr @or_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r80 = call i64 @or_variable_i64(ptr @cell_i64, i64 1)
  %m80 = load i64, ptr @cell_i64
  %rok80 = icmp eq i64 %r80, 2
  %mok80 = icmp eq i64 %m80, 6510615555426900570
  %ok80 = and i1 %rok80, %mok80
  call void @check(i1 %ok80, ptr @or_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r81 = call i64 @or_variable_i64(ptr @cell_i64, i64 32)
  %m81 = load i64, ptr @cell_i64
  %rok81 = icmp eq i64 %r81, -1
  %mok81 = icmp eq i64 %m81, 6510615559721867866
  %ok81 = and i1 %rok81, %mok81
  call void @check(i1 %ok81, ptr @or_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r82 = call i64 @or_variable_i64(ptr @cell_i64, i64 63)
  %m82 = load i64, ptr @cell_i64
  %rok82 = icmp eq i64 %r82, -1
  %mok82 = icmp eq i64 %m82, -2712756481427875238
  %ok82 = and i1 %rok82, %mok82
  call void @check(i1 %ok82, ptr @or_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r83 = call i64 @or_variable_i64(ptr @cell_i64, i64 0)
  %m83 = load i64, ptr @cell_i64
  %rok83 = icmp eq i64 %r83, -1
  %mok83 = icmp eq i64 %m83, -9223372036854775807
  %ok83 = and i1 %rok83, %mok83
  call void @check(i1 %ok83, ptr @or_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r84 = call i64 @or_variable_i64(ptr @cell_i64, i64 1)
  %m84 = load i64, ptr @cell_i64
  %rok84 = icmp eq i64 %r84, -1
  %mok84 = icmp eq i64 %m84, -9223372036854775806
  %ok84 = and i1 %rok84, %mok84
  call void @check(i1 %ok84, ptr @or_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r85 = call i64 @or_variable_i64(ptr @cell_i64, i64 32)
  %m85 = load i64, ptr @cell_i64
  %rok85 = icmp eq i64 %r85, -1
  %mok85 = icmp eq i64 %m85, -9223372032559808512
  %ok85 = and i1 %rok85, %mok85
  call void @check(i1 %ok85, ptr @or_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r86 = call i64 @or_variable_i64(ptr @cell_i64, i64 63)
  %m86 = load i64, ptr @cell_i64
  %rok86 = icmp eq i64 %r86, -9223372036854775808
  %mok86 = icmp eq i64 %m86, -9223372036854775808
  %ok86 = and i1 %rok86, %mok86
  call void @check(i1 %ok86, ptr @or_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r87 = call i64 @or_variable_i64(ptr @cell_i64, i64 0)
  %m87 = load i64, ptr @cell_i64
  %rok87 = icmp eq i64 %r87, 1
  %mok87 = icmp eq i64 %m87, 1
  %ok87 = and i1 %rok87, %mok87
  call void @check(i1 %ok87, ptr @or_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r88 = call i64 @or_variable_i64(ptr @cell_i64, i64 1)
  %m88 = load i64, ptr @cell_i64
  %rok88 = icmp eq i64 %r88, -1
  %mok88 = icmp eq i64 %m88, 3
  %ok88 = and i1 %rok88, %mok88
  call void @check(i1 %ok88, ptr @or_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r89 = call i64 @or_variable_i64(ptr @cell_i64, i64 32)
  %m89 = load i64, ptr @cell_i64
  %rok89 = icmp eq i64 %r89, -1
  %mok89 = icmp eq i64 %m89, 4294967297
  %ok89 = and i1 %rok89, %mok89
  call void @check(i1 %ok89, ptr @or_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r90 = call i64 @or_variable_i64(ptr @cell_i64, i64 63)
  %m90 = load i64, ptr @cell_i64
  %rok90 = icmp eq i64 %r90, -1
  %mok90 = icmp eq i64 %m90, -9223372036854775807
  %ok90 = and i1 %rok90, %mok90
  call void @check(i1 %ok90, ptr @or_variable_i64_name)
  store i16 0, ptr @cell_i16
  %r91 = call i1 @and_test_i16(ptr @cell_i16)
  %m91 = load i16, ptr @cell_i16
  %rok91 = icmp eq i1 %r91, false
  %mok91 = icmp eq i16 %m91, 0
  %ok91 = and i1 %rok91, %mok91
  call void @check(i1 %ok91, ptr @and_test_i16_name)
  store i16 -1, ptr @cell_i16
  %r92 = call i1 @and_test_i16(ptr @cell_i16)
  %m92 = load i16, ptr @cell_i16
  %rok92 = icmp eq i1 %r92, true
  %mok92 = icmp eq i16 %m92, 32767
  %ok92 = and i1 %rok92, %mok92
  call void @check(i1 %ok92, ptr @and_test_i16_name)
  store i16 23130, ptr @cell_i16
  %r93 = call i1 @and_test_i16(ptr @cell_i16)
  %m93 = load i16, ptr @cell_i16
  %rok93 = icmp eq i1 %r93, false
  %mok93 = icmp eq i16 %m93, 23130
  %ok93 = and i1 %rok93, %mok93
  call void @check(i1 %ok93, ptr @and_test_i16_name)
  store i16 -32768, ptr @cell_i16
  %r94 = call i1 @and_test_i16(ptr @cell_i16)
  %m94 = load i16, ptr @cell_i16
  %rok94 = icmp eq i1 %r94, true
  %mok94 = icmp eq i16 %m94, 0
  %ok94 = and i1 %rok94, %mok94
  call void @check(i1 %ok94, ptr @and_test_i16_name)
  store i16 1, ptr @cell_i16
  %r95 = call i1 @and_test_i16(ptr @cell_i16)
  %m95 = load i16, ptr @cell_i16
  %rok95 = icmp eq i1 %r95, false
  %mok95 = icmp eq i16 %m95, 1
  %ok95 = and i1 %rok95, %mok95
  call void @check(i1 %ok95, ptr @and_test_i16_name)
  store i16 0, ptr @cell_i16
  %r96 = call i16 @and_value_i16(ptr @cell_i16)
  %m96 = load i16, ptr @cell_i16
  %rok96 = icmp eq i16 %r96, 0
  %mok96 = icmp eq i16 %m96, 0
  %ok96 = and i1 %rok96, %mok96
  call void @check(i1 %ok96, ptr @and_value_i16_name)
  store i16 -1, ptr @cell_i16
  %r97 = call i16 @and_value_i16(ptr @cell_i16)
  %m97 = load i16, ptr @cell_i16
  %rok97 = icmp eq i16 %r97, -32768
  %mok97 = icmp eq i16 %m97, 32767
  %ok97 = and i1 %rok97, %mok97
  call void @check(i1 %ok97, ptr @and_value_i16_name)
  store i16 23130, ptr @cell_i16
  %r98 = call i16 @and_value_i16(ptr @cell_i16)
  %m98 = load i16, ptr @cell_i16
  %rok98 = icmp eq i16 %r98, 0
  %mok98 = icmp eq i16 %m98, 23130
  %ok98 = and i1 %rok98, %mok98
  call void @check(i1 %ok98, ptr @and_value_i16_name)
  store i16 -32768, ptr @cell_i16
  %r99 = call i16 @and_value_i16(ptr @cell_i16)
  %m99 = load i16, ptr @cell_i16
  %rok99 = icmp eq i16 %r99, -32768
  %mok99 = icmp eq i16 %m99, 0
  %ok99 = and i1 %rok99, %mok99
  call void @check(i1 %ok99, ptr @and_value_i16_name)
  store i16 1, ptr @cell_i16
  %r100 = call i16 @and_value_i16(ptr @cell_i16)
  %m100 = load i16, ptr @cell_i16
  %rok100 = icmp eq i16 %r100, 0
  %mok100 = icmp eq i16 %m100, 1
  %ok100 = and i1 %rok100, %mok100
  call void @check(i1 %ok100, ptr @and_value_i16_name)
  store i16 0, ptr @cell_i16
  %r101 = call i16 @and_variable_i16(ptr @cell_i16, i16 0)
  %m101 = load i16, ptr @cell_i16
  %rok101 = icmp eq i16 %r101, -1
  %mok101 = icmp eq i16 %m101, 0
  %ok101 = and i1 %rok101, %mok101
  call void @check(i1 %ok101, ptr @and_variable_i16_name)
  store i16 0, ptr @cell_i16
  %r102 = call i16 @and_variable_i16(ptr @cell_i16, i16 1)
  %m102 = load i16, ptr @cell_i16
  %rok102 = icmp eq i16 %r102, -1
  %mok102 = icmp eq i16 %m102, 0
  %ok102 = and i1 %rok102, %mok102
  call void @check(i1 %ok102, ptr @and_variable_i16_name)
  store i16 0, ptr @cell_i16
  %r103 = call i16 @and_variable_i16(ptr @cell_i16, i16 8)
  %m103 = load i16, ptr @cell_i16
  %rok103 = icmp eq i16 %r103, -1
  %mok103 = icmp eq i16 %m103, 0
  %ok103 = and i1 %rok103, %mok103
  call void @check(i1 %ok103, ptr @and_variable_i16_name)
  store i16 0, ptr @cell_i16
  %r104 = call i16 @and_variable_i16(ptr @cell_i16, i16 15)
  %m104 = load i16, ptr @cell_i16
  %rok104 = icmp eq i16 %r104, -1
  %mok104 = icmp eq i16 %m104, 0
  %ok104 = and i1 %rok104, %mok104
  call void @check(i1 %ok104, ptr @and_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r105 = call i16 @and_variable_i16(ptr @cell_i16, i16 0)
  %m105 = load i16, ptr @cell_i16
  %rok105 = icmp eq i16 %r105, 1
  %mok105 = icmp eq i16 %m105, -2
  %ok105 = and i1 %rok105, %mok105
  call void @check(i1 %ok105, ptr @and_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r106 = call i16 @and_variable_i16(ptr @cell_i16, i16 1)
  %m106 = load i16, ptr @cell_i16
  %rok106 = icmp eq i16 %r106, 2
  %mok106 = icmp eq i16 %m106, -3
  %ok106 = and i1 %rok106, %mok106
  call void @check(i1 %ok106, ptr @and_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r107 = call i16 @and_variable_i16(ptr @cell_i16, i16 8)
  %m107 = load i16, ptr @cell_i16
  %rok107 = icmp eq i16 %r107, 256
  %mok107 = icmp eq i16 %m107, -257
  %ok107 = and i1 %rok107, %mok107
  call void @check(i1 %ok107, ptr @and_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r108 = call i16 @and_variable_i16(ptr @cell_i16, i16 15)
  %m108 = load i16, ptr @cell_i16
  %rok108 = icmp eq i16 %r108, -32768
  %mok108 = icmp eq i16 %m108, 32767
  %ok108 = and i1 %rok108, %mok108
  call void @check(i1 %ok108, ptr @and_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r109 = call i16 @and_variable_i16(ptr @cell_i16, i16 0)
  %m109 = load i16, ptr @cell_i16
  %rok109 = icmp eq i16 %r109, -1
  %mok109 = icmp eq i16 %m109, 23130
  %ok109 = and i1 %rok109, %mok109
  call void @check(i1 %ok109, ptr @and_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r110 = call i16 @and_variable_i16(ptr @cell_i16, i16 1)
  %m110 = load i16, ptr @cell_i16
  %rok110 = icmp eq i16 %r110, 2
  %mok110 = icmp eq i16 %m110, 23128
  %ok110 = and i1 %rok110, %mok110
  call void @check(i1 %ok110, ptr @and_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r111 = call i16 @and_variable_i16(ptr @cell_i16, i16 8)
  %m111 = load i16, ptr @cell_i16
  %rok111 = icmp eq i16 %r111, -1
  %mok111 = icmp eq i16 %m111, 23130
  %ok111 = and i1 %rok111, %mok111
  call void @check(i1 %ok111, ptr @and_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r112 = call i16 @and_variable_i16(ptr @cell_i16, i16 15)
  %m112 = load i16, ptr @cell_i16
  %rok112 = icmp eq i16 %r112, -1
  %mok112 = icmp eq i16 %m112, 23130
  %ok112 = and i1 %rok112, %mok112
  call void @check(i1 %ok112, ptr @and_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r113 = call i16 @and_variable_i16(ptr @cell_i16, i16 0)
  %m113 = load i16, ptr @cell_i16
  %rok113 = icmp eq i16 %r113, -1
  %mok113 = icmp eq i16 %m113, -32768
  %ok113 = and i1 %rok113, %mok113
  call void @check(i1 %ok113, ptr @and_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r114 = call i16 @and_variable_i16(ptr @cell_i16, i16 1)
  %m114 = load i16, ptr @cell_i16
  %rok114 = icmp eq i16 %r114, -1
  %mok114 = icmp eq i16 %m114, -32768
  %ok114 = and i1 %rok114, %mok114
  call void @check(i1 %ok114, ptr @and_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r115 = call i16 @and_variable_i16(ptr @cell_i16, i16 8)
  %m115 = load i16, ptr @cell_i16
  %rok115 = icmp eq i16 %r115, -1
  %mok115 = icmp eq i16 %m115, -32768
  %ok115 = and i1 %rok115, %mok115
  call void @check(i1 %ok115, ptr @and_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r116 = call i16 @and_variable_i16(ptr @cell_i16, i16 15)
  %m116 = load i16, ptr @cell_i16
  %rok116 = icmp eq i16 %r116, -32768
  %mok116 = icmp eq i16 %m116, 0
  %ok116 = and i1 %rok116, %mok116
  call void @check(i1 %ok116, ptr @and_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r117 = call i16 @and_variable_i16(ptr @cell_i16, i16 0)
  %m117 = load i16, ptr @cell_i16
  %rok117 = icmp eq i16 %r117, 1
  %mok117 = icmp eq i16 %m117, 0
  %ok117 = and i1 %rok117, %mok117
  call void @check(i1 %ok117, ptr @and_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r118 = call i16 @and_variable_i16(ptr @cell_i16, i16 1)
  %m118 = load i16, ptr @cell_i16
  %rok118 = icmp eq i16 %r118, -1
  %mok118 = icmp eq i16 %m118, 1
  %ok118 = and i1 %rok118, %mok118
  call void @check(i1 %ok118, ptr @and_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r119 = call i16 @and_variable_i16(ptr @cell_i16, i16 8)
  %m119 = load i16, ptr @cell_i16
  %rok119 = icmp eq i16 %r119, -1
  %mok119 = icmp eq i16 %m119, 1
  %ok119 = and i1 %rok119, %mok119
  call void @check(i1 %ok119, ptr @and_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r120 = call i16 @and_variable_i16(ptr @cell_i16, i16 15)
  %m120 = load i16, ptr @cell_i16
  %rok120 = icmp eq i16 %r120, -1
  %mok120 = icmp eq i16 %m120, 1
  %ok120 = and i1 %rok120, %mok120
  call void @check(i1 %ok120, ptr @and_variable_i16_name)
  store i32 0, ptr @cell_i32
  %r121 = call i1 @and_test_i32(ptr @cell_i32)
  %m121 = load i32, ptr @cell_i32
  %rok121 = icmp eq i1 %r121, false
  %mok121 = icmp eq i32 %m121, 0
  %ok121 = and i1 %rok121, %mok121
  call void @check(i1 %ok121, ptr @and_test_i32_name)
  store i32 -1, ptr @cell_i32
  %r122 = call i1 @and_test_i32(ptr @cell_i32)
  %m122 = load i32, ptr @cell_i32
  %rok122 = icmp eq i1 %r122, true
  %mok122 = icmp eq i32 %m122, -17
  %ok122 = and i1 %rok122, %mok122
  call void @check(i1 %ok122, ptr @and_test_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r123 = call i1 @and_test_i32(ptr @cell_i32)
  %m123 = load i32, ptr @cell_i32
  %rok123 = icmp eq i1 %r123, true
  %mok123 = icmp eq i32 %m123, 1515870794
  %ok123 = and i1 %rok123, %mok123
  call void @check(i1 %ok123, ptr @and_test_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r124 = call i1 @and_test_i32(ptr @cell_i32)
  %m124 = load i32, ptr @cell_i32
  %rok124 = icmp eq i1 %r124, false
  %mok124 = icmp eq i32 %m124, -2147483648
  %ok124 = and i1 %rok124, %mok124
  call void @check(i1 %ok124, ptr @and_test_i32_name)
  store i32 1, ptr @cell_i32
  %r125 = call i1 @and_test_i32(ptr @cell_i32)
  %m125 = load i32, ptr @cell_i32
  %rok125 = icmp eq i1 %r125, false
  %mok125 = icmp eq i32 %m125, 1
  %ok125 = and i1 %rok125, %mok125
  call void @check(i1 %ok125, ptr @and_test_i32_name)
  store i32 0, ptr @cell_i32
  %r126 = call i32 @and_value_i32(ptr @cell_i32)
  %m126 = load i32, ptr @cell_i32
  %rok126 = icmp eq i32 %r126, 0
  %mok126 = icmp eq i32 %m126, 0
  %ok126 = and i1 %rok126, %mok126
  call void @check(i1 %ok126, ptr @and_value_i32_name)
  store i32 -1, ptr @cell_i32
  %r127 = call i32 @and_value_i32(ptr @cell_i32)
  %m127 = load i32, ptr @cell_i32
  %rok127 = icmp eq i32 %r127, 16
  %mok127 = icmp eq i32 %m127, -17
  %ok127 = and i1 %rok127, %mok127
  call void @check(i1 %ok127, ptr @and_value_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r128 = call i32 @and_value_i32(ptr @cell_i32)
  %m128 = load i32, ptr @cell_i32
  %rok128 = icmp eq i32 %r128, 16
  %mok128 = icmp eq i32 %m128, 1515870794
  %ok128 = and i1 %rok128, %mok128
  call void @check(i1 %ok128, ptr @and_value_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r129 = call i32 @and_value_i32(ptr @cell_i32)
  %m129 = load i32, ptr @cell_i32
  %rok129 = icmp eq i32 %r129, 0
  %mok129 = icmp eq i32 %m129, -2147483648
  %ok129 = and i1 %rok129, %mok129
  call void @check(i1 %ok129, ptr @and_value_i32_name)
  store i32 1, ptr @cell_i32
  %r130 = call i32 @and_value_i32(ptr @cell_i32)
  %m130 = load i32, ptr @cell_i32
  %rok130 = icmp eq i32 %r130, 0
  %mok130 = icmp eq i32 %m130, 1
  %ok130 = and i1 %rok130, %mok130
  call void @check(i1 %ok130, ptr @and_value_i32_name)
  store i32 0, ptr @cell_i32
  %r131 = call i32 @and_variable_i32(ptr @cell_i32, i32 0)
  %m131 = load i32, ptr @cell_i32
  %rok131 = icmp eq i32 %r131, -1
  %mok131 = icmp eq i32 %m131, 0
  %ok131 = and i1 %rok131, %mok131
  call void @check(i1 %ok131, ptr @and_variable_i32_name)
  store i32 0, ptr @cell_i32
  %r132 = call i32 @and_variable_i32(ptr @cell_i32, i32 1)
  %m132 = load i32, ptr @cell_i32
  %rok132 = icmp eq i32 %r132, -1
  %mok132 = icmp eq i32 %m132, 0
  %ok132 = and i1 %rok132, %mok132
  call void @check(i1 %ok132, ptr @and_variable_i32_name)
  store i32 0, ptr @cell_i32
  %r133 = call i32 @and_variable_i32(ptr @cell_i32, i32 16)
  %m133 = load i32, ptr @cell_i32
  %rok133 = icmp eq i32 %r133, -1
  %mok133 = icmp eq i32 %m133, 0
  %ok133 = and i1 %rok133, %mok133
  call void @check(i1 %ok133, ptr @and_variable_i32_name)
  store i32 0, ptr @cell_i32
  %r134 = call i32 @and_variable_i32(ptr @cell_i32, i32 31)
  %m134 = load i32, ptr @cell_i32
  %rok134 = icmp eq i32 %r134, -1
  %mok134 = icmp eq i32 %m134, 0
  %ok134 = and i1 %rok134, %mok134
  call void @check(i1 %ok134, ptr @and_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r135 = call i32 @and_variable_i32(ptr @cell_i32, i32 0)
  %m135 = load i32, ptr @cell_i32
  %rok135 = icmp eq i32 %r135, 1
  %mok135 = icmp eq i32 %m135, -2
  %ok135 = and i1 %rok135, %mok135
  call void @check(i1 %ok135, ptr @and_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r136 = call i32 @and_variable_i32(ptr @cell_i32, i32 1)
  %m136 = load i32, ptr @cell_i32
  %rok136 = icmp eq i32 %r136, 2
  %mok136 = icmp eq i32 %m136, -3
  %ok136 = and i1 %rok136, %mok136
  call void @check(i1 %ok136, ptr @and_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r137 = call i32 @and_variable_i32(ptr @cell_i32, i32 16)
  %m137 = load i32, ptr @cell_i32
  %rok137 = icmp eq i32 %r137, 65536
  %mok137 = icmp eq i32 %m137, -65537
  %ok137 = and i1 %rok137, %mok137
  call void @check(i1 %ok137, ptr @and_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r138 = call i32 @and_variable_i32(ptr @cell_i32, i32 31)
  %m138 = load i32, ptr @cell_i32
  %rok138 = icmp eq i32 %r138, -2147483648
  %mok138 = icmp eq i32 %m138, 2147483647
  %ok138 = and i1 %rok138, %mok138
  call void @check(i1 %ok138, ptr @and_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r139 = call i32 @and_variable_i32(ptr @cell_i32, i32 0)
  %m139 = load i32, ptr @cell_i32
  %rok139 = icmp eq i32 %r139, -1
  %mok139 = icmp eq i32 %m139, 1515870810
  %ok139 = and i1 %rok139, %mok139
  call void @check(i1 %ok139, ptr @and_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r140 = call i32 @and_variable_i32(ptr @cell_i32, i32 1)
  %m140 = load i32, ptr @cell_i32
  %rok140 = icmp eq i32 %r140, 2
  %mok140 = icmp eq i32 %m140, 1515870808
  %ok140 = and i1 %rok140, %mok140
  call void @check(i1 %ok140, ptr @and_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r141 = call i32 @and_variable_i32(ptr @cell_i32, i32 16)
  %m141 = load i32, ptr @cell_i32
  %rok141 = icmp eq i32 %r141, -1
  %mok141 = icmp eq i32 %m141, 1515870810
  %ok141 = and i1 %rok141, %mok141
  call void @check(i1 %ok141, ptr @and_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r142 = call i32 @and_variable_i32(ptr @cell_i32, i32 31)
  %m142 = load i32, ptr @cell_i32
  %rok142 = icmp eq i32 %r142, -1
  %mok142 = icmp eq i32 %m142, 1515870810
  %ok142 = and i1 %rok142, %mok142
  call void @check(i1 %ok142, ptr @and_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r143 = call i32 @and_variable_i32(ptr @cell_i32, i32 0)
  %m143 = load i32, ptr @cell_i32
  %rok143 = icmp eq i32 %r143, -1
  %mok143 = icmp eq i32 %m143, -2147483648
  %ok143 = and i1 %rok143, %mok143
  call void @check(i1 %ok143, ptr @and_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r144 = call i32 @and_variable_i32(ptr @cell_i32, i32 1)
  %m144 = load i32, ptr @cell_i32
  %rok144 = icmp eq i32 %r144, -1
  %mok144 = icmp eq i32 %m144, -2147483648
  %ok144 = and i1 %rok144, %mok144
  call void @check(i1 %ok144, ptr @and_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r145 = call i32 @and_variable_i32(ptr @cell_i32, i32 16)
  %m145 = load i32, ptr @cell_i32
  %rok145 = icmp eq i32 %r145, -1
  %mok145 = icmp eq i32 %m145, -2147483648
  %ok145 = and i1 %rok145, %mok145
  call void @check(i1 %ok145, ptr @and_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r146 = call i32 @and_variable_i32(ptr @cell_i32, i32 31)
  %m146 = load i32, ptr @cell_i32
  %rok146 = icmp eq i32 %r146, -2147483648
  %mok146 = icmp eq i32 %m146, 0
  %ok146 = and i1 %rok146, %mok146
  call void @check(i1 %ok146, ptr @and_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r147 = call i32 @and_variable_i32(ptr @cell_i32, i32 0)
  %m147 = load i32, ptr @cell_i32
  %rok147 = icmp eq i32 %r147, 1
  %mok147 = icmp eq i32 %m147, 0
  %ok147 = and i1 %rok147, %mok147
  call void @check(i1 %ok147, ptr @and_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r148 = call i32 @and_variable_i32(ptr @cell_i32, i32 1)
  %m148 = load i32, ptr @cell_i32
  %rok148 = icmp eq i32 %r148, -1
  %mok148 = icmp eq i32 %m148, 1
  %ok148 = and i1 %rok148, %mok148
  call void @check(i1 %ok148, ptr @and_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r149 = call i32 @and_variable_i32(ptr @cell_i32, i32 16)
  %m149 = load i32, ptr @cell_i32
  %rok149 = icmp eq i32 %r149, -1
  %mok149 = icmp eq i32 %m149, 1
  %ok149 = and i1 %rok149, %mok149
  call void @check(i1 %ok149, ptr @and_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r150 = call i32 @and_variable_i32(ptr @cell_i32, i32 31)
  %m150 = load i32, ptr @cell_i32
  %rok150 = icmp eq i32 %r150, -1
  %mok150 = icmp eq i32 %m150, 1
  %ok150 = and i1 %rok150, %mok150
  call void @check(i1 %ok150, ptr @and_variable_i32_name)
  store i64 0, ptr @cell_i64
  %r151 = call i1 @and_test_i64(ptr @cell_i64)
  %m151 = load i64, ptr @cell_i64
  %rok151 = icmp eq i1 %r151, false
  %mok151 = icmp eq i64 %m151, 0
  %ok151 = and i1 %rok151, %mok151
  call void @check(i1 %ok151, ptr @and_test_i64_name)
  store i64 -1, ptr @cell_i64
  %r152 = call i1 @and_test_i64(ptr @cell_i64)
  %m152 = load i64, ptr @cell_i64
  %rok152 = icmp eq i1 %r152, true
  %mok152 = icmp eq i64 %m152, 9223372036854775807
  %ok152 = and i1 %rok152, %mok152
  call void @check(i1 %ok152, ptr @and_test_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r153 = call i1 @and_test_i64(ptr @cell_i64)
  %m153 = load i64, ptr @cell_i64
  %rok153 = icmp eq i1 %r153, false
  %mok153 = icmp eq i64 %m153, 6510615555426900570
  %ok153 = and i1 %rok153, %mok153
  call void @check(i1 %ok153, ptr @and_test_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r154 = call i1 @and_test_i64(ptr @cell_i64)
  %m154 = load i64, ptr @cell_i64
  %rok154 = icmp eq i1 %r154, true
  %mok154 = icmp eq i64 %m154, 0
  %ok154 = and i1 %rok154, %mok154
  call void @check(i1 %ok154, ptr @and_test_i64_name)
  store i64 1, ptr @cell_i64
  %r155 = call i1 @and_test_i64(ptr @cell_i64)
  %m155 = load i64, ptr @cell_i64
  %rok155 = icmp eq i1 %r155, false
  %mok155 = icmp eq i64 %m155, 1
  %ok155 = and i1 %rok155, %mok155
  call void @check(i1 %ok155, ptr @and_test_i64_name)
  store i64 0, ptr @cell_i64
  %r156 = call i64 @and_value_i64(ptr @cell_i64)
  %m156 = load i64, ptr @cell_i64
  %rok156 = icmp eq i64 %r156, 0
  %mok156 = icmp eq i64 %m156, 0
  %ok156 = and i1 %rok156, %mok156
  call void @check(i1 %ok156, ptr @and_value_i64_name)
  store i64 -1, ptr @cell_i64
  %r157 = call i64 @and_value_i64(ptr @cell_i64)
  %m157 = load i64, ptr @cell_i64
  %rok157 = icmp eq i64 %r157, -9223372036854775808
  %mok157 = icmp eq i64 %m157, 9223372036854775807
  %ok157 = and i1 %rok157, %mok157
  call void @check(i1 %ok157, ptr @and_value_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r158 = call i64 @and_value_i64(ptr @cell_i64)
  %m158 = load i64, ptr @cell_i64
  %rok158 = icmp eq i64 %r158, 0
  %mok158 = icmp eq i64 %m158, 6510615555426900570
  %ok158 = and i1 %rok158, %mok158
  call void @check(i1 %ok158, ptr @and_value_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r159 = call i64 @and_value_i64(ptr @cell_i64)
  %m159 = load i64, ptr @cell_i64
  %rok159 = icmp eq i64 %r159, -9223372036854775808
  %mok159 = icmp eq i64 %m159, 0
  %ok159 = and i1 %rok159, %mok159
  call void @check(i1 %ok159, ptr @and_value_i64_name)
  store i64 1, ptr @cell_i64
  %r160 = call i64 @and_value_i64(ptr @cell_i64)
  %m160 = load i64, ptr @cell_i64
  %rok160 = icmp eq i64 %r160, 0
  %mok160 = icmp eq i64 %m160, 1
  %ok160 = and i1 %rok160, %mok160
  call void @check(i1 %ok160, ptr @and_value_i64_name)
  store i64 0, ptr @cell_i64
  %r161 = call i64 @and_variable_i64(ptr @cell_i64, i64 0)
  %m161 = load i64, ptr @cell_i64
  %rok161 = icmp eq i64 %r161, -1
  %mok161 = icmp eq i64 %m161, 0
  %ok161 = and i1 %rok161, %mok161
  call void @check(i1 %ok161, ptr @and_variable_i64_name)
  store i64 0, ptr @cell_i64
  %r162 = call i64 @and_variable_i64(ptr @cell_i64, i64 1)
  %m162 = load i64, ptr @cell_i64
  %rok162 = icmp eq i64 %r162, -1
  %mok162 = icmp eq i64 %m162, 0
  %ok162 = and i1 %rok162, %mok162
  call void @check(i1 %ok162, ptr @and_variable_i64_name)
  store i64 0, ptr @cell_i64
  %r163 = call i64 @and_variable_i64(ptr @cell_i64, i64 32)
  %m163 = load i64, ptr @cell_i64
  %rok163 = icmp eq i64 %r163, -1
  %mok163 = icmp eq i64 %m163, 0
  %ok163 = and i1 %rok163, %mok163
  call void @check(i1 %ok163, ptr @and_variable_i64_name)
  store i64 0, ptr @cell_i64
  %r164 = call i64 @and_variable_i64(ptr @cell_i64, i64 63)
  %m164 = load i64, ptr @cell_i64
  %rok164 = icmp eq i64 %r164, -1
  %mok164 = icmp eq i64 %m164, 0
  %ok164 = and i1 %rok164, %mok164
  call void @check(i1 %ok164, ptr @and_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r165 = call i64 @and_variable_i64(ptr @cell_i64, i64 0)
  %m165 = load i64, ptr @cell_i64
  %rok165 = icmp eq i64 %r165, 1
  %mok165 = icmp eq i64 %m165, -2
  %ok165 = and i1 %rok165, %mok165
  call void @check(i1 %ok165, ptr @and_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r166 = call i64 @and_variable_i64(ptr @cell_i64, i64 1)
  %m166 = load i64, ptr @cell_i64
  %rok166 = icmp eq i64 %r166, 2
  %mok166 = icmp eq i64 %m166, -3
  %ok166 = and i1 %rok166, %mok166
  call void @check(i1 %ok166, ptr @and_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r167 = call i64 @and_variable_i64(ptr @cell_i64, i64 32)
  %m167 = load i64, ptr @cell_i64
  %rok167 = icmp eq i64 %r167, 4294967296
  %mok167 = icmp eq i64 %m167, -4294967297
  %ok167 = and i1 %rok167, %mok167
  call void @check(i1 %ok167, ptr @and_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r168 = call i64 @and_variable_i64(ptr @cell_i64, i64 63)
  %m168 = load i64, ptr @cell_i64
  %rok168 = icmp eq i64 %r168, -9223372036854775808
  %mok168 = icmp eq i64 %m168, 9223372036854775807
  %ok168 = and i1 %rok168, %mok168
  call void @check(i1 %ok168, ptr @and_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r169 = call i64 @and_variable_i64(ptr @cell_i64, i64 0)
  %m169 = load i64, ptr @cell_i64
  %rok169 = icmp eq i64 %r169, -1
  %mok169 = icmp eq i64 %m169, 6510615555426900570
  %ok169 = and i1 %rok169, %mok169
  call void @check(i1 %ok169, ptr @and_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r170 = call i64 @and_variable_i64(ptr @cell_i64, i64 1)
  %m170 = load i64, ptr @cell_i64
  %rok170 = icmp eq i64 %r170, 2
  %mok170 = icmp eq i64 %m170, 6510615555426900568
  %ok170 = and i1 %rok170, %mok170
  call void @check(i1 %ok170, ptr @and_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r171 = call i64 @and_variable_i64(ptr @cell_i64, i64 32)
  %m171 = load i64, ptr @cell_i64
  %rok171 = icmp eq i64 %r171, -1
  %mok171 = icmp eq i64 %m171, 6510615555426900570
  %ok171 = and i1 %rok171, %mok171
  call void @check(i1 %ok171, ptr @and_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r172 = call i64 @and_variable_i64(ptr @cell_i64, i64 63)
  %m172 = load i64, ptr @cell_i64
  %rok172 = icmp eq i64 %r172, -1
  %mok172 = icmp eq i64 %m172, 6510615555426900570
  %ok172 = and i1 %rok172, %mok172
  call void @check(i1 %ok172, ptr @and_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r173 = call i64 @and_variable_i64(ptr @cell_i64, i64 0)
  %m173 = load i64, ptr @cell_i64
  %rok173 = icmp eq i64 %r173, -1
  %mok173 = icmp eq i64 %m173, -9223372036854775808
  %ok173 = and i1 %rok173, %mok173
  call void @check(i1 %ok173, ptr @and_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r174 = call i64 @and_variable_i64(ptr @cell_i64, i64 1)
  %m174 = load i64, ptr @cell_i64
  %rok174 = icmp eq i64 %r174, -1
  %mok174 = icmp eq i64 %m174, -9223372036854775808
  %ok174 = and i1 %rok174, %mok174
  call void @check(i1 %ok174, ptr @and_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r175 = call i64 @and_variable_i64(ptr @cell_i64, i64 32)
  %m175 = load i64, ptr @cell_i64
  %rok175 = icmp eq i64 %r175, -1
  %mok175 = icmp eq i64 %m175, -9223372036854775808
  %ok175 = and i1 %rok175, %mok175
  call void @check(i1 %ok175, ptr @and_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r176 = call i64 @and_variable_i64(ptr @cell_i64, i64 63)
  %m176 = load i64, ptr @cell_i64
  %rok176 = icmp eq i64 %r176, -9223372036854775808
  %mok176 = icmp eq i64 %m176, 0
  %ok176 = and i1 %rok176, %mok176
  call void @check(i1 %ok176, ptr @and_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r177 = call i64 @and_variable_i64(ptr @cell_i64, i64 0)
  %m177 = load i64, ptr @cell_i64
  %rok177 = icmp eq i64 %r177, 1
  %mok177 = icmp eq i64 %m177, 0
  %ok177 = and i1 %rok177, %mok177
  call void @check(i1 %ok177, ptr @and_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r178 = call i64 @and_variable_i64(ptr @cell_i64, i64 1)
  %m178 = load i64, ptr @cell_i64
  %rok178 = icmp eq i64 %r178, -1
  %mok178 = icmp eq i64 %m178, 1
  %ok178 = and i1 %rok178, %mok178
  call void @check(i1 %ok178, ptr @and_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r179 = call i64 @and_variable_i64(ptr @cell_i64, i64 32)
  %m179 = load i64, ptr @cell_i64
  %rok179 = icmp eq i64 %r179, -1
  %mok179 = icmp eq i64 %m179, 1
  %ok179 = and i1 %rok179, %mok179
  call void @check(i1 %ok179, ptr @and_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r180 = call i64 @and_variable_i64(ptr @cell_i64, i64 63)
  %m180 = load i64, ptr @cell_i64
  %rok180 = icmp eq i64 %r180, -1
  %mok180 = icmp eq i64 %m180, 1
  %ok180 = and i1 %rok180, %mok180
  call void @check(i1 %ok180, ptr @and_variable_i64_name)
  store i16 0, ptr @cell_i16
  %r181 = call i1 @xor_test_i16(ptr @cell_i16)
  %m181 = load i16, ptr @cell_i16
  %rok181 = icmp eq i1 %r181, false
  %mok181 = icmp eq i16 %m181, -32768
  %ok181 = and i1 %rok181, %mok181
  call void @check(i1 %ok181, ptr @xor_test_i16_name)
  store i16 -1, ptr @cell_i16
  %r182 = call i1 @xor_test_i16(ptr @cell_i16)
  %m182 = load i16, ptr @cell_i16
  %rok182 = icmp eq i1 %r182, true
  %mok182 = icmp eq i16 %m182, 32767
  %ok182 = and i1 %rok182, %mok182
  call void @check(i1 %ok182, ptr @xor_test_i16_name)
  store i16 23130, ptr @cell_i16
  %r183 = call i1 @xor_test_i16(ptr @cell_i16)
  %m183 = load i16, ptr @cell_i16
  %rok183 = icmp eq i1 %r183, false
  %mok183 = icmp eq i16 %m183, -9638
  %ok183 = and i1 %rok183, %mok183
  call void @check(i1 %ok183, ptr @xor_test_i16_name)
  store i16 -32768, ptr @cell_i16
  %r184 = call i1 @xor_test_i16(ptr @cell_i16)
  %m184 = load i16, ptr @cell_i16
  %rok184 = icmp eq i1 %r184, true
  %mok184 = icmp eq i16 %m184, 0
  %ok184 = and i1 %rok184, %mok184
  call void @check(i1 %ok184, ptr @xor_test_i16_name)
  store i16 1, ptr @cell_i16
  %r185 = call i1 @xor_test_i16(ptr @cell_i16)
  %m185 = load i16, ptr @cell_i16
  %rok185 = icmp eq i1 %r185, false
  %mok185 = icmp eq i16 %m185, -32767
  %ok185 = and i1 %rok185, %mok185
  call void @check(i1 %ok185, ptr @xor_test_i16_name)
  store i16 0, ptr @cell_i16
  %r186 = call i16 @xor_value_i16(ptr @cell_i16)
  %m186 = load i16, ptr @cell_i16
  %rok186 = icmp eq i16 %r186, 0
  %mok186 = icmp eq i16 %m186, -32768
  %ok186 = and i1 %rok186, %mok186
  call void @check(i1 %ok186, ptr @xor_value_i16_name)
  store i16 -1, ptr @cell_i16
  %r187 = call i16 @xor_value_i16(ptr @cell_i16)
  %m187 = load i16, ptr @cell_i16
  %rok187 = icmp eq i16 %r187, -32768
  %mok187 = icmp eq i16 %m187, 32767
  %ok187 = and i1 %rok187, %mok187
  call void @check(i1 %ok187, ptr @xor_value_i16_name)
  store i16 23130, ptr @cell_i16
  %r188 = call i16 @xor_value_i16(ptr @cell_i16)
  %m188 = load i16, ptr @cell_i16
  %rok188 = icmp eq i16 %r188, 0
  %mok188 = icmp eq i16 %m188, -9638
  %ok188 = and i1 %rok188, %mok188
  call void @check(i1 %ok188, ptr @xor_value_i16_name)
  store i16 -32768, ptr @cell_i16
  %r189 = call i16 @xor_value_i16(ptr @cell_i16)
  %m189 = load i16, ptr @cell_i16
  %rok189 = icmp eq i16 %r189, -32768
  %mok189 = icmp eq i16 %m189, 0
  %ok189 = and i1 %rok189, %mok189
  call void @check(i1 %ok189, ptr @xor_value_i16_name)
  store i16 1, ptr @cell_i16
  %r190 = call i16 @xor_value_i16(ptr @cell_i16)
  %m190 = load i16, ptr @cell_i16
  %rok190 = icmp eq i16 %r190, 0
  %mok190 = icmp eq i16 %m190, -32767
  %ok190 = and i1 %rok190, %mok190
  call void @check(i1 %ok190, ptr @xor_value_i16_name)
  store i16 0, ptr @cell_i16
  %r191 = call i16 @xor_variable_i16(ptr @cell_i16, i16 0)
  %m191 = load i16, ptr @cell_i16
  %rok191 = icmp eq i16 %r191, -1
  %mok191 = icmp eq i16 %m191, 1
  %ok191 = and i1 %rok191, %mok191
  call void @check(i1 %ok191, ptr @xor_variable_i16_name)
  store i16 0, ptr @cell_i16
  %r192 = call i16 @xor_variable_i16(ptr @cell_i16, i16 1)
  %m192 = load i16, ptr @cell_i16
  %rok192 = icmp eq i16 %r192, -1
  %mok192 = icmp eq i16 %m192, 2
  %ok192 = and i1 %rok192, %mok192
  call void @check(i1 %ok192, ptr @xor_variable_i16_name)
  store i16 0, ptr @cell_i16
  %r193 = call i16 @xor_variable_i16(ptr @cell_i16, i16 8)
  %m193 = load i16, ptr @cell_i16
  %rok193 = icmp eq i16 %r193, -1
  %mok193 = icmp eq i16 %m193, 256
  %ok193 = and i1 %rok193, %mok193
  call void @check(i1 %ok193, ptr @xor_variable_i16_name)
  store i16 0, ptr @cell_i16
  %r194 = call i16 @xor_variable_i16(ptr @cell_i16, i16 15)
  %m194 = load i16, ptr @cell_i16
  %rok194 = icmp eq i16 %r194, -1
  %mok194 = icmp eq i16 %m194, -32768
  %ok194 = and i1 %rok194, %mok194
  call void @check(i1 %ok194, ptr @xor_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r195 = call i16 @xor_variable_i16(ptr @cell_i16, i16 0)
  %m195 = load i16, ptr @cell_i16
  %rok195 = icmp eq i16 %r195, 1
  %mok195 = icmp eq i16 %m195, -2
  %ok195 = and i1 %rok195, %mok195
  call void @check(i1 %ok195, ptr @xor_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r196 = call i16 @xor_variable_i16(ptr @cell_i16, i16 1)
  %m196 = load i16, ptr @cell_i16
  %rok196 = icmp eq i16 %r196, 2
  %mok196 = icmp eq i16 %m196, -3
  %ok196 = and i1 %rok196, %mok196
  call void @check(i1 %ok196, ptr @xor_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r197 = call i16 @xor_variable_i16(ptr @cell_i16, i16 8)
  %m197 = load i16, ptr @cell_i16
  %rok197 = icmp eq i16 %r197, 256
  %mok197 = icmp eq i16 %m197, -257
  %ok197 = and i1 %rok197, %mok197
  call void @check(i1 %ok197, ptr @xor_variable_i16_name)
  store i16 -1, ptr @cell_i16
  %r198 = call i16 @xor_variable_i16(ptr @cell_i16, i16 15)
  %m198 = load i16, ptr @cell_i16
  %rok198 = icmp eq i16 %r198, -32768
  %mok198 = icmp eq i16 %m198, 32767
  %ok198 = and i1 %rok198, %mok198
  call void @check(i1 %ok198, ptr @xor_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r199 = call i16 @xor_variable_i16(ptr @cell_i16, i16 0)
  %m199 = load i16, ptr @cell_i16
  %rok199 = icmp eq i16 %r199, -1
  %mok199 = icmp eq i16 %m199, 23131
  %ok199 = and i1 %rok199, %mok199
  call void @check(i1 %ok199, ptr @xor_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r200 = call i16 @xor_variable_i16(ptr @cell_i16, i16 1)
  %m200 = load i16, ptr @cell_i16
  %rok200 = icmp eq i16 %r200, 2
  %mok200 = icmp eq i16 %m200, 23128
  %ok200 = and i1 %rok200, %mok200
  call void @check(i1 %ok200, ptr @xor_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r201 = call i16 @xor_variable_i16(ptr @cell_i16, i16 8)
  %m201 = load i16, ptr @cell_i16
  %rok201 = icmp eq i16 %r201, -1
  %mok201 = icmp eq i16 %m201, 23386
  %ok201 = and i1 %rok201, %mok201
  call void @check(i1 %ok201, ptr @xor_variable_i16_name)
  store i16 23130, ptr @cell_i16
  %r202 = call i16 @xor_variable_i16(ptr @cell_i16, i16 15)
  %m202 = load i16, ptr @cell_i16
  %rok202 = icmp eq i16 %r202, -1
  %mok202 = icmp eq i16 %m202, -9638
  %ok202 = and i1 %rok202, %mok202
  call void @check(i1 %ok202, ptr @xor_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r203 = call i16 @xor_variable_i16(ptr @cell_i16, i16 0)
  %m203 = load i16, ptr @cell_i16
  %rok203 = icmp eq i16 %r203, -1
  %mok203 = icmp eq i16 %m203, -32767
  %ok203 = and i1 %rok203, %mok203
  call void @check(i1 %ok203, ptr @xor_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r204 = call i16 @xor_variable_i16(ptr @cell_i16, i16 1)
  %m204 = load i16, ptr @cell_i16
  %rok204 = icmp eq i16 %r204, -1
  %mok204 = icmp eq i16 %m204, -32766
  %ok204 = and i1 %rok204, %mok204
  call void @check(i1 %ok204, ptr @xor_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r205 = call i16 @xor_variable_i16(ptr @cell_i16, i16 8)
  %m205 = load i16, ptr @cell_i16
  %rok205 = icmp eq i16 %r205, -1
  %mok205 = icmp eq i16 %m205, -32512
  %ok205 = and i1 %rok205, %mok205
  call void @check(i1 %ok205, ptr @xor_variable_i16_name)
  store i16 -32768, ptr @cell_i16
  %r206 = call i16 @xor_variable_i16(ptr @cell_i16, i16 15)
  %m206 = load i16, ptr @cell_i16
  %rok206 = icmp eq i16 %r206, -32768
  %mok206 = icmp eq i16 %m206, 0
  %ok206 = and i1 %rok206, %mok206
  call void @check(i1 %ok206, ptr @xor_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r207 = call i16 @xor_variable_i16(ptr @cell_i16, i16 0)
  %m207 = load i16, ptr @cell_i16
  %rok207 = icmp eq i16 %r207, 1
  %mok207 = icmp eq i16 %m207, 0
  %ok207 = and i1 %rok207, %mok207
  call void @check(i1 %ok207, ptr @xor_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r208 = call i16 @xor_variable_i16(ptr @cell_i16, i16 1)
  %m208 = load i16, ptr @cell_i16
  %rok208 = icmp eq i16 %r208, -1
  %mok208 = icmp eq i16 %m208, 3
  %ok208 = and i1 %rok208, %mok208
  call void @check(i1 %ok208, ptr @xor_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r209 = call i16 @xor_variable_i16(ptr @cell_i16, i16 8)
  %m209 = load i16, ptr @cell_i16
  %rok209 = icmp eq i16 %r209, -1
  %mok209 = icmp eq i16 %m209, 257
  %ok209 = and i1 %rok209, %mok209
  call void @check(i1 %ok209, ptr @xor_variable_i16_name)
  store i16 1, ptr @cell_i16
  %r210 = call i16 @xor_variable_i16(ptr @cell_i16, i16 15)
  %m210 = load i16, ptr @cell_i16
  %rok210 = icmp eq i16 %r210, -1
  %mok210 = icmp eq i16 %m210, -32767
  %ok210 = and i1 %rok210, %mok210
  call void @check(i1 %ok210, ptr @xor_variable_i16_name)
  store i32 0, ptr @cell_i32
  %r211 = call i1 @xor_test_i32(ptr @cell_i32)
  %m211 = load i32, ptr @cell_i32
  %rok211 = icmp eq i1 %r211, false
  %mok211 = icmp eq i32 %m211, 16
  %ok211 = and i1 %rok211, %mok211
  call void @check(i1 %ok211, ptr @xor_test_i32_name)
  store i32 -1, ptr @cell_i32
  %r212 = call i1 @xor_test_i32(ptr @cell_i32)
  %m212 = load i32, ptr @cell_i32
  %rok212 = icmp eq i1 %r212, true
  %mok212 = icmp eq i32 %m212, -17
  %ok212 = and i1 %rok212, %mok212
  call void @check(i1 %ok212, ptr @xor_test_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r213 = call i1 @xor_test_i32(ptr @cell_i32)
  %m213 = load i32, ptr @cell_i32
  %rok213 = icmp eq i1 %r213, true
  %mok213 = icmp eq i32 %m213, 1515870794
  %ok213 = and i1 %rok213, %mok213
  call void @check(i1 %ok213, ptr @xor_test_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r214 = call i1 @xor_test_i32(ptr @cell_i32)
  %m214 = load i32, ptr @cell_i32
  %rok214 = icmp eq i1 %r214, false
  %mok214 = icmp eq i32 %m214, -2147483632
  %ok214 = and i1 %rok214, %mok214
  call void @check(i1 %ok214, ptr @xor_test_i32_name)
  store i32 1, ptr @cell_i32
  %r215 = call i1 @xor_test_i32(ptr @cell_i32)
  %m215 = load i32, ptr @cell_i32
  %rok215 = icmp eq i1 %r215, false
  %mok215 = icmp eq i32 %m215, 17
  %ok215 = and i1 %rok215, %mok215
  call void @check(i1 %ok215, ptr @xor_test_i32_name)
  store i32 0, ptr @cell_i32
  %r216 = call i32 @xor_value_i32(ptr @cell_i32)
  %m216 = load i32, ptr @cell_i32
  %rok216 = icmp eq i32 %r216, 0
  %mok216 = icmp eq i32 %m216, 16
  %ok216 = and i1 %rok216, %mok216
  call void @check(i1 %ok216, ptr @xor_value_i32_name)
  store i32 -1, ptr @cell_i32
  %r217 = call i32 @xor_value_i32(ptr @cell_i32)
  %m217 = load i32, ptr @cell_i32
  %rok217 = icmp eq i32 %r217, 16
  %mok217 = icmp eq i32 %m217, -17
  %ok217 = and i1 %rok217, %mok217
  call void @check(i1 %ok217, ptr @xor_value_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r218 = call i32 @xor_value_i32(ptr @cell_i32)
  %m218 = load i32, ptr @cell_i32
  %rok218 = icmp eq i32 %r218, 16
  %mok218 = icmp eq i32 %m218, 1515870794
  %ok218 = and i1 %rok218, %mok218
  call void @check(i1 %ok218, ptr @xor_value_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r219 = call i32 @xor_value_i32(ptr @cell_i32)
  %m219 = load i32, ptr @cell_i32
  %rok219 = icmp eq i32 %r219, 0
  %mok219 = icmp eq i32 %m219, -2147483632
  %ok219 = and i1 %rok219, %mok219
  call void @check(i1 %ok219, ptr @xor_value_i32_name)
  store i32 1, ptr @cell_i32
  %r220 = call i32 @xor_value_i32(ptr @cell_i32)
  %m220 = load i32, ptr @cell_i32
  %rok220 = icmp eq i32 %r220, 0
  %mok220 = icmp eq i32 %m220, 17
  %ok220 = and i1 %rok220, %mok220
  call void @check(i1 %ok220, ptr @xor_value_i32_name)
  store i32 0, ptr @cell_i32
  %r221 = call i32 @xor_variable_i32(ptr @cell_i32, i32 0)
  %m221 = load i32, ptr @cell_i32
  %rok221 = icmp eq i32 %r221, -1
  %mok221 = icmp eq i32 %m221, 1
  %ok221 = and i1 %rok221, %mok221
  call void @check(i1 %ok221, ptr @xor_variable_i32_name)
  store i32 0, ptr @cell_i32
  %r222 = call i32 @xor_variable_i32(ptr @cell_i32, i32 1)
  %m222 = load i32, ptr @cell_i32
  %rok222 = icmp eq i32 %r222, -1
  %mok222 = icmp eq i32 %m222, 2
  %ok222 = and i1 %rok222, %mok222
  call void @check(i1 %ok222, ptr @xor_variable_i32_name)
  store i32 0, ptr @cell_i32
  %r223 = call i32 @xor_variable_i32(ptr @cell_i32, i32 16)
  %m223 = load i32, ptr @cell_i32
  %rok223 = icmp eq i32 %r223, -1
  %mok223 = icmp eq i32 %m223, 65536
  %ok223 = and i1 %rok223, %mok223
  call void @check(i1 %ok223, ptr @xor_variable_i32_name)
  store i32 0, ptr @cell_i32
  %r224 = call i32 @xor_variable_i32(ptr @cell_i32, i32 31)
  %m224 = load i32, ptr @cell_i32
  %rok224 = icmp eq i32 %r224, -1
  %mok224 = icmp eq i32 %m224, -2147483648
  %ok224 = and i1 %rok224, %mok224
  call void @check(i1 %ok224, ptr @xor_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r225 = call i32 @xor_variable_i32(ptr @cell_i32, i32 0)
  %m225 = load i32, ptr @cell_i32
  %rok225 = icmp eq i32 %r225, 1
  %mok225 = icmp eq i32 %m225, -2
  %ok225 = and i1 %rok225, %mok225
  call void @check(i1 %ok225, ptr @xor_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r226 = call i32 @xor_variable_i32(ptr @cell_i32, i32 1)
  %m226 = load i32, ptr @cell_i32
  %rok226 = icmp eq i32 %r226, 2
  %mok226 = icmp eq i32 %m226, -3
  %ok226 = and i1 %rok226, %mok226
  call void @check(i1 %ok226, ptr @xor_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r227 = call i32 @xor_variable_i32(ptr @cell_i32, i32 16)
  %m227 = load i32, ptr @cell_i32
  %rok227 = icmp eq i32 %r227, 65536
  %mok227 = icmp eq i32 %m227, -65537
  %ok227 = and i1 %rok227, %mok227
  call void @check(i1 %ok227, ptr @xor_variable_i32_name)
  store i32 -1, ptr @cell_i32
  %r228 = call i32 @xor_variable_i32(ptr @cell_i32, i32 31)
  %m228 = load i32, ptr @cell_i32
  %rok228 = icmp eq i32 %r228, -2147483648
  %mok228 = icmp eq i32 %m228, 2147483647
  %ok228 = and i1 %rok228, %mok228
  call void @check(i1 %ok228, ptr @xor_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r229 = call i32 @xor_variable_i32(ptr @cell_i32, i32 0)
  %m229 = load i32, ptr @cell_i32
  %rok229 = icmp eq i32 %r229, -1
  %mok229 = icmp eq i32 %m229, 1515870811
  %ok229 = and i1 %rok229, %mok229
  call void @check(i1 %ok229, ptr @xor_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r230 = call i32 @xor_variable_i32(ptr @cell_i32, i32 1)
  %m230 = load i32, ptr @cell_i32
  %rok230 = icmp eq i32 %r230, 2
  %mok230 = icmp eq i32 %m230, 1515870808
  %ok230 = and i1 %rok230, %mok230
  call void @check(i1 %ok230, ptr @xor_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r231 = call i32 @xor_variable_i32(ptr @cell_i32, i32 16)
  %m231 = load i32, ptr @cell_i32
  %rok231 = icmp eq i32 %r231, -1
  %mok231 = icmp eq i32 %m231, 1515936346
  %ok231 = and i1 %rok231, %mok231
  call void @check(i1 %ok231, ptr @xor_variable_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r232 = call i32 @xor_variable_i32(ptr @cell_i32, i32 31)
  %m232 = load i32, ptr @cell_i32
  %rok232 = icmp eq i32 %r232, -1
  %mok232 = icmp eq i32 %m232, -631612838
  %ok232 = and i1 %rok232, %mok232
  call void @check(i1 %ok232, ptr @xor_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r233 = call i32 @xor_variable_i32(ptr @cell_i32, i32 0)
  %m233 = load i32, ptr @cell_i32
  %rok233 = icmp eq i32 %r233, -1
  %mok233 = icmp eq i32 %m233, -2147483647
  %ok233 = and i1 %rok233, %mok233
  call void @check(i1 %ok233, ptr @xor_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r234 = call i32 @xor_variable_i32(ptr @cell_i32, i32 1)
  %m234 = load i32, ptr @cell_i32
  %rok234 = icmp eq i32 %r234, -1
  %mok234 = icmp eq i32 %m234, -2147483646
  %ok234 = and i1 %rok234, %mok234
  call void @check(i1 %ok234, ptr @xor_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r235 = call i32 @xor_variable_i32(ptr @cell_i32, i32 16)
  %m235 = load i32, ptr @cell_i32
  %rok235 = icmp eq i32 %r235, -1
  %mok235 = icmp eq i32 %m235, -2147418112
  %ok235 = and i1 %rok235, %mok235
  call void @check(i1 %ok235, ptr @xor_variable_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r236 = call i32 @xor_variable_i32(ptr @cell_i32, i32 31)
  %m236 = load i32, ptr @cell_i32
  %rok236 = icmp eq i32 %r236, -2147483648
  %mok236 = icmp eq i32 %m236, 0
  %ok236 = and i1 %rok236, %mok236
  call void @check(i1 %ok236, ptr @xor_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r237 = call i32 @xor_variable_i32(ptr @cell_i32, i32 0)
  %m237 = load i32, ptr @cell_i32
  %rok237 = icmp eq i32 %r237, 1
  %mok237 = icmp eq i32 %m237, 0
  %ok237 = and i1 %rok237, %mok237
  call void @check(i1 %ok237, ptr @xor_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r238 = call i32 @xor_variable_i32(ptr @cell_i32, i32 1)
  %m238 = load i32, ptr @cell_i32
  %rok238 = icmp eq i32 %r238, -1
  %mok238 = icmp eq i32 %m238, 3
  %ok238 = and i1 %rok238, %mok238
  call void @check(i1 %ok238, ptr @xor_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r239 = call i32 @xor_variable_i32(ptr @cell_i32, i32 16)
  %m239 = load i32, ptr @cell_i32
  %rok239 = icmp eq i32 %r239, -1
  %mok239 = icmp eq i32 %m239, 65537
  %ok239 = and i1 %rok239, %mok239
  call void @check(i1 %ok239, ptr @xor_variable_i32_name)
  store i32 1, ptr @cell_i32
  %r240 = call i32 @xor_variable_i32(ptr @cell_i32, i32 31)
  %m240 = load i32, ptr @cell_i32
  %rok240 = icmp eq i32 %r240, -1
  %mok240 = icmp eq i32 %m240, -2147483647
  %ok240 = and i1 %rok240, %mok240
  call void @check(i1 %ok240, ptr @xor_variable_i32_name)
  store i64 0, ptr @cell_i64
  %r241 = call i1 @xor_test_i64(ptr @cell_i64)
  %m241 = load i64, ptr @cell_i64
  %rok241 = icmp eq i1 %r241, false
  %mok241 = icmp eq i64 %m241, -9223372036854775808
  %ok241 = and i1 %rok241, %mok241
  call void @check(i1 %ok241, ptr @xor_test_i64_name)
  store i64 -1, ptr @cell_i64
  %r242 = call i1 @xor_test_i64(ptr @cell_i64)
  %m242 = load i64, ptr @cell_i64
  %rok242 = icmp eq i1 %r242, true
  %mok242 = icmp eq i64 %m242, 9223372036854775807
  %ok242 = and i1 %rok242, %mok242
  call void @check(i1 %ok242, ptr @xor_test_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r243 = call i1 @xor_test_i64(ptr @cell_i64)
  %m243 = load i64, ptr @cell_i64
  %rok243 = icmp eq i1 %r243, false
  %mok243 = icmp eq i64 %m243, -2712756481427875238
  %ok243 = and i1 %rok243, %mok243
  call void @check(i1 %ok243, ptr @xor_test_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r244 = call i1 @xor_test_i64(ptr @cell_i64)
  %m244 = load i64, ptr @cell_i64
  %rok244 = icmp eq i1 %r244, true
  %mok244 = icmp eq i64 %m244, 0
  %ok244 = and i1 %rok244, %mok244
  call void @check(i1 %ok244, ptr @xor_test_i64_name)
  store i64 1, ptr @cell_i64
  %r245 = call i1 @xor_test_i64(ptr @cell_i64)
  %m245 = load i64, ptr @cell_i64
  %rok245 = icmp eq i1 %r245, false
  %mok245 = icmp eq i64 %m245, -9223372036854775807
  %ok245 = and i1 %rok245, %mok245
  call void @check(i1 %ok245, ptr @xor_test_i64_name)
  store i64 0, ptr @cell_i64
  %r246 = call i64 @xor_value_i64(ptr @cell_i64)
  %m246 = load i64, ptr @cell_i64
  %rok246 = icmp eq i64 %r246, 0
  %mok246 = icmp eq i64 %m246, -9223372036854775808
  %ok246 = and i1 %rok246, %mok246
  call void @check(i1 %ok246, ptr @xor_value_i64_name)
  store i64 -1, ptr @cell_i64
  %r247 = call i64 @xor_value_i64(ptr @cell_i64)
  %m247 = load i64, ptr @cell_i64
  %rok247 = icmp eq i64 %r247, -9223372036854775808
  %mok247 = icmp eq i64 %m247, 9223372036854775807
  %ok247 = and i1 %rok247, %mok247
  call void @check(i1 %ok247, ptr @xor_value_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r248 = call i64 @xor_value_i64(ptr @cell_i64)
  %m248 = load i64, ptr @cell_i64
  %rok248 = icmp eq i64 %r248, 0
  %mok248 = icmp eq i64 %m248, -2712756481427875238
  %ok248 = and i1 %rok248, %mok248
  call void @check(i1 %ok248, ptr @xor_value_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r249 = call i64 @xor_value_i64(ptr @cell_i64)
  %m249 = load i64, ptr @cell_i64
  %rok249 = icmp eq i64 %r249, -9223372036854775808
  %mok249 = icmp eq i64 %m249, 0
  %ok249 = and i1 %rok249, %mok249
  call void @check(i1 %ok249, ptr @xor_value_i64_name)
  store i64 1, ptr @cell_i64
  %r250 = call i64 @xor_value_i64(ptr @cell_i64)
  %m250 = load i64, ptr @cell_i64
  %rok250 = icmp eq i64 %r250, 0
  %mok250 = icmp eq i64 %m250, -9223372036854775807
  %ok250 = and i1 %rok250, %mok250
  call void @check(i1 %ok250, ptr @xor_value_i64_name)
  store i64 0, ptr @cell_i64
  %r251 = call i64 @xor_variable_i64(ptr @cell_i64, i64 0)
  %m251 = load i64, ptr @cell_i64
  %rok251 = icmp eq i64 %r251, -1
  %mok251 = icmp eq i64 %m251, 1
  %ok251 = and i1 %rok251, %mok251
  call void @check(i1 %ok251, ptr @xor_variable_i64_name)
  store i64 0, ptr @cell_i64
  %r252 = call i64 @xor_variable_i64(ptr @cell_i64, i64 1)
  %m252 = load i64, ptr @cell_i64
  %rok252 = icmp eq i64 %r252, -1
  %mok252 = icmp eq i64 %m252, 2
  %ok252 = and i1 %rok252, %mok252
  call void @check(i1 %ok252, ptr @xor_variable_i64_name)
  store i64 0, ptr @cell_i64
  %r253 = call i64 @xor_variable_i64(ptr @cell_i64, i64 32)
  %m253 = load i64, ptr @cell_i64
  %rok253 = icmp eq i64 %r253, -1
  %mok253 = icmp eq i64 %m253, 4294967296
  %ok253 = and i1 %rok253, %mok253
  call void @check(i1 %ok253, ptr @xor_variable_i64_name)
  store i64 0, ptr @cell_i64
  %r254 = call i64 @xor_variable_i64(ptr @cell_i64, i64 63)
  %m254 = load i64, ptr @cell_i64
  %rok254 = icmp eq i64 %r254, -1
  %mok254 = icmp eq i64 %m254, -9223372036854775808
  %ok254 = and i1 %rok254, %mok254
  call void @check(i1 %ok254, ptr @xor_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r255 = call i64 @xor_variable_i64(ptr @cell_i64, i64 0)
  %m255 = load i64, ptr @cell_i64
  %rok255 = icmp eq i64 %r255, 1
  %mok255 = icmp eq i64 %m255, -2
  %ok255 = and i1 %rok255, %mok255
  call void @check(i1 %ok255, ptr @xor_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r256 = call i64 @xor_variable_i64(ptr @cell_i64, i64 1)
  %m256 = load i64, ptr @cell_i64
  %rok256 = icmp eq i64 %r256, 2
  %mok256 = icmp eq i64 %m256, -3
  %ok256 = and i1 %rok256, %mok256
  call void @check(i1 %ok256, ptr @xor_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r257 = call i64 @xor_variable_i64(ptr @cell_i64, i64 32)
  %m257 = load i64, ptr @cell_i64
  %rok257 = icmp eq i64 %r257, 4294967296
  %mok257 = icmp eq i64 %m257, -4294967297
  %ok257 = and i1 %rok257, %mok257
  call void @check(i1 %ok257, ptr @xor_variable_i64_name)
  store i64 -1, ptr @cell_i64
  %r258 = call i64 @xor_variable_i64(ptr @cell_i64, i64 63)
  %m258 = load i64, ptr @cell_i64
  %rok258 = icmp eq i64 %r258, -9223372036854775808
  %mok258 = icmp eq i64 %m258, 9223372036854775807
  %ok258 = and i1 %rok258, %mok258
  call void @check(i1 %ok258, ptr @xor_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r259 = call i64 @xor_variable_i64(ptr @cell_i64, i64 0)
  %m259 = load i64, ptr @cell_i64
  %rok259 = icmp eq i64 %r259, -1
  %mok259 = icmp eq i64 %m259, 6510615555426900571
  %ok259 = and i1 %rok259, %mok259
  call void @check(i1 %ok259, ptr @xor_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r260 = call i64 @xor_variable_i64(ptr @cell_i64, i64 1)
  %m260 = load i64, ptr @cell_i64
  %rok260 = icmp eq i64 %r260, 2
  %mok260 = icmp eq i64 %m260, 6510615555426900568
  %ok260 = and i1 %rok260, %mok260
  call void @check(i1 %ok260, ptr @xor_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r261 = call i64 @xor_variable_i64(ptr @cell_i64, i64 32)
  %m261 = load i64, ptr @cell_i64
  %rok261 = icmp eq i64 %r261, -1
  %mok261 = icmp eq i64 %m261, 6510615559721867866
  %ok261 = and i1 %rok261, %mok261
  call void @check(i1 %ok261, ptr @xor_variable_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r262 = call i64 @xor_variable_i64(ptr @cell_i64, i64 63)
  %m262 = load i64, ptr @cell_i64
  %rok262 = icmp eq i64 %r262, -1
  %mok262 = icmp eq i64 %m262, -2712756481427875238
  %ok262 = and i1 %rok262, %mok262
  call void @check(i1 %ok262, ptr @xor_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r263 = call i64 @xor_variable_i64(ptr @cell_i64, i64 0)
  %m263 = load i64, ptr @cell_i64
  %rok263 = icmp eq i64 %r263, -1
  %mok263 = icmp eq i64 %m263, -9223372036854775807
  %ok263 = and i1 %rok263, %mok263
  call void @check(i1 %ok263, ptr @xor_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r264 = call i64 @xor_variable_i64(ptr @cell_i64, i64 1)
  %m264 = load i64, ptr @cell_i64
  %rok264 = icmp eq i64 %r264, -1
  %mok264 = icmp eq i64 %m264, -9223372036854775806
  %ok264 = and i1 %rok264, %mok264
  call void @check(i1 %ok264, ptr @xor_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r265 = call i64 @xor_variable_i64(ptr @cell_i64, i64 32)
  %m265 = load i64, ptr @cell_i64
  %rok265 = icmp eq i64 %r265, -1
  %mok265 = icmp eq i64 %m265, -9223372032559808512
  %ok265 = and i1 %rok265, %mok265
  call void @check(i1 %ok265, ptr @xor_variable_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r266 = call i64 @xor_variable_i64(ptr @cell_i64, i64 63)
  %m266 = load i64, ptr @cell_i64
  %rok266 = icmp eq i64 %r266, -9223372036854775808
  %mok266 = icmp eq i64 %m266, 0
  %ok266 = and i1 %rok266, %mok266
  call void @check(i1 %ok266, ptr @xor_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r267 = call i64 @xor_variable_i64(ptr @cell_i64, i64 0)
  %m267 = load i64, ptr @cell_i64
  %rok267 = icmp eq i64 %r267, 1
  %mok267 = icmp eq i64 %m267, 0
  %ok267 = and i1 %rok267, %mok267
  call void @check(i1 %ok267, ptr @xor_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r268 = call i64 @xor_variable_i64(ptr @cell_i64, i64 1)
  %m268 = load i64, ptr @cell_i64
  %rok268 = icmp eq i64 %r268, -1
  %mok268 = icmp eq i64 %m268, 3
  %ok268 = and i1 %rok268, %mok268
  call void @check(i1 %ok268, ptr @xor_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r269 = call i64 @xor_variable_i64(ptr @cell_i64, i64 32)
  %m269 = load i64, ptr @cell_i64
  %rok269 = icmp eq i64 %r269, -1
  %mok269 = icmp eq i64 %m269, 4294967297
  %ok269 = and i1 %rok269, %mok269
  call void @check(i1 %ok269, ptr @xor_variable_i64_name)
  store i64 1, ptr @cell_i64
  %r270 = call i64 @xor_variable_i64(ptr @cell_i64, i64 63)
  %m270 = load i64, ptr @cell_i64
  %rok270 = icmp eq i64 %r270, -1
  %mok270 = icmp eq i64 %m270, -9223372036854775807
  %ok270 = and i1 %rok270, %mok270
  call void @check(i1 %ok270, ptr @xor_variable_i64_name)
  store i64 0, ptr @cell_i64
  %r271 = call i64 @bts_intrinsic_i64(ptr @cell_i64)
  %m271 = load i64, ptr @cell_i64
  %rok271 = icmp eq i64 %r271, 0
  %mok271 = icmp eq i64 %m271, 1099511627776
  %ok271 = and i1 %rok271, %mok271
  call void @check(i1 %ok271, ptr @bts_intrinsic_i64_name)
  store i64 -1, ptr @cell_i64
  %r272 = call i64 @bts_intrinsic_i64(ptr @cell_i64)
  %m272 = load i64, ptr @cell_i64
  %rok272 = icmp eq i64 %r272, 1099511627776
  %mok272 = icmp eq i64 %m272, -1
  %ok272 = and i1 %rok272, %mok272
  call void @check(i1 %ok272, ptr @bts_intrinsic_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r273 = call i64 @bts_intrinsic_i64(ptr @cell_i64)
  %m273 = load i64, ptr @cell_i64
  %rok273 = icmp eq i64 %r273, 0
  %mok273 = icmp eq i64 %m273, 6510616654938528346
  %ok273 = and i1 %rok273, %mok273
  call void @check(i1 %ok273, ptr @bts_intrinsic_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r274 = call i64 @bts_intrinsic_i64(ptr @cell_i64)
  %m274 = load i64, ptr @cell_i64
  %rok274 = icmp eq i64 %r274, 0
  %mok274 = icmp eq i64 %m274, -9223370937343148032
  %ok274 = and i1 %rok274, %mok274
  call void @check(i1 %ok274, ptr @bts_intrinsic_i64_name)
  store i64 1, ptr @cell_i64
  %r275 = call i64 @bts_intrinsic_i64(ptr @cell_i64)
  %m275 = load i64, ptr @cell_i64
  %rok275 = icmp eq i64 %r275, 0
  %mok275 = icmp eq i64 %m275, 1099511627777
  %ok275 = and i1 %rok275, %mok275
  call void @check(i1 %ok275, ptr @bts_intrinsic_i64_name)
  store i64 0, ptr @cell_i64
  %r276 = call i8 @bts_rm_i64(ptr @cell_i64, i64 0)
  %m276 = load i64, ptr @cell_i64
  %rok276 = icmp eq i8 %r276, 0
  %mok276 = icmp eq i64 %m276, 1
  %ok276 = and i1 %rok276, %mok276
  call void @check(i1 %ok276, ptr @bts_rm_i64_name)
  store i64 0, ptr @cell_i64
  %r277 = call i8 @bts_rm_i64(ptr @cell_i64, i64 1)
  %m277 = load i64, ptr @cell_i64
  %rok277 = icmp eq i8 %r277, 0
  %mok277 = icmp eq i64 %m277, 2
  %ok277 = and i1 %rok277, %mok277
  call void @check(i1 %ok277, ptr @bts_rm_i64_name)
  store i64 0, ptr @cell_i64
  %r278 = call i8 @bts_rm_i64(ptr @cell_i64, i64 32)
  %m278 = load i64, ptr @cell_i64
  %rok278 = icmp eq i8 %r278, 0
  %mok278 = icmp eq i64 %m278, 4294967296
  %ok278 = and i1 %rok278, %mok278
  call void @check(i1 %ok278, ptr @bts_rm_i64_name)
  store i64 0, ptr @cell_i64
  %r279 = call i8 @bts_rm_i64(ptr @cell_i64, i64 63)
  %m279 = load i64, ptr @cell_i64
  %rok279 = icmp eq i8 %r279, 0
  %mok279 = icmp eq i64 %m279, -9223372036854775808
  %ok279 = and i1 %rok279, %mok279
  call void @check(i1 %ok279, ptr @bts_rm_i64_name)
  store i64 -1, ptr @cell_i64
  %r280 = call i8 @bts_rm_i64(ptr @cell_i64, i64 0)
  %m280 = load i64, ptr @cell_i64
  %rok280 = icmp eq i8 %r280, 1
  %mok280 = icmp eq i64 %m280, -1
  %ok280 = and i1 %rok280, %mok280
  call void @check(i1 %ok280, ptr @bts_rm_i64_name)
  store i64 -1, ptr @cell_i64
  %r281 = call i8 @bts_rm_i64(ptr @cell_i64, i64 1)
  %m281 = load i64, ptr @cell_i64
  %rok281 = icmp eq i8 %r281, 1
  %mok281 = icmp eq i64 %m281, -1
  %ok281 = and i1 %rok281, %mok281
  call void @check(i1 %ok281, ptr @bts_rm_i64_name)
  store i64 -1, ptr @cell_i64
  %r282 = call i8 @bts_rm_i64(ptr @cell_i64, i64 32)
  %m282 = load i64, ptr @cell_i64
  %rok282 = icmp eq i8 %r282, 1
  %mok282 = icmp eq i64 %m282, -1
  %ok282 = and i1 %rok282, %mok282
  call void @check(i1 %ok282, ptr @bts_rm_i64_name)
  store i64 -1, ptr @cell_i64
  %r283 = call i8 @bts_rm_i64(ptr @cell_i64, i64 63)
  %m283 = load i64, ptr @cell_i64
  %rok283 = icmp eq i8 %r283, 1
  %mok283 = icmp eq i64 %m283, -1
  %ok283 = and i1 %rok283, %mok283
  call void @check(i1 %ok283, ptr @bts_rm_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r284 = call i8 @bts_rm_i64(ptr @cell_i64, i64 0)
  %m284 = load i64, ptr @cell_i64
  %rok284 = icmp eq i8 %r284, 0
  %mok284 = icmp eq i64 %m284, 6510615555426900571
  %ok284 = and i1 %rok284, %mok284
  call void @check(i1 %ok284, ptr @bts_rm_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r285 = call i8 @bts_rm_i64(ptr @cell_i64, i64 1)
  %m285 = load i64, ptr @cell_i64
  %rok285 = icmp eq i8 %r285, 1
  %mok285 = icmp eq i64 %m285, 6510615555426900570
  %ok285 = and i1 %rok285, %mok285
  call void @check(i1 %ok285, ptr @bts_rm_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r286 = call i8 @bts_rm_i64(ptr @cell_i64, i64 32)
  %m286 = load i64, ptr @cell_i64
  %rok286 = icmp eq i8 %r286, 0
  %mok286 = icmp eq i64 %m286, 6510615559721867866
  %ok286 = and i1 %rok286, %mok286
  call void @check(i1 %ok286, ptr @bts_rm_i64_name)
  store i64 6510615555426900570, ptr @cell_i64
  %r287 = call i8 @bts_rm_i64(ptr @cell_i64, i64 63)
  %m287 = load i64, ptr @cell_i64
  %rok287 = icmp eq i8 %r287, 0
  %mok287 = icmp eq i64 %m287, -2712756481427875238
  %ok287 = and i1 %rok287, %mok287
  call void @check(i1 %ok287, ptr @bts_rm_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r288 = call i8 @bts_rm_i64(ptr @cell_i64, i64 0)
  %m288 = load i64, ptr @cell_i64
  %rok288 = icmp eq i8 %r288, 0
  %mok288 = icmp eq i64 %m288, -9223372036854775807
  %ok288 = and i1 %rok288, %mok288
  call void @check(i1 %ok288, ptr @bts_rm_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r289 = call i8 @bts_rm_i64(ptr @cell_i64, i64 1)
  %m289 = load i64, ptr @cell_i64
  %rok289 = icmp eq i8 %r289, 0
  %mok289 = icmp eq i64 %m289, -9223372036854775806
  %ok289 = and i1 %rok289, %mok289
  call void @check(i1 %ok289, ptr @bts_rm_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r290 = call i8 @bts_rm_i64(ptr @cell_i64, i64 32)
  %m290 = load i64, ptr @cell_i64
  %rok290 = icmp eq i8 %r290, 0
  %mok290 = icmp eq i64 %m290, -9223372032559808512
  %ok290 = and i1 %rok290, %mok290
  call void @check(i1 %ok290, ptr @bts_rm_i64_name)
  store i64 -9223372036854775808, ptr @cell_i64
  %r291 = call i8 @bts_rm_i64(ptr @cell_i64, i64 63)
  %m291 = load i64, ptr @cell_i64
  %rok291 = icmp eq i8 %r291, 1
  %mok291 = icmp eq i64 %m291, -9223372036854775808
  %ok291 = and i1 %rok291, %mok291
  call void @check(i1 %ok291, ptr @bts_rm_i64_name)
  store i64 1, ptr @cell_i64
  %r292 = call i8 @bts_rm_i64(ptr @cell_i64, i64 0)
  %m292 = load i64, ptr @cell_i64
  %rok292 = icmp eq i8 %r292, 1
  %mok292 = icmp eq i64 %m292, 1
  %ok292 = and i1 %rok292, %mok292
  call void @check(i1 %ok292, ptr @bts_rm_i64_name)
  store i64 1, ptr @cell_i64
  %r293 = call i8 @bts_rm_i64(ptr @cell_i64, i64 1)
  %m293 = load i64, ptr @cell_i64
  %rok293 = icmp eq i8 %r293, 0
  %mok293 = icmp eq i64 %m293, 3
  %ok293 = and i1 %rok293, %mok293
  call void @check(i1 %ok293, ptr @bts_rm_i64_name)
  store i64 1, ptr @cell_i64
  %r294 = call i8 @bts_rm_i64(ptr @cell_i64, i64 32)
  %m294 = load i64, ptr @cell_i64
  %rok294 = icmp eq i8 %r294, 0
  %mok294 = icmp eq i64 %m294, 4294967297
  %ok294 = and i1 %rok294, %mok294
  call void @check(i1 %ok294, ptr @bts_rm_i64_name)
  store i64 1, ptr @cell_i64
  %r295 = call i8 @bts_rm_i64(ptr @cell_i64, i64 63)
  %m295 = load i64, ptr @cell_i64
  %rok295 = icmp eq i8 %r295, 0
  %mok295 = icmp eq i64 %m295, -9223372036854775807
  %ok295 = and i1 %rok295, %mok295
  call void @check(i1 %ok295, ptr @bts_rm_i64_name)
  store i32 0, ptr @cell_i32
  %r296 = call i32 @btr_intrinsic_i32(ptr @cell_i32)
  %m296 = load i32, ptr @cell_i32
  %rok296 = icmp eq i32 %r296, 0
  %mok296 = icmp eq i32 %m296, 0
  %ok296 = and i1 %rok296, %mok296
  call void @check(i1 %ok296, ptr @btr_intrinsic_i32_name)
  store i32 -1, ptr @cell_i32
  %r297 = call i32 @btr_intrinsic_i32(ptr @cell_i32)
  %m297 = load i32, ptr @cell_i32
  %rok297 = icmp eq i32 %r297, 1
  %mok297 = icmp eq i32 %m297, -2
  %ok297 = and i1 %rok297, %mok297
  call void @check(i1 %ok297, ptr @btr_intrinsic_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r298 = call i32 @btr_intrinsic_i32(ptr @cell_i32)
  %m298 = load i32, ptr @cell_i32
  %rok298 = icmp eq i32 %r298, 0
  %mok298 = icmp eq i32 %m298, 1515870810
  %ok298 = and i1 %rok298, %mok298
  call void @check(i1 %ok298, ptr @btr_intrinsic_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r299 = call i32 @btr_intrinsic_i32(ptr @cell_i32)
  %m299 = load i32, ptr @cell_i32
  %rok299 = icmp eq i32 %r299, 0
  %mok299 = icmp eq i32 %m299, -2147483648
  %ok299 = and i1 %rok299, %mok299
  call void @check(i1 %ok299, ptr @btr_intrinsic_i32_name)
  store i32 1, ptr @cell_i32
  %r300 = call i32 @btr_intrinsic_i32(ptr @cell_i32)
  %m300 = load i32, ptr @cell_i32
  %rok300 = icmp eq i32 %r300, 1
  %mok300 = icmp eq i32 %m300, 0
  %ok300 = and i1 %rok300, %mok300
  call void @check(i1 %ok300, ptr @btr_intrinsic_i32_name)
  store i32 0, ptr @cell_i32
  %r301 = call i8 @btr_rm_i32(ptr @cell_i32, i32 0)
  %m301 = load i32, ptr @cell_i32
  %rok301 = icmp eq i8 %r301, 0
  %mok301 = icmp eq i32 %m301, 0
  %ok301 = and i1 %rok301, %mok301
  call void @check(i1 %ok301, ptr @btr_rm_i32_name)
  store i32 0, ptr @cell_i32
  %r302 = call i8 @btr_rm_i32(ptr @cell_i32, i32 1)
  %m302 = load i32, ptr @cell_i32
  %rok302 = icmp eq i8 %r302, 0
  %mok302 = icmp eq i32 %m302, 0
  %ok302 = and i1 %rok302, %mok302
  call void @check(i1 %ok302, ptr @btr_rm_i32_name)
  store i32 0, ptr @cell_i32
  %r303 = call i8 @btr_rm_i32(ptr @cell_i32, i32 16)
  %m303 = load i32, ptr @cell_i32
  %rok303 = icmp eq i8 %r303, 0
  %mok303 = icmp eq i32 %m303, 0
  %ok303 = and i1 %rok303, %mok303
  call void @check(i1 %ok303, ptr @btr_rm_i32_name)
  store i32 0, ptr @cell_i32
  %r304 = call i8 @btr_rm_i32(ptr @cell_i32, i32 31)
  %m304 = load i32, ptr @cell_i32
  %rok304 = icmp eq i8 %r304, 0
  %mok304 = icmp eq i32 %m304, 0
  %ok304 = and i1 %rok304, %mok304
  call void @check(i1 %ok304, ptr @btr_rm_i32_name)
  store i32 -1, ptr @cell_i32
  %r305 = call i8 @btr_rm_i32(ptr @cell_i32, i32 0)
  %m305 = load i32, ptr @cell_i32
  %rok305 = icmp eq i8 %r305, 1
  %mok305 = icmp eq i32 %m305, -2
  %ok305 = and i1 %rok305, %mok305
  call void @check(i1 %ok305, ptr @btr_rm_i32_name)
  store i32 -1, ptr @cell_i32
  %r306 = call i8 @btr_rm_i32(ptr @cell_i32, i32 1)
  %m306 = load i32, ptr @cell_i32
  %rok306 = icmp eq i8 %r306, 1
  %mok306 = icmp eq i32 %m306, -3
  %ok306 = and i1 %rok306, %mok306
  call void @check(i1 %ok306, ptr @btr_rm_i32_name)
  store i32 -1, ptr @cell_i32
  %r307 = call i8 @btr_rm_i32(ptr @cell_i32, i32 16)
  %m307 = load i32, ptr @cell_i32
  %rok307 = icmp eq i8 %r307, 1
  %mok307 = icmp eq i32 %m307, -65537
  %ok307 = and i1 %rok307, %mok307
  call void @check(i1 %ok307, ptr @btr_rm_i32_name)
  store i32 -1, ptr @cell_i32
  %r308 = call i8 @btr_rm_i32(ptr @cell_i32, i32 31)
  %m308 = load i32, ptr @cell_i32
  %rok308 = icmp eq i8 %r308, 1
  %mok308 = icmp eq i32 %m308, 2147483647
  %ok308 = and i1 %rok308, %mok308
  call void @check(i1 %ok308, ptr @btr_rm_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r309 = call i8 @btr_rm_i32(ptr @cell_i32, i32 0)
  %m309 = load i32, ptr @cell_i32
  %rok309 = icmp eq i8 %r309, 0
  %mok309 = icmp eq i32 %m309, 1515870810
  %ok309 = and i1 %rok309, %mok309
  call void @check(i1 %ok309, ptr @btr_rm_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r310 = call i8 @btr_rm_i32(ptr @cell_i32, i32 1)
  %m310 = load i32, ptr @cell_i32
  %rok310 = icmp eq i8 %r310, 1
  %mok310 = icmp eq i32 %m310, 1515870808
  %ok310 = and i1 %rok310, %mok310
  call void @check(i1 %ok310, ptr @btr_rm_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r311 = call i8 @btr_rm_i32(ptr @cell_i32, i32 16)
  %m311 = load i32, ptr @cell_i32
  %rok311 = icmp eq i8 %r311, 0
  %mok311 = icmp eq i32 %m311, 1515870810
  %ok311 = and i1 %rok311, %mok311
  call void @check(i1 %ok311, ptr @btr_rm_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r312 = call i8 @btr_rm_i32(ptr @cell_i32, i32 31)
  %m312 = load i32, ptr @cell_i32
  %rok312 = icmp eq i8 %r312, 0
  %mok312 = icmp eq i32 %m312, 1515870810
  %ok312 = and i1 %rok312, %mok312
  call void @check(i1 %ok312, ptr @btr_rm_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r313 = call i8 @btr_rm_i32(ptr @cell_i32, i32 0)
  %m313 = load i32, ptr @cell_i32
  %rok313 = icmp eq i8 %r313, 0
  %mok313 = icmp eq i32 %m313, -2147483648
  %ok313 = and i1 %rok313, %mok313
  call void @check(i1 %ok313, ptr @btr_rm_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r314 = call i8 @btr_rm_i32(ptr @cell_i32, i32 1)
  %m314 = load i32, ptr @cell_i32
  %rok314 = icmp eq i8 %r314, 0
  %mok314 = icmp eq i32 %m314, -2147483648
  %ok314 = and i1 %rok314, %mok314
  call void @check(i1 %ok314, ptr @btr_rm_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r315 = call i8 @btr_rm_i32(ptr @cell_i32, i32 16)
  %m315 = load i32, ptr @cell_i32
  %rok315 = icmp eq i8 %r315, 0
  %mok315 = icmp eq i32 %m315, -2147483648
  %ok315 = and i1 %rok315, %mok315
  call void @check(i1 %ok315, ptr @btr_rm_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r316 = call i8 @btr_rm_i32(ptr @cell_i32, i32 31)
  %m316 = load i32, ptr @cell_i32
  %rok316 = icmp eq i8 %r316, 1
  %mok316 = icmp eq i32 %m316, 0
  %ok316 = and i1 %rok316, %mok316
  call void @check(i1 %ok316, ptr @btr_rm_i32_name)
  store i32 1, ptr @cell_i32
  %r317 = call i8 @btr_rm_i32(ptr @cell_i32, i32 0)
  %m317 = load i32, ptr @cell_i32
  %rok317 = icmp eq i8 %r317, 1
  %mok317 = icmp eq i32 %m317, 0
  %ok317 = and i1 %rok317, %mok317
  call void @check(i1 %ok317, ptr @btr_rm_i32_name)
  store i32 1, ptr @cell_i32
  %r318 = call i8 @btr_rm_i32(ptr @cell_i32, i32 1)
  %m318 = load i32, ptr @cell_i32
  %rok318 = icmp eq i8 %r318, 0
  %mok318 = icmp eq i32 %m318, 1
  %ok318 = and i1 %rok318, %mok318
  call void @check(i1 %ok318, ptr @btr_rm_i32_name)
  store i32 1, ptr @cell_i32
  %r319 = call i8 @btr_rm_i32(ptr @cell_i32, i32 16)
  %m319 = load i32, ptr @cell_i32
  %rok319 = icmp eq i8 %r319, 0
  %mok319 = icmp eq i32 %m319, 1
  %ok319 = and i1 %rok319, %mok319
  call void @check(i1 %ok319, ptr @btr_rm_i32_name)
  store i32 1, ptr @cell_i32
  %r320 = call i8 @btr_rm_i32(ptr @cell_i32, i32 31)
  %m320 = load i32, ptr @cell_i32
  %rok320 = icmp eq i8 %r320, 0
  %mok320 = icmp eq i32 %m320, 1
  %ok320 = and i1 %rok320, %mok320
  call void @check(i1 %ok320, ptr @btr_rm_i32_name)
  store i16 0, ptr @cell_i16
  %r321 = call i16 @btc_intrinsic_i16(ptr @cell_i16)
  %m321 = load i16, ptr @cell_i16
  %rok321 = icmp eq i16 %r321, 0
  %mok321 = icmp eq i16 %m321, 512
  %ok321 = and i1 %rok321, %mok321
  call void @check(i1 %ok321, ptr @btc_intrinsic_i16_name)
  store i16 -1, ptr @cell_i16
  %r322 = call i16 @btc_intrinsic_i16(ptr @cell_i16)
  %m322 = load i16, ptr @cell_i16
  %rok322 = icmp eq i16 %r322, 512
  %mok322 = icmp eq i16 %m322, -513
  %ok322 = and i1 %rok322, %mok322
  call void @check(i1 %ok322, ptr @btc_intrinsic_i16_name)
  store i16 23130, ptr @cell_i16
  %r323 = call i16 @btc_intrinsic_i16(ptr @cell_i16)
  %m323 = load i16, ptr @cell_i16
  %rok323 = icmp eq i16 %r323, 512
  %mok323 = icmp eq i16 %m323, 22618
  %ok323 = and i1 %rok323, %mok323
  call void @check(i1 %ok323, ptr @btc_intrinsic_i16_name)
  store i16 -32768, ptr @cell_i16
  %r324 = call i16 @btc_intrinsic_i16(ptr @cell_i16)
  %m324 = load i16, ptr @cell_i16
  %rok324 = icmp eq i16 %r324, 0
  %mok324 = icmp eq i16 %m324, -32256
  %ok324 = and i1 %rok324, %mok324
  call void @check(i1 %ok324, ptr @btc_intrinsic_i16_name)
  store i16 1, ptr @cell_i16
  %r325 = call i16 @btc_intrinsic_i16(ptr @cell_i16)
  %m325 = load i16, ptr @cell_i16
  %rok325 = icmp eq i16 %r325, 0
  %mok325 = icmp eq i16 %m325, 513
  %ok325 = and i1 %rok325, %mok325
  call void @check(i1 %ok325, ptr @btc_intrinsic_i16_name)
  store i16 0, ptr @cell_i16
  %r326 = call i8 @btc_rm_i16(ptr @cell_i16, i16 0)
  %m326 = load i16, ptr @cell_i16
  %rok326 = icmp eq i8 %r326, 0
  %mok326 = icmp eq i16 %m326, 1
  %ok326 = and i1 %rok326, %mok326
  call void @check(i1 %ok326, ptr @btc_rm_i16_name)
  store i16 0, ptr @cell_i16
  %r327 = call i8 @btc_rm_i16(ptr @cell_i16, i16 1)
  %m327 = load i16, ptr @cell_i16
  %rok327 = icmp eq i8 %r327, 0
  %mok327 = icmp eq i16 %m327, 2
  %ok327 = and i1 %rok327, %mok327
  call void @check(i1 %ok327, ptr @btc_rm_i16_name)
  store i16 0, ptr @cell_i16
  %r328 = call i8 @btc_rm_i16(ptr @cell_i16, i16 8)
  %m328 = load i16, ptr @cell_i16
  %rok328 = icmp eq i8 %r328, 0
  %mok328 = icmp eq i16 %m328, 256
  %ok328 = and i1 %rok328, %mok328
  call void @check(i1 %ok328, ptr @btc_rm_i16_name)
  store i16 0, ptr @cell_i16
  %r329 = call i8 @btc_rm_i16(ptr @cell_i16, i16 15)
  %m329 = load i16, ptr @cell_i16
  %rok329 = icmp eq i8 %r329, 0
  %mok329 = icmp eq i16 %m329, -32768
  %ok329 = and i1 %rok329, %mok329
  call void @check(i1 %ok329, ptr @btc_rm_i16_name)
  store i16 -1, ptr @cell_i16
  %r330 = call i8 @btc_rm_i16(ptr @cell_i16, i16 0)
  %m330 = load i16, ptr @cell_i16
  %rok330 = icmp eq i8 %r330, 1
  %mok330 = icmp eq i16 %m330, -2
  %ok330 = and i1 %rok330, %mok330
  call void @check(i1 %ok330, ptr @btc_rm_i16_name)
  store i16 -1, ptr @cell_i16
  %r331 = call i8 @btc_rm_i16(ptr @cell_i16, i16 1)
  %m331 = load i16, ptr @cell_i16
  %rok331 = icmp eq i8 %r331, 1
  %mok331 = icmp eq i16 %m331, -3
  %ok331 = and i1 %rok331, %mok331
  call void @check(i1 %ok331, ptr @btc_rm_i16_name)
  store i16 -1, ptr @cell_i16
  %r332 = call i8 @btc_rm_i16(ptr @cell_i16, i16 8)
  %m332 = load i16, ptr @cell_i16
  %rok332 = icmp eq i8 %r332, 1
  %mok332 = icmp eq i16 %m332, -257
  %ok332 = and i1 %rok332, %mok332
  call void @check(i1 %ok332, ptr @btc_rm_i16_name)
  store i16 -1, ptr @cell_i16
  %r333 = call i8 @btc_rm_i16(ptr @cell_i16, i16 15)
  %m333 = load i16, ptr @cell_i16
  %rok333 = icmp eq i8 %r333, 1
  %mok333 = icmp eq i16 %m333, 32767
  %ok333 = and i1 %rok333, %mok333
  call void @check(i1 %ok333, ptr @btc_rm_i16_name)
  store i16 23130, ptr @cell_i16
  %r334 = call i8 @btc_rm_i16(ptr @cell_i16, i16 0)
  %m334 = load i16, ptr @cell_i16
  %rok334 = icmp eq i8 %r334, 0
  %mok334 = icmp eq i16 %m334, 23131
  %ok334 = and i1 %rok334, %mok334
  call void @check(i1 %ok334, ptr @btc_rm_i16_name)
  store i16 23130, ptr @cell_i16
  %r335 = call i8 @btc_rm_i16(ptr @cell_i16, i16 1)
  %m335 = load i16, ptr @cell_i16
  %rok335 = icmp eq i8 %r335, 1
  %mok335 = icmp eq i16 %m335, 23128
  %ok335 = and i1 %rok335, %mok335
  call void @check(i1 %ok335, ptr @btc_rm_i16_name)
  store i16 23130, ptr @cell_i16
  %r336 = call i8 @btc_rm_i16(ptr @cell_i16, i16 8)
  %m336 = load i16, ptr @cell_i16
  %rok336 = icmp eq i8 %r336, 0
  %mok336 = icmp eq i16 %m336, 23386
  %ok336 = and i1 %rok336, %mok336
  call void @check(i1 %ok336, ptr @btc_rm_i16_name)
  store i16 23130, ptr @cell_i16
  %r337 = call i8 @btc_rm_i16(ptr @cell_i16, i16 15)
  %m337 = load i16, ptr @cell_i16
  %rok337 = icmp eq i8 %r337, 0
  %mok337 = icmp eq i16 %m337, -9638
  %ok337 = and i1 %rok337, %mok337
  call void @check(i1 %ok337, ptr @btc_rm_i16_name)
  store i16 -32768, ptr @cell_i16
  %r338 = call i8 @btc_rm_i16(ptr @cell_i16, i16 0)
  %m338 = load i16, ptr @cell_i16
  %rok338 = icmp eq i8 %r338, 0
  %mok338 = icmp eq i16 %m338, -32767
  %ok338 = and i1 %rok338, %mok338
  call void @check(i1 %ok338, ptr @btc_rm_i16_name)
  store i16 -32768, ptr @cell_i16
  %r339 = call i8 @btc_rm_i16(ptr @cell_i16, i16 1)
  %m339 = load i16, ptr @cell_i16
  %rok339 = icmp eq i8 %r339, 0
  %mok339 = icmp eq i16 %m339, -32766
  %ok339 = and i1 %rok339, %mok339
  call void @check(i1 %ok339, ptr @btc_rm_i16_name)
  store i16 -32768, ptr @cell_i16
  %r340 = call i8 @btc_rm_i16(ptr @cell_i16, i16 8)
  %m340 = load i16, ptr @cell_i16
  %rok340 = icmp eq i8 %r340, 0
  %mok340 = icmp eq i16 %m340, -32512
  %ok340 = and i1 %rok340, %mok340
  call void @check(i1 %ok340, ptr @btc_rm_i16_name)
  store i16 -32768, ptr @cell_i16
  %r341 = call i8 @btc_rm_i16(ptr @cell_i16, i16 15)
  %m341 = load i16, ptr @cell_i16
  %rok341 = icmp eq i8 %r341, 1
  %mok341 = icmp eq i16 %m341, 0
  %ok341 = and i1 %rok341, %mok341
  call void @check(i1 %ok341, ptr @btc_rm_i16_name)
  store i16 1, ptr @cell_i16
  %r342 = call i8 @btc_rm_i16(ptr @cell_i16, i16 0)
  %m342 = load i16, ptr @cell_i16
  %rok342 = icmp eq i8 %r342, 1
  %mok342 = icmp eq i16 %m342, 0
  %ok342 = and i1 %rok342, %mok342
  call void @check(i1 %ok342, ptr @btc_rm_i16_name)
  store i16 1, ptr @cell_i16
  %r343 = call i8 @btc_rm_i16(ptr @cell_i16, i16 1)
  %m343 = load i16, ptr @cell_i16
  %rok343 = icmp eq i8 %r343, 0
  %mok343 = icmp eq i16 %m343, 3
  %ok343 = and i1 %rok343, %mok343
  call void @check(i1 %ok343, ptr @btc_rm_i16_name)
  store i16 1, ptr @cell_i16
  %r344 = call i8 @btc_rm_i16(ptr @cell_i16, i16 8)
  %m344 = load i16, ptr @cell_i16
  %rok344 = icmp eq i8 %r344, 0
  %mok344 = icmp eq i16 %m344, 257
  %ok344 = and i1 %rok344, %mok344
  call void @check(i1 %ok344, ptr @btc_rm_i16_name)
  store i16 1, ptr @cell_i16
  %r345 = call i8 @btc_rm_i16(ptr @cell_i16, i16 15)
  %m345 = load i16, ptr @cell_i16
  %rok345 = icmp eq i8 %r345, 0
  %mok345 = icmp eq i16 %m345, -32767
  %ok345 = and i1 %rok345, %mok345
  call void @check(i1 %ok345, ptr @btc_rm_i16_name)
  store i32 0, ptr @cell_i32
  %r346 = call i32 @or_branch_i32(ptr @cell_i32)
  %m346 = load i32, ptr @cell_i32
  %rok346 = icmp eq i32 %r346, 10
  %mok346 = icmp eq i32 %m346, 1
  %ok346 = and i1 %rok346, %mok346
  call void @check(i1 %ok346, ptr @or_branch_i32_name)
  store i32 -1, ptr @cell_i32
  %r347 = call i32 @or_branch_i32(ptr @cell_i32)
  %m347 = load i32, ptr @cell_i32
  %rok347 = icmp eq i32 %r347, 20
  %mok347 = icmp eq i32 %m347, -1
  %ok347 = and i1 %rok347, %mok347
  call void @check(i1 %ok347, ptr @or_branch_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r348 = call i32 @or_branch_i32(ptr @cell_i32)
  %m348 = load i32, ptr @cell_i32
  %rok348 = icmp eq i32 %r348, 10
  %mok348 = icmp eq i32 %m348, 1515870811
  %ok348 = and i1 %rok348, %mok348
  call void @check(i1 %ok348, ptr @or_branch_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r349 = call i32 @or_branch_i32(ptr @cell_i32)
  %m349 = load i32, ptr @cell_i32
  %rok349 = icmp eq i32 %r349, 10
  %mok349 = icmp eq i32 %m349, -2147483647
  %ok349 = and i1 %rok349, %mok349
  call void @check(i1 %ok349, ptr @or_branch_i32_name)
  store i32 1, ptr @cell_i32
  %r350 = call i32 @or_branch_i32(ptr @cell_i32)
  %m350 = load i32, ptr @cell_i32
  %rok350 = icmp eq i32 %r350, 20
  %mok350 = icmp eq i32 %m350, 1
  %ok350 = and i1 %rok350, %mok350
  call void @check(i1 %ok350, ptr @or_branch_i32_name)
  store i32 0, ptr @cell_i32
  %r351 = call i32 @or_other_reader_i32(ptr @cell_i32)
  %m351 = load i32, ptr @cell_i32
  %rok351 = icmp eq i32 %r351, 0
  %mok351 = icmp eq i32 %m351, 8
  %ok351 = and i1 %rok351, %mok351
  call void @check(i1 %ok351, ptr @or_other_reader_i32_name)
  store i32 -1, ptr @cell_i32
  %r352 = call i32 @or_other_reader_i32(ptr @cell_i32)
  %m352 = load i32, ptr @cell_i32
  %rok352 = icmp eq i32 %r352, 7
  %mok352 = icmp eq i32 %m352, -1
  %ok352 = and i1 %rok352, %mok352
  call void @check(i1 %ok352, ptr @or_other_reader_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r353 = call i32 @or_other_reader_i32(ptr @cell_i32)
  %m353 = load i32, ptr @cell_i32
  %rok353 = icmp eq i32 %r353, 1515870818
  %mok353 = icmp eq i32 %m353, 1515870810
  %ok353 = and i1 %rok353, %mok353
  call void @check(i1 %ok353, ptr @or_other_reader_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r354 = call i32 @or_other_reader_i32(ptr @cell_i32)
  %m354 = load i32, ptr @cell_i32
  %rok354 = icmp eq i32 %r354, -2147483648
  %mok354 = icmp eq i32 %m354, -2147483640
  %ok354 = and i1 %rok354, %mok354
  call void @check(i1 %ok354, ptr @or_other_reader_i32_name)
  store i32 1, ptr @cell_i32
  %r355 = call i32 @or_other_reader_i32(ptr @cell_i32)
  %m355 = load i32, ptr @cell_i32
  %rok355 = icmp eq i32 %r355, 1
  %mok355 = icmp eq i32 %m355, 9
  %ok355 = and i1 %rok355, %mok355
  call void @check(i1 %ok355, ptr @or_other_reader_i32_name)
  store i32 0, ptr @cell_i32
  %r356 = call i32 @xor_sign_old_i32(ptr @cell_i32)
  %m356 = load i32, ptr @cell_i32
  %rok356 = icmp eq i32 %r356, 0
  %mok356 = icmp eq i32 %m356, -2147483648
  %ok356 = and i1 %rok356, %mok356
  call void @check(i1 %ok356, ptr @xor_sign_old_i32_name)
  store i32 -1, ptr @cell_i32
  %r357 = call i32 @xor_sign_old_i32(ptr @cell_i32)
  %m357 = load i32, ptr @cell_i32
  %rok357 = icmp eq i32 %r357, -1
  %mok357 = icmp eq i32 %m357, 2147483647
  %ok357 = and i1 %rok357, %mok357
  call void @check(i1 %ok357, ptr @xor_sign_old_i32_name)
  store i32 1515870810, ptr @cell_i32
  %r358 = call i32 @xor_sign_old_i32(ptr @cell_i32)
  %m358 = load i32, ptr @cell_i32
  %rok358 = icmp eq i32 %r358, 1515870810
  %mok358 = icmp eq i32 %m358, -631612838
  %ok358 = and i1 %rok358, %mok358
  call void @check(i1 %ok358, ptr @xor_sign_old_i32_name)
  store i32 -2147483648, ptr @cell_i32
  %r359 = call i32 @xor_sign_old_i32(ptr @cell_i32)
  %m359 = load i32, ptr @cell_i32
  %rok359 = icmp eq i32 %r359, -2147483648
  %mok359 = icmp eq i32 %m359, 0
  %ok359 = and i1 %rok359, %mok359
  call void @check(i1 %ok359, ptr @xor_sign_old_i32_name)
  store i32 1, ptr @cell_i32
  %r360 = call i32 @xor_sign_old_i32(ptr @cell_i32)
  %m360 = load i32, ptr @cell_i32
  %rok360 = icmp eq i32 %r360, 1
  %mok360 = icmp eq i32 %m360, -2147483647
  %ok360 = and i1 %rok360, %mok360
  call void @check(i1 %ok360, ptr @xor_sign_old_i32_name)
  store i8 0, ptr @cell_i8
  %r361 = call i8 @or_byte_i8(ptr @cell_i8)
  %m361 = load i8, ptr @cell_i8
  %rok361 = icmp eq i8 %r361, 0
  %mok361 = icmp eq i8 %m361, 64
  %ok361 = and i1 %rok361, %mok361
  call void @check(i1 %ok361, ptr @or_byte_i8_name)
  store i8 -1, ptr @cell_i8
  %r362 = call i8 @or_byte_i8(ptr @cell_i8)
  %m362 = load i8, ptr @cell_i8
  %rok362 = icmp eq i8 %r362, 64
  %mok362 = icmp eq i8 %m362, -1
  %ok362 = and i1 %rok362, %mok362
  call void @check(i1 %ok362, ptr @or_byte_i8_name)
  store i8 90, ptr @cell_i8
  %r363 = call i8 @or_byte_i8(ptr @cell_i8)
  %m363 = load i8, ptr @cell_i8
  %rok363 = icmp eq i8 %r363, 64
  %mok363 = icmp eq i8 %m363, 90
  %ok363 = and i1 %rok363, %mok363
  call void @check(i1 %ok363, ptr @or_byte_i8_name)
  store i8 -128, ptr @cell_i8
  %r364 = call i8 @or_byte_i8(ptr @cell_i8)
  %m364 = load i8, ptr @cell_i8
  %rok364 = icmp eq i8 %r364, 0
  %mok364 = icmp eq i8 %m364, -64
  %ok364 = and i1 %rok364, %mok364
  call void @check(i1 %ok364, ptr @or_byte_i8_name)
  store i8 1, ptr @cell_i8
  %r365 = call i8 @or_byte_i8(ptr @cell_i8)
  %m365 = load i8, ptr @cell_i8
  %rok365 = icmp eq i8 %r365, 0
  %mok365 = icmp eq i8 %m365, 65
  %ok365 = and i1 %rok365, %mok365
  call void @check(i1 %ok365, ptr @or_byte_i8_name)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
