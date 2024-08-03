define i32 @_shl_7(i32 %a) {
  %res = shl i32 %a, 7
  ret i32 %res
}

define i32 @_shl(i32 %a, i32 %b) {
  %res = shl i32 %a, %b
  ret i32 %res
}

define i32 @_ashr_7(i32 %a) {
  %res = ashr i32 %a, 7
  ret i32 %res
}

define i32 @_ashr(i32 %a, i32 %b) {
  %res = ashr i32 %a, %b
  ret i32 %res
}

define i32 @_lshr_7(i32 %a) {
  %res = lshr i32 %a, 7
  ret i32 %res
}

define i32 @_lshr(i32 %a, i32 %b) {
  %res = lshr i32 %a, %b
  ret i32 %res
}
