; vector_division.ll compiled for nehalem (SSE4.2 without AVX); vector_division_check.ll
; runs them against llc's results.

define void @udiv_v16i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = udiv <16 x i8> %a, splat (i8 5)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v16i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = udiv <16 x i8> %a, splat (i8 120)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v16i8_7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = udiv <16 x i8> %a, splat (i8 7)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v16i8_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = udiv <16 x i8> %a, splat (i8 64)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v16i8_1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = udiv <16 x i8> %a, splat (i8 1)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v16i8_255(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = udiv <16 x i8> %a, splat (i8 -1)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v16i8_128(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = udiv <16 x i8> %a, splat (i8 -128)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = udiv <8 x i16> %a, splat (i16 5)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = udiv <8 x i16> %a, splat (i16 120)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i16_7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = udiv <8 x i16> %a, splat (i16 7)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i16_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = udiv <8 x i16> %a, splat (i16 64)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i16_1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = udiv <8 x i16> %a, splat (i16 1)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i16_65535(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = udiv <8 x i16> %a, splat (i16 -1)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i16_32768(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = udiv <8 x i16> %a, splat (i16 -32768)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v4i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = udiv <4 x i32> %a, splat (i32 5)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @udiv_v4i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = udiv <4 x i32> %a, splat (i32 120)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @udiv_v4i32_7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = udiv <4 x i32> %a, splat (i32 7)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @udiv_v4i32_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = udiv <4 x i32> %a, splat (i32 64)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @udiv_v4i32_1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = udiv <4 x i32> %a, splat (i32 1)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @udiv_v4i32_4294967295(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = udiv <4 x i32> %a, splat (i32 -1)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @udiv_v4i32_2147483648(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = udiv <4 x i32> %a, splat (i32 -2147483648)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @udiv_v32i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = udiv <32 x i8> %a, splat (i8 5)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v32i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = udiv <32 x i8> %a, splat (i8 120)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v16i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = udiv <16 x i16> %a, splat (i16 5)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v16i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = udiv <16 x i16> %a, splat (i16 120)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = udiv <8 x i32> %a, splat (i32 5)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = udiv <8 x i32> %a, splat (i32 120)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %r = udiv <8 x i8> %a, splat (i8 5)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v8i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %r = udiv <8 x i8> %a, splat (i8 120)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @udiv_v4i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i16>, ptr %in, align 1
  %r = udiv <4 x i16> %a, splat (i16 5)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v4i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i16>, ptr %in, align 1
  %r = udiv <4 x i16> %a, splat (i16 120)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @udiv_v2i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %r = udiv <2 x i32> %a, splat (i32 5)
  store <2 x i32> %r, ptr %out, align 1
  ret void
}

define void @udiv_v2i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %r = udiv <2 x i32> %a, splat (i32 120)
  store <2 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v16i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = urem <16 x i8> %a, splat (i8 5)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v16i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = urem <16 x i8> %a, splat (i8 120)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v16i8_7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = urem <16 x i8> %a, splat (i8 7)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v16i8_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = urem <16 x i8> %a, splat (i8 64)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v16i8_1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = urem <16 x i8> %a, splat (i8 1)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v16i8_255(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = urem <16 x i8> %a, splat (i8 -1)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v16i8_128(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = urem <16 x i8> %a, splat (i8 -128)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = urem <8 x i16> %a, splat (i16 5)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = urem <8 x i16> %a, splat (i16 120)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i16_7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = urem <8 x i16> %a, splat (i16 7)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i16_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = urem <8 x i16> %a, splat (i16 64)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i16_1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = urem <8 x i16> %a, splat (i16 1)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i16_65535(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = urem <8 x i16> %a, splat (i16 -1)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i16_32768(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = urem <8 x i16> %a, splat (i16 -32768)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v4i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = urem <4 x i32> %a, splat (i32 5)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v4i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = urem <4 x i32> %a, splat (i32 120)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v4i32_7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = urem <4 x i32> %a, splat (i32 7)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v4i32_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = urem <4 x i32> %a, splat (i32 64)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v4i32_1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = urem <4 x i32> %a, splat (i32 1)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v4i32_4294967295(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = urem <4 x i32> %a, splat (i32 -1)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v4i32_2147483648(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = urem <4 x i32> %a, splat (i32 -2147483648)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v32i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = urem <32 x i8> %a, splat (i8 5)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v32i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = urem <32 x i8> %a, splat (i8 120)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v16i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = urem <16 x i16> %a, splat (i16 5)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v16i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = urem <16 x i16> %a, splat (i16 120)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = urem <8 x i32> %a, splat (i32 5)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = urem <8 x i32> %a, splat (i32 120)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %r = urem <8 x i8> %a, splat (i8 5)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v8i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %r = urem <8 x i8> %a, splat (i8 120)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @urem_v4i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i16>, ptr %in, align 1
  %r = urem <4 x i16> %a, splat (i16 5)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v4i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i16>, ptr %in, align 1
  %r = urem <4 x i16> %a, splat (i16 120)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @urem_v2i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %r = urem <2 x i32> %a, splat (i32 5)
  store <2 x i32> %r, ptr %out, align 1
  ret void
}

define void @urem_v2i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %r = urem <2 x i32> %a, splat (i32 120)
  store <2 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v16i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = sdiv <16 x i8> %a, splat (i8 5)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v16i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = sdiv <16 x i8> %a, splat (i8 120)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v16i8_m7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = sdiv <16 x i8> %a, splat (i8 -7)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v16i8_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = sdiv <16 x i8> %a, splat (i8 64)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v16i8_m1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = sdiv <16 x i8> %a, splat (i8 -1)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v16i8_m128(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = sdiv <16 x i8> %a, splat (i8 -128)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v16i8_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = sdiv <16 x i8> %a, splat (i8 3)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = sdiv <8 x i16> %a, splat (i16 5)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = sdiv <8 x i16> %a, splat (i16 120)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i16_m7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = sdiv <8 x i16> %a, splat (i16 -7)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i16_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = sdiv <8 x i16> %a, splat (i16 64)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i16_m1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = sdiv <8 x i16> %a, splat (i16 -1)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i16_m32768(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = sdiv <8 x i16> %a, splat (i16 -32768)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i16_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = sdiv <8 x i16> %a, splat (i16 3)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v4i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = sdiv <4 x i32> %a, splat (i32 5)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v4i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = sdiv <4 x i32> %a, splat (i32 120)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v4i32_m7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = sdiv <4 x i32> %a, splat (i32 -7)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v4i32_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = sdiv <4 x i32> %a, splat (i32 64)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v4i32_m1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = sdiv <4 x i32> %a, splat (i32 -1)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v4i32_m2147483648(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = sdiv <4 x i32> %a, splat (i32 -2147483648)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v4i32_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = sdiv <4 x i32> %a, splat (i32 3)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v32i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = sdiv <32 x i8> %a, splat (i8 5)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v32i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = sdiv <32 x i8> %a, splat (i8 120)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v16i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = sdiv <16 x i16> %a, splat (i16 5)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v16i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = sdiv <16 x i16> %a, splat (i16 120)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = sdiv <8 x i32> %a, splat (i32 5)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = sdiv <8 x i32> %a, splat (i32 120)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %r = sdiv <8 x i8> %a, splat (i8 5)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v8i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %r = sdiv <8 x i8> %a, splat (i8 120)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v4i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i16>, ptr %in, align 1
  %r = sdiv <4 x i16> %a, splat (i16 5)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v4i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i16>, ptr %in, align 1
  %r = sdiv <4 x i16> %a, splat (i16 120)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v2i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %r = sdiv <2 x i32> %a, splat (i32 5)
  store <2 x i32> %r, ptr %out, align 1
  ret void
}

define void @sdiv_v2i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %r = sdiv <2 x i32> %a, splat (i32 120)
  store <2 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v16i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = srem <16 x i8> %a, splat (i8 5)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v16i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = srem <16 x i8> %a, splat (i8 120)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v16i8_m7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = srem <16 x i8> %a, splat (i8 -7)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v16i8_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = srem <16 x i8> %a, splat (i8 64)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v16i8_m1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = srem <16 x i8> %a, splat (i8 -1)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v16i8_m128(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = srem <16 x i8> %a, splat (i8 -128)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v16i8_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = srem <16 x i8> %a, splat (i8 3)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = srem <8 x i16> %a, splat (i16 5)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = srem <8 x i16> %a, splat (i16 120)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i16_m7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = srem <8 x i16> %a, splat (i16 -7)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i16_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = srem <8 x i16> %a, splat (i16 64)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i16_m1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = srem <8 x i16> %a, splat (i16 -1)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i16_m32768(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = srem <8 x i16> %a, splat (i16 -32768)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i16_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = srem <8 x i16> %a, splat (i16 3)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v4i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = srem <4 x i32> %a, splat (i32 5)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v4i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = srem <4 x i32> %a, splat (i32 120)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v4i32_m7(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = srem <4 x i32> %a, splat (i32 -7)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v4i32_64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = srem <4 x i32> %a, splat (i32 64)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v4i32_m1(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = srem <4 x i32> %a, splat (i32 -1)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v4i32_m2147483648(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = srem <4 x i32> %a, splat (i32 -2147483648)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v4i32_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = srem <4 x i32> %a, splat (i32 3)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v32i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = srem <32 x i8> %a, splat (i8 5)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v32i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = srem <32 x i8> %a, splat (i8 120)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v16i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = srem <16 x i16> %a, splat (i16 5)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v16i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = srem <16 x i16> %a, splat (i16 120)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = srem <8 x i32> %a, splat (i32 5)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = srem <8 x i32> %a, splat (i32 120)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i8_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %r = srem <8 x i8> %a, splat (i8 5)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v8i8_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %r = srem <8 x i8> %a, splat (i8 120)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @srem_v4i16_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i16>, ptr %in, align 1
  %r = srem <4 x i16> %a, splat (i16 5)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v4i16_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i16>, ptr %in, align 1
  %r = srem <4 x i16> %a, splat (i16 120)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @srem_v2i32_5(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %r = srem <2 x i32> %a, splat (i32 5)
  store <2 x i32> %r, ptr %out, align 1
  ret void
}

define void @srem_v2i32_120(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %r = srem <2 x i32> %a, splat (i32 120)
  store <2 x i32> %r, ptr %out, align 1
  ret void
}
attributes #0 = { "target-cpu"="nehalem" }
