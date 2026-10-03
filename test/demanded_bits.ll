; An extension whose result is read no further than its source's width
; leaves the register as it is: whatever lies above the source's bits does
; not reach a bit anyone reads. demanded_bits_check.ll runs them, passing
; garbage above the narrow arguments.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; CRC32's table index: no `mov %esi, %esi`.
define i64 @crc_index(i64 %crc, i32 %c) {
  %z = zext i32 %c to i64
  %x = xor i64 %crc, %z
  %i = and i64 %x, 255
  ret i64 %i
}

; Through two operations to the truncation.
define i32 @truncated(i32 %a, i64 %b) {
  %z = zext i32 %a to i64
  %m = mul i64 %z, %b
  %s = sub i64 %m, %b
  %t = trunc i64 %s to i32
  ret i32 %t
}

; A narrow sum, extended and masked to its own width.
define i64 @narrow_sum(i8 %a, i8 %b, i64 %x) {
  %s = add i8 %a, %b
  %z = zext i8 %s to i64
  %o = or i64 %z, %x
  %r = and i64 %o, 255
  ret i64 %r
}

; Shifted left by 40, only the low 24 bits stay.
define i64 @shifted(i32 %a) {
  %z = zext i32 %a to i64
  %r = shl i64 %z, 40
  ret i64 %r
}

; A sign extension the same way.
define i64 @sign_masked(i32 %a, i64 %b) {
  %s = sext i32 %a to i64
  %x = add i64 %s, %b
  %r = and i64 %x, 65535
  ret i64 %r
}

; The mask keeps bit 32: the extension stays.
define i64 @wide_mask(i32 %a, i64 %b) {
  %z = zext i32 %a to i64
  %x = xor i64 %z, %b
  %r = and i64 %x, 8589934591
  ret i64 %r
}

; A right shift reads the high bits: the extension stays.
define i64 @shifted_right(i32 %a, i64 %b) {
  %z = zext i32 %a to i64
  %x = xor i64 %z, %b
  %s = lshr i64 %x, 4
  %r = and i64 %s, 255
  ret i64 %r
}

; Shifted left by 31, bit 32 of the extension still shows: it stays.
define i64 @shifted_too_little(i32 %a) {
  %z = zext i32 %a to i64
  %s = shl i64 %z, 31
  ret i64 %s
}
