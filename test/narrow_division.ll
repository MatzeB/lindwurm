; Signed division and remainder of i8 and i16 by constants, with the
; dividend loaded: the narrow magic numbers of isel/magic_division.py in a
; 32-bit multiply (x86/isel), and the sign extension loading.
define i8 @sdiv8_3(ptr %p) {
  %x = load i8, ptr %p
  %r = sdiv i8 %x, 3
  ret i8 %r
}
define i8 @srem8_3(ptr %p) {
  %x = load i8, ptr %p
  %r = srem i8 %x, 3
  ret i8 %r
}
define i8 @sdiv8_5(ptr %p) {
  %x = load i8, ptr %p
  %r = sdiv i8 %x, 5
  ret i8 %r
}
define i8 @srem8_5(ptr %p) {
  %x = load i8, ptr %p
  %r = srem i8 %x, 5
  ret i8 %r
}
define i8 @sdiv8_7(ptr %p) {
  %x = load i8, ptr %p
  %r = sdiv i8 %x, 7
  ret i8 %r
}
define i8 @srem8_7(ptr %p) {
  %x = load i8, ptr %p
  %r = srem i8 %x, 7
  ret i8 %r
}
define i8 @sdiv8_10(ptr %p) {
  %x = load i8, ptr %p
  %r = sdiv i8 %x, 10
  ret i8 %r
}
define i8 @srem8_10(ptr %p) {
  %x = load i8, ptr %p
  %r = srem i8 %x, 10
  ret i8 %r
}
define i8 @sdiv8_100(ptr %p) {
  %x = load i8, ptr %p
  %r = sdiv i8 %x, 100
  ret i8 %r
}
define i8 @srem8_100(ptr %p) {
  %x = load i8, ptr %p
  %r = srem i8 %x, 100
  ret i8 %r
}
define i8 @sdiv8_m3(ptr %p) {
  %x = load i8, ptr %p
  %r = sdiv i8 %x, -3
  ret i8 %r
}
define i8 @srem8_m3(ptr %p) {
  %x = load i8, ptr %p
  %r = srem i8 %x, -3
  ret i8 %r
}
define i8 @sdiv8_m7(ptr %p) {
  %x = load i8, ptr %p
  %r = sdiv i8 %x, -7
  ret i8 %r
}
define i8 @srem8_m7(ptr %p) {
  %x = load i8, ptr %p
  %r = srem i8 %x, -7
  ret i8 %r
}
define i8 @sdiv8_127(ptr %p) {
  %x = load i8, ptr %p
  %r = sdiv i8 %x, 127
  ret i8 %r
}
define i8 @srem8_127(ptr %p) {
  %x = load i8, ptr %p
  %r = srem i8 %x, 127
  ret i8 %r
}
define i8 @sdiv8_m127(ptr %p) {
  %x = load i8, ptr %p
  %r = sdiv i8 %x, -127
  ret i8 %r
}
define i8 @srem8_m127(ptr %p) {
  %x = load i8, ptr %p
  %r = srem i8 %x, -127
  ret i8 %r
}
define i16 @sdiv16_3(ptr %p) {
  %x = load i16, ptr %p
  %r = sdiv i16 %x, 3
  ret i16 %r
}
define i16 @srem16_3(ptr %p) {
  %x = load i16, ptr %p
  %r = srem i16 %x, 3
  ret i16 %r
}
define i16 @sdiv16_7(ptr %p) {
  %x = load i16, ptr %p
  %r = sdiv i16 %x, 7
  ret i16 %r
}
define i16 @srem16_7(ptr %p) {
  %x = load i16, ptr %p
  %r = srem i16 %x, 7
  ret i16 %r
}
define i16 @sdiv16_10(ptr %p) {
  %x = load i16, ptr %p
  %r = sdiv i16 %x, 10
  ret i16 %r
}
define i16 @srem16_10(ptr %p) {
  %x = load i16, ptr %p
  %r = srem i16 %x, 10
  ret i16 %r
}
define i16 @sdiv16_255(ptr %p) {
  %x = load i16, ptr %p
  %r = sdiv i16 %x, 255
  ret i16 %r
}
define i16 @srem16_255(ptr %p) {
  %x = load i16, ptr %p
  %r = srem i16 %x, 255
  ret i16 %r
}
define i16 @sdiv16_1000(ptr %p) {
  %x = load i16, ptr %p
  %r = sdiv i16 %x, 1000
  ret i16 %r
}
define i16 @srem16_1000(ptr %p) {
  %x = load i16, ptr %p
  %r = srem i16 %x, 1000
  ret i16 %r
}
define i16 @sdiv16_m5(ptr %p) {
  %x = load i16, ptr %p
  %r = sdiv i16 %x, -5
  ret i16 %r
}
define i16 @srem16_m5(ptr %p) {
  %x = load i16, ptr %p
  %r = srem i16 %x, -5
  ret i16 %r
}
define i16 @sdiv16_m7(ptr %p) {
  %x = load i16, ptr %p
  %r = sdiv i16 %x, -7
  ret i16 %r
}
define i16 @srem16_m7(ptr %p) {
  %x = load i16, ptr %p
  %r = srem i16 %x, -7
  ret i16 %r
}
define i16 @sdiv16_32767(ptr %p) {
  %x = load i16, ptr %p
  %r = sdiv i16 %x, 32767
  ret i16 %r
}
define i16 @srem16_32767(ptr %p) {
  %x = load i16, ptr %p
  %r = srem i16 %x, 32767
  ret i16 %r
}
