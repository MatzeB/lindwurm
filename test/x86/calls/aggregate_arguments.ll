; First-class struct and array arguments and results, for SysV x86-64: an
; aggregate passes as its members, each in the next register of its class
; or, once those are taken, on the stack, as LLVM splits it. A result
; whose members do not fit RAX, RDX, RCX and XMM0, XMM1 goes to memory the
; caller passes a pointer to first, which the callee returns in RAX (a
; third and fourth floating-point member would go to x87's ST0 and ST1). The
; callers call functions of aggregate_arguments_check.ll.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%Pair = type { i64, i64 }
%Mixed = type { i64, double, i32 }
%Four = type { i64, i64, i64, i64 }
%Doubles = type { double, double, double, double, double }

declare i64 @check_pair_args(%Pair, [2 x i32], i64, i64, i64, %Pair)
declare double @check_mixed(%Mixed, double)
declare %Four @check_four(i64)
declare %Doubles @check_doubles(double)
declare [5 x i32] @check_array(i32)

; s.0 + 10 s.1 + 100 a.0 + 1000 a.1 + 10000 t.0 + 100000 t.1: t is on the
; stack, the integer registers being taken.
define i64 @pair_args(%Pair %s, [2 x i32] %a, i64 %x, i64 %y, i64 %z, %Pair %t) {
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
  ret i64 %r5
}

; m.0 + m.1 + m.2 + d, the double members in XMM registers.
define double @mixed(%Mixed %m, double %d) {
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

; In memory: x, x + 1, x + 2, x + 3.
define %Four @four(i64 %x) {
  %x1 = add i64 %x, 1
  %x2 = add i64 %x, 2
  %x3 = add i64 %x, 3
  %a = insertvalue %Four poison, i64 %x, 0
  %b = insertvalue %Four %a, i64 %x1, 1
  %c = insertvalue %Four %b, i64 %x2, 2
  %e = insertvalue %Four %c, i64 %x3, 3
  ret %Four %e
}

; In memory, five doubles: d, 2 d, 3 d, 4 d, 5 d.
define %Doubles @doubles(double %d) {
  %d2 = fmul double %d, 2.0
  %d3 = fmul double %d, 3.0
  %d4 = fmul double %d, 4.0
  %d5 = fmul double %d, 5.0
  %a = insertvalue %Doubles poison, double %d, 0
  %b = insertvalue %Doubles %a, double %d2, 1
  %c = insertvalue %Doubles %b, double %d3, 2
  %e = insertvalue %Doubles %c, double %d4, 3
  %f = insertvalue %Doubles %e, double %d5, 4
  ret %Doubles %f
}

; In memory: x, 2, 3, 4, x + 5.
define [5 x i32] @array(i32 %x) {
  %x5 = add i32 %x, 5
  %a = insertvalue [5 x i32] poison, i32 %x, 0
  %b = insertvalue [5 x i32] %a, i32 2, 1
  %c = insertvalue [5 x i32] %b, i32 3, 2
  %e = insertvalue [5 x i32] %c, i32 4, 3
  %f = insertvalue [5 x i32] %e, i32 %x5, 4
  ret [5 x i32] %f
}

; Callers of the checker's functions.
define i64 @call_pair_args() {
  %s0 = insertvalue %Pair poison, i64 1, 0
  %s = insertvalue %Pair %s0, i64 2, 1
  %a0 = insertvalue [2 x i32] poison, i32 3, 0
  %a = insertvalue [2 x i32] %a0, i32 4, 1
  %t0 = insertvalue %Pair poison, i64 5, 0
  %t = insertvalue %Pair %t0, i64 6, 1
  %r = call i64 @check_pair_args(%Pair %s, [2 x i32] %a, i64 0, i64 0, i64 0, %Pair %t)
  ret i64 %r
}

define double @call_mixed() {
  %m0 = insertvalue %Mixed poison, i64 1, 0
  %m1 = insertvalue %Mixed %m0, double 2.5, 1
  %m = insertvalue %Mixed %m1, i32 3, 2
  %r = call double @check_mixed(%Mixed %m, double 4.0)
  ret double %r
}

; The sum of the four members.
define i64 @call_four(i64 %x) {
  %r = call %Four @check_four(i64 %x)
  %r0 = extractvalue %Four %r, 0
  %r1 = extractvalue %Four %r, 1
  %r2 = extractvalue %Four %r, 2
  %r3 = extractvalue %Four %r, 3
  %s0 = add i64 %r0, %r1
  %s1 = add i64 %s0, %r2
  %s2 = add i64 %s1, %r3
  ret i64 %s2
}

; The sum of the five members.
define double @call_doubles(double %d) {
  %r = call %Doubles @check_doubles(double %d)
  %r0 = extractvalue %Doubles %r, 0
  %r1 = extractvalue %Doubles %r, 1
  %r2 = extractvalue %Doubles %r, 2
  %r3 = extractvalue %Doubles %r, 3
  %r4 = extractvalue %Doubles %r, 4
  %s0 = fadd double %r0, %r1
  %s1 = fadd double %s0, %r2
  %s2 = fadd double %s1, %r3
  %s3 = fadd double %s2, %r4
  ret double %s3
}

; The members times 1, 10, 100, 1000, 10000.
define i32 @call_array(i32 %x) {
  %r = call [5 x i32] @check_array(i32 %x)
  %r0 = extractvalue [5 x i32] %r, 0
  %r1 = extractvalue [5 x i32] %r, 1
  %r2 = extractvalue [5 x i32] %r, 2
  %r3 = extractvalue [5 x i32] %r, 3
  %r4 = extractvalue [5 x i32] %r, 4
  %m1 = mul i32 %r1, 10
  %m2 = mul i32 %r2, 100
  %m3 = mul i32 %r3, 1000
  %m4 = mul i32 %r4, 10000
  %s1 = add i32 %r0, %m1
  %s2 = add i32 %s1, %m2
  %s3 = add i32 %s2, %m3
  %s4 = add i32 %s3, %m4
  ret i32 %s4
}
