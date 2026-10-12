define i32 @add_imm(i32 %x) {
  %res = add i32 %x, 42
  ret i32 %res
}

define i32 @add_am(i32 %x, ptr %p) {
  %v = load i32, ptr %p, align 4
  %res = add i32 %x, %v
  ret i32 %res
}

define i32 @add_am_variant(ptr %p, i32 %x) {
  %v = load i32, ptr %p, align 4
  %res = add i32 %v, %x
  ret i32 %res
}

define i32 @sub_imm(i32 %x) {
  %res = sub i32 %x, 13
  ret i32 %res
}
