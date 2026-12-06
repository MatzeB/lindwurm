target triple = "x86_64-unknown-linux-gnu"

define i32 @byte_mul_hi(i8 %a, i8 %b) {
  %wide_a = zext i8 %a to i16
  %wide_b = zext i8 %b to i16
  %product = mul i16 %wide_a, %wide_b
  %hi = lshr i16 %product, 8
  %result = zext i16 %hi to i32
  ret i32 %result
}

define i32 @byte_mul_hi_add(i8 %a, i8 %b) {
  %wide_a = zext i8 %a to i16
  %wide_b = zext i8 %b to i16
  %product = mul i16 %wide_a, %wide_b
  %hi = lshr i16 %product, 8
  %sum = add i16 %hi, %wide_a
  %result = lshr i16 %sum, 8
  %extended = zext i16 %result to i32
  ret i32 %extended
}

define i32 @word_mul_hi(i16 %a, i16 %b) {
  %product = mul i16 %a, %b
  %hi = lshr i16 %product, 8
  %result = zext i16 %hi to i32
  ret i32 %result
}

define i32 @byte_mul_constant_hi(i8 %a) {
  %wide_a = zext i8 %a to i16
  %product = mul i16 %wide_a, 251
  %hi = lshr i16 %product, 8
  %result = zext i16 %hi to i32
  ret i32 %result
}
