target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Bit-field inserts: a field of %b into %a under complementary masks,
; spelled with or, add and xor, the field's width and lowest bit at their
; boundaries; bit_fields_check.ll compares each with llc's code.

define i32 @low32_1(i32 %a, i32 %b) {
  %x = and i32 %a, -2
  %y = and i32 %b, 1
  %r = add i32 %x, %y
  ret i32 %r
}

define i32 @low32_2(i32 %a, i32 %b) {
  %x = and i32 %a, -4
  %y = and i32 %b, 3
  %r = xor i32 %y, %x
  ret i32 %r
}

define i32 @low32_15(i32 %a, i32 %b) {
  %x = and i32 %a, -32768
  %y = and i32 %b, 32767
  %r = or i32 %x, %y
  ret i32 %r
}

define i32 @low32_16(i32 %a, i32 %b) {
  %x = and i32 %a, -65536
  %y = and i32 %b, 65535
  %r = add i32 %y, %x
  ret i32 %r
}

define i32 @low32_17(i32 %a, i32 %b) {
  %x = and i32 %a, -131072
  %y = and i32 %b, 131071
  %r = xor i32 %x, %y
  ret i32 %r
}

define i32 @low32_31(i32 %a, i32 %b) {
  %x = and i32 %a, -2147483648
  %y = and i32 %b, 2147483647
  %r = or i32 %x, %y
  ret i32 %r
}

define i32 @high32_1(i32 %a, i32 %b) {
  %x = and i32 %a, 1
  %y = and i32 %b, -2
  %r = add i32 %x, %y
  ret i32 %r
}

define i32 @high32_15(i32 %a, i32 %b) {
  %x = and i32 %a, 32767
  %y = and i32 %b, -32768
  %r = xor i32 %x, %y
  ret i32 %r
}

define i32 @high32_16(i32 %a, i32 %b) {
  %x = and i32 %a, 65535
  %y = and i32 %b, -65536
  %r = or i32 %x, %y
  ret i32 %r
}

define i32 @high32_31(i32 %a, i32 %b) {
  %x = and i32 %a, 2147483647
  %y = and i32 %b, -2147483648
  %r = add i32 %x, %y
  ret i32 %r
}

define i32 @bfi32_1_1(i32 %a, i32 %b) {
  %x = and i32 %a, -3
  %s = shl i32 %b, 1
  %y = and i32 %s, 2
  %r = xor i32 %y, %x
  ret i32 %r
}

define i32 @bfi32_1_30(i32 %a, i32 %b) {
  %x = and i32 %a, -2147483647
  %s = shl i32 %b, 1
  %y = and i32 %s, 2147483646
  %r = or i32 %y, %x
  ret i32 %r
}

define i32 @bfi32_15_1(i32 %a, i32 %b) {
  %x = and i32 %a, -32769
  %s = shl i32 %b, 15
  %y = and i32 %s, 32768
  %r = add i32 %y, %x
  ret i32 %r
}

define i32 @bfi32_15_2(i32 %a, i32 %b) {
  %x = and i32 %a, -98305
  %s = shl i32 %b, 15
  %y = and i32 %s, 98304
  %r = xor i32 %y, %x
  ret i32 %r
}

define i32 @bfi32_15_16(i32 %a, i32 %b) {
  %x = and i32 %a, -2147450881
  %s = shl i32 %b, 15
  %y = and i32 %s, 2147450880
  %r = or i32 %y, %x
  ret i32 %r
}

define i32 @bfi32_16_1(i32 %a, i32 %b) {
  %x = and i32 %a, -65537
  %s = shl i32 %b, 16
  %y = and i32 %s, 65536
  %r = add i32 %y, %x
  ret i32 %r
}

define i32 @bfi32_16_15(i32 %a, i32 %b) {
  %x = and i32 %a, -2147418113
  %s = shl i32 %b, 16
  %y = and i32 %s, 2147418112
  %r = xor i32 %y, %x
  ret i32 %r
}

define i32 @bfi32_31_1(i32 %a, i32 %b) {
  %x = and i32 %a, 2147483647
  %s = shl i32 %b, 31
  %y = and i32 %s, -2147483648
  %r = or i32 %y, %x
  ret i32 %r
}

define i32 @ubfiz32_1_3(i32 %a, i32 %b) {
  %x = and i32 %a, -15
  %l = and i32 %b, 7
  %y = shl i32 %l, 1
  %r = add i32 %x, %y
  ret i32 %r
}

define i32 @ubfiz32_16_15(i32 %a, i32 %b) {
  %x = and i32 %a, -2147418113
  %l = and i32 %b, 32767
  %y = shl i32 %l, 16
  %r = xor i32 %x, %y
  ret i32 %r
}

define i32 @ubfiz32_30_1(i32 %a, i32 %b) {
  %x = and i32 %a, -1073741825
  %l = and i32 %b, 1
  %y = shl i32 %l, 30
  %r = or i32 %x, %y
  ret i32 %r
}

define i32 @top32_1(i32 %a, i32 %b) {
  %x = and i32 %a, 1
  %y = shl i32 %b, 1
  %r = add i32 %x, %y
  ret i32 %r
}

define i32 @top32_15(i32 %a, i32 %b) {
  %x = and i32 %a, 32767
  %y = shl i32 %b, 15
  %r = xor i32 %x, %y
  ret i32 %r
}

define i32 @top32_16(i32 %a, i32 %b) {
  %x = and i32 %a, 65535
  %y = shl i32 %b, 16
  %r = or i32 %x, %y
  ret i32 %r
}

define i32 @top32_31(i32 %a, i32 %b) {
  %x = and i32 %a, 2147483647
  %y = shl i32 %b, 31
  %r = add i32 %x, %y
  ret i32 %r
}

define i32 @extract32_1_1(i32 %a, i32 %b) {
  %x = and i32 %a, -2
  %s = lshr i32 %b, 1
  %y = and i32 %s, 1
  %r = xor i32 %x, %y
  ret i32 %r
}

define i32 @extract32_1_31(i32 %a, i32 %b) {
  %x = and i32 %a, -2147483648
  %s = lshr i32 %b, 1
  %y = and i32 %s, 2147483647
  %r = or i32 %x, %y
  ret i32 %r
}

define i32 @extract32_15_2(i32 %a, i32 %b) {
  %x = and i32 %a, -4
  %s = lshr i32 %b, 15
  %y = and i32 %s, 3
  %r = add i32 %x, %y
  ret i32 %r
}

define i32 @extract32_15_17(i32 %a, i32 %b) {
  %x = and i32 %a, -131072
  %s = lshr i32 %b, 15
  %y = and i32 %s, 131071
  %r = xor i32 %x, %y
  ret i32 %r
}

define i32 @extract32_16_16(i32 %a, i32 %b) {
  %x = and i32 %a, -65536
  %s = lshr i32 %b, 16
  %y = and i32 %s, 65535
  %r = or i32 %x, %y
  ret i32 %r
}

define i32 @extract32_31_1(i32 %a, i32 %b) {
  %x = and i32 %a, -2
  %s = lshr i32 %b, 31
  %y = and i32 %s, 1
  %r = add i32 %x, %y
  ret i32 %r
}

define i32 @down32_1(i32 %a, i32 %b) {
  %x = and i32 %a, -2147483648
  %y = lshr i32 %b, 1
  %r = xor i32 %y, %x
  ret i32 %r
}

define i32 @down32_15(i32 %a, i32 %b) {
  %x = and i32 %a, -131072
  %y = lshr i32 %b, 15
  %r = or i32 %y, %x
  ret i32 %r
}

define i32 @down32_16(i32 %a, i32 %b) {
  %x = and i32 %a, -65536
  %y = lshr i32 %b, 16
  %r = add i32 %y, %x
  ret i32 %r
}

define i32 @down32_31(i32 %a, i32 %b) {
  %x = and i32 %a, -2
  %y = lshr i32 %b, 31
  %r = xor i32 %y, %x
  ret i32 %r
}

define i32 @middle32_1_1(i32 %a, i32 %b) {
  %x = and i32 %a, -3
  %y = and i32 %b, 2
  %r = or i32 %x, %y
  ret i32 %r
}

define i32 @middle32_1_30(i32 %a, i32 %b) {
  %x = and i32 %a, -2147483647
  %y = and i32 %b, 2147483646
  %r = add i32 %x, %y
  ret i32 %r
}

define i32 @middle32_15_2(i32 %a, i32 %b) {
  %x = and i32 %a, -98305
  %y = and i32 %b, 98304
  %r = xor i32 %x, %y
  ret i32 %r
}

define i32 @middle32_16_15(i32 %a, i32 %b) {
  %x = and i32 %a, -2147418113
  %y = and i32 %b, 2147418112
  %r = or i32 %x, %y
  ret i32 %r
}

define i32 @alive32(i32 %a, i32 %b) {
  %x = and i32 %a, -256
  %y = and i32 %b, 255
  %i = or i32 %x, %y
  %r = mul i32 %i, %a
  ret i32 %r
}

define i32 @overlap32(i32 %a, i32 %b) {
  %x = and i32 %a, -241
  %y = and i32 %b, 255
  %r = or i32 %x, %y
  ret i32 %r
}

define i32 @gap32(i32 %a, i32 %b) {
  %x = and i32 %a, -512
  %y = and i32 %b, 255
  %r = or i32 %x, %y
  ret i32 %r
}

define i64 @low64_1(i64 %a, i64 %b) {
  %x = and i64 %a, -2
  %y = and i64 %b, 1
  %r = add i64 %x, %y
  ret i64 %r
}

define i64 @low64_2(i64 %a, i64 %b) {
  %x = and i64 %a, -4
  %y = and i64 %b, 3
  %r = xor i64 %y, %x
  ret i64 %r
}

define i64 @low64_31(i64 %a, i64 %b) {
  %x = and i64 %a, -2147483648
  %y = and i64 %b, 2147483647
  %r = or i64 %x, %y
  ret i64 %r
}

define i64 @low64_32(i64 %a, i64 %b) {
  %x = and i64 %a, -4294967296
  %y = and i64 %b, 4294967295
  %r = add i64 %y, %x
  ret i64 %r
}

define i64 @low64_33(i64 %a, i64 %b) {
  %x = and i64 %a, -8589934592
  %y = and i64 %b, 8589934591
  %r = xor i64 %x, %y
  ret i64 %r
}

define i64 @low64_63(i64 %a, i64 %b) {
  %x = and i64 %a, -9223372036854775808
  %y = and i64 %b, 9223372036854775807
  %r = or i64 %x, %y
  ret i64 %r
}

define i64 @high64_1(i64 %a, i64 %b) {
  %x = and i64 %a, 1
  %y = and i64 %b, -2
  %r = add i64 %x, %y
  ret i64 %r
}

define i64 @high64_31(i64 %a, i64 %b) {
  %x = and i64 %a, 2147483647
  %y = and i64 %b, -2147483648
  %r = xor i64 %x, %y
  ret i64 %r
}

define i64 @high64_32(i64 %a, i64 %b) {
  %x = and i64 %a, 4294967295
  %y = and i64 %b, -4294967296
  %r = or i64 %x, %y
  ret i64 %r
}

define i64 @high64_63(i64 %a, i64 %b) {
  %x = and i64 %a, 9223372036854775807
  %y = and i64 %b, -9223372036854775808
  %r = add i64 %x, %y
  ret i64 %r
}

define i64 @bfi64_1_1(i64 %a, i64 %b) {
  %x = and i64 %a, -3
  %s = shl i64 %b, 1
  %y = and i64 %s, 2
  %r = xor i64 %y, %x
  ret i64 %r
}

define i64 @bfi64_1_62(i64 %a, i64 %b) {
  %x = and i64 %a, -9223372036854775807
  %s = shl i64 %b, 1
  %y = and i64 %s, 9223372036854775806
  %r = or i64 %y, %x
  ret i64 %r
}

define i64 @bfi64_31_1(i64 %a, i64 %b) {
  %x = and i64 %a, -2147483649
  %s = shl i64 %b, 31
  %y = and i64 %s, 2147483648
  %r = add i64 %y, %x
  ret i64 %r
}

define i64 @bfi64_31_2(i64 %a, i64 %b) {
  %x = and i64 %a, -6442450945
  %s = shl i64 %b, 31
  %y = and i64 %s, 6442450944
  %r = xor i64 %y, %x
  ret i64 %r
}

define i64 @bfi64_31_32(i64 %a, i64 %b) {
  %x = and i64 %a, -9223372034707292161
  %s = shl i64 %b, 31
  %y = and i64 %s, 9223372034707292160
  %r = or i64 %y, %x
  ret i64 %r
}

define i64 @bfi64_32_1(i64 %a, i64 %b) {
  %x = and i64 %a, -4294967297
  %s = shl i64 %b, 32
  %y = and i64 %s, 4294967296
  %r = add i64 %y, %x
  ret i64 %r
}

define i64 @bfi64_32_31(i64 %a, i64 %b) {
  %x = and i64 %a, -9223372032559808513
  %s = shl i64 %b, 32
  %y = and i64 %s, 9223372032559808512
  %r = xor i64 %y, %x
  ret i64 %r
}

define i64 @bfi64_63_1(i64 %a, i64 %b) {
  %x = and i64 %a, 9223372036854775807
  %s = shl i64 %b, 63
  %y = and i64 %s, -9223372036854775808
  %r = or i64 %y, %x
  ret i64 %r
}

define i64 @ubfiz64_1_3(i64 %a, i64 %b) {
  %x = and i64 %a, -15
  %l = and i64 %b, 7
  %y = shl i64 %l, 1
  %r = add i64 %x, %y
  ret i64 %r
}

define i64 @ubfiz64_32_31(i64 %a, i64 %b) {
  %x = and i64 %a, -9223372032559808513
  %l = and i64 %b, 2147483647
  %y = shl i64 %l, 32
  %r = xor i64 %x, %y
  ret i64 %r
}

define i64 @ubfiz64_62_1(i64 %a, i64 %b) {
  %x = and i64 %a, -4611686018427387905
  %l = and i64 %b, 1
  %y = shl i64 %l, 62
  %r = or i64 %x, %y
  ret i64 %r
}

define i64 @top64_1(i64 %a, i64 %b) {
  %x = and i64 %a, 1
  %y = shl i64 %b, 1
  %r = add i64 %x, %y
  ret i64 %r
}

define i64 @top64_31(i64 %a, i64 %b) {
  %x = and i64 %a, 2147483647
  %y = shl i64 %b, 31
  %r = xor i64 %x, %y
  ret i64 %r
}

define i64 @top64_32(i64 %a, i64 %b) {
  %x = and i64 %a, 4294967295
  %y = shl i64 %b, 32
  %r = or i64 %x, %y
  ret i64 %r
}

define i64 @top64_63(i64 %a, i64 %b) {
  %x = and i64 %a, 9223372036854775807
  %y = shl i64 %b, 63
  %r = add i64 %x, %y
  ret i64 %r
}

define i64 @extract64_1_1(i64 %a, i64 %b) {
  %x = and i64 %a, -2
  %s = lshr i64 %b, 1
  %y = and i64 %s, 1
  %r = xor i64 %x, %y
  ret i64 %r
}

define i64 @extract64_1_63(i64 %a, i64 %b) {
  %x = and i64 %a, -9223372036854775808
  %s = lshr i64 %b, 1
  %y = and i64 %s, 9223372036854775807
  %r = or i64 %x, %y
  ret i64 %r
}

define i64 @extract64_31_2(i64 %a, i64 %b) {
  %x = and i64 %a, -4
  %s = lshr i64 %b, 31
  %y = and i64 %s, 3
  %r = add i64 %x, %y
  ret i64 %r
}

define i64 @extract64_31_33(i64 %a, i64 %b) {
  %x = and i64 %a, -8589934592
  %s = lshr i64 %b, 31
  %y = and i64 %s, 8589934591
  %r = xor i64 %x, %y
  ret i64 %r
}

define i64 @extract64_32_32(i64 %a, i64 %b) {
  %x = and i64 %a, -4294967296
  %s = lshr i64 %b, 32
  %y = and i64 %s, 4294967295
  %r = or i64 %x, %y
  ret i64 %r
}

define i64 @extract64_63_1(i64 %a, i64 %b) {
  %x = and i64 %a, -2
  %s = lshr i64 %b, 63
  %y = and i64 %s, 1
  %r = add i64 %x, %y
  ret i64 %r
}

define i64 @down64_1(i64 %a, i64 %b) {
  %x = and i64 %a, -9223372036854775808
  %y = lshr i64 %b, 1
  %r = xor i64 %y, %x
  ret i64 %r
}

define i64 @down64_31(i64 %a, i64 %b) {
  %x = and i64 %a, -8589934592
  %y = lshr i64 %b, 31
  %r = or i64 %y, %x
  ret i64 %r
}

define i64 @down64_32(i64 %a, i64 %b) {
  %x = and i64 %a, -4294967296
  %y = lshr i64 %b, 32
  %r = add i64 %y, %x
  ret i64 %r
}

define i64 @down64_63(i64 %a, i64 %b) {
  %x = and i64 %a, -2
  %y = lshr i64 %b, 63
  %r = xor i64 %y, %x
  ret i64 %r
}

define i64 @middle64_1_1(i64 %a, i64 %b) {
  %x = and i64 %a, -3
  %y = and i64 %b, 2
  %r = or i64 %x, %y
  ret i64 %r
}

define i64 @middle64_1_62(i64 %a, i64 %b) {
  %x = and i64 %a, -9223372036854775807
  %y = and i64 %b, 9223372036854775806
  %r = add i64 %x, %y
  ret i64 %r
}

define i64 @middle64_31_2(i64 %a, i64 %b) {
  %x = and i64 %a, -6442450945
  %y = and i64 %b, 6442450944
  %r = xor i64 %x, %y
  ret i64 %r
}

define i64 @middle64_32_31(i64 %a, i64 %b) {
  %x = and i64 %a, -9223372032559808513
  %y = and i64 %b, 9223372032559808512
  %r = or i64 %x, %y
  ret i64 %r
}

define i64 @alive64(i64 %a, i64 %b) {
  %x = and i64 %a, -256
  %y = and i64 %b, 255
  %i = or i64 %x, %y
  %r = mul i64 %i, %a
  ret i64 %r
}

define i64 @overlap64(i64 %a, i64 %b) {
  %x = and i64 %a, -241
  %y = and i64 %b, 255
  %r = or i64 %x, %y
  ret i64 %r
}

define i64 @gap64(i64 %a, i64 %b) {
  %x = and i64 %a, -512
  %y = and i64 %b, 255
  %r = or i64 %x, %y
  ret i64 %r
}
