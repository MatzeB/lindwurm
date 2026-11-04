; Decoded instruction fields used as scaled offsets, `((insn >> c) & m) * s`:
; where nothing absorbs the scale, the field is shifted by c - log2(s) and
; masked already scaled, `shr $10; and $0xff0` (R_SHIFT_SCALED_FIELD_MASK in
; isel/generic_rewrite.py). An index an address scales by 2, 4 or 8 keeps
; its narrow mask, and fields without a shift, without a mask or with more
; users stay as they are.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"

; An operand register as in an interpreter's arithmetic handler: 16-byte
; slots, 8-bit field at bit 14.
define ptr @slot16(ptr %base, i32 %insn) {
  %s = lshr i32 %insn, 14
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds [16 x i8], ptr %base, i64 %z
  ret ptr %p
}

define i64 @load_slot16(ptr %base, i32 %insn) {
  %s = lshr i32 %insn, 14
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds [16 x i8], ptr %base, i64 %z
  %v = load i64, ptr %p, align 8
  ret i64 %v
}

; 9- and 16-bit fields.
define ptr @slot16_mask9(ptr %base, i32 %insn) {
  %s = lshr i32 %insn, 14
  %m = and i32 %s, 511
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds [16 x i8], ptr %base, i64 %z
  ret ptr %p
}

define ptr @slot16_mask16(ptr %base, i32 %insn) {
  %s = lshr i32 %insn, 8
  %m = and i32 %s, 65535
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds [16 x i8], ptr %base, i64 %z
  ret ptr %p
}

; 32-byte slots, and a field offset into the slot.
define ptr @slot32_member(ptr %base, i32 %insn) {
  %s = lshr i32 %insn, 6
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds [32 x i8], ptr %base, i64 %z, i64 8
  ret ptr %p
}

; The scaled field as a value.
define i64 @offset16(i32 %insn) {
  %s = lshr i32 %insn, 6
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %r = shl nuw nsw i64 %z, 4
  ret i64 %r
}

; Scaled by 8, but not for an address: nothing absorbs the shift.
define i64 @offset8(i32 %insn) {
  %s = lshr i32 %insn, 14
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %r = mul nuw nsw i64 %z, 8
  ret i64 %r
}

; In one width, without an extension.
define i32 @offset16_i32(i32 %insn) {
  %s = lshr i32 %insn, 20
  %m = and i32 %s, 63
  %r = shl nuw nsw i32 %m, 4
  ret i32 %r
}

; A field of a 64-bit word, and one whose scaled mask would not fit an
; immediate.
define i64 @offset16_i64(i64 %word) {
  %s = lshr i64 %word, 40
  %m = and i64 %s, 255
  %r = shl nuw nsw i64 %m, 4
  ret i64 %r
}

define i64 @offset16_i64_wide(i64 %word) {
  %s = lshr i64 %word, 20
  %m = and i64 %s, 268435455
  %r = shl nuw nsw i64 %m, 4
  ret i64 %r
}

; The address scales the index: the narrow mask and the scale stay.
define i64 @load_scaled8(ptr %base, i32 %insn) {
  %s = lshr i32 %insn, 14
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds i64, ptr %base, i64 %z
  %v = load i64, ptr %p, align 8
  ret i64 %v
}

define i32 @load_scaled4(ptr %base, i32 %insn) {
  %s = lshr i32 %insn, 14
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds i32, ptr %base, i64 %z
  %v = load i32, ptr %p, align 4
  ret i32 %v
}

define i16 @load_scaled2(ptr %base, i32 %insn) {
  %s = lshr i32 %insn, 14
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds i16, ptr %base, i64 %z
  %v = load i16, ptr %p, align 2
  ret i16 %v
}

; The field at the top needs no mask, the one at bit 0 no shift.
define ptr @slot16_top(ptr %base, i32 %insn) {
  %s = lshr i32 %insn, 23
  %z = zext nneg i32 %s to i64
  %p = getelementptr inbounds [16 x i8], ptr %base, i64 %z
  ret ptr %p
}

define ptr @slot16_low(ptr %base, i32 %insn) {
  %m = and i32 %insn, 255
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds [16 x i8], ptr %base, i64 %z
  ret ptr %p
}

; A shift by less than the scale leaves a smaller shift; an equal one only
; the mask.
define i64 @offset16_shift2(i32 %insn) {
  %s = lshr i32 %insn, 2
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %r = shl nuw nsw i64 %z, 4
  ret i64 %r
}

define i64 @offset16_shift4(i32 %insn) {
  %s = lshr i32 %insn, 4
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %r = shl nuw nsw i64 %z, 4
  ret i64 %r
}

; The shifted word or the field has another user: both stay.
define ptr @slot16_shared_shift(ptr %base, i32 %insn, ptr %out) {
  %s = lshr i32 %insn, 14
  store i32 %s, ptr %out, align 4
  %m = and i32 %s, 255
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds [16 x i8], ptr %base, i64 %z
  ret ptr %p
}

define ptr @slot16_shared_field(ptr %base, i32 %insn, ptr %out) {
  %s = lshr i32 %insn, 14
  %m = and i32 %s, 255
  store i32 %m, ptr %out, align 4
  %z = zext nneg i32 %m to i64
  %p = getelementptr inbounds [16 x i8], ptr %base, i64 %z
  ret ptr %p
}
