target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; Runtime uniform counts and independent lane counts; all three shifts.
define void @uniform_sse2_16(ptr %in, i64 %raw_count, ptr %out) "target-features"="+sse2,-ssse3,-sse4.1,-avx,-avx2,-avx512f" {
entry:
  %x = load <8 x i16>, ptr %in, align 1
  %scalar = trunc i64 %raw_count to i16
  %insert = insertelement <8 x i16> poison, i16 %scalar, i64 0
  %counts = shufflevector <8 x i16> %insert, <8 x i16> poison, <8 x i32> zeroinitializer
  %left = shl <8 x i16> %x, %counts
  %logical = lshr <8 x i16> %x, %counts
  %signed = ashr <8 x i16> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 16
  %p2 = getelementptr i8, ptr %out, i64 32
  store <8 x i16> %left, ptr %out, align 1
  store <8 x i16> %logical, ptr %p1, align 1
  store <8 x i16> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_sse2_16(ptr %in, ptr %counts, ptr %out) "target-features"="+sse2,-ssse3,-sse4.1,-avx,-avx2,-avx512f" {
entry:
  %x = load <8 x i16>, ptr %in, align 1
  %amounts = load <8 x i16>, ptr %counts, align 1
  %left = shl <8 x i16> %x, %amounts
  %logical = lshr <8 x i16> %x, %amounts
  %signed = ashr <8 x i16> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 16
  %p2 = getelementptr i8, ptr %out, i64 32
  store <8 x i16> %left, ptr %out, align 1
  store <8 x i16> %logical, ptr %p1, align 1
  store <8 x i16> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_sse2_32(ptr %in, i64 %raw_count, ptr %out) "target-features"="+sse2,-ssse3,-sse4.1,-avx,-avx2,-avx512f" {
entry:
  %x = load <4 x i32>, ptr %in, align 1
  %scalar = trunc i64 %raw_count to i32
  %insert = insertelement <4 x i32> poison, i32 %scalar, i64 0
  %counts = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> zeroinitializer
  %left = shl <4 x i32> %x, %counts
  %logical = lshr <4 x i32> %x, %counts
  %signed = ashr <4 x i32> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 16
  %p2 = getelementptr i8, ptr %out, i64 32
  store <4 x i32> %left, ptr %out, align 1
  store <4 x i32> %logical, ptr %p1, align 1
  store <4 x i32> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_sse2_32(ptr %in, ptr %counts, ptr %out) "target-features"="+sse2,-ssse3,-sse4.1,-avx,-avx2,-avx512f" {
entry:
  %x = load <4 x i32>, ptr %in, align 1
  %amounts = load <4 x i32>, ptr %counts, align 1
  %left = shl <4 x i32> %x, %amounts
  %logical = lshr <4 x i32> %x, %amounts
  %signed = ashr <4 x i32> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 16
  %p2 = getelementptr i8, ptr %out, i64 32
  store <4 x i32> %left, ptr %out, align 1
  store <4 x i32> %logical, ptr %p1, align 1
  store <4 x i32> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_sse2_64(ptr %in, i64 %raw_count, ptr %out) "target-features"="+sse2,-ssse3,-sse4.1,-avx,-avx2,-avx512f" {
entry:
  %x = load <2 x i64>, ptr %in, align 1
  %insert = insertelement <2 x i64> poison, i64 %raw_count, i64 0
  %counts = shufflevector <2 x i64> %insert, <2 x i64> poison, <2 x i32> zeroinitializer
  %left = shl <2 x i64> %x, %counts
  %logical = lshr <2 x i64> %x, %counts
  %signed = ashr <2 x i64> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 16
  %p2 = getelementptr i8, ptr %out, i64 32
  store <2 x i64> %left, ptr %out, align 1
  store <2 x i64> %logical, ptr %p1, align 1
  store <2 x i64> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_sse2_64(ptr %in, ptr %counts, ptr %out) "target-features"="+sse2,-ssse3,-sse4.1,-avx,-avx2,-avx512f" {
entry:
  %x = load <2 x i64>, ptr %in, align 1
  %amounts = load <2 x i64>, ptr %counts, align 1
  %left = shl <2 x i64> %x, %amounts
  %logical = lshr <2 x i64> %x, %amounts
  %signed = ashr <2 x i64> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 16
  %p2 = getelementptr i8, ptr %out, i64 32
  store <2 x i64> %left, ptr %out, align 1
  store <2 x i64> %logical, ptr %p1, align 1
  store <2 x i64> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_avx_16(ptr %in, i64 %raw_count, ptr %out) "target-features"="+avx,-avx2,-avx512f" {
entry:
  %x = load <16 x i16>, ptr %in, align 1
  %scalar = trunc i64 %raw_count to i16
  %insert = insertelement <16 x i16> poison, i16 %scalar, i64 0
  %counts = shufflevector <16 x i16> %insert, <16 x i16> poison, <16 x i32> zeroinitializer
  %left = shl <16 x i16> %x, %counts
  %logical = lshr <16 x i16> %x, %counts
  %signed = ashr <16 x i16> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %left, ptr %out, align 1
  store <16 x i16> %logical, ptr %p1, align 1
  store <16 x i16> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_avx_16(ptr %in, ptr %counts, ptr %out) "target-features"="+avx,-avx2,-avx512f" {
entry:
  %x = load <16 x i16>, ptr %in, align 1
  %amounts = load <16 x i16>, ptr %counts, align 1
  %left = shl <16 x i16> %x, %amounts
  %logical = lshr <16 x i16> %x, %amounts
  %signed = ashr <16 x i16> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %left, ptr %out, align 1
  store <16 x i16> %logical, ptr %p1, align 1
  store <16 x i16> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_avx_32(ptr %in, i64 %raw_count, ptr %out) "target-features"="+avx,-avx2,-avx512f" {
entry:
  %x = load <8 x i32>, ptr %in, align 1
  %scalar = trunc i64 %raw_count to i32
  %insert = insertelement <8 x i32> poison, i32 %scalar, i64 0
  %counts = shufflevector <8 x i32> %insert, <8 x i32> poison, <8 x i32> zeroinitializer
  %left = shl <8 x i32> %x, %counts
  %logical = lshr <8 x i32> %x, %counts
  %signed = ashr <8 x i32> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <8 x i32> %left, ptr %out, align 1
  store <8 x i32> %logical, ptr %p1, align 1
  store <8 x i32> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_avx_32(ptr %in, ptr %counts, ptr %out) "target-features"="+avx,-avx2,-avx512f" {
entry:
  %x = load <8 x i32>, ptr %in, align 1
  %amounts = load <8 x i32>, ptr %counts, align 1
  %left = shl <8 x i32> %x, %amounts
  %logical = lshr <8 x i32> %x, %amounts
  %signed = ashr <8 x i32> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <8 x i32> %left, ptr %out, align 1
  store <8 x i32> %logical, ptr %p1, align 1
  store <8 x i32> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_avx_64(ptr %in, i64 %raw_count, ptr %out) "target-features"="+avx,-avx2,-avx512f" {
entry:
  %x = load <4 x i64>, ptr %in, align 1
  %insert = insertelement <4 x i64> poison, i64 %raw_count, i64 0
  %counts = shufflevector <4 x i64> %insert, <4 x i64> poison, <4 x i32> zeroinitializer
  %left = shl <4 x i64> %x, %counts
  %logical = lshr <4 x i64> %x, %counts
  %signed = ashr <4 x i64> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <4 x i64> %left, ptr %out, align 1
  store <4 x i64> %logical, ptr %p1, align 1
  store <4 x i64> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_avx_64(ptr %in, ptr %counts, ptr %out) "target-features"="+avx,-avx2,-avx512f" {
entry:
  %x = load <4 x i64>, ptr %in, align 1
  %amounts = load <4 x i64>, ptr %counts, align 1
  %left = shl <4 x i64> %x, %amounts
  %logical = lshr <4 x i64> %x, %amounts
  %signed = ashr <4 x i64> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <4 x i64> %left, ptr %out, align 1
  store <4 x i64> %logical, ptr %p1, align 1
  store <4 x i64> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_avx2_16(ptr %in, i64 %raw_count, ptr %out) "target-features"="+avx2,-avx512f" {
entry:
  %x = load <16 x i16>, ptr %in, align 1
  %scalar = trunc i64 %raw_count to i16
  %insert = insertelement <16 x i16> poison, i16 %scalar, i64 0
  %counts = shufflevector <16 x i16> %insert, <16 x i16> poison, <16 x i32> zeroinitializer
  %left = shl <16 x i16> %x, %counts
  %logical = lshr <16 x i16> %x, %counts
  %signed = ashr <16 x i16> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %left, ptr %out, align 1
  store <16 x i16> %logical, ptr %p1, align 1
  store <16 x i16> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_avx2_16(ptr %in, ptr %counts, ptr %out) "target-features"="+avx2,-avx512f" {
entry:
  %x = load <16 x i16>, ptr %in, align 1
  %amounts = load <16 x i16>, ptr %counts, align 1
  %left = shl <16 x i16> %x, %amounts
  %logical = lshr <16 x i16> %x, %amounts
  %signed = ashr <16 x i16> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %left, ptr %out, align 1
  store <16 x i16> %logical, ptr %p1, align 1
  store <16 x i16> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_avx2_32(ptr %in, i64 %raw_count, ptr %out) "target-features"="+avx2,-avx512f" {
entry:
  %x = load <8 x i32>, ptr %in, align 1
  %scalar = trunc i64 %raw_count to i32
  %insert = insertelement <8 x i32> poison, i32 %scalar, i64 0
  %counts = shufflevector <8 x i32> %insert, <8 x i32> poison, <8 x i32> zeroinitializer
  %left = shl <8 x i32> %x, %counts
  %logical = lshr <8 x i32> %x, %counts
  %signed = ashr <8 x i32> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <8 x i32> %left, ptr %out, align 1
  store <8 x i32> %logical, ptr %p1, align 1
  store <8 x i32> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_avx2_32(ptr %in, ptr %counts, ptr %out) "target-features"="+avx2,-avx512f" {
entry:
  %x = load <8 x i32>, ptr %in, align 1
  %amounts = load <8 x i32>, ptr %counts, align 1
  %left = shl <8 x i32> %x, %amounts
  %logical = lshr <8 x i32> %x, %amounts
  %signed = ashr <8 x i32> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <8 x i32> %left, ptr %out, align 1
  store <8 x i32> %logical, ptr %p1, align 1
  store <8 x i32> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_avx2_64(ptr %in, i64 %raw_count, ptr %out) "target-features"="+avx2,-avx512f" {
entry:
  %x = load <4 x i64>, ptr %in, align 1
  %insert = insertelement <4 x i64> poison, i64 %raw_count, i64 0
  %counts = shufflevector <4 x i64> %insert, <4 x i64> poison, <4 x i32> zeroinitializer
  %left = shl <4 x i64> %x, %counts
  %logical = lshr <4 x i64> %x, %counts
  %signed = ashr <4 x i64> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <4 x i64> %left, ptr %out, align 1
  store <4 x i64> %logical, ptr %p1, align 1
  store <4 x i64> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_avx2_64(ptr %in, ptr %counts, ptr %out) "target-features"="+avx2,-avx512f" {
entry:
  %x = load <4 x i64>, ptr %in, align 1
  %amounts = load <4 x i64>, ptr %counts, align 1
  %left = shl <4 x i64> %x, %amounts
  %logical = lshr <4 x i64> %x, %amounts
  %signed = ashr <4 x i64> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 32
  %p2 = getelementptr i8, ptr %out, i64 64
  store <4 x i64> %left, ptr %out, align 1
  store <4 x i64> %logical, ptr %p1, align 1
  store <4 x i64> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_avx512_16(ptr %in, i64 %raw_count, ptr %out) "target-features"="+avx2,+avx512f,+avx512vl,+avx512bw" {
entry:
  %x = load <32 x i16>, ptr %in, align 1
  %scalar = trunc i64 %raw_count to i16
  %insert = insertelement <32 x i16> poison, i16 %scalar, i64 0
  %counts = shufflevector <32 x i16> %insert, <32 x i16> poison, <32 x i32> zeroinitializer
  %left = shl <32 x i16> %x, %counts
  %logical = lshr <32 x i16> %x, %counts
  %signed = ashr <32 x i16> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 64
  %p2 = getelementptr i8, ptr %out, i64 128
  store <32 x i16> %left, ptr %out, align 1
  store <32 x i16> %logical, ptr %p1, align 1
  store <32 x i16> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_avx512_16(ptr %in, ptr %counts, ptr %out) "target-features"="+avx2,+avx512f,+avx512vl,+avx512bw" {
entry:
  %x = load <32 x i16>, ptr %in, align 1
  %amounts = load <32 x i16>, ptr %counts, align 1
  %left = shl <32 x i16> %x, %amounts
  %logical = lshr <32 x i16> %x, %amounts
  %signed = ashr <32 x i16> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 64
  %p2 = getelementptr i8, ptr %out, i64 128
  store <32 x i16> %left, ptr %out, align 1
  store <32 x i16> %logical, ptr %p1, align 1
  store <32 x i16> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_avx512_32(ptr %in, i64 %raw_count, ptr %out) "target-features"="+avx2,+avx512f,+avx512vl,+avx512bw" {
entry:
  %x = load <16 x i32>, ptr %in, align 1
  %scalar = trunc i64 %raw_count to i32
  %insert = insertelement <16 x i32> poison, i32 %scalar, i64 0
  %counts = shufflevector <16 x i32> %insert, <16 x i32> poison, <16 x i32> zeroinitializer
  %left = shl <16 x i32> %x, %counts
  %logical = lshr <16 x i32> %x, %counts
  %signed = ashr <16 x i32> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 64
  %p2 = getelementptr i8, ptr %out, i64 128
  store <16 x i32> %left, ptr %out, align 1
  store <16 x i32> %logical, ptr %p1, align 1
  store <16 x i32> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_avx512_32(ptr %in, ptr %counts, ptr %out) "target-features"="+avx2,+avx512f,+avx512vl,+avx512bw" {
entry:
  %x = load <16 x i32>, ptr %in, align 1
  %amounts = load <16 x i32>, ptr %counts, align 1
  %left = shl <16 x i32> %x, %amounts
  %logical = lshr <16 x i32> %x, %amounts
  %signed = ashr <16 x i32> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 64
  %p2 = getelementptr i8, ptr %out, i64 128
  store <16 x i32> %left, ptr %out, align 1
  store <16 x i32> %logical, ptr %p1, align 1
  store <16 x i32> %signed, ptr %p2, align 1
  ret void
}
define void @uniform_avx512_64(ptr %in, i64 %raw_count, ptr %out) "target-features"="+avx2,+avx512f,+avx512vl,+avx512bw" {
entry:
  %x = load <8 x i64>, ptr %in, align 1
  %insert = insertelement <8 x i64> poison, i64 %raw_count, i64 0
  %counts = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> zeroinitializer
  %left = shl <8 x i64> %x, %counts
  %logical = lshr <8 x i64> %x, %counts
  %signed = ashr <8 x i64> %x, %counts
  %p1 = getelementptr i8, ptr %out, i64 64
  %p2 = getelementptr i8, ptr %out, i64 128
  store <8 x i64> %left, ptr %out, align 1
  store <8 x i64> %logical, ptr %p1, align 1
  store <8 x i64> %signed, ptr %p2, align 1
  ret void
}
define void @lanes_avx512_64(ptr %in, ptr %counts, ptr %out) "target-features"="+avx2,+avx512f,+avx512vl,+avx512bw" {
entry:
  %x = load <8 x i64>, ptr %in, align 1
  %amounts = load <8 x i64>, ptr %counts, align 1
  %left = shl <8 x i64> %x, %amounts
  %logical = lshr <8 x i64> %x, %amounts
  %signed = ashr <8 x i64> %x, %amounts
  %p1 = getelementptr i8, ptr %out, i64 64
  %p2 = getelementptr i8, ptr %out, i64 128
  store <8 x i64> %left, ptr %out, align 1
  store <8 x i64> %logical, ptr %p1, align 1
  store <8 x i64> %signed, ptr %p2, align 1
  ret void
}

; Only one count consumer: fold ordinary loads, retain volatile loads.
define void @only_ashr_avx2(ptr %in, ptr %counts, ptr %out) "target-features"="+avx2,-avx512f" {
entry:
  %x = load <8 x i32>, ptr %in, align 1
  %n = load <8 x i32>, ptr %counts, align 1
  %r = ashr <8 x i32> %x, %n
  store <8 x i32> %r, ptr %out, align 1
  ret void
}
define void @volatile_ashr_avx2(ptr %in, ptr %counts, ptr %out) "target-features"="+avx2,-avx512f" {
entry:
  %x = load <8 x i32>, ptr %in, align 1
  %n = load volatile <8 x i32>, ptr %counts, align 1
  %r = ashr <8 x i32> %x, %n
  store <8 x i32> %r, ptr %out, align 1
  ret void
}
