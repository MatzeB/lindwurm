target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
define void @blend_sse2_float2(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-ssse3,-sse4.1,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %r = shufflevector <2 x float> %x, <2 x float> %y, <2 x i32> <i32 0, i32 3>
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @blend_sse2_word2(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-ssse3,-sse4.1,-avx" {
  %x = load <2 x i16>, ptr %a, align 1
  %y = load <2 x i16>, ptr %b, align 1
  %r = shufflevector <2 x i16> %x, <2 x i16> %y, <2 x i32> <i32 0, i32 3>
  store <2 x i16> %r, ptr %out, align 1
  ret void
}
define void @blend_sse2_word4(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-ssse3,-sse4.1,-avx" {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %r = shufflevector <4 x i16> %x, <4 x i16> %y, <4 x i32> <i32 0, i32 5, i32 2, i32 7>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}
define void @blend_ssse3_float2(ptr %a, ptr %b, ptr %out) "target-features"="+ssse3,-sse4.1,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %r = shufflevector <2 x float> %x, <2 x float> %y, <2 x i32> <i32 0, i32 3>
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @blend_ssse3_word2(ptr %a, ptr %b, ptr %out) "target-features"="+ssse3,-sse4.1,-avx" {
  %x = load <2 x i16>, ptr %a, align 1
  %y = load <2 x i16>, ptr %b, align 1
  %r = shufflevector <2 x i16> %x, <2 x i16> %y, <2 x i32> <i32 0, i32 3>
  store <2 x i16> %r, ptr %out, align 1
  ret void
}
define void @blend_ssse3_word4(ptr %a, ptr %b, ptr %out) "target-features"="+ssse3,-sse4.1,-avx" {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %r = shufflevector <4 x i16> %x, <4 x i16> %y, <4 x i32> <i32 0, i32 5, i32 2, i32 7>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}
define void @blend_sse41_float2(ptr %a, ptr %b, ptr %out) "target-features"="+sse4.1,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %r = shufflevector <2 x float> %x, <2 x float> %y, <2 x i32> <i32 0, i32 3>
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @blend_sse41_word2(ptr %a, ptr %b, ptr %out) "target-features"="+sse4.1,-avx" {
  %x = load <2 x i16>, ptr %a, align 1
  %y = load <2 x i16>, ptr %b, align 1
  %r = shufflevector <2 x i16> %x, <2 x i16> %y, <2 x i32> <i32 0, i32 3>
  store <2 x i16> %r, ptr %out, align 1
  ret void
}
define void @blend_sse41_word4(ptr %a, ptr %b, ptr %out) "target-features"="+sse4.1,-avx" {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %r = shufflevector <4 x i16> %x, <4 x i16> %y, <4 x i32> <i32 0, i32 5, i32 2, i32 7>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}
define void @blend_avx2_float2(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %r = shufflevector <2 x float> %x, <2 x float> %y, <2 x i32> <i32 0, i32 3>
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @blend_avx2_word2(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <2 x i16>, ptr %a, align 1
  %y = load <2 x i16>, ptr %b, align 1
  %r = shufflevector <2 x i16> %x, <2 x i16> %y, <2 x i32> <i32 0, i32 3>
  store <2 x i16> %r, ptr %out, align 1
  ret void
}
define void @blend_avx2_word4(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %r = shufflevector <4 x i16> %x, <4 x i16> %y, <4 x i32> <i32 0, i32 5, i32 2, i32 7>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}
