define i32 @_and32_reg(i32 %a, i32 %b) {
  %res = and i32 %a, %b
  ret i32 %res
}

define i32 @_and32_imm(i32 %a) {
  %res = and i32 %a, 305419896
  ret i32 %res
}

define i32 @_and32_load(i32 %a, ptr %p) {
  %b = load i32, ptr %p
  %res = and i32 %a, %b
  ret i32 %res
}

define i64 @_and64_reg(i64 %a, i64 %b) {
  %res = and i64 %a, %b
  ret i64 %res
}

define i64 @_and64_imm(i64 %a) {
  %res = and i64 %a, -1
  ret i64 %res
}

define i64 @_and64_load(i64 %a, ptr %p) {
  %b = load i64, ptr %p
  %res = and i64 %a, %b
  ret i64 %res
}

define i32 @_or32_reg(i32 %a, i32 %b) {
  %res = or i32 %a, %b
  ret i32 %res
}

define i32 @_or32_imm(i32 %a) {
  %res = or i32 %a, 305419896
  ret i32 %res
}

define i32 @_or32_load(i32 %a, ptr %p) {
  %b = load i32, ptr %p
  %res = or i32 %a, %b
  ret i32 %res
}

define i64 @_or64_reg(i64 %a, i64 %b) {
  %res = or i64 %a, %b
  ret i64 %res
}

define i64 @_or64_imm(i64 %a) {
  %res = or i64 %a, -1
  ret i64 %res
}

define i64 @_or64_load(i64 %a, ptr %p) {
  %b = load i64, ptr %p
  %res = or i64 %a, %b
  ret i64 %res
}

define i32 @_xor32_reg(i32 %a, i32 %b) {
  %res = xor i32 %a, %b
  ret i32 %res
}

define i32 @_xor32_imm(i32 %a) {
  %res = xor i32 %a, 305419896
  ret i32 %res
}

define i32 @_xor32_load(i32 %a, ptr %p) {
  %b = load i32, ptr %p
  %res = xor i32 %a, %b
  ret i32 %res
}

define i64 @_xor64_reg(i64 %a, i64 %b) {
  %res = xor i64 %a, %b
  ret i64 %res
}

define i64 @_xor64_imm(i64 %a) {
  %res = xor i64 %a, -1
  ret i64 %res
}

define i64 @_xor64_load(i64 %a, ptr %p) {
  %b = load i64, ptr %p
  %res = xor i64 %a, %b
  ret i64 %res
}
