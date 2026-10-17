; Exact signed saturation, wide lane order, and nonmatching bounds.
declare <4 x i32> @llvm.smin.v4i32(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.smax.v4i32(<4 x i32>, <4 x i32>)
define void @clamp_normal_4(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <4 x i32>, ptr %p, align 1
  %a = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %x, <4 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <4 x i32> @llvm.smin.v4i32(<4 x i32> <i32 32767, i32 32767, i32 32767, i32 32767>, <4 x i32> %a)
  %r = trunc <4 x i32> %b to <4 x i16>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_reversed_4(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <4 x i32>, ptr %p, align 1
  %a = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %x, <4 x i32> <i32 32767, i32 32767, i32 32767, i32 32767>)
  %b = call <4 x i32> @llvm.smax.v4i32(<4 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768>, <4 x i32> %a)
  %r = trunc <4 x i32> %b to <4 x i16>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_tight_low_4(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <4 x i32>, ptr %p, align 1
  %a = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %x, <4 x i32> <i32 -32767, i32 -32767, i32 -32767, i32 -32767>)
  %b = call <4 x i32> @llvm.smin.v4i32(<4 x i32> <i32 32767, i32 32767, i32 32767, i32 32767>, <4 x i32> %a)
  %r = trunc <4 x i32> %b to <4 x i16>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_tight_high_4(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <4 x i32>, ptr %p, align 1
  %a = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %x, <4 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <4 x i32> @llvm.smin.v4i32(<4 x i32> <i32 32766, i32 32766, i32 32766, i32 32766>, <4 x i32> %a)
  %r = trunc <4 x i32> %b to <4 x i16>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}
declare <8 x i32> @llvm.smin.v8i32(<8 x i32>, <8 x i32>)
declare <8 x i32> @llvm.smax.v8i32(<8 x i32>, <8 x i32>)
define void @clamp_normal_8(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <8 x i32>, ptr %p, align 1
  %a = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %x, <8 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <8 x i32> @llvm.smin.v8i32(<8 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>, <8 x i32> %a)
  %r = trunc <8 x i32> %b to <8 x i16>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_reversed_8(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <8 x i32>, ptr %p, align 1
  %a = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %x, <8 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>)
  %b = call <8 x i32> @llvm.smax.v8i32(<8 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>, <8 x i32> %a)
  %r = trunc <8 x i32> %b to <8 x i16>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_tight_low_8(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <8 x i32>, ptr %p, align 1
  %a = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %x, <8 x i32> <i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767>)
  %b = call <8 x i32> @llvm.smin.v8i32(<8 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>, <8 x i32> %a)
  %r = trunc <8 x i32> %b to <8 x i16>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_tight_high_8(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <8 x i32>, ptr %p, align 1
  %a = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %x, <8 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <8 x i32> @llvm.smin.v8i32(<8 x i32> <i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766>, <8 x i32> %a)
  %r = trunc <8 x i32> %b to <8 x i16>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}
declare <16 x i32> @llvm.smin.v16i32(<16 x i32>, <16 x i32>)
declare <16 x i32> @llvm.smax.v16i32(<16 x i32>, <16 x i32>)
define void @clamp_normal_16(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <16 x i32>, ptr %p, align 1
  %a = call <16 x i32> @llvm.smax.v16i32(<16 x i32> %x, <16 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <16 x i32> @llvm.smin.v16i32(<16 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>, <16 x i32> %a)
  %r = trunc <16 x i32> %b to <16 x i16>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_reversed_16(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <16 x i32>, ptr %p, align 1
  %a = call <16 x i32> @llvm.smin.v16i32(<16 x i32> %x, <16 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>)
  %b = call <16 x i32> @llvm.smax.v16i32(<16 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>, <16 x i32> %a)
  %r = trunc <16 x i32> %b to <16 x i16>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_tight_low_16(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <16 x i32>, ptr %p, align 1
  %a = call <16 x i32> @llvm.smax.v16i32(<16 x i32> %x, <16 x i32> <i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767, i32 -32767>)
  %b = call <16 x i32> @llvm.smin.v16i32(<16 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>, <16 x i32> %a)
  %r = trunc <16 x i32> %b to <16 x i16>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_tight_high_16(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <16 x i32>, ptr %p, align 1
  %a = call <16 x i32> @llvm.smax.v16i32(<16 x i32> %x, <16 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <16 x i32> @llvm.smin.v16i32(<16 x i32> <i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766, i32 32766>, <16 x i32> %a)
  %r = trunc <16 x i32> %b to <16 x i16>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_loose_low_4(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <4 x i32>, ptr %p, align 1
  %a = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %x, <4 x i32> <i32 -32769, i32 -32769, i32 -32769, i32 -32769>)
  %b = call <4 x i32> @llvm.smin.v4i32(<4 x i32> <i32 32767, i32 32767, i32 32767, i32 32767>, <4 x i32> %a)
  %r = trunc <4 x i32> %b to <4 x i16>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_loose_high_4(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <4 x i32>, ptr %p, align 1
  %a = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %x, <4 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <4 x i32> @llvm.smin.v4i32(<4 x i32> <i32 32768, i32 32768, i32 32768, i32 32768>, <4 x i32> %a)
  %r = trunc <4 x i32> %b to <4 x i16>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_loose_low_8(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <8 x i32>, ptr %p, align 1
  %a = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %x, <8 x i32> <i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769>)
  %b = call <8 x i32> @llvm.smin.v8i32(<8 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>, <8 x i32> %a)
  %r = trunc <8 x i32> %b to <8 x i16>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_loose_high_8(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <8 x i32>, ptr %p, align 1
  %a = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %x, <8 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <8 x i32> @llvm.smin.v8i32(<8 x i32> <i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768>, <8 x i32> %a)
  %r = trunc <8 x i32> %b to <8 x i16>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_loose_low_16(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <16 x i32>, ptr %p, align 1
  %a = call <16 x i32> @llvm.smax.v16i32(<16 x i32> %x, <16 x i32> <i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769, i32 -32769>)
  %b = call <16 x i32> @llvm.smin.v16i32(<16 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>, <16 x i32> %a)
  %r = trunc <16 x i32> %b to <16 x i16>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}
define void @clamp_loose_high_16(ptr %p, ptr %out) "target-features"="+avx2" {
  %x = load <16 x i32>, ptr %p, align 1
  %a = call <16 x i32> @llvm.smax.v16i32(<16 x i32> %x, <16 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <16 x i32> @llvm.smin.v16i32(<16 x i32> <i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768, i32 32768>, <16 x i32> %a)
  %r = trunc <16 x i32> %b to <16 x i16>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @clamp_sse2_4(ptr %p, ptr %out) "target-features"="+sse2" {
  %x = load <4 x i32>, ptr %p, align 1
  %a = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %x, <4 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <4 x i32> @llvm.smin.v4i32(<4 x i32> <i32 32767, i32 32767, i32 32767, i32 32767>, <4 x i32> %a)
  %r = trunc <4 x i32> %b to <4 x i16>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @clamp_sse2_8(ptr %p, ptr %out) "target-features"="+sse2" {
  %x = load <8 x i32>, ptr %p, align 1
  %a = call <8 x i32> @llvm.smax.v8i32(<8 x i32> %x, <8 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <8 x i32> @llvm.smin.v8i32(<8 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>, <8 x i32> %a)
  %r = trunc <8 x i32> %b to <8 x i16>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

; Escaping intermediate clamps must still work without packed i32 min/max.
define void @clamp_escape_4(ptr %p, ptr %out, ptr %extra) "target-features"="+sse2" {
  %x = load <4 x i32>, ptr %p, align 1
  %a = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %x, <4 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  store <4 x i32> %a, ptr %extra, align 1
  %b = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %a, <4 x i32> <i32 32767, i32 32767, i32 32767, i32 32767>)
  %r = trunc <4 x i32> %b to <4 x i16>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

declare <1 x i32> @llvm.smin.v1i32(<1 x i32>, <1 x i32>)
declare <1 x i32> @llvm.smax.v1i32(<1 x i32>, <1 x i32>)
define void @clamp_sse2_1(ptr %p, ptr %out) "target-features"="+sse2" {
  %x = load <1 x i32>, ptr %p, align 1
  %a = call <1 x i32> @llvm.smax.v1i32(<1 x i32> %x, <1 x i32> <i32 -32768>)
  %b = call <1 x i32> @llvm.smin.v1i32(<1 x i32> <i32 32767>, <1 x i32> %a)
  %r = trunc <1 x i32> %b to <1 x i16>
  store <1 x i16> %r, ptr %out, align 1
  ret void
}
declare <2 x i32> @llvm.smin.v2i32(<2 x i32>, <2 x i32>)
declare <2 x i32> @llvm.smax.v2i32(<2 x i32>, <2 x i32>)
define void @clamp_sse2_2(ptr %p, ptr %out) "target-features"="+sse2" {
  %x = load <2 x i32>, ptr %p, align 1
  %a = call <2 x i32> @llvm.smax.v2i32(<2 x i32> %x, <2 x i32> <i32 -32768, i32 -32768>)
  %b = call <2 x i32> @llvm.smin.v2i32(<2 x i32> <i32 32767, i32 32767>, <2 x i32> %a)
  %r = trunc <2 x i32> %b to <2 x i16>
  store <2 x i16> %r, ptr %out, align 1
  ret void
}
declare <3 x i32> @llvm.smin.v3i32(<3 x i32>, <3 x i32>)
declare <3 x i32> @llvm.smax.v3i32(<3 x i32>, <3 x i32>)
define void @clamp_sse2_3(ptr %p, ptr %out) "target-features"="+sse2" {
  %x = load <3 x i32>, ptr %p, align 1
  %a = call <3 x i32> @llvm.smax.v3i32(<3 x i32> %x, <3 x i32> <i32 -32768, i32 -32768, i32 -32768>)
  %b = call <3 x i32> @llvm.smin.v3i32(<3 x i32> <i32 32767, i32 32767, i32 32767>, <3 x i32> %a)
  %r = trunc <3 x i32> %b to <3 x i16>
  store <3 x i16> %r, ptr %out, align 1
  ret void
}
declare <5 x i32> @llvm.smin.v5i32(<5 x i32>, <5 x i32>)
declare <5 x i32> @llvm.smax.v5i32(<5 x i32>, <5 x i32>)
define void @clamp_sse2_5(ptr %p, ptr %out) "target-features"="+sse2" {
  %x = load <5 x i32>, ptr %p, align 1
  %a = call <5 x i32> @llvm.smax.v5i32(<5 x i32> %x, <5 x i32> <i32 -32768, i32 -32768, i32 -32768, i32 -32768, i32 -32768>)
  %b = call <5 x i32> @llvm.smin.v5i32(<5 x i32> <i32 32767, i32 32767, i32 32767, i32 32767, i32 32767>, <5 x i32> %a)
  %r = trunc <5 x i32> %b to <5 x i16>
  store <5 x i16> %r, ptr %out, align 1
  ret void
}
