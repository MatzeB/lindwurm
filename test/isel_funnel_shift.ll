declare i32 @llvm.fshl.i32(i32, i32, i32)
declare i64 @llvm.fshl.i64(i64, i64, i64)
declare i32 @llvm.fshr.i32(i32, i32, i32)
declare i64 @llvm.fshr.i64(i64, i64, i64)

define i32 @_fshl32(i32 %a, i32 %b, i32 %count) {
  %res = call i32 @llvm.fshl.i32(i32 %a, i32 %b, i32 %count)
  ret i32 %res
}

define i64 @_fshl64_7(i64 %a, i64 %b) {
  %res = call i64 @llvm.fshl.i64(i64 %a, i64 %b, i64 7)
  ret i64 %res
}

define i32 @_fshr32(i32 %a, i32 %b, i32 %count) {
  %res = call i32 @llvm.fshr.i32(i32 %a, i32 %b, i32 %count)
  ret i32 %res
}

define i64 @_fshr64_7(i64 %a, i64 %b) {
  %res = call i64 @llvm.fshr.i64(i64 %a, i64 %b, i64 7)
  ret i64 %res
}

define i32 @_rotl32(i32 %a, i32 %count) {
  %res = call i32 @llvm.fshl.i32(i32 %a, i32 %a, i32 %count)
  ret i32 %res
}

define i64 @_rotl64_7(i64 %a) {
  %res = call i64 @llvm.fshl.i64(i64 %a, i64 %a, i64 7)
  ret i64 %res
}

define i32 @_rotr32(i32 %a, i32 %count) {
  %res = call i32 @llvm.fshr.i32(i32 %a, i32 %a, i32 %count)
  ret i32 %res
}

define i64 @_rotr64_7(i64 %a) {
  %res = call i64 @llvm.fshr.i64(i64 %a, i64 %a, i64 7)
  ret i64 %res
}

define i32 @_rotl32_pattern(i32 %a, i32 %count) {
  %masked = and i32 %count, 31
  %neg = sub i32 0, %masked
  %complement = and i32 %neg, 31
  %shl = shl i32 %a, %masked
  %shr = lshr i32 %a, %complement
  %res = or i32 %shl, %shr
  ret i32 %res
}

define i32 @_fshl32_pattern(i32 %a, i32 %b) {
  %shl = shl i32 %a, 7
  %shr = lshr i32 %b, 25
  %res = or i32 %shl, %shr
  ret i32 %res
}
