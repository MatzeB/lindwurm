; Calls every function of vector_division.ll on bytes of every value
; in each lane, on the extremes of each lane width and on
; pseudo-random ones, and prints a checksum of each output, to compare
; with llc's build.

@format = private constant [11 x i8] c"%s %016lx\0A\00"
@in = global [256 x i8] zeroinitializer, align 16
@in2 = global [256 x i8] zeroinitializer, align 16
@out = global [256 x i8] zeroinitializer, align 16
@extremes = private constant [6 x i64] [i64 -9223231297218904064, i64 9223231297218904063, i64 -1, i64 -9223372034707292160, i64 9223372034707292159, i64 0]
declare i32 @printf(ptr, ...)
declare void @udiv_v16i8_5(ptr, ptr, ptr)
@name.udiv_v16i8_5 = private constant [13 x i8] c"udiv_v16i8_5\00"
declare void @udiv_v16i8_120(ptr, ptr, ptr)
@name.udiv_v16i8_120 = private constant [15 x i8] c"udiv_v16i8_120\00"
declare void @udiv_v16i8_7(ptr, ptr, ptr)
@name.udiv_v16i8_7 = private constant [13 x i8] c"udiv_v16i8_7\00"
declare void @udiv_v16i8_64(ptr, ptr, ptr)
@name.udiv_v16i8_64 = private constant [14 x i8] c"udiv_v16i8_64\00"
declare void @udiv_v16i8_1(ptr, ptr, ptr)
@name.udiv_v16i8_1 = private constant [13 x i8] c"udiv_v16i8_1\00"
declare void @udiv_v16i8_255(ptr, ptr, ptr)
@name.udiv_v16i8_255 = private constant [15 x i8] c"udiv_v16i8_255\00"
declare void @udiv_v16i8_128(ptr, ptr, ptr)
@name.udiv_v16i8_128 = private constant [15 x i8] c"udiv_v16i8_128\00"
declare void @udiv_v8i16_5(ptr, ptr, ptr)
@name.udiv_v8i16_5 = private constant [13 x i8] c"udiv_v8i16_5\00"
declare void @udiv_v8i16_120(ptr, ptr, ptr)
@name.udiv_v8i16_120 = private constant [15 x i8] c"udiv_v8i16_120\00"
declare void @udiv_v8i16_7(ptr, ptr, ptr)
@name.udiv_v8i16_7 = private constant [13 x i8] c"udiv_v8i16_7\00"
declare void @udiv_v8i16_64(ptr, ptr, ptr)
@name.udiv_v8i16_64 = private constant [14 x i8] c"udiv_v8i16_64\00"
declare void @udiv_v8i16_1(ptr, ptr, ptr)
@name.udiv_v8i16_1 = private constant [13 x i8] c"udiv_v8i16_1\00"
declare void @udiv_v8i16_65535(ptr, ptr, ptr)
@name.udiv_v8i16_65535 = private constant [17 x i8] c"udiv_v8i16_65535\00"
declare void @udiv_v8i16_32768(ptr, ptr, ptr)
@name.udiv_v8i16_32768 = private constant [17 x i8] c"udiv_v8i16_32768\00"
declare void @udiv_v4i32_5(ptr, ptr, ptr)
@name.udiv_v4i32_5 = private constant [13 x i8] c"udiv_v4i32_5\00"
declare void @udiv_v4i32_120(ptr, ptr, ptr)
@name.udiv_v4i32_120 = private constant [15 x i8] c"udiv_v4i32_120\00"
declare void @udiv_v4i32_7(ptr, ptr, ptr)
@name.udiv_v4i32_7 = private constant [13 x i8] c"udiv_v4i32_7\00"
declare void @udiv_v4i32_64(ptr, ptr, ptr)
@name.udiv_v4i32_64 = private constant [14 x i8] c"udiv_v4i32_64\00"
declare void @udiv_v4i32_1(ptr, ptr, ptr)
@name.udiv_v4i32_1 = private constant [13 x i8] c"udiv_v4i32_1\00"
declare void @udiv_v4i32_4294967295(ptr, ptr, ptr)
@name.udiv_v4i32_4294967295 = private constant [22 x i8] c"udiv_v4i32_4294967295\00"
declare void @udiv_v4i32_2147483648(ptr, ptr, ptr)
@name.udiv_v4i32_2147483648 = private constant [22 x i8] c"udiv_v4i32_2147483648\00"
declare void @udiv_v32i8_5(ptr, ptr, ptr)
@name.udiv_v32i8_5 = private constant [13 x i8] c"udiv_v32i8_5\00"
declare void @udiv_v32i8_120(ptr, ptr, ptr)
@name.udiv_v32i8_120 = private constant [15 x i8] c"udiv_v32i8_120\00"
declare void @udiv_v16i16_5(ptr, ptr, ptr)
@name.udiv_v16i16_5 = private constant [14 x i8] c"udiv_v16i16_5\00"
declare void @udiv_v16i16_120(ptr, ptr, ptr)
@name.udiv_v16i16_120 = private constant [16 x i8] c"udiv_v16i16_120\00"
declare void @udiv_v8i32_5(ptr, ptr, ptr)
@name.udiv_v8i32_5 = private constant [13 x i8] c"udiv_v8i32_5\00"
declare void @udiv_v8i32_120(ptr, ptr, ptr)
@name.udiv_v8i32_120 = private constant [15 x i8] c"udiv_v8i32_120\00"
declare void @udiv_v8i8_5(ptr, ptr, ptr)
@name.udiv_v8i8_5 = private constant [12 x i8] c"udiv_v8i8_5\00"
declare void @udiv_v8i8_120(ptr, ptr, ptr)
@name.udiv_v8i8_120 = private constant [14 x i8] c"udiv_v8i8_120\00"
declare void @udiv_v4i16_5(ptr, ptr, ptr)
@name.udiv_v4i16_5 = private constant [13 x i8] c"udiv_v4i16_5\00"
declare void @udiv_v4i16_120(ptr, ptr, ptr)
@name.udiv_v4i16_120 = private constant [15 x i8] c"udiv_v4i16_120\00"
declare void @udiv_v2i32_5(ptr, ptr, ptr)
@name.udiv_v2i32_5 = private constant [13 x i8] c"udiv_v2i32_5\00"
declare void @udiv_v2i32_120(ptr, ptr, ptr)
@name.udiv_v2i32_120 = private constant [15 x i8] c"udiv_v2i32_120\00"
declare void @urem_v16i8_5(ptr, ptr, ptr)
@name.urem_v16i8_5 = private constant [13 x i8] c"urem_v16i8_5\00"
declare void @urem_v16i8_120(ptr, ptr, ptr)
@name.urem_v16i8_120 = private constant [15 x i8] c"urem_v16i8_120\00"
declare void @urem_v16i8_7(ptr, ptr, ptr)
@name.urem_v16i8_7 = private constant [13 x i8] c"urem_v16i8_7\00"
declare void @urem_v16i8_64(ptr, ptr, ptr)
@name.urem_v16i8_64 = private constant [14 x i8] c"urem_v16i8_64\00"
declare void @urem_v16i8_1(ptr, ptr, ptr)
@name.urem_v16i8_1 = private constant [13 x i8] c"urem_v16i8_1\00"
declare void @urem_v16i8_255(ptr, ptr, ptr)
@name.urem_v16i8_255 = private constant [15 x i8] c"urem_v16i8_255\00"
declare void @urem_v16i8_128(ptr, ptr, ptr)
@name.urem_v16i8_128 = private constant [15 x i8] c"urem_v16i8_128\00"
declare void @urem_v8i16_5(ptr, ptr, ptr)
@name.urem_v8i16_5 = private constant [13 x i8] c"urem_v8i16_5\00"
declare void @urem_v8i16_120(ptr, ptr, ptr)
@name.urem_v8i16_120 = private constant [15 x i8] c"urem_v8i16_120\00"
declare void @urem_v8i16_7(ptr, ptr, ptr)
@name.urem_v8i16_7 = private constant [13 x i8] c"urem_v8i16_7\00"
declare void @urem_v8i16_64(ptr, ptr, ptr)
@name.urem_v8i16_64 = private constant [14 x i8] c"urem_v8i16_64\00"
declare void @urem_v8i16_1(ptr, ptr, ptr)
@name.urem_v8i16_1 = private constant [13 x i8] c"urem_v8i16_1\00"
declare void @urem_v8i16_65535(ptr, ptr, ptr)
@name.urem_v8i16_65535 = private constant [17 x i8] c"urem_v8i16_65535\00"
declare void @urem_v8i16_32768(ptr, ptr, ptr)
@name.urem_v8i16_32768 = private constant [17 x i8] c"urem_v8i16_32768\00"
declare void @urem_v4i32_5(ptr, ptr, ptr)
@name.urem_v4i32_5 = private constant [13 x i8] c"urem_v4i32_5\00"
declare void @urem_v4i32_120(ptr, ptr, ptr)
@name.urem_v4i32_120 = private constant [15 x i8] c"urem_v4i32_120\00"
declare void @urem_v4i32_7(ptr, ptr, ptr)
@name.urem_v4i32_7 = private constant [13 x i8] c"urem_v4i32_7\00"
declare void @urem_v4i32_64(ptr, ptr, ptr)
@name.urem_v4i32_64 = private constant [14 x i8] c"urem_v4i32_64\00"
declare void @urem_v4i32_1(ptr, ptr, ptr)
@name.urem_v4i32_1 = private constant [13 x i8] c"urem_v4i32_1\00"
declare void @urem_v4i32_4294967295(ptr, ptr, ptr)
@name.urem_v4i32_4294967295 = private constant [22 x i8] c"urem_v4i32_4294967295\00"
declare void @urem_v4i32_2147483648(ptr, ptr, ptr)
@name.urem_v4i32_2147483648 = private constant [22 x i8] c"urem_v4i32_2147483648\00"
declare void @urem_v32i8_5(ptr, ptr, ptr)
@name.urem_v32i8_5 = private constant [13 x i8] c"urem_v32i8_5\00"
declare void @urem_v32i8_120(ptr, ptr, ptr)
@name.urem_v32i8_120 = private constant [15 x i8] c"urem_v32i8_120\00"
declare void @urem_v16i16_5(ptr, ptr, ptr)
@name.urem_v16i16_5 = private constant [14 x i8] c"urem_v16i16_5\00"
declare void @urem_v16i16_120(ptr, ptr, ptr)
@name.urem_v16i16_120 = private constant [16 x i8] c"urem_v16i16_120\00"
declare void @urem_v8i32_5(ptr, ptr, ptr)
@name.urem_v8i32_5 = private constant [13 x i8] c"urem_v8i32_5\00"
declare void @urem_v8i32_120(ptr, ptr, ptr)
@name.urem_v8i32_120 = private constant [15 x i8] c"urem_v8i32_120\00"
declare void @urem_v8i8_5(ptr, ptr, ptr)
@name.urem_v8i8_5 = private constant [12 x i8] c"urem_v8i8_5\00"
declare void @urem_v8i8_120(ptr, ptr, ptr)
@name.urem_v8i8_120 = private constant [14 x i8] c"urem_v8i8_120\00"
declare void @urem_v4i16_5(ptr, ptr, ptr)
@name.urem_v4i16_5 = private constant [13 x i8] c"urem_v4i16_5\00"
declare void @urem_v4i16_120(ptr, ptr, ptr)
@name.urem_v4i16_120 = private constant [15 x i8] c"urem_v4i16_120\00"
declare void @urem_v2i32_5(ptr, ptr, ptr)
@name.urem_v2i32_5 = private constant [13 x i8] c"urem_v2i32_5\00"
declare void @urem_v2i32_120(ptr, ptr, ptr)
@name.urem_v2i32_120 = private constant [15 x i8] c"urem_v2i32_120\00"
declare void @sdiv_v16i8_5(ptr, ptr, ptr)
@name.sdiv_v16i8_5 = private constant [13 x i8] c"sdiv_v16i8_5\00"
declare void @sdiv_v16i8_120(ptr, ptr, ptr)
@name.sdiv_v16i8_120 = private constant [15 x i8] c"sdiv_v16i8_120\00"
declare void @sdiv_v16i8_m7(ptr, ptr, ptr)
@name.sdiv_v16i8_m7 = private constant [14 x i8] c"sdiv_v16i8_m7\00"
declare void @sdiv_v16i8_64(ptr, ptr, ptr)
@name.sdiv_v16i8_64 = private constant [14 x i8] c"sdiv_v16i8_64\00"
declare void @sdiv_v16i8_m1(ptr, ptr, ptr)
@name.sdiv_v16i8_m1 = private constant [14 x i8] c"sdiv_v16i8_m1\00"
declare void @sdiv_v16i8_m128(ptr, ptr, ptr)
@name.sdiv_v16i8_m128 = private constant [16 x i8] c"sdiv_v16i8_m128\00"
declare void @sdiv_v16i8_3(ptr, ptr, ptr)
@name.sdiv_v16i8_3 = private constant [13 x i8] c"sdiv_v16i8_3\00"
declare void @sdiv_v8i16_5(ptr, ptr, ptr)
@name.sdiv_v8i16_5 = private constant [13 x i8] c"sdiv_v8i16_5\00"
declare void @sdiv_v8i16_120(ptr, ptr, ptr)
@name.sdiv_v8i16_120 = private constant [15 x i8] c"sdiv_v8i16_120\00"
declare void @sdiv_v8i16_m7(ptr, ptr, ptr)
@name.sdiv_v8i16_m7 = private constant [14 x i8] c"sdiv_v8i16_m7\00"
declare void @sdiv_v8i16_64(ptr, ptr, ptr)
@name.sdiv_v8i16_64 = private constant [14 x i8] c"sdiv_v8i16_64\00"
declare void @sdiv_v8i16_m1(ptr, ptr, ptr)
@name.sdiv_v8i16_m1 = private constant [14 x i8] c"sdiv_v8i16_m1\00"
declare void @sdiv_v8i16_m32768(ptr, ptr, ptr)
@name.sdiv_v8i16_m32768 = private constant [18 x i8] c"sdiv_v8i16_m32768\00"
declare void @sdiv_v8i16_3(ptr, ptr, ptr)
@name.sdiv_v8i16_3 = private constant [13 x i8] c"sdiv_v8i16_3\00"
declare void @sdiv_v4i32_5(ptr, ptr, ptr)
@name.sdiv_v4i32_5 = private constant [13 x i8] c"sdiv_v4i32_5\00"
declare void @sdiv_v4i32_120(ptr, ptr, ptr)
@name.sdiv_v4i32_120 = private constant [15 x i8] c"sdiv_v4i32_120\00"
declare void @sdiv_v4i32_m7(ptr, ptr, ptr)
@name.sdiv_v4i32_m7 = private constant [14 x i8] c"sdiv_v4i32_m7\00"
declare void @sdiv_v4i32_64(ptr, ptr, ptr)
@name.sdiv_v4i32_64 = private constant [14 x i8] c"sdiv_v4i32_64\00"
declare void @sdiv_v4i32_m1(ptr, ptr, ptr)
@name.sdiv_v4i32_m1 = private constant [14 x i8] c"sdiv_v4i32_m1\00"
declare void @sdiv_v4i32_m2147483648(ptr, ptr, ptr)
@name.sdiv_v4i32_m2147483648 = private constant [23 x i8] c"sdiv_v4i32_m2147483648\00"
declare void @sdiv_v4i32_3(ptr, ptr, ptr)
@name.sdiv_v4i32_3 = private constant [13 x i8] c"sdiv_v4i32_3\00"
declare void @sdiv_v32i8_5(ptr, ptr, ptr)
@name.sdiv_v32i8_5 = private constant [13 x i8] c"sdiv_v32i8_5\00"
declare void @sdiv_v32i8_120(ptr, ptr, ptr)
@name.sdiv_v32i8_120 = private constant [15 x i8] c"sdiv_v32i8_120\00"
declare void @sdiv_v16i16_5(ptr, ptr, ptr)
@name.sdiv_v16i16_5 = private constant [14 x i8] c"sdiv_v16i16_5\00"
declare void @sdiv_v16i16_120(ptr, ptr, ptr)
@name.sdiv_v16i16_120 = private constant [16 x i8] c"sdiv_v16i16_120\00"
declare void @sdiv_v8i32_5(ptr, ptr, ptr)
@name.sdiv_v8i32_5 = private constant [13 x i8] c"sdiv_v8i32_5\00"
declare void @sdiv_v8i32_120(ptr, ptr, ptr)
@name.sdiv_v8i32_120 = private constant [15 x i8] c"sdiv_v8i32_120\00"
declare void @sdiv_v8i8_5(ptr, ptr, ptr)
@name.sdiv_v8i8_5 = private constant [12 x i8] c"sdiv_v8i8_5\00"
declare void @sdiv_v8i8_120(ptr, ptr, ptr)
@name.sdiv_v8i8_120 = private constant [14 x i8] c"sdiv_v8i8_120\00"
declare void @sdiv_v4i16_5(ptr, ptr, ptr)
@name.sdiv_v4i16_5 = private constant [13 x i8] c"sdiv_v4i16_5\00"
declare void @sdiv_v4i16_120(ptr, ptr, ptr)
@name.sdiv_v4i16_120 = private constant [15 x i8] c"sdiv_v4i16_120\00"
declare void @sdiv_v2i32_5(ptr, ptr, ptr)
@name.sdiv_v2i32_5 = private constant [13 x i8] c"sdiv_v2i32_5\00"
declare void @sdiv_v2i32_120(ptr, ptr, ptr)
@name.sdiv_v2i32_120 = private constant [15 x i8] c"sdiv_v2i32_120\00"
declare void @srem_v16i8_5(ptr, ptr, ptr)
@name.srem_v16i8_5 = private constant [13 x i8] c"srem_v16i8_5\00"
declare void @srem_v16i8_120(ptr, ptr, ptr)
@name.srem_v16i8_120 = private constant [15 x i8] c"srem_v16i8_120\00"
declare void @srem_v16i8_m7(ptr, ptr, ptr)
@name.srem_v16i8_m7 = private constant [14 x i8] c"srem_v16i8_m7\00"
declare void @srem_v16i8_64(ptr, ptr, ptr)
@name.srem_v16i8_64 = private constant [14 x i8] c"srem_v16i8_64\00"
declare void @srem_v16i8_m1(ptr, ptr, ptr)
@name.srem_v16i8_m1 = private constant [14 x i8] c"srem_v16i8_m1\00"
declare void @srem_v16i8_m128(ptr, ptr, ptr)
@name.srem_v16i8_m128 = private constant [16 x i8] c"srem_v16i8_m128\00"
declare void @srem_v16i8_3(ptr, ptr, ptr)
@name.srem_v16i8_3 = private constant [13 x i8] c"srem_v16i8_3\00"
declare void @srem_v8i16_5(ptr, ptr, ptr)
@name.srem_v8i16_5 = private constant [13 x i8] c"srem_v8i16_5\00"
declare void @srem_v8i16_120(ptr, ptr, ptr)
@name.srem_v8i16_120 = private constant [15 x i8] c"srem_v8i16_120\00"
declare void @srem_v8i16_m7(ptr, ptr, ptr)
@name.srem_v8i16_m7 = private constant [14 x i8] c"srem_v8i16_m7\00"
declare void @srem_v8i16_64(ptr, ptr, ptr)
@name.srem_v8i16_64 = private constant [14 x i8] c"srem_v8i16_64\00"
declare void @srem_v8i16_m1(ptr, ptr, ptr)
@name.srem_v8i16_m1 = private constant [14 x i8] c"srem_v8i16_m1\00"
declare void @srem_v8i16_m32768(ptr, ptr, ptr)
@name.srem_v8i16_m32768 = private constant [18 x i8] c"srem_v8i16_m32768\00"
declare void @srem_v8i16_3(ptr, ptr, ptr)
@name.srem_v8i16_3 = private constant [13 x i8] c"srem_v8i16_3\00"
declare void @srem_v4i32_5(ptr, ptr, ptr)
@name.srem_v4i32_5 = private constant [13 x i8] c"srem_v4i32_5\00"
declare void @srem_v4i32_120(ptr, ptr, ptr)
@name.srem_v4i32_120 = private constant [15 x i8] c"srem_v4i32_120\00"
declare void @srem_v4i32_m7(ptr, ptr, ptr)
@name.srem_v4i32_m7 = private constant [14 x i8] c"srem_v4i32_m7\00"
declare void @srem_v4i32_64(ptr, ptr, ptr)
@name.srem_v4i32_64 = private constant [14 x i8] c"srem_v4i32_64\00"
declare void @srem_v4i32_m1(ptr, ptr, ptr)
@name.srem_v4i32_m1 = private constant [14 x i8] c"srem_v4i32_m1\00"
declare void @srem_v4i32_m2147483648(ptr, ptr, ptr)
@name.srem_v4i32_m2147483648 = private constant [23 x i8] c"srem_v4i32_m2147483648\00"
declare void @srem_v4i32_3(ptr, ptr, ptr)
@name.srem_v4i32_3 = private constant [13 x i8] c"srem_v4i32_3\00"
declare void @srem_v32i8_5(ptr, ptr, ptr)
@name.srem_v32i8_5 = private constant [13 x i8] c"srem_v32i8_5\00"
declare void @srem_v32i8_120(ptr, ptr, ptr)
@name.srem_v32i8_120 = private constant [15 x i8] c"srem_v32i8_120\00"
declare void @srem_v16i16_5(ptr, ptr, ptr)
@name.srem_v16i16_5 = private constant [14 x i8] c"srem_v16i16_5\00"
declare void @srem_v16i16_120(ptr, ptr, ptr)
@name.srem_v16i16_120 = private constant [16 x i8] c"srem_v16i16_120\00"
declare void @srem_v8i32_5(ptr, ptr, ptr)
@name.srem_v8i32_5 = private constant [13 x i8] c"srem_v8i32_5\00"
declare void @srem_v8i32_120(ptr, ptr, ptr)
@name.srem_v8i32_120 = private constant [15 x i8] c"srem_v8i32_120\00"
declare void @srem_v8i8_5(ptr, ptr, ptr)
@name.srem_v8i8_5 = private constant [12 x i8] c"srem_v8i8_5\00"
declare void @srem_v8i8_120(ptr, ptr, ptr)
@name.srem_v8i8_120 = private constant [14 x i8] c"srem_v8i8_120\00"
declare void @srem_v4i16_5(ptr, ptr, ptr)
@name.srem_v4i16_5 = private constant [13 x i8] c"srem_v4i16_5\00"
declare void @srem_v4i16_120(ptr, ptr, ptr)
@name.srem_v4i16_120 = private constant [15 x i8] c"srem_v4i16_120\00"
declare void @srem_v2i32_5(ptr, ptr, ptr)
@name.srem_v2i32_5 = private constant [13 x i8] c"srem_v2i32_5\00"
declare void @srem_v2i32_120(ptr, ptr, ptr)
@name.srem_v2i32_120 = private constant [15 x i8] c"srem_v2i32_120\00"

; Iteration n < 256: byte j is n + 37 j, every byte value in every lane.
; Then the extremes of bytes, words and dwords; then pseudo-random bytes.
define i64 @fill(i64 %seed, i32 %n) {
entry:
  %small = icmp ult i32 %n, 256
  br i1 %small, label %bytes, label %more
bytes:
  %j = phi i64 [ 0, %entry ], [ %j.next, %bytes ]
  %n64 = zext i32 %n to i64
  %step = mul i64 %j, 37
  %b64 = add i64 %n64, %step
  %b = trunc i64 %b64 to i8
  %pb = getelementptr i8, ptr @in, i64 %j
  store i8 %b, ptr %pb
  %j.next = add i64 %j, 1
  %bmore = icmp ult i64 %j.next, 256
  br i1 %bmore, label %bytes, label %done
more:
  %k = sub i32 %n, 256
  %special = icmp ult i32 %k, 6
  br i1 %special, label %fixed, label %loop
fixed:
  %i2 = phi i64 [ 0, %more ], [ %i2.next, %fixed ]
  %k64 = zext i32 %k to i64
  %pe = getelementptr i64, ptr @extremes, i64 %k64
  %e = load i64, ptr %pe
  %pf = getelementptr i64, ptr @in, i64 %i2
  store i64 %e, ptr %pf
  %i2.next = add i64 %i2, 1
  %fmore = icmp ult i64 %i2.next, 32
  br i1 %fmore, label %fixed, label %done
loop:
  %i = phi i64 [ 0, %more ], [ %i.next, %loop ]
  %s = phi i64 [ %seed, %more ], [ %s3, %loop ]
  %x1 = shl i64 %s, 13
  %s1 = xor i64 %s, %x1
  %x2 = lshr i64 %s1, 7
  %s2 = xor i64 %s1, %x2
  %x3 = shl i64 %s2, 17
  %s3 = xor i64 %s2, %x3
  %p = getelementptr i64, ptr @in, i64 %i
  store i64 %s3, ptr %p
  %i.next = add i64 %i, 1
  %lmore = icmp ult i64 %i.next, 32
  br i1 %lmore, label %loop, label %done
done:
  %seed.next = phi i64 [ %seed, %bytes ], [ %seed, %fixed ], [ %s3, %loop ]
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 256, i1 false)
  ret i64 %seed.next
}

declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

define i64 @hash(i64 %h0) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %h = phi i64 [ %h0, %entry ], [ %h2, %loop ]
  %p = getelementptr i64, ptr @out, i64 %i
  %v = load i64, ptr %p
  %h1 = xor i64 %h, %v
  %h2 = mul i64 %h1, 1099511628211
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 32
  br i1 %more, label %loop, label %done
done:
  ret i64 %h2
}

define void @run(ptr %f, ptr %name) {
entry:
  br label %loop
loop:
  %n = phi i32 [ 0, %entry ], [ %n.next, %loop ]
  %seed = phi i64 [ 88172645463325252, %entry ], [ %seed.next, %loop ]
  %h = phi i64 [ -3750763034362895579, %entry ], [ %h.next, %loop ]
  %seed.next = call i64 @fill(i64 %seed, i32 %n)
  call void %f(ptr @in, ptr @in2, ptr @out)
  %h.next = call i64 @hash(i64 %h)
  %n.next = add i32 %n, 1
  %more = icmp ult i32 %n.next, 1000
  br i1 %more, label %loop, label %done
done:
  %r = call i32 (ptr, ...) @printf(ptr @format, ptr %name, i64 %h.next)
  ret void
}

define i32 @main() {
  call void @run(ptr @udiv_v16i8_5, ptr @name.udiv_v16i8_5)
  call void @run(ptr @udiv_v16i8_120, ptr @name.udiv_v16i8_120)
  call void @run(ptr @udiv_v16i8_7, ptr @name.udiv_v16i8_7)
  call void @run(ptr @udiv_v16i8_64, ptr @name.udiv_v16i8_64)
  call void @run(ptr @udiv_v16i8_1, ptr @name.udiv_v16i8_1)
  call void @run(ptr @udiv_v16i8_255, ptr @name.udiv_v16i8_255)
  call void @run(ptr @udiv_v16i8_128, ptr @name.udiv_v16i8_128)
  call void @run(ptr @udiv_v8i16_5, ptr @name.udiv_v8i16_5)
  call void @run(ptr @udiv_v8i16_120, ptr @name.udiv_v8i16_120)
  call void @run(ptr @udiv_v8i16_7, ptr @name.udiv_v8i16_7)
  call void @run(ptr @udiv_v8i16_64, ptr @name.udiv_v8i16_64)
  call void @run(ptr @udiv_v8i16_1, ptr @name.udiv_v8i16_1)
  call void @run(ptr @udiv_v8i16_65535, ptr @name.udiv_v8i16_65535)
  call void @run(ptr @udiv_v8i16_32768, ptr @name.udiv_v8i16_32768)
  call void @run(ptr @udiv_v4i32_5, ptr @name.udiv_v4i32_5)
  call void @run(ptr @udiv_v4i32_120, ptr @name.udiv_v4i32_120)
  call void @run(ptr @udiv_v4i32_7, ptr @name.udiv_v4i32_7)
  call void @run(ptr @udiv_v4i32_64, ptr @name.udiv_v4i32_64)
  call void @run(ptr @udiv_v4i32_1, ptr @name.udiv_v4i32_1)
  call void @run(ptr @udiv_v4i32_4294967295, ptr @name.udiv_v4i32_4294967295)
  call void @run(ptr @udiv_v4i32_2147483648, ptr @name.udiv_v4i32_2147483648)
  call void @run(ptr @udiv_v32i8_5, ptr @name.udiv_v32i8_5)
  call void @run(ptr @udiv_v32i8_120, ptr @name.udiv_v32i8_120)
  call void @run(ptr @udiv_v16i16_5, ptr @name.udiv_v16i16_5)
  call void @run(ptr @udiv_v16i16_120, ptr @name.udiv_v16i16_120)
  call void @run(ptr @udiv_v8i32_5, ptr @name.udiv_v8i32_5)
  call void @run(ptr @udiv_v8i32_120, ptr @name.udiv_v8i32_120)
  call void @run(ptr @udiv_v8i8_5, ptr @name.udiv_v8i8_5)
  call void @run(ptr @udiv_v8i8_120, ptr @name.udiv_v8i8_120)
  call void @run(ptr @udiv_v4i16_5, ptr @name.udiv_v4i16_5)
  call void @run(ptr @udiv_v4i16_120, ptr @name.udiv_v4i16_120)
  call void @run(ptr @udiv_v2i32_5, ptr @name.udiv_v2i32_5)
  call void @run(ptr @udiv_v2i32_120, ptr @name.udiv_v2i32_120)
  call void @run(ptr @urem_v16i8_5, ptr @name.urem_v16i8_5)
  call void @run(ptr @urem_v16i8_120, ptr @name.urem_v16i8_120)
  call void @run(ptr @urem_v16i8_7, ptr @name.urem_v16i8_7)
  call void @run(ptr @urem_v16i8_64, ptr @name.urem_v16i8_64)
  call void @run(ptr @urem_v16i8_1, ptr @name.urem_v16i8_1)
  call void @run(ptr @urem_v16i8_255, ptr @name.urem_v16i8_255)
  call void @run(ptr @urem_v16i8_128, ptr @name.urem_v16i8_128)
  call void @run(ptr @urem_v8i16_5, ptr @name.urem_v8i16_5)
  call void @run(ptr @urem_v8i16_120, ptr @name.urem_v8i16_120)
  call void @run(ptr @urem_v8i16_7, ptr @name.urem_v8i16_7)
  call void @run(ptr @urem_v8i16_64, ptr @name.urem_v8i16_64)
  call void @run(ptr @urem_v8i16_1, ptr @name.urem_v8i16_1)
  call void @run(ptr @urem_v8i16_65535, ptr @name.urem_v8i16_65535)
  call void @run(ptr @urem_v8i16_32768, ptr @name.urem_v8i16_32768)
  call void @run(ptr @urem_v4i32_5, ptr @name.urem_v4i32_5)
  call void @run(ptr @urem_v4i32_120, ptr @name.urem_v4i32_120)
  call void @run(ptr @urem_v4i32_7, ptr @name.urem_v4i32_7)
  call void @run(ptr @urem_v4i32_64, ptr @name.urem_v4i32_64)
  call void @run(ptr @urem_v4i32_1, ptr @name.urem_v4i32_1)
  call void @run(ptr @urem_v4i32_4294967295, ptr @name.urem_v4i32_4294967295)
  call void @run(ptr @urem_v4i32_2147483648, ptr @name.urem_v4i32_2147483648)
  call void @run(ptr @urem_v32i8_5, ptr @name.urem_v32i8_5)
  call void @run(ptr @urem_v32i8_120, ptr @name.urem_v32i8_120)
  call void @run(ptr @urem_v16i16_5, ptr @name.urem_v16i16_5)
  call void @run(ptr @urem_v16i16_120, ptr @name.urem_v16i16_120)
  call void @run(ptr @urem_v8i32_5, ptr @name.urem_v8i32_5)
  call void @run(ptr @urem_v8i32_120, ptr @name.urem_v8i32_120)
  call void @run(ptr @urem_v8i8_5, ptr @name.urem_v8i8_5)
  call void @run(ptr @urem_v8i8_120, ptr @name.urem_v8i8_120)
  call void @run(ptr @urem_v4i16_5, ptr @name.urem_v4i16_5)
  call void @run(ptr @urem_v4i16_120, ptr @name.urem_v4i16_120)
  call void @run(ptr @urem_v2i32_5, ptr @name.urem_v2i32_5)
  call void @run(ptr @urem_v2i32_120, ptr @name.urem_v2i32_120)
  call void @run(ptr @sdiv_v16i8_5, ptr @name.sdiv_v16i8_5)
  call void @run(ptr @sdiv_v16i8_120, ptr @name.sdiv_v16i8_120)
  call void @run(ptr @sdiv_v16i8_m7, ptr @name.sdiv_v16i8_m7)
  call void @run(ptr @sdiv_v16i8_64, ptr @name.sdiv_v16i8_64)
  call void @run(ptr @sdiv_v16i8_m1, ptr @name.sdiv_v16i8_m1)
  call void @run(ptr @sdiv_v16i8_m128, ptr @name.sdiv_v16i8_m128)
  call void @run(ptr @sdiv_v16i8_3, ptr @name.sdiv_v16i8_3)
  call void @run(ptr @sdiv_v8i16_5, ptr @name.sdiv_v8i16_5)
  call void @run(ptr @sdiv_v8i16_120, ptr @name.sdiv_v8i16_120)
  call void @run(ptr @sdiv_v8i16_m7, ptr @name.sdiv_v8i16_m7)
  call void @run(ptr @sdiv_v8i16_64, ptr @name.sdiv_v8i16_64)
  call void @run(ptr @sdiv_v8i16_m1, ptr @name.sdiv_v8i16_m1)
  call void @run(ptr @sdiv_v8i16_m32768, ptr @name.sdiv_v8i16_m32768)
  call void @run(ptr @sdiv_v8i16_3, ptr @name.sdiv_v8i16_3)
  call void @run(ptr @sdiv_v4i32_5, ptr @name.sdiv_v4i32_5)
  call void @run(ptr @sdiv_v4i32_120, ptr @name.sdiv_v4i32_120)
  call void @run(ptr @sdiv_v4i32_m7, ptr @name.sdiv_v4i32_m7)
  call void @run(ptr @sdiv_v4i32_64, ptr @name.sdiv_v4i32_64)
  call void @run(ptr @sdiv_v4i32_m1, ptr @name.sdiv_v4i32_m1)
  call void @run(ptr @sdiv_v4i32_m2147483648, ptr @name.sdiv_v4i32_m2147483648)
  call void @run(ptr @sdiv_v4i32_3, ptr @name.sdiv_v4i32_3)
  call void @run(ptr @sdiv_v32i8_5, ptr @name.sdiv_v32i8_5)
  call void @run(ptr @sdiv_v32i8_120, ptr @name.sdiv_v32i8_120)
  call void @run(ptr @sdiv_v16i16_5, ptr @name.sdiv_v16i16_5)
  call void @run(ptr @sdiv_v16i16_120, ptr @name.sdiv_v16i16_120)
  call void @run(ptr @sdiv_v8i32_5, ptr @name.sdiv_v8i32_5)
  call void @run(ptr @sdiv_v8i32_120, ptr @name.sdiv_v8i32_120)
  call void @run(ptr @sdiv_v8i8_5, ptr @name.sdiv_v8i8_5)
  call void @run(ptr @sdiv_v8i8_120, ptr @name.sdiv_v8i8_120)
  call void @run(ptr @sdiv_v4i16_5, ptr @name.sdiv_v4i16_5)
  call void @run(ptr @sdiv_v4i16_120, ptr @name.sdiv_v4i16_120)
  call void @run(ptr @sdiv_v2i32_5, ptr @name.sdiv_v2i32_5)
  call void @run(ptr @sdiv_v2i32_120, ptr @name.sdiv_v2i32_120)
  call void @run(ptr @srem_v16i8_5, ptr @name.srem_v16i8_5)
  call void @run(ptr @srem_v16i8_120, ptr @name.srem_v16i8_120)
  call void @run(ptr @srem_v16i8_m7, ptr @name.srem_v16i8_m7)
  call void @run(ptr @srem_v16i8_64, ptr @name.srem_v16i8_64)
  call void @run(ptr @srem_v16i8_m1, ptr @name.srem_v16i8_m1)
  call void @run(ptr @srem_v16i8_m128, ptr @name.srem_v16i8_m128)
  call void @run(ptr @srem_v16i8_3, ptr @name.srem_v16i8_3)
  call void @run(ptr @srem_v8i16_5, ptr @name.srem_v8i16_5)
  call void @run(ptr @srem_v8i16_120, ptr @name.srem_v8i16_120)
  call void @run(ptr @srem_v8i16_m7, ptr @name.srem_v8i16_m7)
  call void @run(ptr @srem_v8i16_64, ptr @name.srem_v8i16_64)
  call void @run(ptr @srem_v8i16_m1, ptr @name.srem_v8i16_m1)
  call void @run(ptr @srem_v8i16_m32768, ptr @name.srem_v8i16_m32768)
  call void @run(ptr @srem_v8i16_3, ptr @name.srem_v8i16_3)
  call void @run(ptr @srem_v4i32_5, ptr @name.srem_v4i32_5)
  call void @run(ptr @srem_v4i32_120, ptr @name.srem_v4i32_120)
  call void @run(ptr @srem_v4i32_m7, ptr @name.srem_v4i32_m7)
  call void @run(ptr @srem_v4i32_64, ptr @name.srem_v4i32_64)
  call void @run(ptr @srem_v4i32_m1, ptr @name.srem_v4i32_m1)
  call void @run(ptr @srem_v4i32_m2147483648, ptr @name.srem_v4i32_m2147483648)
  call void @run(ptr @srem_v4i32_3, ptr @name.srem_v4i32_3)
  call void @run(ptr @srem_v32i8_5, ptr @name.srem_v32i8_5)
  call void @run(ptr @srem_v32i8_120, ptr @name.srem_v32i8_120)
  call void @run(ptr @srem_v16i16_5, ptr @name.srem_v16i16_5)
  call void @run(ptr @srem_v16i16_120, ptr @name.srem_v16i16_120)
  call void @run(ptr @srem_v8i32_5, ptr @name.srem_v8i32_5)
  call void @run(ptr @srem_v8i32_120, ptr @name.srem_v8i32_120)
  call void @run(ptr @srem_v8i8_5, ptr @name.srem_v8i8_5)
  call void @run(ptr @srem_v8i8_120, ptr @name.srem_v8i8_120)
  call void @run(ptr @srem_v4i16_5, ptr @name.srem_v4i16_5)
  call void @run(ptr @srem_v4i16_120, ptr @name.srem_v4i16_120)
  call void @run(ptr @srem_v2i32_5, ptr @name.srem_v2i32_5)
  call void @run(ptr @srem_v2i32_120, ptr @name.srem_v2i32_120)
  ret i32 0
}
