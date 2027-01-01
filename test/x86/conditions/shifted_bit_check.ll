; Checks shifted_bit.ll for every bit position of each width against
; an oracle by unsigned division by a power of two, never a shift.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
@inputs = private constant [8 x i64] [i64 0, i64 1, i64 -1, i64 2, i64 6148914691236517205, i64 -6148914691236517206, i64 -9223372036854775808, i64 2147483648]

@name_value_8 = private constant [8 x i8] c"value_8\00"
declare zeroext i1 @value_8(i8, i8)
@name_branch_8 = private constant [9 x i8] c"branch_8\00"
declare i32 @branch_8(i8, i8)
@name_select_8 = private constant [9 x i8] c"select_8\00"
declare i32 @select_8(i8, i8, i32, i32)
@name_zext_8 = private constant [7 x i8] c"zext_8\00"
declare i32 @zext_8(i8, i8)
@name_freeze_8 = private constant [9 x i8] c"freeze_8\00"
declare i32 @freeze_8(i8, i8)
@name_sext_8 = private constant [7 x i8] c"sext_8\00"
declare i32 @sext_8(i8, i8)
@name_sext64_8 = private constant [9 x i8] c"sext64_8\00"
declare i64 @sext64_8(i8, i8)
@name_sextnot_8 = private constant [10 x i8] c"sextnot_8\00"
declare i32 @sextnot_8(i8, i8)
@name_and_8 = private constant [6 x i8] c"and_8\00"
declare i32 @and_8(i8, i8, i32)
@name_or_8 = private constant [5 x i8] c"or_8\00"
declare i32 @or_8(i8, i8, i32)
@name_xor_8 = private constant [6 x i8] c"xor_8\00"
declare zeroext i1 @xor_8(i8, i8, i32)
@name_value_16 = private constant [9 x i8] c"value_16\00"
declare zeroext i1 @value_16(i16, i16)
@name_branch_16 = private constant [10 x i8] c"branch_16\00"
declare i32 @branch_16(i16, i16)
@name_select_16 = private constant [10 x i8] c"select_16\00"
declare i32 @select_16(i16, i16, i32, i32)
@name_zext_16 = private constant [8 x i8] c"zext_16\00"
declare i32 @zext_16(i16, i16)
@name_freeze_16 = private constant [10 x i8] c"freeze_16\00"
declare i32 @freeze_16(i16, i16)
@name_sext_16 = private constant [8 x i8] c"sext_16\00"
declare i32 @sext_16(i16, i16)
@name_sext64_16 = private constant [10 x i8] c"sext64_16\00"
declare i64 @sext64_16(i16, i16)
@name_sextnot_16 = private constant [11 x i8] c"sextnot_16\00"
declare i32 @sextnot_16(i16, i16)
@name_and_16 = private constant [7 x i8] c"and_16\00"
declare i32 @and_16(i16, i16, i32)
@name_or_16 = private constant [6 x i8] c"or_16\00"
declare i32 @or_16(i16, i16, i32)
@name_xor_16 = private constant [7 x i8] c"xor_16\00"
declare zeroext i1 @xor_16(i16, i16, i32)
@name_value_32 = private constant [9 x i8] c"value_32\00"
declare zeroext i1 @value_32(i32, i32)
@name_branch_32 = private constant [10 x i8] c"branch_32\00"
declare i32 @branch_32(i32, i32)
@name_select_32 = private constant [10 x i8] c"select_32\00"
declare i32 @select_32(i32, i32, i32, i32)
@name_zext_32 = private constant [8 x i8] c"zext_32\00"
declare i32 @zext_32(i32, i32)
@name_freeze_32 = private constant [10 x i8] c"freeze_32\00"
declare i32 @freeze_32(i32, i32)
@name_sext_32 = private constant [8 x i8] c"sext_32\00"
declare i32 @sext_32(i32, i32)
@name_sext64_32 = private constant [10 x i8] c"sext64_32\00"
declare i64 @sext64_32(i32, i32)
@name_sextnot_32 = private constant [11 x i8] c"sextnot_32\00"
declare i32 @sextnot_32(i32, i32)
@name_and_32 = private constant [7 x i8] c"and_32\00"
declare i32 @and_32(i32, i32, i32)
@name_or_32 = private constant [6 x i8] c"or_32\00"
declare i32 @or_32(i32, i32, i32)
@name_xor_32 = private constant [7 x i8] c"xor_32\00"
declare zeroext i1 @xor_32(i32, i32, i32)
@name_value_64 = private constant [9 x i8] c"value_64\00"
declare zeroext i1 @value_64(i64, i64)
@name_branch_64 = private constant [10 x i8] c"branch_64\00"
declare i32 @branch_64(i64, i64)
@name_select_64 = private constant [10 x i8] c"select_64\00"
declare i32 @select_64(i64, i64, i32, i32)
@name_zext_64 = private constant [8 x i8] c"zext_64\00"
declare i32 @zext_64(i64, i64)
@name_freeze_64 = private constant [10 x i8] c"freeze_64\00"
declare i32 @freeze_64(i64, i64)
@name_sext_64 = private constant [8 x i8] c"sext_64\00"
declare i32 @sext_64(i64, i64)
@name_sext64_64 = private constant [10 x i8] c"sext64_64\00"
declare i64 @sext64_64(i64, i64)
@name_sextnot_64 = private constant [11 x i8] c"sextnot_64\00"
declare i32 @sextnot_64(i64, i64)
@name_and_64 = private constant [7 x i8] c"and_64\00"
declare i32 @and_64(i64, i64, i32)
@name_or_64 = private constant [6 x i8] c"or_64\00"
declare i32 @or_64(i64, i64, i32)
@name_xor_64 = private constant [7 x i8] c"xor_64\00"
declare zeroext i1 @xor_64(i64, i64, i32)

define i32 @observe(i32 %v) {
  ret i32 %v
}

define void @check(ptr %failures, ptr %name, i1 %ok) {
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %f = load i32, ptr %failures
  %g = add i32 %f, 1
  store i32 %g, ptr %failures
  br label %done
done:
  ret void
}

; 2^n by repeated doubling.
define i64 @power(i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %j, %loop ]
  %p = phi i64 [ 1, %entry ], [ %q, %loop ]
  %done = icmp eq i64 %i, %n
  %q = mul i64 %p, 2
  %j = add i64 %i, 1
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %p
}

define void @check_8(ptr %failures, i64 %wide, i64 %n64) {
  %x = trunc i64 %wide to i8
  %n = trunc i64 %n64 to i8
  %xw = zext i8 %x to i64
  %p = call i64 @power(i64 %n64)
  %q = udiv i64 %xw, %p
  %bit = urem i64 %q, 2
  %set = icmp ne i64 %bit, 0
  %v = call zeroext i1 @value_8(i8 %x, i8 %n)
  %ok_v = icmp eq i1 %v, %set
  call void @check(ptr %failures, ptr @name_value_8, i1 %ok_v)
  %want = select i1 %set, i32 7, i32 3
  %b = call i32 @branch_8(i8 %x, i8 %n)
  %ok_b = icmp eq i32 %b, %want
  call void @check(ptr %failures, ptr @name_branch_8, i1 %ok_b)
  %s = call i32 @select_8(i8 %x, i8 %n, i32 7, i32 3)
  %ok_s = icmp eq i32 %s, %want
  call void @check(ptr %failures, ptr @name_select_8, i1 %ok_s)
  %z = call i32 @zext_8(i8 %x, i8 %n)
  %bit32 = trunc i64 %bit to i32
  %ok_z = icmp eq i32 %z, %bit32
  call void @check(ptr %failures, ptr @name_zext_8, i1 %ok_z)
  %f = call i32 @freeze_8(i8 %x, i8 %n)
  %ok_f = icmp eq i32 %f, %want
  call void @check(ptr %failures, ptr @name_freeze_8, i1 %ok_f)
  %mask = select i1 %set, i32 -1, i32 0
  %m = call i32 @sext_8(i8 %x, i8 %n)
  %ok_m = icmp eq i32 %m, %mask
  call void @check(ptr %failures, ptr @name_sext_8, i1 %ok_m)
  %mask64 = select i1 %set, i64 -1, i64 0
  %m64 = call i64 @sext64_8(i8 %x, i8 %n)
  %ok_m64 = icmp eq i64 %m64, %mask64
  call void @check(ptr %failures, ptr @name_sext64_8, i1 %ok_m64)
  %notmask = xor i32 %mask, -1
  %nm = call i32 @sextnot_8(i8 %x, i8 %n)
  %ok_nm = icmp eq i32 %nm, %notmask
  call void @check(ptr %failures, ptr @name_sextnot_8, i1 %ok_nm)
  %and = call i32 @and_8(i8 %x, i8 %n, i32 3)
  %ok_and = icmp eq i32 %and, %bit32
  call void @check(ptr %failures, ptr @name_and_8, i1 %ok_and)
  %or = call i32 @or_8(i8 %x, i8 %n, i32 9)
  %ok_or = icmp eq i32 %or, %want
  call void @check(ptr %failures, ptr @name_or_8, i1 %ok_or)
  %xor = call zeroext i1 @xor_8(i8 %x, i8 %n, i32 3)
  %ok_xor = icmp ne i1 %xor, %set
  call void @check(ptr %failures, ptr @name_xor_8, i1 %ok_xor)
  ret void
}

define void @check_16(ptr %failures, i64 %wide, i64 %n64) {
  %x = trunc i64 %wide to i16
  %n = trunc i64 %n64 to i16
  %xw = zext i16 %x to i64
  %p = call i64 @power(i64 %n64)
  %q = udiv i64 %xw, %p
  %bit = urem i64 %q, 2
  %set = icmp ne i64 %bit, 0
  %v = call zeroext i1 @value_16(i16 %x, i16 %n)
  %ok_v = icmp eq i1 %v, %set
  call void @check(ptr %failures, ptr @name_value_16, i1 %ok_v)
  %want = select i1 %set, i32 7, i32 3
  %b = call i32 @branch_16(i16 %x, i16 %n)
  %ok_b = icmp eq i32 %b, %want
  call void @check(ptr %failures, ptr @name_branch_16, i1 %ok_b)
  %s = call i32 @select_16(i16 %x, i16 %n, i32 7, i32 3)
  %ok_s = icmp eq i32 %s, %want
  call void @check(ptr %failures, ptr @name_select_16, i1 %ok_s)
  %z = call i32 @zext_16(i16 %x, i16 %n)
  %bit32 = trunc i64 %bit to i32
  %ok_z = icmp eq i32 %z, %bit32
  call void @check(ptr %failures, ptr @name_zext_16, i1 %ok_z)
  %f = call i32 @freeze_16(i16 %x, i16 %n)
  %ok_f = icmp eq i32 %f, %want
  call void @check(ptr %failures, ptr @name_freeze_16, i1 %ok_f)
  %mask = select i1 %set, i32 -1, i32 0
  %m = call i32 @sext_16(i16 %x, i16 %n)
  %ok_m = icmp eq i32 %m, %mask
  call void @check(ptr %failures, ptr @name_sext_16, i1 %ok_m)
  %mask64 = select i1 %set, i64 -1, i64 0
  %m64 = call i64 @sext64_16(i16 %x, i16 %n)
  %ok_m64 = icmp eq i64 %m64, %mask64
  call void @check(ptr %failures, ptr @name_sext64_16, i1 %ok_m64)
  %notmask = xor i32 %mask, -1
  %nm = call i32 @sextnot_16(i16 %x, i16 %n)
  %ok_nm = icmp eq i32 %nm, %notmask
  call void @check(ptr %failures, ptr @name_sextnot_16, i1 %ok_nm)
  %and = call i32 @and_16(i16 %x, i16 %n, i32 3)
  %ok_and = icmp eq i32 %and, %bit32
  call void @check(ptr %failures, ptr @name_and_16, i1 %ok_and)
  %or = call i32 @or_16(i16 %x, i16 %n, i32 9)
  %ok_or = icmp eq i32 %or, %want
  call void @check(ptr %failures, ptr @name_or_16, i1 %ok_or)
  %xor = call zeroext i1 @xor_16(i16 %x, i16 %n, i32 3)
  %ok_xor = icmp ne i1 %xor, %set
  call void @check(ptr %failures, ptr @name_xor_16, i1 %ok_xor)
  ret void
}

define void @check_32(ptr %failures, i64 %wide, i64 %n64) {
  %x = trunc i64 %wide to i32
  %n = trunc i64 %n64 to i32
  %xw = zext i32 %x to i64
  %p = call i64 @power(i64 %n64)
  %q = udiv i64 %xw, %p
  %bit = urem i64 %q, 2
  %set = icmp ne i64 %bit, 0
  %v = call zeroext i1 @value_32(i32 %x, i32 %n)
  %ok_v = icmp eq i1 %v, %set
  call void @check(ptr %failures, ptr @name_value_32, i1 %ok_v)
  %want = select i1 %set, i32 7, i32 3
  %b = call i32 @branch_32(i32 %x, i32 %n)
  %ok_b = icmp eq i32 %b, %want
  call void @check(ptr %failures, ptr @name_branch_32, i1 %ok_b)
  %s = call i32 @select_32(i32 %x, i32 %n, i32 7, i32 3)
  %ok_s = icmp eq i32 %s, %want
  call void @check(ptr %failures, ptr @name_select_32, i1 %ok_s)
  %z = call i32 @zext_32(i32 %x, i32 %n)
  %bit32 = trunc i64 %bit to i32
  %ok_z = icmp eq i32 %z, %bit32
  call void @check(ptr %failures, ptr @name_zext_32, i1 %ok_z)
  %f = call i32 @freeze_32(i32 %x, i32 %n)
  %ok_f = icmp eq i32 %f, %want
  call void @check(ptr %failures, ptr @name_freeze_32, i1 %ok_f)
  %mask = select i1 %set, i32 -1, i32 0
  %m = call i32 @sext_32(i32 %x, i32 %n)
  %ok_m = icmp eq i32 %m, %mask
  call void @check(ptr %failures, ptr @name_sext_32, i1 %ok_m)
  %mask64 = select i1 %set, i64 -1, i64 0
  %m64 = call i64 @sext64_32(i32 %x, i32 %n)
  %ok_m64 = icmp eq i64 %m64, %mask64
  call void @check(ptr %failures, ptr @name_sext64_32, i1 %ok_m64)
  %notmask = xor i32 %mask, -1
  %nm = call i32 @sextnot_32(i32 %x, i32 %n)
  %ok_nm = icmp eq i32 %nm, %notmask
  call void @check(ptr %failures, ptr @name_sextnot_32, i1 %ok_nm)
  %and = call i32 @and_32(i32 %x, i32 %n, i32 3)
  %ok_and = icmp eq i32 %and, %bit32
  call void @check(ptr %failures, ptr @name_and_32, i1 %ok_and)
  %or = call i32 @or_32(i32 %x, i32 %n, i32 9)
  %ok_or = icmp eq i32 %or, %want
  call void @check(ptr %failures, ptr @name_or_32, i1 %ok_or)
  %xor = call zeroext i1 @xor_32(i32 %x, i32 %n, i32 3)
  %ok_xor = icmp ne i1 %xor, %set
  call void @check(ptr %failures, ptr @name_xor_32, i1 %ok_xor)
  ret void
}

define void @check_64(ptr %failures, i64 %wide, i64 %n64) {
  %x = freeze i64 %wide
  %n = freeze i64 %n64
  %xw = freeze i64 %wide
  %p = call i64 @power(i64 %n64)
  %q = udiv i64 %xw, %p
  %bit = urem i64 %q, 2
  %set = icmp ne i64 %bit, 0
  %v = call zeroext i1 @value_64(i64 %x, i64 %n)
  %ok_v = icmp eq i1 %v, %set
  call void @check(ptr %failures, ptr @name_value_64, i1 %ok_v)
  %want = select i1 %set, i32 7, i32 3
  %b = call i32 @branch_64(i64 %x, i64 %n)
  %ok_b = icmp eq i32 %b, %want
  call void @check(ptr %failures, ptr @name_branch_64, i1 %ok_b)
  %s = call i32 @select_64(i64 %x, i64 %n, i32 7, i32 3)
  %ok_s = icmp eq i32 %s, %want
  call void @check(ptr %failures, ptr @name_select_64, i1 %ok_s)
  %z = call i32 @zext_64(i64 %x, i64 %n)
  %bit32 = trunc i64 %bit to i32
  %ok_z = icmp eq i32 %z, %bit32
  call void @check(ptr %failures, ptr @name_zext_64, i1 %ok_z)
  %f = call i32 @freeze_64(i64 %x, i64 %n)
  %ok_f = icmp eq i32 %f, %want
  call void @check(ptr %failures, ptr @name_freeze_64, i1 %ok_f)
  %mask = select i1 %set, i32 -1, i32 0
  %m = call i32 @sext_64(i64 %x, i64 %n)
  %ok_m = icmp eq i32 %m, %mask
  call void @check(ptr %failures, ptr @name_sext_64, i1 %ok_m)
  %mask64 = select i1 %set, i64 -1, i64 0
  %m64 = call i64 @sext64_64(i64 %x, i64 %n)
  %ok_m64 = icmp eq i64 %m64, %mask64
  call void @check(ptr %failures, ptr @name_sext64_64, i1 %ok_m64)
  %notmask = xor i32 %mask, -1
  %nm = call i32 @sextnot_64(i64 %x, i64 %n)
  %ok_nm = icmp eq i32 %nm, %notmask
  call void @check(ptr %failures, ptr @name_sextnot_64, i1 %ok_nm)
  %and = call i32 @and_64(i64 %x, i64 %n, i32 3)
  %ok_and = icmp eq i32 %and, %bit32
  call void @check(ptr %failures, ptr @name_and_64, i1 %ok_and)
  %or = call i32 @or_64(i64 %x, i64 %n, i32 9)
  %ok_or = icmp eq i32 %or, %want
  call void @check(ptr %failures, ptr @name_or_64, i1 %ok_or)
  %xor = call zeroext i1 @xor_64(i64 %x, i64 %n, i32 3)
  %ok_xor = icmp ne i1 %xor, %set
  call void @check(ptr %failures, ptr @name_xor_64, i1 %ok_xor)
  ret void
}

define i32 @main() {
entry:
  %failures = alloca i32
  store i32 0, ptr %failures
  br label %input
input:
  %k = phi i64 [ 0, %entry ], [ %k1, %next_input ]
  %p = getelementptr [8 x i64], ptr @inputs, i64 0, i64 %k
  %x = load i64, ptr %p
  br label %bit
bit:
  %n = phi i64 [ 0, %input ], [ %n1, %bit_next ]
  %lt8 = icmp ult i64 %n, 8
  br i1 %lt8, label %c8, label %t16
c8:
  call void @check_8(ptr %failures, i64 %x, i64 %n)
  br label %t16
t16:
  %lt16 = icmp ult i64 %n, 16
  br i1 %lt16, label %c16, label %t32
c16:
  call void @check_16(ptr %failures, i64 %x, i64 %n)
  br label %t32
t32:
  %lt32 = icmp ult i64 %n, 32
  br i1 %lt32, label %c32, label %c64
c32:
  call void @check_32(ptr %failures, i64 %x, i64 %n)
  br label %c64
c64:
  call void @check_64(ptr %failures, i64 %x, i64 %n)
  br label %bit_next
bit_next:
  %n1 = add i64 %n, 1
  %bits_done = icmp eq i64 %n1, 64
  br i1 %bits_done, label %next_input, label %bit
next_input:
  %k1 = add i64 %k, 1
  %inputs_done = icmp eq i64 %k1, 8
  br i1 %inputs_done, label %exit, label %input
exit:
  %r = load i32, ptr %failures
  ret i32 %r
}
