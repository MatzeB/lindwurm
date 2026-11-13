; Shifts of integers of 33 to 63 bits by 1 to 3, which selection tries as a
; LEA: legalization gives a shift no operation width, and its logical width
; is no width of address arithmetic.
target triple = "x86_64-unknown-linux-gnu"

define i64 @shl35(i64 %a) {
  %x = trunc i64 %a to i35
  %s = shl i35 %x, 2
  %r = zext i35 %s to i64
  ret i64 %r
}

define i64 @scaled40(i64 %a, i64 %b) {
  %x = trunc i64 %a to i40
  %y = trunc i64 %b to i40
  %s = shl i40 %x, 3
  %t = add i40 %s, %y
  %r = zext i40 %t to i64
  ret i64 %r
}

define i64 @shl63(i64 %a) {
  %x = trunc i64 %a to i63
  %s = shl i63 %x, 1
  %r = sext i63 %s to i64
  ret i64 %r
}
