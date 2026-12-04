; Division and remainder by 7, whose magic number needs one bit more than
; the width: selection widens to 64 bits, where an exact magic number
; fits, rather than LLVM's add fix-up (`(x + 1) * m >> s`, or `x * m >> s`
; for 8 and 16 bits). Locks in the sequences of Folly's division_bench.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i8 @div_u8(i8 %x) {
  %q = udiv i8 %x, 7
  ret i8 %q
}

define i8 @rem_u8(i8 %x) {
  %r = urem i8 %x, 7
  ret i8 %r
}

define i8 @divrem_u8(i8 %x) {
  %q = udiv i8 %x, 7
  %r = urem i8 %x, 7
  %s = add i8 %q, %r
  ret i8 %s
}

define i16 @div_u16(i16 %x) {
  %q = udiv i16 %x, 7
  ret i16 %q
}

define i16 @rem_u16(i16 %x) {
  %r = urem i16 %x, 7
  ret i16 %r
}

define i16 @divrem_u16(i16 %x) {
  %q = udiv i16 %x, 7
  %r = urem i16 %x, 7
  %s = add i16 %q, %r
  ret i16 %s
}

define i32 @div_u32(i32 %x) {
  %q = udiv i32 %x, 7
  ret i32 %q
}

define i32 @rem_u32(i32 %x) {
  %r = urem i32 %x, 7
  ret i32 %r
}

define i32 @divrem_u32(i32 %x) {
  %q = udiv i32 %x, 7
  %r = urem i32 %x, 7
  %s = add i32 %q, %r
  ret i32 %s
}
