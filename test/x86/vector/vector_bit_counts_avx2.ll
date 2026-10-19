; Vector ctpop, ctlz and cttz with AVX2: the SSSE3 sequences in VEX form,
; and on YMM registers for 256-bit vectors.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define void @ctpop_v16i8_avx2(ptr %out, ptr %in) #0 {
  %x = load <16 x i8>, ptr %in, align 1
  %r = call <16 x i8> @llvm.ctpop.v16i8(<16 x i8> %x)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}
define void @ctpop_v8i16_avx2(ptr %out, ptr %in) #0 {
  %x = load <8 x i16>, ptr %in, align 1
  %r = call <8 x i16> @llvm.ctpop.v8i16(<8 x i16> %x)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}
define void @ctpop_v4i32_avx2(ptr %out, ptr %in) #0 {
  %x = load <4 x i32>, ptr %in, align 1
  %r = call <4 x i32> @llvm.ctpop.v4i32(<4 x i32> %x)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}
define void @ctpop_v2i64_avx2(ptr %out, ptr %in) #0 {
  %x = load <2 x i64>, ptr %in, align 1
  %r = call <2 x i64> @llvm.ctpop.v2i64(<2 x i64> %x)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}
define void @ctlz_v16i8_avx2(ptr %out, ptr %in) #0 {
  %x = load <16 x i8>, ptr %in, align 1
  %r = call <16 x i8> @llvm.ctlz.v16i8(<16 x i8> %x, i1 false)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}
define void @ctlz_v8i16_avx2(ptr %out, ptr %in) #0 {
  %x = load <8 x i16>, ptr %in, align 1
  %r = call <8 x i16> @llvm.ctlz.v8i16(<8 x i16> %x, i1 false)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}
define void @ctlz_v4i32_avx2(ptr %out, ptr %in) #0 {
  %x = load <4 x i32>, ptr %in, align 1
  %r = call <4 x i32> @llvm.ctlz.v4i32(<4 x i32> %x, i1 false)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}
define void @ctlz_v2i64_avx2(ptr %out, ptr %in) #0 {
  %x = load <2 x i64>, ptr %in, align 1
  %r = call <2 x i64> @llvm.ctlz.v2i64(<2 x i64> %x, i1 false)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}
define void @cttz_v16i8_avx2(ptr %out, ptr %in) #0 {
  %x = load <16 x i8>, ptr %in, align 1
  %r = call <16 x i8> @llvm.cttz.v16i8(<16 x i8> %x, i1 false)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}
define void @cttz_v8i16_avx2(ptr %out, ptr %in) #0 {
  %x = load <8 x i16>, ptr %in, align 1
  %r = call <8 x i16> @llvm.cttz.v8i16(<8 x i16> %x, i1 false)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}
define void @cttz_v4i32_avx2(ptr %out, ptr %in) #0 {
  %x = load <4 x i32>, ptr %in, align 1
  %r = call <4 x i32> @llvm.cttz.v4i32(<4 x i32> %x, i1 false)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}
define void @cttz_v2i64_avx2(ptr %out, ptr %in) #0 {
  %x = load <2 x i64>, ptr %in, align 1
  %r = call <2 x i64> @llvm.cttz.v2i64(<2 x i64> %x, i1 false)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}
define void @ctpop_v8i32_avx2(ptr %out, ptr %in) #0 {
  %x = load <8 x i32>, ptr %in, align 1
  %r = call <8 x i32> @llvm.ctpop.v8i32(<8 x i32> %x)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}
define void @ctlz_v32i8_avx2(ptr %out, ptr %in) #0 {
  %x = load <32 x i8>, ptr %in, align 1
  %r = call <32 x i8> @llvm.ctlz.v32i8(<32 x i8> %x, i1 false)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}
define void @cttz_v4i64_avx2(ptr %out, ptr %in) #0 {
  %x = load <4 x i64>, ptr %in, align 1
  %r = call <4 x i64> @llvm.cttz.v4i64(<4 x i64> %x, i1 false)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}
define void @ctpop_v2i32_avx2(ptr %out, ptr %in) #0 {
  %x = load <2 x i32>, ptr %in, align 1
  %r = call <2 x i32> @llvm.ctpop.v2i32(<2 x i32> %x)
  store <2 x i32> %r, ptr %out, align 1
  ret void
}
define void @ctlz_v8i8_avx2(ptr %out, ptr %in) #0 {
  %x = load <8 x i8>, ptr %in, align 1
  %r = call <8 x i8> @llvm.ctlz.v8i8(<8 x i8> %x, i1 false)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}
declare <2 x i64> @llvm.ctlz.v2i64(<2 x i64>, i1) #1
declare <4 x i32> @llvm.ctlz.v4i32(<4 x i32>, i1) #1
declare <8 x i8> @llvm.ctlz.v8i8(<8 x i8>, i1) #1
declare <8 x i16> @llvm.ctlz.v8i16(<8 x i16>, i1) #1
declare <16 x i8> @llvm.ctlz.v16i8(<16 x i8>, i1) #1
declare <32 x i8> @llvm.ctlz.v32i8(<32 x i8>, i1) #1
declare <2 x i32> @llvm.ctpop.v2i32(<2 x i32>) #1
declare <2 x i64> @llvm.ctpop.v2i64(<2 x i64>) #1
declare <4 x i32> @llvm.ctpop.v4i32(<4 x i32>) #1
declare <8 x i16> @llvm.ctpop.v8i16(<8 x i16>) #1
declare <8 x i32> @llvm.ctpop.v8i32(<8 x i32>) #1
declare <16 x i8> @llvm.ctpop.v16i8(<16 x i8>) #1
declare <2 x i64> @llvm.cttz.v2i64(<2 x i64>, i1) #1
declare <4 x i32> @llvm.cttz.v4i32(<4 x i32>, i1) #1
declare <4 x i64> @llvm.cttz.v4i64(<4 x i64>, i1) #1
declare <8 x i16> @llvm.cttz.v8i16(<8 x i16>, i1) #1
declare <16 x i8> @llvm.cttz.v16i8(<16 x i8>, i1) #1
attributes #0 = { nounwind "target-features"="+avx2" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
