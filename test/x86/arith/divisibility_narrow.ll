; Remainders by constants compared for equality, at every width:
; the inverse-multiply divisibility test (isel/divisibility.py).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i1 @div_u8_eq0_7(i8 %x) {
  %r = urem i8 %x, 7
  %c = icmp eq i8 %r, 0
  ret i1 %c
}

define i1 @div_u8_ne0_6(i8 %x) {
  %r = urem i8 %x, 6
  %c = icmp ne i8 %r, 0
  ret i1 %c
}

define i1 @div_u8_eq3_7(i8 %x) {
  %r = urem i8 %x, 7
  %c = icmp eq i8 %r, 3
  ret i1 %c
}

define i1 @div_u8_eq5_6(i8 %x) {
  %r = urem i8 %x, 6
  %c = icmp eq i8 %r, 5
  ret i1 %c
}

define i1 @div_u8_ne1_250(i8 %x) {
  %r = urem i8 %x, 250
  %c = icmp ne i8 %r, 1
  ret i1 %c
}

define i1 @div_s8_eq0_7(i8 %x) {
  %r = srem i8 %x, 7
  %c = icmp eq i8 %r, 0
  ret i1 %c
}

define i1 @div_s8_ne0_neg6(i8 %x) {
  %r = srem i8 %x, -6
  %c = icmp ne i8 %r, 0
  ret i1 %c
}

define i1 @div_u16_eq0_13(i16 %x) {
  %r = urem i16 %x, 13
  %c = icmp eq i16 %r, 0
  ret i1 %c
}

define i1 @div_u16_eq12_13(i16 %x) {
  %r = urem i16 %x, 13
  %c = icmp eq i16 %r, 12
  ret i1 %c
}

define i1 @div_u16_ne7_24(i16 %x) {
  %r = urem i16 %x, 24
  %c = icmp ne i16 %r, 7
  ret i1 %c
}

define i1 @div_s16_eq0_13(i16 %x) {
  %r = srem i16 %x, 13
  %c = icmp eq i16 %r, 0
  ret i1 %c
}

define i1 @div_s16_eq0_neg20(i16 %x) {
  %r = srem i16 %x, -20
  %c = icmp eq i16 %r, 0
  ret i1 %c
}

define i1 @div_u32_eq3_7(i32 %x) {
  %r = urem i32 %x, 7
  %c = icmp eq i32 %r, 3
  ret i1 %c
}

define i1 @div_u32_ne11_12(i32 %x) {
  %r = urem i32 %x, 12
  %c = icmp ne i32 %r, 11
  ret i1 %c
}

define i1 @div_u64_eq1_10(i64 %x) {
  %r = urem i64 %x, 10
  %c = icmp eq i64 %r, 1
  ret i1 %c
}

define i1 @div_u64_eq999_1000003(i64 %x) {
  %r = urem i64 %x, 1000003
  %c = icmp eq i64 %r, 999
  ret i1 %c
}
