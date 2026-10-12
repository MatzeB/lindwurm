; Exact-width loads fold into narrow register arithmetic.

define i32 @add8(i32 %x, ptr %p) {
  %a = trunc i32 %x to i8
  %b = load i8, ptr %p
  %r = add i8 %b, %a
  %z = zext i8 %r to i32
  ret i32 %z
}

define i32 @add16(i32 %x, ptr %p) {
  %a = trunc i32 %x to i16
  %b = load i16, ptr %p
  %r = add i16 %b, %a
  %z = zext i16 %r to i32
  ret i32 %z
}

define i32 @sub8(i32 %x, ptr %p) {
  %a = trunc i32 %x to i8
  %b = load i8, ptr %p
  %r = sub i8 %a, %b
  %z = zext i8 %r to i32
  ret i32 %z
}

define i32 @sub16(i32 %x, ptr %p) {
  %a = trunc i32 %x to i16
  %b = load i16, ptr %p
  %r = sub i16 %a, %b
  %z = zext i16 %r to i32
  ret i32 %z
}

define i32 @and8(i32 %x, ptr %p) {
  %a = trunc i32 %x to i8
  %b = load i8, ptr %p
  %r = and i8 %b, %a
  %z = zext i8 %r to i32
  ret i32 %z
}

define i32 @and16(i32 %x, ptr %p) {
  %a = trunc i32 %x to i16
  %b = load i16, ptr %p
  %r = and i16 %b, %a
  %z = zext i16 %r to i32
  ret i32 %z
}

define i32 @or8(i32 %x, ptr %p) {
  %a = trunc i32 %x to i8
  %b = load i8, ptr %p
  %r = or i8 %b, %a
  %z = zext i8 %r to i32
  ret i32 %z
}

define i32 @or16(i32 %x, ptr %p) {
  %a = trunc i32 %x to i16
  %b = load i16, ptr %p
  %r = or i16 %b, %a
  %z = zext i16 %r to i32
  ret i32 %z
}

define i32 @xor8(i32 %x, ptr %p) {
  %a = trunc i32 %x to i8
  %b = load i8, ptr %p
  %r = xor i8 %b, %a
  %z = zext i8 %r to i32
  ret i32 %z
}

define i32 @xor16(i32 %x, ptr %p) {
  %a = trunc i32 %x to i16
  %b = load i16, ptr %p
  %r = xor i16 %b, %a
  %z = zext i16 %r to i32
  ret i32 %z
}
