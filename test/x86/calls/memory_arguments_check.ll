; Calls the functions of memory_arguments.ll with structs in memory and
; defines the ones its callers call, checking what arrives. A failed check
; puts its name, and the exit status counts the failures. Linked with
; either module built by llc, it checks the ABI against LLVM's.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%Big = type { i64, i64, i64 }
%S12 = type { i32, i32, i32 }
%Odd = type { i8, i16, i8, i8 }
%A16 = type { i64, i64 }
%Huge = type { [40 x i64] }
%Packed = type <{ [17 x i64], i16, i8 }>

@big = global %Big { i64 1, i64 2, i64 3 }
@s12 = global %S12 { i32 1, i32 -2, i32 3 }
@odd = global %Odd { i8 5, i16 300, i8 7, i8 9 }
@a16 = global %A16 { i64 11, i64 13 }, align 16
@huge = global %Huge zeroinitializer
@packed = global %Packed <{ [17 x i64] [i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8, i64 9, i64 10, i64 11, i64 12, i64 13, i64 14, i64 15, i64 16, i64 17], i16 300, i8 7 }>

@name.sum_big = private constant [8 x i8] c"sum_big\00"
@name.clobber_big = private constant [12 x i8] c"clobber_big\00"
@name.clobber_kept = private constant [13 x i8] c"clobber_kept\00"
@name.after_registers = private constant [16 x i8] c"after_registers\00"
@name.odd_and_aligned = private constant [16 x i8] c"odd_and_aligned\00"
@name.sum_huge = private constant [9 x i8] c"sum_huge\00"
@name.make_big = private constant [9 x i8] c"make_big\00"
@name.make_big_rax = private constant [13 x i8] c"make_big_rax\00"
@name.call_big = private constant [9 x i8] c"call_big\00"
@name.call_after_registers = private constant [21 x i8] c"call_after_registers\00"
@name.call_huge = private constant [10 x i8] c"call_huge\00"
@name.call_make = private constant [10 x i8] c"call_make\00"
@name.forward_make = private constant [13 x i8] c"forward_make\00"
@name.call_packed = private constant [12 x i8] c"call_packed\00"

declare i32 @puts(ptr)
declare i64 @sum_big(i64, ptr byval(%Big) align 8)
declare i64 @clobber_big(ptr byval(%Big) align 8)
declare i64 @after_registers(i64, i64, i64, i64, i64, i64, ptr byval(%S12) align 4, i64)
declare i64 @odd_and_aligned(i64, i64, i64, i64, i64, i64, i64, ptr byval(%Odd), ptr byval(%A16) align 16)
declare i64 @sum_huge(ptr byval(%Huge) align 8, double)
; Defined with sret, which SysV returns in RAX.
declare ptr @make_big(ptr, i64)
declare i64 @call_big(ptr)
declare i64 @call_after_registers(ptr)
declare i64 @call_huge(ptr)
declare i64 @call_make(i64)
declare ptr @forward_make(ptr, i64)
declare i64 @call_packed(ptr)

; The sum of the 17 quadwords, 1000 times the i16, 100000 times the i8 and
; 10000000 times x.
define i64 @check_packed(ptr byval(%Packed) %p, i64 %x) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %add, %loop ]
  %q = getelementptr inbounds i64, ptr %p, i64 %i
  %v = load i64, ptr %q, align 1
  %add = add i64 %sum, %v
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 17
  br i1 %done, label %exit, label %loop
exit:
  %ph = getelementptr inbounds i8, ptr %p, i64 136
  %h = load i16, ptr %ph, align 1
  %pb = getelementptr inbounds i8, ptr %p, i64 138
  %b = load i8, ptr %pb, align 1
  %hw = zext i16 %h to i64
  %bw = zext i8 %b to i64
  %ht = mul i64 %hw, 1000
  %bt = mul i64 %bw, 100000
  %xt = mul i64 %x, 10000000
  %s1 = add i64 %add, %ht
  %s2 = add i64 %s1, %bt
  %s3 = add i64 %s2, %xt
  ret i64 %s3
}

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 @puts(ptr %name)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

; 1000 a + 100 b.0 + 10 b.1 + b.2.
define i64 @check_big(i64 %a, ptr byval(%Big) align 8 %b) {
  %m0 = load i64, ptr %b
  %p1 = getelementptr inbounds i8, ptr %b, i64 8
  %m1 = load i64, ptr %p1
  %p2 = getelementptr inbounds i8, ptr %b, i64 16
  %m2 = load i64, ptr %p2
  %t0 = mul i64 %a, 1000
  %t1 = mul i64 %m0, 100
  %t2 = mul i64 %m1, 10
  %s0 = add i64 %t0, %t1
  %s1 = add i64 %s0, %t2
  %s2 = add i64 %s1, %m2
  ret i64 %s2
}

; s.0 + 10 s.1 + 100 s.2 + 1000 x, or -1 where r1 to r6 are not 1 to 6.
define i64 @check_after_registers(i64 %r1, i64 %r2, i64 %r3, i64 %r4, i64 %r5, i64 %r6, ptr byval(%S12) align 4 %s, i64 %x) {
  %c1 = icmp eq i64 %r1, 1
  %c2 = icmp eq i64 %r2, 2
  %c3 = icmp eq i64 %r3, 3
  %c4 = icmp eq i64 %r4, 4
  %c5 = icmp eq i64 %r5, 5
  %c6 = icmp eq i64 %r6, 6
  %a1 = and i1 %c1, %c2
  %a2 = and i1 %a1, %c3
  %a3 = and i1 %a2, %c4
  %a4 = and i1 %a3, %c5
  %a5 = and i1 %a4, %c6
  %m0 = load i32, ptr %s
  %p1 = getelementptr inbounds i8, ptr %s, i64 4
  %m1 = load i32, ptr %p1
  %p2 = getelementptr inbounds i8, ptr %s, i64 8
  %m2 = load i32, ptr %p2
  %w0 = sext i32 %m0 to i64
  %w1 = sext i32 %m1 to i64
  %w2 = sext i32 %m2 to i64
  %t1 = mul i64 %w1, 10
  %t2 = mul i64 %w2, 100
  %t3 = mul i64 %x, 1000
  %s0 = add i64 %w0, %t1
  %s1 = add i64 %s0, %t2
  %s2 = add i64 %s1, %t3
  %r = select i1 %a5, i64 %s2, i64 -1
  ret i64 %r
}

; The sum of the 40 members and d converted.
define i64 @check_huge(ptr byval(%Huge) align 8 %h, double %d) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %add, %loop ]
  %p = getelementptr inbounds i64, ptr %h, i64 %i
  %v = load i64, ptr %p
  %add = add i64 %sum, %v
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 40
  br i1 %done, label %exit, label %loop
exit:
  %di = fptosi double %d to i64
  %r = add i64 %add, %di
  ret i64 %r
}

; Fills the struct with 2 x, 3 x, 4 x.
define void @check_make(ptr sret(%Big) align 8 %out, i64 %x) {
  %x0 = mul i64 %x, 2
  store i64 %x0, ptr %out
  %p1 = getelementptr inbounds i8, ptr %out, i64 8
  %x1 = mul i64 %x, 3
  store i64 %x1, ptr %p1
  %p2 = getelementptr inbounds i8, ptr %out, i64 16
  %x2 = mul i64 %x, 4
  store i64 %x2, ptr %p2
  ret void
}

define i32 @main() {
entry:
  br label %fill
fill:
  %i = phi i64 [ 0, %entry ], [ %next, %fill ]
  %p = getelementptr inbounds i64, ptr @huge, i64 %i
  %value = add i64 %i, 1
  store i64 %value, ptr %p
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 40
  br i1 %done, label %run, label %fill
run:
  %r1 = call i64 @sum_big(i64 10, ptr byval(%Big) align 8 @big)
  %ok1 = icmp eq i64 %r1, 16
  %f1 = call i32 @check(ptr @name.sum_big, i1 %ok1, i32 0)
  %r2 = call i64 @clobber_big(ptr byval(%Big) align 8 @big)
  %ok2 = icmp eq i64 %r2, 1
  %f2 = call i32 @check(ptr @name.clobber_big, i1 %ok2, i32 %f1)
  %kept = load i64, ptr @big
  %ok3 = icmp eq i64 %kept, 1
  %f3 = call i32 @check(ptr @name.clobber_kept, i1 %ok3, i32 %f2)
  %r4 = call i64 @after_registers(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, ptr byval(%S12) align 4 @s12, i64 4)
  %ok4 = icmp eq i64 %r4, 4281
  %f4 = call i32 @check(ptr @name.after_registers, i1 %ok4, i32 %f3)
  %r5 = call i64 @odd_and_aligned(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 3, ptr byval(%Odd) @odd, ptr byval(%A16) align 16 @a16)
  %ok5 = icmp eq i64 %r5, 816
  %f5 = call i32 @check(ptr @name.odd_and_aligned, i1 %ok5, i32 %f4)
  %r6 = call i64 @sum_huge(ptr byval(%Huge) align 8 @huge, double 2.0)
  %ok6 = icmp eq i64 %r6, 822
  %f6 = call i32 @check(ptr @name.sum_huge, i1 %ok6, i32 %f5)
  %s = alloca %Big, align 8
  %returned = call ptr @make_big(ptr %s, i64 5)
  %ok7 = icmp eq ptr %returned, %s
  %f7 = call i32 @check(ptr @name.make_big_rax, i1 %ok7, i32 %f6)
  %m0 = load i64, ptr %s
  %pm2 = getelementptr inbounds i8, ptr %s, i64 16
  %m2 = load i64, ptr %pm2
  %ok8a = icmp eq i64 %m0, 5
  %ok8b = icmp eq i64 %m2, 7
  %ok8 = and i1 %ok8a, %ok8b
  %f8 = call i32 @check(ptr @name.make_big, i1 %ok8, i32 %f7)
  %r9 = call i64 @call_big(ptr @big)
  %ok9 = icmp eq i64 %r9, 7123
  %f9 = call i32 @check(ptr @name.call_big, i1 %ok9, i32 %f8)
  %r10 = call i64 @call_after_registers(ptr @s12)
  %ok10 = icmp eq i64 %r10, 9281
  %f10 = call i32 @check(ptr @name.call_after_registers, i1 %ok10, i32 %f9)
  %r11 = call i64 @call_huge(ptr @huge)
  %ok11 = icmp eq i64 %r11, 825
  %f11 = call i32 @check(ptr @name.call_huge, i1 %ok11, i32 %f10)
  %r12 = call i64 @call_make(i64 3)
  %ok12 = icmp eq i64 %r12, 12
  %f12 = call i32 @check(ptr @name.call_make, i1 %ok12, i32 %f11)
  %t = alloca %Big, align 8
  %forwarded = call ptr @forward_make(ptr %t, i64 2)
  %pt2 = getelementptr inbounds i8, ptr %t, i64 16
  %t2 = load i64, ptr %pt2
  %ok13a = icmp eq ptr %forwarded, %t
  %ok13b = icmp eq i64 %t2, 8
  %ok13 = and i1 %ok13a, %ok13b
  %f13 = call i32 @check(ptr @name.forward_make, i1 %ok13, i32 %f12)
  %r14 = call i64 @call_packed(ptr @packed)
  %ok14 = icmp eq i64 %r14, 31000153
  %f14 = call i32 @check(ptr @name.call_packed, i1 %ok14, i32 %f13)
  ret i32 %f14
}
