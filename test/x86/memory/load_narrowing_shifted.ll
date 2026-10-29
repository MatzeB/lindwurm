; A right shift of a load by whole bytes reads just the bytes it brings down
; where its users read no more of them. Other readers of the load, shifts by
; a part of a byte, volatile loads and shifts that leave too few bytes keep
; the access.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

; zlib's put_short: the second byte of the bit buffer.
define void @high_byte(ptr %p, ptr %out) {
  %v = load i16, ptr %p, align 2
  %h = lshr i16 %v, 8
  %b = trunc i16 %h to i8
  store i8 %b, ptr %out, align 1
  ret void
}

define i32 @upper_word(ptr %p) {
  %v = load i32, ptr %p, align 4
  %h = lshr i32 %v, 16
  ret i32 %h
}

define i32 @masked_byte(ptr %p) {
  %v = load i64, ptr %p, align 8
  %h = lshr i64 %v, 24
  %t = trunc i64 %h to i32
  %m = and i32 %t, 255
  ret i32 %m
}

; Bytes 1 and 2 of a dword, a misaligned word.
define i32 @middle_word(ptr %p) {
  %v = load i32, ptr %p, align 4
  %h = lshr i32 %v, 8
  %t = trunc i32 %h to i16
  %z = zext i16 %t to i32
  ret i32 %z
}

define i32 @other_reader(ptr %p, ptr %out) {
  %v = load i32, ptr %p, align 4
  store i32 %v, ptr %out, align 4
  %h = lshr i32 %v, 8
  %m = and i32 %h, 255
  ret i32 %m
}

define i32 @part_of_a_byte(ptr %p) {
  %v = load i32, ptr %p, align 4
  %h = lshr i32 %v, 4
  %m = and i32 %h, 255
  ret i32 %m
}

; Bits 8 to 31: three bytes, no access of that size.
define i32 @three_bytes(ptr %p) {
  %v = load i32, ptr %p, align 4
  %h = lshr i32 %v, 8
  ret i32 %h
}

define i32 @volatile_byte(ptr %p) {
  %v = load volatile i32, ptr %p, align 4
  %h = lshr i32 %v, 8
  %m = and i32 %h, 255
  ret i32 %m
}

; The narrow load stays in front of the store.
define i32 @before_store(ptr %p) {
  %v = load i32, ptr %p, align 4
  store i32 0, ptr %p, align 4
  %h = lshr i32 %v, 24
  ret i32 %h
}
