target triple = "x86_64-unknown-linux-gnu"

@trunc64_32.in = private constant <2 x i64> <i64 18446744073709551615, i64 2147483648>, align 16

define i1 @trunc64_32() #0 {
  %v = load <2 x i64>, ptr @trunc64_32.in, align 16
  %r = trunc <2 x i64> %v to <2 x i32>
  %e0 = extractelement <2 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 4294967295
  %e1 = extractelement <2 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 2147483648
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@trunc64_16.in = private constant <2 x i64> <i64 18446744073709551615, i64 32768>, align 16

define i1 @trunc64_16() #0 {
  %v = load <2 x i64>, ptr @trunc64_16.in, align 16
  %r = trunc <2 x i64> %v to <2 x i16>
  %e0 = extractelement <2 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 65535
  %e1 = extractelement <2 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 32768
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@trunc32_16.in = private constant <4 x i32> <i32 4294967295, i32 32768, i32 65543, i32 65535>, align 16

define i1 @trunc32_16() #0 {
  %v = load <4 x i32>, ptr @trunc32_16.in, align 16
  %r = trunc <4 x i32> %v to <4 x i16>
  %e0 = extractelement <4 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 65535
  %e1 = extractelement <4 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 32768
  %e2 = extractelement <4 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 7
  %e3 = extractelement <4 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 65535
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@trunc32_8.in = private constant <4 x i32> <i32 4294967295, i32 128, i32 263, i32 255>, align 16

define i1 @trunc32_8() #0 {
  %v = load <4 x i32>, ptr @trunc32_8.in, align 16
  %r = trunc <4 x i32> %v to <4 x i8>
  %e0 = extractelement <4 x i8> %r, i32 0
  %ok0 = icmp eq i8 %e0, 255
  %e1 = extractelement <4 x i8> %r, i32 1
  %ok1 = icmp eq i8 %e1, 128
  %e2 = extractelement <4 x i8> %r, i32 2
  %ok2 = icmp eq i8 %e2, 7
  %e3 = extractelement <4 x i8> %r, i32 3
  %ok3 = icmp eq i8 %e3, 255
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@trunc16_8.in = private constant <8 x i16> <i16 65535, i16 128, i16 263, i16 255, i16 0, i16 12345, i16 128, i16 127>, align 16

define i1 @trunc16_8() #0 {
  %v = load <8 x i16>, ptr @trunc16_8.in, align 16
  %r = trunc <8 x i16> %v to <8 x i8>
  %e0 = extractelement <8 x i8> %r, i32 0
  %ok0 = icmp eq i8 %e0, 255
  %e1 = extractelement <8 x i8> %r, i32 1
  %ok1 = icmp eq i8 %e1, 128
  %e2 = extractelement <8 x i8> %r, i32 2
  %ok2 = icmp eq i8 %e2, 7
  %e3 = extractelement <8 x i8> %r, i32 3
  %ok3 = icmp eq i8 %e3, 255
  %e4 = extractelement <8 x i8> %r, i32 4
  %ok4 = icmp eq i8 %e4, 0
  %e5 = extractelement <8 x i8> %r, i32 5
  %ok5 = icmp eq i8 %e5, 57
  %e6 = extractelement <8 x i8> %r, i32 6
  %ok6 = icmp eq i8 %e6, 128
  %e7 = extractelement <8 x i8> %r, i32 7
  %ok7 = icmp eq i8 %e7, 127
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@zext8_16.in = private constant <8 x i8> <i8 255, i8 128, i8 127, i8 0, i8 1, i8 7, i8 128, i8 126>, align 16

define i1 @zext8_16() #0 {
  %v = load <8 x i8>, ptr @zext8_16.in, align 16
  %r = zext <8 x i8> %v to <8 x i16>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 255
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 128
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 127
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 1
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 7
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, 128
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 126
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@sext8_16.in = private constant <8 x i8> <i8 255, i8 128, i8 127, i8 0, i8 1, i8 7, i8 128, i8 126>, align 16

define i1 @sext8_16() #0 {
  %v = load <8 x i8>, ptr @sext8_16.in, align 16
  %r = sext <8 x i8> %v to <8 x i16>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, -1
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, -128
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 127
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 1
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 7
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, -128
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 126
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@zext8_32.in = private constant <4 x i8> <i8 255, i8 128, i8 127, i8 0>, align 16

define i1 @zext8_32() #0 {
  %v = load <4 x i8>, ptr @zext8_32.in, align 16
  %r = zext <4 x i8> %v to <4 x i32>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 255
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 128
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 127
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@sext8_32.in = private constant <4 x i8> <i8 255, i8 128, i8 127, i8 0>, align 16

define i1 @sext8_32() #0 {
  %v = load <4 x i8>, ptr @sext8_32.in, align 16
  %r = sext <4 x i8> %v to <4 x i32>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, -1
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, -128
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 127
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@zext16_32.in = private constant <4 x i16> <i16 65535, i16 32768, i16 32767, i16 0>, align 16

define i1 @zext16_32() #0 {
  %v = load <4 x i16>, ptr @zext16_32.in, align 16
  %r = zext <4 x i16> %v to <4 x i32>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 65535
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 32768
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 32767
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@sext16_32.in = private constant <4 x i16> <i16 65535, i16 32768, i16 32767, i16 0>, align 16

define i1 @sext16_32() #0 {
  %v = load <4 x i16>, ptr @sext16_32.in, align 16
  %r = sext <4 x i16> %v to <4 x i32>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, -1
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, -32768
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 32767
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@zext16_64.in = private constant <2 x i16> <i16 65535, i16 32768>, align 16

define i1 @zext16_64() #0 {
  %v = load <2 x i16>, ptr @zext16_64.in, align 16
  %r = zext <2 x i16> %v to <2 x i64>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 65535
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 32768
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@sext16_64.in = private constant <2 x i16> <i16 65535, i16 32768>, align 16

define i1 @sext16_64() #0 {
  %v = load <2 x i16>, ptr @sext16_64.in, align 16
  %r = sext <2 x i16> %v to <2 x i64>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, -1
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, -32768
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@zext32_64.in = private constant <2 x i32> <i32 4294967295, i32 2147483648>, align 16

define i1 @zext32_64() #0 {
  %v = load <2 x i32>, ptr @zext32_64.in, align 16
  %r = zext <2 x i32> %v to <2 x i64>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 4294967295
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 2147483648
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@sext32_64.in = private constant <2 x i32> <i32 4294967295, i32 2147483648>, align 16

define i1 @sext32_64() #0 {
  %v = load <2 x i32>, ptr @sext32_64.in, align 16
  %r = sext <2 x i32> %v to <2 x i64>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, -1
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, -2147483648
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@mul1.in = private constant <1 x i32> <i32 4294967295>, align 16

define i1 @mul1() #0 {
  %v = load <1 x i32>, ptr @mul1.in, align 16
  %r = mul <1 x i32> %v, <i32 17>
  %e0 = extractelement <1 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 4294967279
  ret i1 %ok0
}

@mul2.in = private constant <2 x i32> <i32 4294967295, i32 2147483649>, align 16

define i1 @mul2() #0 {
  %v = load <2 x i32>, ptr @mul2.in, align 16
  %r = mul <2 x i32> %v, <i32 17, i32 4275878552>
  %e0 = extractelement <2 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 4294967279
  %e1 = extractelement <2 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 4275878552
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@mul4.in = private constant <4 x i32> <i32 4294967295, i32 2147483649, i32 305419896, i32 2882400001>, align 16

define i1 @mul4() #0 {
  %v = load <4 x i32>, ptr @mul4.in, align 16
  %r = mul <4 x i32> %v, <i32 17, i32 4275878552, i32 65537, i32 2271560481>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 4294967279
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 4275878552
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 1756124792
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 3716026913
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@mul64x1.in = private constant <1 x i64> <i64 18446744073709551615>, align 16

define i1 @mul64x1() #0 {
  %v = load <1 x i64>, ptr @mul64x1.in, align 16
  %r = mul <1 x i64> %v, <i64 18364758544493064720>
  %e0 = extractelement <1 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 81985529216486896
  ret i1 %ok0
}

@mul64x2.in = private constant <2 x i64> <i64 18446744073709551615, i64 1311768467750121217>, align 16

define i1 @mul64x2() #0 {
  %v = load <2 x i64>, ptr @mul64x2.in, align 16
  %r = mul <2 x i64> %v, <i64 18364758544493064720, i64 9756277977086449272>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 81985529216486896
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 552400188023922296
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@shl16_0.in = private constant <8 x i16> <i16 65535, i16 32768, i16 32767, i16 0, i16 1, i16 17, i16 65, i16 37>, align 16

define i1 @shl16_0() #0 {
  %v = load <8 x i16>, ptr @shl16_0.in, align 16
  %r = shl <8 x i16> %v, <i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 65535
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 32768
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 32767
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 1
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 17
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, 65
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 37
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@shl16_1.in = private constant <8 x i16> <i16 65535, i16 32768, i16 32767, i16 0, i16 1, i16 17, i16 65, i16 37>, align 16

define i1 @shl16_1() #0 {
  %v = load <8 x i16>, ptr @shl16_1.in, align 16
  %r = shl <8 x i16> %v, <i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 65534
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 0
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 65534
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 2
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 34
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, 130
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 74
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@shl16_15.in = private constant <8 x i16> <i16 65535, i16 32768, i16 32767, i16 0, i16 1, i16 17, i16 65, i16 37>, align 16

define i1 @shl16_15() #0 {
  %v = load <8 x i16>, ptr @shl16_15.in, align 16
  %r = shl <8 x i16> %v, <i16 15, i16 15, i16 15, i16 15, i16 15, i16 15, i16 15, i16 15>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 32768
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 0
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 32768
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 32768
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 32768
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, 32768
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 32768
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@lshr16_0.in = private constant <8 x i16> <i16 65535, i16 32768, i16 32767, i16 0, i16 1, i16 17, i16 65, i16 37>, align 16

define i1 @lshr16_0() #0 {
  %v = load <8 x i16>, ptr @lshr16_0.in, align 16
  %r = lshr <8 x i16> %v, <i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 65535
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 32768
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 32767
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 1
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 17
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, 65
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 37
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@lshr16_1.in = private constant <8 x i16> <i16 65535, i16 32768, i16 32767, i16 0, i16 1, i16 17, i16 65, i16 37>, align 16

define i1 @lshr16_1() #0 {
  %v = load <8 x i16>, ptr @lshr16_1.in, align 16
  %r = lshr <8 x i16> %v, <i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 32767
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 16384
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 16383
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 0
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 8
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, 32
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 18
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@lshr16_15.in = private constant <8 x i16> <i16 65535, i16 32768, i16 32767, i16 0, i16 1, i16 17, i16 65, i16 37>, align 16

define i1 @lshr16_15() #0 {
  %v = load <8 x i16>, ptr @lshr16_15.in, align 16
  %r = lshr <8 x i16> %v, <i16 15, i16 15, i16 15, i16 15, i16 15, i16 15, i16 15, i16 15>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 1
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 1
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 0
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 0
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 0
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, 0
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@ashr16_0.in = private constant <8 x i16> <i16 65535, i16 32768, i16 32767, i16 0, i16 1, i16 17, i16 65, i16 37>, align 16

define i1 @ashr16_0() #0 {
  %v = load <8 x i16>, ptr @ashr16_0.in, align 16
  %r = ashr <8 x i16> %v, <i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 65535
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 32768
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 32767
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 1
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 17
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, 65
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 37
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@ashr16_1.in = private constant <8 x i16> <i16 65535, i16 32768, i16 32767, i16 0, i16 1, i16 17, i16 65, i16 37>, align 16

define i1 @ashr16_1() #0 {
  %v = load <8 x i16>, ptr @ashr16_1.in, align 16
  %r = ashr <8 x i16> %v, <i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 65535
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 49152
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 16383
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 0
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 8
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, 32
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 18
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@ashr16_15.in = private constant <8 x i16> <i16 65535, i16 32768, i16 32767, i16 0, i16 1, i16 17, i16 65, i16 37>, align 16

define i1 @ashr16_15() #0 {
  %v = load <8 x i16>, ptr @ashr16_15.in, align 16
  %r = ashr <8 x i16> %v, <i16 15, i16 15, i16 15, i16 15, i16 15, i16 15, i16 15, i16 15>
  %e0 = extractelement <8 x i16> %r, i32 0
  %ok0 = icmp eq i16 %e0, 65535
  %e1 = extractelement <8 x i16> %r, i32 1
  %ok1 = icmp eq i16 %e1, 65535
  %e2 = extractelement <8 x i16> %r, i32 2
  %ok2 = icmp eq i16 %e2, 0
  %e3 = extractelement <8 x i16> %r, i32 3
  %ok3 = icmp eq i16 %e3, 0
  %e4 = extractelement <8 x i16> %r, i32 4
  %ok4 = icmp eq i16 %e4, 0
  %e5 = extractelement <8 x i16> %r, i32 5
  %ok5 = icmp eq i16 %e5, 0
  %e6 = extractelement <8 x i16> %r, i32 6
  %ok6 = icmp eq i16 %e6, 0
  %e7 = extractelement <8 x i16> %r, i32 7
  %ok7 = icmp eq i16 %e7, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  %a4 = and i1 %a3, %ok4
  %a5 = and i1 %a4, %ok5
  %a6 = and i1 %a5, %ok6
  %a7 = and i1 %a6, %ok7
  ret i1 %a7
}

@shl32_0.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 2147483647, i32 0>, align 16

define i1 @shl32_0() #0 {
  %v = load <4 x i32>, ptr @shl32_0.in, align 16
  %r = shl <4 x i32> %v, <i32 0, i32 0, i32 0, i32 0>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 4294967295
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 2147483648
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 2147483647
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@shl32_1.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 2147483647, i32 0>, align 16

define i1 @shl32_1() #0 {
  %v = load <4 x i32>, ptr @shl32_1.in, align 16
  %r = shl <4 x i32> %v, <i32 1, i32 1, i32 1, i32 1>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 4294967294
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 0
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 4294967294
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@shl32_31.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 2147483647, i32 0>, align 16

define i1 @shl32_31() #0 {
  %v = load <4 x i32>, ptr @shl32_31.in, align 16
  %r = shl <4 x i32> %v, <i32 31, i32 31, i32 31, i32 31>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 2147483648
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 0
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 2147483648
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@lshr32_0.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 2147483647, i32 0>, align 16

define i1 @lshr32_0() #0 {
  %v = load <4 x i32>, ptr @lshr32_0.in, align 16
  %r = lshr <4 x i32> %v, <i32 0, i32 0, i32 0, i32 0>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 4294967295
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 2147483648
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 2147483647
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@lshr32_1.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 2147483647, i32 0>, align 16

define i1 @lshr32_1() #0 {
  %v = load <4 x i32>, ptr @lshr32_1.in, align 16
  %r = lshr <4 x i32> %v, <i32 1, i32 1, i32 1, i32 1>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 2147483647
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 1073741824
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 1073741823
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@lshr32_31.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 2147483647, i32 0>, align 16

define i1 @lshr32_31() #0 {
  %v = load <4 x i32>, ptr @lshr32_31.in, align 16
  %r = lshr <4 x i32> %v, <i32 31, i32 31, i32 31, i32 31>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 1
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 1
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 0
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@ashr32_0.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 2147483647, i32 0>, align 16

define i1 @ashr32_0() #0 {
  %v = load <4 x i32>, ptr @ashr32_0.in, align 16
  %r = ashr <4 x i32> %v, <i32 0, i32 0, i32 0, i32 0>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 4294967295
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 2147483648
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 2147483647
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@ashr32_1.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 2147483647, i32 0>, align 16

define i1 @ashr32_1() #0 {
  %v = load <4 x i32>, ptr @ashr32_1.in, align 16
  %r = ashr <4 x i32> %v, <i32 1, i32 1, i32 1, i32 1>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 4294967295
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 3221225472
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 1073741823
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@ashr32_31.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 2147483647, i32 0>, align 16

define i1 @ashr32_31() #0 {
  %v = load <4 x i32>, ptr @ashr32_31.in, align 16
  %r = ashr <4 x i32> %v, <i32 31, i32 31, i32 31, i32 31>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 4294967295
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 4294967295
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 0
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@shl64_0.in = private constant <2 x i64> <i64 18446744073709551615, i64 9223372036854775808>, align 16

define i1 @shl64_0() #0 {
  %v = load <2 x i64>, ptr @shl64_0.in, align 16
  %r = shl <2 x i64> %v, <i64 0, i64 0>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 18446744073709551615
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 9223372036854775808
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@shl64_1.in = private constant <2 x i64> <i64 18446744073709551615, i64 9223372036854775808>, align 16

define i1 @shl64_1() #0 {
  %v = load <2 x i64>, ptr @shl64_1.in, align 16
  %r = shl <2 x i64> %v, <i64 1, i64 1>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 18446744073709551614
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 0
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@shl64_63.in = private constant <2 x i64> <i64 18446744073709551615, i64 9223372036854775808>, align 16

define i1 @shl64_63() #0 {
  %v = load <2 x i64>, ptr @shl64_63.in, align 16
  %r = shl <2 x i64> %v, <i64 63, i64 63>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 9223372036854775808
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 0
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@lshr64_0.in = private constant <2 x i64> <i64 18446744073709551615, i64 9223372036854775808>, align 16

define i1 @lshr64_0() #0 {
  %v = load <2 x i64>, ptr @lshr64_0.in, align 16
  %r = lshr <2 x i64> %v, <i64 0, i64 0>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 18446744073709551615
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 9223372036854775808
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@lshr64_1.in = private constant <2 x i64> <i64 18446744073709551615, i64 9223372036854775808>, align 16

define i1 @lshr64_1() #0 {
  %v = load <2 x i64>, ptr @lshr64_1.in, align 16
  %r = lshr <2 x i64> %v, <i64 1, i64 1>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 9223372036854775807
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 4611686018427387904
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@lshr64_63.in = private constant <2 x i64> <i64 18446744073709551615, i64 9223372036854775808>, align 16

define i1 @lshr64_63() #0 {
  %v = load <2 x i64>, ptr @lshr64_63.in, align 16
  %r = lshr <2 x i64> %v, <i64 63, i64 63>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 1
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 1
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@add16i8.in = private constant <16 x i8> <i8 128, i8 141, i8 154, i8 167, i8 180, i8 193, i8 206, i8 219, i8 232, i8 245, i8 2, i8 15, i8 28, i8 41, i8 54, i8 67>, align 16

define i1 @add16i8() #0 {
  %v = load <16 x i8>, ptr @add16i8.in, align 16
  %r = call i8 @llvm.vector.reduce.add.v16i8(<16 x i8> %v)
  %ok0 = icmp eq i8 %r, 24
  ret i1 %ok0
}

@xor16i8.in = private constant <16 x i8> <i8 128, i8 141, i8 154, i8 167, i8 180, i8 193, i8 206, i8 219, i8 232, i8 245, i8 2, i8 15, i8 28, i8 41, i8 54, i8 67>, align 16

define i1 @xor16i8() #0 {
  %v = load <16 x i8>, ptr @xor16i8.in, align 16
  %r = call i8 @llvm.vector.reduce.xor.v16i8(<16 x i8> %v)
  %ok0 = icmp eq i8 %r, 0
  ret i1 %ok0
}

@and16i8.in = private constant <16 x i8> <i8 128, i8 141, i8 154, i8 167, i8 180, i8 193, i8 206, i8 219, i8 232, i8 245, i8 2, i8 15, i8 28, i8 41, i8 54, i8 67>, align 16

define i1 @and16i8() #0 {
  %v = load <16 x i8>, ptr @and16i8.in, align 16
  %r = call i8 @llvm.vector.reduce.and.v16i8(<16 x i8> %v)
  %ok0 = icmp eq i8 %r, 0
  ret i1 %ok0
}

@or16i8.in = private constant <16 x i8> <i8 128, i8 141, i8 154, i8 167, i8 180, i8 193, i8 206, i8 219, i8 232, i8 245, i8 2, i8 15, i8 28, i8 41, i8 54, i8 67>, align 16

define i1 @or16i8() #0 {
  %v = load <16 x i8>, ptr @or16i8.in, align 16
  %r = call i8 @llvm.vector.reduce.or.v16i8(<16 x i8> %v)
  %ok0 = icmp eq i8 %r, 255
  ret i1 %ok0
}

@add8i16.in = private constant <8 x i16> <i16 32768, i16 32781, i16 32794, i16 32807, i16 32820, i16 32833, i16 32846, i16 32859>, align 16

define i1 @add8i16() #0 {
  %v = load <8 x i16>, ptr @add8i16.in, align 16
  %r = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %v)
  %ok0 = icmp eq i16 %r, 364
  ret i1 %ok0
}

@xor8i16.in = private constant <8 x i16> <i16 32768, i16 32781, i16 32794, i16 32807, i16 32820, i16 32833, i16 32846, i16 32859>, align 16

define i1 @xor8i16() #0 {
  %v = load <8 x i16>, ptr @xor8i16.in, align 16
  %r = call i16 @llvm.vector.reduce.xor.v8i16(<8 x i16> %v)
  %ok0 = icmp eq i16 %r, 80
  ret i1 %ok0
}

@and8i16.in = private constant <8 x i16> <i16 32768, i16 32781, i16 32794, i16 32807, i16 32820, i16 32833, i16 32846, i16 32859>, align 16

define i1 @and8i16() #0 {
  %v = load <8 x i16>, ptr @and8i16.in, align 16
  %r = call i16 @llvm.vector.reduce.and.v8i16(<8 x i16> %v)
  %ok0 = icmp eq i16 %r, 32768
  ret i1 %ok0
}

@or8i16.in = private constant <8 x i16> <i16 32768, i16 32781, i16 32794, i16 32807, i16 32820, i16 32833, i16 32846, i16 32859>, align 16

define i1 @or8i16() #0 {
  %v = load <8 x i16>, ptr @or8i16.in, align 16
  %r = call i16 @llvm.vector.reduce.or.v8i16(<8 x i16> %v)
  %ok0 = icmp eq i16 %r, 32895
  ret i1 %ok0
}

@add4i32.in = private constant <4 x i32> <i32 2147483648, i32 2147483661, i32 2147483674, i32 2147483687>, align 16

define i1 @add4i32() #0 {
  %v = load <4 x i32>, ptr @add4i32.in, align 16
  %r = call i32 @llvm.vector.reduce.add.v4i32(<4 x i32> %v)
  %ok0 = icmp eq i32 %r, 78
  ret i1 %ok0
}

@xor4i32.in = private constant <4 x i32> <i32 2147483648, i32 2147483661, i32 2147483674, i32 2147483687>, align 16

define i1 @xor4i32() #0 {
  %v = load <4 x i32>, ptr @xor4i32.in, align 16
  %r = call i32 @llvm.vector.reduce.xor.v4i32(<4 x i32> %v)
  %ok0 = icmp eq i32 %r, 48
  ret i1 %ok0
}

@and4i32.in = private constant <4 x i32> <i32 2147483648, i32 2147483661, i32 2147483674, i32 2147483687>, align 16

define i1 @and4i32() #0 {
  %v = load <4 x i32>, ptr @and4i32.in, align 16
  %r = call i32 @llvm.vector.reduce.and.v4i32(<4 x i32> %v)
  %ok0 = icmp eq i32 %r, 2147483648
  ret i1 %ok0
}

@or4i32.in = private constant <4 x i32> <i32 2147483648, i32 2147483661, i32 2147483674, i32 2147483687>, align 16

define i1 @or4i32() #0 {
  %v = load <4 x i32>, ptr @or4i32.in, align 16
  %r = call i32 @llvm.vector.reduce.or.v4i32(<4 x i32> %v)
  %ok0 = icmp eq i32 %r, 2147483711
  ret i1 %ok0
}

@add2i64.in = private constant <2 x i64> <i64 9223372036854775808, i64 9223372036854775821>, align 16

define i1 @add2i64() #0 {
  %v = load <2 x i64>, ptr @add2i64.in, align 16
  %r = call i64 @llvm.vector.reduce.add.v2i64(<2 x i64> %v)
  %ok0 = icmp eq i64 %r, 13
  ret i1 %ok0
}

@xor2i64.in = private constant <2 x i64> <i64 9223372036854775808, i64 9223372036854775821>, align 16

define i1 @xor2i64() #0 {
  %v = load <2 x i64>, ptr @xor2i64.in, align 16
  %r = call i64 @llvm.vector.reduce.xor.v2i64(<2 x i64> %v)
  %ok0 = icmp eq i64 %r, 13
  ret i1 %ok0
}

@and2i64.in = private constant <2 x i64> <i64 9223372036854775808, i64 9223372036854775821>, align 16

define i1 @and2i64() #0 {
  %v = load <2 x i64>, ptr @and2i64.in, align 16
  %r = call i64 @llvm.vector.reduce.and.v2i64(<2 x i64> %v)
  %ok0 = icmp eq i64 %r, 9223372036854775808
  ret i1 %ok0
}

@or2i64.in = private constant <2 x i64> <i64 9223372036854775808, i64 9223372036854775821>, align 16

define i1 @or2i64() #0 {
  %v = load <2 x i64>, ptr @or2i64.in, align 16
  %r = call i64 @llvm.vector.reduce.or.v2i64(<2 x i64> %v)
  %ok0 = icmp eq i64 %r, 9223372036854775821
  ret i1 %ok0
}

@add1i32.in = private constant <1 x i32> <i32 2147483648>, align 16

define i1 @add1i32() #0 {
  %v = load <1 x i32>, ptr @add1i32.in, align 16
  %r = call i32 @llvm.vector.reduce.add.v1i32(<1 x i32> %v)
  %ok0 = icmp eq i32 %r, 2147483648
  ret i1 %ok0
}

@xor1i32.in = private constant <1 x i32> <i32 2147483648>, align 16

define i1 @xor1i32() #0 {
  %v = load <1 x i32>, ptr @xor1i32.in, align 16
  %r = call i32 @llvm.vector.reduce.xor.v1i32(<1 x i32> %v)
  %ok0 = icmp eq i32 %r, 2147483648
  ret i1 %ok0
}

@and1i32.in = private constant <1 x i32> <i32 2147483648>, align 16

define i1 @and1i32() #0 {
  %v = load <1 x i32>, ptr @and1i32.in, align 16
  %r = call i32 @llvm.vector.reduce.and.v1i32(<1 x i32> %v)
  %ok0 = icmp eq i32 %r, 2147483648
  ret i1 %ok0
}

@or1i32.in = private constant <1 x i32> <i32 2147483648>, align 16

define i1 @or1i32() #0 {
  %v = load <1 x i32>, ptr @or1i32.in, align 16
  %r = call i32 @llvm.vector.reduce.or.v1i32(<1 x i32> %v)
  %ok0 = icmp eq i32 %r, 2147483648
  ret i1 %ok0
}

@udiv32_0.in = private constant <4 x i32> <i32 0, i32 4294967295, i32 2147483648, i32 12345678>, align 16

define i1 @udiv32_0() #0 {
  %v = load <4 x i32>, ptr @udiv32_0.in, align 16
  %r = udiv <4 x i32> %v, <i32 1, i32 1000, i32 1100, i32 7>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 0
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 4294967
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 1952257
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 1763668
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@udiv32_1.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 98765, i32 13>, align 16

define i1 @udiv32_1() #0 {
  %v = load <4 x i32>, ptr @udiv32_1.in, align 16
  %r = udiv <4 x i32> %v, <i32 2147483648, i32 4294967295, i32 16, i32 3>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 1
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 0
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 6172
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 4
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@udiv32_2.in = private constant <4 x i32> <i32 0, i32 1, i32 1234567, i32 4294967295>, align 16

define i1 @udiv32_2() #0 {
  %v = load <4 x i32>, ptr @udiv32_2.in, align 16
  %r = udiv <4 x i32> %v, <i32 4294967295, i32 1, i32 1200, i32 8>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 0
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 1
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 1028
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 536870911
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@urem32_0.in = private constant <4 x i32> <i32 0, i32 4294967295, i32 2147483648, i32 12345678>, align 16

define i1 @urem32_0() #0 {
  %v = load <4 x i32>, ptr @urem32_0.in, align 16
  %r = urem <4 x i32> %v, <i32 1, i32 1000, i32 1100, i32 7>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 0
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 295
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 948
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 2
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@urem32_1.in = private constant <4 x i32> <i32 4294967295, i32 2147483648, i32 98765, i32 13>, align 16

define i1 @urem32_1() #0 {
  %v = load <4 x i32>, ptr @urem32_1.in, align 16
  %r = urem <4 x i32> %v, <i32 2147483648, i32 4294967295, i32 16, i32 3>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 2147483647
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 2147483648
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 13
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 1
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@urem32_2.in = private constant <4 x i32> <i32 0, i32 1, i32 1234567, i32 4294967295>, align 16

define i1 @urem32_2() #0 {
  %v = load <4 x i32>, ptr @urem32_2.in, align 16
  %r = urem <4 x i32> %v, <i32 4294967295, i32 1, i32 1200, i32 8>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 0
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 0
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 967
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 7
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@sdiv32_0.in = private constant <4 x i32> <i32 0, i32 -1, i32 -2147483648, i32 12345678>, align 16

define i1 @sdiv32_0() #0 {
  %v = load <4 x i32>, ptr @sdiv32_0.in, align 16
  %r = sdiv <4 x i32> %v, <i32 1, i32 1000, i32 1100, i32 7>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 0
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 0
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, -1952257
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 1763668
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@sdiv32_1.in = private constant <4 x i32> <i32 -1, i32 -2147483647, i32 98765, i32 13>, align 16

define i1 @sdiv32_1() #0 {
  %v = load <4 x i32>, ptr @sdiv32_1.in, align 16
  %r = sdiv <4 x i32> %v, <i32 -2147483648, i32 -1, i32 16, i32 3>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 0
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 2147483647
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 6172
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 4
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@sdiv32_2.in = private constant <4 x i32> <i32 0, i32 1, i32 1234567, i32 -1>, align 16

define i1 @sdiv32_2() #0 {
  %v = load <4 x i32>, ptr @sdiv32_2.in, align 16
  %r = sdiv <4 x i32> %v, <i32 -1, i32 1, i32 1200, i32 8>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 0
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 1
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 1028
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 0
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@srem32_0.in = private constant <4 x i32> <i32 0, i32 -1, i32 -2147483648, i32 12345678>, align 16

define i1 @srem32_0() #0 {
  %v = load <4 x i32>, ptr @srem32_0.in, align 16
  %r = srem <4 x i32> %v, <i32 1, i32 1000, i32 1100, i32 7>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 0
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, -1
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, -948
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 2
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@srem32_1.in = private constant <4 x i32> <i32 -1, i32 -2147483647, i32 98765, i32 13>, align 16

define i1 @srem32_1() #0 {
  %v = load <4 x i32>, ptr @srem32_1.in, align 16
  %r = srem <4 x i32> %v, <i32 -2147483648, i32 -1, i32 16, i32 3>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, -1
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 0
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 13
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, 1
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@srem32_2.in = private constant <4 x i32> <i32 0, i32 1, i32 1234567, i32 -1>, align 16

define i1 @srem32_2() #0 {
  %v = load <4 x i32>, ptr @srem32_2.in, align 16
  %r = srem <4 x i32> %v, <i32 -1, i32 1, i32 1200, i32 8>
  %e0 = extractelement <4 x i32> %r, i32 0
  %ok0 = icmp eq i32 %e0, 0
  %e1 = extractelement <4 x i32> %r, i32 1
  %ok1 = icmp eq i32 %e1, 0
  %e2 = extractelement <4 x i32> %r, i32 2
  %ok2 = icmp eq i32 %e2, 967
  %e3 = extractelement <4 x i32> %r, i32 3
  %ok3 = icmp eq i32 %e3, -1
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@udiv64_0.in = private constant <2 x i64> <i64 0, i64 18446744073709551615>, align 16

define i1 @udiv64_0() #0 {
  %v = load <2 x i64>, ptr @udiv64_0.in, align 16
  %r = udiv <2 x i64> %v, <i64 1, i64 1000>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 0
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 18446744073709551
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@udiv64_1.in = private constant <2 x i64> <i64 18446744073709551615, i64 9223372036854775808>, align 16

define i1 @udiv64_1() #0 {
  %v = load <2 x i64>, ptr @udiv64_1.in, align 16
  %r = udiv <2 x i64> %v, <i64 9223372036854775808, i64 18446744073709551615>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 1
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 0
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@udiv64_2.in = private constant <2 x i64> <i64 0, i64 1>, align 16

define i1 @udiv64_2() #0 {
  %v = load <2 x i64>, ptr @udiv64_2.in, align 16
  %r = udiv <2 x i64> %v, <i64 18446744073709551615, i64 1>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 0
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 1
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@urem64_0.in = private constant <2 x i64> <i64 0, i64 18446744073709551615>, align 16

define i1 @urem64_0() #0 {
  %v = load <2 x i64>, ptr @urem64_0.in, align 16
  %r = urem <2 x i64> %v, <i64 1, i64 1000>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 0
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 615
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@urem64_1.in = private constant <2 x i64> <i64 18446744073709551615, i64 9223372036854775808>, align 16

define i1 @urem64_1() #0 {
  %v = load <2 x i64>, ptr @urem64_1.in, align 16
  %r = urem <2 x i64> %v, <i64 9223372036854775808, i64 18446744073709551615>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 9223372036854775807
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 9223372036854775808
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@urem64_2.in = private constant <2 x i64> <i64 0, i64 1>, align 16

define i1 @urem64_2() #0 {
  %v = load <2 x i64>, ptr @urem64_2.in, align 16
  %r = urem <2 x i64> %v, <i64 18446744073709551615, i64 1>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 0
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 0
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@sdiv64_0.in = private constant <2 x i64> <i64 0, i64 -1>, align 16

define i1 @sdiv64_0() #0 {
  %v = load <2 x i64>, ptr @sdiv64_0.in, align 16
  %r = sdiv <2 x i64> %v, <i64 1, i64 1000>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 0
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 0
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@sdiv64_1.in = private constant <2 x i64> <i64 -1, i64 -9223372036854775807>, align 16

define i1 @sdiv64_1() #0 {
  %v = load <2 x i64>, ptr @sdiv64_1.in, align 16
  %r = sdiv <2 x i64> %v, <i64 -9223372036854775808, i64 -1>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 0
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 9223372036854775807
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@sdiv64_2.in = private constant <2 x i64> <i64 0, i64 1>, align 16

define i1 @sdiv64_2() #0 {
  %v = load <2 x i64>, ptr @sdiv64_2.in, align 16
  %r = sdiv <2 x i64> %v, <i64 -1, i64 1>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 0
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 1
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@srem64_0.in = private constant <2 x i64> <i64 0, i64 -1>, align 16

define i1 @srem64_0() #0 {
  %v = load <2 x i64>, ptr @srem64_0.in, align 16
  %r = srem <2 x i64> %v, <i64 1, i64 1000>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 0
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, -1
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@srem64_1.in = private constant <2 x i64> <i64 -1, i64 -9223372036854775807>, align 16

define i1 @srem64_1() #0 {
  %v = load <2 x i64>, ptr @srem64_1.in, align 16
  %r = srem <2 x i64> %v, <i64 -9223372036854775808, i64 -1>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, -1
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 0
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

@srem64_2.in = private constant <2 x i64> <i64 0, i64 1>, align 16

define i1 @srem64_2() #0 {
  %v = load <2 x i64>, ptr @srem64_2.in, align 16
  %r = srem <2 x i64> %v, <i64 -1, i64 1>
  %e0 = extractelement <2 x i64> %r, i32 0
  %ok0 = icmp eq i64 %e0, 0
  %e1 = extractelement <2 x i64> %r, i32 1
  %ok1 = icmp eq i64 %e1, 0
  %a1 = and i1 %ok0, %ok1
  ret i1 %a1
}

declare i16 @llvm.vector.reduce.add.v8i16(<8 x i16>)

declare i16 @llvm.vector.reduce.and.v8i16(<8 x i16>)

declare i16 @llvm.vector.reduce.or.v8i16(<8 x i16>)

declare i16 @llvm.vector.reduce.xor.v8i16(<8 x i16>)

declare i32 @llvm.vector.reduce.add.v1i32(<1 x i32>)

declare i32 @llvm.vector.reduce.add.v4i32(<4 x i32>)

declare i32 @llvm.vector.reduce.and.v1i32(<1 x i32>)

declare i32 @llvm.vector.reduce.and.v4i32(<4 x i32>)

declare i32 @llvm.vector.reduce.or.v1i32(<1 x i32>)

declare i32 @llvm.vector.reduce.or.v4i32(<4 x i32>)

declare i32 @llvm.vector.reduce.xor.v1i32(<1 x i32>)

declare i32 @llvm.vector.reduce.xor.v4i32(<4 x i32>)

declare i64 @llvm.vector.reduce.add.v2i64(<2 x i64>)

declare i64 @llvm.vector.reduce.and.v2i64(<2 x i64>)

declare i64 @llvm.vector.reduce.or.v2i64(<2 x i64>)

declare i64 @llvm.vector.reduce.xor.v2i64(<2 x i64>)

declare i8 @llvm.vector.reduce.add.v16i8(<16 x i8>)

declare i8 @llvm.vector.reduce.and.v16i8(<16 x i8>)

declare i8 @llvm.vector.reduce.or.v16i8(<16 x i8>)

declare i8 @llvm.vector.reduce.xor.v16i8(<16 x i8>)

define i32 @main() #0 {
  %r0 = call i1 @trunc64_32()
  %r1 = call i1 @trunc64_16()
  %a1 = and i1 %r0, %r1
  %r2 = call i1 @trunc32_16()
  %a2 = and i1 %a1, %r2
  %r3 = call i1 @trunc32_8()
  %a3 = and i1 %a2, %r3
  %r4 = call i1 @trunc16_8()
  %a4 = and i1 %a3, %r4
  %r5 = call i1 @zext8_16()
  %a5 = and i1 %a4, %r5
  %r6 = call i1 @sext8_16()
  %a6 = and i1 %a5, %r6
  %r7 = call i1 @zext8_32()
  %a7 = and i1 %a6, %r7
  %r8 = call i1 @sext8_32()
  %a8 = and i1 %a7, %r8
  %r9 = call i1 @zext16_32()
  %a9 = and i1 %a8, %r9
  %r10 = call i1 @sext16_32()
  %a10 = and i1 %a9, %r10
  %r11 = call i1 @zext16_64()
  %a11 = and i1 %a10, %r11
  %r12 = call i1 @sext16_64()
  %a12 = and i1 %a11, %r12
  %r13 = call i1 @zext32_64()
  %a13 = and i1 %a12, %r13
  %r14 = call i1 @sext32_64()
  %a14 = and i1 %a13, %r14
  %r15 = call i1 @mul1()
  %a15 = and i1 %a14, %r15
  %r16 = call i1 @mul2()
  %a16 = and i1 %a15, %r16
  %r17 = call i1 @mul4()
  %a17 = and i1 %a16, %r17
  %r18 = call i1 @mul64x1()
  %a18 = and i1 %a17, %r18
  %r19 = call i1 @mul64x2()
  %a19 = and i1 %a18, %r19
  %r20 = call i1 @shl16_0()
  %a20 = and i1 %a19, %r20
  %r21 = call i1 @shl16_1()
  %a21 = and i1 %a20, %r21
  %r22 = call i1 @shl16_15()
  %a22 = and i1 %a21, %r22
  %r23 = call i1 @lshr16_0()
  %a23 = and i1 %a22, %r23
  %r24 = call i1 @lshr16_1()
  %a24 = and i1 %a23, %r24
  %r25 = call i1 @lshr16_15()
  %a25 = and i1 %a24, %r25
  %r26 = call i1 @ashr16_0()
  %a26 = and i1 %a25, %r26
  %r27 = call i1 @ashr16_1()
  %a27 = and i1 %a26, %r27
  %r28 = call i1 @ashr16_15()
  %a28 = and i1 %a27, %r28
  %r29 = call i1 @shl32_0()
  %a29 = and i1 %a28, %r29
  %r30 = call i1 @shl32_1()
  %a30 = and i1 %a29, %r30
  %r31 = call i1 @shl32_31()
  %a31 = and i1 %a30, %r31
  %r32 = call i1 @lshr32_0()
  %a32 = and i1 %a31, %r32
  %r33 = call i1 @lshr32_1()
  %a33 = and i1 %a32, %r33
  %r34 = call i1 @lshr32_31()
  %a34 = and i1 %a33, %r34
  %r35 = call i1 @ashr32_0()
  %a35 = and i1 %a34, %r35
  %r36 = call i1 @ashr32_1()
  %a36 = and i1 %a35, %r36
  %r37 = call i1 @ashr32_31()
  %a37 = and i1 %a36, %r37
  %r38 = call i1 @shl64_0()
  %a38 = and i1 %a37, %r38
  %r39 = call i1 @shl64_1()
  %a39 = and i1 %a38, %r39
  %r40 = call i1 @shl64_63()
  %a40 = and i1 %a39, %r40
  %r41 = call i1 @lshr64_0()
  %a41 = and i1 %a40, %r41
  %r42 = call i1 @lshr64_1()
  %a42 = and i1 %a41, %r42
  %r43 = call i1 @lshr64_63()
  %a43 = and i1 %a42, %r43
  %r44 = call i1 @add16i8()
  %a44 = and i1 %a43, %r44
  %r45 = call i1 @xor16i8()
  %a45 = and i1 %a44, %r45
  %r46 = call i1 @and16i8()
  %a46 = and i1 %a45, %r46
  %r47 = call i1 @or16i8()
  %a47 = and i1 %a46, %r47
  %r48 = call i1 @add8i16()
  %a48 = and i1 %a47, %r48
  %r49 = call i1 @xor8i16()
  %a49 = and i1 %a48, %r49
  %r50 = call i1 @and8i16()
  %a50 = and i1 %a49, %r50
  %r51 = call i1 @or8i16()
  %a51 = and i1 %a50, %r51
  %r52 = call i1 @add4i32()
  %a52 = and i1 %a51, %r52
  %r53 = call i1 @xor4i32()
  %a53 = and i1 %a52, %r53
  %r54 = call i1 @and4i32()
  %a54 = and i1 %a53, %r54
  %r55 = call i1 @or4i32()
  %a55 = and i1 %a54, %r55
  %r56 = call i1 @add2i64()
  %a56 = and i1 %a55, %r56
  %r57 = call i1 @xor2i64()
  %a57 = and i1 %a56, %r57
  %r58 = call i1 @and2i64()
  %a58 = and i1 %a57, %r58
  %r59 = call i1 @or2i64()
  %a59 = and i1 %a58, %r59
  %r60 = call i1 @add1i32()
  %a60 = and i1 %a59, %r60
  %r61 = call i1 @xor1i32()
  %a61 = and i1 %a60, %r61
  %r62 = call i1 @and1i32()
  %a62 = and i1 %a61, %r62
  %r63 = call i1 @or1i32()
  %a63 = and i1 %a62, %r63
  %r64 = call i1 @udiv32_0()
  %a64 = and i1 %a63, %r64
  %r65 = call i1 @udiv32_1()
  %a65 = and i1 %a64, %r65
  %r66 = call i1 @udiv32_2()
  %a66 = and i1 %a65, %r66
  %r67 = call i1 @urem32_0()
  %a67 = and i1 %a66, %r67
  %r68 = call i1 @urem32_1()
  %a68 = and i1 %a67, %r68
  %r69 = call i1 @urem32_2()
  %a69 = and i1 %a68, %r69
  %r70 = call i1 @sdiv32_0()
  %a70 = and i1 %a69, %r70
  %r71 = call i1 @sdiv32_1()
  %a71 = and i1 %a70, %r71
  %r72 = call i1 @sdiv32_2()
  %a72 = and i1 %a71, %r72
  %r73 = call i1 @srem32_0()
  %a73 = and i1 %a72, %r73
  %r74 = call i1 @srem32_1()
  %a74 = and i1 %a73, %r74
  %r75 = call i1 @srem32_2()
  %a75 = and i1 %a74, %r75
  %r76 = call i1 @udiv64_0()
  %a76 = and i1 %a75, %r76
  %r77 = call i1 @udiv64_1()
  %a77 = and i1 %a76, %r77
  %r78 = call i1 @udiv64_2()
  %a78 = and i1 %a77, %r78
  %r79 = call i1 @urem64_0()
  %a79 = and i1 %a78, %r79
  %r80 = call i1 @urem64_1()
  %a80 = and i1 %a79, %r80
  %r81 = call i1 @urem64_2()
  %a81 = and i1 %a80, %r81
  %r82 = call i1 @sdiv64_0()
  %a82 = and i1 %a81, %r82
  %r83 = call i1 @sdiv64_1()
  %a83 = and i1 %a82, %r83
  %r84 = call i1 @sdiv64_2()
  %a84 = and i1 %a83, %r84
  %r85 = call i1 @srem64_0()
  %a85 = and i1 %a84, %r85
  %r86 = call i1 @srem64_1()
  %a86 = and i1 %a85, %r86
  %r87 = call i1 @srem64_2()
  %a87 = and i1 %a86, %r87
  %status = select i1 %a87, i32 0, i32 1
  ret i32 %status
}

attributes #0 = { "target-cpu"="x86-64" "target-features"="+sse2,-sse3,-ssse3,-sse4.1,-sse4.2,-avx,-avx2,-fma" }
