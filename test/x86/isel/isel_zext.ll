define i64 @_zext_8(i8 %a) {
  %res = zext i8 %a to i64
  ret i64 %res
}
define i64 @_zext_16(i16 %a) {
  %res = zext i16 %a to i64
  ret i64 %res
}
define i64 @_zext_32(i32 %a) {
  %res = zext i32 %a to i64
  ret i64 %res
}
define i32 @_zext_8_32(i8 %a) {
  %res = zext i8 %a to i32
  ret i32 %res
}
define i32 @_zext_16_32(i16 %a) {
  %res = zext i16 %a to i32
  ret i32 %res
}
define i16 @_zext_8_16(i8 %a) {
  %res = zext i8 %a to i16
  ret i16 %res
}

define i64 @_zext_m8(ptr %p) {
  %v = load i8, ptr %p
  %res = zext i8 %v to i64
  ret i64 %res
}
define i64 @_zext_m16(ptr %p) {
  %v = load i16, ptr %p
  %res = zext i16 %v to i64
  ret i64 %res
}
define i64 @_zext_m32(ptr %p) {
  %v = load i32, ptr %p
  %res = zext i32 %v to i64
  ret i64 %res
}
define i32 @_zext_8m_32(ptr %p) {
  %v = load i8, ptr %p
  %res = zext i8 %v to i32
  ret i32 %res
}
define i32 @_zext_16m_32(ptr %p) {
  %v = load i16, ptr %p
  %res = zext i16 %v to i32
  ret i32 %res
}
define i16 @_zext_8m_16(ptr %p) {
  %v = load i8, ptr %p
  %res = zext i8 %v to i16
  ret i16 %res
}
