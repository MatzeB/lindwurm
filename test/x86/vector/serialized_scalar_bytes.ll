target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

define void @serialize16_le_0(i16 %x, ptr %out) #0 {
  %insert = insertelement <2 x i16> poison, i16 %x, i64 0
  %splat = shufflevector <2 x i16> %insert, <2 x i16> poison, <2 x i32> zeroinitializer
  %shift = lshr <2 x i16> %splat, <i16 0, i16 8>
  %bytes = trunc <2 x i16> %shift to <2 x i8>
  store <2 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize16_be_0(i16 %x, ptr %out) #0 {
  %insert = insertelement <2 x i16> poison, i16 %x, i64 0
  %splat = shufflevector <2 x i16> %insert, <2 x i16> poison, <2 x i32> zeroinitializer
  %shift = lshr <2 x i16> %splat, <i16 8, i16 0>
  %bytes = trunc <2 x i16> %shift to <2 x i8>
  store <2 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize32_le_0(i32 %x, ptr %out) #0 {
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> zeroinitializer
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  store <4 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize32_be_0(i32 %x, ptr %out) #0 {
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> zeroinitializer
  %shift = lshr <4 x i32> %splat, <i32 24, i32 16, i32 8, i32 0>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  store <4 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize64_le_0(i64 %x, ptr %out) #0 {
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> zeroinitializer
  %shift = lshr <8 x i64> %splat, <i64 0, i64 8, i64 16, i64 24, i64 32, i64 40, i64 48, i64 56>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize64_be_0(i64 %x, ptr %out) #0 {
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> zeroinitializer
  %shift = lshr <8 x i64> %splat, <i64 56, i64 48, i64 40, i64 32, i64 24, i64 16, i64 8, i64 0>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize64_le_1(i64 %x, ptr %out) #1 {
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> zeroinitializer
  %shift = lshr <8 x i64> %splat, <i64 0, i64 8, i64 16, i64 24, i64 32, i64 40, i64 48, i64 56>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize64_be_1(i64 %x, ptr %out) #1 {
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> zeroinitializer
  %shift = lshr <8 x i64> %splat, <i64 56, i64 48, i64 40, i64 32, i64 24, i64 16, i64 8, i64 0>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize64_le_2(i64 %x, ptr %out) #2 {
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> zeroinitializer
  %shift = lshr <8 x i64> %splat, <i64 0, i64 8, i64 16, i64 24, i64 32, i64 40, i64 48, i64 56>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize64_be_2(i64 %x, ptr %out) #2 {
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> zeroinitializer
  %shift = lshr <8 x i64> %splat, <i64 56, i64 48, i64 40, i64 32, i64 24, i64 16, i64 8, i64 0>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  ret void
}

; A repeated byte is not a complete serialization of the scalar.
define void @serialize_repeated(i32 %x, ptr %out) #0 {
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> zeroinitializer
  %shift = lshr <4 x i32> %splat, <i32 24, i32 16, i32 8, i32 8>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  store <4 x i8> %bytes, ptr %out, align 1
  ret void
}

; The matching computation may have another reader of its full-width lanes.
define void @serialize_shared(i64 %x, ptr %out, ptr %full) #1 {
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> zeroinitializer
  %shift = lshr <8 x i64> %splat, <i64 56, i64 48, i64 40, i64 32, i64 24, i64 16, i64 8, i64 0>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  store <8 x i64> %shift, ptr %full, align 1
  ret void
}

attributes #0 = { "target-features"="+sse2,-avx,-avx2,-avx512f" }
attributes #1 = { "target-features"="+avx2,-avx512f" }
attributes #2 = { "target-features"="+avx2,+avx512f,+avx512bw,+avx512vl" }
