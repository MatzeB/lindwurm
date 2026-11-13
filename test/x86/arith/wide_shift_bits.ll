; Bits of a wide integer shifted right, as the lane tests of a packed mask
; leave them: a limb of the result takes the bits its neighbor carries
; over only where a reader tells them apart, and a branch on one shifted
; bit is a `test` of its mask where an immediate holds it and a `bt` above.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @hit()

; Bit 70 of the pair of limbs is bit 6 of the high one, in its low byte.
define void @high_bit(i128 %mask) {
  %shifted = lshr i128 %mask, 70
  %bit = trunc i128 %shifted to i1
  br i1 %bit, label %yes, label %no

yes:
  tail call void @hit()
  br label %no

no:
  ret void
}

; Bit 60 lies in the low limb: no bits of the high one are read.
define void @low_bit(i128 %mask) {
  %shifted = lshr i128 %mask, 60
  %bit = trunc i128 %shifted to i1
  br i1 %bit, label %yes, label %no

yes:
  tail call void @hit()
  br label %no

no:
  ret void
}

; Four bits from bit 60 on end with the low limb, eight go on into the
; high one and keep the pair of shifts.
define i64 @nibble(i128 %mask) {
  %shifted = lshr i128 %mask, 60
  %low = trunc i128 %shifted to i4
  %wide = zext i4 %low to i64
  ret i64 %wide
}

define i64 @byte(i128 %mask) {
  %shifted = lshr i128 %mask, 60
  %low = trunc i128 %shifted to i8
  %wide = zext i8 %low to i64
  ret i64 %wide
}

; The test of a bit in a block before its branch, frozen for it.
define void @later(i64 %mask, ptr %out) {
  %shifted = lshr i64 %mask, 40
  %bit = trunc i64 %shifted to i1
  %frozen = freeze i1 %bit
  store i64 0, ptr %out, align 8
  br label %next

next:
  br i1 %frozen, label %yes, label %no

yes:
  tail call void @hit()
  br label %no

no:
  ret void
}

; Bit 20 of a word: a 32-bit immediate.
define void @word_bit(i32 %mask) {
  %shifted = lshr i32 %mask, 20
  %bit = trunc i32 %shifted to i1
  br i1 %bit, label %yes, label %no

yes:
  tail call void @hit()
  br label %no

no:
  ret void
}
