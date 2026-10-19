; Calls the functions of aggregate_arguments.ll with struct and array
; arguments and results and defines the ones its callers call. A failed
; check puts its name, and the exit status counts the failures. Linked with
; either module built by llc, it checks the ABI against LLVM's.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%Pair = type { i64, i64 }
%Mixed = type { i64, double, i32 }
%Four = type { i64, i64, i64, i64 }
%Doubles = type { double, double, double, double, double }

@name.pair_args = private constant [10 x i8] c"pair_args\00"
@name.mixed = private constant [6 x i8] c"mixed\00"
@name.four = private constant [5 x i8] c"four\00"
@name.doubles = private constant [8 x i8] c"doubles\00"
@name.array = private constant [6 x i8] c"array\00"
@name.call_pair_args = private constant [15 x i8] c"call_pair_args\00"
@name.call_mixed = private constant [11 x i8] c"call_mixed\00"
@name.call_four = private constant [10 x i8] c"call_four\00"
@name.call_doubles = private constant [13 x i8] c"call_doubles\00"
@name.call_array = private constant [11 x i8] c"call_array\00"

declare i32 @puts(ptr)
declare i64 @pair_args(%Pair, [2 x i32], i64, i64, i64, %Pair)
declare double @mixed(%Mixed, double)
declare %Four @four(i64)
declare %Doubles @doubles(double)
declare [5 x i32] @array(i32)
declare i64 @call_pair_args()
declare double @call_mixed()
declare i64 @call_four(i64)
declare double @call_doubles(double)
declare i32 @call_array(i32)

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 @puts(ptr %name)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

; s.0 + 10 s.1 + 100 a.0 + 1000 a.1 + 10000 t.0 + 100000 t.1, or -1 where
; x, y, z are not zero.
define i64 @check_pair_args(%Pair %s, [2 x i32] %a, i64 %x, i64 %y, i64 %z, %Pair %t) {
  %s0 = extractvalue %Pair %s, 0
  %s1 = extractvalue %Pair %s, 1
  %a0 = extractvalue [2 x i32] %a, 0
  %a1 = extractvalue [2 x i32] %a, 1
  %t0 = extractvalue %Pair %t, 0
  %t1 = extractvalue %Pair %t, 1
  %w0 = sext i32 %a0 to i64
  %w1 = sext i32 %a1 to i64
  %m1 = mul i64 %s1, 10
  %m2 = mul i64 %w0, 100
  %m3 = mul i64 %w1, 1000
  %m4 = mul i64 %t0, 10000
  %m5 = mul i64 %t1, 100000
  %r1 = add i64 %s0, %m1
  %r2 = add i64 %r1, %m2
  %r3 = add i64 %r2, %m3
  %r4 = add i64 %r3, %m4
  %r5 = add i64 %r4, %m5
  %o1 = or i64 %x, %y
  %o2 = or i64 %o1, %z
  %zero = icmp eq i64 %o2, 0
  %r = select i1 %zero, i64 %r5, i64 -1
  ret i64 %r
}

; m.0 + m.1 + m.2 + d.
define double @check_mixed(%Mixed %m, double %d) {
  %m0 = extractvalue %Mixed %m, 0
  %m1 = extractvalue %Mixed %m, 1
  %m2 = extractvalue %Mixed %m, 2
  %f0 = sitofp i64 %m0 to double
  %f2 = sitofp i32 %m2 to double
  %s0 = fadd double %f0, %m1
  %s1 = fadd double %s0, %f2
  %s2 = fadd double %s1, %d
  ret double %s2
}

; x, 2 x, 3 x, 4 x.
define %Four @check_four(i64 %x) {
  %x2 = mul i64 %x, 2
  %x3 = mul i64 %x, 3
  %x4 = mul i64 %x, 4
  %a = insertvalue %Four poison, i64 %x, 0
  %b = insertvalue %Four %a, i64 %x2, 1
  %c = insertvalue %Four %b, i64 %x3, 2
  %e = insertvalue %Four %c, i64 %x4, 3
  ret %Four %e
}

; d + 1 to d + 5.
define %Doubles @check_doubles(double %d) {
  %d1 = fadd double %d, 1.0
  %d2 = fadd double %d, 2.0
  %d3 = fadd double %d, 3.0
  %d4 = fadd double %d, 4.0
  %d5 = fadd double %d, 5.0
  %a = insertvalue %Doubles poison, double %d1, 0
  %b = insertvalue %Doubles %a, double %d2, 1
  %c = insertvalue %Doubles %b, double %d3, 2
  %e = insertvalue %Doubles %c, double %d4, 3
  %f = insertvalue %Doubles %e, double %d5, 4
  ret %Doubles %f
}

; x, x + 1, x + 2, x + 3, x + 4.
define [5 x i32] @check_array(i32 %x) {
  %x1 = add i32 %x, 1
  %x2 = add i32 %x, 2
  %x3 = add i32 %x, 3
  %x4 = add i32 %x, 4
  %a = insertvalue [5 x i32] poison, i32 %x, 0
  %b = insertvalue [5 x i32] %a, i32 %x1, 1
  %c = insertvalue [5 x i32] %b, i32 %x2, 2
  %e = insertvalue [5 x i32] %c, i32 %x3, 3
  %f = insertvalue [5 x i32] %e, i32 %x4, 4
  ret [5 x i32] %f
}

define i32 @main() {
  %s0 = insertvalue %Pair poison, i64 1, 0
  %s = insertvalue %Pair %s0, i64 2, 1
  %a0 = insertvalue [2 x i32] poison, i32 3, 0
  %a = insertvalue [2 x i32] %a0, i32 4, 1
  %t0 = insertvalue %Pair poison, i64 5, 0
  %t = insertvalue %Pair %t0, i64 6, 1
  %r1 = call i64 @pair_args(%Pair %s, [2 x i32] %a, i64 0, i64 0, i64 0, %Pair %t)
  %ok1 = icmp eq i64 %r1, 654321
  %f1 = call i32 @check(ptr @name.pair_args, i1 %ok1, i32 0)
  %m0 = insertvalue %Mixed poison, i64 1, 0
  %m1 = insertvalue %Mixed %m0, double 2.5, 1
  %m = insertvalue %Mixed %m1, i32 3, 2
  %r2 = call double @mixed(%Mixed %m, double 4.0)
  %ok2 = fcmp oeq double %r2, 10.5
  %f2 = call i32 @check(ptr @name.mixed, i1 %ok2, i32 %f1)
  %r3 = call %Four @four(i64 10)
  %r30 = extractvalue %Four %r3, 0
  %r33 = extractvalue %Four %r3, 3
  %ok3a = icmp eq i64 %r30, 10
  %ok3b = icmp eq i64 %r33, 13
  %ok3 = and i1 %ok3a, %ok3b
  %f3 = call i32 @check(ptr @name.four, i1 %ok3, i32 %f2)
  %r4 = call %Doubles @doubles(double 1.5)
  %r41 = extractvalue %Doubles %r4, 1
  %r42 = extractvalue %Doubles %r4, 4
  %ok4a = fcmp oeq double %r41, 3.0
  %ok4b = fcmp oeq double %r42, 7.5
  %ok4 = and i1 %ok4a, %ok4b
  %f4 = call i32 @check(ptr @name.doubles, i1 %ok4, i32 %f3)
  %r5 = call [5 x i32] @array(i32 7)
  %r50 = extractvalue [5 x i32] %r5, 0
  %r52 = extractvalue [5 x i32] %r5, 2
  %r54 = extractvalue [5 x i32] %r5, 4
  %ok5a = icmp eq i32 %r50, 7
  %ok5b = icmp eq i32 %r52, 3
  %ok5c = icmp eq i32 %r54, 12
  %ok5d = and i1 %ok5a, %ok5b
  %ok5 = and i1 %ok5d, %ok5c
  %f5 = call i32 @check(ptr @name.array, i1 %ok5, i32 %f4)
  %r6 = call i64 @call_pair_args()
  %ok6 = icmp eq i64 %r6, 654321
  %f6 = call i32 @check(ptr @name.call_pair_args, i1 %ok6, i32 %f5)
  %r7 = call double @call_mixed()
  %ok7 = fcmp oeq double %r7, 10.5
  %f7 = call i32 @check(ptr @name.call_mixed, i1 %ok7, i32 %f6)
  %r8 = call i64 @call_four(i64 3)
  %ok8 = icmp eq i64 %r8, 30
  %f8 = call i32 @check(ptr @name.call_four, i1 %ok8, i32 %f7)
  %r9 = call double @call_doubles(double 1.0)
  %ok9 = fcmp oeq double %r9, 20.0
  %f9 = call i32 @check(ptr @name.call_doubles, i1 %ok9, i32 %f8)
  %r10 = call i32 @call_array(i32 1)
  %ok10 = icmp eq i32 %r10, 54321
  %f10 = call i32 @check(ptr @name.call_array, i1 %ok10, i32 %f9)
  ret i32 %f10
}
