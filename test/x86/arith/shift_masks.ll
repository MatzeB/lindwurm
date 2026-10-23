; Count masks may be hidden by zero extension. Only hardware-count bits
; may be ignored; BZHI has different index semantics from SHLX/SHRX.
target triple = "x86_64-unknown-linux-gnu"

define i64 @masked_zext64(i64 %x, i32 %n) #0 {
  %m = and i32 %n, 63
  %c = zext i32 %m to i64
  %r = lshr i64 %x, %c
  ret i64 %r
}
define i32 @masked_zext32(i32 %x, i8 %n) #0 {
  %m = and i8 %n, 31
  %c = zext i8 %m to i32
  %r = shl i32 %x, %c
  ret i32 %r
}
define i64 @masked_arith64(i64 %x, i32 %n) #0 {
  %m = and i32 %n, 63
  %c = zext i32 %m to i64
  %r = ashr i64 %x, %c
  ret i64 %r
}
define i64 @shared_count64(i64 %x, i32 %n) #0 {
  %m = and i32 %n, 63
  %c = zext i32 %m to i64
  %s = lshr i64 %x, %c
  %r = add i64 %s, %c
  ret i64 %r
}
define i64 @insufficient_mask64(i64 %x, i32 %n) #0 {
  %m = and i32 %n, 31
  %c = zext i32 %m to i64
  %r = lshr i64 %x, %c
  ret i64 %r
}
define i16 @narrow_shift16(i16 %x, i16 %n) #0 {
  %m = and i16 %n, 15
  %r = lshr i16 %x, %m
  ret i16 %r
}
define i64 @tiny_count64(i64 %x, i5 %n) #0 {
  %c = zext i5 %n to i64
  %r = lshr i64 %x, %c
  ret i64 %r
}
define i64 @low_mask64(i64 %x, i64 %n) #0 {
  %s = shl nsw i64 -1, %n
  %m = xor i64 %s, -1
  %r = and i64 %x, %m
  ret i64 %r
}
define i32 @low_mask32(i32 %x, i32 %n) #0 {
  %s = shl i32 -1, %n
  %m = xor i32 -1, %s
  %r = and i32 %m, %x
  ret i32 %r
}
define i64 @masked_extract64(i64 %x, i32 %n) #0 {
  %neg = sub i32 0, %n
  %a = and i32 %neg, 63
  %b = and i32 %n, 63
  %ca = zext i32 %a to i64
  %cb = zext i32 %b to i64
  %v = lshr i64 %x, %ca
  %s = shl i64 -1, %cb
  %m = xor i64 %s, -1
  %r = and i64 %v, %m
  ret i64 %r
}
define i32 @masked_extract32(i32 %x, i32 %n) #0 {
  %neg = sub i32 0, %n
  %a = and i32 %neg, 31
  %b = and i32 %n, 31
  %v = lshr i32 %x, %a
  %s = shl i32 -1, %b
  %m = xor i32 %s, -1
  %r = and i32 %v, %m
  ret i32 %r
}
define i64 @not_all_ones(i64 %x, i64 %n) #0 {
  %s = shl i64 -2, %n
  %m = xor i64 %s, -1
  %r = and i64 %x, %m
  ret i64 %r
}
define i64 @shared_low_mask(i64 %x, i64 %n) #0 {
  %s = shl i64 -1, %n
  %m = xor i64 %s, -1
  %a = and i64 %x, %m
  %r = add i64 %a, %m
  ret i64 %r
}
define i64 @shared_shift(i64 %x, i64 %n) #0 {
  %s = shl i64 -1, %n
  %m = xor i64 %s, -1
  %a = and i64 %x, %m
  %r = add i64 %a, %s
  ret i64 %r
}
define i16 @narrow_low_mask(i16 %x, i16 %n) #0 {
  %s = shl i16 -1, %n
  %m = xor i16 %s, -1
  %r = and i16 %x, %m
  ret i16 %r
}
define i64 @baseline_shift64(i64 %x, i32 %n) #1 {
  %m = and i32 %n, 63
  %c = zext i32 %m to i64
  %r = lshr i64 %x, %c
  ret i64 %r
}
define i64 @baseline_low_mask(i64 %x, i64 %n) #1 {
  %s = shl i64 -1, %n
  %m = xor i64 %s, -1
  %r = and i64 %x, %m
  ret i64 %r
}
attributes #0 = { "target-features"="+bmi,+bmi2" }
attributes #1 = { "target-features"="-bmi2" }

; The shared count stripping also serves register BT, never memory BT.
define i1 @masked_bit_test(i64 %x, i32 %n) #0 {
  %m = and i32 %n, 63
  %c = zext i32 %m to i64
  %s = lshr i64 %x, %c
  %b = and i64 %s, 1
  %r = icmp ne i64 %b, 0
  ret i1 %r
}
; BZHI flags are not interchangeable with the original AND's flags.
define i1 @low_mask_zero(i64 %x, i64 %n) #0 {
  %s = shl i64 -1, %n
  %m = xor i64 %s, -1
  %r = and i64 %x, %m
  %z = icmp eq i64 %r, 0
  ret i1 %z
}
