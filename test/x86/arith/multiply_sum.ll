target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; Multiplications by 1 + f * 2**s, f in {3, 5, 9}, s in {1, 2, 3}, become two
; LEAs: x + ((x * f) << s). 25 is 5 * 5; 17 and 23 stay imul.
define i64 @mul7(i64 %x) {
entry:
  %r = mul i64 %x, 7
  ret i64 %r
}

define i64 @mul11(i64 %x) {
entry:
  %r = mul i64 %x, 11
  ret i64 %r
}

define i32 @mul13(i32 %x) {
entry:
  %r = mul nsw i32 %x, 13
  ret i32 %r
}

define i64 @mul19(i64 %x) {
entry:
  %r = mul nuw nsw i64 %x, 19
  ret i64 %r
}

define i32 @mul21(i32 %x) {
entry:
  %r = mul i32 %x, 21
  ret i32 %r
}

define i64 @mul37(i64 %x) {
entry:
  %r = mul i64 %x, 37
  ret i64 %r
}

define i64 @mul41(i64 %x) {
entry:
  %r = mul i64 %x, 41
  ret i64 %r
}

define i16 @mul73(i16 %x) {
entry:
  %r = mul i16 %x, 73
  ret i16 %r
}

define i64 @mul25(i64 %x) {
entry:
  %r = mul i64 %x, 25
  ret i64 %r
}

define i64 @mul17(i64 %x) {
entry:
  %r = mul i64 %x, 17
  ret i64 %r
}

define i64 @mul23(i64 %x) {
entry:
  %r = mul i64 %x, 23
  ret i64 %r
}

; The carry step of a reduction modulo 2**255 - 19 (x25519's fe51): the
; carry out of the top limb, times 19, goes into the lowest one.
define i64 @carry19(i64 %top, i64 %low) {
entry:
  %carry = lshr i64 %top, 51
  %folded = mul i64 %carry, 19
  %sum = add i64 %low, %folded
  ret i64 %sum
}
