; Masks of the n low bits as BMI2's BZHI, LLVM's patterns of
; matchBitExtract(): x & ((1 << n) - 1), x & ~(-1 << n), x & (-1 >> (w - n)),
; (x << (w - n)) >> (w - n) and (1 << n) - 1 alone, a load of x as the
; memory operand, and the forms that keep their shifts.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @a32(i32 %x, i32 %n) #0 {
  %s = shl i32 1, %n
  %m = add i32 %s, -1
  %r = and i32 %x, %m
  ret i32 %r
}

define i32 @b32(i32 %x, i32 %n) #0 {
  %s = shl i32 -1, %n
  %m = xor i32 %s, -1
  %r = and i32 %m, %x
  ret i32 %r
}

; n may be the width here: the shift is by zero.
define i32 @c32(i32 %x, i32 %n) #0 {
  %z = sub i32 32, %n
  %m = lshr i32 -1, %z
  %r = and i32 %x, %m
  ret i32 %r
}

define i32 @d32(i32 %x, i32 %n) #0 {
  %z = sub i32 32, %n
  %a = shl i32 %x, %z
  %r = lshr i32 %a, %z
  ret i32 %r
}

; The mask alone, read by a non-AND: BZHI of all ones.
define i32 @e32(i32 %n) #0 {
  %s = shl i32 1, %n
  %m = add i32 %s, -1
  ret i32 %m
}

define i64 @a64(i64 %x, i64 %n) #0 {
  %s = shl i64 1, %n
  %m = add i64 %s, -1
  %r = and i64 %x, %m
  ret i64 %r
}

define i64 @b64(i64 %x, i64 %n) #0 {
  %s = shl i64 -1, %n
  %m = xor i64 %s, -1
  %r = and i64 %m, %x
  ret i64 %r
}

; n may be the width here: the shift is by zero.
define i64 @c64(i64 %x, i64 %n) #0 {
  %z = sub i64 64, %n
  %m = lshr i64 -1, %z
  %r = and i64 %x, %m
  ret i64 %r
}

define i64 @d64(i64 %x, i64 %n) #0 {
  %z = sub i64 64, %n
  %a = shl i64 %x, %z
  %r = lshr i64 %a, %z
  ret i64 %r
}

; The mask alone, read by a non-AND: BZHI of all ones.
define i64 @e64(i64 %n) #0 {
  %s = shl i64 1, %n
  %m = add i64 %s, -1
  ret i64 %m
}

; A mask that only ANDs read goes away; each AND is a BZHI.
define i32 @shared_mask(i32 %x, i32 %y, i32 %n) #0 {
  %s = shl i32 -1, %n
  %m = xor i32 %s, -1
  %a = and i32 %x, %m
  %b = and i32 %y, %m
  %r = xor i32 %a, %b
  ret i32 %r
}

; A mask read by something else stays, and so do its ANDs.
define i64 @kept_mask(i64 %x, i64 %n, ptr %p) #0 {
  %s = shl i64 1, %n
  %m = add i64 %s, -1
  store i64 %m, ptr %p
  %r = and i64 %x, %m
  ret i64 %r
}

; BZHI reads the low byte of its index: a zero extension from i8 or wider
; goes, one from a narrower count stays.
define i64 @count_i8(i64 %x, i8 %c) #0 {
  %n = zext i8 %c to i64
  %s = shl i64 -1, %n
  %m = xor i64 %s, -1
  %r = and i64 %x, %m
  ret i64 %r
}

define i64 @count_i32(i64 %x, i32 %c) #0 {
  %n = zext i32 %c to i64
  %s = shl i64 1, %n
  %m = add i64 %s, -1
  %r = and i64 %x, %m
  ret i64 %r
}

define i32 @count_i4(i32 %x, i4 %c) #0 {
  %n = zext i4 %c to i32
  %s = shl i32 1, %n
  %m = add i32 %s, -1
  %r = and i32 %x, %m
  ret i32 %r
}

; An explicit mask of the count stays: BZHI saturates, it does not wrap.
define i32 @count_masked(i32 %x, i32 %c) #0 {
  %n = and i32 %c, 31
  %s = shl i32 1, %n
  %m = add i32 %s, -1
  %r = and i32 %x, %m
  ret i32 %r
}

; A full-width load of x is the memory operand, in each form.
define i64 @a64_load(ptr %p, i64 %n) #0 {
  %x = load i64, ptr %p
  %s = shl i64 1, %n
  %m = add i64 %s, -1
  %r = and i64 %x, %m
  ret i64 %r
}

define i32 @c32_load(ptr %p, i32 %n) #0 {
  %x = load i32, ptr %p
  %z = sub i32 32, %n
  %m = lshr i32 -1, %z
  %r = and i32 %m, %x
  ret i32 %r
}

define i32 @d32_load(ptr %p, i32 %n) #0 {
  %x = load i32, ptr %p
  %z = sub i32 32, %n
  %a = shl i32 %x, %z
  %r = lshr i32 %a, %z
  ret i32 %r
}

; The folded load reads x before the store overwrites it.
define i64 @b64_store_between(ptr %p, i64 %n) #0 {
  %x = load i64, ptr %p
  store i64 0, ptr %p
  %s = shl i64 -1, %n
  %m = xor i64 %s, -1
  %r = and i64 %x, %m
  ret i64 %r
}

; A volatile load folds too, read once at its width; a narrower one stays.
define i32 @a32_volatile(ptr %p, i32 %n) #0 {
  %x = load volatile i32, ptr %p
  %s = shl i32 1, %n
  %m = add i32 %s, -1
  %r = and i32 %x, %m
  ret i32 %r
}

define i32 @a32_of_halfword(ptr %p, i32 %n) #0 {
  %h = load i16, ptr %p
  %x = zext i16 %h to i32
  %s = shl i32 1, %n
  %m = add i32 %s, -1
  %r = and i32 %x, %m
  ret i32 %r
}

; A zero test reads BZHI's flags.
define i1 @a32_is_zero(i32 %x, i32 %n) #0 {
  %s = shl i32 1, %n
  %m = add i32 %s, -1
  %r = and i32 %x, %m
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

; A guard for counts of the width or more stays a comparison, as in llc.
define i32 @a32_guarded(i32 %x, i32 %n) #0 {
  %s = shl i32 1, %n
  %m = add i32 %s, -1
  %r = and i32 %x, %m
  %big = icmp uge i32 %n, 32
  %q = select i1 %big, i32 %x, i32 %r
  ret i32 %q
}

; Shift amounts that are not the width less a count keep the shifts.
define i32 @c32_other_amount(i32 %x, i32 %z) #0 {
  %m = lshr i32 -1, %z
  %r = and i32 %x, %m
  ret i32 %r
}

define i64 @d64_other_amount(i64 %x, i64 %z) #0 {
  %a = shl i64 %x, %z
  %r = lshr i64 %a, %z
  ret i64 %r
}

; Without BMI2 the mask is built.
define i32 @a32_without_bmi2(i32 %x, i32 %n) #1 {
  %s = shl i32 1, %n
  %m = add i32 %s, -1
  %r = and i32 %x, %m
  ret i32 %r
}

attributes #0 = { nounwind "target-features"="+bmi2" }
attributes #1 = { nounwind }
