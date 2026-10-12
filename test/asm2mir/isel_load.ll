define i32 @l32(ptr %p) {
  %res = load i32, ptr %p, align 4
  ret i32 %res
}

define i64 @l64(ptr %p) {
  %res = load i64, ptr %p, align 8
  ret i64 %res
}
