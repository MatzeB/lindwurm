target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Divisions and remainders by a constant above every dividend the
; bound admits: the quotient is 0 and the remainder the dividend,
; where the magic number of a bound below d - 1 was wrong and has a
; shift as wide as the register or wider. Bounds below d - 1, of 0
; (the remainder of a zero quotient) and of d - 1.

define i64 @udiv8_100(i64 %a) {
  %x = trunc i64 %a to i8
  %s = lshr i8 %x, 2
  %y = add i8 %s, 20
  %q = udiv i8 %y, 100
  %ret = zext i8 %q to i64
  ret i64 %ret
}

define i64 @urem8_127(i64 %a) {
  %x = trunc i64 %a to i8
  %s = lshr i8 %x, 2
  %y = add i8 %s, 30
  %q = urem i8 %y, 127
  %ret = zext i8 %q to i64
  ret i64 %ret
}

define i64 @udiv16_127_urem_33(i64 %a) {
  %x = trunc i64 %a to i16
  %y = and i16 %x, 255
  %t = udiv i16 %y, 3
  %q = udiv i16 %t, 127
  %r = urem i16 %q, 33
  %q64 = zext i16 %q to i64
  %r64 = zext i16 %r to i64
  %h = shl i64 %q64, 16
  %ret = or i64 %h, %r64
  ret i64 %ret
}

define i64 @udiv16_30000(i64 %a) {
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 2
  %y = add i16 %s, 10000
  %q = udiv i16 %y, 30000
  %ret = zext i16 %q to i64
  ret i64 %ret
}

define i64 @udiv16_65535(i64 %a) {
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 20000
  %q = udiv i16 %y, 65535
  %ret = zext i16 %q to i64
  ret i64 %ret
}

define i64 @urem16_65535(i64 %a) {
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 20000
  %q = urem i16 %y, 65535
  %ret = zext i16 %q to i64
  ret i64 %ret
}

define i64 @udiv16_59479(i64 %a) {
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 20000
  %q = udiv i16 %y, 59479
  %ret = zext i16 %q to i64
  ret i64 %ret
}

define i64 @urem16_32769(i64 %a) {
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 1
  %q = urem i16 %y, 32769
  %ret = zext i16 %q to i64
  ret i64 %ret
}

define i64 @udiv16_46410(i64 %a) {
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 13000
  %q = udiv i16 %y, 46410
  %ret = zext i16 %q to i64
  ret i64 %ret
}

define i64 @urem16_46410(i64 %a) {
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 13000
  %q = urem i16 %y, 46410
  %ret = zext i16 %q to i64
  ret i64 %ret
}

define i64 @udiv32_max(i64 %a) {
  %x = trunc i64 %a to i32
  %s = lshr i32 %x, 1
  %y = add i32 %s, 2000000000
  %q = udiv i32 %y, 4294967295
  %ret = zext i32 %q to i64
  ret i64 %ret
}

define i64 @urem32_max(i64 %a) {
  %x = trunc i64 %a to i32
  %s = lshr i32 %x, 1
  %y = add i32 %s, 2000000000
  %q = urem i32 %y, 4294967295
  %ret = zext i32 %q to i64
  ret i64 %ret
}

define i64 @udiv64(i64 %a) {
  %s = lshr i64 %a, 19
  %y = add i64 %s, 20000000000000
  %ret = udiv i64 %y, 67280421310721
  ret i64 %ret
}

define i64 @urem64(i64 %a) {
  %s = lshr i64 %a, 19
  %y = add i64 %s, 20000000000000
  %ret = urem i64 %y, 67280421310721
  ret i64 %ret
}
