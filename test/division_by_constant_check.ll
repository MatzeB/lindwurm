; Runs every function of division_by_constant.ll over dividends of its width
; (every one for 8 and 16 bits; boundaries and pseudo-random values for 32
; and 64) and prints a checksum of the results per function, for comparison
; with llc's build. An exact division gets multiples of its divisor.

@format = private constant [14 x i8] c"%-24s %016lx\0A\00"
declare i32 @printf(ptr, ...)
declare i8 @udiv8_1(i8)
declare i8 @udiv8_2(i8)
declare i8 @udiv8_3(i8)
declare i8 @udiv8_4(i8)
declare i8 @udiv8_5(i8)
declare i8 @udiv8_6(i8)
declare i8 @udiv8_7(i8)
declare i8 @udiv8_8(i8)
declare i8 @udiv8_10(i8)
declare i8 @udiv8_12(i8)
declare i8 @udiv8_14(i8)
declare i8 @udiv8_24(i8)
declare i8 @udiv8_28(i8)
declare i8 @udiv8_60(i8)
declare i8 @udiv8_100(i8)
declare i8 @udiv8_127(i8)
declare i8 @udiv8_255(i8)
declare i8 @udiv8_254(i8)
declare i8 @udiv8_128(i8)
declare i8 @udiv8_129(i8)
declare i8 @udiv8_192(i8)
declare i8 @urem8_1(i8)
declare i8 @urem8_2(i8)
declare i8 @urem8_3(i8)
declare i8 @urem8_4(i8)
declare i8 @urem8_5(i8)
declare i8 @urem8_6(i8)
declare i8 @urem8_7(i8)
declare i8 @urem8_8(i8)
declare i8 @urem8_10(i8)
declare i8 @urem8_12(i8)
declare i8 @urem8_14(i8)
declare i8 @urem8_24(i8)
declare i8 @urem8_28(i8)
declare i8 @urem8_60(i8)
declare i8 @urem8_100(i8)
declare i8 @urem8_127(i8)
declare i8 @urem8_255(i8)
declare i8 @urem8_254(i8)
declare i8 @urem8_128(i8)
declare i8 @urem8_129(i8)
declare i8 @urem8_192(i8)
declare i8 @sdiv8_1(i8)
declare i8 @sdiv8_2(i8)
declare i8 @sdiv8_3(i8)
declare i8 @sdiv8_4(i8)
declare i8 @sdiv8_5(i8)
declare i8 @sdiv8_6(i8)
declare i8 @sdiv8_7(i8)
declare i8 @sdiv8_8(i8)
declare i8 @sdiv8_10(i8)
declare i8 @sdiv8_12(i8)
declare i8 @sdiv8_14(i8)
declare i8 @sdiv8_24(i8)
declare i8 @sdiv8_28(i8)
declare i8 @sdiv8_60(i8)
declare i8 @sdiv8_100(i8)
declare i8 @sdiv8_127(i8)
declare i8 @sdiv8_m1(i8)
declare i8 @sdiv8_m2(i8)
declare i8 @sdiv8_m3(i8)
declare i8 @sdiv8_m7(i8)
declare i8 @sdiv8_m8(i8)
declare i8 @sdiv8_m10(i8)
declare i8 @sdiv8_m12(i8)
declare i8 @sdiv8_126(i8)
declare i8 @sdiv8_m128(i8)
declare i8 @sdiv8_m127(i8)
declare i8 @sdiv8_64(i8)
declare i8 @sdiv8_m64(i8)
declare i8 @srem8_1(i8)
declare i8 @srem8_2(i8)
declare i8 @srem8_3(i8)
declare i8 @srem8_4(i8)
declare i8 @srem8_5(i8)
declare i8 @srem8_6(i8)
declare i8 @srem8_7(i8)
declare i8 @srem8_8(i8)
declare i8 @srem8_10(i8)
declare i8 @srem8_12(i8)
declare i8 @srem8_14(i8)
declare i8 @srem8_24(i8)
declare i8 @srem8_28(i8)
declare i8 @srem8_60(i8)
declare i8 @srem8_100(i8)
declare i8 @srem8_127(i8)
declare i8 @srem8_m1(i8)
declare i8 @srem8_m2(i8)
declare i8 @srem8_m3(i8)
declare i8 @srem8_m7(i8)
declare i8 @srem8_m8(i8)
declare i8 @srem8_m10(i8)
declare i8 @srem8_m12(i8)
declare i8 @srem8_126(i8)
declare i8 @srem8_m128(i8)
declare i8 @srem8_m127(i8)
declare i8 @srem8_64(i8)
declare i8 @srem8_m64(i8)
declare i8 @udivx8_1(i8)
declare i8 @udivx8_2(i8)
declare i8 @udivx8_3(i8)
declare i8 @udivx8_4(i8)
declare i8 @udivx8_5(i8)
declare i8 @udivx8_6(i8)
declare i8 @udivx8_7(i8)
declare i8 @udivx8_8(i8)
declare i8 @udivx8_10(i8)
declare i8 @udivx8_12(i8)
declare i8 @udivx8_14(i8)
declare i8 @udivx8_24(i8)
declare i8 @udivx8_28(i8)
declare i8 @udivx8_60(i8)
declare i8 @udivx8_100(i8)
declare i8 @udivx8_127(i8)
declare i8 @udivx8_255(i8)
declare i8 @udivx8_254(i8)
declare i8 @udivx8_128(i8)
declare i8 @udivx8_129(i8)
declare i8 @udivx8_192(i8)
declare i8 @sdivx8_1(i8)
declare i8 @sdivx8_2(i8)
declare i8 @sdivx8_3(i8)
declare i8 @sdivx8_4(i8)
declare i8 @sdivx8_5(i8)
declare i8 @sdivx8_6(i8)
declare i8 @sdivx8_7(i8)
declare i8 @sdivx8_8(i8)
declare i8 @sdivx8_10(i8)
declare i8 @sdivx8_12(i8)
declare i8 @sdivx8_14(i8)
declare i8 @sdivx8_24(i8)
declare i8 @sdivx8_28(i8)
declare i8 @sdivx8_60(i8)
declare i8 @sdivx8_100(i8)
declare i8 @sdivx8_127(i8)
declare i8 @sdivx8_m1(i8)
declare i8 @sdivx8_m2(i8)
declare i8 @sdivx8_m3(i8)
declare i8 @sdivx8_m7(i8)
declare i8 @sdivx8_m8(i8)
declare i8 @sdivx8_m10(i8)
declare i8 @sdivx8_m12(i8)
declare i8 @sdivx8_126(i8)
declare i8 @sdivx8_m128(i8)
declare i8 @sdivx8_m127(i8)
declare i8 @sdivx8_64(i8)
declare i8 @sdivx8_m64(i8)
declare i16 @udiv16_1(i16)
declare i16 @udiv16_2(i16)
declare i16 @udiv16_3(i16)
declare i16 @udiv16_4(i16)
declare i16 @udiv16_5(i16)
declare i16 @udiv16_6(i16)
declare i16 @udiv16_7(i16)
declare i16 @udiv16_8(i16)
declare i16 @udiv16_10(i16)
declare i16 @udiv16_12(i16)
declare i16 @udiv16_14(i16)
declare i16 @udiv16_24(i16)
declare i16 @udiv16_28(i16)
declare i16 @udiv16_60(i16)
declare i16 @udiv16_100(i16)
declare i16 @udiv16_127(i16)
declare i16 @udiv16_641(i16)
declare i16 @udiv16_1000(i16)
declare i16 @udiv16_65535(i16)
declare i16 @udiv16_65534(i16)
declare i16 @udiv16_32768(i16)
declare i16 @udiv16_32769(i16)
declare i16 @udiv16_32767(i16)
declare i16 @udiv16_49152(i16)
declare i16 @urem16_1(i16)
declare i16 @urem16_2(i16)
declare i16 @urem16_3(i16)
declare i16 @urem16_4(i16)
declare i16 @urem16_5(i16)
declare i16 @urem16_6(i16)
declare i16 @urem16_7(i16)
declare i16 @urem16_8(i16)
declare i16 @urem16_10(i16)
declare i16 @urem16_12(i16)
declare i16 @urem16_14(i16)
declare i16 @urem16_24(i16)
declare i16 @urem16_28(i16)
declare i16 @urem16_60(i16)
declare i16 @urem16_100(i16)
declare i16 @urem16_127(i16)
declare i16 @urem16_641(i16)
declare i16 @urem16_1000(i16)
declare i16 @urem16_65535(i16)
declare i16 @urem16_65534(i16)
declare i16 @urem16_32768(i16)
declare i16 @urem16_32769(i16)
declare i16 @urem16_32767(i16)
declare i16 @urem16_49152(i16)
declare i16 @sdiv16_1(i16)
declare i16 @sdiv16_2(i16)
declare i16 @sdiv16_3(i16)
declare i16 @sdiv16_4(i16)
declare i16 @sdiv16_5(i16)
declare i16 @sdiv16_6(i16)
declare i16 @sdiv16_7(i16)
declare i16 @sdiv16_8(i16)
declare i16 @sdiv16_10(i16)
declare i16 @sdiv16_12(i16)
declare i16 @sdiv16_14(i16)
declare i16 @sdiv16_24(i16)
declare i16 @sdiv16_28(i16)
declare i16 @sdiv16_60(i16)
declare i16 @sdiv16_100(i16)
declare i16 @sdiv16_127(i16)
declare i16 @sdiv16_641(i16)
declare i16 @sdiv16_1000(i16)
declare i16 @sdiv16_m1(i16)
declare i16 @sdiv16_m2(i16)
declare i16 @sdiv16_m3(i16)
declare i16 @sdiv16_m7(i16)
declare i16 @sdiv16_m8(i16)
declare i16 @sdiv16_m10(i16)
declare i16 @sdiv16_m12(i16)
declare i16 @sdiv16_m1000(i16)
declare i16 @sdiv16_32767(i16)
declare i16 @sdiv16_32766(i16)
declare i16 @sdiv16_m32768(i16)
declare i16 @sdiv16_m32767(i16)
declare i16 @sdiv16_16384(i16)
declare i16 @sdiv16_m16384(i16)
declare i16 @srem16_1(i16)
declare i16 @srem16_2(i16)
declare i16 @srem16_3(i16)
declare i16 @srem16_4(i16)
declare i16 @srem16_5(i16)
declare i16 @srem16_6(i16)
declare i16 @srem16_7(i16)
declare i16 @srem16_8(i16)
declare i16 @srem16_10(i16)
declare i16 @srem16_12(i16)
declare i16 @srem16_14(i16)
declare i16 @srem16_24(i16)
declare i16 @srem16_28(i16)
declare i16 @srem16_60(i16)
declare i16 @srem16_100(i16)
declare i16 @srem16_127(i16)
declare i16 @srem16_641(i16)
declare i16 @srem16_1000(i16)
declare i16 @srem16_m1(i16)
declare i16 @srem16_m2(i16)
declare i16 @srem16_m3(i16)
declare i16 @srem16_m7(i16)
declare i16 @srem16_m8(i16)
declare i16 @srem16_m10(i16)
declare i16 @srem16_m12(i16)
declare i16 @srem16_m1000(i16)
declare i16 @srem16_32767(i16)
declare i16 @srem16_32766(i16)
declare i16 @srem16_m32768(i16)
declare i16 @srem16_m32767(i16)
declare i16 @srem16_16384(i16)
declare i16 @srem16_m16384(i16)
declare i16 @udivx16_1(i16)
declare i16 @udivx16_2(i16)
declare i16 @udivx16_3(i16)
declare i16 @udivx16_4(i16)
declare i16 @udivx16_5(i16)
declare i16 @udivx16_6(i16)
declare i16 @udivx16_7(i16)
declare i16 @udivx16_8(i16)
declare i16 @udivx16_10(i16)
declare i16 @udivx16_12(i16)
declare i16 @udivx16_14(i16)
declare i16 @udivx16_24(i16)
declare i16 @udivx16_28(i16)
declare i16 @udivx16_60(i16)
declare i16 @udivx16_100(i16)
declare i16 @udivx16_127(i16)
declare i16 @udivx16_641(i16)
declare i16 @udivx16_1000(i16)
declare i16 @udivx16_65535(i16)
declare i16 @udivx16_65534(i16)
declare i16 @udivx16_32768(i16)
declare i16 @udivx16_32769(i16)
declare i16 @udivx16_32767(i16)
declare i16 @udivx16_49152(i16)
declare i16 @sdivx16_1(i16)
declare i16 @sdivx16_2(i16)
declare i16 @sdivx16_3(i16)
declare i16 @sdivx16_4(i16)
declare i16 @sdivx16_5(i16)
declare i16 @sdivx16_6(i16)
declare i16 @sdivx16_7(i16)
declare i16 @sdivx16_8(i16)
declare i16 @sdivx16_10(i16)
declare i16 @sdivx16_12(i16)
declare i16 @sdivx16_14(i16)
declare i16 @sdivx16_24(i16)
declare i16 @sdivx16_28(i16)
declare i16 @sdivx16_60(i16)
declare i16 @sdivx16_100(i16)
declare i16 @sdivx16_127(i16)
declare i16 @sdivx16_641(i16)
declare i16 @sdivx16_1000(i16)
declare i16 @sdivx16_m1(i16)
declare i16 @sdivx16_m2(i16)
declare i16 @sdivx16_m3(i16)
declare i16 @sdivx16_m7(i16)
declare i16 @sdivx16_m8(i16)
declare i16 @sdivx16_m10(i16)
declare i16 @sdivx16_m12(i16)
declare i16 @sdivx16_m1000(i16)
declare i16 @sdivx16_32767(i16)
declare i16 @sdivx16_32766(i16)
declare i16 @sdivx16_m32768(i16)
declare i16 @sdivx16_m32767(i16)
declare i16 @sdivx16_16384(i16)
declare i16 @sdivx16_m16384(i16)
declare i32 @udiv32_1(i32)
declare i32 @udiv32_2(i32)
declare i32 @udiv32_3(i32)
declare i32 @udiv32_4(i32)
declare i32 @udiv32_5(i32)
declare i32 @udiv32_6(i32)
declare i32 @udiv32_7(i32)
declare i32 @udiv32_8(i32)
declare i32 @udiv32_10(i32)
declare i32 @udiv32_12(i32)
declare i32 @udiv32_14(i32)
declare i32 @udiv32_24(i32)
declare i32 @udiv32_28(i32)
declare i32 @udiv32_60(i32)
declare i32 @udiv32_100(i32)
declare i32 @udiv32_127(i32)
declare i32 @udiv32_641(i32)
declare i32 @udiv32_1000(i32)
declare i32 @udiv32_6700417(i32)
declare i32 @udiv32_1000000000(i32)
declare i32 @udiv32_1048576(i32)
declare i32 @udiv32_2147483647(i32)
declare i32 @udiv32_4294967295(i32)
declare i32 @udiv32_4294967294(i32)
declare i32 @udiv32_2147483648(i32)
declare i32 @udiv32_2147483649(i32)
declare i32 @udiv32_3221225472(i32)
declare i32 @urem32_1(i32)
declare i32 @urem32_2(i32)
declare i32 @urem32_3(i32)
declare i32 @urem32_4(i32)
declare i32 @urem32_5(i32)
declare i32 @urem32_6(i32)
declare i32 @urem32_7(i32)
declare i32 @urem32_8(i32)
declare i32 @urem32_10(i32)
declare i32 @urem32_12(i32)
declare i32 @urem32_14(i32)
declare i32 @urem32_24(i32)
declare i32 @urem32_28(i32)
declare i32 @urem32_60(i32)
declare i32 @urem32_100(i32)
declare i32 @urem32_127(i32)
declare i32 @urem32_641(i32)
declare i32 @urem32_1000(i32)
declare i32 @urem32_6700417(i32)
declare i32 @urem32_1000000000(i32)
declare i32 @urem32_1048576(i32)
declare i32 @urem32_2147483647(i32)
declare i32 @urem32_4294967295(i32)
declare i32 @urem32_4294967294(i32)
declare i32 @urem32_2147483648(i32)
declare i32 @urem32_2147483649(i32)
declare i32 @urem32_3221225472(i32)
declare i32 @sdiv32_1(i32)
declare i32 @sdiv32_2(i32)
declare i32 @sdiv32_3(i32)
declare i32 @sdiv32_4(i32)
declare i32 @sdiv32_5(i32)
declare i32 @sdiv32_6(i32)
declare i32 @sdiv32_7(i32)
declare i32 @sdiv32_8(i32)
declare i32 @sdiv32_10(i32)
declare i32 @sdiv32_12(i32)
declare i32 @sdiv32_14(i32)
declare i32 @sdiv32_24(i32)
declare i32 @sdiv32_28(i32)
declare i32 @sdiv32_60(i32)
declare i32 @sdiv32_100(i32)
declare i32 @sdiv32_127(i32)
declare i32 @sdiv32_641(i32)
declare i32 @sdiv32_1000(i32)
declare i32 @sdiv32_6700417(i32)
declare i32 @sdiv32_1000000000(i32)
declare i32 @sdiv32_1048576(i32)
declare i32 @sdiv32_2147483647(i32)
declare i32 @sdiv32_m1(i32)
declare i32 @sdiv32_m2(i32)
declare i32 @sdiv32_m3(i32)
declare i32 @sdiv32_m7(i32)
declare i32 @sdiv32_m8(i32)
declare i32 @sdiv32_m10(i32)
declare i32 @sdiv32_m12(i32)
declare i32 @sdiv32_m1000(i32)
declare i32 @sdiv32_m1048576(i32)
declare i32 @sdiv32_m1000000000(i32)
declare i32 @sdiv32_2147483646(i32)
declare i32 @sdiv32_m2147483648(i32)
declare i32 @sdiv32_m2147483647(i32)
declare i32 @sdiv32_1073741824(i32)
declare i32 @sdiv32_m1073741824(i32)
declare i32 @srem32_1(i32)
declare i32 @srem32_2(i32)
declare i32 @srem32_3(i32)
declare i32 @srem32_4(i32)
declare i32 @srem32_5(i32)
declare i32 @srem32_6(i32)
declare i32 @srem32_7(i32)
declare i32 @srem32_8(i32)
declare i32 @srem32_10(i32)
declare i32 @srem32_12(i32)
declare i32 @srem32_14(i32)
declare i32 @srem32_24(i32)
declare i32 @srem32_28(i32)
declare i32 @srem32_60(i32)
declare i32 @srem32_100(i32)
declare i32 @srem32_127(i32)
declare i32 @srem32_641(i32)
declare i32 @srem32_1000(i32)
declare i32 @srem32_6700417(i32)
declare i32 @srem32_1000000000(i32)
declare i32 @srem32_1048576(i32)
declare i32 @srem32_2147483647(i32)
declare i32 @srem32_m1(i32)
declare i32 @srem32_m2(i32)
declare i32 @srem32_m3(i32)
declare i32 @srem32_m7(i32)
declare i32 @srem32_m8(i32)
declare i32 @srem32_m10(i32)
declare i32 @srem32_m12(i32)
declare i32 @srem32_m1000(i32)
declare i32 @srem32_m1048576(i32)
declare i32 @srem32_m1000000000(i32)
declare i32 @srem32_2147483646(i32)
declare i32 @srem32_m2147483648(i32)
declare i32 @srem32_m2147483647(i32)
declare i32 @srem32_1073741824(i32)
declare i32 @srem32_m1073741824(i32)
declare i32 @udivx32_1(i32)
declare i32 @udivx32_2(i32)
declare i32 @udivx32_3(i32)
declare i32 @udivx32_4(i32)
declare i32 @udivx32_5(i32)
declare i32 @udivx32_6(i32)
declare i32 @udivx32_7(i32)
declare i32 @udivx32_8(i32)
declare i32 @udivx32_10(i32)
declare i32 @udivx32_12(i32)
declare i32 @udivx32_14(i32)
declare i32 @udivx32_24(i32)
declare i32 @udivx32_28(i32)
declare i32 @udivx32_60(i32)
declare i32 @udivx32_100(i32)
declare i32 @udivx32_127(i32)
declare i32 @udivx32_641(i32)
declare i32 @udivx32_1000(i32)
declare i32 @udivx32_6700417(i32)
declare i32 @udivx32_1000000000(i32)
declare i32 @udivx32_1048576(i32)
declare i32 @udivx32_2147483647(i32)
declare i32 @udivx32_4294967295(i32)
declare i32 @udivx32_4294967294(i32)
declare i32 @udivx32_2147483648(i32)
declare i32 @udivx32_2147483649(i32)
declare i32 @udivx32_3221225472(i32)
declare i32 @sdivx32_1(i32)
declare i32 @sdivx32_2(i32)
declare i32 @sdivx32_3(i32)
declare i32 @sdivx32_4(i32)
declare i32 @sdivx32_5(i32)
declare i32 @sdivx32_6(i32)
declare i32 @sdivx32_7(i32)
declare i32 @sdivx32_8(i32)
declare i32 @sdivx32_10(i32)
declare i32 @sdivx32_12(i32)
declare i32 @sdivx32_14(i32)
declare i32 @sdivx32_24(i32)
declare i32 @sdivx32_28(i32)
declare i32 @sdivx32_60(i32)
declare i32 @sdivx32_100(i32)
declare i32 @sdivx32_127(i32)
declare i32 @sdivx32_641(i32)
declare i32 @sdivx32_1000(i32)
declare i32 @sdivx32_6700417(i32)
declare i32 @sdivx32_1000000000(i32)
declare i32 @sdivx32_1048576(i32)
declare i32 @sdivx32_2147483647(i32)
declare i32 @sdivx32_m1(i32)
declare i32 @sdivx32_m2(i32)
declare i32 @sdivx32_m3(i32)
declare i32 @sdivx32_m7(i32)
declare i32 @sdivx32_m8(i32)
declare i32 @sdivx32_m10(i32)
declare i32 @sdivx32_m12(i32)
declare i32 @sdivx32_m1000(i32)
declare i32 @sdivx32_m1048576(i32)
declare i32 @sdivx32_m1000000000(i32)
declare i32 @sdivx32_2147483646(i32)
declare i32 @sdivx32_m2147483648(i32)
declare i32 @sdivx32_m2147483647(i32)
declare i32 @sdivx32_1073741824(i32)
declare i32 @sdivx32_m1073741824(i32)
declare i64 @udiv64_1(i64)
declare i64 @udiv64_2(i64)
declare i64 @udiv64_3(i64)
declare i64 @udiv64_4(i64)
declare i64 @udiv64_5(i64)
declare i64 @udiv64_6(i64)
declare i64 @udiv64_7(i64)
declare i64 @udiv64_8(i64)
declare i64 @udiv64_10(i64)
declare i64 @udiv64_12(i64)
declare i64 @udiv64_14(i64)
declare i64 @udiv64_24(i64)
declare i64 @udiv64_28(i64)
declare i64 @udiv64_60(i64)
declare i64 @udiv64_100(i64)
declare i64 @udiv64_127(i64)
declare i64 @udiv64_641(i64)
declare i64 @udiv64_1000(i64)
declare i64 @udiv64_6700417(i64)
declare i64 @udiv64_1000000000(i64)
declare i64 @udiv64_1048576(i64)
declare i64 @udiv64_2147483647(i64)
declare i64 @udiv64_2305843009213693951(i64)
declare i64 @udiv64_18446744073709551615(i64)
declare i64 @udiv64_18446744073709551614(i64)
declare i64 @udiv64_9223372036854775808(i64)
declare i64 @udiv64_9223372036854775809(i64)
declare i64 @udiv64_9223372036854775807(i64)
declare i64 @udiv64_1000000000000000000(i64)
declare i64 @udiv64_13835058055282163712(i64)
declare i64 @urem64_1(i64)
declare i64 @urem64_2(i64)
declare i64 @urem64_3(i64)
declare i64 @urem64_4(i64)
declare i64 @urem64_5(i64)
declare i64 @urem64_6(i64)
declare i64 @urem64_7(i64)
declare i64 @urem64_8(i64)
declare i64 @urem64_10(i64)
declare i64 @urem64_12(i64)
declare i64 @urem64_14(i64)
declare i64 @urem64_24(i64)
declare i64 @urem64_28(i64)
declare i64 @urem64_60(i64)
declare i64 @urem64_100(i64)
declare i64 @urem64_127(i64)
declare i64 @urem64_641(i64)
declare i64 @urem64_1000(i64)
declare i64 @urem64_6700417(i64)
declare i64 @urem64_1000000000(i64)
declare i64 @urem64_1048576(i64)
declare i64 @urem64_2147483647(i64)
declare i64 @urem64_2305843009213693951(i64)
declare i64 @urem64_18446744073709551615(i64)
declare i64 @urem64_18446744073709551614(i64)
declare i64 @urem64_9223372036854775808(i64)
declare i64 @urem64_9223372036854775809(i64)
declare i64 @urem64_9223372036854775807(i64)
declare i64 @urem64_1000000000000000000(i64)
declare i64 @urem64_13835058055282163712(i64)
declare i64 @sdiv64_1(i64)
declare i64 @sdiv64_2(i64)
declare i64 @sdiv64_3(i64)
declare i64 @sdiv64_4(i64)
declare i64 @sdiv64_5(i64)
declare i64 @sdiv64_6(i64)
declare i64 @sdiv64_7(i64)
declare i64 @sdiv64_8(i64)
declare i64 @sdiv64_10(i64)
declare i64 @sdiv64_12(i64)
declare i64 @sdiv64_14(i64)
declare i64 @sdiv64_24(i64)
declare i64 @sdiv64_28(i64)
declare i64 @sdiv64_60(i64)
declare i64 @sdiv64_100(i64)
declare i64 @sdiv64_127(i64)
declare i64 @sdiv64_641(i64)
declare i64 @sdiv64_1000(i64)
declare i64 @sdiv64_6700417(i64)
declare i64 @sdiv64_1000000000(i64)
declare i64 @sdiv64_1048576(i64)
declare i64 @sdiv64_2147483647(i64)
declare i64 @sdiv64_2305843009213693951(i64)
declare i64 @sdiv64_m1(i64)
declare i64 @sdiv64_m2(i64)
declare i64 @sdiv64_m3(i64)
declare i64 @sdiv64_m7(i64)
declare i64 @sdiv64_m8(i64)
declare i64 @sdiv64_m10(i64)
declare i64 @sdiv64_m12(i64)
declare i64 @sdiv64_m1000(i64)
declare i64 @sdiv64_m1048576(i64)
declare i64 @sdiv64_m1000000000(i64)
declare i64 @sdiv64_9223372036854775807(i64)
declare i64 @sdiv64_9223372036854775806(i64)
declare i64 @sdiv64_m9223372036854775808(i64)
declare i64 @sdiv64_m9223372036854775807(i64)
declare i64 @sdiv64_4611686018427387904(i64)
declare i64 @sdiv64_m4611686018427387904(i64)
declare i64 @srem64_1(i64)
declare i64 @srem64_2(i64)
declare i64 @srem64_3(i64)
declare i64 @srem64_4(i64)
declare i64 @srem64_5(i64)
declare i64 @srem64_6(i64)
declare i64 @srem64_7(i64)
declare i64 @srem64_8(i64)
declare i64 @srem64_10(i64)
declare i64 @srem64_12(i64)
declare i64 @srem64_14(i64)
declare i64 @srem64_24(i64)
declare i64 @srem64_28(i64)
declare i64 @srem64_60(i64)
declare i64 @srem64_100(i64)
declare i64 @srem64_127(i64)
declare i64 @srem64_641(i64)
declare i64 @srem64_1000(i64)
declare i64 @srem64_6700417(i64)
declare i64 @srem64_1000000000(i64)
declare i64 @srem64_1048576(i64)
declare i64 @srem64_2147483647(i64)
declare i64 @srem64_2305843009213693951(i64)
declare i64 @srem64_m1(i64)
declare i64 @srem64_m2(i64)
declare i64 @srem64_m3(i64)
declare i64 @srem64_m7(i64)
declare i64 @srem64_m8(i64)
declare i64 @srem64_m10(i64)
declare i64 @srem64_m12(i64)
declare i64 @srem64_m1000(i64)
declare i64 @srem64_m1048576(i64)
declare i64 @srem64_m1000000000(i64)
declare i64 @srem64_9223372036854775807(i64)
declare i64 @srem64_9223372036854775806(i64)
declare i64 @srem64_m9223372036854775808(i64)
declare i64 @srem64_m9223372036854775807(i64)
declare i64 @srem64_4611686018427387904(i64)
declare i64 @srem64_m4611686018427387904(i64)
declare i64 @udivx64_1(i64)
declare i64 @udivx64_2(i64)
declare i64 @udivx64_3(i64)
declare i64 @udivx64_4(i64)
declare i64 @udivx64_5(i64)
declare i64 @udivx64_6(i64)
declare i64 @udivx64_7(i64)
declare i64 @udivx64_8(i64)
declare i64 @udivx64_10(i64)
declare i64 @udivx64_12(i64)
declare i64 @udivx64_14(i64)
declare i64 @udivx64_24(i64)
declare i64 @udivx64_28(i64)
declare i64 @udivx64_60(i64)
declare i64 @udivx64_100(i64)
declare i64 @udivx64_127(i64)
declare i64 @udivx64_641(i64)
declare i64 @udivx64_1000(i64)
declare i64 @udivx64_6700417(i64)
declare i64 @udivx64_1000000000(i64)
declare i64 @udivx64_1048576(i64)
declare i64 @udivx64_2147483647(i64)
declare i64 @udivx64_2305843009213693951(i64)
declare i64 @udivx64_18446744073709551615(i64)
declare i64 @udivx64_18446744073709551614(i64)
declare i64 @udivx64_9223372036854775808(i64)
declare i64 @udivx64_9223372036854775809(i64)
declare i64 @udivx64_9223372036854775807(i64)
declare i64 @udivx64_1000000000000000000(i64)
declare i64 @udivx64_13835058055282163712(i64)
declare i64 @sdivx64_1(i64)
declare i64 @sdivx64_2(i64)
declare i64 @sdivx64_3(i64)
declare i64 @sdivx64_4(i64)
declare i64 @sdivx64_5(i64)
declare i64 @sdivx64_6(i64)
declare i64 @sdivx64_7(i64)
declare i64 @sdivx64_8(i64)
declare i64 @sdivx64_10(i64)
declare i64 @sdivx64_12(i64)
declare i64 @sdivx64_14(i64)
declare i64 @sdivx64_24(i64)
declare i64 @sdivx64_28(i64)
declare i64 @sdivx64_60(i64)
declare i64 @sdivx64_100(i64)
declare i64 @sdivx64_127(i64)
declare i64 @sdivx64_641(i64)
declare i64 @sdivx64_1000(i64)
declare i64 @sdivx64_6700417(i64)
declare i64 @sdivx64_1000000000(i64)
declare i64 @sdivx64_1048576(i64)
declare i64 @sdivx64_2147483647(i64)
declare i64 @sdivx64_2305843009213693951(i64)
declare i64 @sdivx64_m1(i64)
declare i64 @sdivx64_m2(i64)
declare i64 @sdivx64_m3(i64)
declare i64 @sdivx64_m7(i64)
declare i64 @sdivx64_m8(i64)
declare i64 @sdivx64_m10(i64)
declare i64 @sdivx64_m12(i64)
declare i64 @sdivx64_m1000(i64)
declare i64 @sdivx64_m1048576(i64)
declare i64 @sdivx64_m1000000000(i64)
declare i64 @sdivx64_9223372036854775807(i64)
declare i64 @sdivx64_9223372036854775806(i64)
declare i64 @sdivx64_m9223372036854775808(i64)
declare i64 @sdivx64_m9223372036854775807(i64)
declare i64 @sdivx64_4611686018427387904(i64)
declare i64 @sdivx64_m4611686018427387904(i64)
declare i64 @udiv64_half_14(i64)
declare i64 @udiv64_half_7(i64)
declare i64 @urem64_mask40_1000000000(i64)
declare i64 @udiv64_mask40_1000000000(i64)
declare i64 @udiv64_zext_7(i64)
declare i64 @udiv64_zext_641(i64)
declare i64 @udiv64_shr3_6700417(i64)
declare i32 @udiv32_half_14(i32)
declare i32 @udiv32_half_7(i32)
declare i32 @urem32_half_28(i32)
declare i64 @udiv64_bmi2_7(i64)
declare i64 @udiv64_bmi2_10(i64)
declare i64 @udiv64_bmi2_14(i64)
declare i64 @udiv64_bmi2_28(i64)
declare i64 @udiv64_bmi2_1000000000(i64)
declare i64 @udiv64_bmi2_1000000000000000000(i64)
declare i64 @udiv64_bmi2_18446744073709551614(i64)
declare i64 @urem64_bmi2_7(i64)
declare i64 @urem64_bmi2_10(i64)
declare i64 @urem64_bmi2_14(i64)
declare i64 @urem64_bmi2_28(i64)
declare i64 @urem64_bmi2_1000000000(i64)
declare i64 @urem64_bmi2_1000000000000000000(i64)
declare i64 @urem64_bmi2_18446744073709551614(i64)
@name.udiv8_1 = private constant [8 x i8] c"udiv8_1\00"
@name.udiv8_2 = private constant [8 x i8] c"udiv8_2\00"
@name.udiv8_3 = private constant [8 x i8] c"udiv8_3\00"
@name.udiv8_4 = private constant [8 x i8] c"udiv8_4\00"
@name.udiv8_5 = private constant [8 x i8] c"udiv8_5\00"
@name.udiv8_6 = private constant [8 x i8] c"udiv8_6\00"
@name.udiv8_7 = private constant [8 x i8] c"udiv8_7\00"
@name.udiv8_8 = private constant [8 x i8] c"udiv8_8\00"
@name.udiv8_10 = private constant [9 x i8] c"udiv8_10\00"
@name.udiv8_12 = private constant [9 x i8] c"udiv8_12\00"
@name.udiv8_14 = private constant [9 x i8] c"udiv8_14\00"
@name.udiv8_24 = private constant [9 x i8] c"udiv8_24\00"
@name.udiv8_28 = private constant [9 x i8] c"udiv8_28\00"
@name.udiv8_60 = private constant [9 x i8] c"udiv8_60\00"
@name.udiv8_100 = private constant [10 x i8] c"udiv8_100\00"
@name.udiv8_127 = private constant [10 x i8] c"udiv8_127\00"
@name.udiv8_255 = private constant [10 x i8] c"udiv8_255\00"
@name.udiv8_254 = private constant [10 x i8] c"udiv8_254\00"
@name.udiv8_128 = private constant [10 x i8] c"udiv8_128\00"
@name.udiv8_129 = private constant [10 x i8] c"udiv8_129\00"
@name.udiv8_192 = private constant [10 x i8] c"udiv8_192\00"
@name.urem8_1 = private constant [8 x i8] c"urem8_1\00"
@name.urem8_2 = private constant [8 x i8] c"urem8_2\00"
@name.urem8_3 = private constant [8 x i8] c"urem8_3\00"
@name.urem8_4 = private constant [8 x i8] c"urem8_4\00"
@name.urem8_5 = private constant [8 x i8] c"urem8_5\00"
@name.urem8_6 = private constant [8 x i8] c"urem8_6\00"
@name.urem8_7 = private constant [8 x i8] c"urem8_7\00"
@name.urem8_8 = private constant [8 x i8] c"urem8_8\00"
@name.urem8_10 = private constant [9 x i8] c"urem8_10\00"
@name.urem8_12 = private constant [9 x i8] c"urem8_12\00"
@name.urem8_14 = private constant [9 x i8] c"urem8_14\00"
@name.urem8_24 = private constant [9 x i8] c"urem8_24\00"
@name.urem8_28 = private constant [9 x i8] c"urem8_28\00"
@name.urem8_60 = private constant [9 x i8] c"urem8_60\00"
@name.urem8_100 = private constant [10 x i8] c"urem8_100\00"
@name.urem8_127 = private constant [10 x i8] c"urem8_127\00"
@name.urem8_255 = private constant [10 x i8] c"urem8_255\00"
@name.urem8_254 = private constant [10 x i8] c"urem8_254\00"
@name.urem8_128 = private constant [10 x i8] c"urem8_128\00"
@name.urem8_129 = private constant [10 x i8] c"urem8_129\00"
@name.urem8_192 = private constant [10 x i8] c"urem8_192\00"
@name.sdiv8_1 = private constant [8 x i8] c"sdiv8_1\00"
@name.sdiv8_2 = private constant [8 x i8] c"sdiv8_2\00"
@name.sdiv8_3 = private constant [8 x i8] c"sdiv8_3\00"
@name.sdiv8_4 = private constant [8 x i8] c"sdiv8_4\00"
@name.sdiv8_5 = private constant [8 x i8] c"sdiv8_5\00"
@name.sdiv8_6 = private constant [8 x i8] c"sdiv8_6\00"
@name.sdiv8_7 = private constant [8 x i8] c"sdiv8_7\00"
@name.sdiv8_8 = private constant [8 x i8] c"sdiv8_8\00"
@name.sdiv8_10 = private constant [9 x i8] c"sdiv8_10\00"
@name.sdiv8_12 = private constant [9 x i8] c"sdiv8_12\00"
@name.sdiv8_14 = private constant [9 x i8] c"sdiv8_14\00"
@name.sdiv8_24 = private constant [9 x i8] c"sdiv8_24\00"
@name.sdiv8_28 = private constant [9 x i8] c"sdiv8_28\00"
@name.sdiv8_60 = private constant [9 x i8] c"sdiv8_60\00"
@name.sdiv8_100 = private constant [10 x i8] c"sdiv8_100\00"
@name.sdiv8_127 = private constant [10 x i8] c"sdiv8_127\00"
@name.sdiv8_m1 = private constant [9 x i8] c"sdiv8_m1\00"
@name.sdiv8_m2 = private constant [9 x i8] c"sdiv8_m2\00"
@name.sdiv8_m3 = private constant [9 x i8] c"sdiv8_m3\00"
@name.sdiv8_m7 = private constant [9 x i8] c"sdiv8_m7\00"
@name.sdiv8_m8 = private constant [9 x i8] c"sdiv8_m8\00"
@name.sdiv8_m10 = private constant [10 x i8] c"sdiv8_m10\00"
@name.sdiv8_m12 = private constant [10 x i8] c"sdiv8_m12\00"
@name.sdiv8_126 = private constant [10 x i8] c"sdiv8_126\00"
@name.sdiv8_m128 = private constant [11 x i8] c"sdiv8_m128\00"
@name.sdiv8_m127 = private constant [11 x i8] c"sdiv8_m127\00"
@name.sdiv8_64 = private constant [9 x i8] c"sdiv8_64\00"
@name.sdiv8_m64 = private constant [10 x i8] c"sdiv8_m64\00"
@name.srem8_1 = private constant [8 x i8] c"srem8_1\00"
@name.srem8_2 = private constant [8 x i8] c"srem8_2\00"
@name.srem8_3 = private constant [8 x i8] c"srem8_3\00"
@name.srem8_4 = private constant [8 x i8] c"srem8_4\00"
@name.srem8_5 = private constant [8 x i8] c"srem8_5\00"
@name.srem8_6 = private constant [8 x i8] c"srem8_6\00"
@name.srem8_7 = private constant [8 x i8] c"srem8_7\00"
@name.srem8_8 = private constant [8 x i8] c"srem8_8\00"
@name.srem8_10 = private constant [9 x i8] c"srem8_10\00"
@name.srem8_12 = private constant [9 x i8] c"srem8_12\00"
@name.srem8_14 = private constant [9 x i8] c"srem8_14\00"
@name.srem8_24 = private constant [9 x i8] c"srem8_24\00"
@name.srem8_28 = private constant [9 x i8] c"srem8_28\00"
@name.srem8_60 = private constant [9 x i8] c"srem8_60\00"
@name.srem8_100 = private constant [10 x i8] c"srem8_100\00"
@name.srem8_127 = private constant [10 x i8] c"srem8_127\00"
@name.srem8_m1 = private constant [9 x i8] c"srem8_m1\00"
@name.srem8_m2 = private constant [9 x i8] c"srem8_m2\00"
@name.srem8_m3 = private constant [9 x i8] c"srem8_m3\00"
@name.srem8_m7 = private constant [9 x i8] c"srem8_m7\00"
@name.srem8_m8 = private constant [9 x i8] c"srem8_m8\00"
@name.srem8_m10 = private constant [10 x i8] c"srem8_m10\00"
@name.srem8_m12 = private constant [10 x i8] c"srem8_m12\00"
@name.srem8_126 = private constant [10 x i8] c"srem8_126\00"
@name.srem8_m128 = private constant [11 x i8] c"srem8_m128\00"
@name.srem8_m127 = private constant [11 x i8] c"srem8_m127\00"
@name.srem8_64 = private constant [9 x i8] c"srem8_64\00"
@name.srem8_m64 = private constant [10 x i8] c"srem8_m64\00"
@name.udivx8_1 = private constant [9 x i8] c"udivx8_1\00"
@name.udivx8_2 = private constant [9 x i8] c"udivx8_2\00"
@name.udivx8_3 = private constant [9 x i8] c"udivx8_3\00"
@name.udivx8_4 = private constant [9 x i8] c"udivx8_4\00"
@name.udivx8_5 = private constant [9 x i8] c"udivx8_5\00"
@name.udivx8_6 = private constant [9 x i8] c"udivx8_6\00"
@name.udivx8_7 = private constant [9 x i8] c"udivx8_7\00"
@name.udivx8_8 = private constant [9 x i8] c"udivx8_8\00"
@name.udivx8_10 = private constant [10 x i8] c"udivx8_10\00"
@name.udivx8_12 = private constant [10 x i8] c"udivx8_12\00"
@name.udivx8_14 = private constant [10 x i8] c"udivx8_14\00"
@name.udivx8_24 = private constant [10 x i8] c"udivx8_24\00"
@name.udivx8_28 = private constant [10 x i8] c"udivx8_28\00"
@name.udivx8_60 = private constant [10 x i8] c"udivx8_60\00"
@name.udivx8_100 = private constant [11 x i8] c"udivx8_100\00"
@name.udivx8_127 = private constant [11 x i8] c"udivx8_127\00"
@name.udivx8_255 = private constant [11 x i8] c"udivx8_255\00"
@name.udivx8_254 = private constant [11 x i8] c"udivx8_254\00"
@name.udivx8_128 = private constant [11 x i8] c"udivx8_128\00"
@name.udivx8_129 = private constant [11 x i8] c"udivx8_129\00"
@name.udivx8_192 = private constant [11 x i8] c"udivx8_192\00"
@name.sdivx8_1 = private constant [9 x i8] c"sdivx8_1\00"
@name.sdivx8_2 = private constant [9 x i8] c"sdivx8_2\00"
@name.sdivx8_3 = private constant [9 x i8] c"sdivx8_3\00"
@name.sdivx8_4 = private constant [9 x i8] c"sdivx8_4\00"
@name.sdivx8_5 = private constant [9 x i8] c"sdivx8_5\00"
@name.sdivx8_6 = private constant [9 x i8] c"sdivx8_6\00"
@name.sdivx8_7 = private constant [9 x i8] c"sdivx8_7\00"
@name.sdivx8_8 = private constant [9 x i8] c"sdivx8_8\00"
@name.sdivx8_10 = private constant [10 x i8] c"sdivx8_10\00"
@name.sdivx8_12 = private constant [10 x i8] c"sdivx8_12\00"
@name.sdivx8_14 = private constant [10 x i8] c"sdivx8_14\00"
@name.sdivx8_24 = private constant [10 x i8] c"sdivx8_24\00"
@name.sdivx8_28 = private constant [10 x i8] c"sdivx8_28\00"
@name.sdivx8_60 = private constant [10 x i8] c"sdivx8_60\00"
@name.sdivx8_100 = private constant [11 x i8] c"sdivx8_100\00"
@name.sdivx8_127 = private constant [11 x i8] c"sdivx8_127\00"
@name.sdivx8_m1 = private constant [10 x i8] c"sdivx8_m1\00"
@name.sdivx8_m2 = private constant [10 x i8] c"sdivx8_m2\00"
@name.sdivx8_m3 = private constant [10 x i8] c"sdivx8_m3\00"
@name.sdivx8_m7 = private constant [10 x i8] c"sdivx8_m7\00"
@name.sdivx8_m8 = private constant [10 x i8] c"sdivx8_m8\00"
@name.sdivx8_m10 = private constant [11 x i8] c"sdivx8_m10\00"
@name.sdivx8_m12 = private constant [11 x i8] c"sdivx8_m12\00"
@name.sdivx8_126 = private constant [11 x i8] c"sdivx8_126\00"
@name.sdivx8_m128 = private constant [12 x i8] c"sdivx8_m128\00"
@name.sdivx8_m127 = private constant [12 x i8] c"sdivx8_m127\00"
@name.sdivx8_64 = private constant [10 x i8] c"sdivx8_64\00"
@name.sdivx8_m64 = private constant [11 x i8] c"sdivx8_m64\00"
@name.udiv16_1 = private constant [9 x i8] c"udiv16_1\00"
@name.udiv16_2 = private constant [9 x i8] c"udiv16_2\00"
@name.udiv16_3 = private constant [9 x i8] c"udiv16_3\00"
@name.udiv16_4 = private constant [9 x i8] c"udiv16_4\00"
@name.udiv16_5 = private constant [9 x i8] c"udiv16_5\00"
@name.udiv16_6 = private constant [9 x i8] c"udiv16_6\00"
@name.udiv16_7 = private constant [9 x i8] c"udiv16_7\00"
@name.udiv16_8 = private constant [9 x i8] c"udiv16_8\00"
@name.udiv16_10 = private constant [10 x i8] c"udiv16_10\00"
@name.udiv16_12 = private constant [10 x i8] c"udiv16_12\00"
@name.udiv16_14 = private constant [10 x i8] c"udiv16_14\00"
@name.udiv16_24 = private constant [10 x i8] c"udiv16_24\00"
@name.udiv16_28 = private constant [10 x i8] c"udiv16_28\00"
@name.udiv16_60 = private constant [10 x i8] c"udiv16_60\00"
@name.udiv16_100 = private constant [11 x i8] c"udiv16_100\00"
@name.udiv16_127 = private constant [11 x i8] c"udiv16_127\00"
@name.udiv16_641 = private constant [11 x i8] c"udiv16_641\00"
@name.udiv16_1000 = private constant [12 x i8] c"udiv16_1000\00"
@name.udiv16_65535 = private constant [13 x i8] c"udiv16_65535\00"
@name.udiv16_65534 = private constant [13 x i8] c"udiv16_65534\00"
@name.udiv16_32768 = private constant [13 x i8] c"udiv16_32768\00"
@name.udiv16_32769 = private constant [13 x i8] c"udiv16_32769\00"
@name.udiv16_32767 = private constant [13 x i8] c"udiv16_32767\00"
@name.udiv16_49152 = private constant [13 x i8] c"udiv16_49152\00"
@name.urem16_1 = private constant [9 x i8] c"urem16_1\00"
@name.urem16_2 = private constant [9 x i8] c"urem16_2\00"
@name.urem16_3 = private constant [9 x i8] c"urem16_3\00"
@name.urem16_4 = private constant [9 x i8] c"urem16_4\00"
@name.urem16_5 = private constant [9 x i8] c"urem16_5\00"
@name.urem16_6 = private constant [9 x i8] c"urem16_6\00"
@name.urem16_7 = private constant [9 x i8] c"urem16_7\00"
@name.urem16_8 = private constant [9 x i8] c"urem16_8\00"
@name.urem16_10 = private constant [10 x i8] c"urem16_10\00"
@name.urem16_12 = private constant [10 x i8] c"urem16_12\00"
@name.urem16_14 = private constant [10 x i8] c"urem16_14\00"
@name.urem16_24 = private constant [10 x i8] c"urem16_24\00"
@name.urem16_28 = private constant [10 x i8] c"urem16_28\00"
@name.urem16_60 = private constant [10 x i8] c"urem16_60\00"
@name.urem16_100 = private constant [11 x i8] c"urem16_100\00"
@name.urem16_127 = private constant [11 x i8] c"urem16_127\00"
@name.urem16_641 = private constant [11 x i8] c"urem16_641\00"
@name.urem16_1000 = private constant [12 x i8] c"urem16_1000\00"
@name.urem16_65535 = private constant [13 x i8] c"urem16_65535\00"
@name.urem16_65534 = private constant [13 x i8] c"urem16_65534\00"
@name.urem16_32768 = private constant [13 x i8] c"urem16_32768\00"
@name.urem16_32769 = private constant [13 x i8] c"urem16_32769\00"
@name.urem16_32767 = private constant [13 x i8] c"urem16_32767\00"
@name.urem16_49152 = private constant [13 x i8] c"urem16_49152\00"
@name.sdiv16_1 = private constant [9 x i8] c"sdiv16_1\00"
@name.sdiv16_2 = private constant [9 x i8] c"sdiv16_2\00"
@name.sdiv16_3 = private constant [9 x i8] c"sdiv16_3\00"
@name.sdiv16_4 = private constant [9 x i8] c"sdiv16_4\00"
@name.sdiv16_5 = private constant [9 x i8] c"sdiv16_5\00"
@name.sdiv16_6 = private constant [9 x i8] c"sdiv16_6\00"
@name.sdiv16_7 = private constant [9 x i8] c"sdiv16_7\00"
@name.sdiv16_8 = private constant [9 x i8] c"sdiv16_8\00"
@name.sdiv16_10 = private constant [10 x i8] c"sdiv16_10\00"
@name.sdiv16_12 = private constant [10 x i8] c"sdiv16_12\00"
@name.sdiv16_14 = private constant [10 x i8] c"sdiv16_14\00"
@name.sdiv16_24 = private constant [10 x i8] c"sdiv16_24\00"
@name.sdiv16_28 = private constant [10 x i8] c"sdiv16_28\00"
@name.sdiv16_60 = private constant [10 x i8] c"sdiv16_60\00"
@name.sdiv16_100 = private constant [11 x i8] c"sdiv16_100\00"
@name.sdiv16_127 = private constant [11 x i8] c"sdiv16_127\00"
@name.sdiv16_641 = private constant [11 x i8] c"sdiv16_641\00"
@name.sdiv16_1000 = private constant [12 x i8] c"sdiv16_1000\00"
@name.sdiv16_m1 = private constant [10 x i8] c"sdiv16_m1\00"
@name.sdiv16_m2 = private constant [10 x i8] c"sdiv16_m2\00"
@name.sdiv16_m3 = private constant [10 x i8] c"sdiv16_m3\00"
@name.sdiv16_m7 = private constant [10 x i8] c"sdiv16_m7\00"
@name.sdiv16_m8 = private constant [10 x i8] c"sdiv16_m8\00"
@name.sdiv16_m10 = private constant [11 x i8] c"sdiv16_m10\00"
@name.sdiv16_m12 = private constant [11 x i8] c"sdiv16_m12\00"
@name.sdiv16_m1000 = private constant [13 x i8] c"sdiv16_m1000\00"
@name.sdiv16_32767 = private constant [13 x i8] c"sdiv16_32767\00"
@name.sdiv16_32766 = private constant [13 x i8] c"sdiv16_32766\00"
@name.sdiv16_m32768 = private constant [14 x i8] c"sdiv16_m32768\00"
@name.sdiv16_m32767 = private constant [14 x i8] c"sdiv16_m32767\00"
@name.sdiv16_16384 = private constant [13 x i8] c"sdiv16_16384\00"
@name.sdiv16_m16384 = private constant [14 x i8] c"sdiv16_m16384\00"
@name.srem16_1 = private constant [9 x i8] c"srem16_1\00"
@name.srem16_2 = private constant [9 x i8] c"srem16_2\00"
@name.srem16_3 = private constant [9 x i8] c"srem16_3\00"
@name.srem16_4 = private constant [9 x i8] c"srem16_4\00"
@name.srem16_5 = private constant [9 x i8] c"srem16_5\00"
@name.srem16_6 = private constant [9 x i8] c"srem16_6\00"
@name.srem16_7 = private constant [9 x i8] c"srem16_7\00"
@name.srem16_8 = private constant [9 x i8] c"srem16_8\00"
@name.srem16_10 = private constant [10 x i8] c"srem16_10\00"
@name.srem16_12 = private constant [10 x i8] c"srem16_12\00"
@name.srem16_14 = private constant [10 x i8] c"srem16_14\00"
@name.srem16_24 = private constant [10 x i8] c"srem16_24\00"
@name.srem16_28 = private constant [10 x i8] c"srem16_28\00"
@name.srem16_60 = private constant [10 x i8] c"srem16_60\00"
@name.srem16_100 = private constant [11 x i8] c"srem16_100\00"
@name.srem16_127 = private constant [11 x i8] c"srem16_127\00"
@name.srem16_641 = private constant [11 x i8] c"srem16_641\00"
@name.srem16_1000 = private constant [12 x i8] c"srem16_1000\00"
@name.srem16_m1 = private constant [10 x i8] c"srem16_m1\00"
@name.srem16_m2 = private constant [10 x i8] c"srem16_m2\00"
@name.srem16_m3 = private constant [10 x i8] c"srem16_m3\00"
@name.srem16_m7 = private constant [10 x i8] c"srem16_m7\00"
@name.srem16_m8 = private constant [10 x i8] c"srem16_m8\00"
@name.srem16_m10 = private constant [11 x i8] c"srem16_m10\00"
@name.srem16_m12 = private constant [11 x i8] c"srem16_m12\00"
@name.srem16_m1000 = private constant [13 x i8] c"srem16_m1000\00"
@name.srem16_32767 = private constant [13 x i8] c"srem16_32767\00"
@name.srem16_32766 = private constant [13 x i8] c"srem16_32766\00"
@name.srem16_m32768 = private constant [14 x i8] c"srem16_m32768\00"
@name.srem16_m32767 = private constant [14 x i8] c"srem16_m32767\00"
@name.srem16_16384 = private constant [13 x i8] c"srem16_16384\00"
@name.srem16_m16384 = private constant [14 x i8] c"srem16_m16384\00"
@name.udivx16_1 = private constant [10 x i8] c"udivx16_1\00"
@name.udivx16_2 = private constant [10 x i8] c"udivx16_2\00"
@name.udivx16_3 = private constant [10 x i8] c"udivx16_3\00"
@name.udivx16_4 = private constant [10 x i8] c"udivx16_4\00"
@name.udivx16_5 = private constant [10 x i8] c"udivx16_5\00"
@name.udivx16_6 = private constant [10 x i8] c"udivx16_6\00"
@name.udivx16_7 = private constant [10 x i8] c"udivx16_7\00"
@name.udivx16_8 = private constant [10 x i8] c"udivx16_8\00"
@name.udivx16_10 = private constant [11 x i8] c"udivx16_10\00"
@name.udivx16_12 = private constant [11 x i8] c"udivx16_12\00"
@name.udivx16_14 = private constant [11 x i8] c"udivx16_14\00"
@name.udivx16_24 = private constant [11 x i8] c"udivx16_24\00"
@name.udivx16_28 = private constant [11 x i8] c"udivx16_28\00"
@name.udivx16_60 = private constant [11 x i8] c"udivx16_60\00"
@name.udivx16_100 = private constant [12 x i8] c"udivx16_100\00"
@name.udivx16_127 = private constant [12 x i8] c"udivx16_127\00"
@name.udivx16_641 = private constant [12 x i8] c"udivx16_641\00"
@name.udivx16_1000 = private constant [13 x i8] c"udivx16_1000\00"
@name.udivx16_65535 = private constant [14 x i8] c"udivx16_65535\00"
@name.udivx16_65534 = private constant [14 x i8] c"udivx16_65534\00"
@name.udivx16_32768 = private constant [14 x i8] c"udivx16_32768\00"
@name.udivx16_32769 = private constant [14 x i8] c"udivx16_32769\00"
@name.udivx16_32767 = private constant [14 x i8] c"udivx16_32767\00"
@name.udivx16_49152 = private constant [14 x i8] c"udivx16_49152\00"
@name.sdivx16_1 = private constant [10 x i8] c"sdivx16_1\00"
@name.sdivx16_2 = private constant [10 x i8] c"sdivx16_2\00"
@name.sdivx16_3 = private constant [10 x i8] c"sdivx16_3\00"
@name.sdivx16_4 = private constant [10 x i8] c"sdivx16_4\00"
@name.sdivx16_5 = private constant [10 x i8] c"sdivx16_5\00"
@name.sdivx16_6 = private constant [10 x i8] c"sdivx16_6\00"
@name.sdivx16_7 = private constant [10 x i8] c"sdivx16_7\00"
@name.sdivx16_8 = private constant [10 x i8] c"sdivx16_8\00"
@name.sdivx16_10 = private constant [11 x i8] c"sdivx16_10\00"
@name.sdivx16_12 = private constant [11 x i8] c"sdivx16_12\00"
@name.sdivx16_14 = private constant [11 x i8] c"sdivx16_14\00"
@name.sdivx16_24 = private constant [11 x i8] c"sdivx16_24\00"
@name.sdivx16_28 = private constant [11 x i8] c"sdivx16_28\00"
@name.sdivx16_60 = private constant [11 x i8] c"sdivx16_60\00"
@name.sdivx16_100 = private constant [12 x i8] c"sdivx16_100\00"
@name.sdivx16_127 = private constant [12 x i8] c"sdivx16_127\00"
@name.sdivx16_641 = private constant [12 x i8] c"sdivx16_641\00"
@name.sdivx16_1000 = private constant [13 x i8] c"sdivx16_1000\00"
@name.sdivx16_m1 = private constant [11 x i8] c"sdivx16_m1\00"
@name.sdivx16_m2 = private constant [11 x i8] c"sdivx16_m2\00"
@name.sdivx16_m3 = private constant [11 x i8] c"sdivx16_m3\00"
@name.sdivx16_m7 = private constant [11 x i8] c"sdivx16_m7\00"
@name.sdivx16_m8 = private constant [11 x i8] c"sdivx16_m8\00"
@name.sdivx16_m10 = private constant [12 x i8] c"sdivx16_m10\00"
@name.sdivx16_m12 = private constant [12 x i8] c"sdivx16_m12\00"
@name.sdivx16_m1000 = private constant [14 x i8] c"sdivx16_m1000\00"
@name.sdivx16_32767 = private constant [14 x i8] c"sdivx16_32767\00"
@name.sdivx16_32766 = private constant [14 x i8] c"sdivx16_32766\00"
@name.sdivx16_m32768 = private constant [15 x i8] c"sdivx16_m32768\00"
@name.sdivx16_m32767 = private constant [15 x i8] c"sdivx16_m32767\00"
@name.sdivx16_16384 = private constant [14 x i8] c"sdivx16_16384\00"
@name.sdivx16_m16384 = private constant [15 x i8] c"sdivx16_m16384\00"
@name.udiv32_1 = private constant [9 x i8] c"udiv32_1\00"
@name.udiv32_2 = private constant [9 x i8] c"udiv32_2\00"
@name.udiv32_3 = private constant [9 x i8] c"udiv32_3\00"
@name.udiv32_4 = private constant [9 x i8] c"udiv32_4\00"
@name.udiv32_5 = private constant [9 x i8] c"udiv32_5\00"
@name.udiv32_6 = private constant [9 x i8] c"udiv32_6\00"
@name.udiv32_7 = private constant [9 x i8] c"udiv32_7\00"
@name.udiv32_8 = private constant [9 x i8] c"udiv32_8\00"
@name.udiv32_10 = private constant [10 x i8] c"udiv32_10\00"
@name.udiv32_12 = private constant [10 x i8] c"udiv32_12\00"
@name.udiv32_14 = private constant [10 x i8] c"udiv32_14\00"
@name.udiv32_24 = private constant [10 x i8] c"udiv32_24\00"
@name.udiv32_28 = private constant [10 x i8] c"udiv32_28\00"
@name.udiv32_60 = private constant [10 x i8] c"udiv32_60\00"
@name.udiv32_100 = private constant [11 x i8] c"udiv32_100\00"
@name.udiv32_127 = private constant [11 x i8] c"udiv32_127\00"
@name.udiv32_641 = private constant [11 x i8] c"udiv32_641\00"
@name.udiv32_1000 = private constant [12 x i8] c"udiv32_1000\00"
@name.udiv32_6700417 = private constant [15 x i8] c"udiv32_6700417\00"
@name.udiv32_1000000000 = private constant [18 x i8] c"udiv32_1000000000\00"
@name.udiv32_1048576 = private constant [15 x i8] c"udiv32_1048576\00"
@name.udiv32_2147483647 = private constant [18 x i8] c"udiv32_2147483647\00"
@name.udiv32_4294967295 = private constant [18 x i8] c"udiv32_4294967295\00"
@name.udiv32_4294967294 = private constant [18 x i8] c"udiv32_4294967294\00"
@name.udiv32_2147483648 = private constant [18 x i8] c"udiv32_2147483648\00"
@name.udiv32_2147483649 = private constant [18 x i8] c"udiv32_2147483649\00"
@name.udiv32_3221225472 = private constant [18 x i8] c"udiv32_3221225472\00"
@name.urem32_1 = private constant [9 x i8] c"urem32_1\00"
@name.urem32_2 = private constant [9 x i8] c"urem32_2\00"
@name.urem32_3 = private constant [9 x i8] c"urem32_3\00"
@name.urem32_4 = private constant [9 x i8] c"urem32_4\00"
@name.urem32_5 = private constant [9 x i8] c"urem32_5\00"
@name.urem32_6 = private constant [9 x i8] c"urem32_6\00"
@name.urem32_7 = private constant [9 x i8] c"urem32_7\00"
@name.urem32_8 = private constant [9 x i8] c"urem32_8\00"
@name.urem32_10 = private constant [10 x i8] c"urem32_10\00"
@name.urem32_12 = private constant [10 x i8] c"urem32_12\00"
@name.urem32_14 = private constant [10 x i8] c"urem32_14\00"
@name.urem32_24 = private constant [10 x i8] c"urem32_24\00"
@name.urem32_28 = private constant [10 x i8] c"urem32_28\00"
@name.urem32_60 = private constant [10 x i8] c"urem32_60\00"
@name.urem32_100 = private constant [11 x i8] c"urem32_100\00"
@name.urem32_127 = private constant [11 x i8] c"urem32_127\00"
@name.urem32_641 = private constant [11 x i8] c"urem32_641\00"
@name.urem32_1000 = private constant [12 x i8] c"urem32_1000\00"
@name.urem32_6700417 = private constant [15 x i8] c"urem32_6700417\00"
@name.urem32_1000000000 = private constant [18 x i8] c"urem32_1000000000\00"
@name.urem32_1048576 = private constant [15 x i8] c"urem32_1048576\00"
@name.urem32_2147483647 = private constant [18 x i8] c"urem32_2147483647\00"
@name.urem32_4294967295 = private constant [18 x i8] c"urem32_4294967295\00"
@name.urem32_4294967294 = private constant [18 x i8] c"urem32_4294967294\00"
@name.urem32_2147483648 = private constant [18 x i8] c"urem32_2147483648\00"
@name.urem32_2147483649 = private constant [18 x i8] c"urem32_2147483649\00"
@name.urem32_3221225472 = private constant [18 x i8] c"urem32_3221225472\00"
@name.sdiv32_1 = private constant [9 x i8] c"sdiv32_1\00"
@name.sdiv32_2 = private constant [9 x i8] c"sdiv32_2\00"
@name.sdiv32_3 = private constant [9 x i8] c"sdiv32_3\00"
@name.sdiv32_4 = private constant [9 x i8] c"sdiv32_4\00"
@name.sdiv32_5 = private constant [9 x i8] c"sdiv32_5\00"
@name.sdiv32_6 = private constant [9 x i8] c"sdiv32_6\00"
@name.sdiv32_7 = private constant [9 x i8] c"sdiv32_7\00"
@name.sdiv32_8 = private constant [9 x i8] c"sdiv32_8\00"
@name.sdiv32_10 = private constant [10 x i8] c"sdiv32_10\00"
@name.sdiv32_12 = private constant [10 x i8] c"sdiv32_12\00"
@name.sdiv32_14 = private constant [10 x i8] c"sdiv32_14\00"
@name.sdiv32_24 = private constant [10 x i8] c"sdiv32_24\00"
@name.sdiv32_28 = private constant [10 x i8] c"sdiv32_28\00"
@name.sdiv32_60 = private constant [10 x i8] c"sdiv32_60\00"
@name.sdiv32_100 = private constant [11 x i8] c"sdiv32_100\00"
@name.sdiv32_127 = private constant [11 x i8] c"sdiv32_127\00"
@name.sdiv32_641 = private constant [11 x i8] c"sdiv32_641\00"
@name.sdiv32_1000 = private constant [12 x i8] c"sdiv32_1000\00"
@name.sdiv32_6700417 = private constant [15 x i8] c"sdiv32_6700417\00"
@name.sdiv32_1000000000 = private constant [18 x i8] c"sdiv32_1000000000\00"
@name.sdiv32_1048576 = private constant [15 x i8] c"sdiv32_1048576\00"
@name.sdiv32_2147483647 = private constant [18 x i8] c"sdiv32_2147483647\00"
@name.sdiv32_m1 = private constant [10 x i8] c"sdiv32_m1\00"
@name.sdiv32_m2 = private constant [10 x i8] c"sdiv32_m2\00"
@name.sdiv32_m3 = private constant [10 x i8] c"sdiv32_m3\00"
@name.sdiv32_m7 = private constant [10 x i8] c"sdiv32_m7\00"
@name.sdiv32_m8 = private constant [10 x i8] c"sdiv32_m8\00"
@name.sdiv32_m10 = private constant [11 x i8] c"sdiv32_m10\00"
@name.sdiv32_m12 = private constant [11 x i8] c"sdiv32_m12\00"
@name.sdiv32_m1000 = private constant [13 x i8] c"sdiv32_m1000\00"
@name.sdiv32_m1048576 = private constant [16 x i8] c"sdiv32_m1048576\00"
@name.sdiv32_m1000000000 = private constant [19 x i8] c"sdiv32_m1000000000\00"
@name.sdiv32_2147483646 = private constant [18 x i8] c"sdiv32_2147483646\00"
@name.sdiv32_m2147483648 = private constant [19 x i8] c"sdiv32_m2147483648\00"
@name.sdiv32_m2147483647 = private constant [19 x i8] c"sdiv32_m2147483647\00"
@name.sdiv32_1073741824 = private constant [18 x i8] c"sdiv32_1073741824\00"
@name.sdiv32_m1073741824 = private constant [19 x i8] c"sdiv32_m1073741824\00"
@name.srem32_1 = private constant [9 x i8] c"srem32_1\00"
@name.srem32_2 = private constant [9 x i8] c"srem32_2\00"
@name.srem32_3 = private constant [9 x i8] c"srem32_3\00"
@name.srem32_4 = private constant [9 x i8] c"srem32_4\00"
@name.srem32_5 = private constant [9 x i8] c"srem32_5\00"
@name.srem32_6 = private constant [9 x i8] c"srem32_6\00"
@name.srem32_7 = private constant [9 x i8] c"srem32_7\00"
@name.srem32_8 = private constant [9 x i8] c"srem32_8\00"
@name.srem32_10 = private constant [10 x i8] c"srem32_10\00"
@name.srem32_12 = private constant [10 x i8] c"srem32_12\00"
@name.srem32_14 = private constant [10 x i8] c"srem32_14\00"
@name.srem32_24 = private constant [10 x i8] c"srem32_24\00"
@name.srem32_28 = private constant [10 x i8] c"srem32_28\00"
@name.srem32_60 = private constant [10 x i8] c"srem32_60\00"
@name.srem32_100 = private constant [11 x i8] c"srem32_100\00"
@name.srem32_127 = private constant [11 x i8] c"srem32_127\00"
@name.srem32_641 = private constant [11 x i8] c"srem32_641\00"
@name.srem32_1000 = private constant [12 x i8] c"srem32_1000\00"
@name.srem32_6700417 = private constant [15 x i8] c"srem32_6700417\00"
@name.srem32_1000000000 = private constant [18 x i8] c"srem32_1000000000\00"
@name.srem32_1048576 = private constant [15 x i8] c"srem32_1048576\00"
@name.srem32_2147483647 = private constant [18 x i8] c"srem32_2147483647\00"
@name.srem32_m1 = private constant [10 x i8] c"srem32_m1\00"
@name.srem32_m2 = private constant [10 x i8] c"srem32_m2\00"
@name.srem32_m3 = private constant [10 x i8] c"srem32_m3\00"
@name.srem32_m7 = private constant [10 x i8] c"srem32_m7\00"
@name.srem32_m8 = private constant [10 x i8] c"srem32_m8\00"
@name.srem32_m10 = private constant [11 x i8] c"srem32_m10\00"
@name.srem32_m12 = private constant [11 x i8] c"srem32_m12\00"
@name.srem32_m1000 = private constant [13 x i8] c"srem32_m1000\00"
@name.srem32_m1048576 = private constant [16 x i8] c"srem32_m1048576\00"
@name.srem32_m1000000000 = private constant [19 x i8] c"srem32_m1000000000\00"
@name.srem32_2147483646 = private constant [18 x i8] c"srem32_2147483646\00"
@name.srem32_m2147483648 = private constant [19 x i8] c"srem32_m2147483648\00"
@name.srem32_m2147483647 = private constant [19 x i8] c"srem32_m2147483647\00"
@name.srem32_1073741824 = private constant [18 x i8] c"srem32_1073741824\00"
@name.srem32_m1073741824 = private constant [19 x i8] c"srem32_m1073741824\00"
@name.udivx32_1 = private constant [10 x i8] c"udivx32_1\00"
@name.udivx32_2 = private constant [10 x i8] c"udivx32_2\00"
@name.udivx32_3 = private constant [10 x i8] c"udivx32_3\00"
@name.udivx32_4 = private constant [10 x i8] c"udivx32_4\00"
@name.udivx32_5 = private constant [10 x i8] c"udivx32_5\00"
@name.udivx32_6 = private constant [10 x i8] c"udivx32_6\00"
@name.udivx32_7 = private constant [10 x i8] c"udivx32_7\00"
@name.udivx32_8 = private constant [10 x i8] c"udivx32_8\00"
@name.udivx32_10 = private constant [11 x i8] c"udivx32_10\00"
@name.udivx32_12 = private constant [11 x i8] c"udivx32_12\00"
@name.udivx32_14 = private constant [11 x i8] c"udivx32_14\00"
@name.udivx32_24 = private constant [11 x i8] c"udivx32_24\00"
@name.udivx32_28 = private constant [11 x i8] c"udivx32_28\00"
@name.udivx32_60 = private constant [11 x i8] c"udivx32_60\00"
@name.udivx32_100 = private constant [12 x i8] c"udivx32_100\00"
@name.udivx32_127 = private constant [12 x i8] c"udivx32_127\00"
@name.udivx32_641 = private constant [12 x i8] c"udivx32_641\00"
@name.udivx32_1000 = private constant [13 x i8] c"udivx32_1000\00"
@name.udivx32_6700417 = private constant [16 x i8] c"udivx32_6700417\00"
@name.udivx32_1000000000 = private constant [19 x i8] c"udivx32_1000000000\00"
@name.udivx32_1048576 = private constant [16 x i8] c"udivx32_1048576\00"
@name.udivx32_2147483647 = private constant [19 x i8] c"udivx32_2147483647\00"
@name.udivx32_4294967295 = private constant [19 x i8] c"udivx32_4294967295\00"
@name.udivx32_4294967294 = private constant [19 x i8] c"udivx32_4294967294\00"
@name.udivx32_2147483648 = private constant [19 x i8] c"udivx32_2147483648\00"
@name.udivx32_2147483649 = private constant [19 x i8] c"udivx32_2147483649\00"
@name.udivx32_3221225472 = private constant [19 x i8] c"udivx32_3221225472\00"
@name.sdivx32_1 = private constant [10 x i8] c"sdivx32_1\00"
@name.sdivx32_2 = private constant [10 x i8] c"sdivx32_2\00"
@name.sdivx32_3 = private constant [10 x i8] c"sdivx32_3\00"
@name.sdivx32_4 = private constant [10 x i8] c"sdivx32_4\00"
@name.sdivx32_5 = private constant [10 x i8] c"sdivx32_5\00"
@name.sdivx32_6 = private constant [10 x i8] c"sdivx32_6\00"
@name.sdivx32_7 = private constant [10 x i8] c"sdivx32_7\00"
@name.sdivx32_8 = private constant [10 x i8] c"sdivx32_8\00"
@name.sdivx32_10 = private constant [11 x i8] c"sdivx32_10\00"
@name.sdivx32_12 = private constant [11 x i8] c"sdivx32_12\00"
@name.sdivx32_14 = private constant [11 x i8] c"sdivx32_14\00"
@name.sdivx32_24 = private constant [11 x i8] c"sdivx32_24\00"
@name.sdivx32_28 = private constant [11 x i8] c"sdivx32_28\00"
@name.sdivx32_60 = private constant [11 x i8] c"sdivx32_60\00"
@name.sdivx32_100 = private constant [12 x i8] c"sdivx32_100\00"
@name.sdivx32_127 = private constant [12 x i8] c"sdivx32_127\00"
@name.sdivx32_641 = private constant [12 x i8] c"sdivx32_641\00"
@name.sdivx32_1000 = private constant [13 x i8] c"sdivx32_1000\00"
@name.sdivx32_6700417 = private constant [16 x i8] c"sdivx32_6700417\00"
@name.sdivx32_1000000000 = private constant [19 x i8] c"sdivx32_1000000000\00"
@name.sdivx32_1048576 = private constant [16 x i8] c"sdivx32_1048576\00"
@name.sdivx32_2147483647 = private constant [19 x i8] c"sdivx32_2147483647\00"
@name.sdivx32_m1 = private constant [11 x i8] c"sdivx32_m1\00"
@name.sdivx32_m2 = private constant [11 x i8] c"sdivx32_m2\00"
@name.sdivx32_m3 = private constant [11 x i8] c"sdivx32_m3\00"
@name.sdivx32_m7 = private constant [11 x i8] c"sdivx32_m7\00"
@name.sdivx32_m8 = private constant [11 x i8] c"sdivx32_m8\00"
@name.sdivx32_m10 = private constant [12 x i8] c"sdivx32_m10\00"
@name.sdivx32_m12 = private constant [12 x i8] c"sdivx32_m12\00"
@name.sdivx32_m1000 = private constant [14 x i8] c"sdivx32_m1000\00"
@name.sdivx32_m1048576 = private constant [17 x i8] c"sdivx32_m1048576\00"
@name.sdivx32_m1000000000 = private constant [20 x i8] c"sdivx32_m1000000000\00"
@name.sdivx32_2147483646 = private constant [19 x i8] c"sdivx32_2147483646\00"
@name.sdivx32_m2147483648 = private constant [20 x i8] c"sdivx32_m2147483648\00"
@name.sdivx32_m2147483647 = private constant [20 x i8] c"sdivx32_m2147483647\00"
@name.sdivx32_1073741824 = private constant [19 x i8] c"sdivx32_1073741824\00"
@name.sdivx32_m1073741824 = private constant [20 x i8] c"sdivx32_m1073741824\00"
@name.udiv64_1 = private constant [9 x i8] c"udiv64_1\00"
@name.udiv64_2 = private constant [9 x i8] c"udiv64_2\00"
@name.udiv64_3 = private constant [9 x i8] c"udiv64_3\00"
@name.udiv64_4 = private constant [9 x i8] c"udiv64_4\00"
@name.udiv64_5 = private constant [9 x i8] c"udiv64_5\00"
@name.udiv64_6 = private constant [9 x i8] c"udiv64_6\00"
@name.udiv64_7 = private constant [9 x i8] c"udiv64_7\00"
@name.udiv64_8 = private constant [9 x i8] c"udiv64_8\00"
@name.udiv64_10 = private constant [10 x i8] c"udiv64_10\00"
@name.udiv64_12 = private constant [10 x i8] c"udiv64_12\00"
@name.udiv64_14 = private constant [10 x i8] c"udiv64_14\00"
@name.udiv64_24 = private constant [10 x i8] c"udiv64_24\00"
@name.udiv64_28 = private constant [10 x i8] c"udiv64_28\00"
@name.udiv64_60 = private constant [10 x i8] c"udiv64_60\00"
@name.udiv64_100 = private constant [11 x i8] c"udiv64_100\00"
@name.udiv64_127 = private constant [11 x i8] c"udiv64_127\00"
@name.udiv64_641 = private constant [11 x i8] c"udiv64_641\00"
@name.udiv64_1000 = private constant [12 x i8] c"udiv64_1000\00"
@name.udiv64_6700417 = private constant [15 x i8] c"udiv64_6700417\00"
@name.udiv64_1000000000 = private constant [18 x i8] c"udiv64_1000000000\00"
@name.udiv64_1048576 = private constant [15 x i8] c"udiv64_1048576\00"
@name.udiv64_2147483647 = private constant [18 x i8] c"udiv64_2147483647\00"
@name.udiv64_2305843009213693951 = private constant [27 x i8] c"udiv64_2305843009213693951\00"
@name.udiv64_18446744073709551615 = private constant [28 x i8] c"udiv64_18446744073709551615\00"
@name.udiv64_18446744073709551614 = private constant [28 x i8] c"udiv64_18446744073709551614\00"
@name.udiv64_9223372036854775808 = private constant [27 x i8] c"udiv64_9223372036854775808\00"
@name.udiv64_9223372036854775809 = private constant [27 x i8] c"udiv64_9223372036854775809\00"
@name.udiv64_9223372036854775807 = private constant [27 x i8] c"udiv64_9223372036854775807\00"
@name.udiv64_1000000000000000000 = private constant [27 x i8] c"udiv64_1000000000000000000\00"
@name.udiv64_13835058055282163712 = private constant [28 x i8] c"udiv64_13835058055282163712\00"
@name.urem64_1 = private constant [9 x i8] c"urem64_1\00"
@name.urem64_2 = private constant [9 x i8] c"urem64_2\00"
@name.urem64_3 = private constant [9 x i8] c"urem64_3\00"
@name.urem64_4 = private constant [9 x i8] c"urem64_4\00"
@name.urem64_5 = private constant [9 x i8] c"urem64_5\00"
@name.urem64_6 = private constant [9 x i8] c"urem64_6\00"
@name.urem64_7 = private constant [9 x i8] c"urem64_7\00"
@name.urem64_8 = private constant [9 x i8] c"urem64_8\00"
@name.urem64_10 = private constant [10 x i8] c"urem64_10\00"
@name.urem64_12 = private constant [10 x i8] c"urem64_12\00"
@name.urem64_14 = private constant [10 x i8] c"urem64_14\00"
@name.urem64_24 = private constant [10 x i8] c"urem64_24\00"
@name.urem64_28 = private constant [10 x i8] c"urem64_28\00"
@name.urem64_60 = private constant [10 x i8] c"urem64_60\00"
@name.urem64_100 = private constant [11 x i8] c"urem64_100\00"
@name.urem64_127 = private constant [11 x i8] c"urem64_127\00"
@name.urem64_641 = private constant [11 x i8] c"urem64_641\00"
@name.urem64_1000 = private constant [12 x i8] c"urem64_1000\00"
@name.urem64_6700417 = private constant [15 x i8] c"urem64_6700417\00"
@name.urem64_1000000000 = private constant [18 x i8] c"urem64_1000000000\00"
@name.urem64_1048576 = private constant [15 x i8] c"urem64_1048576\00"
@name.urem64_2147483647 = private constant [18 x i8] c"urem64_2147483647\00"
@name.urem64_2305843009213693951 = private constant [27 x i8] c"urem64_2305843009213693951\00"
@name.urem64_18446744073709551615 = private constant [28 x i8] c"urem64_18446744073709551615\00"
@name.urem64_18446744073709551614 = private constant [28 x i8] c"urem64_18446744073709551614\00"
@name.urem64_9223372036854775808 = private constant [27 x i8] c"urem64_9223372036854775808\00"
@name.urem64_9223372036854775809 = private constant [27 x i8] c"urem64_9223372036854775809\00"
@name.urem64_9223372036854775807 = private constant [27 x i8] c"urem64_9223372036854775807\00"
@name.urem64_1000000000000000000 = private constant [27 x i8] c"urem64_1000000000000000000\00"
@name.urem64_13835058055282163712 = private constant [28 x i8] c"urem64_13835058055282163712\00"
@name.sdiv64_1 = private constant [9 x i8] c"sdiv64_1\00"
@name.sdiv64_2 = private constant [9 x i8] c"sdiv64_2\00"
@name.sdiv64_3 = private constant [9 x i8] c"sdiv64_3\00"
@name.sdiv64_4 = private constant [9 x i8] c"sdiv64_4\00"
@name.sdiv64_5 = private constant [9 x i8] c"sdiv64_5\00"
@name.sdiv64_6 = private constant [9 x i8] c"sdiv64_6\00"
@name.sdiv64_7 = private constant [9 x i8] c"sdiv64_7\00"
@name.sdiv64_8 = private constant [9 x i8] c"sdiv64_8\00"
@name.sdiv64_10 = private constant [10 x i8] c"sdiv64_10\00"
@name.sdiv64_12 = private constant [10 x i8] c"sdiv64_12\00"
@name.sdiv64_14 = private constant [10 x i8] c"sdiv64_14\00"
@name.sdiv64_24 = private constant [10 x i8] c"sdiv64_24\00"
@name.sdiv64_28 = private constant [10 x i8] c"sdiv64_28\00"
@name.sdiv64_60 = private constant [10 x i8] c"sdiv64_60\00"
@name.sdiv64_100 = private constant [11 x i8] c"sdiv64_100\00"
@name.sdiv64_127 = private constant [11 x i8] c"sdiv64_127\00"
@name.sdiv64_641 = private constant [11 x i8] c"sdiv64_641\00"
@name.sdiv64_1000 = private constant [12 x i8] c"sdiv64_1000\00"
@name.sdiv64_6700417 = private constant [15 x i8] c"sdiv64_6700417\00"
@name.sdiv64_1000000000 = private constant [18 x i8] c"sdiv64_1000000000\00"
@name.sdiv64_1048576 = private constant [15 x i8] c"sdiv64_1048576\00"
@name.sdiv64_2147483647 = private constant [18 x i8] c"sdiv64_2147483647\00"
@name.sdiv64_2305843009213693951 = private constant [27 x i8] c"sdiv64_2305843009213693951\00"
@name.sdiv64_m1 = private constant [10 x i8] c"sdiv64_m1\00"
@name.sdiv64_m2 = private constant [10 x i8] c"sdiv64_m2\00"
@name.sdiv64_m3 = private constant [10 x i8] c"sdiv64_m3\00"
@name.sdiv64_m7 = private constant [10 x i8] c"sdiv64_m7\00"
@name.sdiv64_m8 = private constant [10 x i8] c"sdiv64_m8\00"
@name.sdiv64_m10 = private constant [11 x i8] c"sdiv64_m10\00"
@name.sdiv64_m12 = private constant [11 x i8] c"sdiv64_m12\00"
@name.sdiv64_m1000 = private constant [13 x i8] c"sdiv64_m1000\00"
@name.sdiv64_m1048576 = private constant [16 x i8] c"sdiv64_m1048576\00"
@name.sdiv64_m1000000000 = private constant [19 x i8] c"sdiv64_m1000000000\00"
@name.sdiv64_9223372036854775807 = private constant [27 x i8] c"sdiv64_9223372036854775807\00"
@name.sdiv64_9223372036854775806 = private constant [27 x i8] c"sdiv64_9223372036854775806\00"
@name.sdiv64_m9223372036854775808 = private constant [28 x i8] c"sdiv64_m9223372036854775808\00"
@name.sdiv64_m9223372036854775807 = private constant [28 x i8] c"sdiv64_m9223372036854775807\00"
@name.sdiv64_4611686018427387904 = private constant [27 x i8] c"sdiv64_4611686018427387904\00"
@name.sdiv64_m4611686018427387904 = private constant [28 x i8] c"sdiv64_m4611686018427387904\00"
@name.srem64_1 = private constant [9 x i8] c"srem64_1\00"
@name.srem64_2 = private constant [9 x i8] c"srem64_2\00"
@name.srem64_3 = private constant [9 x i8] c"srem64_3\00"
@name.srem64_4 = private constant [9 x i8] c"srem64_4\00"
@name.srem64_5 = private constant [9 x i8] c"srem64_5\00"
@name.srem64_6 = private constant [9 x i8] c"srem64_6\00"
@name.srem64_7 = private constant [9 x i8] c"srem64_7\00"
@name.srem64_8 = private constant [9 x i8] c"srem64_8\00"
@name.srem64_10 = private constant [10 x i8] c"srem64_10\00"
@name.srem64_12 = private constant [10 x i8] c"srem64_12\00"
@name.srem64_14 = private constant [10 x i8] c"srem64_14\00"
@name.srem64_24 = private constant [10 x i8] c"srem64_24\00"
@name.srem64_28 = private constant [10 x i8] c"srem64_28\00"
@name.srem64_60 = private constant [10 x i8] c"srem64_60\00"
@name.srem64_100 = private constant [11 x i8] c"srem64_100\00"
@name.srem64_127 = private constant [11 x i8] c"srem64_127\00"
@name.srem64_641 = private constant [11 x i8] c"srem64_641\00"
@name.srem64_1000 = private constant [12 x i8] c"srem64_1000\00"
@name.srem64_6700417 = private constant [15 x i8] c"srem64_6700417\00"
@name.srem64_1000000000 = private constant [18 x i8] c"srem64_1000000000\00"
@name.srem64_1048576 = private constant [15 x i8] c"srem64_1048576\00"
@name.srem64_2147483647 = private constant [18 x i8] c"srem64_2147483647\00"
@name.srem64_2305843009213693951 = private constant [27 x i8] c"srem64_2305843009213693951\00"
@name.srem64_m1 = private constant [10 x i8] c"srem64_m1\00"
@name.srem64_m2 = private constant [10 x i8] c"srem64_m2\00"
@name.srem64_m3 = private constant [10 x i8] c"srem64_m3\00"
@name.srem64_m7 = private constant [10 x i8] c"srem64_m7\00"
@name.srem64_m8 = private constant [10 x i8] c"srem64_m8\00"
@name.srem64_m10 = private constant [11 x i8] c"srem64_m10\00"
@name.srem64_m12 = private constant [11 x i8] c"srem64_m12\00"
@name.srem64_m1000 = private constant [13 x i8] c"srem64_m1000\00"
@name.srem64_m1048576 = private constant [16 x i8] c"srem64_m1048576\00"
@name.srem64_m1000000000 = private constant [19 x i8] c"srem64_m1000000000\00"
@name.srem64_9223372036854775807 = private constant [27 x i8] c"srem64_9223372036854775807\00"
@name.srem64_9223372036854775806 = private constant [27 x i8] c"srem64_9223372036854775806\00"
@name.srem64_m9223372036854775808 = private constant [28 x i8] c"srem64_m9223372036854775808\00"
@name.srem64_m9223372036854775807 = private constant [28 x i8] c"srem64_m9223372036854775807\00"
@name.srem64_4611686018427387904 = private constant [27 x i8] c"srem64_4611686018427387904\00"
@name.srem64_m4611686018427387904 = private constant [28 x i8] c"srem64_m4611686018427387904\00"
@name.udivx64_1 = private constant [10 x i8] c"udivx64_1\00"
@name.udivx64_2 = private constant [10 x i8] c"udivx64_2\00"
@name.udivx64_3 = private constant [10 x i8] c"udivx64_3\00"
@name.udivx64_4 = private constant [10 x i8] c"udivx64_4\00"
@name.udivx64_5 = private constant [10 x i8] c"udivx64_5\00"
@name.udivx64_6 = private constant [10 x i8] c"udivx64_6\00"
@name.udivx64_7 = private constant [10 x i8] c"udivx64_7\00"
@name.udivx64_8 = private constant [10 x i8] c"udivx64_8\00"
@name.udivx64_10 = private constant [11 x i8] c"udivx64_10\00"
@name.udivx64_12 = private constant [11 x i8] c"udivx64_12\00"
@name.udivx64_14 = private constant [11 x i8] c"udivx64_14\00"
@name.udivx64_24 = private constant [11 x i8] c"udivx64_24\00"
@name.udivx64_28 = private constant [11 x i8] c"udivx64_28\00"
@name.udivx64_60 = private constant [11 x i8] c"udivx64_60\00"
@name.udivx64_100 = private constant [12 x i8] c"udivx64_100\00"
@name.udivx64_127 = private constant [12 x i8] c"udivx64_127\00"
@name.udivx64_641 = private constant [12 x i8] c"udivx64_641\00"
@name.udivx64_1000 = private constant [13 x i8] c"udivx64_1000\00"
@name.udivx64_6700417 = private constant [16 x i8] c"udivx64_6700417\00"
@name.udivx64_1000000000 = private constant [19 x i8] c"udivx64_1000000000\00"
@name.udivx64_1048576 = private constant [16 x i8] c"udivx64_1048576\00"
@name.udivx64_2147483647 = private constant [19 x i8] c"udivx64_2147483647\00"
@name.udivx64_2305843009213693951 = private constant [28 x i8] c"udivx64_2305843009213693951\00"
@name.udivx64_18446744073709551615 = private constant [29 x i8] c"udivx64_18446744073709551615\00"
@name.udivx64_18446744073709551614 = private constant [29 x i8] c"udivx64_18446744073709551614\00"
@name.udivx64_9223372036854775808 = private constant [28 x i8] c"udivx64_9223372036854775808\00"
@name.udivx64_9223372036854775809 = private constant [28 x i8] c"udivx64_9223372036854775809\00"
@name.udivx64_9223372036854775807 = private constant [28 x i8] c"udivx64_9223372036854775807\00"
@name.udivx64_1000000000000000000 = private constant [28 x i8] c"udivx64_1000000000000000000\00"
@name.udivx64_13835058055282163712 = private constant [29 x i8] c"udivx64_13835058055282163712\00"
@name.sdivx64_1 = private constant [10 x i8] c"sdivx64_1\00"
@name.sdivx64_2 = private constant [10 x i8] c"sdivx64_2\00"
@name.sdivx64_3 = private constant [10 x i8] c"sdivx64_3\00"
@name.sdivx64_4 = private constant [10 x i8] c"sdivx64_4\00"
@name.sdivx64_5 = private constant [10 x i8] c"sdivx64_5\00"
@name.sdivx64_6 = private constant [10 x i8] c"sdivx64_6\00"
@name.sdivx64_7 = private constant [10 x i8] c"sdivx64_7\00"
@name.sdivx64_8 = private constant [10 x i8] c"sdivx64_8\00"
@name.sdivx64_10 = private constant [11 x i8] c"sdivx64_10\00"
@name.sdivx64_12 = private constant [11 x i8] c"sdivx64_12\00"
@name.sdivx64_14 = private constant [11 x i8] c"sdivx64_14\00"
@name.sdivx64_24 = private constant [11 x i8] c"sdivx64_24\00"
@name.sdivx64_28 = private constant [11 x i8] c"sdivx64_28\00"
@name.sdivx64_60 = private constant [11 x i8] c"sdivx64_60\00"
@name.sdivx64_100 = private constant [12 x i8] c"sdivx64_100\00"
@name.sdivx64_127 = private constant [12 x i8] c"sdivx64_127\00"
@name.sdivx64_641 = private constant [12 x i8] c"sdivx64_641\00"
@name.sdivx64_1000 = private constant [13 x i8] c"sdivx64_1000\00"
@name.sdivx64_6700417 = private constant [16 x i8] c"sdivx64_6700417\00"
@name.sdivx64_1000000000 = private constant [19 x i8] c"sdivx64_1000000000\00"
@name.sdivx64_1048576 = private constant [16 x i8] c"sdivx64_1048576\00"
@name.sdivx64_2147483647 = private constant [19 x i8] c"sdivx64_2147483647\00"
@name.sdivx64_2305843009213693951 = private constant [28 x i8] c"sdivx64_2305843009213693951\00"
@name.sdivx64_m1 = private constant [11 x i8] c"sdivx64_m1\00"
@name.sdivx64_m2 = private constant [11 x i8] c"sdivx64_m2\00"
@name.sdivx64_m3 = private constant [11 x i8] c"sdivx64_m3\00"
@name.sdivx64_m7 = private constant [11 x i8] c"sdivx64_m7\00"
@name.sdivx64_m8 = private constant [11 x i8] c"sdivx64_m8\00"
@name.sdivx64_m10 = private constant [12 x i8] c"sdivx64_m10\00"
@name.sdivx64_m12 = private constant [12 x i8] c"sdivx64_m12\00"
@name.sdivx64_m1000 = private constant [14 x i8] c"sdivx64_m1000\00"
@name.sdivx64_m1048576 = private constant [17 x i8] c"sdivx64_m1048576\00"
@name.sdivx64_m1000000000 = private constant [20 x i8] c"sdivx64_m1000000000\00"
@name.sdivx64_9223372036854775807 = private constant [28 x i8] c"sdivx64_9223372036854775807\00"
@name.sdivx64_9223372036854775806 = private constant [28 x i8] c"sdivx64_9223372036854775806\00"
@name.sdivx64_m9223372036854775808 = private constant [29 x i8] c"sdivx64_m9223372036854775808\00"
@name.sdivx64_m9223372036854775807 = private constant [29 x i8] c"sdivx64_m9223372036854775807\00"
@name.sdivx64_4611686018427387904 = private constant [28 x i8] c"sdivx64_4611686018427387904\00"
@name.sdivx64_m4611686018427387904 = private constant [29 x i8] c"sdivx64_m4611686018427387904\00"
@name.udiv64_half_14 = private constant [15 x i8] c"udiv64_half_14\00"
@name.udiv64_half_7 = private constant [14 x i8] c"udiv64_half_7\00"
@name.urem64_mask40_1000000000 = private constant [25 x i8] c"urem64_mask40_1000000000\00"
@name.udiv64_mask40_1000000000 = private constant [25 x i8] c"udiv64_mask40_1000000000\00"
@name.udiv64_zext_7 = private constant [14 x i8] c"udiv64_zext_7\00"
@name.udiv64_zext_641 = private constant [16 x i8] c"udiv64_zext_641\00"
@name.udiv64_shr3_6700417 = private constant [20 x i8] c"udiv64_shr3_6700417\00"
@name.udiv32_half_14 = private constant [15 x i8] c"udiv32_half_14\00"
@name.udiv32_half_7 = private constant [14 x i8] c"udiv32_half_7\00"
@name.urem32_half_28 = private constant [15 x i8] c"urem32_half_28\00"
@name.udiv64_bmi2_7 = private constant [14 x i8] c"udiv64_bmi2_7\00"
@name.udiv64_bmi2_10 = private constant [15 x i8] c"udiv64_bmi2_10\00"
@name.udiv64_bmi2_14 = private constant [15 x i8] c"udiv64_bmi2_14\00"
@name.udiv64_bmi2_28 = private constant [15 x i8] c"udiv64_bmi2_28\00"
@name.udiv64_bmi2_1000000000 = private constant [23 x i8] c"udiv64_bmi2_1000000000\00"
@name.udiv64_bmi2_1000000000000000000 = private constant [32 x i8] c"udiv64_bmi2_1000000000000000000\00"
@name.udiv64_bmi2_18446744073709551614 = private constant [33 x i8] c"udiv64_bmi2_18446744073709551614\00"
@name.urem64_bmi2_7 = private constant [14 x i8] c"urem64_bmi2_7\00"
@name.urem64_bmi2_10 = private constant [15 x i8] c"urem64_bmi2_10\00"
@name.urem64_bmi2_14 = private constant [15 x i8] c"urem64_bmi2_14\00"
@name.urem64_bmi2_28 = private constant [15 x i8] c"urem64_bmi2_28\00"
@name.urem64_bmi2_1000000000 = private constant [23 x i8] c"urem64_bmi2_1000000000\00"
@name.urem64_bmi2_1000000000000000000 = private constant [32 x i8] c"urem64_bmi2_1000000000000000000\00"
@name.urem64_bmi2_18446744073709551614 = private constant [33 x i8] c"urem64_bmi2_18446744073709551614\00"

define void @check8(ptr %f, i8 %d, i32 %exact, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %next ]
  %s = phi i64 [ -3750763034362895579, %entry ], [ %s.next, %next ]
  %v = trunc i32 %i to i8
  switch i32 %exact, label %plain [ i32 1, label %unsigned
                                     i32 2, label %signed ]
unsigned:
  %uq = udiv i8 %v, %d
  %um = mul i8 %uq, %d
  br label %call
signed:
  %smin = icmp eq i8 %v, -128
  %mone = icmp eq i8 %d, -1
  %skip = and i1 %smin, %mone
  br i1 %skip, label %next, label %signed.ok
signed.ok:
  %sq = sdiv i8 %v, %d
  %sm = mul i8 %sq, %d
  br label %call
plain:
  br label %call
call:
  %x = phi i8 [ %um, %unsigned ], [ %sm, %signed.ok ], [ %v, %plain ]
  %r = call i8 %f(i8 %x)
  %rz = zext i8 %r to i64
  %mix = xor i64 %s, %rz
  %s.call = mul i64 %mix, 1099511628211
  br label %next
next:
  %s.next = phi i64 [ %s, %signed ], [ %s.call, %call ]
  %i.next = add i32 %i, 1
  %more = icmp ult i32 %i.next, 256
  br i1 %more, label %loop, label %done
done:
  %p = call i32 (ptr, ...) @printf(ptr @format, ptr %name, i64 %s.next)
  ret void
}

define void @check16(ptr %f, i16 %d, i32 %exact, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %next ]
  %s = phi i64 [ -3750763034362895579, %entry ], [ %s.next, %next ]
  %v = trunc i32 %i to i16
  switch i32 %exact, label %plain [ i32 1, label %unsigned
                                     i32 2, label %signed ]
unsigned:
  %uq = udiv i16 %v, %d
  %um = mul i16 %uq, %d
  br label %call
signed:
  %smin = icmp eq i16 %v, -32768
  %mone = icmp eq i16 %d, -1
  %skip = and i1 %smin, %mone
  br i1 %skip, label %next, label %signed.ok
signed.ok:
  %sq = sdiv i16 %v, %d
  %sm = mul i16 %sq, %d
  br label %call
plain:
  br label %call
call:
  %x = phi i16 [ %um, %unsigned ], [ %sm, %signed.ok ], [ %v, %plain ]
  %r = call i16 %f(i16 %x)
  %rz = zext i16 %r to i64
  %mix = xor i64 %s, %rz
  %s.call = mul i64 %mix, 1099511628211
  br label %next
next:
  %s.next = phi i64 [ %s, %signed ], [ %s.call, %call ]
  %i.next = add i32 %i, 1
  %more = icmp ult i32 %i.next, 65536
  br i1 %more, label %loop, label %done
done:
  %p = call i32 (ptr, ...) @printf(ptr @format, ptr %name, i64 %s.next)
  ret void
}

define i64 @feed32(ptr %f, i32 %v, i32 %d, i32 %exact, i64 %s) {
entry:
  switch i32 %exact, label %plain [ i32 1, label %unsigned
                                     i32 2, label %signed ]
unsigned:
  %uq = udiv i32 %v, %d
  %um = mul i32 %uq, %d
  br label %call
signed:
  %smin = icmp eq i32 %v, -2147483648
  %mone = icmp eq i32 %d, -1
  %skip = and i1 %smin, %mone
  br i1 %skip, label %done, label %signed.ok
signed.ok:
  %sq = sdiv i32 %v, %d
  %sm = mul i32 %sq, %d
  br label %call
plain:
  %psmin = icmp eq i32 %v, -2147483648
  %pmone = icmp eq i32 %d, -1
  %pskip = and i1 %psmin, %pmone
  br i1 %pskip, label %done, label %call
call:
  %x = phi i32 [ %um, %unsigned ], [ %sm, %signed.ok ], [ %v, %plain ]
  %r = call i32 %f(i32 %x)
  %rz = zext i32 %r to i64
  %mix = xor i64 %s, %rz
  %s.call = mul i64 %mix, 1099511628211
  br label %done
done:
  %s.next = phi i64 [ %s, %signed ], [ %s, %plain ], [ %s.call, %call ]
  ret i64 %s.next
}

define void @check32(ptr %f, i32 %d, i32 %exact, i32 %signed, ptr %name) {
entry:
  br label %edges
edges:
  %e = phi i32 [ 0, %entry ], [ %e.next, %edges ]
  %s0 = phi i64 [ -3750763034362895579, %entry ], [ %s1, %edges ]
  %slot = getelementptr i64, ptr @edges, i32 %e
  %ev = load i64, ptr %slot
  %evt = trunc i64 %ev to i32
  %s1 = call i64 @feed32(ptr %f, i32 %evt, i32 %d, i32 %exact, i64 %s0)
  %e.next = add i32 %e, 1
  %e.more = icmp ult i32 %e.next, 394
  br i1 %e.more, label %edges, label %multiples.entry
multiples.entry:
  ; q * d + r around the largest quotients, unsigned or signed.
  %is.signed = icmp ne i32 %signed, 0
  %uqmax = udiv i32 -1, %d
  %d.mone = icmp eq i32 %d, -1
  %sd = select i1 %d.mone, i32 1, i32 %d
  %sqmax = sdiv i32 2147483647, %sd
  %qmax = select i1 %is.signed, i32 %sqmax, i32 %uqmax
  br label %multiples
multiples:
  %m = phi i32 [ 0, %multiples.entry ], [ %m.next, %multiples ]
  %s2 = phi i64 [ %s1, %multiples.entry ], [ %s3, %multiples ]
  ; q = qmax - (m >> 2), or its negation for m odd; r from {0, 1, -1, d - 1}
  %mq = lshr i32 %m, 3
  %mqw = add i32 %mq, 0
  %q.top = sub i32 %qmax, %mqw
  %m.neg = and i32 %m, 4
  %neg = icmp ne i32 %m.neg, 0
  %q.negated = sub i32 0, %q.top
  %q.low = select i1 %neg, i32 %mqw, i32 %q.top
  %q = select i1 %is.signed, i32 %q.negated, i32 %q.low
  %q.pick = select i1 %neg, i32 %q, i32 %q.top
  %base = mul i32 %q.pick, %d
  %rsel = and i32 %m, 3
  %r.one = icmp eq i32 %rsel, 1
  %r.mone = icmp eq i32 %rsel, 2
  %r.dm1 = icmp eq i32 %rsel, 3
  %dm1 = sub i32 %d, 1
  %r1 = select i1 %r.one, i32 1, i32 0
  %r2 = select i1 %r.mone, i32 -1, i32 %r1
  %r = select i1 %r.dm1, i32 %dm1, i32 %r2
  %mv = add i32 %base, %r
  %s3 = call i64 @feed32(ptr %f, i32 %mv, i32 %d, i32 %exact, i64 %s2)
  %m.next = add i32 %m, 1
  %m.more = icmp ult i32 %m.next, 128
  br i1 %m.more, label %multiples, label %random
random:
  %j = phi i32 [ 0, %multiples ], [ %j.next, %random ]
  %s4 = phi i64 [ %s3, %multiples ], [ %s5, %random ]
  %state = phi i64 [ 88172645463325252, %multiples ], [ %state3, %random ]
  %x1 = shl i64 %state, 13
  %state1 = xor i64 %state, %x1
  %x2 = lshr i64 %state1, 7
  %state2 = xor i64 %state1, %x2
  %x3 = shl i64 %state2, 17
  %state3 = xor i64 %state2, %x3
  ; Every magnitude: shift right by j modulo the width.
  %jw = and i32 %j, 31
  %jz = zext i32 %jw to i64
  %shifted = lshr i64 %state3, %jz
  %rv = trunc i64 %shifted to i32
  %s5 = call i64 @feed32(ptr %f, i32 %rv, i32 %d, i32 %exact, i64 %s4)
  %j.next = add i32 %j, 1
  %j.more = icmp ult i32 %j.next, 20000
  br i1 %j.more, label %random, label %done
done:
  %p = call i32 (ptr, ...) @printf(ptr @format, ptr %name, i64 %s5)
  ret void
}

define i64 @feed64(ptr %f, i64 %v, i64 %d, i32 %exact, i64 %s) {
entry:
  switch i32 %exact, label %plain [ i32 1, label %unsigned
                                     i32 2, label %signed ]
unsigned:
  %uq = udiv i64 %v, %d
  %um = mul i64 %uq, %d
  br label %call
signed:
  %smin = icmp eq i64 %v, -9223372036854775808
  %mone = icmp eq i64 %d, -1
  %skip = and i1 %smin, %mone
  br i1 %skip, label %done, label %signed.ok
signed.ok:
  %sq = sdiv i64 %v, %d
  %sm = mul i64 %sq, %d
  br label %call
plain:
  %psmin = icmp eq i64 %v, -9223372036854775808
  %pmone = icmp eq i64 %d, -1
  %pskip = and i1 %psmin, %pmone
  br i1 %pskip, label %done, label %call
call:
  %x = phi i64 [ %um, %unsigned ], [ %sm, %signed.ok ], [ %v, %plain ]
  %r = call i64 %f(i64 %x)
  %rz = add i64 %r, 0
  %mix = xor i64 %s, %rz
  %s.call = mul i64 %mix, 1099511628211
  br label %done
done:
  %s.next = phi i64 [ %s, %signed ], [ %s, %plain ], [ %s.call, %call ]
  ret i64 %s.next
}

define void @check64(ptr %f, i64 %d, i32 %exact, i32 %signed, ptr %name) {
entry:
  br label %edges
edges:
  %e = phi i32 [ 0, %entry ], [ %e.next, %edges ]
  %s0 = phi i64 [ -3750763034362895579, %entry ], [ %s1, %edges ]
  %slot = getelementptr i64, ptr @edges, i32 %e
  %ev = load i64, ptr %slot
  %evt = add i64 %ev, 0
  %s1 = call i64 @feed64(ptr %f, i64 %evt, i64 %d, i32 %exact, i64 %s0)
  %e.next = add i32 %e, 1
  %e.more = icmp ult i32 %e.next, 394
  br i1 %e.more, label %edges, label %multiples.entry
multiples.entry:
  ; q * d + r around the largest quotients, unsigned or signed.
  %is.signed = icmp ne i32 %signed, 0
  %uqmax = udiv i64 -1, %d
  %d.mone = icmp eq i64 %d, -1
  %sd = select i1 %d.mone, i64 1, i64 %d
  %sqmax = sdiv i64 9223372036854775807, %sd
  %qmax = select i1 %is.signed, i64 %sqmax, i64 %uqmax
  br label %multiples
multiples:
  %m = phi i32 [ 0, %multiples.entry ], [ %m.next, %multiples ]
  %s2 = phi i64 [ %s1, %multiples.entry ], [ %s3, %multiples ]
  ; q = qmax - (m >> 2), or its negation for m odd; r from {0, 1, -1, d - 1}
  %mq = lshr i32 %m, 3
  %mqw = zext i32 %mq to i64
  %q.top = sub i64 %qmax, %mqw
  %m.neg = and i32 %m, 4
  %neg = icmp ne i32 %m.neg, 0
  %q.negated = sub i64 0, %q.top
  %q.low = select i1 %neg, i64 %mqw, i64 %q.top
  %q = select i1 %is.signed, i64 %q.negated, i64 %q.low
  %q.pick = select i1 %neg, i64 %q, i64 %q.top
  %base = mul i64 %q.pick, %d
  %rsel = and i32 %m, 3
  %r.one = icmp eq i32 %rsel, 1
  %r.mone = icmp eq i32 %rsel, 2
  %r.dm1 = icmp eq i32 %rsel, 3
  %dm1 = sub i64 %d, 1
  %r1 = select i1 %r.one, i64 1, i64 0
  %r2 = select i1 %r.mone, i64 -1, i64 %r1
  %r = select i1 %r.dm1, i64 %dm1, i64 %r2
  %mv = add i64 %base, %r
  %s3 = call i64 @feed64(ptr %f, i64 %mv, i64 %d, i32 %exact, i64 %s2)
  %m.next = add i32 %m, 1
  %m.more = icmp ult i32 %m.next, 128
  br i1 %m.more, label %multiples, label %random
random:
  %j = phi i32 [ 0, %multiples ], [ %j.next, %random ]
  %s4 = phi i64 [ %s3, %multiples ], [ %s5, %random ]
  %state = phi i64 [ 88172645463325252, %multiples ], [ %state3, %random ]
  %x1 = shl i64 %state, 13
  %state1 = xor i64 %state, %x1
  %x2 = lshr i64 %state1, 7
  %state2 = xor i64 %state1, %x2
  %x3 = shl i64 %state2, 17
  %state3 = xor i64 %state2, %x3
  ; Every magnitude: shift right by j modulo the width.
  %jw = and i32 %j, 63
  %jz = zext i32 %jw to i64
  %shifted = lshr i64 %state3, %jz
  %rv = add i64 %shifted, 0
  %s5 = call i64 @feed64(ptr %f, i64 %rv, i64 %d, i32 %exact, i64 %s4)
  %j.next = add i32 %j, 1
  %j.more = icmp ult i32 %j.next, 20000
  br i1 %j.more, label %random, label %done
done:
  %p = call i32 (ptr, ...) @printf(ptr @format, ptr %name, i64 %s5)
  ret void
}

@edges = private constant [394 x i64] [i64 0, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8, i64 9, i64 10, i64 11, i64 12, i64 13, i64 14, i64 15, i64 16, i64 17, i64 31, i64 32, i64 33, i64 63, i64 64, i64 65, i64 127, i64 128, i64 129, i64 255, i64 256, i64 257, i64 511, i64 512, i64 513, i64 1023, i64 1024, i64 1025, i64 2047, i64 2048, i64 2049, i64 4095, i64 4096, i64 4097, i64 8191, i64 8192, i64 8193, i64 16383, i64 16384, i64 16385, i64 32767, i64 32768, i64 32769, i64 65535, i64 65536, i64 65537, i64 131071, i64 131072, i64 131073, i64 262143, i64 262144, i64 262145, i64 524287, i64 524288, i64 524289, i64 1048575, i64 1048576, i64 1048577, i64 2097151, i64 2097152, i64 2097153, i64 4194303, i64 4194304, i64 4194305, i64 8388607, i64 8388608, i64 8388609, i64 16777215, i64 16777216, i64 16777217, i64 33554431, i64 33554432, i64 33554433, i64 67108863, i64 67108864, i64 67108865, i64 134217727, i64 134217728, i64 134217729, i64 268435455, i64 268435456, i64 268435457, i64 536870911, i64 536870912, i64 536870913, i64 999999999, i64 1000000000, i64 1000000001, i64 1073741823, i64 1073741824, i64 1073741825, i64 2147483647, i64 2147483648, i64 2147483649, i64 4294901760, i64 4294967295, i64 4294967296, i64 4294967297, i64 8589934591, i64 8589934592, i64 8589934593, i64 17179869183, i64 17179869184, i64 17179869185, i64 34359738367, i64 34359738368, i64 34359738369, i64 68719476735, i64 68719476736, i64 68719476737, i64 137438953471, i64 137438953472, i64 137438953473, i64 274877906943, i64 274877906944, i64 274877906945, i64 549755813887, i64 549755813888, i64 549755813889, i64 1099511627775, i64 1099511627776, i64 1099511627777, i64 2199023255551, i64 2199023255552, i64 2199023255553, i64 4398046511103, i64 4398046511104, i64 4398046511105, i64 8796093022207, i64 8796093022208, i64 8796093022209, i64 17592186044415, i64 17592186044416, i64 17592186044417, i64 35184372088831, i64 35184372088832, i64 35184372088833, i64 70368744177663, i64 70368744177664, i64 70368744177665, i64 140737488355327, i64 140737488355328, i64 140737488355329, i64 281474976710655, i64 281474976710656, i64 281474976710657, i64 562949953421311, i64 562949953421312, i64 562949953421313, i64 1125899906842623, i64 1125899906842624, i64 1125899906842625, i64 2251799813685247, i64 2251799813685248, i64 2251799813685249, i64 4503599627370495, i64 4503599627370496, i64 4503599627370497, i64 9007199254740991, i64 9007199254740992, i64 9007199254740993, i64 18014398509481983, i64 18014398509481984, i64 18014398509481985, i64 36028797018963967, i64 36028797018963968, i64 36028797018963969, i64 72057594037927935, i64 72057594037927936, i64 72057594037927937, i64 144115188075855871, i64 144115188075855872, i64 144115188075855873, i64 288230376151711743, i64 288230376151711744, i64 288230376151711745, i64 576460752303423487, i64 576460752303423488, i64 576460752303423489, i64 999999999999999999, i64 1000000000000000000, i64 1152921504606846975, i64 1152921504606846976, i64 1152921504606846977, i64 2305843009213693951, i64 2305843009213693952, i64 2305843009213693953, i64 4611686018427387903, i64 4611686018427387904, i64 4611686018427387905, i64 6148914691236517205, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -6148914691236517206, i64 -4611686018427387905, i64 -4611686018427387904, i64 -4611686018427387903, i64 -2305843009213693953, i64 -2305843009213693952, i64 -2305843009213693951, i64 -1152921504606846977, i64 -1152921504606846976, i64 -1152921504606846975, i64 -576460752303423489, i64 -576460752303423488, i64 -576460752303423487, i64 -288230376151711745, i64 -288230376151711744, i64 -288230376151711743, i64 -144115188075855873, i64 -144115188075855872, i64 -144115188075855871, i64 -72057594037927937, i64 -72057594037927936, i64 -72057594037927935, i64 -36028797018963969, i64 -36028797018963968, i64 -36028797018963967, i64 -18014398509481985, i64 -18014398509481984, i64 -18014398509481983, i64 -9007199254740993, i64 -9007199254740992, i64 -9007199254740991, i64 -4503599627370497, i64 -4503599627370496, i64 -4503599627370495, i64 -2251799813685249, i64 -2251799813685248, i64 -2251799813685247, i64 -1125899906842625, i64 -1125899906842624, i64 -1125899906842623, i64 -562949953421313, i64 -562949953421312, i64 -562949953421311, i64 -281474976710657, i64 -281474976710656, i64 -281474976710655, i64 -140737488355329, i64 -140737488355328, i64 -140737488355327, i64 -70368744177665, i64 -70368744177664, i64 -70368744177663, i64 -35184372088833, i64 -35184372088832, i64 -35184372088831, i64 -17592186044417, i64 -17592186044416, i64 -17592186044415, i64 -8796093022209, i64 -8796093022208, i64 -8796093022207, i64 -4398046511105, i64 -4398046511104, i64 -4398046511103, i64 -2199023255553, i64 -2199023255552, i64 -2199023255551, i64 -1099511627777, i64 -1099511627776, i64 -1099511627775, i64 -549755813889, i64 -549755813888, i64 -549755813887, i64 -274877906945, i64 -274877906944, i64 -274877906943, i64 -137438953473, i64 -137438953472, i64 -137438953471, i64 -68719476737, i64 -68719476736, i64 -68719476735, i64 -34359738369, i64 -34359738368, i64 -34359738367, i64 -17179869185, i64 -17179869184, i64 -17179869183, i64 -8589934593, i64 -8589934592, i64 -8589934591, i64 -4294967297, i64 -4294967296, i64 -4294967295, i64 -2147483649, i64 -2147483648, i64 -2147483647, i64 -1073741825, i64 -1073741824, i64 -1073741823, i64 -536870913, i64 -536870912, i64 -536870911, i64 -268435457, i64 -268435456, i64 -268435455, i64 -134217729, i64 -134217728, i64 -134217727, i64 -67108865, i64 -67108864, i64 -67108863, i64 -33554433, i64 -33554432, i64 -33554431, i64 -16777217, i64 -16777216, i64 -16777215, i64 -8388609, i64 -8388608, i64 -8388607, i64 -4194305, i64 -4194304, i64 -4194303, i64 -2097153, i64 -2097152, i64 -2097151, i64 -1048577, i64 -1048576, i64 -1048575, i64 -524289, i64 -524288, i64 -524287, i64 -262145, i64 -262144, i64 -262143, i64 -131073, i64 -131072, i64 -131071, i64 -65537, i64 -65536, i64 -65535, i64 -32769, i64 -32768, i64 -32767, i64 -16385, i64 -16384, i64 -16383, i64 -8193, i64 -8192, i64 -8191, i64 -4097, i64 -4096, i64 -4095, i64 -2049, i64 -2048, i64 -2047, i64 -1025, i64 -1024, i64 -1023, i64 -513, i64 -512, i64 -511, i64 -257, i64 -256, i64 -255, i64 -129, i64 -128, i64 -127, i64 -65, i64 -64, i64 -63, i64 -33, i64 -32, i64 -31, i64 -17, i64 -16, i64 -15, i64 -14, i64 -13, i64 -12, i64 -11, i64 -10, i64 -9, i64 -8, i64 -7, i64 -6, i64 -5, i64 -4, i64 -3, i64 -2, i64 -1]

define i32 @main() {
entry:
  call void @check8(ptr @udiv8_1, i8 1, i32 0, ptr @name.udiv8_1)
  call void @check8(ptr @udiv8_2, i8 2, i32 0, ptr @name.udiv8_2)
  call void @check8(ptr @udiv8_3, i8 3, i32 0, ptr @name.udiv8_3)
  call void @check8(ptr @udiv8_4, i8 4, i32 0, ptr @name.udiv8_4)
  call void @check8(ptr @udiv8_5, i8 5, i32 0, ptr @name.udiv8_5)
  call void @check8(ptr @udiv8_6, i8 6, i32 0, ptr @name.udiv8_6)
  call void @check8(ptr @udiv8_7, i8 7, i32 0, ptr @name.udiv8_7)
  call void @check8(ptr @udiv8_8, i8 8, i32 0, ptr @name.udiv8_8)
  call void @check8(ptr @udiv8_10, i8 10, i32 0, ptr @name.udiv8_10)
  call void @check8(ptr @udiv8_12, i8 12, i32 0, ptr @name.udiv8_12)
  call void @check8(ptr @udiv8_14, i8 14, i32 0, ptr @name.udiv8_14)
  call void @check8(ptr @udiv8_24, i8 24, i32 0, ptr @name.udiv8_24)
  call void @check8(ptr @udiv8_28, i8 28, i32 0, ptr @name.udiv8_28)
  call void @check8(ptr @udiv8_60, i8 60, i32 0, ptr @name.udiv8_60)
  call void @check8(ptr @udiv8_100, i8 100, i32 0, ptr @name.udiv8_100)
  call void @check8(ptr @udiv8_127, i8 127, i32 0, ptr @name.udiv8_127)
  call void @check8(ptr @udiv8_255, i8 255, i32 0, ptr @name.udiv8_255)
  call void @check8(ptr @udiv8_254, i8 254, i32 0, ptr @name.udiv8_254)
  call void @check8(ptr @udiv8_128, i8 128, i32 0, ptr @name.udiv8_128)
  call void @check8(ptr @udiv8_129, i8 129, i32 0, ptr @name.udiv8_129)
  call void @check8(ptr @udiv8_192, i8 192, i32 0, ptr @name.udiv8_192)
  call void @check8(ptr @urem8_1, i8 1, i32 0, ptr @name.urem8_1)
  call void @check8(ptr @urem8_2, i8 2, i32 0, ptr @name.urem8_2)
  call void @check8(ptr @urem8_3, i8 3, i32 0, ptr @name.urem8_3)
  call void @check8(ptr @urem8_4, i8 4, i32 0, ptr @name.urem8_4)
  call void @check8(ptr @urem8_5, i8 5, i32 0, ptr @name.urem8_5)
  call void @check8(ptr @urem8_6, i8 6, i32 0, ptr @name.urem8_6)
  call void @check8(ptr @urem8_7, i8 7, i32 0, ptr @name.urem8_7)
  call void @check8(ptr @urem8_8, i8 8, i32 0, ptr @name.urem8_8)
  call void @check8(ptr @urem8_10, i8 10, i32 0, ptr @name.urem8_10)
  call void @check8(ptr @urem8_12, i8 12, i32 0, ptr @name.urem8_12)
  call void @check8(ptr @urem8_14, i8 14, i32 0, ptr @name.urem8_14)
  call void @check8(ptr @urem8_24, i8 24, i32 0, ptr @name.urem8_24)
  call void @check8(ptr @urem8_28, i8 28, i32 0, ptr @name.urem8_28)
  call void @check8(ptr @urem8_60, i8 60, i32 0, ptr @name.urem8_60)
  call void @check8(ptr @urem8_100, i8 100, i32 0, ptr @name.urem8_100)
  call void @check8(ptr @urem8_127, i8 127, i32 0, ptr @name.urem8_127)
  call void @check8(ptr @urem8_255, i8 255, i32 0, ptr @name.urem8_255)
  call void @check8(ptr @urem8_254, i8 254, i32 0, ptr @name.urem8_254)
  call void @check8(ptr @urem8_128, i8 128, i32 0, ptr @name.urem8_128)
  call void @check8(ptr @urem8_129, i8 129, i32 0, ptr @name.urem8_129)
  call void @check8(ptr @urem8_192, i8 192, i32 0, ptr @name.urem8_192)
  call void @check8(ptr @sdiv8_1, i8 1, i32 0, ptr @name.sdiv8_1)
  call void @check8(ptr @sdiv8_2, i8 2, i32 0, ptr @name.sdiv8_2)
  call void @check8(ptr @sdiv8_3, i8 3, i32 0, ptr @name.sdiv8_3)
  call void @check8(ptr @sdiv8_4, i8 4, i32 0, ptr @name.sdiv8_4)
  call void @check8(ptr @sdiv8_5, i8 5, i32 0, ptr @name.sdiv8_5)
  call void @check8(ptr @sdiv8_6, i8 6, i32 0, ptr @name.sdiv8_6)
  call void @check8(ptr @sdiv8_7, i8 7, i32 0, ptr @name.sdiv8_7)
  call void @check8(ptr @sdiv8_8, i8 8, i32 0, ptr @name.sdiv8_8)
  call void @check8(ptr @sdiv8_10, i8 10, i32 0, ptr @name.sdiv8_10)
  call void @check8(ptr @sdiv8_12, i8 12, i32 0, ptr @name.sdiv8_12)
  call void @check8(ptr @sdiv8_14, i8 14, i32 0, ptr @name.sdiv8_14)
  call void @check8(ptr @sdiv8_24, i8 24, i32 0, ptr @name.sdiv8_24)
  call void @check8(ptr @sdiv8_28, i8 28, i32 0, ptr @name.sdiv8_28)
  call void @check8(ptr @sdiv8_60, i8 60, i32 0, ptr @name.sdiv8_60)
  call void @check8(ptr @sdiv8_100, i8 100, i32 0, ptr @name.sdiv8_100)
  call void @check8(ptr @sdiv8_127, i8 127, i32 0, ptr @name.sdiv8_127)
  call void @check8(ptr @sdiv8_m1, i8 -1, i32 0, ptr @name.sdiv8_m1)
  call void @check8(ptr @sdiv8_m2, i8 -2, i32 0, ptr @name.sdiv8_m2)
  call void @check8(ptr @sdiv8_m3, i8 -3, i32 0, ptr @name.sdiv8_m3)
  call void @check8(ptr @sdiv8_m7, i8 -7, i32 0, ptr @name.sdiv8_m7)
  call void @check8(ptr @sdiv8_m8, i8 -8, i32 0, ptr @name.sdiv8_m8)
  call void @check8(ptr @sdiv8_m10, i8 -10, i32 0, ptr @name.sdiv8_m10)
  call void @check8(ptr @sdiv8_m12, i8 -12, i32 0, ptr @name.sdiv8_m12)
  call void @check8(ptr @sdiv8_126, i8 126, i32 0, ptr @name.sdiv8_126)
  call void @check8(ptr @sdiv8_m128, i8 -128, i32 0, ptr @name.sdiv8_m128)
  call void @check8(ptr @sdiv8_m127, i8 -127, i32 0, ptr @name.sdiv8_m127)
  call void @check8(ptr @sdiv8_64, i8 64, i32 0, ptr @name.sdiv8_64)
  call void @check8(ptr @sdiv8_m64, i8 -64, i32 0, ptr @name.sdiv8_m64)
  call void @check8(ptr @srem8_1, i8 1, i32 0, ptr @name.srem8_1)
  call void @check8(ptr @srem8_2, i8 2, i32 0, ptr @name.srem8_2)
  call void @check8(ptr @srem8_3, i8 3, i32 0, ptr @name.srem8_3)
  call void @check8(ptr @srem8_4, i8 4, i32 0, ptr @name.srem8_4)
  call void @check8(ptr @srem8_5, i8 5, i32 0, ptr @name.srem8_5)
  call void @check8(ptr @srem8_6, i8 6, i32 0, ptr @name.srem8_6)
  call void @check8(ptr @srem8_7, i8 7, i32 0, ptr @name.srem8_7)
  call void @check8(ptr @srem8_8, i8 8, i32 0, ptr @name.srem8_8)
  call void @check8(ptr @srem8_10, i8 10, i32 0, ptr @name.srem8_10)
  call void @check8(ptr @srem8_12, i8 12, i32 0, ptr @name.srem8_12)
  call void @check8(ptr @srem8_14, i8 14, i32 0, ptr @name.srem8_14)
  call void @check8(ptr @srem8_24, i8 24, i32 0, ptr @name.srem8_24)
  call void @check8(ptr @srem8_28, i8 28, i32 0, ptr @name.srem8_28)
  call void @check8(ptr @srem8_60, i8 60, i32 0, ptr @name.srem8_60)
  call void @check8(ptr @srem8_100, i8 100, i32 0, ptr @name.srem8_100)
  call void @check8(ptr @srem8_127, i8 127, i32 0, ptr @name.srem8_127)
  call void @check8(ptr @srem8_m1, i8 -1, i32 0, ptr @name.srem8_m1)
  call void @check8(ptr @srem8_m2, i8 -2, i32 0, ptr @name.srem8_m2)
  call void @check8(ptr @srem8_m3, i8 -3, i32 0, ptr @name.srem8_m3)
  call void @check8(ptr @srem8_m7, i8 -7, i32 0, ptr @name.srem8_m7)
  call void @check8(ptr @srem8_m8, i8 -8, i32 0, ptr @name.srem8_m8)
  call void @check8(ptr @srem8_m10, i8 -10, i32 0, ptr @name.srem8_m10)
  call void @check8(ptr @srem8_m12, i8 -12, i32 0, ptr @name.srem8_m12)
  call void @check8(ptr @srem8_126, i8 126, i32 0, ptr @name.srem8_126)
  call void @check8(ptr @srem8_m128, i8 -128, i32 0, ptr @name.srem8_m128)
  call void @check8(ptr @srem8_m127, i8 -127, i32 0, ptr @name.srem8_m127)
  call void @check8(ptr @srem8_64, i8 64, i32 0, ptr @name.srem8_64)
  call void @check8(ptr @srem8_m64, i8 -64, i32 0, ptr @name.srem8_m64)
  call void @check8(ptr @udivx8_1, i8 1, i32 1, ptr @name.udivx8_1)
  call void @check8(ptr @udivx8_2, i8 2, i32 1, ptr @name.udivx8_2)
  call void @check8(ptr @udivx8_3, i8 3, i32 1, ptr @name.udivx8_3)
  call void @check8(ptr @udivx8_4, i8 4, i32 1, ptr @name.udivx8_4)
  call void @check8(ptr @udivx8_5, i8 5, i32 1, ptr @name.udivx8_5)
  call void @check8(ptr @udivx8_6, i8 6, i32 1, ptr @name.udivx8_6)
  call void @check8(ptr @udivx8_7, i8 7, i32 1, ptr @name.udivx8_7)
  call void @check8(ptr @udivx8_8, i8 8, i32 1, ptr @name.udivx8_8)
  call void @check8(ptr @udivx8_10, i8 10, i32 1, ptr @name.udivx8_10)
  call void @check8(ptr @udivx8_12, i8 12, i32 1, ptr @name.udivx8_12)
  call void @check8(ptr @udivx8_14, i8 14, i32 1, ptr @name.udivx8_14)
  call void @check8(ptr @udivx8_24, i8 24, i32 1, ptr @name.udivx8_24)
  call void @check8(ptr @udivx8_28, i8 28, i32 1, ptr @name.udivx8_28)
  call void @check8(ptr @udivx8_60, i8 60, i32 1, ptr @name.udivx8_60)
  call void @check8(ptr @udivx8_100, i8 100, i32 1, ptr @name.udivx8_100)
  call void @check8(ptr @udivx8_127, i8 127, i32 1, ptr @name.udivx8_127)
  call void @check8(ptr @udivx8_255, i8 255, i32 1, ptr @name.udivx8_255)
  call void @check8(ptr @udivx8_254, i8 254, i32 1, ptr @name.udivx8_254)
  call void @check8(ptr @udivx8_128, i8 128, i32 1, ptr @name.udivx8_128)
  call void @check8(ptr @udivx8_129, i8 129, i32 1, ptr @name.udivx8_129)
  call void @check8(ptr @udivx8_192, i8 192, i32 1, ptr @name.udivx8_192)
  call void @check8(ptr @sdivx8_1, i8 1, i32 2, ptr @name.sdivx8_1)
  call void @check8(ptr @sdivx8_2, i8 2, i32 2, ptr @name.sdivx8_2)
  call void @check8(ptr @sdivx8_3, i8 3, i32 2, ptr @name.sdivx8_3)
  call void @check8(ptr @sdivx8_4, i8 4, i32 2, ptr @name.sdivx8_4)
  call void @check8(ptr @sdivx8_5, i8 5, i32 2, ptr @name.sdivx8_5)
  call void @check8(ptr @sdivx8_6, i8 6, i32 2, ptr @name.sdivx8_6)
  call void @check8(ptr @sdivx8_7, i8 7, i32 2, ptr @name.sdivx8_7)
  call void @check8(ptr @sdivx8_8, i8 8, i32 2, ptr @name.sdivx8_8)
  call void @check8(ptr @sdivx8_10, i8 10, i32 2, ptr @name.sdivx8_10)
  call void @check8(ptr @sdivx8_12, i8 12, i32 2, ptr @name.sdivx8_12)
  call void @check8(ptr @sdivx8_14, i8 14, i32 2, ptr @name.sdivx8_14)
  call void @check8(ptr @sdivx8_24, i8 24, i32 2, ptr @name.sdivx8_24)
  call void @check8(ptr @sdivx8_28, i8 28, i32 2, ptr @name.sdivx8_28)
  call void @check8(ptr @sdivx8_60, i8 60, i32 2, ptr @name.sdivx8_60)
  call void @check8(ptr @sdivx8_100, i8 100, i32 2, ptr @name.sdivx8_100)
  call void @check8(ptr @sdivx8_127, i8 127, i32 2, ptr @name.sdivx8_127)
  call void @check8(ptr @sdivx8_m1, i8 -1, i32 2, ptr @name.sdivx8_m1)
  call void @check8(ptr @sdivx8_m2, i8 -2, i32 2, ptr @name.sdivx8_m2)
  call void @check8(ptr @sdivx8_m3, i8 -3, i32 2, ptr @name.sdivx8_m3)
  call void @check8(ptr @sdivx8_m7, i8 -7, i32 2, ptr @name.sdivx8_m7)
  call void @check8(ptr @sdivx8_m8, i8 -8, i32 2, ptr @name.sdivx8_m8)
  call void @check8(ptr @sdivx8_m10, i8 -10, i32 2, ptr @name.sdivx8_m10)
  call void @check8(ptr @sdivx8_m12, i8 -12, i32 2, ptr @name.sdivx8_m12)
  call void @check8(ptr @sdivx8_126, i8 126, i32 2, ptr @name.sdivx8_126)
  call void @check8(ptr @sdivx8_m128, i8 -128, i32 2, ptr @name.sdivx8_m128)
  call void @check8(ptr @sdivx8_m127, i8 -127, i32 2, ptr @name.sdivx8_m127)
  call void @check8(ptr @sdivx8_64, i8 64, i32 2, ptr @name.sdivx8_64)
  call void @check8(ptr @sdivx8_m64, i8 -64, i32 2, ptr @name.sdivx8_m64)
  call void @check16(ptr @udiv16_1, i16 1, i32 0, ptr @name.udiv16_1)
  call void @check16(ptr @udiv16_2, i16 2, i32 0, ptr @name.udiv16_2)
  call void @check16(ptr @udiv16_3, i16 3, i32 0, ptr @name.udiv16_3)
  call void @check16(ptr @udiv16_4, i16 4, i32 0, ptr @name.udiv16_4)
  call void @check16(ptr @udiv16_5, i16 5, i32 0, ptr @name.udiv16_5)
  call void @check16(ptr @udiv16_6, i16 6, i32 0, ptr @name.udiv16_6)
  call void @check16(ptr @udiv16_7, i16 7, i32 0, ptr @name.udiv16_7)
  call void @check16(ptr @udiv16_8, i16 8, i32 0, ptr @name.udiv16_8)
  call void @check16(ptr @udiv16_10, i16 10, i32 0, ptr @name.udiv16_10)
  call void @check16(ptr @udiv16_12, i16 12, i32 0, ptr @name.udiv16_12)
  call void @check16(ptr @udiv16_14, i16 14, i32 0, ptr @name.udiv16_14)
  call void @check16(ptr @udiv16_24, i16 24, i32 0, ptr @name.udiv16_24)
  call void @check16(ptr @udiv16_28, i16 28, i32 0, ptr @name.udiv16_28)
  call void @check16(ptr @udiv16_60, i16 60, i32 0, ptr @name.udiv16_60)
  call void @check16(ptr @udiv16_100, i16 100, i32 0, ptr @name.udiv16_100)
  call void @check16(ptr @udiv16_127, i16 127, i32 0, ptr @name.udiv16_127)
  call void @check16(ptr @udiv16_641, i16 641, i32 0, ptr @name.udiv16_641)
  call void @check16(ptr @udiv16_1000, i16 1000, i32 0, ptr @name.udiv16_1000)
  call void @check16(ptr @udiv16_65535, i16 65535, i32 0, ptr @name.udiv16_65535)
  call void @check16(ptr @udiv16_65534, i16 65534, i32 0, ptr @name.udiv16_65534)
  call void @check16(ptr @udiv16_32768, i16 32768, i32 0, ptr @name.udiv16_32768)
  call void @check16(ptr @udiv16_32769, i16 32769, i32 0, ptr @name.udiv16_32769)
  call void @check16(ptr @udiv16_32767, i16 32767, i32 0, ptr @name.udiv16_32767)
  call void @check16(ptr @udiv16_49152, i16 49152, i32 0, ptr @name.udiv16_49152)
  call void @check16(ptr @urem16_1, i16 1, i32 0, ptr @name.urem16_1)
  call void @check16(ptr @urem16_2, i16 2, i32 0, ptr @name.urem16_2)
  call void @check16(ptr @urem16_3, i16 3, i32 0, ptr @name.urem16_3)
  call void @check16(ptr @urem16_4, i16 4, i32 0, ptr @name.urem16_4)
  call void @check16(ptr @urem16_5, i16 5, i32 0, ptr @name.urem16_5)
  call void @check16(ptr @urem16_6, i16 6, i32 0, ptr @name.urem16_6)
  call void @check16(ptr @urem16_7, i16 7, i32 0, ptr @name.urem16_7)
  call void @check16(ptr @urem16_8, i16 8, i32 0, ptr @name.urem16_8)
  call void @check16(ptr @urem16_10, i16 10, i32 0, ptr @name.urem16_10)
  call void @check16(ptr @urem16_12, i16 12, i32 0, ptr @name.urem16_12)
  call void @check16(ptr @urem16_14, i16 14, i32 0, ptr @name.urem16_14)
  call void @check16(ptr @urem16_24, i16 24, i32 0, ptr @name.urem16_24)
  call void @check16(ptr @urem16_28, i16 28, i32 0, ptr @name.urem16_28)
  call void @check16(ptr @urem16_60, i16 60, i32 0, ptr @name.urem16_60)
  call void @check16(ptr @urem16_100, i16 100, i32 0, ptr @name.urem16_100)
  call void @check16(ptr @urem16_127, i16 127, i32 0, ptr @name.urem16_127)
  call void @check16(ptr @urem16_641, i16 641, i32 0, ptr @name.urem16_641)
  call void @check16(ptr @urem16_1000, i16 1000, i32 0, ptr @name.urem16_1000)
  call void @check16(ptr @urem16_65535, i16 65535, i32 0, ptr @name.urem16_65535)
  call void @check16(ptr @urem16_65534, i16 65534, i32 0, ptr @name.urem16_65534)
  call void @check16(ptr @urem16_32768, i16 32768, i32 0, ptr @name.urem16_32768)
  call void @check16(ptr @urem16_32769, i16 32769, i32 0, ptr @name.urem16_32769)
  call void @check16(ptr @urem16_32767, i16 32767, i32 0, ptr @name.urem16_32767)
  call void @check16(ptr @urem16_49152, i16 49152, i32 0, ptr @name.urem16_49152)
  call void @check16(ptr @sdiv16_1, i16 1, i32 0, ptr @name.sdiv16_1)
  call void @check16(ptr @sdiv16_2, i16 2, i32 0, ptr @name.sdiv16_2)
  call void @check16(ptr @sdiv16_3, i16 3, i32 0, ptr @name.sdiv16_3)
  call void @check16(ptr @sdiv16_4, i16 4, i32 0, ptr @name.sdiv16_4)
  call void @check16(ptr @sdiv16_5, i16 5, i32 0, ptr @name.sdiv16_5)
  call void @check16(ptr @sdiv16_6, i16 6, i32 0, ptr @name.sdiv16_6)
  call void @check16(ptr @sdiv16_7, i16 7, i32 0, ptr @name.sdiv16_7)
  call void @check16(ptr @sdiv16_8, i16 8, i32 0, ptr @name.sdiv16_8)
  call void @check16(ptr @sdiv16_10, i16 10, i32 0, ptr @name.sdiv16_10)
  call void @check16(ptr @sdiv16_12, i16 12, i32 0, ptr @name.sdiv16_12)
  call void @check16(ptr @sdiv16_14, i16 14, i32 0, ptr @name.sdiv16_14)
  call void @check16(ptr @sdiv16_24, i16 24, i32 0, ptr @name.sdiv16_24)
  call void @check16(ptr @sdiv16_28, i16 28, i32 0, ptr @name.sdiv16_28)
  call void @check16(ptr @sdiv16_60, i16 60, i32 0, ptr @name.sdiv16_60)
  call void @check16(ptr @sdiv16_100, i16 100, i32 0, ptr @name.sdiv16_100)
  call void @check16(ptr @sdiv16_127, i16 127, i32 0, ptr @name.sdiv16_127)
  call void @check16(ptr @sdiv16_641, i16 641, i32 0, ptr @name.sdiv16_641)
  call void @check16(ptr @sdiv16_1000, i16 1000, i32 0, ptr @name.sdiv16_1000)
  call void @check16(ptr @sdiv16_m1, i16 -1, i32 0, ptr @name.sdiv16_m1)
  call void @check16(ptr @sdiv16_m2, i16 -2, i32 0, ptr @name.sdiv16_m2)
  call void @check16(ptr @sdiv16_m3, i16 -3, i32 0, ptr @name.sdiv16_m3)
  call void @check16(ptr @sdiv16_m7, i16 -7, i32 0, ptr @name.sdiv16_m7)
  call void @check16(ptr @sdiv16_m8, i16 -8, i32 0, ptr @name.sdiv16_m8)
  call void @check16(ptr @sdiv16_m10, i16 -10, i32 0, ptr @name.sdiv16_m10)
  call void @check16(ptr @sdiv16_m12, i16 -12, i32 0, ptr @name.sdiv16_m12)
  call void @check16(ptr @sdiv16_m1000, i16 -1000, i32 0, ptr @name.sdiv16_m1000)
  call void @check16(ptr @sdiv16_32767, i16 32767, i32 0, ptr @name.sdiv16_32767)
  call void @check16(ptr @sdiv16_32766, i16 32766, i32 0, ptr @name.sdiv16_32766)
  call void @check16(ptr @sdiv16_m32768, i16 -32768, i32 0, ptr @name.sdiv16_m32768)
  call void @check16(ptr @sdiv16_m32767, i16 -32767, i32 0, ptr @name.sdiv16_m32767)
  call void @check16(ptr @sdiv16_16384, i16 16384, i32 0, ptr @name.sdiv16_16384)
  call void @check16(ptr @sdiv16_m16384, i16 -16384, i32 0, ptr @name.sdiv16_m16384)
  call void @check16(ptr @srem16_1, i16 1, i32 0, ptr @name.srem16_1)
  call void @check16(ptr @srem16_2, i16 2, i32 0, ptr @name.srem16_2)
  call void @check16(ptr @srem16_3, i16 3, i32 0, ptr @name.srem16_3)
  call void @check16(ptr @srem16_4, i16 4, i32 0, ptr @name.srem16_4)
  call void @check16(ptr @srem16_5, i16 5, i32 0, ptr @name.srem16_5)
  call void @check16(ptr @srem16_6, i16 6, i32 0, ptr @name.srem16_6)
  call void @check16(ptr @srem16_7, i16 7, i32 0, ptr @name.srem16_7)
  call void @check16(ptr @srem16_8, i16 8, i32 0, ptr @name.srem16_8)
  call void @check16(ptr @srem16_10, i16 10, i32 0, ptr @name.srem16_10)
  call void @check16(ptr @srem16_12, i16 12, i32 0, ptr @name.srem16_12)
  call void @check16(ptr @srem16_14, i16 14, i32 0, ptr @name.srem16_14)
  call void @check16(ptr @srem16_24, i16 24, i32 0, ptr @name.srem16_24)
  call void @check16(ptr @srem16_28, i16 28, i32 0, ptr @name.srem16_28)
  call void @check16(ptr @srem16_60, i16 60, i32 0, ptr @name.srem16_60)
  call void @check16(ptr @srem16_100, i16 100, i32 0, ptr @name.srem16_100)
  call void @check16(ptr @srem16_127, i16 127, i32 0, ptr @name.srem16_127)
  call void @check16(ptr @srem16_641, i16 641, i32 0, ptr @name.srem16_641)
  call void @check16(ptr @srem16_1000, i16 1000, i32 0, ptr @name.srem16_1000)
  call void @check16(ptr @srem16_m1, i16 -1, i32 0, ptr @name.srem16_m1)
  call void @check16(ptr @srem16_m2, i16 -2, i32 0, ptr @name.srem16_m2)
  call void @check16(ptr @srem16_m3, i16 -3, i32 0, ptr @name.srem16_m3)
  call void @check16(ptr @srem16_m7, i16 -7, i32 0, ptr @name.srem16_m7)
  call void @check16(ptr @srem16_m8, i16 -8, i32 0, ptr @name.srem16_m8)
  call void @check16(ptr @srem16_m10, i16 -10, i32 0, ptr @name.srem16_m10)
  call void @check16(ptr @srem16_m12, i16 -12, i32 0, ptr @name.srem16_m12)
  call void @check16(ptr @srem16_m1000, i16 -1000, i32 0, ptr @name.srem16_m1000)
  call void @check16(ptr @srem16_32767, i16 32767, i32 0, ptr @name.srem16_32767)
  call void @check16(ptr @srem16_32766, i16 32766, i32 0, ptr @name.srem16_32766)
  call void @check16(ptr @srem16_m32768, i16 -32768, i32 0, ptr @name.srem16_m32768)
  call void @check16(ptr @srem16_m32767, i16 -32767, i32 0, ptr @name.srem16_m32767)
  call void @check16(ptr @srem16_16384, i16 16384, i32 0, ptr @name.srem16_16384)
  call void @check16(ptr @srem16_m16384, i16 -16384, i32 0, ptr @name.srem16_m16384)
  call void @check16(ptr @udivx16_1, i16 1, i32 1, ptr @name.udivx16_1)
  call void @check16(ptr @udivx16_2, i16 2, i32 1, ptr @name.udivx16_2)
  call void @check16(ptr @udivx16_3, i16 3, i32 1, ptr @name.udivx16_3)
  call void @check16(ptr @udivx16_4, i16 4, i32 1, ptr @name.udivx16_4)
  call void @check16(ptr @udivx16_5, i16 5, i32 1, ptr @name.udivx16_5)
  call void @check16(ptr @udivx16_6, i16 6, i32 1, ptr @name.udivx16_6)
  call void @check16(ptr @udivx16_7, i16 7, i32 1, ptr @name.udivx16_7)
  call void @check16(ptr @udivx16_8, i16 8, i32 1, ptr @name.udivx16_8)
  call void @check16(ptr @udivx16_10, i16 10, i32 1, ptr @name.udivx16_10)
  call void @check16(ptr @udivx16_12, i16 12, i32 1, ptr @name.udivx16_12)
  call void @check16(ptr @udivx16_14, i16 14, i32 1, ptr @name.udivx16_14)
  call void @check16(ptr @udivx16_24, i16 24, i32 1, ptr @name.udivx16_24)
  call void @check16(ptr @udivx16_28, i16 28, i32 1, ptr @name.udivx16_28)
  call void @check16(ptr @udivx16_60, i16 60, i32 1, ptr @name.udivx16_60)
  call void @check16(ptr @udivx16_100, i16 100, i32 1, ptr @name.udivx16_100)
  call void @check16(ptr @udivx16_127, i16 127, i32 1, ptr @name.udivx16_127)
  call void @check16(ptr @udivx16_641, i16 641, i32 1, ptr @name.udivx16_641)
  call void @check16(ptr @udivx16_1000, i16 1000, i32 1, ptr @name.udivx16_1000)
  call void @check16(ptr @udivx16_65535, i16 65535, i32 1, ptr @name.udivx16_65535)
  call void @check16(ptr @udivx16_65534, i16 65534, i32 1, ptr @name.udivx16_65534)
  call void @check16(ptr @udivx16_32768, i16 32768, i32 1, ptr @name.udivx16_32768)
  call void @check16(ptr @udivx16_32769, i16 32769, i32 1, ptr @name.udivx16_32769)
  call void @check16(ptr @udivx16_32767, i16 32767, i32 1, ptr @name.udivx16_32767)
  call void @check16(ptr @udivx16_49152, i16 49152, i32 1, ptr @name.udivx16_49152)
  call void @check16(ptr @sdivx16_1, i16 1, i32 2, ptr @name.sdivx16_1)
  call void @check16(ptr @sdivx16_2, i16 2, i32 2, ptr @name.sdivx16_2)
  call void @check16(ptr @sdivx16_3, i16 3, i32 2, ptr @name.sdivx16_3)
  call void @check16(ptr @sdivx16_4, i16 4, i32 2, ptr @name.sdivx16_4)
  call void @check16(ptr @sdivx16_5, i16 5, i32 2, ptr @name.sdivx16_5)
  call void @check16(ptr @sdivx16_6, i16 6, i32 2, ptr @name.sdivx16_6)
  call void @check16(ptr @sdivx16_7, i16 7, i32 2, ptr @name.sdivx16_7)
  call void @check16(ptr @sdivx16_8, i16 8, i32 2, ptr @name.sdivx16_8)
  call void @check16(ptr @sdivx16_10, i16 10, i32 2, ptr @name.sdivx16_10)
  call void @check16(ptr @sdivx16_12, i16 12, i32 2, ptr @name.sdivx16_12)
  call void @check16(ptr @sdivx16_14, i16 14, i32 2, ptr @name.sdivx16_14)
  call void @check16(ptr @sdivx16_24, i16 24, i32 2, ptr @name.sdivx16_24)
  call void @check16(ptr @sdivx16_28, i16 28, i32 2, ptr @name.sdivx16_28)
  call void @check16(ptr @sdivx16_60, i16 60, i32 2, ptr @name.sdivx16_60)
  call void @check16(ptr @sdivx16_100, i16 100, i32 2, ptr @name.sdivx16_100)
  call void @check16(ptr @sdivx16_127, i16 127, i32 2, ptr @name.sdivx16_127)
  call void @check16(ptr @sdivx16_641, i16 641, i32 2, ptr @name.sdivx16_641)
  call void @check16(ptr @sdivx16_1000, i16 1000, i32 2, ptr @name.sdivx16_1000)
  call void @check16(ptr @sdivx16_m1, i16 -1, i32 2, ptr @name.sdivx16_m1)
  call void @check16(ptr @sdivx16_m2, i16 -2, i32 2, ptr @name.sdivx16_m2)
  call void @check16(ptr @sdivx16_m3, i16 -3, i32 2, ptr @name.sdivx16_m3)
  call void @check16(ptr @sdivx16_m7, i16 -7, i32 2, ptr @name.sdivx16_m7)
  call void @check16(ptr @sdivx16_m8, i16 -8, i32 2, ptr @name.sdivx16_m8)
  call void @check16(ptr @sdivx16_m10, i16 -10, i32 2, ptr @name.sdivx16_m10)
  call void @check16(ptr @sdivx16_m12, i16 -12, i32 2, ptr @name.sdivx16_m12)
  call void @check16(ptr @sdivx16_m1000, i16 -1000, i32 2, ptr @name.sdivx16_m1000)
  call void @check16(ptr @sdivx16_32767, i16 32767, i32 2, ptr @name.sdivx16_32767)
  call void @check16(ptr @sdivx16_32766, i16 32766, i32 2, ptr @name.sdivx16_32766)
  call void @check16(ptr @sdivx16_m32768, i16 -32768, i32 2, ptr @name.sdivx16_m32768)
  call void @check16(ptr @sdivx16_m32767, i16 -32767, i32 2, ptr @name.sdivx16_m32767)
  call void @check16(ptr @sdivx16_16384, i16 16384, i32 2, ptr @name.sdivx16_16384)
  call void @check16(ptr @sdivx16_m16384, i16 -16384, i32 2, ptr @name.sdivx16_m16384)
  call void @check32(ptr @udiv32_1, i32 1, i32 0, i32 0, ptr @name.udiv32_1)
  call void @check32(ptr @udiv32_2, i32 2, i32 0, i32 0, ptr @name.udiv32_2)
  call void @check32(ptr @udiv32_3, i32 3, i32 0, i32 0, ptr @name.udiv32_3)
  call void @check32(ptr @udiv32_4, i32 4, i32 0, i32 0, ptr @name.udiv32_4)
  call void @check32(ptr @udiv32_5, i32 5, i32 0, i32 0, ptr @name.udiv32_5)
  call void @check32(ptr @udiv32_6, i32 6, i32 0, i32 0, ptr @name.udiv32_6)
  call void @check32(ptr @udiv32_7, i32 7, i32 0, i32 0, ptr @name.udiv32_7)
  call void @check32(ptr @udiv32_8, i32 8, i32 0, i32 0, ptr @name.udiv32_8)
  call void @check32(ptr @udiv32_10, i32 10, i32 0, i32 0, ptr @name.udiv32_10)
  call void @check32(ptr @udiv32_12, i32 12, i32 0, i32 0, ptr @name.udiv32_12)
  call void @check32(ptr @udiv32_14, i32 14, i32 0, i32 0, ptr @name.udiv32_14)
  call void @check32(ptr @udiv32_24, i32 24, i32 0, i32 0, ptr @name.udiv32_24)
  call void @check32(ptr @udiv32_28, i32 28, i32 0, i32 0, ptr @name.udiv32_28)
  call void @check32(ptr @udiv32_60, i32 60, i32 0, i32 0, ptr @name.udiv32_60)
  call void @check32(ptr @udiv32_100, i32 100, i32 0, i32 0, ptr @name.udiv32_100)
  call void @check32(ptr @udiv32_127, i32 127, i32 0, i32 0, ptr @name.udiv32_127)
  call void @check32(ptr @udiv32_641, i32 641, i32 0, i32 0, ptr @name.udiv32_641)
  call void @check32(ptr @udiv32_1000, i32 1000, i32 0, i32 0, ptr @name.udiv32_1000)
  call void @check32(ptr @udiv32_6700417, i32 6700417, i32 0, i32 0, ptr @name.udiv32_6700417)
  call void @check32(ptr @udiv32_1000000000, i32 1000000000, i32 0, i32 0, ptr @name.udiv32_1000000000)
  call void @check32(ptr @udiv32_1048576, i32 1048576, i32 0, i32 0, ptr @name.udiv32_1048576)
  call void @check32(ptr @udiv32_2147483647, i32 2147483647, i32 0, i32 0, ptr @name.udiv32_2147483647)
  call void @check32(ptr @udiv32_4294967295, i32 4294967295, i32 0, i32 0, ptr @name.udiv32_4294967295)
  call void @check32(ptr @udiv32_4294967294, i32 4294967294, i32 0, i32 0, ptr @name.udiv32_4294967294)
  call void @check32(ptr @udiv32_2147483648, i32 2147483648, i32 0, i32 0, ptr @name.udiv32_2147483648)
  call void @check32(ptr @udiv32_2147483649, i32 2147483649, i32 0, i32 0, ptr @name.udiv32_2147483649)
  call void @check32(ptr @udiv32_3221225472, i32 3221225472, i32 0, i32 0, ptr @name.udiv32_3221225472)
  call void @check32(ptr @urem32_1, i32 1, i32 0, i32 0, ptr @name.urem32_1)
  call void @check32(ptr @urem32_2, i32 2, i32 0, i32 0, ptr @name.urem32_2)
  call void @check32(ptr @urem32_3, i32 3, i32 0, i32 0, ptr @name.urem32_3)
  call void @check32(ptr @urem32_4, i32 4, i32 0, i32 0, ptr @name.urem32_4)
  call void @check32(ptr @urem32_5, i32 5, i32 0, i32 0, ptr @name.urem32_5)
  call void @check32(ptr @urem32_6, i32 6, i32 0, i32 0, ptr @name.urem32_6)
  call void @check32(ptr @urem32_7, i32 7, i32 0, i32 0, ptr @name.urem32_7)
  call void @check32(ptr @urem32_8, i32 8, i32 0, i32 0, ptr @name.urem32_8)
  call void @check32(ptr @urem32_10, i32 10, i32 0, i32 0, ptr @name.urem32_10)
  call void @check32(ptr @urem32_12, i32 12, i32 0, i32 0, ptr @name.urem32_12)
  call void @check32(ptr @urem32_14, i32 14, i32 0, i32 0, ptr @name.urem32_14)
  call void @check32(ptr @urem32_24, i32 24, i32 0, i32 0, ptr @name.urem32_24)
  call void @check32(ptr @urem32_28, i32 28, i32 0, i32 0, ptr @name.urem32_28)
  call void @check32(ptr @urem32_60, i32 60, i32 0, i32 0, ptr @name.urem32_60)
  call void @check32(ptr @urem32_100, i32 100, i32 0, i32 0, ptr @name.urem32_100)
  call void @check32(ptr @urem32_127, i32 127, i32 0, i32 0, ptr @name.urem32_127)
  call void @check32(ptr @urem32_641, i32 641, i32 0, i32 0, ptr @name.urem32_641)
  call void @check32(ptr @urem32_1000, i32 1000, i32 0, i32 0, ptr @name.urem32_1000)
  call void @check32(ptr @urem32_6700417, i32 6700417, i32 0, i32 0, ptr @name.urem32_6700417)
  call void @check32(ptr @urem32_1000000000, i32 1000000000, i32 0, i32 0, ptr @name.urem32_1000000000)
  call void @check32(ptr @urem32_1048576, i32 1048576, i32 0, i32 0, ptr @name.urem32_1048576)
  call void @check32(ptr @urem32_2147483647, i32 2147483647, i32 0, i32 0, ptr @name.urem32_2147483647)
  call void @check32(ptr @urem32_4294967295, i32 4294967295, i32 0, i32 0, ptr @name.urem32_4294967295)
  call void @check32(ptr @urem32_4294967294, i32 4294967294, i32 0, i32 0, ptr @name.urem32_4294967294)
  call void @check32(ptr @urem32_2147483648, i32 2147483648, i32 0, i32 0, ptr @name.urem32_2147483648)
  call void @check32(ptr @urem32_2147483649, i32 2147483649, i32 0, i32 0, ptr @name.urem32_2147483649)
  call void @check32(ptr @urem32_3221225472, i32 3221225472, i32 0, i32 0, ptr @name.urem32_3221225472)
  call void @check32(ptr @sdiv32_1, i32 1, i32 0, i32 1, ptr @name.sdiv32_1)
  call void @check32(ptr @sdiv32_2, i32 2, i32 0, i32 1, ptr @name.sdiv32_2)
  call void @check32(ptr @sdiv32_3, i32 3, i32 0, i32 1, ptr @name.sdiv32_3)
  call void @check32(ptr @sdiv32_4, i32 4, i32 0, i32 1, ptr @name.sdiv32_4)
  call void @check32(ptr @sdiv32_5, i32 5, i32 0, i32 1, ptr @name.sdiv32_5)
  call void @check32(ptr @sdiv32_6, i32 6, i32 0, i32 1, ptr @name.sdiv32_6)
  call void @check32(ptr @sdiv32_7, i32 7, i32 0, i32 1, ptr @name.sdiv32_7)
  call void @check32(ptr @sdiv32_8, i32 8, i32 0, i32 1, ptr @name.sdiv32_8)
  call void @check32(ptr @sdiv32_10, i32 10, i32 0, i32 1, ptr @name.sdiv32_10)
  call void @check32(ptr @sdiv32_12, i32 12, i32 0, i32 1, ptr @name.sdiv32_12)
  call void @check32(ptr @sdiv32_14, i32 14, i32 0, i32 1, ptr @name.sdiv32_14)
  call void @check32(ptr @sdiv32_24, i32 24, i32 0, i32 1, ptr @name.sdiv32_24)
  call void @check32(ptr @sdiv32_28, i32 28, i32 0, i32 1, ptr @name.sdiv32_28)
  call void @check32(ptr @sdiv32_60, i32 60, i32 0, i32 1, ptr @name.sdiv32_60)
  call void @check32(ptr @sdiv32_100, i32 100, i32 0, i32 1, ptr @name.sdiv32_100)
  call void @check32(ptr @sdiv32_127, i32 127, i32 0, i32 1, ptr @name.sdiv32_127)
  call void @check32(ptr @sdiv32_641, i32 641, i32 0, i32 1, ptr @name.sdiv32_641)
  call void @check32(ptr @sdiv32_1000, i32 1000, i32 0, i32 1, ptr @name.sdiv32_1000)
  call void @check32(ptr @sdiv32_6700417, i32 6700417, i32 0, i32 1, ptr @name.sdiv32_6700417)
  call void @check32(ptr @sdiv32_1000000000, i32 1000000000, i32 0, i32 1, ptr @name.sdiv32_1000000000)
  call void @check32(ptr @sdiv32_1048576, i32 1048576, i32 0, i32 1, ptr @name.sdiv32_1048576)
  call void @check32(ptr @sdiv32_2147483647, i32 2147483647, i32 0, i32 1, ptr @name.sdiv32_2147483647)
  call void @check32(ptr @sdiv32_m1, i32 -1, i32 0, i32 1, ptr @name.sdiv32_m1)
  call void @check32(ptr @sdiv32_m2, i32 -2, i32 0, i32 1, ptr @name.sdiv32_m2)
  call void @check32(ptr @sdiv32_m3, i32 -3, i32 0, i32 1, ptr @name.sdiv32_m3)
  call void @check32(ptr @sdiv32_m7, i32 -7, i32 0, i32 1, ptr @name.sdiv32_m7)
  call void @check32(ptr @sdiv32_m8, i32 -8, i32 0, i32 1, ptr @name.sdiv32_m8)
  call void @check32(ptr @sdiv32_m10, i32 -10, i32 0, i32 1, ptr @name.sdiv32_m10)
  call void @check32(ptr @sdiv32_m12, i32 -12, i32 0, i32 1, ptr @name.sdiv32_m12)
  call void @check32(ptr @sdiv32_m1000, i32 -1000, i32 0, i32 1, ptr @name.sdiv32_m1000)
  call void @check32(ptr @sdiv32_m1048576, i32 -1048576, i32 0, i32 1, ptr @name.sdiv32_m1048576)
  call void @check32(ptr @sdiv32_m1000000000, i32 -1000000000, i32 0, i32 1, ptr @name.sdiv32_m1000000000)
  call void @check32(ptr @sdiv32_2147483646, i32 2147483646, i32 0, i32 1, ptr @name.sdiv32_2147483646)
  call void @check32(ptr @sdiv32_m2147483648, i32 -2147483648, i32 0, i32 1, ptr @name.sdiv32_m2147483648)
  call void @check32(ptr @sdiv32_m2147483647, i32 -2147483647, i32 0, i32 1, ptr @name.sdiv32_m2147483647)
  call void @check32(ptr @sdiv32_1073741824, i32 1073741824, i32 0, i32 1, ptr @name.sdiv32_1073741824)
  call void @check32(ptr @sdiv32_m1073741824, i32 -1073741824, i32 0, i32 1, ptr @name.sdiv32_m1073741824)
  call void @check32(ptr @srem32_1, i32 1, i32 0, i32 1, ptr @name.srem32_1)
  call void @check32(ptr @srem32_2, i32 2, i32 0, i32 1, ptr @name.srem32_2)
  call void @check32(ptr @srem32_3, i32 3, i32 0, i32 1, ptr @name.srem32_3)
  call void @check32(ptr @srem32_4, i32 4, i32 0, i32 1, ptr @name.srem32_4)
  call void @check32(ptr @srem32_5, i32 5, i32 0, i32 1, ptr @name.srem32_5)
  call void @check32(ptr @srem32_6, i32 6, i32 0, i32 1, ptr @name.srem32_6)
  call void @check32(ptr @srem32_7, i32 7, i32 0, i32 1, ptr @name.srem32_7)
  call void @check32(ptr @srem32_8, i32 8, i32 0, i32 1, ptr @name.srem32_8)
  call void @check32(ptr @srem32_10, i32 10, i32 0, i32 1, ptr @name.srem32_10)
  call void @check32(ptr @srem32_12, i32 12, i32 0, i32 1, ptr @name.srem32_12)
  call void @check32(ptr @srem32_14, i32 14, i32 0, i32 1, ptr @name.srem32_14)
  call void @check32(ptr @srem32_24, i32 24, i32 0, i32 1, ptr @name.srem32_24)
  call void @check32(ptr @srem32_28, i32 28, i32 0, i32 1, ptr @name.srem32_28)
  call void @check32(ptr @srem32_60, i32 60, i32 0, i32 1, ptr @name.srem32_60)
  call void @check32(ptr @srem32_100, i32 100, i32 0, i32 1, ptr @name.srem32_100)
  call void @check32(ptr @srem32_127, i32 127, i32 0, i32 1, ptr @name.srem32_127)
  call void @check32(ptr @srem32_641, i32 641, i32 0, i32 1, ptr @name.srem32_641)
  call void @check32(ptr @srem32_1000, i32 1000, i32 0, i32 1, ptr @name.srem32_1000)
  call void @check32(ptr @srem32_6700417, i32 6700417, i32 0, i32 1, ptr @name.srem32_6700417)
  call void @check32(ptr @srem32_1000000000, i32 1000000000, i32 0, i32 1, ptr @name.srem32_1000000000)
  call void @check32(ptr @srem32_1048576, i32 1048576, i32 0, i32 1, ptr @name.srem32_1048576)
  call void @check32(ptr @srem32_2147483647, i32 2147483647, i32 0, i32 1, ptr @name.srem32_2147483647)
  call void @check32(ptr @srem32_m1, i32 -1, i32 0, i32 1, ptr @name.srem32_m1)
  call void @check32(ptr @srem32_m2, i32 -2, i32 0, i32 1, ptr @name.srem32_m2)
  call void @check32(ptr @srem32_m3, i32 -3, i32 0, i32 1, ptr @name.srem32_m3)
  call void @check32(ptr @srem32_m7, i32 -7, i32 0, i32 1, ptr @name.srem32_m7)
  call void @check32(ptr @srem32_m8, i32 -8, i32 0, i32 1, ptr @name.srem32_m8)
  call void @check32(ptr @srem32_m10, i32 -10, i32 0, i32 1, ptr @name.srem32_m10)
  call void @check32(ptr @srem32_m12, i32 -12, i32 0, i32 1, ptr @name.srem32_m12)
  call void @check32(ptr @srem32_m1000, i32 -1000, i32 0, i32 1, ptr @name.srem32_m1000)
  call void @check32(ptr @srem32_m1048576, i32 -1048576, i32 0, i32 1, ptr @name.srem32_m1048576)
  call void @check32(ptr @srem32_m1000000000, i32 -1000000000, i32 0, i32 1, ptr @name.srem32_m1000000000)
  call void @check32(ptr @srem32_2147483646, i32 2147483646, i32 0, i32 1, ptr @name.srem32_2147483646)
  call void @check32(ptr @srem32_m2147483648, i32 -2147483648, i32 0, i32 1, ptr @name.srem32_m2147483648)
  call void @check32(ptr @srem32_m2147483647, i32 -2147483647, i32 0, i32 1, ptr @name.srem32_m2147483647)
  call void @check32(ptr @srem32_1073741824, i32 1073741824, i32 0, i32 1, ptr @name.srem32_1073741824)
  call void @check32(ptr @srem32_m1073741824, i32 -1073741824, i32 0, i32 1, ptr @name.srem32_m1073741824)
  call void @check32(ptr @udivx32_1, i32 1, i32 1, i32 0, ptr @name.udivx32_1)
  call void @check32(ptr @udivx32_2, i32 2, i32 1, i32 0, ptr @name.udivx32_2)
  call void @check32(ptr @udivx32_3, i32 3, i32 1, i32 0, ptr @name.udivx32_3)
  call void @check32(ptr @udivx32_4, i32 4, i32 1, i32 0, ptr @name.udivx32_4)
  call void @check32(ptr @udivx32_5, i32 5, i32 1, i32 0, ptr @name.udivx32_5)
  call void @check32(ptr @udivx32_6, i32 6, i32 1, i32 0, ptr @name.udivx32_6)
  call void @check32(ptr @udivx32_7, i32 7, i32 1, i32 0, ptr @name.udivx32_7)
  call void @check32(ptr @udivx32_8, i32 8, i32 1, i32 0, ptr @name.udivx32_8)
  call void @check32(ptr @udivx32_10, i32 10, i32 1, i32 0, ptr @name.udivx32_10)
  call void @check32(ptr @udivx32_12, i32 12, i32 1, i32 0, ptr @name.udivx32_12)
  call void @check32(ptr @udivx32_14, i32 14, i32 1, i32 0, ptr @name.udivx32_14)
  call void @check32(ptr @udivx32_24, i32 24, i32 1, i32 0, ptr @name.udivx32_24)
  call void @check32(ptr @udivx32_28, i32 28, i32 1, i32 0, ptr @name.udivx32_28)
  call void @check32(ptr @udivx32_60, i32 60, i32 1, i32 0, ptr @name.udivx32_60)
  call void @check32(ptr @udivx32_100, i32 100, i32 1, i32 0, ptr @name.udivx32_100)
  call void @check32(ptr @udivx32_127, i32 127, i32 1, i32 0, ptr @name.udivx32_127)
  call void @check32(ptr @udivx32_641, i32 641, i32 1, i32 0, ptr @name.udivx32_641)
  call void @check32(ptr @udivx32_1000, i32 1000, i32 1, i32 0, ptr @name.udivx32_1000)
  call void @check32(ptr @udivx32_6700417, i32 6700417, i32 1, i32 0, ptr @name.udivx32_6700417)
  call void @check32(ptr @udivx32_1000000000, i32 1000000000, i32 1, i32 0, ptr @name.udivx32_1000000000)
  call void @check32(ptr @udivx32_1048576, i32 1048576, i32 1, i32 0, ptr @name.udivx32_1048576)
  call void @check32(ptr @udivx32_2147483647, i32 2147483647, i32 1, i32 0, ptr @name.udivx32_2147483647)
  call void @check32(ptr @udivx32_4294967295, i32 4294967295, i32 1, i32 0, ptr @name.udivx32_4294967295)
  call void @check32(ptr @udivx32_4294967294, i32 4294967294, i32 1, i32 0, ptr @name.udivx32_4294967294)
  call void @check32(ptr @udivx32_2147483648, i32 2147483648, i32 1, i32 0, ptr @name.udivx32_2147483648)
  call void @check32(ptr @udivx32_2147483649, i32 2147483649, i32 1, i32 0, ptr @name.udivx32_2147483649)
  call void @check32(ptr @udivx32_3221225472, i32 3221225472, i32 1, i32 0, ptr @name.udivx32_3221225472)
  call void @check32(ptr @sdivx32_1, i32 1, i32 2, i32 1, ptr @name.sdivx32_1)
  call void @check32(ptr @sdivx32_2, i32 2, i32 2, i32 1, ptr @name.sdivx32_2)
  call void @check32(ptr @sdivx32_3, i32 3, i32 2, i32 1, ptr @name.sdivx32_3)
  call void @check32(ptr @sdivx32_4, i32 4, i32 2, i32 1, ptr @name.sdivx32_4)
  call void @check32(ptr @sdivx32_5, i32 5, i32 2, i32 1, ptr @name.sdivx32_5)
  call void @check32(ptr @sdivx32_6, i32 6, i32 2, i32 1, ptr @name.sdivx32_6)
  call void @check32(ptr @sdivx32_7, i32 7, i32 2, i32 1, ptr @name.sdivx32_7)
  call void @check32(ptr @sdivx32_8, i32 8, i32 2, i32 1, ptr @name.sdivx32_8)
  call void @check32(ptr @sdivx32_10, i32 10, i32 2, i32 1, ptr @name.sdivx32_10)
  call void @check32(ptr @sdivx32_12, i32 12, i32 2, i32 1, ptr @name.sdivx32_12)
  call void @check32(ptr @sdivx32_14, i32 14, i32 2, i32 1, ptr @name.sdivx32_14)
  call void @check32(ptr @sdivx32_24, i32 24, i32 2, i32 1, ptr @name.sdivx32_24)
  call void @check32(ptr @sdivx32_28, i32 28, i32 2, i32 1, ptr @name.sdivx32_28)
  call void @check32(ptr @sdivx32_60, i32 60, i32 2, i32 1, ptr @name.sdivx32_60)
  call void @check32(ptr @sdivx32_100, i32 100, i32 2, i32 1, ptr @name.sdivx32_100)
  call void @check32(ptr @sdivx32_127, i32 127, i32 2, i32 1, ptr @name.sdivx32_127)
  call void @check32(ptr @sdivx32_641, i32 641, i32 2, i32 1, ptr @name.sdivx32_641)
  call void @check32(ptr @sdivx32_1000, i32 1000, i32 2, i32 1, ptr @name.sdivx32_1000)
  call void @check32(ptr @sdivx32_6700417, i32 6700417, i32 2, i32 1, ptr @name.sdivx32_6700417)
  call void @check32(ptr @sdivx32_1000000000, i32 1000000000, i32 2, i32 1, ptr @name.sdivx32_1000000000)
  call void @check32(ptr @sdivx32_1048576, i32 1048576, i32 2, i32 1, ptr @name.sdivx32_1048576)
  call void @check32(ptr @sdivx32_2147483647, i32 2147483647, i32 2, i32 1, ptr @name.sdivx32_2147483647)
  call void @check32(ptr @sdivx32_m1, i32 -1, i32 2, i32 1, ptr @name.sdivx32_m1)
  call void @check32(ptr @sdivx32_m2, i32 -2, i32 2, i32 1, ptr @name.sdivx32_m2)
  call void @check32(ptr @sdivx32_m3, i32 -3, i32 2, i32 1, ptr @name.sdivx32_m3)
  call void @check32(ptr @sdivx32_m7, i32 -7, i32 2, i32 1, ptr @name.sdivx32_m7)
  call void @check32(ptr @sdivx32_m8, i32 -8, i32 2, i32 1, ptr @name.sdivx32_m8)
  call void @check32(ptr @sdivx32_m10, i32 -10, i32 2, i32 1, ptr @name.sdivx32_m10)
  call void @check32(ptr @sdivx32_m12, i32 -12, i32 2, i32 1, ptr @name.sdivx32_m12)
  call void @check32(ptr @sdivx32_m1000, i32 -1000, i32 2, i32 1, ptr @name.sdivx32_m1000)
  call void @check32(ptr @sdivx32_m1048576, i32 -1048576, i32 2, i32 1, ptr @name.sdivx32_m1048576)
  call void @check32(ptr @sdivx32_m1000000000, i32 -1000000000, i32 2, i32 1, ptr @name.sdivx32_m1000000000)
  call void @check32(ptr @sdivx32_2147483646, i32 2147483646, i32 2, i32 1, ptr @name.sdivx32_2147483646)
  call void @check32(ptr @sdivx32_m2147483648, i32 -2147483648, i32 2, i32 1, ptr @name.sdivx32_m2147483648)
  call void @check32(ptr @sdivx32_m2147483647, i32 -2147483647, i32 2, i32 1, ptr @name.sdivx32_m2147483647)
  call void @check32(ptr @sdivx32_1073741824, i32 1073741824, i32 2, i32 1, ptr @name.sdivx32_1073741824)
  call void @check32(ptr @sdivx32_m1073741824, i32 -1073741824, i32 2, i32 1, ptr @name.sdivx32_m1073741824)
  call void @check64(ptr @udiv64_1, i64 1, i32 0, i32 0, ptr @name.udiv64_1)
  call void @check64(ptr @udiv64_2, i64 2, i32 0, i32 0, ptr @name.udiv64_2)
  call void @check64(ptr @udiv64_3, i64 3, i32 0, i32 0, ptr @name.udiv64_3)
  call void @check64(ptr @udiv64_4, i64 4, i32 0, i32 0, ptr @name.udiv64_4)
  call void @check64(ptr @udiv64_5, i64 5, i32 0, i32 0, ptr @name.udiv64_5)
  call void @check64(ptr @udiv64_6, i64 6, i32 0, i32 0, ptr @name.udiv64_6)
  call void @check64(ptr @udiv64_7, i64 7, i32 0, i32 0, ptr @name.udiv64_7)
  call void @check64(ptr @udiv64_8, i64 8, i32 0, i32 0, ptr @name.udiv64_8)
  call void @check64(ptr @udiv64_10, i64 10, i32 0, i32 0, ptr @name.udiv64_10)
  call void @check64(ptr @udiv64_12, i64 12, i32 0, i32 0, ptr @name.udiv64_12)
  call void @check64(ptr @udiv64_14, i64 14, i32 0, i32 0, ptr @name.udiv64_14)
  call void @check64(ptr @udiv64_24, i64 24, i32 0, i32 0, ptr @name.udiv64_24)
  call void @check64(ptr @udiv64_28, i64 28, i32 0, i32 0, ptr @name.udiv64_28)
  call void @check64(ptr @udiv64_60, i64 60, i32 0, i32 0, ptr @name.udiv64_60)
  call void @check64(ptr @udiv64_100, i64 100, i32 0, i32 0, ptr @name.udiv64_100)
  call void @check64(ptr @udiv64_127, i64 127, i32 0, i32 0, ptr @name.udiv64_127)
  call void @check64(ptr @udiv64_641, i64 641, i32 0, i32 0, ptr @name.udiv64_641)
  call void @check64(ptr @udiv64_1000, i64 1000, i32 0, i32 0, ptr @name.udiv64_1000)
  call void @check64(ptr @udiv64_6700417, i64 6700417, i32 0, i32 0, ptr @name.udiv64_6700417)
  call void @check64(ptr @udiv64_1000000000, i64 1000000000, i32 0, i32 0, ptr @name.udiv64_1000000000)
  call void @check64(ptr @udiv64_1048576, i64 1048576, i32 0, i32 0, ptr @name.udiv64_1048576)
  call void @check64(ptr @udiv64_2147483647, i64 2147483647, i32 0, i32 0, ptr @name.udiv64_2147483647)
  call void @check64(ptr @udiv64_2305843009213693951, i64 2305843009213693951, i32 0, i32 0, ptr @name.udiv64_2305843009213693951)
  call void @check64(ptr @udiv64_18446744073709551615, i64 18446744073709551615, i32 0, i32 0, ptr @name.udiv64_18446744073709551615)
  call void @check64(ptr @udiv64_18446744073709551614, i64 18446744073709551614, i32 0, i32 0, ptr @name.udiv64_18446744073709551614)
  call void @check64(ptr @udiv64_9223372036854775808, i64 9223372036854775808, i32 0, i32 0, ptr @name.udiv64_9223372036854775808)
  call void @check64(ptr @udiv64_9223372036854775809, i64 9223372036854775809, i32 0, i32 0, ptr @name.udiv64_9223372036854775809)
  call void @check64(ptr @udiv64_9223372036854775807, i64 9223372036854775807, i32 0, i32 0, ptr @name.udiv64_9223372036854775807)
  call void @check64(ptr @udiv64_1000000000000000000, i64 1000000000000000000, i32 0, i32 0, ptr @name.udiv64_1000000000000000000)
  call void @check64(ptr @udiv64_13835058055282163712, i64 13835058055282163712, i32 0, i32 0, ptr @name.udiv64_13835058055282163712)
  call void @check64(ptr @urem64_1, i64 1, i32 0, i32 0, ptr @name.urem64_1)
  call void @check64(ptr @urem64_2, i64 2, i32 0, i32 0, ptr @name.urem64_2)
  call void @check64(ptr @urem64_3, i64 3, i32 0, i32 0, ptr @name.urem64_3)
  call void @check64(ptr @urem64_4, i64 4, i32 0, i32 0, ptr @name.urem64_4)
  call void @check64(ptr @urem64_5, i64 5, i32 0, i32 0, ptr @name.urem64_5)
  call void @check64(ptr @urem64_6, i64 6, i32 0, i32 0, ptr @name.urem64_6)
  call void @check64(ptr @urem64_7, i64 7, i32 0, i32 0, ptr @name.urem64_7)
  call void @check64(ptr @urem64_8, i64 8, i32 0, i32 0, ptr @name.urem64_8)
  call void @check64(ptr @urem64_10, i64 10, i32 0, i32 0, ptr @name.urem64_10)
  call void @check64(ptr @urem64_12, i64 12, i32 0, i32 0, ptr @name.urem64_12)
  call void @check64(ptr @urem64_14, i64 14, i32 0, i32 0, ptr @name.urem64_14)
  call void @check64(ptr @urem64_24, i64 24, i32 0, i32 0, ptr @name.urem64_24)
  call void @check64(ptr @urem64_28, i64 28, i32 0, i32 0, ptr @name.urem64_28)
  call void @check64(ptr @urem64_60, i64 60, i32 0, i32 0, ptr @name.urem64_60)
  call void @check64(ptr @urem64_100, i64 100, i32 0, i32 0, ptr @name.urem64_100)
  call void @check64(ptr @urem64_127, i64 127, i32 0, i32 0, ptr @name.urem64_127)
  call void @check64(ptr @urem64_641, i64 641, i32 0, i32 0, ptr @name.urem64_641)
  call void @check64(ptr @urem64_1000, i64 1000, i32 0, i32 0, ptr @name.urem64_1000)
  call void @check64(ptr @urem64_6700417, i64 6700417, i32 0, i32 0, ptr @name.urem64_6700417)
  call void @check64(ptr @urem64_1000000000, i64 1000000000, i32 0, i32 0, ptr @name.urem64_1000000000)
  call void @check64(ptr @urem64_1048576, i64 1048576, i32 0, i32 0, ptr @name.urem64_1048576)
  call void @check64(ptr @urem64_2147483647, i64 2147483647, i32 0, i32 0, ptr @name.urem64_2147483647)
  call void @check64(ptr @urem64_2305843009213693951, i64 2305843009213693951, i32 0, i32 0, ptr @name.urem64_2305843009213693951)
  call void @check64(ptr @urem64_18446744073709551615, i64 18446744073709551615, i32 0, i32 0, ptr @name.urem64_18446744073709551615)
  call void @check64(ptr @urem64_18446744073709551614, i64 18446744073709551614, i32 0, i32 0, ptr @name.urem64_18446744073709551614)
  call void @check64(ptr @urem64_9223372036854775808, i64 9223372036854775808, i32 0, i32 0, ptr @name.urem64_9223372036854775808)
  call void @check64(ptr @urem64_9223372036854775809, i64 9223372036854775809, i32 0, i32 0, ptr @name.urem64_9223372036854775809)
  call void @check64(ptr @urem64_9223372036854775807, i64 9223372036854775807, i32 0, i32 0, ptr @name.urem64_9223372036854775807)
  call void @check64(ptr @urem64_1000000000000000000, i64 1000000000000000000, i32 0, i32 0, ptr @name.urem64_1000000000000000000)
  call void @check64(ptr @urem64_13835058055282163712, i64 13835058055282163712, i32 0, i32 0, ptr @name.urem64_13835058055282163712)
  call void @check64(ptr @sdiv64_1, i64 1, i32 0, i32 1, ptr @name.sdiv64_1)
  call void @check64(ptr @sdiv64_2, i64 2, i32 0, i32 1, ptr @name.sdiv64_2)
  call void @check64(ptr @sdiv64_3, i64 3, i32 0, i32 1, ptr @name.sdiv64_3)
  call void @check64(ptr @sdiv64_4, i64 4, i32 0, i32 1, ptr @name.sdiv64_4)
  call void @check64(ptr @sdiv64_5, i64 5, i32 0, i32 1, ptr @name.sdiv64_5)
  call void @check64(ptr @sdiv64_6, i64 6, i32 0, i32 1, ptr @name.sdiv64_6)
  call void @check64(ptr @sdiv64_7, i64 7, i32 0, i32 1, ptr @name.sdiv64_7)
  call void @check64(ptr @sdiv64_8, i64 8, i32 0, i32 1, ptr @name.sdiv64_8)
  call void @check64(ptr @sdiv64_10, i64 10, i32 0, i32 1, ptr @name.sdiv64_10)
  call void @check64(ptr @sdiv64_12, i64 12, i32 0, i32 1, ptr @name.sdiv64_12)
  call void @check64(ptr @sdiv64_14, i64 14, i32 0, i32 1, ptr @name.sdiv64_14)
  call void @check64(ptr @sdiv64_24, i64 24, i32 0, i32 1, ptr @name.sdiv64_24)
  call void @check64(ptr @sdiv64_28, i64 28, i32 0, i32 1, ptr @name.sdiv64_28)
  call void @check64(ptr @sdiv64_60, i64 60, i32 0, i32 1, ptr @name.sdiv64_60)
  call void @check64(ptr @sdiv64_100, i64 100, i32 0, i32 1, ptr @name.sdiv64_100)
  call void @check64(ptr @sdiv64_127, i64 127, i32 0, i32 1, ptr @name.sdiv64_127)
  call void @check64(ptr @sdiv64_641, i64 641, i32 0, i32 1, ptr @name.sdiv64_641)
  call void @check64(ptr @sdiv64_1000, i64 1000, i32 0, i32 1, ptr @name.sdiv64_1000)
  call void @check64(ptr @sdiv64_6700417, i64 6700417, i32 0, i32 1, ptr @name.sdiv64_6700417)
  call void @check64(ptr @sdiv64_1000000000, i64 1000000000, i32 0, i32 1, ptr @name.sdiv64_1000000000)
  call void @check64(ptr @sdiv64_1048576, i64 1048576, i32 0, i32 1, ptr @name.sdiv64_1048576)
  call void @check64(ptr @sdiv64_2147483647, i64 2147483647, i32 0, i32 1, ptr @name.sdiv64_2147483647)
  call void @check64(ptr @sdiv64_2305843009213693951, i64 2305843009213693951, i32 0, i32 1, ptr @name.sdiv64_2305843009213693951)
  call void @check64(ptr @sdiv64_m1, i64 -1, i32 0, i32 1, ptr @name.sdiv64_m1)
  call void @check64(ptr @sdiv64_m2, i64 -2, i32 0, i32 1, ptr @name.sdiv64_m2)
  call void @check64(ptr @sdiv64_m3, i64 -3, i32 0, i32 1, ptr @name.sdiv64_m3)
  call void @check64(ptr @sdiv64_m7, i64 -7, i32 0, i32 1, ptr @name.sdiv64_m7)
  call void @check64(ptr @sdiv64_m8, i64 -8, i32 0, i32 1, ptr @name.sdiv64_m8)
  call void @check64(ptr @sdiv64_m10, i64 -10, i32 0, i32 1, ptr @name.sdiv64_m10)
  call void @check64(ptr @sdiv64_m12, i64 -12, i32 0, i32 1, ptr @name.sdiv64_m12)
  call void @check64(ptr @sdiv64_m1000, i64 -1000, i32 0, i32 1, ptr @name.sdiv64_m1000)
  call void @check64(ptr @sdiv64_m1048576, i64 -1048576, i32 0, i32 1, ptr @name.sdiv64_m1048576)
  call void @check64(ptr @sdiv64_m1000000000, i64 -1000000000, i32 0, i32 1, ptr @name.sdiv64_m1000000000)
  call void @check64(ptr @sdiv64_9223372036854775807, i64 9223372036854775807, i32 0, i32 1, ptr @name.sdiv64_9223372036854775807)
  call void @check64(ptr @sdiv64_9223372036854775806, i64 9223372036854775806, i32 0, i32 1, ptr @name.sdiv64_9223372036854775806)
  call void @check64(ptr @sdiv64_m9223372036854775808, i64 -9223372036854775808, i32 0, i32 1, ptr @name.sdiv64_m9223372036854775808)
  call void @check64(ptr @sdiv64_m9223372036854775807, i64 -9223372036854775807, i32 0, i32 1, ptr @name.sdiv64_m9223372036854775807)
  call void @check64(ptr @sdiv64_4611686018427387904, i64 4611686018427387904, i32 0, i32 1, ptr @name.sdiv64_4611686018427387904)
  call void @check64(ptr @sdiv64_m4611686018427387904, i64 -4611686018427387904, i32 0, i32 1, ptr @name.sdiv64_m4611686018427387904)
  call void @check64(ptr @srem64_1, i64 1, i32 0, i32 1, ptr @name.srem64_1)
  call void @check64(ptr @srem64_2, i64 2, i32 0, i32 1, ptr @name.srem64_2)
  call void @check64(ptr @srem64_3, i64 3, i32 0, i32 1, ptr @name.srem64_3)
  call void @check64(ptr @srem64_4, i64 4, i32 0, i32 1, ptr @name.srem64_4)
  call void @check64(ptr @srem64_5, i64 5, i32 0, i32 1, ptr @name.srem64_5)
  call void @check64(ptr @srem64_6, i64 6, i32 0, i32 1, ptr @name.srem64_6)
  call void @check64(ptr @srem64_7, i64 7, i32 0, i32 1, ptr @name.srem64_7)
  call void @check64(ptr @srem64_8, i64 8, i32 0, i32 1, ptr @name.srem64_8)
  call void @check64(ptr @srem64_10, i64 10, i32 0, i32 1, ptr @name.srem64_10)
  call void @check64(ptr @srem64_12, i64 12, i32 0, i32 1, ptr @name.srem64_12)
  call void @check64(ptr @srem64_14, i64 14, i32 0, i32 1, ptr @name.srem64_14)
  call void @check64(ptr @srem64_24, i64 24, i32 0, i32 1, ptr @name.srem64_24)
  call void @check64(ptr @srem64_28, i64 28, i32 0, i32 1, ptr @name.srem64_28)
  call void @check64(ptr @srem64_60, i64 60, i32 0, i32 1, ptr @name.srem64_60)
  call void @check64(ptr @srem64_100, i64 100, i32 0, i32 1, ptr @name.srem64_100)
  call void @check64(ptr @srem64_127, i64 127, i32 0, i32 1, ptr @name.srem64_127)
  call void @check64(ptr @srem64_641, i64 641, i32 0, i32 1, ptr @name.srem64_641)
  call void @check64(ptr @srem64_1000, i64 1000, i32 0, i32 1, ptr @name.srem64_1000)
  call void @check64(ptr @srem64_6700417, i64 6700417, i32 0, i32 1, ptr @name.srem64_6700417)
  call void @check64(ptr @srem64_1000000000, i64 1000000000, i32 0, i32 1, ptr @name.srem64_1000000000)
  call void @check64(ptr @srem64_1048576, i64 1048576, i32 0, i32 1, ptr @name.srem64_1048576)
  call void @check64(ptr @srem64_2147483647, i64 2147483647, i32 0, i32 1, ptr @name.srem64_2147483647)
  call void @check64(ptr @srem64_2305843009213693951, i64 2305843009213693951, i32 0, i32 1, ptr @name.srem64_2305843009213693951)
  call void @check64(ptr @srem64_m1, i64 -1, i32 0, i32 1, ptr @name.srem64_m1)
  call void @check64(ptr @srem64_m2, i64 -2, i32 0, i32 1, ptr @name.srem64_m2)
  call void @check64(ptr @srem64_m3, i64 -3, i32 0, i32 1, ptr @name.srem64_m3)
  call void @check64(ptr @srem64_m7, i64 -7, i32 0, i32 1, ptr @name.srem64_m7)
  call void @check64(ptr @srem64_m8, i64 -8, i32 0, i32 1, ptr @name.srem64_m8)
  call void @check64(ptr @srem64_m10, i64 -10, i32 0, i32 1, ptr @name.srem64_m10)
  call void @check64(ptr @srem64_m12, i64 -12, i32 0, i32 1, ptr @name.srem64_m12)
  call void @check64(ptr @srem64_m1000, i64 -1000, i32 0, i32 1, ptr @name.srem64_m1000)
  call void @check64(ptr @srem64_m1048576, i64 -1048576, i32 0, i32 1, ptr @name.srem64_m1048576)
  call void @check64(ptr @srem64_m1000000000, i64 -1000000000, i32 0, i32 1, ptr @name.srem64_m1000000000)
  call void @check64(ptr @srem64_9223372036854775807, i64 9223372036854775807, i32 0, i32 1, ptr @name.srem64_9223372036854775807)
  call void @check64(ptr @srem64_9223372036854775806, i64 9223372036854775806, i32 0, i32 1, ptr @name.srem64_9223372036854775806)
  call void @check64(ptr @srem64_m9223372036854775808, i64 -9223372036854775808, i32 0, i32 1, ptr @name.srem64_m9223372036854775808)
  call void @check64(ptr @srem64_m9223372036854775807, i64 -9223372036854775807, i32 0, i32 1, ptr @name.srem64_m9223372036854775807)
  call void @check64(ptr @srem64_4611686018427387904, i64 4611686018427387904, i32 0, i32 1, ptr @name.srem64_4611686018427387904)
  call void @check64(ptr @srem64_m4611686018427387904, i64 -4611686018427387904, i32 0, i32 1, ptr @name.srem64_m4611686018427387904)
  call void @check64(ptr @udivx64_1, i64 1, i32 1, i32 0, ptr @name.udivx64_1)
  call void @check64(ptr @udivx64_2, i64 2, i32 1, i32 0, ptr @name.udivx64_2)
  call void @check64(ptr @udivx64_3, i64 3, i32 1, i32 0, ptr @name.udivx64_3)
  call void @check64(ptr @udivx64_4, i64 4, i32 1, i32 0, ptr @name.udivx64_4)
  call void @check64(ptr @udivx64_5, i64 5, i32 1, i32 0, ptr @name.udivx64_5)
  call void @check64(ptr @udivx64_6, i64 6, i32 1, i32 0, ptr @name.udivx64_6)
  call void @check64(ptr @udivx64_7, i64 7, i32 1, i32 0, ptr @name.udivx64_7)
  call void @check64(ptr @udivx64_8, i64 8, i32 1, i32 0, ptr @name.udivx64_8)
  call void @check64(ptr @udivx64_10, i64 10, i32 1, i32 0, ptr @name.udivx64_10)
  call void @check64(ptr @udivx64_12, i64 12, i32 1, i32 0, ptr @name.udivx64_12)
  call void @check64(ptr @udivx64_14, i64 14, i32 1, i32 0, ptr @name.udivx64_14)
  call void @check64(ptr @udivx64_24, i64 24, i32 1, i32 0, ptr @name.udivx64_24)
  call void @check64(ptr @udivx64_28, i64 28, i32 1, i32 0, ptr @name.udivx64_28)
  call void @check64(ptr @udivx64_60, i64 60, i32 1, i32 0, ptr @name.udivx64_60)
  call void @check64(ptr @udivx64_100, i64 100, i32 1, i32 0, ptr @name.udivx64_100)
  call void @check64(ptr @udivx64_127, i64 127, i32 1, i32 0, ptr @name.udivx64_127)
  call void @check64(ptr @udivx64_641, i64 641, i32 1, i32 0, ptr @name.udivx64_641)
  call void @check64(ptr @udivx64_1000, i64 1000, i32 1, i32 0, ptr @name.udivx64_1000)
  call void @check64(ptr @udivx64_6700417, i64 6700417, i32 1, i32 0, ptr @name.udivx64_6700417)
  call void @check64(ptr @udivx64_1000000000, i64 1000000000, i32 1, i32 0, ptr @name.udivx64_1000000000)
  call void @check64(ptr @udivx64_1048576, i64 1048576, i32 1, i32 0, ptr @name.udivx64_1048576)
  call void @check64(ptr @udivx64_2147483647, i64 2147483647, i32 1, i32 0, ptr @name.udivx64_2147483647)
  call void @check64(ptr @udivx64_2305843009213693951, i64 2305843009213693951, i32 1, i32 0, ptr @name.udivx64_2305843009213693951)
  call void @check64(ptr @udivx64_18446744073709551615, i64 18446744073709551615, i32 1, i32 0, ptr @name.udivx64_18446744073709551615)
  call void @check64(ptr @udivx64_18446744073709551614, i64 18446744073709551614, i32 1, i32 0, ptr @name.udivx64_18446744073709551614)
  call void @check64(ptr @udivx64_9223372036854775808, i64 9223372036854775808, i32 1, i32 0, ptr @name.udivx64_9223372036854775808)
  call void @check64(ptr @udivx64_9223372036854775809, i64 9223372036854775809, i32 1, i32 0, ptr @name.udivx64_9223372036854775809)
  call void @check64(ptr @udivx64_9223372036854775807, i64 9223372036854775807, i32 1, i32 0, ptr @name.udivx64_9223372036854775807)
  call void @check64(ptr @udivx64_1000000000000000000, i64 1000000000000000000, i32 1, i32 0, ptr @name.udivx64_1000000000000000000)
  call void @check64(ptr @udivx64_13835058055282163712, i64 13835058055282163712, i32 1, i32 0, ptr @name.udivx64_13835058055282163712)
  call void @check64(ptr @sdivx64_1, i64 1, i32 2, i32 1, ptr @name.sdivx64_1)
  call void @check64(ptr @sdivx64_2, i64 2, i32 2, i32 1, ptr @name.sdivx64_2)
  call void @check64(ptr @sdivx64_3, i64 3, i32 2, i32 1, ptr @name.sdivx64_3)
  call void @check64(ptr @sdivx64_4, i64 4, i32 2, i32 1, ptr @name.sdivx64_4)
  call void @check64(ptr @sdivx64_5, i64 5, i32 2, i32 1, ptr @name.sdivx64_5)
  call void @check64(ptr @sdivx64_6, i64 6, i32 2, i32 1, ptr @name.sdivx64_6)
  call void @check64(ptr @sdivx64_7, i64 7, i32 2, i32 1, ptr @name.sdivx64_7)
  call void @check64(ptr @sdivx64_8, i64 8, i32 2, i32 1, ptr @name.sdivx64_8)
  call void @check64(ptr @sdivx64_10, i64 10, i32 2, i32 1, ptr @name.sdivx64_10)
  call void @check64(ptr @sdivx64_12, i64 12, i32 2, i32 1, ptr @name.sdivx64_12)
  call void @check64(ptr @sdivx64_14, i64 14, i32 2, i32 1, ptr @name.sdivx64_14)
  call void @check64(ptr @sdivx64_24, i64 24, i32 2, i32 1, ptr @name.sdivx64_24)
  call void @check64(ptr @sdivx64_28, i64 28, i32 2, i32 1, ptr @name.sdivx64_28)
  call void @check64(ptr @sdivx64_60, i64 60, i32 2, i32 1, ptr @name.sdivx64_60)
  call void @check64(ptr @sdivx64_100, i64 100, i32 2, i32 1, ptr @name.sdivx64_100)
  call void @check64(ptr @sdivx64_127, i64 127, i32 2, i32 1, ptr @name.sdivx64_127)
  call void @check64(ptr @sdivx64_641, i64 641, i32 2, i32 1, ptr @name.sdivx64_641)
  call void @check64(ptr @sdivx64_1000, i64 1000, i32 2, i32 1, ptr @name.sdivx64_1000)
  call void @check64(ptr @sdivx64_6700417, i64 6700417, i32 2, i32 1, ptr @name.sdivx64_6700417)
  call void @check64(ptr @sdivx64_1000000000, i64 1000000000, i32 2, i32 1, ptr @name.sdivx64_1000000000)
  call void @check64(ptr @sdivx64_1048576, i64 1048576, i32 2, i32 1, ptr @name.sdivx64_1048576)
  call void @check64(ptr @sdivx64_2147483647, i64 2147483647, i32 2, i32 1, ptr @name.sdivx64_2147483647)
  call void @check64(ptr @sdivx64_2305843009213693951, i64 2305843009213693951, i32 2, i32 1, ptr @name.sdivx64_2305843009213693951)
  call void @check64(ptr @sdivx64_m1, i64 -1, i32 2, i32 1, ptr @name.sdivx64_m1)
  call void @check64(ptr @sdivx64_m2, i64 -2, i32 2, i32 1, ptr @name.sdivx64_m2)
  call void @check64(ptr @sdivx64_m3, i64 -3, i32 2, i32 1, ptr @name.sdivx64_m3)
  call void @check64(ptr @sdivx64_m7, i64 -7, i32 2, i32 1, ptr @name.sdivx64_m7)
  call void @check64(ptr @sdivx64_m8, i64 -8, i32 2, i32 1, ptr @name.sdivx64_m8)
  call void @check64(ptr @sdivx64_m10, i64 -10, i32 2, i32 1, ptr @name.sdivx64_m10)
  call void @check64(ptr @sdivx64_m12, i64 -12, i32 2, i32 1, ptr @name.sdivx64_m12)
  call void @check64(ptr @sdivx64_m1000, i64 -1000, i32 2, i32 1, ptr @name.sdivx64_m1000)
  call void @check64(ptr @sdivx64_m1048576, i64 -1048576, i32 2, i32 1, ptr @name.sdivx64_m1048576)
  call void @check64(ptr @sdivx64_m1000000000, i64 -1000000000, i32 2, i32 1, ptr @name.sdivx64_m1000000000)
  call void @check64(ptr @sdivx64_9223372036854775807, i64 9223372036854775807, i32 2, i32 1, ptr @name.sdivx64_9223372036854775807)
  call void @check64(ptr @sdivx64_9223372036854775806, i64 9223372036854775806, i32 2, i32 1, ptr @name.sdivx64_9223372036854775806)
  call void @check64(ptr @sdivx64_m9223372036854775808, i64 -9223372036854775808, i32 2, i32 1, ptr @name.sdivx64_m9223372036854775808)
  call void @check64(ptr @sdivx64_m9223372036854775807, i64 -9223372036854775807, i32 2, i32 1, ptr @name.sdivx64_m9223372036854775807)
  call void @check64(ptr @sdivx64_4611686018427387904, i64 4611686018427387904, i32 2, i32 1, ptr @name.sdivx64_4611686018427387904)
  call void @check64(ptr @sdivx64_m4611686018427387904, i64 -4611686018427387904, i32 2, i32 1, ptr @name.sdivx64_m4611686018427387904)
  call void @check64(ptr @udiv64_half_14, i64 1, i32 0, i32 0, ptr @name.udiv64_half_14)
  call void @check64(ptr @udiv64_half_7, i64 1, i32 0, i32 0, ptr @name.udiv64_half_7)
  call void @check64(ptr @urem64_mask40_1000000000, i64 1, i32 0, i32 0, ptr @name.urem64_mask40_1000000000)
  call void @check64(ptr @udiv64_mask40_1000000000, i64 1, i32 0, i32 0, ptr @name.udiv64_mask40_1000000000)
  call void @check64(ptr @udiv64_zext_7, i64 1, i32 0, i32 0, ptr @name.udiv64_zext_7)
  call void @check64(ptr @udiv64_zext_641, i64 1, i32 0, i32 0, ptr @name.udiv64_zext_641)
  call void @check64(ptr @udiv64_shr3_6700417, i64 1, i32 0, i32 0, ptr @name.udiv64_shr3_6700417)
  call void @check32(ptr @udiv32_half_14, i32 1, i32 0, i32 0, ptr @name.udiv32_half_14)
  call void @check32(ptr @udiv32_half_7, i32 1, i32 0, i32 0, ptr @name.udiv32_half_7)
  call void @check32(ptr @urem32_half_28, i32 1, i32 0, i32 0, ptr @name.urem32_half_28)
  call void @check64(ptr @udiv64_bmi2_7, i64 7, i32 0, i32 0, ptr @name.udiv64_bmi2_7)
  call void @check64(ptr @udiv64_bmi2_10, i64 10, i32 0, i32 0, ptr @name.udiv64_bmi2_10)
  call void @check64(ptr @udiv64_bmi2_14, i64 14, i32 0, i32 0, ptr @name.udiv64_bmi2_14)
  call void @check64(ptr @udiv64_bmi2_28, i64 28, i32 0, i32 0, ptr @name.udiv64_bmi2_28)
  call void @check64(ptr @udiv64_bmi2_1000000000, i64 1000000000, i32 0, i32 0, ptr @name.udiv64_bmi2_1000000000)
  call void @check64(ptr @udiv64_bmi2_1000000000000000000, i64 1000000000000000000, i32 0, i32 0, ptr @name.udiv64_bmi2_1000000000000000000)
  call void @check64(ptr @udiv64_bmi2_18446744073709551614, i64 -2, i32 0, i32 0, ptr @name.udiv64_bmi2_18446744073709551614)
  call void @check64(ptr @urem64_bmi2_7, i64 7, i32 0, i32 0, ptr @name.urem64_bmi2_7)
  call void @check64(ptr @urem64_bmi2_10, i64 10, i32 0, i32 0, ptr @name.urem64_bmi2_10)
  call void @check64(ptr @urem64_bmi2_14, i64 14, i32 0, i32 0, ptr @name.urem64_bmi2_14)
  call void @check64(ptr @urem64_bmi2_28, i64 28, i32 0, i32 0, ptr @name.urem64_bmi2_28)
  call void @check64(ptr @urem64_bmi2_1000000000, i64 1000000000, i32 0, i32 0, ptr @name.urem64_bmi2_1000000000)
  call void @check64(ptr @urem64_bmi2_1000000000000000000, i64 1000000000000000000, i32 0, i32 0, ptr @name.urem64_bmi2_1000000000000000000)
  call void @check64(ptr @urem64_bmi2_18446744073709551614, i64 -2, i32 0, i32 0, ptr @name.urem64_bmi2_18446744073709551614)
  ret i32 0
}
