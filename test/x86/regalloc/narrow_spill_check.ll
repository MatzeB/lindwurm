; Execution checker for narrow_spill.ll, compiled by cg_test.py
; independently of it. A failed check prints its name; main returns the
; number of failures. clobber() counts its calls, so that nothing
; optimizes it away.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@failures = internal global i32 0
@calls = global i64 0
declare i32 @puts(ptr)

define void @clobber() {
  %n = load volatile i64, ptr @calls
  %next = add i64 %n, 1
  store volatile i64 %next, ptr @calls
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

declare i64 @across_call32(i32, i32)
declare i64 @across_call16(i16, i16)
declare i64 @across_call8(i8, i8)
declare i64 @across_sub(i32, i32)
declare i64 @phases(i32, i64)
declare i64 @sign_phi(i1, i8, i8, i32)
declare i64 @trunc_phi(i1, i64, i64, i32)
declare i64 @loop_accumulators(i32, i32)
declare i64 @high_bytes(i32, i32)

@name0 = private constant [22 x i8] c"across_call32 0x1 0x2\00"
@name1 = private constant [36 x i8] c"across_call32 0x7fffffff 0x12345678\00"
@name2 = private constant [36 x i8] c"across_call32 0xffffffff 0x80000000\00"
@name3 = private constant [30 x i8] c"across_call32 0xfffffffd 0x4d\00"
@name4 = private constant [22 x i8] c"across_call16 0x1 0x2\00"
@name5 = private constant [28 x i8] c"across_call16 0xffff 0x5678\00"
@name6 = private constant [25 x i8] c"across_call16 0xffff 0x0\00"
@name7 = private constant [26 x i8] c"across_call16 0xfffd 0x4d\00"
@name8 = private constant [21 x i8] c"across_call8 0x1 0x2\00"
@name9 = private constant [23 x i8] c"across_call8 0xff 0x78\00"
@name10 = private constant [22 x i8] c"across_call8 0xff 0x0\00"
@name11 = private constant [23 x i8] c"across_call8 0xfd 0x4d\00"
@name12 = private constant [19 x i8] c"across_sub 0x1 0x2\00"
@name13 = private constant [33 x i8] c"across_sub 0xffffffff 0x80000000\00"
@name14 = private constant [33 x i8] c"across_sub 0x7fffffff 0x12345678\00"
@name15 = private constant [15 x i8] c"phases 0x3 0x5\00"
@name16 = private constant [37 x i8] c"phases 0xffffffff 0xffffffffffffffff\00"
@name17 = private constant [37 x i8] c"phases 0x12345678 0x8000000000000000\00"
@name18 = private constant [18 x i8] c"sign_phi 1 -5 7 3\00"
@name19 = private constant [31 x i8] c"sign_phi 0 100 -128 2147483647\00"
@name20 = private constant [20 x i8] c"sign_phi 1 127 -1 9\00"
@name21 = private constant [37 x i8] c"trunc_phi 1 0xffffffff80000001 0x5 3\00"
@name22 = private constant [46 x i8] c"trunc_phi 0 0x7 0x123456789abcdef0 2147483647\00"
@name23 = private constant [37 x i8] c"trunc_phi 1 0xffffffffffffffff 0x0 1\00"
@name24 = private constant [22 x i8] c"loop_accumulators 1 5\00"
@name25 = private constant [32 x i8] c"loop_accumulators 17 2147483647\00"
@name26 = private constant [25 x i8] c"loop_accumulators 100 -9\00"
@name27 = private constant [26 x i8] c"high_bytes 0x12345678 0x1\00"
@name28 = private constant [26 x i8] c"high_bytes 0xffffffff 0x0\00"
@name29 = private constant [31 x i8] c"high_bytes 0xff00ff 0x80000000\00"

define i32 @main() {
  %r0 = call i64 @across_call32(i32 1, i32 2)
  %ok0 = icmp eq i64 %r0, 46056172206173510
  call void @check(i1 %ok0, ptr @name0)
  %r1 = call i64 @across_call32(i32 2147483647, i32 305419896)
  %ok1 = icmp eq i64 %r1, 44104708827914094
  call void @check(i1 %ok1, ptr @name1)
  %r2 = call i64 @across_call32(i32 -1, i32 -2147483648)
  %ok2 = icmp eq i64 %r2, 45759145390302054
  call void @check(i1 %ok2, ptr @name2)
  %r3 = call i64 @across_call32(i32 -3, i32 77)
  %ok3 = icmp eq i64 %r3, 35810311839194005
  call void @check(i1 %ok3, ptr @name3)
  %r4 = call i64 @across_call16(i16 1, i16 2)
  %ok4 = icmp eq i64 %r4, 1051442687302
  call void @check(i1 %ok4, ptr @name4)
  %r5 = call i64 @across_call16(i16 -1, i16 22136)
  %ok5 = icmp eq i64 %r5, 365056565102
  call void @check(i1 %ok5, ptr @name5)
  %r6 = call i64 @across_call16(i16 -1, i16 0)
  %ok6 = icmp eq i64 %r6, 48039977830
  call void @check(i1 %ok6, ptr @name6)
  %r7 = call i64 @across_call16(i16 -3, i16 77)
  %ok7 = icmp eq i64 %r7, 147042114453
  call void @check(i1 %ok7, ptr @name7)
  %r8 = call i64 @across_call8(i8 1, i8 2)
  %ok8 = icmp eq i64 %r8, 2159783750
  call void @check(i1 %ok8, ptr @name8)
  %r9 = call i64 @across_call8(i8 -1, i8 120)
  %ok9 = icmp eq i64 %r9, 2484009582
  call void @check(i1 %ok9, ptr @name9)
  %r10 = call i64 @across_call8(i8 -1, i8 0)
  %ok10 = icmp eq i64 %r10, 2106286182
  call void @check(i1 %ok10, ptr @name10)
  %r11 = call i64 @across_call8(i8 -3, i8 77)
  %ok11 = icmp eq i64 %r11, 1195968149
  call void @check(i1 %ok11, ptr @name11)
  %r12 = call i64 @across_sub(i32 1, i32 2)
  %ok12 = icmp eq i64 %r12, -48365391360
  call void @check(i1 %ok12, ptr @name12)
  %r13 = call i64 @across_sub(i32 -1, i32 -2147483648)
  %ok13 = icmp eq i64 %r13, -46123889136
  call void @check(i1 %ok13, ptr @name13)
  %r14 = call i64 @across_sub(i32 2147483647, i32 305419896)
  %ok14 = icmp eq i64 %r14, -50276418800
  call void @check(i1 %ok14, ptr @name14)
  %r15 = call i64 @phases(i32 3, i64 5)
  %ok15 = icmp eq i64 %r15, 8618706975325989133
  call void @check(i1 %ok15, ptr @name15)
  %r16 = call i64 @phases(i32 -1, i64 -1)
  %ok16 = icmp eq i64 %r16, -8624717371116416797
  call void @check(i1 %ok16, ptr @name16)
  %r17 = call i64 @phases(i32 305419896, i64 -9223372036854775808)
  %ok17 = icmp eq i64 %r17, -610998350570336420
  call void @check(i1 %ok17, ptr @name17)
  %r18 = call i64 @sign_phi(i1 1, i8 -5, i8 7, i32 3)
  %ok18 = icmp eq i64 %r18, 36247278911114461
  call void @check(i1 %ok18, ptr @name18)
  %r19 = call i64 @sign_phi(i1 0, i8 100, i8 -128, i32 2147483647)
  %ok19 = icmp eq i64 %r19, 47812954905607525
  call void @check(i1 %ok19, ptr @name19)
  %r20 = call i64 @sign_phi(i1 1, i8 127, i8 -1, i32 9)
  %ok20 = icmp eq i64 %r20, 29236522433058749
  call void @check(i1 %ok20, ptr @name20)
  %r21 = call i64 @trunc_phi(i1 1, i64 -2147483647, i64 5, i32 3)
  %ok21 = icmp eq i64 %r21, 48995405421358051
  call void @check(i1 %ok21, ptr @name21)
  %r22 = call i64 @trunc_phi(i1 0, i64 7, i64 1311768467463790320, i32 2147483647)
  %ok22 = icmp eq i64 %r22, 26153158287437878
  call void @check(i1 %ok22, ptr @name22)
  %r23 = call i64 @trunc_phi(i1 1, i64 -1, i64 0, i32 1)
  %ok23 = icmp eq i64 %r23, 24158306715340479
  call void @check(i1 %ok23, ptr @name23)
  %r24 = call i64 @loop_accumulators(i32 1, i32 5)
  %ok24 = icmp eq i64 %r24, 31456810
  call void @check(i1 %ok24, ptr @name24)
  %r25 = call i64 @loop_accumulators(i32 17, i32 2147483647)
  %ok25 = icmp eq i64 %r25, 2752561216116728
  call void @check(i1 %ok25, ptr @name25)
  %r26 = call i64 @loop_accumulators(i32 100, i32 -9)
  %ok26 = icmp eq i64 %r26, 880491836571350
  call void @check(i1 %ok26, ptr @name26)
  %r27 = call i64 @high_bytes(i32 305419896, i32 1)
  %ok27 = icmp eq i64 %r27, 1251231843
  call void @check(i1 %ok27, ptr @name27)
  %r28 = call i64 @high_bytes(i32 -1, i32 0)
  %ok28 = icmp eq i64 %r28, 4096037341
  call void @check(i1 %ok28, ptr @name28)
  %r29 = call i64 @high_bytes(i32 16711935, i32 -2147483648)
  %ok29 = icmp eq i64 %r29, 6260298204
  call void @check(i1 %ok29, ptr @name29)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
