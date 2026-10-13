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

define i64 @_shl64_7(i64 %a) {
  %res = shl i64 %a, 7
  ret i64 %res
}

define i64 @_shl64(i64 %a, i64 %b) {
  %res = shl i64 %a, %b
  ret i64 %res
}

define i64 @_ashr64_7(i64 %a) {
  %res = ashr i64 %a, 7
  ret i64 %res
}

define i64 @_ashr64(i64 %a, i64 %b) {
  %res = ashr i64 %a, %b
  ret i64 %res
}

define i64 @_lshr64_7(i64 %a) {
  %res = lshr i64 %a, 7
  ret i64 %res
}

define i64 @_lshr64(i64 %a, i64 %b) {
  %res = lshr i64 %a, %b
  ret i64 %res
}
