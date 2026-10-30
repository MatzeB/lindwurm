; Narrow results with dirty upper bits, computed from comparisons, through
; tail calls and in fastcc functions, for each width and extension attribute.
; Compiled by llpc or by llc and called from narrow_returns_check.ll compiled
; by either: the bits above an i8 or i16 result, and above bit 7 of an i1
; one, are the callee's to leave as they are; zeroext and signext make an i1
; result 0/1 or 0/-1 in AL, as LLVM's getTypeForExtReturn says.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"


define   i1 @dirty_i1_plain(i32 %x) {
  %t = trunc i32 %x to i1
  ret i1 %t
}

define fastcc  i1 @dirty_i1_plain_fast(i32 %x) {
  %t = trunc i32 %x to i1
  ret i1 %t
}

define  i1 @less_i1_plain_cmp(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  ret i1 %c
}

define  zeroext i1 @dirty_i1_zeroext(i32 %x) {
  %t = trunc i32 %x to i1
  ret i1 %t
}

define fastcc zeroext i1 @dirty_i1_zeroext_fast(i32 %x) {
  %t = trunc i32 %x to i1
  ret i1 %t
}

define zeroext i1 @less_i1_zeroext_cmp(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  ret i1 %c
}

define  signext i1 @dirty_i1_signext(i32 %x) {
  %t = trunc i32 %x to i1
  ret i1 %t
}

define fastcc signext i1 @dirty_i1_signext_fast(i32 %x) {
  %t = trunc i32 %x to i1
  ret i1 %t
}

define signext i1 @less_i1_signext_cmp(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  ret i1 %c
}

define   i8 @dirty_i8_plain(i32 %x) {
  %t = trunc i32 %x to i8
  ret i8 %t
}

define fastcc  i8 @dirty_i8_plain_fast(i32 %x) {
  %t = trunc i32 %x to i8
  ret i8 %t
}

define  i8 @less_i8_plain_zext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = zext i1 %c to i8
  ret i8 %r
}

define  i8 @less_i8_plain_sext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = sext i1 %c to i8
  ret i8 %r
}

define  zeroext i8 @dirty_i8_zeroext(i32 %x) {
  %t = trunc i32 %x to i8
  ret i8 %t
}

define fastcc zeroext i8 @dirty_i8_zeroext_fast(i32 %x) {
  %t = trunc i32 %x to i8
  ret i8 %t
}

define zeroext i8 @less_i8_zeroext_zext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = zext i1 %c to i8
  ret i8 %r
}

define zeroext i8 @less_i8_zeroext_sext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = sext i1 %c to i8
  ret i8 %r
}

define  signext i8 @dirty_i8_signext(i32 %x) {
  %t = trunc i32 %x to i8
  ret i8 %t
}

define fastcc signext i8 @dirty_i8_signext_fast(i32 %x) {
  %t = trunc i32 %x to i8
  ret i8 %t
}

define signext i8 @less_i8_signext_zext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = zext i1 %c to i8
  ret i8 %r
}

define signext i8 @less_i8_signext_sext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = sext i1 %c to i8
  ret i8 %r
}

define   i16 @dirty_i16_plain(i32 %x) {
  %t = trunc i32 %x to i16
  ret i16 %t
}

define fastcc  i16 @dirty_i16_plain_fast(i32 %x) {
  %t = trunc i32 %x to i16
  ret i16 %t
}

define  i16 @less_i16_plain_zext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = zext i1 %c to i16
  ret i16 %r
}

define  i16 @less_i16_plain_sext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = sext i1 %c to i16
  ret i16 %r
}

define  zeroext i16 @dirty_i16_zeroext(i32 %x) {
  %t = trunc i32 %x to i16
  ret i16 %t
}

define fastcc zeroext i16 @dirty_i16_zeroext_fast(i32 %x) {
  %t = trunc i32 %x to i16
  ret i16 %t
}

define zeroext i16 @less_i16_zeroext_zext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = zext i1 %c to i16
  ret i16 %r
}

define zeroext i16 @less_i16_zeroext_sext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = sext i1 %c to i16
  ret i16 %r
}

define  signext i16 @dirty_i16_signext(i32 %x) {
  %t = trunc i32 %x to i16
  ret i16 %t
}

define fastcc signext i16 @dirty_i16_signext_fast(i32 %x) {
  %t = trunc i32 %x to i16
  ret i16 %t
}

define signext i16 @less_i16_signext_zext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = zext i1 %c to i16
  ret i16 %r
}

define signext i16 @less_i16_signext_sext(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = sext i1 %c to i16
  ret i16 %r
}

define zeroext i1 @double_ogt_zeroext(double %a, double %b) {
  %c = fcmp ogt double %a, %b
  ret i1 %c
}

define signext i1 @double_ogt_signext(double %a, double %b) {
  %c = fcmp ogt double %a, %b
  ret i1 %c
}

define zeroext i1 @double_oeq_zeroext(double %a, double %b) {
  %c = fcmp oeq double %a, %b
  ret i1 %c
}

define signext i1 @double_oeq_signext(double %a, double %b) {
  %c = fcmp oeq double %a, %b
  ret i1 %c
}

define zeroext i1 @double_une_zeroext(double %a, double %b) {
  %c = fcmp une double %a, %b
  ret i1 %c
}

define signext i1 @double_une_signext(double %a, double %b) {
  %c = fcmp une double %a, %b
  ret i1 %c
}

define  i8 @tail_dirty_i8_plain(i32 %x) {
  %r = tail call  i8 @dirty_i8_plain(i32 %x)
  ret i8 %r
}

define zeroext i1 @tail_dirty_i1_zeroext(i32 %x) {
  %r = tail call zeroext i1 @dirty_i1_zeroext(i32 %x)
  ret i1 %r
}

define signext i16 @tail_dirty_i16_signext(i32 %x) {
  %r = tail call signext i16 @dirty_i16_signext(i32 %x)
  ret i16 %r
}

define zeroext i1 @tail_less_i1_zeroext_cmp(i32 %a, i32 %b) {
  %r = tail call zeroext i1 @less_i1_zeroext_cmp(i32 %a, i32 %b)
  ret i1 %r
}
