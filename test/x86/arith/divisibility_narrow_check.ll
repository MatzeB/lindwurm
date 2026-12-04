; Checks every i8 and i16 dividend, and windows around zero for
; i32 and i64, against a residue counted without division.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare i32 @puts(ptr)
declare i1 @div_u8_eq0_7(i8)
@name_u8_eq0_7 = private constant [9 x i8] c"u8_eq0_7\00"
declare i1 @div_u8_ne0_6(i8)
@name_u8_ne0_6 = private constant [9 x i8] c"u8_ne0_6\00"
declare i1 @div_u8_eq3_7(i8)
@name_u8_eq3_7 = private constant [9 x i8] c"u8_eq3_7\00"
declare i1 @div_u8_eq5_6(i8)
@name_u8_eq5_6 = private constant [9 x i8] c"u8_eq5_6\00"
declare i1 @div_u8_ne1_250(i8)
@name_u8_ne1_250 = private constant [11 x i8] c"u8_ne1_250\00"
declare i1 @div_s8_eq0_7(i8)
@name_s8_eq0_7 = private constant [9 x i8] c"s8_eq0_7\00"
declare i1 @div_s8_ne0_neg6(i8)
@name_s8_ne0_neg6 = private constant [12 x i8] c"s8_ne0_neg6\00"
declare i1 @div_u16_eq0_13(i16)
@name_u16_eq0_13 = private constant [11 x i8] c"u16_eq0_13\00"
declare i1 @div_u16_eq12_13(i16)
@name_u16_eq12_13 = private constant [12 x i8] c"u16_eq12_13\00"
declare i1 @div_u16_ne7_24(i16)
@name_u16_ne7_24 = private constant [11 x i8] c"u16_ne7_24\00"
declare i1 @div_s16_eq0_13(i16)
@name_s16_eq0_13 = private constant [11 x i8] c"s16_eq0_13\00"
declare i1 @div_s16_eq0_neg20(i16)
@name_s16_eq0_neg20 = private constant [14 x i8] c"s16_eq0_neg20\00"
declare i1 @div_u32_eq3_7(i32)
@name_u32_eq3_7 = private constant [10 x i8] c"u32_eq3_7\00"
declare i1 @div_u32_ne11_12(i32)
@name_u32_ne11_12 = private constant [12 x i8] c"u32_ne11_12\00"
declare i1 @div_u64_eq1_10(i64)
@name_u64_eq1_10 = private constant [11 x i8] c"u64_eq1_10\00"
declare i1 @div_u64_eq999_1000003(i64)
@name_u64_eq999_1000003 = private constant [18 x i8] c"u64_eq999_1000003\00"

define internal i32 @check_u8_eq0_7() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i8 [ 0, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 0, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u8_eq0_7(i8 %x)
  %is_k = icmp eq i64 %res, 0
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i8 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 7
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i8 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 256
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u8_ne0_6() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i8 [ 0, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 0, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u8_ne0_6(i8 %x)
  %is_k = icmp eq i64 %res, 0
  %want = xor i1 %is_k, true
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i8 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 6
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i8 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 256
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u8_eq3_7() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i8 [ 0, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 0, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u8_eq3_7(i8 %x)
  %is_k = icmp eq i64 %res, 3
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i8 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 7
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i8 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 256
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u8_eq5_6() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i8 [ 0, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 0, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u8_eq5_6(i8 %x)
  %is_k = icmp eq i64 %res, 5
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i8 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 6
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i8 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 256
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u8_ne1_250() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i8 [ 0, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 0, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u8_ne1_250(i8 %x)
  %is_k = icmp eq i64 %res, 1
  %want = xor i1 %is_k, true
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i8 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 250
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i8 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 256
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_s8_eq0_7() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i8 [ -128, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 5, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_s8_eq0_7(i8 %x)
  %is_k = icmp eq i64 %res, 0
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i8 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 7
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i8 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 256
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_s8_ne0_neg6() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i8 [ -128, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 4, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_s8_ne0_neg6(i8 %x)
  %is_k = icmp eq i64 %res, 0
  %want = xor i1 %is_k, true
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i8 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 6
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i8 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 256
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u16_eq0_13() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i16 [ 0, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 0, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u16_eq0_13(i16 %x)
  %is_k = icmp eq i64 %res, 0
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i16 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 13
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i16 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 65536
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u16_eq12_13() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i16 [ 0, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 0, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u16_eq12_13(i16 %x)
  %is_k = icmp eq i64 %res, 12
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i16 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 13
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i16 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 65536
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u16_ne7_24() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i16 [ 0, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 0, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u16_ne7_24(i16 %x)
  %is_k = icmp eq i64 %res, 7
  %want = xor i1 %is_k, true
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i16 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 24
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i16 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 65536
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_s16_eq0_13() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i16 [ -32768, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 5, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_s16_eq0_13(i16 %x)
  %is_k = icmp eq i64 %res, 0
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i16 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 13
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i16 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 65536
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_s16_eq0_neg20() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i16 [ -32768, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 12, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_s16_eq0_neg20(i16 %x)
  %is_k = icmp eq i64 %res, 0
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i16 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 20
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i16 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 65536
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u32_eq3_7() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i32 [ -4096, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 3, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u32_eq3_7(i32 %x)
  %is_k = icmp eq i64 %res, 3
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i32 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 7
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i32 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 8192
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u32_ne11_12() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i32 [ -4096, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 0, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u32_ne11_12(i32 %x)
  %is_k = icmp eq i64 %res, 11
  %want = xor i1 %is_k, true
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i32 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 12
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i32 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 8192
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u64_eq1_10() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i64 [ -4096, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 0, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u64_eq1_10(i64 %x)
  %is_k = icmp eq i64 %res, 1
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i64 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 10
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i64 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 8192
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check_u64_eq999_1000003() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %x = phi i64 [ -4096, %entry ], [ %x.next, %next ]
  %res = phi i64 [ 346591, %entry ], [ %res.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %got = call i1 @div_u64_eq999_1000003(i64 %x)
  %is_k = icmp eq i64 %res, 999
  %want = xor i1 %is_k, false
  %differ = icmp ne i1 %got, %want
  %d = zext i1 %differ to i32
  %bad.next = add i32 %bad, %d
  br label %next
next:
  %i.next = add i64 %i, 1
  %x.next = add i64 %x, 1
  %r1 = add i64 %res, 1
  %wrap = icmp eq i64 %r1, 1000003
  %r2 = select i1 %wrap, i64 0, i64 %r1
  %at_zero = icmp eq i64 %x.next, 0
  %res.next = select i1 %at_zero, i64 0, i64 %r2
  %done = icmp eq i64 %i.next, 8192
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %bad.next
}

define internal i32 @check(i32 %bad, ptr %name) {
entry:
  %ok = icmp eq i32 %bad, 0
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
entry:
  %b0 = call i32 @check_u8_eq0_7()
  %f0 = call i32 @check(i32 %b0, ptr @name_u8_eq0_7)
  %t0 = add i32 0, %f0
  %b1 = call i32 @check_u8_ne0_6()
  %f1 = call i32 @check(i32 %b1, ptr @name_u8_ne0_6)
  %t1 = add i32 %t0, %f1
  %b2 = call i32 @check_u8_eq3_7()
  %f2 = call i32 @check(i32 %b2, ptr @name_u8_eq3_7)
  %t2 = add i32 %t1, %f2
  %b3 = call i32 @check_u8_eq5_6()
  %f3 = call i32 @check(i32 %b3, ptr @name_u8_eq5_6)
  %t3 = add i32 %t2, %f3
  %b4 = call i32 @check_u8_ne1_250()
  %f4 = call i32 @check(i32 %b4, ptr @name_u8_ne1_250)
  %t4 = add i32 %t3, %f4
  %b5 = call i32 @check_s8_eq0_7()
  %f5 = call i32 @check(i32 %b5, ptr @name_s8_eq0_7)
  %t5 = add i32 %t4, %f5
  %b6 = call i32 @check_s8_ne0_neg6()
  %f6 = call i32 @check(i32 %b6, ptr @name_s8_ne0_neg6)
  %t6 = add i32 %t5, %f6
  %b7 = call i32 @check_u16_eq0_13()
  %f7 = call i32 @check(i32 %b7, ptr @name_u16_eq0_13)
  %t7 = add i32 %t6, %f7
  %b8 = call i32 @check_u16_eq12_13()
  %f8 = call i32 @check(i32 %b8, ptr @name_u16_eq12_13)
  %t8 = add i32 %t7, %f8
  %b9 = call i32 @check_u16_ne7_24()
  %f9 = call i32 @check(i32 %b9, ptr @name_u16_ne7_24)
  %t9 = add i32 %t8, %f9
  %b10 = call i32 @check_s16_eq0_13()
  %f10 = call i32 @check(i32 %b10, ptr @name_s16_eq0_13)
  %t10 = add i32 %t9, %f10
  %b11 = call i32 @check_s16_eq0_neg20()
  %f11 = call i32 @check(i32 %b11, ptr @name_s16_eq0_neg20)
  %t11 = add i32 %t10, %f11
  %b12 = call i32 @check_u32_eq3_7()
  %f12 = call i32 @check(i32 %b12, ptr @name_u32_eq3_7)
  %t12 = add i32 %t11, %f12
  %b13 = call i32 @check_u32_ne11_12()
  %f13 = call i32 @check(i32 %b13, ptr @name_u32_ne11_12)
  %t13 = add i32 %t12, %f13
  %b14 = call i32 @check_u64_eq1_10()
  %f14 = call i32 @check(i32 %b14, ptr @name_u64_eq1_10)
  %t14 = add i32 %t13, %f14
  %b15 = call i32 @check_u64_eq999_1000003()
  %f15 = call i32 @check(i32 %b15, ptr @name_u64_eq999_1000003)
  %t15 = add i32 %t14, %f15
  ret i32 %t15
}
