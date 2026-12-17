; Vector floating-point minimums and maximums and their reductions, plain,
; with nnan and with nnan nsz, which need neither the NaN nor the zero steps
; (float_minmax_vectors_check.ll, cg.float_minmax_vectors.t).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define <4 x float> @maxnum_v4f32(<4 x float> %a, <4 x float> %b) #0 {
  %r = call <4 x float> @llvm.maxnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @maxnum_v4f32_fast(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan nsz <4 x float> @llvm.maxnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @maxnum_v4f32_nnan(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan <4 x float> @llvm.maxnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <2 x double> @maxnum_v2f64(<2 x double> %a, <2 x double> %b) #0 {
  %r = call <2 x double> @llvm.maxnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @maxnum_v2f64_fast(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan nsz <2 x double> @llvm.maxnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @maxnum_v2f64_nnan(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan <2 x double> @llvm.maxnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <8 x float> @maxnum_v8f32(<8 x float> %a, <8 x float> %b) #0 {
  %r = call <8 x float> @llvm.maxnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @maxnum_v8f32_fast(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan nsz <8 x float> @llvm.maxnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @maxnum_v8f32_nnan(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan <8 x float> @llvm.maxnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <4 x double> @maxnum_v4f64(<4 x double> %a, <4 x double> %b) #0 {
  %r = call <4 x double> @llvm.maxnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @maxnum_v4f64_fast(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan nsz <4 x double> @llvm.maxnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @maxnum_v4f64_nnan(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan <4 x double> @llvm.maxnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x float> @minnum_v4f32(<4 x float> %a, <4 x float> %b) #0 {
  %r = call <4 x float> @llvm.minnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @minnum_v4f32_fast(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan nsz <4 x float> @llvm.minnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @minnum_v4f32_nnan(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan <4 x float> @llvm.minnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <2 x double> @minnum_v2f64(<2 x double> %a, <2 x double> %b) #0 {
  %r = call <2 x double> @llvm.minnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @minnum_v2f64_fast(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan nsz <2 x double> @llvm.minnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @minnum_v2f64_nnan(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan <2 x double> @llvm.minnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <8 x float> @minnum_v8f32(<8 x float> %a, <8 x float> %b) #0 {
  %r = call <8 x float> @llvm.minnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @minnum_v8f32_fast(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan nsz <8 x float> @llvm.minnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @minnum_v8f32_nnan(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan <8 x float> @llvm.minnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <4 x double> @minnum_v4f64(<4 x double> %a, <4 x double> %b) #0 {
  %r = call <4 x double> @llvm.minnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @minnum_v4f64_fast(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan nsz <4 x double> @llvm.minnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @minnum_v4f64_nnan(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan <4 x double> @llvm.minnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x float> @maximum_v4f32(<4 x float> %a, <4 x float> %b) #0 {
  %r = call <4 x float> @llvm.maximum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @maximum_v4f32_fast(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan nsz <4 x float> @llvm.maximum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @maximum_v4f32_nnan(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan <4 x float> @llvm.maximum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <2 x double> @maximum_v2f64(<2 x double> %a, <2 x double> %b) #0 {
  %r = call <2 x double> @llvm.maximum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @maximum_v2f64_fast(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan nsz <2 x double> @llvm.maximum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @maximum_v2f64_nnan(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan <2 x double> @llvm.maximum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <8 x float> @maximum_v8f32(<8 x float> %a, <8 x float> %b) #0 {
  %r = call <8 x float> @llvm.maximum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @maximum_v8f32_fast(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan nsz <8 x float> @llvm.maximum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @maximum_v8f32_nnan(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan <8 x float> @llvm.maximum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <4 x double> @maximum_v4f64(<4 x double> %a, <4 x double> %b) #0 {
  %r = call <4 x double> @llvm.maximum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @maximum_v4f64_fast(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan nsz <4 x double> @llvm.maximum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @maximum_v4f64_nnan(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan <4 x double> @llvm.maximum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x float> @minimum_v4f32(<4 x float> %a, <4 x float> %b) #0 {
  %r = call <4 x float> @llvm.minimum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @minimum_v4f32_fast(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan nsz <4 x float> @llvm.minimum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @minimum_v4f32_nnan(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan <4 x float> @llvm.minimum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <2 x double> @minimum_v2f64(<2 x double> %a, <2 x double> %b) #0 {
  %r = call <2 x double> @llvm.minimum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @minimum_v2f64_fast(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan nsz <2 x double> @llvm.minimum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @minimum_v2f64_nnan(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan <2 x double> @llvm.minimum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <8 x float> @minimum_v8f32(<8 x float> %a, <8 x float> %b) #0 {
  %r = call <8 x float> @llvm.minimum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @minimum_v8f32_fast(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan nsz <8 x float> @llvm.minimum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @minimum_v8f32_nnan(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan <8 x float> @llvm.minimum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <4 x double> @minimum_v4f64(<4 x double> %a, <4 x double> %b) #0 {
  %r = call <4 x double> @llvm.minimum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @minimum_v4f64_fast(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan nsz <4 x double> @llvm.minimum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @minimum_v4f64_nnan(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan <4 x double> @llvm.minimum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x float> @maximumnum_v4f32(<4 x float> %a, <4 x float> %b) #0 {
  %r = call <4 x float> @llvm.maximumnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @maximumnum_v4f32_fast(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan nsz <4 x float> @llvm.maximumnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @maximumnum_v4f32_nnan(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan <4 x float> @llvm.maximumnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <2 x double> @maximumnum_v2f64(<2 x double> %a, <2 x double> %b) #0 {
  %r = call <2 x double> @llvm.maximumnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @maximumnum_v2f64_fast(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan nsz <2 x double> @llvm.maximumnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @maximumnum_v2f64_nnan(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan <2 x double> @llvm.maximumnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <8 x float> @maximumnum_v8f32(<8 x float> %a, <8 x float> %b) #0 {
  %r = call <8 x float> @llvm.maximumnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @maximumnum_v8f32_fast(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan nsz <8 x float> @llvm.maximumnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @maximumnum_v8f32_nnan(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan <8 x float> @llvm.maximumnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <4 x double> @maximumnum_v4f64(<4 x double> %a, <4 x double> %b) #0 {
  %r = call <4 x double> @llvm.maximumnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @maximumnum_v4f64_fast(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan nsz <4 x double> @llvm.maximumnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @maximumnum_v4f64_nnan(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan <4 x double> @llvm.maximumnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x float> @minimumnum_v4f32(<4 x float> %a, <4 x float> %b) #0 {
  %r = call <4 x float> @llvm.minimumnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @minimumnum_v4f32_fast(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan nsz <4 x float> @llvm.minimumnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <4 x float> @minimumnum_v4f32_nnan(<4 x float> %a, <4 x float> %b) #0 {
  %r = call nnan <4 x float> @llvm.minimumnum.v4f32(<4 x float> %a, <4 x float> %b)
  ret <4 x float> %r
}

define <2 x double> @minimumnum_v2f64(<2 x double> %a, <2 x double> %b) #0 {
  %r = call <2 x double> @llvm.minimumnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @minimumnum_v2f64_fast(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan nsz <2 x double> @llvm.minimumnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <2 x double> @minimumnum_v2f64_nnan(<2 x double> %a, <2 x double> %b) #0 {
  %r = call nnan <2 x double> @llvm.minimumnum.v2f64(<2 x double> %a, <2 x double> %b)
  ret <2 x double> %r
}

define <8 x float> @minimumnum_v8f32(<8 x float> %a, <8 x float> %b) #0 {
  %r = call <8 x float> @llvm.minimumnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @minimumnum_v8f32_fast(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan nsz <8 x float> @llvm.minimumnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <8 x float> @minimumnum_v8f32_nnan(<8 x float> %a, <8 x float> %b) #0 {
  %r = call nnan <8 x float> @llvm.minimumnum.v8f32(<8 x float> %a, <8 x float> %b)
  ret <8 x float> %r
}

define <4 x double> @minimumnum_v4f64(<4 x double> %a, <4 x double> %b) #0 {
  %r = call <4 x double> @llvm.minimumnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @minimumnum_v4f64_fast(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan nsz <4 x double> @llvm.minimumnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define <4 x double> @minimumnum_v4f64_nnan(<4 x double> %a, <4 x double> %b) #0 {
  %r = call nnan <4 x double> @llvm.minimumnum.v4f64(<4 x double> %a, <4 x double> %b)
  ret <4 x double> %r
}

define float @reduce_fmax_v4f32(<4 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fmax.v4f32(<4 x float> %a)
  ret float %r
}

define float @reduce_fmax_v4f32_fast(<4 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fmax.v4f32(<4 x float> %a)
  ret float %r
}

define float @reduce_fmax_v4f32_nnan(<4 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fmax.v4f32(<4 x float> %a)
  ret float %r
}

define double @reduce_fmax_v4f64(<4 x double> %a) #0 {
  %r = call double @llvm.vector.reduce.fmax.v4f64(<4 x double> %a)
  ret double %r
}

define double @reduce_fmax_v4f64_fast(<4 x double> %a) #0 {
  %r = call nnan nsz double @llvm.vector.reduce.fmax.v4f64(<4 x double> %a)
  ret double %r
}

define double @reduce_fmax_v4f64_nnan(<4 x double> %a) #0 {
  %r = call nnan double @llvm.vector.reduce.fmax.v4f64(<4 x double> %a)
  ret double %r
}

define float @reduce_fmax_v8f32(<8 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fmax.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fmax_v8f32_fast(<8 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fmax.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fmax_v8f32_nnan(<8 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fmax.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fmin_v4f32(<4 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fmin.v4f32(<4 x float> %a)
  ret float %r
}

define float @reduce_fmin_v4f32_fast(<4 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fmin.v4f32(<4 x float> %a)
  ret float %r
}

define float @reduce_fmin_v4f32_nnan(<4 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fmin.v4f32(<4 x float> %a)
  ret float %r
}

define double @reduce_fmin_v4f64(<4 x double> %a) #0 {
  %r = call double @llvm.vector.reduce.fmin.v4f64(<4 x double> %a)
  ret double %r
}

define double @reduce_fmin_v4f64_fast(<4 x double> %a) #0 {
  %r = call nnan nsz double @llvm.vector.reduce.fmin.v4f64(<4 x double> %a)
  ret double %r
}

define double @reduce_fmin_v4f64_nnan(<4 x double> %a) #0 {
  %r = call nnan double @llvm.vector.reduce.fmin.v4f64(<4 x double> %a)
  ret double %r
}

define float @reduce_fmin_v8f32(<8 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fmin.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fmin_v8f32_fast(<8 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fmin.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fmin_v8f32_nnan(<8 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fmin.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fmaximum_v4f32(<4 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fmaximum.v4f32(<4 x float> %a)
  ret float %r
}

define float @reduce_fmaximum_v4f32_fast(<4 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fmaximum.v4f32(<4 x float> %a)
  ret float %r
}

define float @reduce_fmaximum_v4f32_nnan(<4 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fmaximum.v4f32(<4 x float> %a)
  ret float %r
}

define double @reduce_fmaximum_v4f64(<4 x double> %a) #0 {
  %r = call double @llvm.vector.reduce.fmaximum.v4f64(<4 x double> %a)
  ret double %r
}

define double @reduce_fmaximum_v4f64_fast(<4 x double> %a) #0 {
  %r = call nnan nsz double @llvm.vector.reduce.fmaximum.v4f64(<4 x double> %a)
  ret double %r
}

define double @reduce_fmaximum_v4f64_nnan(<4 x double> %a) #0 {
  %r = call nnan double @llvm.vector.reduce.fmaximum.v4f64(<4 x double> %a)
  ret double %r
}

define float @reduce_fmaximum_v8f32(<8 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fmaximum.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fmaximum_v8f32_fast(<8 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fmaximum.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fmaximum_v8f32_nnan(<8 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fmaximum.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fminimum_v4f32(<4 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fminimum.v4f32(<4 x float> %a)
  ret float %r
}

define float @reduce_fminimum_v4f32_fast(<4 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fminimum.v4f32(<4 x float> %a)
  ret float %r
}

define float @reduce_fminimum_v4f32_nnan(<4 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fminimum.v4f32(<4 x float> %a)
  ret float %r
}

define double @reduce_fminimum_v4f64(<4 x double> %a) #0 {
  %r = call double @llvm.vector.reduce.fminimum.v4f64(<4 x double> %a)
  ret double %r
}

define double @reduce_fminimum_v4f64_fast(<4 x double> %a) #0 {
  %r = call nnan nsz double @llvm.vector.reduce.fminimum.v4f64(<4 x double> %a)
  ret double %r
}

define double @reduce_fminimum_v4f64_nnan(<4 x double> %a) #0 {
  %r = call nnan double @llvm.vector.reduce.fminimum.v4f64(<4 x double> %a)
  ret double %r
}

define float @reduce_fminimum_v8f32(<8 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fminimum.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fminimum_v8f32_fast(<8 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fminimum.v8f32(<8 x float> %a)
  ret float %r
}

define float @reduce_fminimum_v8f32_nnan(<8 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fminimum.v8f32(<8 x float> %a)
  ret float %r
}

declare <4 x float> @llvm.maxnum.v4f32(<4 x float>, <4 x float>)
declare <2 x double> @llvm.maxnum.v2f64(<2 x double>, <2 x double>)
declare <8 x float> @llvm.maxnum.v8f32(<8 x float>, <8 x float>)
declare <4 x double> @llvm.maxnum.v4f64(<4 x double>, <4 x double>)
declare <4 x float> @llvm.minnum.v4f32(<4 x float>, <4 x float>)
declare <2 x double> @llvm.minnum.v2f64(<2 x double>, <2 x double>)
declare <8 x float> @llvm.minnum.v8f32(<8 x float>, <8 x float>)
declare <4 x double> @llvm.minnum.v4f64(<4 x double>, <4 x double>)
declare <4 x float> @llvm.maximum.v4f32(<4 x float>, <4 x float>)
declare <2 x double> @llvm.maximum.v2f64(<2 x double>, <2 x double>)
declare <8 x float> @llvm.maximum.v8f32(<8 x float>, <8 x float>)
declare <4 x double> @llvm.maximum.v4f64(<4 x double>, <4 x double>)
declare <4 x float> @llvm.minimum.v4f32(<4 x float>, <4 x float>)
declare <2 x double> @llvm.minimum.v2f64(<2 x double>, <2 x double>)
declare <8 x float> @llvm.minimum.v8f32(<8 x float>, <8 x float>)
declare <4 x double> @llvm.minimum.v4f64(<4 x double>, <4 x double>)
declare <4 x float> @llvm.maximumnum.v4f32(<4 x float>, <4 x float>)
declare <2 x double> @llvm.maximumnum.v2f64(<2 x double>, <2 x double>)
declare <8 x float> @llvm.maximumnum.v8f32(<8 x float>, <8 x float>)
declare <4 x double> @llvm.maximumnum.v4f64(<4 x double>, <4 x double>)
declare <4 x float> @llvm.minimumnum.v4f32(<4 x float>, <4 x float>)
declare <2 x double> @llvm.minimumnum.v2f64(<2 x double>, <2 x double>)
declare <8 x float> @llvm.minimumnum.v8f32(<8 x float>, <8 x float>)
declare <4 x double> @llvm.minimumnum.v4f64(<4 x double>, <4 x double>)
declare float @llvm.vector.reduce.fmax.v4f32(<4 x float>)
declare double @llvm.vector.reduce.fmax.v4f64(<4 x double>)
declare float @llvm.vector.reduce.fmax.v8f32(<8 x float>)
declare float @llvm.vector.reduce.fmin.v4f32(<4 x float>)
declare double @llvm.vector.reduce.fmin.v4f64(<4 x double>)
declare float @llvm.vector.reduce.fmin.v8f32(<8 x float>)
declare float @llvm.vector.reduce.fmaximum.v4f32(<4 x float>)
declare double @llvm.vector.reduce.fmaximum.v4f64(<4 x double>)
declare float @llvm.vector.reduce.fmaximum.v8f32(<8 x float>)
declare float @llvm.vector.reduce.fminimum.v4f32(<4 x float>)
declare double @llvm.vector.reduce.fminimum.v4f64(<4 x double>)
declare float @llvm.vector.reduce.fminimum.v8f32(<8 x float>)

attributes #0 = { "target-cpu"="haswell" "tune-cpu"="znver4" }
