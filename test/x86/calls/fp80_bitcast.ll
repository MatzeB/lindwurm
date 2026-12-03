target triple = "x86_64-unknown-linux-gnu"

define i64 @exponent(x86_fp80 %value) {
  %bits = bitcast x86_fp80 %value to i80
  %top = lshr i80 %bits, 64
  %exponent = and i80 %top, 32767
  %result = trunc i80 %exponent to i64
  ret i64 %result
}

define x86_fp80 @from_bits(i64 %low, i16 %high) {
  %sig = zext i64 %low to i80
  %exp = zext i16 %high to i80
  %top = shl i80 %exp, 64
  %bits = or i80 %top, %sig
  %result = bitcast i80 %bits to x86_fp80
  ret x86_fp80 %result
}

define i64 @significand(x86_fp80 %value) {
  %bits = bitcast x86_fp80 %value to i80
  %low = trunc i80 %bits to i64
  ret i64 %low
}

; Keep the bitcast pair inside one function to exercise the XMM carrier
; directly, including bit patterns that are not canonical x87 numbers.
define void @raw_bits(ptr %out, i64 %low, i16 %high) {
  %sig = zext i64 %low to i80
  %exp = zext i16 %high to i80
  %top = shl i80 %exp, 64
  %bits = or i80 %top, %sig
  %fp = bitcast i80 %bits to x86_fp80
  %back = bitcast x86_fp80 %fp to i80
  %upper = lshr i80 %back, 64
  %lo = trunc i80 %back to i64
  %hi = trunc i80 %upper to i16
  store i64 %lo, ptr %out, align 8
  %high_word = getelementptr i8, ptr %out, i64 8
  store i16 %hi, ptr %high_word, align 2
  ret void
}
