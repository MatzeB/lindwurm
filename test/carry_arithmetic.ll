; Adding or subtracting the outcome of an unsigned comparison: `adc`/`sbb`
; of 0 or -1 on the comparison's carry, no setcc, movzx and add.
; carry_arithmetic_check.ll runs them.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; adc $0
define i64 @add_ult(i64 %a, i64 %b, i64 %x) {
  %c = icmp ult i64 %a, %b
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; sbb $-1
define i64 @add_uge(i64 %a, i64 %b, i64 %x) {
  %c = icmp uge i64 %a, %b
  %e = zext i1 %c to i64
  %r = add i64 %e, %x
  ret i64 %r
}

; Operands swapped: adc $0
define i64 @add_ugt(i64 %a, i64 %b, i64 %x) {
  %c = icmp ugt i64 %a, %b
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; Operands swapped: sbb $-1
define i64 @add_ule(i64 %a, i64 %b, i64 %x) {
  %c = icmp ule i64 %a, %b
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; a >u 7 is a >=u 8: sbb $-1
define i64 @add_ugt_constant(i64 %a, i64 %x) {
  %c = icmp ugt i64 %a, 7
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; a <=u 7 is a <u 8: adc $0
define i64 @add_ule_constant(i64 %a, i64 %x) {
  %c = icmp ule i64 %a, 7
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; The next constant does not fit a 64-bit compare: setcc as before.
define i64 @add_ugt_wide_constant(i64 %a, i64 %x) {
  %c = icmp ugt i64 %a, 2147483647
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; a == 0 is a <u 1: adc $0
define i64 @add_eq_zero(i64 %a, i64 %x) {
  %c = icmp eq i64 %a, 0
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; sbb $-1
define i64 @add_ne_zero(i64 %a, i64 %x) {
  %c = icmp ne i64 %a, 0
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; sbb $0
define i64 @sub_ult(i64 %a, i64 %b, i64 %x) {
  %c = icmp ult i64 %a, %b
  %e = zext i1 %c to i64
  %r = sub i64 %x, %e
  ret i64 %r
}

; adc $-1
define i64 @sub_uge(i64 %a, i64 %b, i64 %x) {
  %c = icmp uge i64 %a, %b
  %e = zext i1 %c to i64
  %r = sub i64 %x, %e
  ret i64 %r
}

; Adding the sign extension takes the condition away: sbb $0
define i64 @add_sext_ult(i64 %a, i64 %b, i64 %x) {
  %c = icmp ult i64 %a, %b
  %e = sext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; adc $0
define i64 @sub_sext_ult(i64 %a, i64 %b, i64 %x) {
  %c = icmp ult i64 %a, %b
  %e = sext i1 %c to i64
  %r = sub i64 %x, %e
  ret i64 %r
}

; adc $-1
define i64 @add_sext_uge(i64 %a, i64 %b, i64 %x) {
  %c = icmp uge i64 %a, %b
  %e = sext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; 32 bits: adcl $0
define i32 @add_ult_32(i32 %a, i32 %b, i32 %x) {
  %c = icmp ult i32 %a, %b
  %e = zext i1 %c to i32
  %r = add i32 %x, %e
  ret i32 %r
}

; A comparison of bytes, a 32-bit sum
define i32 @add_ult_8(i8 %a, i8 %b, i32 %x) {
  %c = icmp ult i8 %a, %b
  %e = zext i1 %c to i32
  %r = add i32 %x, %e
  ret i32 %r
}

; A narrow sum is done in 32 bits.
define i16 @add_ult_16(i64 %a, i64 %b, i16 %x) {
  %c = icmp ult i64 %a, %b
  %e = zext i1 %c to i16
  %r = add i16 %x, %e
  ret i16 %r
}

; Advancing a pointer by the outcome, as huffbench's decoder does: adc $0
define ptr @advance(ptr %p, i64 %a) {
  %c = icmp ult i64 %a, 2
  %e = zext i1 %c to i64
  %r = getelementptr inbounds i8, ptr %p, i64 %e
  ret ptr %r
}

; The comparison's flags also feed a select.
define i64 @shared_flags(i64 %a, i64 %x, ptr %out) {
  %c = icmp ult i64 %a, 2
  %h = lshr i64 %a, 1
  %s = select i1 %c, i64 128, i64 %h
  store i64 %s, ptr %out
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; Signed comparisons do not say their outcome in the carry: setcc.
define i64 @add_slt(i64 %a, i64 %b, i64 %x) {
  %c = icmp slt i64 %a, %b
  %e = zext i1 %c to i64
  %r = add i64 %x, %e
  ret i64 %r
}

; The extension has another use: setcc.
define i64 @add_shared_zext(i64 %a, i64 %b, i64 %x, ptr %out) {
  %c = icmp ult i64 %a, %b
  %e = zext i1 %c to i64
  store i64 %e, ptr %out
  %r = add i64 %x, %e
  ret i64 %r
}
