define i8 @_trunc_8(i64 %a) {
  %res = trunc i64 %a to i8
  ret i8 %res
}

define i32 @_trunc_8_32(i64 %a) {
  %t = trunc i64 %a to i8
  %res = zext i8 %t to i32
  ret i32 %res
}
