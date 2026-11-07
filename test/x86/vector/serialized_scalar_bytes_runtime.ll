target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"
define void @serialize16_increasing(i16 %x, ptr %out) #0 {
entry:
  %insert = insertelement <2 x i16> poison, i16 %x, i64 0
  %splat = shufflevector <2 x i16> %insert, <2 x i16> poison, <2 x i32> <i32 0, i32 0>
  %shift = lshr <2 x i16> %splat, <i16 0, i16 8>
  %bytes = trunc <2 x i16> %shift to <2 x i8>
  store <2 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize16_decreasing(i16 %x, ptr %out) #0 {
entry:
  %insert = insertelement <2 x i16> poison, i16 %x, i64 0
  %splat = shufflevector <2 x i16> %insert, <2 x i16> poison, <2 x i32> <i32 0, i32 0>
  %shift = lshr <2 x i16> %splat, <i16 8, i16 0>
  %bytes = trunc <2 x i16> %shift to <2 x i8>
  store <2 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize32_increasing(i32 %x, ptr %out) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  store <4 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize32_decreasing(i32 %x, ptr %out) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 24, i32 16, i32 8, i32 0>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  store <4 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize64_increasing(i64 %x, ptr %out) #0 {
entry:
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> <i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <8 x i64> %splat, <i64 0, i64 8, i64 16, i64 24, i64 32, i64 40, i64 48, i64 56>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @serialize64_decreasing(i64 %x, ptr %out) #0 {
entry:
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> <i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <8 x i64> %splat, <i64 56, i64 48, i64 40, i64 32, i64 24, i64 16, i64 8, i64 0>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @partial_store(i32 %x, ptr %out) #0 {
  %i = insertelement <3 x i32> poison, i32 %x, i64 0
  %v = shufflevector <3 x i32> %i, <3 x i32> poison, <3 x i32> zeroinitializer
  %s = lshr <3 x i32> %v, <i32 0, i32 8, i32 16>
  %r = trunc <3 x i32> %s to <3 x i8>
  store <3 x i8> %r, ptr %out, align 1
  ret void
}

define void @serialize_observed32(i32 %x, ptr %bytes_out, ptr %chosen, ptr %full, ptr %splat_out) #0 {
entry:
  %f = freeze i32 %x
  br label %body
body:
  %i = insertelement <4 x i32> poison, i32 %f, i64 2
  %v = shufflevector <4 x i32> poison, <4 x i32> %i, <4 x i32> <i32 6, i32 6, i32 6, i32 6>
  %s = lshr <4 x i32> %v, <i32 0, i32 8, i32 16, i32 24>
  %r = trunc <4 x i32> %s to <4 x i8>
  store <4 x i8> %r, ptr %bytes_out, align 1
  store <4 x i32> %s, ptr %full, align 1
  store <4 x i32> %v, ptr %splat_out, align 1
  store i32 %f, ptr %chosen, align 1
  ret void
}

attributes #0 = { "target-features"="+sse2,-avx,-avx2,-avx512f" }
