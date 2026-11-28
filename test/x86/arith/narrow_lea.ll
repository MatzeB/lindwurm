; Narrow arithmetic computes in its 32-bit carrier (legalization), so it
; forms a LEA as 32-bit arithmetic does; the low bits of the sum are the
; value. Extensions of the results must still define the bits above.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define signext i8 @add8(i8 signext %a, i8 signext %b) {
  %s = add i8 %b, %a
  ret i8 %s
}

define i32 @add8_zext(i8 %a, i8 %b) {
  %s = add i8 %a, %b
  %e = zext i8 %s to i32
  ret i32 %e
}

define i32 @add16_imm_sext(i16 %a) {
  %s = add i16 %a, 300
  %e = sext i16 %s to i32
  ret i32 %e
}

define i32 @shl8_zext(i8 %a) {
  %s = shl i8 %a, 2
  %e = zext i8 %s to i32
  ret i32 %e
}

define i32 @mul8_zext(i8 %a) {
  %s = mul i8 %a, 5
  %e = zext i8 %s to i32
  ret i32 %e
}

define i32 @scaled_sum8_zext(i8 %a, i8 %b) {
  %t = shl i8 %b, 3
  %s = add i8 %a, %t
  %u = add i8 %s, -7
  %e = zext i8 %u to i32
  ret i32 %e
}

; Two bits packed as an i2, then tested: the test needs the bits above
; zero, which the LEA's operands guarantee (x86/extension_analysis.py).
define i32 @packed_pair(i32 %x, i32 %y) {
  %a = icmp ne i32 %x, 0
  %b = icmp ne i32 %y, 0
  %ai = zext i1 %a to i2
  %bi = zext i1 %b to i2
  %bs = shl i2 %bi, 1
  %p = or i2 %bs, %ai
  %e = zext i2 %p to i32
  ret i32 %e
}
