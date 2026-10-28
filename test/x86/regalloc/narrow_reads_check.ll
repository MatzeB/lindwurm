; Execution checker for narrow_reads.ll, compiled by cg_test.py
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

declare i64 @trunc_across(i64, i64)
declare i64 @phi_loop(i32, i64)
declare i64 @narrow_args(i32, i32, i32, i32, i32, i64)
declare i64 @invariants(i32, i64)
declare i64 @byte_fields(i64)
declare i64 @diamond(i1, i64)

@name0 = private constant [21 x i8] c"trunc_across 0x1 0x2\00"
@name1 = private constant [50 x i8] c"trunc_across 0xffffffffffffffff 0x123456789abcdef\00"
@name2 = private constant [43 x i8] c"trunc_across 0x7fffffff 0x8000000000000000\00"
@name3 = private constant [36 x i8] c"trunc_across 0x3 0xffffffffffffffb3\00"
@name4 = private constant [17 x i8] c"phi_loop 0x1 0x5\00"
@name5 = private constant [32 x i8] c"phi_loop 0x7 0xffffffffffffffff\00"
@name6 = private constant [27 x i8] c"phi_loop 0x64 0x1234567890\00"
@name7 = private constant [33 x i8] c"phi_loop 0x21 0x7fffffffffffffff\00"
@name8 = private constant [36 x i8] c"narrow_args 0x1 0x2 0x3 0x4 0x5 0x6\00"
@name9 = private constant [103 x i8] c"narrow_args 0xffffffffffffffff 0xfffffffffffffffe 0x7fffffff 0xffffffff80000000 0x9 0xffffffffffffffff\00"
@name10 = private constant [79 x i8] c"narrow_args 0x3039 0x10932 0xfffffffffffffffd 0x4 0x40000000 0x102030405060708\00"
@name11 = private constant [19 x i8] c"invariants 0x1 0x0\00"
@name12 = private constant [34 x i8] c"invariants 0x5 0xffffffffffffffff\00"
@name13 = private constant [35 x i8] c"invariants 0x40 0x1f2e3d4c5b6a7988\00"
@name14 = private constant [16 x i8] c"byte_fields 0x0\00"
@name15 = private constant [31 x i8] c"byte_fields 0xffffffffffffffff\00"
@name16 = private constant [30 x i8] c"byte_fields 0xf0f0f0f0f0f0f0f\00"
@name17 = private constant [16 x i8] c"diamond 0x1 0x3\00"
@name18 = private constant [16 x i8] c"diamond 0x0 0x3\00"
@name19 = private constant [31 x i8] c"diamond 0x1 0xfffffffedcba9877\00"
@name20 = private constant [31 x i8] c"diamond 0x0 0x7fffffff00000001\00"

define i32 @main() {
  %r0 = call i64 @trunc_across(i64 1, i64 2)
  %ok0 = icmp eq i64 %r0, -9117330049297512462
  call void @check(i1 %ok0, ptr @name0)
  %r1 = call i64 @trunc_across(i64 -1, i64 81985529216486895)
  %ok1 = icmp eq i64 %r1, -7103217667089202052
  call void @check(i1 %ok1, ptr @name1)
  %r2 = call i64 @trunc_across(i64 2147483647, i64 -9223372036854775808)
  %ok2 = icmp eq i64 %r2, 1498264376814110130
  call void @check(i1 %ok2, ptr @name2)
  %r3 = call i64 @trunc_across(i64 3, i64 -77)
  %ok3 = icmp eq i64 %r3, 8905246076259443764
  call void @check(i1 %ok3, ptr @name3)
  %r4 = call i64 @phi_loop(i32 1, i64 5)
  %ok4 = icmp eq i64 %r4, 3122722
  call void @check(i1 %ok4, ptr @name4)
  %r5 = call i64 @phi_loop(i32 7, i64 -1)
  %ok5 = icmp eq i64 %r5, 7745862105842
  call void @check(i1 %ok5, ptr @name5)
  %r6 = call i64 @phi_loop(i32 100, i64 78187493520)
  %ok6 = icmp eq i64 %r6, 8019124113918026932
  call void @check(i1 %ok6, ptr @name6)
  %r7 = call i64 @phi_loop(i32 33, i64 9223372036854775807)
  %ok7 = icmp eq i64 %r7, -5151335048732082228
  call void @check(i1 %ok7, ptr @name7)
  %r8 = call i64 @narrow_args(i32 1, i32 2, i32 3, i32 4, i32 5, i64 6)
  %ok8 = icmp eq i64 %r8, 235902242484
  call void @check(i1 %ok8, ptr @name8)
  %r9 = call i64 @narrow_args(i32 -1, i32 -2, i32 2147483647, i32 -2147483648, i32 9, i64 -1)
  %ok9 = icmp eq i64 %r9, 227196511843
  call void @check(i1 %ok9, ptr @name9)
  %r10 = call i64 @narrow_args(i32 12345, i32 67890, i32 -3, i32 4, i32 1073741824, i64 72623859790382856)
  %ok10 = icmp eq i64 %r10, 72624059694904249
  call void @check(i1 %ok10, ptr @name10)
  %r11 = call i64 @invariants(i32 1, i64 0)
  %ok11 = icmp eq i64 %r11, -5136730790576732805
  call void @check(i1 %ok11, ptr @name11)
  %r12 = call i64 @invariants(i32 5, i64 -1)
  %ok12 = icmp eq i64 %r12, -5136730787885444536
  call void @check(i1 %ok12, ptr @name12)
  %r13 = call i64 @invariants(i32 64, i64 2246800662264969608)
  %ok13 = icmp eq i64 %r13, 1603671198506724579
  call void @check(i1 %ok13, ptr @name13)
  %r14 = call i64 @byte_fields(i64 0)
  %ok14 = icmp eq i64 %r14, 4848340563136494
  call void @check(i1 %ok14, ptr @name14)
  %r15 = call i64 @byte_fields(i64 -1)
  %ok15 = icmp eq i64 %r15, -3977261863169266
  call void @check(i1 %ok15, ptr @name15)
  %r16 = call i64 @byte_fields(i64 1085102592571150095)
  %ok16 = icmp eq i64 %r16, 1089829322224352526
  call void @check(i1 %ok16, ptr @name16)
  %r17 = call i64 @diamond(i1 1, i64 3)
  %ok17 = icmp eq i64 %r17, 504616512
  call void @check(i1 %ok17, ptr @name17)
  %r18 = call i64 @diamond(i1 0, i64 3)
  %ok18 = icmp eq i64 %r18, -7615392841152080320
  call void @check(i1 %ok18, ptr @name18)
  %r19 = call i64 @diamond(i1 1, i64 -4886718345)
  %ok19 = icmp eq i64 %r19, 3310661840
  call void @check(i1 %ok19, ptr @name19)
  %r20 = call i64 @diamond(i1 0, i64 9223372032559808513)
  %ok20 = icmp eq i64 %r20, -7615392815382276520
  call void @check(i1 %ok20, ptr @name20)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
