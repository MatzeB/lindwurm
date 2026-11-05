target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
define void @extract_sse2_2_1(ptr %in, ptr %whole, ptr %out) "target-features"="+sse2,-sse3,-avx" {
  %v = load <2 x float>, ptr %in, align 1
  store <2 x float> %v, ptr %whole, align 1
  %lane = extractelement <2 x float> %v, i32 1
  %negated = fneg float %lane
  store float %negated, ptr %out, align 1
  ret void
}
define void @extract_sse3_2_1(ptr %in, ptr %whole, ptr %out) "target-features"="+sse3,-avx" {
  %v = load <2 x float>, ptr %in, align 1
  store <2 x float> %v, ptr %whole, align 1
  %lane = extractelement <2 x float> %v, i32 1
  %negated = fneg float %lane
  store float %negated, ptr %out, align 1
  ret void
}
define void @extract_sse3_4_1(ptr %in, ptr %whole, ptr %out) "target-features"="+sse3,-avx" {
  %v = load <4 x float>, ptr %in, align 1
  store <4 x float> %v, ptr %whole, align 1
  %lane = extractelement <4 x float> %v, i32 1
  %negated = fneg float %lane
  store float %negated, ptr %out, align 1
  ret void
}
define void @extract_avx_4_1(ptr %in, ptr %whole, ptr %out) "target-features"="+avx" {
  %v = load <4 x float>, ptr %in, align 1
  store <4 x float> %v, ptr %whole, align 1
  %lane = extractelement <4 x float> %v, i32 1
  %negated = fneg float %lane
  store float %negated, ptr %out, align 1
  ret void
}
define void @extract_avx2_8_5(ptr %in, ptr %whole, ptr %out) "target-features"="+avx2" {
  %v = load <8 x float>, ptr %in, align 1
  store <8 x float> %v, ptr %whole, align 1
  %lane = extractelement <8 x float> %v, i32 5
  %negated = fneg float %lane
  store float %negated, ptr %out, align 1
  ret void
}
define void @extract_avx2_8_3(ptr %in, ptr %whole, ptr %out) "target-features"="+avx2" {
  %v = load <8 x float>, ptr %in, align 1
  store <8 x float> %v, ptr %whole, align 1
  %lane = extractelement <8 x float> %v, i32 3
  %negated = fneg float %lane
  store float %negated, ptr %out, align 1
  ret void
}
; A multi-lane contiguous slice is not a scalar extract: lane 2 must survive.
define void @contiguous_pair(ptr %in, ptr %whole, ptr %out) "target-features"="+sse3,-avx" {
  %v = load <4 x float>, ptr %in, align 1
  store <4 x float> %v, ptr %whole, align 1
  %pair = shufflevector <4 x float> %v, <4 x float> poison, <2 x i32> <i32 1, i32 2>
  store <2 x float> %pair, ptr %out, align 1
  ret void
}
define void @integer_lane(ptr %in, ptr %whole, ptr %out) "target-features"="+sse3,-sse4.1,-avx" {
  %v = load <4 x i32>, ptr %in, align 1
  store <4 x i32> %v, ptr %whole, align 1
  %lane = extractelement <4 x i32> %v, i32 1
  store i32 %lane, ptr %out, align 1
  ret void
}
