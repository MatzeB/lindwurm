target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; i1 selects with a constant arm on a boolean in a register, whose
; upper bits may be anything: AND, BIC, ORR or ORN, read as a value and
; by a branch.

define i64 @and_bit(i64 %a, i64 %b) {
  %c = trunc i64 %a to i1
  %x = trunc i64 %b to i1
  %r = select i1 %c, i1 %x, i1 false
  %z = zext i1 %r to i64
  ret i64 %z
}

define i64 @and_bit_branch(i64 %a, i64 %b) {
entry:
  %c = trunc i64 %a to i1
  %x = trunc i64 %b to i1
  %r = select i1 %c, i1 %x, i1 false
  br i1 %r, label %yes, label %no
yes:
  ret i64 11
no:
  ret i64 5
}

define i64 @and_cmp(i64 %a, i64 %b) {
  %c = trunc i64 %a to i1
  %x = icmp slt i64 %b, 7
  %r = select i1 %c, i1 %x, i1 false
  %z = zext i1 %r to i64
  ret i64 %z
}

define i64 @and_cmp_branch(i64 %a, i64 %b) {
entry:
  %c = trunc i64 %a to i1
  %x = icmp slt i64 %b, 7
  %r = select i1 %c, i1 %x, i1 false
  br i1 %r, label %yes, label %no
yes:
  ret i64 11
no:
  ret i64 5
}

define i64 @bic_bit(i64 %a, i64 %b) {
  %c = trunc i64 %a to i1
  %x = trunc i64 %b to i1
  %r = select i1 %c, i1 false, i1 %x
  %z = zext i1 %r to i64
  ret i64 %z
}

define i64 @bic_bit_branch(i64 %a, i64 %b) {
entry:
  %c = trunc i64 %a to i1
  %x = trunc i64 %b to i1
  %r = select i1 %c, i1 false, i1 %x
  br i1 %r, label %yes, label %no
yes:
  ret i64 11
no:
  ret i64 5
}

define i64 @bic_cmp(i64 %a, i64 %b) {
  %c = trunc i64 %a to i1
  %x = icmp slt i64 %b, 7
  %r = select i1 %c, i1 false, i1 %x
  %z = zext i1 %r to i64
  ret i64 %z
}

define i64 @bic_cmp_branch(i64 %a, i64 %b) {
entry:
  %c = trunc i64 %a to i1
  %x = icmp slt i64 %b, 7
  %r = select i1 %c, i1 false, i1 %x
  br i1 %r, label %yes, label %no
yes:
  ret i64 11
no:
  ret i64 5
}

define i64 @orr_bit(i64 %a, i64 %b) {
  %c = trunc i64 %a to i1
  %x = trunc i64 %b to i1
  %r = select i1 %c, i1 true, i1 %x
  %z = zext i1 %r to i64
  ret i64 %z
}

define i64 @orr_bit_branch(i64 %a, i64 %b) {
entry:
  %c = trunc i64 %a to i1
  %x = trunc i64 %b to i1
  %r = select i1 %c, i1 true, i1 %x
  br i1 %r, label %yes, label %no
yes:
  ret i64 11
no:
  ret i64 5
}

define i64 @orr_cmp(i64 %a, i64 %b) {
  %c = trunc i64 %a to i1
  %x = icmp slt i64 %b, 7
  %r = select i1 %c, i1 true, i1 %x
  %z = zext i1 %r to i64
  ret i64 %z
}

define i64 @orr_cmp_branch(i64 %a, i64 %b) {
entry:
  %c = trunc i64 %a to i1
  %x = icmp slt i64 %b, 7
  %r = select i1 %c, i1 true, i1 %x
  br i1 %r, label %yes, label %no
yes:
  ret i64 11
no:
  ret i64 5
}

define i64 @orn_bit(i64 %a, i64 %b) {
  %c = trunc i64 %a to i1
  %x = trunc i64 %b to i1
  %r = select i1 %c, i1 %x, i1 true
  %z = zext i1 %r to i64
  ret i64 %z
}

define i64 @orn_bit_branch(i64 %a, i64 %b) {
entry:
  %c = trunc i64 %a to i1
  %x = trunc i64 %b to i1
  %r = select i1 %c, i1 %x, i1 true
  br i1 %r, label %yes, label %no
yes:
  ret i64 11
no:
  ret i64 5
}

define i64 @orn_cmp(i64 %a, i64 %b) {
  %c = trunc i64 %a to i1
  %x = icmp slt i64 %b, 7
  %r = select i1 %c, i1 %x, i1 true
  %z = zext i1 %r to i64
  ret i64 %z
}

define i64 @orn_cmp_branch(i64 %a, i64 %b) {
entry:
  %c = trunc i64 %a to i1
  %x = icmp slt i64 %b, 7
  %r = select i1 %c, i1 %x, i1 true
  br i1 %r, label %yes, label %no
yes:
  ret i64 11
no:
  ret i64 5
}

; An arm that its signext parameter promises sign-extended, read sign
; extended: the select keeps that promise only as a CSEL.
define i64 @and_signext(i64 %a, i1 signext %x) {
  %c = trunc i64 %a to i1
  %r = select i1 %c, i1 %x, i1 false
  %z = sext i1 %r to i64
  ret i64 %z
}

define i64 @bic_signext(i64 %a, i1 signext %x) {
  %c = trunc i64 %a to i1
  %r = select i1 %c, i1 false, i1 %x
  %z = sext i1 %r to i64
  ret i64 %z
}

define i64 @orr_signext(i64 %a, i1 signext %x) {
  %c = trunc i64 %a to i1
  %r = select i1 %c, i1 true, i1 %x
  %z = sext i1 %r to i64
  ret i64 %z
}

define i64 @orn_signext(i64 %a, i1 signext %x) {
  %c = trunc i64 %a to i1
  %r = select i1 %c, i1 %x, i1 true
  %z = sext i1 %r to i64
  ret i64 %z
}
