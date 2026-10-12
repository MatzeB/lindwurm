define i32 @_my_abs(i32 %v) {
  %val = tail call i32 @llvm.abs.i32(i32 %v, i1 true)
  ret i32 %val
}
