; Right shifts implicitly extend byte/word loads into their GPR carrier.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i32 @ashr_word(ptr %p) {
  %x = load i16, ptr %p, align 1
  %s = ashr i16 %x, 2
  %r = sext i16 %s to i32
  ret i32 %r
}

define i32 @ashr_byte(ptr %p) {
  %x = load i8, ptr %p, align 1
  %s = ashr i8 %x, 3
  %r = sext i8 %s to i32
  ret i32 %r
}

define i32 @lshr_word(ptr %p) {
  %x = load i16, ptr %p, align 1
  %s = lshr i16 %x, 2
  %r = zext i16 %s to i32
  ret i32 %r
}

define i32 @lshr_byte(ptr %p) {
  %x = load i8, ptr %p, align 1
  %s = lshr i8 %x, 3
  %r = zext i8 %s to i32
  ret i32 %r
}

; A tie keeps the existing zero-extension preference.
define i64 @mixed_word(ptr %p) {
  %x = load i16, ptr %p, align 1
  %a = ashr i16 %x, 2
  %b = lshr i16 %x, 3
  %aw = sext i16 %a to i32
  %bw = zext i16 %b to i32
  %lo = zext i32 %aw to i64
  %hi = zext i32 %bw to i64
  %shift = shl i64 %hi, 32
  %r = or i64 %lo, %shift
  ret i64 %r
}

; Choosing sign extension must not change a simultaneous logical shift.
define i32 @signed_majority(ptr %p) {
  %x = load i16, ptr %p, align 1
  %a = ashr i16 %x, 1
  %b = ashr i16 %x, 3
  %c = lshr i16 %x, 2
  %aw = sext i16 %a to i32
  %bw = sext i16 %b to i32
  %cw = zext i16 %c to i32
  %ab = xor i32 %aw, %bw
  %r = xor i32 %ab, %cw
  ret i32 %r
}

; A loaded shift count does not demand sign extension.
define i32 @shift_count(ptr %p, i16 %x) {
  %count = load i16, ptr %p, align 1
  %s = ashr i16 %x, %count
  %r = zext i16 %s to i32
  ret i32 %r
}

define i32 @volatile_ashr_word(ptr %p) {
  %x = load volatile i16, ptr %p, align 1
  %s = ashr i16 %x, 2
  %r = sext i16 %s to i32
  ret i32 %r
}
