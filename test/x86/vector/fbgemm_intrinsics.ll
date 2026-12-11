; Target intrinsics of fbgemm's AVX2 and AVX-512 kernels: AVX/AVX2 masked
; loads and stores (vmaskmovps, vpmaskmovd, as llvm.masked.load/store,
; x86/isel/maskmov_intrinsics.py), cvtps2dq of 128, 256 and 512 bits, the
; last masked and with a static rounding (x86/isel/masked_conversions.py),
; vcvtps2ph, and avx512.mask.gather.dpi.512 as llvm.masked.gather
; (x86/isel/gather_intrinsics.py). Selection: fbgemm_intrinsics_asm.mi.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define <4 x float> @load_ps(ptr %p, <4 x i32> %m) #0 {
  %r = call <4 x float> @llvm.x86.avx.maskload.ps(ptr %p, <4 x i32> %m)
  ret <4 x float> %r
}
define void @store_ps256(ptr %p, <8 x i32> %m, <8 x float> %v) #0 {
  call void @llvm.x86.avx.maskstore.ps.256(ptr %p, <8 x i32> %m, <8 x float> %v)
  ret void
}
define <8 x i32> @load_d256(ptr %p, <8 x i32> %m) #0 {
  %r = call <8 x i32> @llvm.x86.avx2.maskload.d.256(ptr %p, <8 x i32> %m)
  ret <8 x i32> %r
}
define void @store_d256(ptr %p, <8 x i32> %m, <8 x i32> %v) #0 {
  call void @llvm.x86.avx2.maskstore.d.256(ptr %p, <8 x i32> %m, <8 x i32> %v)
  ret void
}
define <8 x i32> @load_d256_const(ptr %p) #0 {
  %r = call <8 x i32> @llvm.x86.avx2.maskload.d.256(ptr %p, <8 x i32> <i32 -1, i32 -1, i32 -1, i32 0, i32 0, i32 0, i32 0, i32 0>)
  ret <8 x i32> %r
}
define <8 x i32> @cvt256(<8 x float> %v) #0 {
  %r = call <8 x i32> @llvm.x86.avx.cvt.ps2dq.256(<8 x float> %v)
  ret <8 x i32> %r
}
define <8 x i32> @cvt256m(ptr %p) #0 {
  %v = load <8 x float>, ptr %p
  %r = call <8 x i32> @llvm.x86.avx.cvt.ps2dq.256(<8 x float> %v)
  ret <8 x i32> %r
}
define <4 x i32> @cvt128(<4 x float> %v) #0 {
  %r = call <4 x i32> @llvm.x86.sse2.cvtps2dq(<4 x float> %v)
  ret <4 x i32> %r
}
define <8 x i16> @ph256(<8 x float> %v) #0 {
  %r = call <8 x i16> @llvm.x86.vcvtps2ph.256(<8 x float> %v, i32 4)
  ret <8 x i16> %r
}
define <8 x i16> @ph128(<4 x float> %v) #0 {
  %r = call <8 x i16> @llvm.x86.vcvtps2ph.128(<4 x float> %v, i32 0)
  ret <8 x i16> %r
}
define void @cvt512(ptr %d, ptr %p, ptr %q, i16 %k) #1 {
  %v = load <16 x float>, ptr %p
  %s = load <16 x i32>, ptr %q
  %r = call <16 x i32> @llvm.x86.avx512.mask.cvtps2dq.512(<16 x float> %v, <16 x i32> %s, i16 %k, i32 4)
  store <16 x i32> %r, ptr %d
  ret void
}
define void @cvt512all(ptr %d, ptr %p) #1 {
  %v = load <16 x float>, ptr %p
  %r = call <16 x i32> @llvm.x86.avx512.mask.cvtps2dq.512(<16 x float> %v, <16 x i32> undef, i16 -1, i32 4)
  store <16 x i32> %r, ptr %d
  ret void
}
define void @cvt512rz(ptr %d, ptr %p) #1 {
  %v = load <16 x float>, ptr %p
  %r = call <16 x i32> @llvm.x86.avx512.mask.cvtps2dq.512(<16 x float> %v, <16 x i32> zeroinitializer, i16 -1, i32 11)
  store <16 x i32> %r, ptr %d
  ret void
}
define void @gather512(ptr %d, ptr %base, ptr %pi, ptr %ps) #1 {
  %idx = load <16 x i32>, ptr %pi
  %k = icmp slt <16 x i32> %idx, splat (i32 1000)
  %src = load <16 x i32>, ptr %ps
  %r = call <16 x i32> @llvm.x86.avx512.mask.gather.dpi.512(<16 x i32> %src, ptr %base, <16 x i32> %idx, <16 x i1> %k, i32 4)
  store <16 x i32> %r, ptr %d
  ret void
}
define void @gather512all(ptr %d, ptr %base, ptr %pi) #1 {
  %idx = load <16 x i32>, ptr %pi
  %r = call <16 x i32> @llvm.x86.avx512.mask.gather.dpi.512(<16 x i32> undef, ptr %base, <16 x i32> %idx, <16 x i1> splat (i1 true), i32 4)
  store <16 x i32> %r, ptr %d
  ret void
}
define void @gather512_dpd(ptr %d, ptr %base, ptr %pi, i8 %k) #1 {
  %idx = load <8 x i32>, ptr %pi
  %m = bitcast i8 %k to <8 x i1>
  %r = call <8 x double> @llvm.x86.avx512.mask.gather.dpd.512(<8 x double> zeroinitializer, ptr %base, <8 x i32> %idx, <8 x i1> %m, i32 8)
  store <8 x double> %r, ptr %d
  ret void
}
define void @gather512_qps(ptr %d, ptr %base, ptr %pi) #1 {
  %idx = load <8 x i64>, ptr %pi
  %r = call <8 x float> @llvm.x86.avx512.mask.gather.qps.512(<8 x float> poison, ptr %base, <8 x i64> %idx, <8 x i1> splat (i1 true), i32 4)
  store <8 x float> %r, ptr %d
  ret void
}
define void @cvtph512_masked(ptr %d, ptr %p, i16 %k) #1 {
  %h = load <16 x i16>, ptr %p
  %s = load <16 x float>, ptr %d
  %r = call <16 x float> @llvm.x86.avx512.mask.vcvtph2ps.512(<16 x i16> %h, <16 x float> %s, i16 %k, i32 4)
  store <16 x float> %r, ptr %d
  ret void
}

declare <4 x float> @llvm.x86.avx.maskload.ps(ptr, <4 x i32>)
declare void @llvm.x86.avx.maskstore.ps.256(ptr, <8 x i32>, <8 x float>)
declare <8 x i32> @llvm.x86.avx2.maskload.d.256(ptr, <8 x i32>)
declare void @llvm.x86.avx2.maskstore.d.256(ptr, <8 x i32>, <8 x i32>)
declare <8 x i32> @llvm.x86.avx.cvt.ps2dq.256(<8 x float>)
declare <4 x i32> @llvm.x86.sse2.cvtps2dq(<4 x float>)
declare <8 x i16> @llvm.x86.vcvtps2ph.256(<8 x float>, i32)
declare <8 x i16> @llvm.x86.vcvtps2ph.128(<4 x float>, i32)
declare <16 x i32> @llvm.x86.avx512.mask.cvtps2dq.512(<16 x float>, <16 x i32>, i16, i32)
declare <16 x i32> @llvm.x86.avx512.mask.gather.dpi.512(<16 x i32>, ptr, <16 x i32>, <16 x i1>, i32)
declare <16 x float> @llvm.x86.avx512.mask.vcvtph2ps.512(<16 x i16>, <16 x float>, i16, i32)
declare <8 x double> @llvm.x86.avx512.mask.gather.dpd.512(<8 x double>, ptr, <8 x i32>, <8 x i1>, i32)
declare <8 x float> @llvm.x86.avx512.mask.gather.qps.512(<8 x float>, ptr, <8 x i64>, <8 x i1>, i32)

attributes #0 = { "target-cpu"="haswell" "target-features"="+avx,+avx2,+f16c,+fma" }
attributes #1 = { "target-cpu"="znver4" "min-legal-vector-width"="512" "target-features"="+avx,+avx2,+f16c,+avx512f,+avx512vl,+avx512bw,+avx512dq,+evex512" }
