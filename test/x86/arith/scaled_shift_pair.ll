target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

; GEP scales a shifted byte by its original nibble width.
define i64 @byte_offset(i8 %x) {
  %z = zext i8 %x to i64
  %s = lshr i64 %z, 4
  %r = mul nuw nsw i64 %s, 16
  ret i64 %r
}

define i32 @scaled32(i32 %x) {
  %s = lshr i32 %x, 4
  %r = mul i32 %s, 16
  ret i32 %r
}

define i64 @shifted64(i64 %x) {
  %s = lshr i64 %x, 4
  %r = shl i64 %s, 4
  ret i64 %r
}

; The old extension sees a nonnegative shifted value; the new AND can
; restore bit 31, so the rewrite must drop nneg from its fresh extension.
define i64 @extended32(i32 %x) {
  %s = lshr i32 %x, 4
  %z = zext nneg i32 %s to i64
  %r = mul nuw nsw i64 %z, 16
  ret i64 %r
}

define i64 @extended16(i16 %x) {
  %s = lshr i16 %x, 3
  %z = zext nneg i16 %s to i64
  %r = shl nuw nsw i64 %z, 3
  ret i64 %r
}

; Retained shift readers and unequal counts stay outside this fold.
define i32 @retained(i32 %x, ptr %p) {
  %s = lshr i32 %x, 4
  store i32 %s, ptr %p
  %r = mul i32 %s, 16
  ret i32 %r
}

define i32 @unequal(i32 %x) {
  %s = lshr i32 %x, 5
  %r = mul i32 %s, 16
  ret i32 %r
}
