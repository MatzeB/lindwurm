; What narrow_extensions.ll calls. LLVM reads `signext` and `zeroext`
; arguments as 32 bits without extending them again, so llc compiles these.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @short(i16 signext %x) {
  %e = sext i16 %x to i32
  ret i32 %e
}

define i32 @char(i8 signext %x) {
  %e = sext i8 %x to i32
  ret i32 %e
}

define i32 @unsigned(i16 zeroext %x) {
  %e = zext i16 %x to i32
  ret i32 %e
}

define i32 @bool(i1 zeroext %x) {
  %e = zext i1 %x to i32
  ret i32 %e
}

define i32 @variadic(i16 signext %x, ...) {
  %e = sext i16 %x to i32
  ret i32 %e
}

; Seven bits on the stack: more than llc loads are read.
define i32 @stack(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e1, i64 %f, i7 signext %x) {
  %e = sext i7 %x to i32
  ret i32 %e
}

; The i128 takes two registers, and the others follow the byval memory.
define i32 @mixed(i128 %w, i8 signext %x, ptr byval({ i64, i64, i64 }) %m, <4 x i32> %v, i8 zeroext %y) {
  %s = sext i8 %x to i32
  %z = zext i8 %y to i32
  %r = add i32 %s, %z
  ret i32 %r
}

; preserve_none passes an i8 in the registers of C, wider ones in its own.
define preserve_nonecc i32 @preserve_none(ptr byval({ i64, i64, i64 }) %m, i8 signext %x, i32 %y) {
  %s = sext i8 %x to i32
  %r = add i32 %s, %y
  ret i32 %r
}
