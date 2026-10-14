define i32 @mask_word_shift(i64 %x, i32 %shift) {
  %narrow = trunc i64 %x to i32
  %masked = and i32 %narrow, 65535
  %result = lshr i32 %masked, %shift
  ret i32 %result
}

define i64 @mask_byte_keep_source(i64 %x) {
  %masked = and i64 %x, 255
  %shifted = shl i64 %masked, 16
  %result = xor i64 %shifted, %x
  ret i64 %result
}
