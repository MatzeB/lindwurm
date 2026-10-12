; Multiplication: register, memory and immediate forms of imul, and the
; cheaper lea or shl for the factors that allow it.

define i32 @_mul32_reg(i32 %a, i32 %b) {
  %res = mul i32 %a, %b
  ret i32 %res
}

define i32 @_mul32_imm(i32 %a) {
  %res = mul nsw i32 %a, 1000
  ret i32 %res
}

define i32 @_mul32_imm_negative(i32 %a) {
  %res = mul i32 %a, -7
  ret i32 %res
}

define i32 @_mul32_imm_left(i32 %a) {
  %res = mul i32 100, %a
  ret i32 %res
}

define i32 @_mul32_load(i32 %a, ptr %p) {
  %b = load i32, ptr %p
  %res = mul i32 %a, %b
  ret i32 %res
}

define i32 @_mul32_load_left(i32 %a, ptr %p) {
  %b = load i32, ptr %p
  %res = mul i32 %b, %a
  ret i32 %res
}

define i32 @_mul32_load_imm(ptr %p) {
  %b = load i32, ptr %p
  %res = mul i32 %b, 37
  ret i32 %res
}

define i64 @_mul64_reg(i64 %a, i64 %b) {
  %res = mul i64 %a, %b
  ret i64 %res
}

define i64 @_mul64_imm(i64 %a) {
  %res = mul i64 %a, -1000
  ret i64 %res
}

; Does not fit a sign-extended 32-bit immediate.
define i64 @_mul64_imm_wide(i64 %a) {
  %res = mul i64 %a, 1311768467463790320
  ret i64 %res
}

define i64 @_mul64_load(i64 %a, ptr %p) {
  %b = load i64, ptr %p
  %res = mul i64 %a, %b
  ret i64 %res
}

define i64 @_mul64_load_imm(ptr %p) {
  %b = load i64, ptr %p
  %res = mul i64 %b, 37
  ret i64 %res
}

define i32 @_mul32_by2(i32 %a) {
  %res = mul i32 %a, 2
  ret i32 %res
}

define i32 @_mul32_by3(i32 %a) {
  %res = mul i32 %a, 3
  ret i32 %res
}

define i64 @_mul64_by5(i64 %a) {
  %res = mul i64 %a, 5
  ret i64 %res
}

define i64 @_mul64_by9(i64 %a) {
  %res = mul i64 %a, 9
  ret i64 %res
}

define i32 @_mul32_by16(i32 %a) {
  %res = mul i32 %a, 16
  ret i32 %res
}

define i64 @_mul64_by1024(i64 %a) {
  %res = mul i64 %a, 1024
  ret i64 %res
}

; The multiply folds into the address of the load, like a shift does.
define i32 @_mul_index(ptr %p, i64 %i) {
  %offset = mul i64 %i, 4
  %q = getelementptr i8, ptr %p, i64 %offset
  %res = load i32, ptr %q
  ret i32 %res
}

; A narrow multiply runs in 32 bits: the low bits of a product depend on the
; low bits of the factors only.
define i16 @_mul16(i16 %a, i16 %b) {
  %res = mul i16 %a, %b
  ret i16 %res
}

define i8 @_mul8_imm(i8 %a) {
  %res = mul i8 %a, 23
  ret i8 %res
}

; A value used twice is multiplied once, and the result survives a call.
declare i32 @_identity(i32)

define i32 @_mul_shared(i32 %a, i32 %b) {
  %m = mul i32 %a, %b
  %c = call i32 @_identity(i32 %m)
  %res = add i32 %c, %m
  ret i32 %res
}
