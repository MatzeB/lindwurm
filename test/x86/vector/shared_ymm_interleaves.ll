target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @interleave_f64(ptr %pa, ptr %pb, ptr %out) #0 {
  %a = load <4 x double>, ptr %pa, align 1
  %b = load <4 x double>, ptr %pb, align 1
  %low = shufflevector <4 x double> %a, <4 x double> %b, <4 x i32> <i32 0, i32 4, i32 1, i32 5>
  %high = shufflevector <4 x double> %a, <4 x double> %b, <4 x i32> <i32 2, i32 6, i32 3, i32 7>
  store <4 x double> %low, ptr %out, align 1
  %q = getelementptr i8, ptr %out, i64 32
  store <4 x double> %high, ptr %q, align 1
  ret void
}

define void @interleave_i32(ptr %pa, ptr %pb, ptr %out) #0 {
  %a = load <8 x i32>, ptr %pa, align 1
  %b = load <8 x i32>, ptr %pb, align 1
  %low = shufflevector <8 x i32> %a, <8 x i32> %b, <8 x i32> <i32 0, i32 8, i32 1, i32 9, i32 2, i32 10, i32 3, i32 11>
  %high = shufflevector <8 x i32> %a, <8 x i32> %b, <8 x i32> <i32 4, i32 12, i32 5, i32 13, i32 6, i32 14, i32 7, i32 15>
  store <8 x i32> %low, ptr %out, align 1
  %q = getelementptr i8, ptr %out, i64 32
  store <8 x i32> %high, ptr %q, align 1
  ret void
}

define void @interleave_i16(ptr %pa, ptr %pb, ptr %out) #0 {
  %a = load <16 x i16>, ptr %pa, align 1
  %b = load <16 x i16>, ptr %pb, align 1
  %low = shufflevector <16 x i16> %a, <16 x i16> %b, <16 x i32> <i32 0, i32 16, i32 1, i32 17, i32 2, i32 18, i32 3, i32 19, i32 4, i32 20, i32 5, i32 21, i32 6, i32 22, i32 7, i32 23>
  %high = shufflevector <16 x i16> %a, <16 x i16> %b, <16 x i32> <i32 8, i32 24, i32 9, i32 25, i32 10, i32 26, i32 11, i32 27, i32 12, i32 28, i32 13, i32 29, i32 14, i32 30, i32 15, i32 31>
  store <16 x i16> %low, ptr %out, align 1
  %q = getelementptr i8, ptr %out, i64 32
  store <16 x i16> %high, ptr %q, align 1
  ret void
}

define void @interleave_i8(ptr %pa, ptr %pb, ptr %out) #0 {
  %a = load <32 x i8>, ptr %pa, align 1
  %b = load <32 x i8>, ptr %pb, align 1
  %low = shufflevector <32 x i8> %a, <32 x i8> %b, <32 x i32> <i32 0, i32 32, i32 1, i32 33, i32 2, i32 34, i32 3, i32 35, i32 4, i32 36, i32 5, i32 37, i32 6, i32 38, i32 7, i32 39, i32 8, i32 40, i32 9, i32 41, i32 10, i32 42, i32 11, i32 43, i32 12, i32 44, i32 13, i32 45, i32 14, i32 46, i32 15, i32 47>
  %high = shufflevector <32 x i8> %a, <32 x i8> %b, <32 x i32> <i32 16, i32 48, i32 17, i32 49, i32 18, i32 50, i32 19, i32 51, i32 20, i32 52, i32 21, i32 53, i32 22, i32 54, i32 23, i32 55, i32 24, i32 56, i32 25, i32 57, i32 26, i32 58, i32 27, i32 59, i32 28, i32 60, i32 29, i32 61, i32 30, i32 62, i32 31, i32 63>
  store <32 x i8> %low, ptr %out, align 1
  %q = getelementptr i8, ptr %out, i64 32
  store <32 x i8> %high, ptr %q, align 1
  ret void
}
attributes #0 = { "target-features"="+avx2" }
