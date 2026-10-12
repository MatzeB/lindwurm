; Division and remainder by constants, one function each, for
; division_by_constant_check.ll to compare with llc's build.

define i8 @udiv8_1(i8 %x) {
  %r = udiv i8 %x, 1
  ret i8 %r
}

define i8 @udiv8_2(i8 %x) {
  %r = udiv i8 %x, 2
  ret i8 %r
}

define i8 @udiv8_3(i8 %x) {
  %r = udiv i8 %x, 3
  ret i8 %r
}

define i8 @udiv8_4(i8 %x) {
  %r = udiv i8 %x, 4
  ret i8 %r
}

define i8 @udiv8_5(i8 %x) {
  %r = udiv i8 %x, 5
  ret i8 %r
}

define i8 @udiv8_6(i8 %x) {
  %r = udiv i8 %x, 6
  ret i8 %r
}

define i8 @udiv8_7(i8 %x) {
  %r = udiv i8 %x, 7
  ret i8 %r
}

define i8 @udiv8_8(i8 %x) {
  %r = udiv i8 %x, 8
  ret i8 %r
}

define i8 @udiv8_10(i8 %x) {
  %r = udiv i8 %x, 10
  ret i8 %r
}

define i8 @udiv8_12(i8 %x) {
  %r = udiv i8 %x, 12
  ret i8 %r
}

define i8 @udiv8_14(i8 %x) {
  %r = udiv i8 %x, 14
  ret i8 %r
}

define i8 @udiv8_24(i8 %x) {
  %r = udiv i8 %x, 24
  ret i8 %r
}

define i8 @udiv8_28(i8 %x) {
  %r = udiv i8 %x, 28
  ret i8 %r
}

define i8 @udiv8_60(i8 %x) {
  %r = udiv i8 %x, 60
  ret i8 %r
}

define i8 @udiv8_100(i8 %x) {
  %r = udiv i8 %x, 100
  ret i8 %r
}

define i8 @udiv8_127(i8 %x) {
  %r = udiv i8 %x, 127
  ret i8 %r
}

define i8 @udiv8_255(i8 %x) {
  %r = udiv i8 %x, 255
  ret i8 %r
}

define i8 @udiv8_254(i8 %x) {
  %r = udiv i8 %x, 254
  ret i8 %r
}

define i8 @udiv8_128(i8 %x) {
  %r = udiv i8 %x, 128
  ret i8 %r
}

define i8 @udiv8_129(i8 %x) {
  %r = udiv i8 %x, 129
  ret i8 %r
}

define i8 @udiv8_192(i8 %x) {
  %r = udiv i8 %x, 192
  ret i8 %r
}

define i8 @urem8_1(i8 %x) {
  %r = urem i8 %x, 1
  ret i8 %r
}

define i8 @urem8_2(i8 %x) {
  %r = urem i8 %x, 2
  ret i8 %r
}

define i8 @urem8_3(i8 %x) {
  %r = urem i8 %x, 3
  ret i8 %r
}

define i8 @urem8_4(i8 %x) {
  %r = urem i8 %x, 4
  ret i8 %r
}

define i8 @urem8_5(i8 %x) {
  %r = urem i8 %x, 5
  ret i8 %r
}

define i8 @urem8_6(i8 %x) {
  %r = urem i8 %x, 6
  ret i8 %r
}

define i8 @urem8_7(i8 %x) {
  %r = urem i8 %x, 7
  ret i8 %r
}

define i8 @urem8_8(i8 %x) {
  %r = urem i8 %x, 8
  ret i8 %r
}

define i8 @urem8_10(i8 %x) {
  %r = urem i8 %x, 10
  ret i8 %r
}

define i8 @urem8_12(i8 %x) {
  %r = urem i8 %x, 12
  ret i8 %r
}

define i8 @urem8_14(i8 %x) {
  %r = urem i8 %x, 14
  ret i8 %r
}

define i8 @urem8_24(i8 %x) {
  %r = urem i8 %x, 24
  ret i8 %r
}

define i8 @urem8_28(i8 %x) {
  %r = urem i8 %x, 28
  ret i8 %r
}

define i8 @urem8_60(i8 %x) {
  %r = urem i8 %x, 60
  ret i8 %r
}

define i8 @urem8_100(i8 %x) {
  %r = urem i8 %x, 100
  ret i8 %r
}

define i8 @urem8_127(i8 %x) {
  %r = urem i8 %x, 127
  ret i8 %r
}

define i8 @urem8_255(i8 %x) {
  %r = urem i8 %x, 255
  ret i8 %r
}

define i8 @urem8_254(i8 %x) {
  %r = urem i8 %x, 254
  ret i8 %r
}

define i8 @urem8_128(i8 %x) {
  %r = urem i8 %x, 128
  ret i8 %r
}

define i8 @urem8_129(i8 %x) {
  %r = urem i8 %x, 129
  ret i8 %r
}

define i8 @urem8_192(i8 %x) {
  %r = urem i8 %x, 192
  ret i8 %r
}

define i8 @sdiv8_1(i8 %x) {
  %r = sdiv i8 %x, 1
  ret i8 %r
}

define i8 @sdiv8_2(i8 %x) {
  %r = sdiv i8 %x, 2
  ret i8 %r
}

define i8 @sdiv8_3(i8 %x) {
  %r = sdiv i8 %x, 3
  ret i8 %r
}

define i8 @sdiv8_4(i8 %x) {
  %r = sdiv i8 %x, 4
  ret i8 %r
}

define i8 @sdiv8_5(i8 %x) {
  %r = sdiv i8 %x, 5
  ret i8 %r
}

define i8 @sdiv8_6(i8 %x) {
  %r = sdiv i8 %x, 6
  ret i8 %r
}

define i8 @sdiv8_7(i8 %x) {
  %r = sdiv i8 %x, 7
  ret i8 %r
}

define i8 @sdiv8_8(i8 %x) {
  %r = sdiv i8 %x, 8
  ret i8 %r
}

define i8 @sdiv8_10(i8 %x) {
  %r = sdiv i8 %x, 10
  ret i8 %r
}

define i8 @sdiv8_12(i8 %x) {
  %r = sdiv i8 %x, 12
  ret i8 %r
}

define i8 @sdiv8_14(i8 %x) {
  %r = sdiv i8 %x, 14
  ret i8 %r
}

define i8 @sdiv8_24(i8 %x) {
  %r = sdiv i8 %x, 24
  ret i8 %r
}

define i8 @sdiv8_28(i8 %x) {
  %r = sdiv i8 %x, 28
  ret i8 %r
}

define i8 @sdiv8_60(i8 %x) {
  %r = sdiv i8 %x, 60
  ret i8 %r
}

define i8 @sdiv8_100(i8 %x) {
  %r = sdiv i8 %x, 100
  ret i8 %r
}

define i8 @sdiv8_127(i8 %x) {
  %r = sdiv i8 %x, 127
  ret i8 %r
}

define i8 @sdiv8_m1(i8 %x) {
  %r = sdiv i8 %x, -1
  ret i8 %r
}

define i8 @sdiv8_m2(i8 %x) {
  %r = sdiv i8 %x, -2
  ret i8 %r
}

define i8 @sdiv8_m3(i8 %x) {
  %r = sdiv i8 %x, -3
  ret i8 %r
}

define i8 @sdiv8_m7(i8 %x) {
  %r = sdiv i8 %x, -7
  ret i8 %r
}

define i8 @sdiv8_m8(i8 %x) {
  %r = sdiv i8 %x, -8
  ret i8 %r
}

define i8 @sdiv8_m10(i8 %x) {
  %r = sdiv i8 %x, -10
  ret i8 %r
}

define i8 @sdiv8_m12(i8 %x) {
  %r = sdiv i8 %x, -12
  ret i8 %r
}

define i8 @sdiv8_126(i8 %x) {
  %r = sdiv i8 %x, 126
  ret i8 %r
}

define i8 @sdiv8_m128(i8 %x) {
  %r = sdiv i8 %x, -128
  ret i8 %r
}

define i8 @sdiv8_m127(i8 %x) {
  %r = sdiv i8 %x, -127
  ret i8 %r
}

define i8 @sdiv8_64(i8 %x) {
  %r = sdiv i8 %x, 64
  ret i8 %r
}

define i8 @sdiv8_m64(i8 %x) {
  %r = sdiv i8 %x, -64
  ret i8 %r
}

define i8 @srem8_1(i8 %x) {
  %r = srem i8 %x, 1
  ret i8 %r
}

define i8 @srem8_2(i8 %x) {
  %r = srem i8 %x, 2
  ret i8 %r
}

define i8 @srem8_3(i8 %x) {
  %r = srem i8 %x, 3
  ret i8 %r
}

define i8 @srem8_4(i8 %x) {
  %r = srem i8 %x, 4
  ret i8 %r
}

define i8 @srem8_5(i8 %x) {
  %r = srem i8 %x, 5
  ret i8 %r
}

define i8 @srem8_6(i8 %x) {
  %r = srem i8 %x, 6
  ret i8 %r
}

define i8 @srem8_7(i8 %x) {
  %r = srem i8 %x, 7
  ret i8 %r
}

define i8 @srem8_8(i8 %x) {
  %r = srem i8 %x, 8
  ret i8 %r
}

define i8 @srem8_10(i8 %x) {
  %r = srem i8 %x, 10
  ret i8 %r
}

define i8 @srem8_12(i8 %x) {
  %r = srem i8 %x, 12
  ret i8 %r
}

define i8 @srem8_14(i8 %x) {
  %r = srem i8 %x, 14
  ret i8 %r
}

define i8 @srem8_24(i8 %x) {
  %r = srem i8 %x, 24
  ret i8 %r
}

define i8 @srem8_28(i8 %x) {
  %r = srem i8 %x, 28
  ret i8 %r
}

define i8 @srem8_60(i8 %x) {
  %r = srem i8 %x, 60
  ret i8 %r
}

define i8 @srem8_100(i8 %x) {
  %r = srem i8 %x, 100
  ret i8 %r
}

define i8 @srem8_127(i8 %x) {
  %r = srem i8 %x, 127
  ret i8 %r
}

define i8 @srem8_m1(i8 %x) {
  %r = srem i8 %x, -1
  ret i8 %r
}

define i8 @srem8_m2(i8 %x) {
  %r = srem i8 %x, -2
  ret i8 %r
}

define i8 @srem8_m3(i8 %x) {
  %r = srem i8 %x, -3
  ret i8 %r
}

define i8 @srem8_m7(i8 %x) {
  %r = srem i8 %x, -7
  ret i8 %r
}

define i8 @srem8_m8(i8 %x) {
  %r = srem i8 %x, -8
  ret i8 %r
}

define i8 @srem8_m10(i8 %x) {
  %r = srem i8 %x, -10
  ret i8 %r
}

define i8 @srem8_m12(i8 %x) {
  %r = srem i8 %x, -12
  ret i8 %r
}

define i8 @srem8_126(i8 %x) {
  %r = srem i8 %x, 126
  ret i8 %r
}

define i8 @srem8_m128(i8 %x) {
  %r = srem i8 %x, -128
  ret i8 %r
}

define i8 @srem8_m127(i8 %x) {
  %r = srem i8 %x, -127
  ret i8 %r
}

define i8 @srem8_64(i8 %x) {
  %r = srem i8 %x, 64
  ret i8 %r
}

define i8 @srem8_m64(i8 %x) {
  %r = srem i8 %x, -64
  ret i8 %r
}

define i8 @udivx8_1(i8 %x) {
  %r = udiv exact i8 %x, 1
  ret i8 %r
}

define i8 @udivx8_2(i8 %x) {
  %r = udiv exact i8 %x, 2
  ret i8 %r
}

define i8 @udivx8_3(i8 %x) {
  %r = udiv exact i8 %x, 3
  ret i8 %r
}

define i8 @udivx8_4(i8 %x) {
  %r = udiv exact i8 %x, 4
  ret i8 %r
}

define i8 @udivx8_5(i8 %x) {
  %r = udiv exact i8 %x, 5
  ret i8 %r
}

define i8 @udivx8_6(i8 %x) {
  %r = udiv exact i8 %x, 6
  ret i8 %r
}

define i8 @udivx8_7(i8 %x) {
  %r = udiv exact i8 %x, 7
  ret i8 %r
}

define i8 @udivx8_8(i8 %x) {
  %r = udiv exact i8 %x, 8
  ret i8 %r
}

define i8 @udivx8_10(i8 %x) {
  %r = udiv exact i8 %x, 10
  ret i8 %r
}

define i8 @udivx8_12(i8 %x) {
  %r = udiv exact i8 %x, 12
  ret i8 %r
}

define i8 @udivx8_14(i8 %x) {
  %r = udiv exact i8 %x, 14
  ret i8 %r
}

define i8 @udivx8_24(i8 %x) {
  %r = udiv exact i8 %x, 24
  ret i8 %r
}

define i8 @udivx8_28(i8 %x) {
  %r = udiv exact i8 %x, 28
  ret i8 %r
}

define i8 @udivx8_60(i8 %x) {
  %r = udiv exact i8 %x, 60
  ret i8 %r
}

define i8 @udivx8_100(i8 %x) {
  %r = udiv exact i8 %x, 100
  ret i8 %r
}

define i8 @udivx8_127(i8 %x) {
  %r = udiv exact i8 %x, 127
  ret i8 %r
}

define i8 @udivx8_255(i8 %x) {
  %r = udiv exact i8 %x, 255
  ret i8 %r
}

define i8 @udivx8_254(i8 %x) {
  %r = udiv exact i8 %x, 254
  ret i8 %r
}

define i8 @udivx8_128(i8 %x) {
  %r = udiv exact i8 %x, 128
  ret i8 %r
}

define i8 @udivx8_129(i8 %x) {
  %r = udiv exact i8 %x, 129
  ret i8 %r
}

define i8 @udivx8_192(i8 %x) {
  %r = udiv exact i8 %x, 192
  ret i8 %r
}

define i8 @sdivx8_1(i8 %x) {
  %r = sdiv exact i8 %x, 1
  ret i8 %r
}

define i8 @sdivx8_2(i8 %x) {
  %r = sdiv exact i8 %x, 2
  ret i8 %r
}

define i8 @sdivx8_3(i8 %x) {
  %r = sdiv exact i8 %x, 3
  ret i8 %r
}

define i8 @sdivx8_4(i8 %x) {
  %r = sdiv exact i8 %x, 4
  ret i8 %r
}

define i8 @sdivx8_5(i8 %x) {
  %r = sdiv exact i8 %x, 5
  ret i8 %r
}

define i8 @sdivx8_6(i8 %x) {
  %r = sdiv exact i8 %x, 6
  ret i8 %r
}

define i8 @sdivx8_7(i8 %x) {
  %r = sdiv exact i8 %x, 7
  ret i8 %r
}

define i8 @sdivx8_8(i8 %x) {
  %r = sdiv exact i8 %x, 8
  ret i8 %r
}

define i8 @sdivx8_10(i8 %x) {
  %r = sdiv exact i8 %x, 10
  ret i8 %r
}

define i8 @sdivx8_12(i8 %x) {
  %r = sdiv exact i8 %x, 12
  ret i8 %r
}

define i8 @sdivx8_14(i8 %x) {
  %r = sdiv exact i8 %x, 14
  ret i8 %r
}

define i8 @sdivx8_24(i8 %x) {
  %r = sdiv exact i8 %x, 24
  ret i8 %r
}

define i8 @sdivx8_28(i8 %x) {
  %r = sdiv exact i8 %x, 28
  ret i8 %r
}

define i8 @sdivx8_60(i8 %x) {
  %r = sdiv exact i8 %x, 60
  ret i8 %r
}

define i8 @sdivx8_100(i8 %x) {
  %r = sdiv exact i8 %x, 100
  ret i8 %r
}

define i8 @sdivx8_127(i8 %x) {
  %r = sdiv exact i8 %x, 127
  ret i8 %r
}

define i8 @sdivx8_m1(i8 %x) {
  %r = sdiv exact i8 %x, -1
  ret i8 %r
}

define i8 @sdivx8_m2(i8 %x) {
  %r = sdiv exact i8 %x, -2
  ret i8 %r
}

define i8 @sdivx8_m3(i8 %x) {
  %r = sdiv exact i8 %x, -3
  ret i8 %r
}

define i8 @sdivx8_m7(i8 %x) {
  %r = sdiv exact i8 %x, -7
  ret i8 %r
}

define i8 @sdivx8_m8(i8 %x) {
  %r = sdiv exact i8 %x, -8
  ret i8 %r
}

define i8 @sdivx8_m10(i8 %x) {
  %r = sdiv exact i8 %x, -10
  ret i8 %r
}

define i8 @sdivx8_m12(i8 %x) {
  %r = sdiv exact i8 %x, -12
  ret i8 %r
}

define i8 @sdivx8_126(i8 %x) {
  %r = sdiv exact i8 %x, 126
  ret i8 %r
}

define i8 @sdivx8_m128(i8 %x) {
  %r = sdiv exact i8 %x, -128
  ret i8 %r
}

define i8 @sdivx8_m127(i8 %x) {
  %r = sdiv exact i8 %x, -127
  ret i8 %r
}

define i8 @sdivx8_64(i8 %x) {
  %r = sdiv exact i8 %x, 64
  ret i8 %r
}

define i8 @sdivx8_m64(i8 %x) {
  %r = sdiv exact i8 %x, -64
  ret i8 %r
}

define i16 @udiv16_1(i16 %x) {
  %r = udiv i16 %x, 1
  ret i16 %r
}

define i16 @udiv16_2(i16 %x) {
  %r = udiv i16 %x, 2
  ret i16 %r
}

define i16 @udiv16_3(i16 %x) {
  %r = udiv i16 %x, 3
  ret i16 %r
}

define i16 @udiv16_4(i16 %x) {
  %r = udiv i16 %x, 4
  ret i16 %r
}

define i16 @udiv16_5(i16 %x) {
  %r = udiv i16 %x, 5
  ret i16 %r
}

define i16 @udiv16_6(i16 %x) {
  %r = udiv i16 %x, 6
  ret i16 %r
}

define i16 @udiv16_7(i16 %x) {
  %r = udiv i16 %x, 7
  ret i16 %r
}

define i16 @udiv16_8(i16 %x) {
  %r = udiv i16 %x, 8
  ret i16 %r
}

define i16 @udiv16_10(i16 %x) {
  %r = udiv i16 %x, 10
  ret i16 %r
}

define i16 @udiv16_12(i16 %x) {
  %r = udiv i16 %x, 12
  ret i16 %r
}

define i16 @udiv16_14(i16 %x) {
  %r = udiv i16 %x, 14
  ret i16 %r
}

define i16 @udiv16_24(i16 %x) {
  %r = udiv i16 %x, 24
  ret i16 %r
}

define i16 @udiv16_28(i16 %x) {
  %r = udiv i16 %x, 28
  ret i16 %r
}

define i16 @udiv16_60(i16 %x) {
  %r = udiv i16 %x, 60
  ret i16 %r
}

define i16 @udiv16_100(i16 %x) {
  %r = udiv i16 %x, 100
  ret i16 %r
}

define i16 @udiv16_127(i16 %x) {
  %r = udiv i16 %x, 127
  ret i16 %r
}

define i16 @udiv16_641(i16 %x) {
  %r = udiv i16 %x, 641
  ret i16 %r
}

define i16 @udiv16_1000(i16 %x) {
  %r = udiv i16 %x, 1000
  ret i16 %r
}

define i16 @udiv16_65535(i16 %x) {
  %r = udiv i16 %x, 65535
  ret i16 %r
}

define i16 @udiv16_65534(i16 %x) {
  %r = udiv i16 %x, 65534
  ret i16 %r
}

define i16 @udiv16_32768(i16 %x) {
  %r = udiv i16 %x, 32768
  ret i16 %r
}

define i16 @udiv16_32769(i16 %x) {
  %r = udiv i16 %x, 32769
  ret i16 %r
}

define i16 @udiv16_32767(i16 %x) {
  %r = udiv i16 %x, 32767
  ret i16 %r
}

define i16 @udiv16_49152(i16 %x) {
  %r = udiv i16 %x, 49152
  ret i16 %r
}

define i16 @urem16_1(i16 %x) {
  %r = urem i16 %x, 1
  ret i16 %r
}

define i16 @urem16_2(i16 %x) {
  %r = urem i16 %x, 2
  ret i16 %r
}

define i16 @urem16_3(i16 %x) {
  %r = urem i16 %x, 3
  ret i16 %r
}

define i16 @urem16_4(i16 %x) {
  %r = urem i16 %x, 4
  ret i16 %r
}

define i16 @urem16_5(i16 %x) {
  %r = urem i16 %x, 5
  ret i16 %r
}

define i16 @urem16_6(i16 %x) {
  %r = urem i16 %x, 6
  ret i16 %r
}

define i16 @urem16_7(i16 %x) {
  %r = urem i16 %x, 7
  ret i16 %r
}

define i16 @urem16_8(i16 %x) {
  %r = urem i16 %x, 8
  ret i16 %r
}

define i16 @urem16_10(i16 %x) {
  %r = urem i16 %x, 10
  ret i16 %r
}

define i16 @urem16_12(i16 %x) {
  %r = urem i16 %x, 12
  ret i16 %r
}

define i16 @urem16_14(i16 %x) {
  %r = urem i16 %x, 14
  ret i16 %r
}

define i16 @urem16_24(i16 %x) {
  %r = urem i16 %x, 24
  ret i16 %r
}

define i16 @urem16_28(i16 %x) {
  %r = urem i16 %x, 28
  ret i16 %r
}

define i16 @urem16_60(i16 %x) {
  %r = urem i16 %x, 60
  ret i16 %r
}

define i16 @urem16_100(i16 %x) {
  %r = urem i16 %x, 100
  ret i16 %r
}

define i16 @urem16_127(i16 %x) {
  %r = urem i16 %x, 127
  ret i16 %r
}

define i16 @urem16_641(i16 %x) {
  %r = urem i16 %x, 641
  ret i16 %r
}

define i16 @urem16_1000(i16 %x) {
  %r = urem i16 %x, 1000
  ret i16 %r
}

define i16 @urem16_65535(i16 %x) {
  %r = urem i16 %x, 65535
  ret i16 %r
}

define i16 @urem16_65534(i16 %x) {
  %r = urem i16 %x, 65534
  ret i16 %r
}

define i16 @urem16_32768(i16 %x) {
  %r = urem i16 %x, 32768
  ret i16 %r
}

define i16 @urem16_32769(i16 %x) {
  %r = urem i16 %x, 32769
  ret i16 %r
}

define i16 @urem16_32767(i16 %x) {
  %r = urem i16 %x, 32767
  ret i16 %r
}

define i16 @urem16_49152(i16 %x) {
  %r = urem i16 %x, 49152
  ret i16 %r
}

define i16 @sdiv16_1(i16 %x) {
  %r = sdiv i16 %x, 1
  ret i16 %r
}

define i16 @sdiv16_2(i16 %x) {
  %r = sdiv i16 %x, 2
  ret i16 %r
}

define i16 @sdiv16_3(i16 %x) {
  %r = sdiv i16 %x, 3
  ret i16 %r
}

define i16 @sdiv16_4(i16 %x) {
  %r = sdiv i16 %x, 4
  ret i16 %r
}

define i16 @sdiv16_5(i16 %x) {
  %r = sdiv i16 %x, 5
  ret i16 %r
}

define i16 @sdiv16_6(i16 %x) {
  %r = sdiv i16 %x, 6
  ret i16 %r
}

define i16 @sdiv16_7(i16 %x) {
  %r = sdiv i16 %x, 7
  ret i16 %r
}

define i16 @sdiv16_8(i16 %x) {
  %r = sdiv i16 %x, 8
  ret i16 %r
}

define i16 @sdiv16_10(i16 %x) {
  %r = sdiv i16 %x, 10
  ret i16 %r
}

define i16 @sdiv16_12(i16 %x) {
  %r = sdiv i16 %x, 12
  ret i16 %r
}

define i16 @sdiv16_14(i16 %x) {
  %r = sdiv i16 %x, 14
  ret i16 %r
}

define i16 @sdiv16_24(i16 %x) {
  %r = sdiv i16 %x, 24
  ret i16 %r
}

define i16 @sdiv16_28(i16 %x) {
  %r = sdiv i16 %x, 28
  ret i16 %r
}

define i16 @sdiv16_60(i16 %x) {
  %r = sdiv i16 %x, 60
  ret i16 %r
}

define i16 @sdiv16_100(i16 %x) {
  %r = sdiv i16 %x, 100
  ret i16 %r
}

define i16 @sdiv16_127(i16 %x) {
  %r = sdiv i16 %x, 127
  ret i16 %r
}

define i16 @sdiv16_641(i16 %x) {
  %r = sdiv i16 %x, 641
  ret i16 %r
}

define i16 @sdiv16_1000(i16 %x) {
  %r = sdiv i16 %x, 1000
  ret i16 %r
}

define i16 @sdiv16_m1(i16 %x) {
  %r = sdiv i16 %x, -1
  ret i16 %r
}

define i16 @sdiv16_m2(i16 %x) {
  %r = sdiv i16 %x, -2
  ret i16 %r
}

define i16 @sdiv16_m3(i16 %x) {
  %r = sdiv i16 %x, -3
  ret i16 %r
}

define i16 @sdiv16_m7(i16 %x) {
  %r = sdiv i16 %x, -7
  ret i16 %r
}

define i16 @sdiv16_m8(i16 %x) {
  %r = sdiv i16 %x, -8
  ret i16 %r
}

define i16 @sdiv16_m10(i16 %x) {
  %r = sdiv i16 %x, -10
  ret i16 %r
}

define i16 @sdiv16_m12(i16 %x) {
  %r = sdiv i16 %x, -12
  ret i16 %r
}

define i16 @sdiv16_m1000(i16 %x) {
  %r = sdiv i16 %x, -1000
  ret i16 %r
}

define i16 @sdiv16_32767(i16 %x) {
  %r = sdiv i16 %x, 32767
  ret i16 %r
}

define i16 @sdiv16_32766(i16 %x) {
  %r = sdiv i16 %x, 32766
  ret i16 %r
}

define i16 @sdiv16_m32768(i16 %x) {
  %r = sdiv i16 %x, -32768
  ret i16 %r
}

define i16 @sdiv16_m32767(i16 %x) {
  %r = sdiv i16 %x, -32767
  ret i16 %r
}

define i16 @sdiv16_16384(i16 %x) {
  %r = sdiv i16 %x, 16384
  ret i16 %r
}

define i16 @sdiv16_m16384(i16 %x) {
  %r = sdiv i16 %x, -16384
  ret i16 %r
}

define i16 @srem16_1(i16 %x) {
  %r = srem i16 %x, 1
  ret i16 %r
}

define i16 @srem16_2(i16 %x) {
  %r = srem i16 %x, 2
  ret i16 %r
}

define i16 @srem16_3(i16 %x) {
  %r = srem i16 %x, 3
  ret i16 %r
}

define i16 @srem16_4(i16 %x) {
  %r = srem i16 %x, 4
  ret i16 %r
}

define i16 @srem16_5(i16 %x) {
  %r = srem i16 %x, 5
  ret i16 %r
}

define i16 @srem16_6(i16 %x) {
  %r = srem i16 %x, 6
  ret i16 %r
}

define i16 @srem16_7(i16 %x) {
  %r = srem i16 %x, 7
  ret i16 %r
}

define i16 @srem16_8(i16 %x) {
  %r = srem i16 %x, 8
  ret i16 %r
}

define i16 @srem16_10(i16 %x) {
  %r = srem i16 %x, 10
  ret i16 %r
}

define i16 @srem16_12(i16 %x) {
  %r = srem i16 %x, 12
  ret i16 %r
}

define i16 @srem16_14(i16 %x) {
  %r = srem i16 %x, 14
  ret i16 %r
}

define i16 @srem16_24(i16 %x) {
  %r = srem i16 %x, 24
  ret i16 %r
}

define i16 @srem16_28(i16 %x) {
  %r = srem i16 %x, 28
  ret i16 %r
}

define i16 @srem16_60(i16 %x) {
  %r = srem i16 %x, 60
  ret i16 %r
}

define i16 @srem16_100(i16 %x) {
  %r = srem i16 %x, 100
  ret i16 %r
}

define i16 @srem16_127(i16 %x) {
  %r = srem i16 %x, 127
  ret i16 %r
}

define i16 @srem16_641(i16 %x) {
  %r = srem i16 %x, 641
  ret i16 %r
}

define i16 @srem16_1000(i16 %x) {
  %r = srem i16 %x, 1000
  ret i16 %r
}

define i16 @srem16_m1(i16 %x) {
  %r = srem i16 %x, -1
  ret i16 %r
}

define i16 @srem16_m2(i16 %x) {
  %r = srem i16 %x, -2
  ret i16 %r
}

define i16 @srem16_m3(i16 %x) {
  %r = srem i16 %x, -3
  ret i16 %r
}

define i16 @srem16_m7(i16 %x) {
  %r = srem i16 %x, -7
  ret i16 %r
}

define i16 @srem16_m8(i16 %x) {
  %r = srem i16 %x, -8
  ret i16 %r
}

define i16 @srem16_m10(i16 %x) {
  %r = srem i16 %x, -10
  ret i16 %r
}

define i16 @srem16_m12(i16 %x) {
  %r = srem i16 %x, -12
  ret i16 %r
}

define i16 @srem16_m1000(i16 %x) {
  %r = srem i16 %x, -1000
  ret i16 %r
}

define i16 @srem16_32767(i16 %x) {
  %r = srem i16 %x, 32767
  ret i16 %r
}

define i16 @srem16_32766(i16 %x) {
  %r = srem i16 %x, 32766
  ret i16 %r
}

define i16 @srem16_m32768(i16 %x) {
  %r = srem i16 %x, -32768
  ret i16 %r
}

define i16 @srem16_m32767(i16 %x) {
  %r = srem i16 %x, -32767
  ret i16 %r
}

define i16 @srem16_16384(i16 %x) {
  %r = srem i16 %x, 16384
  ret i16 %r
}

define i16 @srem16_m16384(i16 %x) {
  %r = srem i16 %x, -16384
  ret i16 %r
}

define i16 @udivx16_1(i16 %x) {
  %r = udiv exact i16 %x, 1
  ret i16 %r
}

define i16 @udivx16_2(i16 %x) {
  %r = udiv exact i16 %x, 2
  ret i16 %r
}

define i16 @udivx16_3(i16 %x) {
  %r = udiv exact i16 %x, 3
  ret i16 %r
}

define i16 @udivx16_4(i16 %x) {
  %r = udiv exact i16 %x, 4
  ret i16 %r
}

define i16 @udivx16_5(i16 %x) {
  %r = udiv exact i16 %x, 5
  ret i16 %r
}

define i16 @udivx16_6(i16 %x) {
  %r = udiv exact i16 %x, 6
  ret i16 %r
}

define i16 @udivx16_7(i16 %x) {
  %r = udiv exact i16 %x, 7
  ret i16 %r
}

define i16 @udivx16_8(i16 %x) {
  %r = udiv exact i16 %x, 8
  ret i16 %r
}

define i16 @udivx16_10(i16 %x) {
  %r = udiv exact i16 %x, 10
  ret i16 %r
}

define i16 @udivx16_12(i16 %x) {
  %r = udiv exact i16 %x, 12
  ret i16 %r
}

define i16 @udivx16_14(i16 %x) {
  %r = udiv exact i16 %x, 14
  ret i16 %r
}

define i16 @udivx16_24(i16 %x) {
  %r = udiv exact i16 %x, 24
  ret i16 %r
}

define i16 @udivx16_28(i16 %x) {
  %r = udiv exact i16 %x, 28
  ret i16 %r
}

define i16 @udivx16_60(i16 %x) {
  %r = udiv exact i16 %x, 60
  ret i16 %r
}

define i16 @udivx16_100(i16 %x) {
  %r = udiv exact i16 %x, 100
  ret i16 %r
}

define i16 @udivx16_127(i16 %x) {
  %r = udiv exact i16 %x, 127
  ret i16 %r
}

define i16 @udivx16_641(i16 %x) {
  %r = udiv exact i16 %x, 641
  ret i16 %r
}

define i16 @udivx16_1000(i16 %x) {
  %r = udiv exact i16 %x, 1000
  ret i16 %r
}

define i16 @udivx16_65535(i16 %x) {
  %r = udiv exact i16 %x, 65535
  ret i16 %r
}

define i16 @udivx16_65534(i16 %x) {
  %r = udiv exact i16 %x, 65534
  ret i16 %r
}

define i16 @udivx16_32768(i16 %x) {
  %r = udiv exact i16 %x, 32768
  ret i16 %r
}

define i16 @udivx16_32769(i16 %x) {
  %r = udiv exact i16 %x, 32769
  ret i16 %r
}

define i16 @udivx16_32767(i16 %x) {
  %r = udiv exact i16 %x, 32767
  ret i16 %r
}

define i16 @udivx16_49152(i16 %x) {
  %r = udiv exact i16 %x, 49152
  ret i16 %r
}

define i16 @sdivx16_1(i16 %x) {
  %r = sdiv exact i16 %x, 1
  ret i16 %r
}

define i16 @sdivx16_2(i16 %x) {
  %r = sdiv exact i16 %x, 2
  ret i16 %r
}

define i16 @sdivx16_3(i16 %x) {
  %r = sdiv exact i16 %x, 3
  ret i16 %r
}

define i16 @sdivx16_4(i16 %x) {
  %r = sdiv exact i16 %x, 4
  ret i16 %r
}

define i16 @sdivx16_5(i16 %x) {
  %r = sdiv exact i16 %x, 5
  ret i16 %r
}

define i16 @sdivx16_6(i16 %x) {
  %r = sdiv exact i16 %x, 6
  ret i16 %r
}

define i16 @sdivx16_7(i16 %x) {
  %r = sdiv exact i16 %x, 7
  ret i16 %r
}

define i16 @sdivx16_8(i16 %x) {
  %r = sdiv exact i16 %x, 8
  ret i16 %r
}

define i16 @sdivx16_10(i16 %x) {
  %r = sdiv exact i16 %x, 10
  ret i16 %r
}

define i16 @sdivx16_12(i16 %x) {
  %r = sdiv exact i16 %x, 12
  ret i16 %r
}

define i16 @sdivx16_14(i16 %x) {
  %r = sdiv exact i16 %x, 14
  ret i16 %r
}

define i16 @sdivx16_24(i16 %x) {
  %r = sdiv exact i16 %x, 24
  ret i16 %r
}

define i16 @sdivx16_28(i16 %x) {
  %r = sdiv exact i16 %x, 28
  ret i16 %r
}

define i16 @sdivx16_60(i16 %x) {
  %r = sdiv exact i16 %x, 60
  ret i16 %r
}

define i16 @sdivx16_100(i16 %x) {
  %r = sdiv exact i16 %x, 100
  ret i16 %r
}

define i16 @sdivx16_127(i16 %x) {
  %r = sdiv exact i16 %x, 127
  ret i16 %r
}

define i16 @sdivx16_641(i16 %x) {
  %r = sdiv exact i16 %x, 641
  ret i16 %r
}

define i16 @sdivx16_1000(i16 %x) {
  %r = sdiv exact i16 %x, 1000
  ret i16 %r
}

define i16 @sdivx16_m1(i16 %x) {
  %r = sdiv exact i16 %x, -1
  ret i16 %r
}

define i16 @sdivx16_m2(i16 %x) {
  %r = sdiv exact i16 %x, -2
  ret i16 %r
}

define i16 @sdivx16_m3(i16 %x) {
  %r = sdiv exact i16 %x, -3
  ret i16 %r
}

define i16 @sdivx16_m7(i16 %x) {
  %r = sdiv exact i16 %x, -7
  ret i16 %r
}

define i16 @sdivx16_m8(i16 %x) {
  %r = sdiv exact i16 %x, -8
  ret i16 %r
}

define i16 @sdivx16_m10(i16 %x) {
  %r = sdiv exact i16 %x, -10
  ret i16 %r
}

define i16 @sdivx16_m12(i16 %x) {
  %r = sdiv exact i16 %x, -12
  ret i16 %r
}

define i16 @sdivx16_m1000(i16 %x) {
  %r = sdiv exact i16 %x, -1000
  ret i16 %r
}

define i16 @sdivx16_32767(i16 %x) {
  %r = sdiv exact i16 %x, 32767
  ret i16 %r
}

define i16 @sdivx16_32766(i16 %x) {
  %r = sdiv exact i16 %x, 32766
  ret i16 %r
}

define i16 @sdivx16_m32768(i16 %x) {
  %r = sdiv exact i16 %x, -32768
  ret i16 %r
}

define i16 @sdivx16_m32767(i16 %x) {
  %r = sdiv exact i16 %x, -32767
  ret i16 %r
}

define i16 @sdivx16_16384(i16 %x) {
  %r = sdiv exact i16 %x, 16384
  ret i16 %r
}

define i16 @sdivx16_m16384(i16 %x) {
  %r = sdiv exact i16 %x, -16384
  ret i16 %r
}

define i32 @udiv32_1(i32 %x) {
  %r = udiv i32 %x, 1
  ret i32 %r
}

define i32 @udiv32_2(i32 %x) {
  %r = udiv i32 %x, 2
  ret i32 %r
}

define i32 @udiv32_3(i32 %x) {
  %r = udiv i32 %x, 3
  ret i32 %r
}

define i32 @udiv32_4(i32 %x) {
  %r = udiv i32 %x, 4
  ret i32 %r
}

define i32 @udiv32_5(i32 %x) {
  %r = udiv i32 %x, 5
  ret i32 %r
}

define i32 @udiv32_6(i32 %x) {
  %r = udiv i32 %x, 6
  ret i32 %r
}

define i32 @udiv32_7(i32 %x) {
  %r = udiv i32 %x, 7
  ret i32 %r
}

define i32 @udiv32_8(i32 %x) {
  %r = udiv i32 %x, 8
  ret i32 %r
}

define i32 @udiv32_10(i32 %x) {
  %r = udiv i32 %x, 10
  ret i32 %r
}

define i32 @udiv32_12(i32 %x) {
  %r = udiv i32 %x, 12
  ret i32 %r
}

define i32 @udiv32_14(i32 %x) {
  %r = udiv i32 %x, 14
  ret i32 %r
}

define i32 @udiv32_24(i32 %x) {
  %r = udiv i32 %x, 24
  ret i32 %r
}

define i32 @udiv32_28(i32 %x) {
  %r = udiv i32 %x, 28
  ret i32 %r
}

define i32 @udiv32_60(i32 %x) {
  %r = udiv i32 %x, 60
  ret i32 %r
}

define i32 @udiv32_100(i32 %x) {
  %r = udiv i32 %x, 100
  ret i32 %r
}

define i32 @udiv32_127(i32 %x) {
  %r = udiv i32 %x, 127
  ret i32 %r
}

define i32 @udiv32_641(i32 %x) {
  %r = udiv i32 %x, 641
  ret i32 %r
}

define i32 @udiv32_1000(i32 %x) {
  %r = udiv i32 %x, 1000
  ret i32 %r
}

define i32 @udiv32_6700417(i32 %x) {
  %r = udiv i32 %x, 6700417
  ret i32 %r
}

define i32 @udiv32_1000000000(i32 %x) {
  %r = udiv i32 %x, 1000000000
  ret i32 %r
}

define i32 @udiv32_1048576(i32 %x) {
  %r = udiv i32 %x, 1048576
  ret i32 %r
}

define i32 @udiv32_2147483647(i32 %x) {
  %r = udiv i32 %x, 2147483647
  ret i32 %r
}

define i32 @udiv32_4294967295(i32 %x) {
  %r = udiv i32 %x, 4294967295
  ret i32 %r
}

define i32 @udiv32_4294967294(i32 %x) {
  %r = udiv i32 %x, 4294967294
  ret i32 %r
}

define i32 @udiv32_2147483648(i32 %x) {
  %r = udiv i32 %x, 2147483648
  ret i32 %r
}

define i32 @udiv32_2147483649(i32 %x) {
  %r = udiv i32 %x, 2147483649
  ret i32 %r
}

define i32 @udiv32_3221225472(i32 %x) {
  %r = udiv i32 %x, 3221225472
  ret i32 %r
}

define i32 @urem32_1(i32 %x) {
  %r = urem i32 %x, 1
  ret i32 %r
}

define i32 @urem32_2(i32 %x) {
  %r = urem i32 %x, 2
  ret i32 %r
}

define i32 @urem32_3(i32 %x) {
  %r = urem i32 %x, 3
  ret i32 %r
}

define i32 @urem32_4(i32 %x) {
  %r = urem i32 %x, 4
  ret i32 %r
}

define i32 @urem32_5(i32 %x) {
  %r = urem i32 %x, 5
  ret i32 %r
}

define i32 @urem32_6(i32 %x) {
  %r = urem i32 %x, 6
  ret i32 %r
}

define i32 @urem32_7(i32 %x) {
  %r = urem i32 %x, 7
  ret i32 %r
}

define i32 @urem32_8(i32 %x) {
  %r = urem i32 %x, 8
  ret i32 %r
}

define i32 @urem32_10(i32 %x) {
  %r = urem i32 %x, 10
  ret i32 %r
}

define i32 @urem32_12(i32 %x) {
  %r = urem i32 %x, 12
  ret i32 %r
}

define i32 @urem32_14(i32 %x) {
  %r = urem i32 %x, 14
  ret i32 %r
}

define i32 @urem32_24(i32 %x) {
  %r = urem i32 %x, 24
  ret i32 %r
}

define i32 @urem32_28(i32 %x) {
  %r = urem i32 %x, 28
  ret i32 %r
}

define i32 @urem32_60(i32 %x) {
  %r = urem i32 %x, 60
  ret i32 %r
}

define i32 @urem32_100(i32 %x) {
  %r = urem i32 %x, 100
  ret i32 %r
}

define i32 @urem32_127(i32 %x) {
  %r = urem i32 %x, 127
  ret i32 %r
}

define i32 @urem32_641(i32 %x) {
  %r = urem i32 %x, 641
  ret i32 %r
}

define i32 @urem32_1000(i32 %x) {
  %r = urem i32 %x, 1000
  ret i32 %r
}

define i32 @urem32_6700417(i32 %x) {
  %r = urem i32 %x, 6700417
  ret i32 %r
}

define i32 @urem32_1000000000(i32 %x) {
  %r = urem i32 %x, 1000000000
  ret i32 %r
}

define i32 @urem32_1048576(i32 %x) {
  %r = urem i32 %x, 1048576
  ret i32 %r
}

define i32 @urem32_2147483647(i32 %x) {
  %r = urem i32 %x, 2147483647
  ret i32 %r
}

define i32 @urem32_4294967295(i32 %x) {
  %r = urem i32 %x, 4294967295
  ret i32 %r
}

define i32 @urem32_4294967294(i32 %x) {
  %r = urem i32 %x, 4294967294
  ret i32 %r
}

define i32 @urem32_2147483648(i32 %x) {
  %r = urem i32 %x, 2147483648
  ret i32 %r
}

define i32 @urem32_2147483649(i32 %x) {
  %r = urem i32 %x, 2147483649
  ret i32 %r
}

define i32 @urem32_3221225472(i32 %x) {
  %r = urem i32 %x, 3221225472
  ret i32 %r
}

define i32 @sdiv32_1(i32 %x) {
  %r = sdiv i32 %x, 1
  ret i32 %r
}

define i32 @sdiv32_2(i32 %x) {
  %r = sdiv i32 %x, 2
  ret i32 %r
}

define i32 @sdiv32_3(i32 %x) {
  %r = sdiv i32 %x, 3
  ret i32 %r
}

define i32 @sdiv32_4(i32 %x) {
  %r = sdiv i32 %x, 4
  ret i32 %r
}

define i32 @sdiv32_5(i32 %x) {
  %r = sdiv i32 %x, 5
  ret i32 %r
}

define i32 @sdiv32_6(i32 %x) {
  %r = sdiv i32 %x, 6
  ret i32 %r
}

define i32 @sdiv32_7(i32 %x) {
  %r = sdiv i32 %x, 7
  ret i32 %r
}

define i32 @sdiv32_8(i32 %x) {
  %r = sdiv i32 %x, 8
  ret i32 %r
}

define i32 @sdiv32_10(i32 %x) {
  %r = sdiv i32 %x, 10
  ret i32 %r
}

define i32 @sdiv32_12(i32 %x) {
  %r = sdiv i32 %x, 12
  ret i32 %r
}

define i32 @sdiv32_14(i32 %x) {
  %r = sdiv i32 %x, 14
  ret i32 %r
}

define i32 @sdiv32_24(i32 %x) {
  %r = sdiv i32 %x, 24
  ret i32 %r
}

define i32 @sdiv32_28(i32 %x) {
  %r = sdiv i32 %x, 28
  ret i32 %r
}

define i32 @sdiv32_60(i32 %x) {
  %r = sdiv i32 %x, 60
  ret i32 %r
}

define i32 @sdiv32_100(i32 %x) {
  %r = sdiv i32 %x, 100
  ret i32 %r
}

define i32 @sdiv32_127(i32 %x) {
  %r = sdiv i32 %x, 127
  ret i32 %r
}

define i32 @sdiv32_641(i32 %x) {
  %r = sdiv i32 %x, 641
  ret i32 %r
}

define i32 @sdiv32_1000(i32 %x) {
  %r = sdiv i32 %x, 1000
  ret i32 %r
}

define i32 @sdiv32_6700417(i32 %x) {
  %r = sdiv i32 %x, 6700417
  ret i32 %r
}

define i32 @sdiv32_1000000000(i32 %x) {
  %r = sdiv i32 %x, 1000000000
  ret i32 %r
}

define i32 @sdiv32_1048576(i32 %x) {
  %r = sdiv i32 %x, 1048576
  ret i32 %r
}

define i32 @sdiv32_2147483647(i32 %x) {
  %r = sdiv i32 %x, 2147483647
  ret i32 %r
}

define i32 @sdiv32_m1(i32 %x) {
  %r = sdiv i32 %x, -1
  ret i32 %r
}

define i32 @sdiv32_m2(i32 %x) {
  %r = sdiv i32 %x, -2
  ret i32 %r
}

define i32 @sdiv32_m3(i32 %x) {
  %r = sdiv i32 %x, -3
  ret i32 %r
}

define i32 @sdiv32_m7(i32 %x) {
  %r = sdiv i32 %x, -7
  ret i32 %r
}

define i32 @sdiv32_m8(i32 %x) {
  %r = sdiv i32 %x, -8
  ret i32 %r
}

define i32 @sdiv32_m10(i32 %x) {
  %r = sdiv i32 %x, -10
  ret i32 %r
}

define i32 @sdiv32_m12(i32 %x) {
  %r = sdiv i32 %x, -12
  ret i32 %r
}

define i32 @sdiv32_m1000(i32 %x) {
  %r = sdiv i32 %x, -1000
  ret i32 %r
}

define i32 @sdiv32_m1048576(i32 %x) {
  %r = sdiv i32 %x, -1048576
  ret i32 %r
}

define i32 @sdiv32_m1000000000(i32 %x) {
  %r = sdiv i32 %x, -1000000000
  ret i32 %r
}

define i32 @sdiv32_2147483646(i32 %x) {
  %r = sdiv i32 %x, 2147483646
  ret i32 %r
}

define i32 @sdiv32_m2147483648(i32 %x) {
  %r = sdiv i32 %x, -2147483648
  ret i32 %r
}

define i32 @sdiv32_m2147483647(i32 %x) {
  %r = sdiv i32 %x, -2147483647
  ret i32 %r
}

define i32 @sdiv32_1073741824(i32 %x) {
  %r = sdiv i32 %x, 1073741824
  ret i32 %r
}

define i32 @sdiv32_m1073741824(i32 %x) {
  %r = sdiv i32 %x, -1073741824
  ret i32 %r
}

define i32 @srem32_1(i32 %x) {
  %r = srem i32 %x, 1
  ret i32 %r
}

define i32 @srem32_2(i32 %x) {
  %r = srem i32 %x, 2
  ret i32 %r
}

define i32 @srem32_3(i32 %x) {
  %r = srem i32 %x, 3
  ret i32 %r
}

define i32 @srem32_4(i32 %x) {
  %r = srem i32 %x, 4
  ret i32 %r
}

define i32 @srem32_5(i32 %x) {
  %r = srem i32 %x, 5
  ret i32 %r
}

define i32 @srem32_6(i32 %x) {
  %r = srem i32 %x, 6
  ret i32 %r
}

define i32 @srem32_7(i32 %x) {
  %r = srem i32 %x, 7
  ret i32 %r
}

define i32 @srem32_8(i32 %x) {
  %r = srem i32 %x, 8
  ret i32 %r
}

define i32 @srem32_10(i32 %x) {
  %r = srem i32 %x, 10
  ret i32 %r
}

define i32 @srem32_12(i32 %x) {
  %r = srem i32 %x, 12
  ret i32 %r
}

define i32 @srem32_14(i32 %x) {
  %r = srem i32 %x, 14
  ret i32 %r
}

define i32 @srem32_24(i32 %x) {
  %r = srem i32 %x, 24
  ret i32 %r
}

define i32 @srem32_28(i32 %x) {
  %r = srem i32 %x, 28
  ret i32 %r
}

define i32 @srem32_60(i32 %x) {
  %r = srem i32 %x, 60
  ret i32 %r
}

define i32 @srem32_100(i32 %x) {
  %r = srem i32 %x, 100
  ret i32 %r
}

define i32 @srem32_127(i32 %x) {
  %r = srem i32 %x, 127
  ret i32 %r
}

define i32 @srem32_641(i32 %x) {
  %r = srem i32 %x, 641
  ret i32 %r
}

define i32 @srem32_1000(i32 %x) {
  %r = srem i32 %x, 1000
  ret i32 %r
}

define i32 @srem32_6700417(i32 %x) {
  %r = srem i32 %x, 6700417
  ret i32 %r
}

define i32 @srem32_1000000000(i32 %x) {
  %r = srem i32 %x, 1000000000
  ret i32 %r
}

define i32 @srem32_1048576(i32 %x) {
  %r = srem i32 %x, 1048576
  ret i32 %r
}

define i32 @srem32_2147483647(i32 %x) {
  %r = srem i32 %x, 2147483647
  ret i32 %r
}

define i32 @srem32_m1(i32 %x) {
  %r = srem i32 %x, -1
  ret i32 %r
}

define i32 @srem32_m2(i32 %x) {
  %r = srem i32 %x, -2
  ret i32 %r
}

define i32 @srem32_m3(i32 %x) {
  %r = srem i32 %x, -3
  ret i32 %r
}

define i32 @srem32_m7(i32 %x) {
  %r = srem i32 %x, -7
  ret i32 %r
}

define i32 @srem32_m8(i32 %x) {
  %r = srem i32 %x, -8
  ret i32 %r
}

define i32 @srem32_m10(i32 %x) {
  %r = srem i32 %x, -10
  ret i32 %r
}

define i32 @srem32_m12(i32 %x) {
  %r = srem i32 %x, -12
  ret i32 %r
}

define i32 @srem32_m1000(i32 %x) {
  %r = srem i32 %x, -1000
  ret i32 %r
}

define i32 @srem32_m1048576(i32 %x) {
  %r = srem i32 %x, -1048576
  ret i32 %r
}

define i32 @srem32_m1000000000(i32 %x) {
  %r = srem i32 %x, -1000000000
  ret i32 %r
}

define i32 @srem32_2147483646(i32 %x) {
  %r = srem i32 %x, 2147483646
  ret i32 %r
}

define i32 @srem32_m2147483648(i32 %x) {
  %r = srem i32 %x, -2147483648
  ret i32 %r
}

define i32 @srem32_m2147483647(i32 %x) {
  %r = srem i32 %x, -2147483647
  ret i32 %r
}

define i32 @srem32_1073741824(i32 %x) {
  %r = srem i32 %x, 1073741824
  ret i32 %r
}

define i32 @srem32_m1073741824(i32 %x) {
  %r = srem i32 %x, -1073741824
  ret i32 %r
}

define i32 @udivx32_1(i32 %x) {
  %r = udiv exact i32 %x, 1
  ret i32 %r
}

define i32 @udivx32_2(i32 %x) {
  %r = udiv exact i32 %x, 2
  ret i32 %r
}

define i32 @udivx32_3(i32 %x) {
  %r = udiv exact i32 %x, 3
  ret i32 %r
}

define i32 @udivx32_4(i32 %x) {
  %r = udiv exact i32 %x, 4
  ret i32 %r
}

define i32 @udivx32_5(i32 %x) {
  %r = udiv exact i32 %x, 5
  ret i32 %r
}

define i32 @udivx32_6(i32 %x) {
  %r = udiv exact i32 %x, 6
  ret i32 %r
}

define i32 @udivx32_7(i32 %x) {
  %r = udiv exact i32 %x, 7
  ret i32 %r
}

define i32 @udivx32_8(i32 %x) {
  %r = udiv exact i32 %x, 8
  ret i32 %r
}

define i32 @udivx32_10(i32 %x) {
  %r = udiv exact i32 %x, 10
  ret i32 %r
}

define i32 @udivx32_12(i32 %x) {
  %r = udiv exact i32 %x, 12
  ret i32 %r
}

define i32 @udivx32_14(i32 %x) {
  %r = udiv exact i32 %x, 14
  ret i32 %r
}

define i32 @udivx32_24(i32 %x) {
  %r = udiv exact i32 %x, 24
  ret i32 %r
}

define i32 @udivx32_28(i32 %x) {
  %r = udiv exact i32 %x, 28
  ret i32 %r
}

define i32 @udivx32_60(i32 %x) {
  %r = udiv exact i32 %x, 60
  ret i32 %r
}

define i32 @udivx32_100(i32 %x) {
  %r = udiv exact i32 %x, 100
  ret i32 %r
}

define i32 @udivx32_127(i32 %x) {
  %r = udiv exact i32 %x, 127
  ret i32 %r
}

define i32 @udivx32_641(i32 %x) {
  %r = udiv exact i32 %x, 641
  ret i32 %r
}

define i32 @udivx32_1000(i32 %x) {
  %r = udiv exact i32 %x, 1000
  ret i32 %r
}

define i32 @udivx32_6700417(i32 %x) {
  %r = udiv exact i32 %x, 6700417
  ret i32 %r
}

define i32 @udivx32_1000000000(i32 %x) {
  %r = udiv exact i32 %x, 1000000000
  ret i32 %r
}

define i32 @udivx32_1048576(i32 %x) {
  %r = udiv exact i32 %x, 1048576
  ret i32 %r
}

define i32 @udivx32_2147483647(i32 %x) {
  %r = udiv exact i32 %x, 2147483647
  ret i32 %r
}

define i32 @udivx32_4294967295(i32 %x) {
  %r = udiv exact i32 %x, 4294967295
  ret i32 %r
}

define i32 @udivx32_4294967294(i32 %x) {
  %r = udiv exact i32 %x, 4294967294
  ret i32 %r
}

define i32 @udivx32_2147483648(i32 %x) {
  %r = udiv exact i32 %x, 2147483648
  ret i32 %r
}

define i32 @udivx32_2147483649(i32 %x) {
  %r = udiv exact i32 %x, 2147483649
  ret i32 %r
}

define i32 @udivx32_3221225472(i32 %x) {
  %r = udiv exact i32 %x, 3221225472
  ret i32 %r
}

define i32 @sdivx32_1(i32 %x) {
  %r = sdiv exact i32 %x, 1
  ret i32 %r
}

define i32 @sdivx32_2(i32 %x) {
  %r = sdiv exact i32 %x, 2
  ret i32 %r
}

define i32 @sdivx32_3(i32 %x) {
  %r = sdiv exact i32 %x, 3
  ret i32 %r
}

define i32 @sdivx32_4(i32 %x) {
  %r = sdiv exact i32 %x, 4
  ret i32 %r
}

define i32 @sdivx32_5(i32 %x) {
  %r = sdiv exact i32 %x, 5
  ret i32 %r
}

define i32 @sdivx32_6(i32 %x) {
  %r = sdiv exact i32 %x, 6
  ret i32 %r
}

define i32 @sdivx32_7(i32 %x) {
  %r = sdiv exact i32 %x, 7
  ret i32 %r
}

define i32 @sdivx32_8(i32 %x) {
  %r = sdiv exact i32 %x, 8
  ret i32 %r
}

define i32 @sdivx32_10(i32 %x) {
  %r = sdiv exact i32 %x, 10
  ret i32 %r
}

define i32 @sdivx32_12(i32 %x) {
  %r = sdiv exact i32 %x, 12
  ret i32 %r
}

define i32 @sdivx32_14(i32 %x) {
  %r = sdiv exact i32 %x, 14
  ret i32 %r
}

define i32 @sdivx32_24(i32 %x) {
  %r = sdiv exact i32 %x, 24
  ret i32 %r
}

define i32 @sdivx32_28(i32 %x) {
  %r = sdiv exact i32 %x, 28
  ret i32 %r
}

define i32 @sdivx32_60(i32 %x) {
  %r = sdiv exact i32 %x, 60
  ret i32 %r
}

define i32 @sdivx32_100(i32 %x) {
  %r = sdiv exact i32 %x, 100
  ret i32 %r
}

define i32 @sdivx32_127(i32 %x) {
  %r = sdiv exact i32 %x, 127
  ret i32 %r
}

define i32 @sdivx32_641(i32 %x) {
  %r = sdiv exact i32 %x, 641
  ret i32 %r
}

define i32 @sdivx32_1000(i32 %x) {
  %r = sdiv exact i32 %x, 1000
  ret i32 %r
}

define i32 @sdivx32_6700417(i32 %x) {
  %r = sdiv exact i32 %x, 6700417
  ret i32 %r
}

define i32 @sdivx32_1000000000(i32 %x) {
  %r = sdiv exact i32 %x, 1000000000
  ret i32 %r
}

define i32 @sdivx32_1048576(i32 %x) {
  %r = sdiv exact i32 %x, 1048576
  ret i32 %r
}

define i32 @sdivx32_2147483647(i32 %x) {
  %r = sdiv exact i32 %x, 2147483647
  ret i32 %r
}

define i32 @sdivx32_m1(i32 %x) {
  %r = sdiv exact i32 %x, -1
  ret i32 %r
}

define i32 @sdivx32_m2(i32 %x) {
  %r = sdiv exact i32 %x, -2
  ret i32 %r
}

define i32 @sdivx32_m3(i32 %x) {
  %r = sdiv exact i32 %x, -3
  ret i32 %r
}

define i32 @sdivx32_m7(i32 %x) {
  %r = sdiv exact i32 %x, -7
  ret i32 %r
}

define i32 @sdivx32_m8(i32 %x) {
  %r = sdiv exact i32 %x, -8
  ret i32 %r
}

define i32 @sdivx32_m10(i32 %x) {
  %r = sdiv exact i32 %x, -10
  ret i32 %r
}

define i32 @sdivx32_m12(i32 %x) {
  %r = sdiv exact i32 %x, -12
  ret i32 %r
}

define i32 @sdivx32_m1000(i32 %x) {
  %r = sdiv exact i32 %x, -1000
  ret i32 %r
}

define i32 @sdivx32_m1048576(i32 %x) {
  %r = sdiv exact i32 %x, -1048576
  ret i32 %r
}

define i32 @sdivx32_m1000000000(i32 %x) {
  %r = sdiv exact i32 %x, -1000000000
  ret i32 %r
}

define i32 @sdivx32_2147483646(i32 %x) {
  %r = sdiv exact i32 %x, 2147483646
  ret i32 %r
}

define i32 @sdivx32_m2147483648(i32 %x) {
  %r = sdiv exact i32 %x, -2147483648
  ret i32 %r
}

define i32 @sdivx32_m2147483647(i32 %x) {
  %r = sdiv exact i32 %x, -2147483647
  ret i32 %r
}

define i32 @sdivx32_1073741824(i32 %x) {
  %r = sdiv exact i32 %x, 1073741824
  ret i32 %r
}

define i32 @sdivx32_m1073741824(i32 %x) {
  %r = sdiv exact i32 %x, -1073741824
  ret i32 %r
}

define i64 @udiv64_1(i64 %x) {
  %r = udiv i64 %x, 1
  ret i64 %r
}

define i64 @udiv64_2(i64 %x) {
  %r = udiv i64 %x, 2
  ret i64 %r
}

define i64 @udiv64_3(i64 %x) {
  %r = udiv i64 %x, 3
  ret i64 %r
}

define i64 @udiv64_4(i64 %x) {
  %r = udiv i64 %x, 4
  ret i64 %r
}

define i64 @udiv64_5(i64 %x) {
  %r = udiv i64 %x, 5
  ret i64 %r
}

define i64 @udiv64_6(i64 %x) {
  %r = udiv i64 %x, 6
  ret i64 %r
}

define i64 @udiv64_7(i64 %x) {
  %r = udiv i64 %x, 7
  ret i64 %r
}

define i64 @udiv64_8(i64 %x) {
  %r = udiv i64 %x, 8
  ret i64 %r
}

define i64 @udiv64_10(i64 %x) {
  %r = udiv i64 %x, 10
  ret i64 %r
}

define i64 @udiv64_12(i64 %x) {
  %r = udiv i64 %x, 12
  ret i64 %r
}

define i64 @udiv64_14(i64 %x) {
  %r = udiv i64 %x, 14
  ret i64 %r
}

define i64 @udiv64_24(i64 %x) {
  %r = udiv i64 %x, 24
  ret i64 %r
}

define i64 @udiv64_28(i64 %x) {
  %r = udiv i64 %x, 28
  ret i64 %r
}

define i64 @udiv64_60(i64 %x) {
  %r = udiv i64 %x, 60
  ret i64 %r
}

define i64 @udiv64_100(i64 %x) {
  %r = udiv i64 %x, 100
  ret i64 %r
}

define i64 @udiv64_127(i64 %x) {
  %r = udiv i64 %x, 127
  ret i64 %r
}

define i64 @udiv64_641(i64 %x) {
  %r = udiv i64 %x, 641
  ret i64 %r
}

define i64 @udiv64_1000(i64 %x) {
  %r = udiv i64 %x, 1000
  ret i64 %r
}

define i64 @udiv64_6700417(i64 %x) {
  %r = udiv i64 %x, 6700417
  ret i64 %r
}

define i64 @udiv64_1000000000(i64 %x) {
  %r = udiv i64 %x, 1000000000
  ret i64 %r
}

define i64 @udiv64_1048576(i64 %x) {
  %r = udiv i64 %x, 1048576
  ret i64 %r
}

define i64 @udiv64_2147483647(i64 %x) {
  %r = udiv i64 %x, 2147483647
  ret i64 %r
}

define i64 @udiv64_2305843009213693951(i64 %x) {
  %r = udiv i64 %x, 2305843009213693951
  ret i64 %r
}

define i64 @udiv64_18446744073709551615(i64 %x) {
  %r = udiv i64 %x, 18446744073709551615
  ret i64 %r
}

define i64 @udiv64_18446744073709551614(i64 %x) {
  %r = udiv i64 %x, 18446744073709551614
  ret i64 %r
}

define i64 @udiv64_9223372036854775808(i64 %x) {
  %r = udiv i64 %x, 9223372036854775808
  ret i64 %r
}

define i64 @udiv64_9223372036854775809(i64 %x) {
  %r = udiv i64 %x, 9223372036854775809
  ret i64 %r
}

define i64 @udiv64_9223372036854775807(i64 %x) {
  %r = udiv i64 %x, 9223372036854775807
  ret i64 %r
}

define i64 @udiv64_1000000000000000000(i64 %x) {
  %r = udiv i64 %x, 1000000000000000000
  ret i64 %r
}

define i64 @udiv64_13835058055282163712(i64 %x) {
  %r = udiv i64 %x, 13835058055282163712
  ret i64 %r
}

define i64 @urem64_1(i64 %x) {
  %r = urem i64 %x, 1
  ret i64 %r
}

define i64 @urem64_2(i64 %x) {
  %r = urem i64 %x, 2
  ret i64 %r
}

define i64 @urem64_3(i64 %x) {
  %r = urem i64 %x, 3
  ret i64 %r
}

define i64 @urem64_4(i64 %x) {
  %r = urem i64 %x, 4
  ret i64 %r
}

define i64 @urem64_5(i64 %x) {
  %r = urem i64 %x, 5
  ret i64 %r
}

define i64 @urem64_6(i64 %x) {
  %r = urem i64 %x, 6
  ret i64 %r
}

define i64 @urem64_7(i64 %x) {
  %r = urem i64 %x, 7
  ret i64 %r
}

define i64 @urem64_8(i64 %x) {
  %r = urem i64 %x, 8
  ret i64 %r
}

define i64 @urem64_10(i64 %x) {
  %r = urem i64 %x, 10
  ret i64 %r
}

define i64 @urem64_12(i64 %x) {
  %r = urem i64 %x, 12
  ret i64 %r
}

define i64 @urem64_14(i64 %x) {
  %r = urem i64 %x, 14
  ret i64 %r
}

define i64 @urem64_24(i64 %x) {
  %r = urem i64 %x, 24
  ret i64 %r
}

define i64 @urem64_28(i64 %x) {
  %r = urem i64 %x, 28
  ret i64 %r
}

define i64 @urem64_60(i64 %x) {
  %r = urem i64 %x, 60
  ret i64 %r
}

define i64 @urem64_100(i64 %x) {
  %r = urem i64 %x, 100
  ret i64 %r
}

define i64 @urem64_127(i64 %x) {
  %r = urem i64 %x, 127
  ret i64 %r
}

define i64 @urem64_641(i64 %x) {
  %r = urem i64 %x, 641
  ret i64 %r
}

define i64 @urem64_1000(i64 %x) {
  %r = urem i64 %x, 1000
  ret i64 %r
}

define i64 @urem64_6700417(i64 %x) {
  %r = urem i64 %x, 6700417
  ret i64 %r
}

define i64 @urem64_1000000000(i64 %x) {
  %r = urem i64 %x, 1000000000
  ret i64 %r
}

define i64 @urem64_1048576(i64 %x) {
  %r = urem i64 %x, 1048576
  ret i64 %r
}

define i64 @urem64_2147483647(i64 %x) {
  %r = urem i64 %x, 2147483647
  ret i64 %r
}

define i64 @urem64_2305843009213693951(i64 %x) {
  %r = urem i64 %x, 2305843009213693951
  ret i64 %r
}

define i64 @urem64_18446744073709551615(i64 %x) {
  %r = urem i64 %x, 18446744073709551615
  ret i64 %r
}

define i64 @urem64_18446744073709551614(i64 %x) {
  %r = urem i64 %x, 18446744073709551614
  ret i64 %r
}

define i64 @urem64_9223372036854775808(i64 %x) {
  %r = urem i64 %x, 9223372036854775808
  ret i64 %r
}

define i64 @urem64_9223372036854775809(i64 %x) {
  %r = urem i64 %x, 9223372036854775809
  ret i64 %r
}

define i64 @urem64_9223372036854775807(i64 %x) {
  %r = urem i64 %x, 9223372036854775807
  ret i64 %r
}

define i64 @urem64_1000000000000000000(i64 %x) {
  %r = urem i64 %x, 1000000000000000000
  ret i64 %r
}

define i64 @urem64_13835058055282163712(i64 %x) {
  %r = urem i64 %x, 13835058055282163712
  ret i64 %r
}

define i64 @sdiv64_1(i64 %x) {
  %r = sdiv i64 %x, 1
  ret i64 %r
}

define i64 @sdiv64_2(i64 %x) {
  %r = sdiv i64 %x, 2
  ret i64 %r
}

define i64 @sdiv64_3(i64 %x) {
  %r = sdiv i64 %x, 3
  ret i64 %r
}

define i64 @sdiv64_4(i64 %x) {
  %r = sdiv i64 %x, 4
  ret i64 %r
}

define i64 @sdiv64_5(i64 %x) {
  %r = sdiv i64 %x, 5
  ret i64 %r
}

define i64 @sdiv64_6(i64 %x) {
  %r = sdiv i64 %x, 6
  ret i64 %r
}

define i64 @sdiv64_7(i64 %x) {
  %r = sdiv i64 %x, 7
  ret i64 %r
}

define i64 @sdiv64_8(i64 %x) {
  %r = sdiv i64 %x, 8
  ret i64 %r
}

define i64 @sdiv64_10(i64 %x) {
  %r = sdiv i64 %x, 10
  ret i64 %r
}

define i64 @sdiv64_12(i64 %x) {
  %r = sdiv i64 %x, 12
  ret i64 %r
}

define i64 @sdiv64_14(i64 %x) {
  %r = sdiv i64 %x, 14
  ret i64 %r
}

define i64 @sdiv64_24(i64 %x) {
  %r = sdiv i64 %x, 24
  ret i64 %r
}

define i64 @sdiv64_28(i64 %x) {
  %r = sdiv i64 %x, 28
  ret i64 %r
}

define i64 @sdiv64_60(i64 %x) {
  %r = sdiv i64 %x, 60
  ret i64 %r
}

define i64 @sdiv64_100(i64 %x) {
  %r = sdiv i64 %x, 100
  ret i64 %r
}

define i64 @sdiv64_127(i64 %x) {
  %r = sdiv i64 %x, 127
  ret i64 %r
}

define i64 @sdiv64_641(i64 %x) {
  %r = sdiv i64 %x, 641
  ret i64 %r
}

define i64 @sdiv64_1000(i64 %x) {
  %r = sdiv i64 %x, 1000
  ret i64 %r
}

define i64 @sdiv64_6700417(i64 %x) {
  %r = sdiv i64 %x, 6700417
  ret i64 %r
}

define i64 @sdiv64_1000000000(i64 %x) {
  %r = sdiv i64 %x, 1000000000
  ret i64 %r
}

define i64 @sdiv64_1048576(i64 %x) {
  %r = sdiv i64 %x, 1048576
  ret i64 %r
}

define i64 @sdiv64_2147483647(i64 %x) {
  %r = sdiv i64 %x, 2147483647
  ret i64 %r
}

define i64 @sdiv64_2305843009213693951(i64 %x) {
  %r = sdiv i64 %x, 2305843009213693951
  ret i64 %r
}

define i64 @sdiv64_m1(i64 %x) {
  %r = sdiv i64 %x, -1
  ret i64 %r
}

define i64 @sdiv64_m2(i64 %x) {
  %r = sdiv i64 %x, -2
  ret i64 %r
}

define i64 @sdiv64_m3(i64 %x) {
  %r = sdiv i64 %x, -3
  ret i64 %r
}

define i64 @sdiv64_m7(i64 %x) {
  %r = sdiv i64 %x, -7
  ret i64 %r
}

define i64 @sdiv64_m8(i64 %x) {
  %r = sdiv i64 %x, -8
  ret i64 %r
}

define i64 @sdiv64_m10(i64 %x) {
  %r = sdiv i64 %x, -10
  ret i64 %r
}

define i64 @sdiv64_m12(i64 %x) {
  %r = sdiv i64 %x, -12
  ret i64 %r
}

define i64 @sdiv64_m1000(i64 %x) {
  %r = sdiv i64 %x, -1000
  ret i64 %r
}

define i64 @sdiv64_m1048576(i64 %x) {
  %r = sdiv i64 %x, -1048576
  ret i64 %r
}

define i64 @sdiv64_m1000000000(i64 %x) {
  %r = sdiv i64 %x, -1000000000
  ret i64 %r
}

define i64 @sdiv64_9223372036854775807(i64 %x) {
  %r = sdiv i64 %x, 9223372036854775807
  ret i64 %r
}

define i64 @sdiv64_9223372036854775806(i64 %x) {
  %r = sdiv i64 %x, 9223372036854775806
  ret i64 %r
}

define i64 @sdiv64_m9223372036854775808(i64 %x) {
  %r = sdiv i64 %x, -9223372036854775808
  ret i64 %r
}

define i64 @sdiv64_m9223372036854775807(i64 %x) {
  %r = sdiv i64 %x, -9223372036854775807
  ret i64 %r
}

define i64 @sdiv64_4611686018427387904(i64 %x) {
  %r = sdiv i64 %x, 4611686018427387904
  ret i64 %r
}

define i64 @sdiv64_m4611686018427387904(i64 %x) {
  %r = sdiv i64 %x, -4611686018427387904
  ret i64 %r
}

define i64 @srem64_1(i64 %x) {
  %r = srem i64 %x, 1
  ret i64 %r
}

define i64 @srem64_2(i64 %x) {
  %r = srem i64 %x, 2
  ret i64 %r
}

define i64 @srem64_3(i64 %x) {
  %r = srem i64 %x, 3
  ret i64 %r
}

define i64 @srem64_4(i64 %x) {
  %r = srem i64 %x, 4
  ret i64 %r
}

define i64 @srem64_5(i64 %x) {
  %r = srem i64 %x, 5
  ret i64 %r
}

define i64 @srem64_6(i64 %x) {
  %r = srem i64 %x, 6
  ret i64 %r
}

define i64 @srem64_7(i64 %x) {
  %r = srem i64 %x, 7
  ret i64 %r
}

define i64 @srem64_8(i64 %x) {
  %r = srem i64 %x, 8
  ret i64 %r
}

define i64 @srem64_10(i64 %x) {
  %r = srem i64 %x, 10
  ret i64 %r
}

define i64 @srem64_12(i64 %x) {
  %r = srem i64 %x, 12
  ret i64 %r
}

define i64 @srem64_14(i64 %x) {
  %r = srem i64 %x, 14
  ret i64 %r
}

define i64 @srem64_24(i64 %x) {
  %r = srem i64 %x, 24
  ret i64 %r
}

define i64 @srem64_28(i64 %x) {
  %r = srem i64 %x, 28
  ret i64 %r
}

define i64 @srem64_60(i64 %x) {
  %r = srem i64 %x, 60
  ret i64 %r
}

define i64 @srem64_100(i64 %x) {
  %r = srem i64 %x, 100
  ret i64 %r
}

define i64 @srem64_127(i64 %x) {
  %r = srem i64 %x, 127
  ret i64 %r
}

define i64 @srem64_641(i64 %x) {
  %r = srem i64 %x, 641
  ret i64 %r
}

define i64 @srem64_1000(i64 %x) {
  %r = srem i64 %x, 1000
  ret i64 %r
}

define i64 @srem64_6700417(i64 %x) {
  %r = srem i64 %x, 6700417
  ret i64 %r
}

define i64 @srem64_1000000000(i64 %x) {
  %r = srem i64 %x, 1000000000
  ret i64 %r
}

define i64 @srem64_1048576(i64 %x) {
  %r = srem i64 %x, 1048576
  ret i64 %r
}

define i64 @srem64_2147483647(i64 %x) {
  %r = srem i64 %x, 2147483647
  ret i64 %r
}

define i64 @srem64_2305843009213693951(i64 %x) {
  %r = srem i64 %x, 2305843009213693951
  ret i64 %r
}

define i64 @srem64_m1(i64 %x) {
  %r = srem i64 %x, -1
  ret i64 %r
}

define i64 @srem64_m2(i64 %x) {
  %r = srem i64 %x, -2
  ret i64 %r
}

define i64 @srem64_m3(i64 %x) {
  %r = srem i64 %x, -3
  ret i64 %r
}

define i64 @srem64_m7(i64 %x) {
  %r = srem i64 %x, -7
  ret i64 %r
}

define i64 @srem64_m8(i64 %x) {
  %r = srem i64 %x, -8
  ret i64 %r
}

define i64 @srem64_m10(i64 %x) {
  %r = srem i64 %x, -10
  ret i64 %r
}

define i64 @srem64_m12(i64 %x) {
  %r = srem i64 %x, -12
  ret i64 %r
}

define i64 @srem64_m1000(i64 %x) {
  %r = srem i64 %x, -1000
  ret i64 %r
}

define i64 @srem64_m1048576(i64 %x) {
  %r = srem i64 %x, -1048576
  ret i64 %r
}

define i64 @srem64_m1000000000(i64 %x) {
  %r = srem i64 %x, -1000000000
  ret i64 %r
}

define i64 @srem64_9223372036854775807(i64 %x) {
  %r = srem i64 %x, 9223372036854775807
  ret i64 %r
}

define i64 @srem64_9223372036854775806(i64 %x) {
  %r = srem i64 %x, 9223372036854775806
  ret i64 %r
}

define i64 @srem64_m9223372036854775808(i64 %x) {
  %r = srem i64 %x, -9223372036854775808
  ret i64 %r
}

define i64 @srem64_m9223372036854775807(i64 %x) {
  %r = srem i64 %x, -9223372036854775807
  ret i64 %r
}

define i64 @srem64_4611686018427387904(i64 %x) {
  %r = srem i64 %x, 4611686018427387904
  ret i64 %r
}

define i64 @srem64_m4611686018427387904(i64 %x) {
  %r = srem i64 %x, -4611686018427387904
  ret i64 %r
}

define i64 @udivx64_1(i64 %x) {
  %r = udiv exact i64 %x, 1
  ret i64 %r
}

define i64 @udivx64_2(i64 %x) {
  %r = udiv exact i64 %x, 2
  ret i64 %r
}

define i64 @udivx64_3(i64 %x) {
  %r = udiv exact i64 %x, 3
  ret i64 %r
}

define i64 @udivx64_4(i64 %x) {
  %r = udiv exact i64 %x, 4
  ret i64 %r
}

define i64 @udivx64_5(i64 %x) {
  %r = udiv exact i64 %x, 5
  ret i64 %r
}

define i64 @udivx64_6(i64 %x) {
  %r = udiv exact i64 %x, 6
  ret i64 %r
}

define i64 @udivx64_7(i64 %x) {
  %r = udiv exact i64 %x, 7
  ret i64 %r
}

define i64 @udivx64_8(i64 %x) {
  %r = udiv exact i64 %x, 8
  ret i64 %r
}

define i64 @udivx64_10(i64 %x) {
  %r = udiv exact i64 %x, 10
  ret i64 %r
}

define i64 @udivx64_12(i64 %x) {
  %r = udiv exact i64 %x, 12
  ret i64 %r
}

define i64 @udivx64_14(i64 %x) {
  %r = udiv exact i64 %x, 14
  ret i64 %r
}

define i64 @udivx64_24(i64 %x) {
  %r = udiv exact i64 %x, 24
  ret i64 %r
}

define i64 @udivx64_28(i64 %x) {
  %r = udiv exact i64 %x, 28
  ret i64 %r
}

define i64 @udivx64_60(i64 %x) {
  %r = udiv exact i64 %x, 60
  ret i64 %r
}

define i64 @udivx64_100(i64 %x) {
  %r = udiv exact i64 %x, 100
  ret i64 %r
}

define i64 @udivx64_127(i64 %x) {
  %r = udiv exact i64 %x, 127
  ret i64 %r
}

define i64 @udivx64_641(i64 %x) {
  %r = udiv exact i64 %x, 641
  ret i64 %r
}

define i64 @udivx64_1000(i64 %x) {
  %r = udiv exact i64 %x, 1000
  ret i64 %r
}

define i64 @udivx64_6700417(i64 %x) {
  %r = udiv exact i64 %x, 6700417
  ret i64 %r
}

define i64 @udivx64_1000000000(i64 %x) {
  %r = udiv exact i64 %x, 1000000000
  ret i64 %r
}

define i64 @udivx64_1048576(i64 %x) {
  %r = udiv exact i64 %x, 1048576
  ret i64 %r
}

define i64 @udivx64_2147483647(i64 %x) {
  %r = udiv exact i64 %x, 2147483647
  ret i64 %r
}

define i64 @udivx64_2305843009213693951(i64 %x) {
  %r = udiv exact i64 %x, 2305843009213693951
  ret i64 %r
}

define i64 @udivx64_18446744073709551615(i64 %x) {
  %r = udiv exact i64 %x, 18446744073709551615
  ret i64 %r
}

define i64 @udivx64_18446744073709551614(i64 %x) {
  %r = udiv exact i64 %x, 18446744073709551614
  ret i64 %r
}

define i64 @udivx64_9223372036854775808(i64 %x) {
  %r = udiv exact i64 %x, 9223372036854775808
  ret i64 %r
}

define i64 @udivx64_9223372036854775809(i64 %x) {
  %r = udiv exact i64 %x, 9223372036854775809
  ret i64 %r
}

define i64 @udivx64_9223372036854775807(i64 %x) {
  %r = udiv exact i64 %x, 9223372036854775807
  ret i64 %r
}

define i64 @udivx64_1000000000000000000(i64 %x) {
  %r = udiv exact i64 %x, 1000000000000000000
  ret i64 %r
}

define i64 @udivx64_13835058055282163712(i64 %x) {
  %r = udiv exact i64 %x, 13835058055282163712
  ret i64 %r
}

define i64 @sdivx64_1(i64 %x) {
  %r = sdiv exact i64 %x, 1
  ret i64 %r
}

define i64 @sdivx64_2(i64 %x) {
  %r = sdiv exact i64 %x, 2
  ret i64 %r
}

define i64 @sdivx64_3(i64 %x) {
  %r = sdiv exact i64 %x, 3
  ret i64 %r
}

define i64 @sdivx64_4(i64 %x) {
  %r = sdiv exact i64 %x, 4
  ret i64 %r
}

define i64 @sdivx64_5(i64 %x) {
  %r = sdiv exact i64 %x, 5
  ret i64 %r
}

define i64 @sdivx64_6(i64 %x) {
  %r = sdiv exact i64 %x, 6
  ret i64 %r
}

define i64 @sdivx64_7(i64 %x) {
  %r = sdiv exact i64 %x, 7
  ret i64 %r
}

define i64 @sdivx64_8(i64 %x) {
  %r = sdiv exact i64 %x, 8
  ret i64 %r
}

define i64 @sdivx64_10(i64 %x) {
  %r = sdiv exact i64 %x, 10
  ret i64 %r
}

define i64 @sdivx64_12(i64 %x) {
  %r = sdiv exact i64 %x, 12
  ret i64 %r
}

define i64 @sdivx64_14(i64 %x) {
  %r = sdiv exact i64 %x, 14
  ret i64 %r
}

define i64 @sdivx64_24(i64 %x) {
  %r = sdiv exact i64 %x, 24
  ret i64 %r
}

define i64 @sdivx64_28(i64 %x) {
  %r = sdiv exact i64 %x, 28
  ret i64 %r
}

define i64 @sdivx64_60(i64 %x) {
  %r = sdiv exact i64 %x, 60
  ret i64 %r
}

define i64 @sdivx64_100(i64 %x) {
  %r = sdiv exact i64 %x, 100
  ret i64 %r
}

define i64 @sdivx64_127(i64 %x) {
  %r = sdiv exact i64 %x, 127
  ret i64 %r
}

define i64 @sdivx64_641(i64 %x) {
  %r = sdiv exact i64 %x, 641
  ret i64 %r
}

define i64 @sdivx64_1000(i64 %x) {
  %r = sdiv exact i64 %x, 1000
  ret i64 %r
}

define i64 @sdivx64_6700417(i64 %x) {
  %r = sdiv exact i64 %x, 6700417
  ret i64 %r
}

define i64 @sdivx64_1000000000(i64 %x) {
  %r = sdiv exact i64 %x, 1000000000
  ret i64 %r
}

define i64 @sdivx64_1048576(i64 %x) {
  %r = sdiv exact i64 %x, 1048576
  ret i64 %r
}

define i64 @sdivx64_2147483647(i64 %x) {
  %r = sdiv exact i64 %x, 2147483647
  ret i64 %r
}

define i64 @sdivx64_2305843009213693951(i64 %x) {
  %r = sdiv exact i64 %x, 2305843009213693951
  ret i64 %r
}

define i64 @sdivx64_m1(i64 %x) {
  %r = sdiv exact i64 %x, -1
  ret i64 %r
}

define i64 @sdivx64_m2(i64 %x) {
  %r = sdiv exact i64 %x, -2
  ret i64 %r
}

define i64 @sdivx64_m3(i64 %x) {
  %r = sdiv exact i64 %x, -3
  ret i64 %r
}

define i64 @sdivx64_m7(i64 %x) {
  %r = sdiv exact i64 %x, -7
  ret i64 %r
}

define i64 @sdivx64_m8(i64 %x) {
  %r = sdiv exact i64 %x, -8
  ret i64 %r
}

define i64 @sdivx64_m10(i64 %x) {
  %r = sdiv exact i64 %x, -10
  ret i64 %r
}

define i64 @sdivx64_m12(i64 %x) {
  %r = sdiv exact i64 %x, -12
  ret i64 %r
}

define i64 @sdivx64_m1000(i64 %x) {
  %r = sdiv exact i64 %x, -1000
  ret i64 %r
}

define i64 @sdivx64_m1048576(i64 %x) {
  %r = sdiv exact i64 %x, -1048576
  ret i64 %r
}

define i64 @sdivx64_m1000000000(i64 %x) {
  %r = sdiv exact i64 %x, -1000000000
  ret i64 %r
}

define i64 @sdivx64_9223372036854775807(i64 %x) {
  %r = sdiv exact i64 %x, 9223372036854775807
  ret i64 %r
}

define i64 @sdivx64_9223372036854775806(i64 %x) {
  %r = sdiv exact i64 %x, 9223372036854775806
  ret i64 %r
}

define i64 @sdivx64_m9223372036854775808(i64 %x) {
  %r = sdiv exact i64 %x, -9223372036854775808
  ret i64 %r
}

define i64 @sdivx64_m9223372036854775807(i64 %x) {
  %r = sdiv exact i64 %x, -9223372036854775807
  ret i64 %r
}

define i64 @sdivx64_4611686018427387904(i64 %x) {
  %r = sdiv exact i64 %x, 4611686018427387904
  ret i64 %r
}

define i64 @sdivx64_m4611686018427387904(i64 %x) {
  %r = sdiv exact i64 %x, -4611686018427387904
  ret i64 %r
}

define i64 @udiv64_half_14(i64 %x) {
  %y = lshr i64 %x, 1
  %r = udiv i64 %y, 14
  ret i64 %r
}

define i64 @udiv64_half_7(i64 %x) {
  %y = lshr i64 %x, 1
  %r = udiv i64 %y, 7
  ret i64 %r
}

define i64 @urem64_mask40_1000000000(i64 %x) {
  %y = and i64 %x, 1099511627775
  %r = urem i64 %y, 1000000000
  ret i64 %r
}

define i64 @udiv64_mask40_1000000000(i64 %x) {
  %y = and i64 %x, 1099511627775
  %r = udiv i64 %y, 1000000000
  ret i64 %r
}

define i64 @udiv64_zext_7(i64 %x) {
  %t = trunc i64 %x to i32
  %y = zext i32 %t to i64
  %r = udiv i64 %y, 7
  ret i64 %r
}

define i64 @udiv64_zext_641(i64 %x) {
  %t = trunc i64 %x to i32
  %y = zext i32 %t to i64
  %r = udiv i64 %y, 641
  ret i64 %r
}

define i64 @udiv64_shr3_6700417(i64 %x) {
  %y = lshr i64 %x, 3
  %r = udiv i64 %y, 6700417
  ret i64 %r
}

define i32 @udiv32_half_14(i32 %x) {
  %y = lshr i32 %x, 1
  %r = udiv i32 %y, 14
  ret i32 %r
}

define i32 @udiv32_half_7(i32 %x) {
  %y = lshr i32 %x, 1
  %r = udiv i32 %y, 7
  ret i32 %r
}

define i32 @urem32_half_28(i32 %x) {
  %y = lshr i32 %x, 1
  %r = urem i32 %y, 28
  ret i32 %r
}

; With BMI2 the high half comes from `mulx`.

define i64 @udiv64_bmi2_7(i64 %x) #0 {
  %r = udiv i64 %x, 7
  ret i64 %r
}

define i64 @udiv64_bmi2_10(i64 %x) #0 {
  %r = udiv i64 %x, 10
  ret i64 %r
}

define i64 @udiv64_bmi2_14(i64 %x) #0 {
  %r = udiv i64 %x, 14
  ret i64 %r
}

define i64 @udiv64_bmi2_28(i64 %x) #0 {
  %r = udiv i64 %x, 28
  ret i64 %r
}

define i64 @udiv64_bmi2_1000000000(i64 %x) #0 {
  %r = udiv i64 %x, 1000000000
  ret i64 %r
}

define i64 @udiv64_bmi2_1000000000000000000(i64 %x) #0 {
  %r = udiv i64 %x, 1000000000000000000
  ret i64 %r
}

define i64 @udiv64_bmi2_18446744073709551614(i64 %x) #0 {
  %r = udiv i64 %x, 18446744073709551614
  ret i64 %r
}

define i64 @urem64_bmi2_7(i64 %x) #0 {
  %r = urem i64 %x, 7
  ret i64 %r
}

define i64 @urem64_bmi2_10(i64 %x) #0 {
  %r = urem i64 %x, 10
  ret i64 %r
}

define i64 @urem64_bmi2_14(i64 %x) #0 {
  %r = urem i64 %x, 14
  ret i64 %r
}

define i64 @urem64_bmi2_28(i64 %x) #0 {
  %r = urem i64 %x, 28
  ret i64 %r
}

define i64 @urem64_bmi2_1000000000(i64 %x) #0 {
  %r = urem i64 %x, 1000000000
  ret i64 %r
}

define i64 @urem64_bmi2_1000000000000000000(i64 %x) #0 {
  %r = urem i64 %x, 1000000000000000000
  ret i64 %r
}

define i64 @urem64_bmi2_18446744073709551614(i64 %x) #0 {
  %r = urem i64 %x, 18446744073709551614
  ret i64 %r
}

attributes #0 = { "target-features"="+bmi2" }
