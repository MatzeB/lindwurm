target triple = "x86_64-unknown-linux-gnu"
define i32 @unsigned_word(i16 %a, i16 %b) {
  %q = udiv i16 %a, %b
  %r = urem i16 %a, %b
  %q32 = zext i16 %q to i32
  %r32 = zext i16 %r to i32
  %upper = shl i32 %q32, 16
  %both = or i32 %upper, %r32
  ret i32 %both
}
define i32 @unsigned_byte(i8 %a, ptr %b) {
  %x = load i8, ptr %b, align 1
  %q = udiv i8 %a, %x
  %r = urem i8 %a, %x
  %q32 = zext i8 %q to i32
  %r32 = zext i8 %r to i32
  %upper = shl i32 %q32, 8
  %both = or i32 %upper, %r32
  ret i32 %both
}
define i16 @signed_word(i16 %a, i16 %b) {
  %r = srem i16 %a, %b
  ret i16 %r
}
define i32 @unsigned_word_mem(i16 %a, ptr %b) {
  %x = load i16, ptr %b, align 1
  %r = urem i16 %a, %x
  %out = zext i16 %r to i32
  ret i32 %out
}
define i32 @unsigned_byte_regs(i8 %a, i8 %b) {
  %r = urem i8 %a, %b
  %out = zext i8 %r to i32
  ret i32 %out
}
define i32 @unsigned_i24(i24 %a, i24 %b) {
  %r = urem i24 %a, %b
  %out = zext i24 %r to i32
  ret i32 %out
}
