; The forms of float_minmax_vectors.ll in ZMM registers (float_minmax_zmm_asm.mi).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define <16 x float> @maxnum_v16f32(<16 x float> %a, <16 x float> %b) #0 {
  %r = call <16 x float> @llvm.maxnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @maxnum_v16f32_fast(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan nsz <16 x float> @llvm.maxnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @maxnum_v16f32_nnan(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan <16 x float> @llvm.maxnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <8 x double> @maxnum_v8f64(<8 x double> %a, <8 x double> %b) #0 {
  %r = call <8 x double> @llvm.maxnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @maxnum_v8f64_fast(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan nsz <8 x double> @llvm.maxnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @maxnum_v8f64_nnan(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan <8 x double> @llvm.maxnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <16 x float> @minnum_v16f32(<16 x float> %a, <16 x float> %b) #0 {
  %r = call <16 x float> @llvm.minnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @minnum_v16f32_fast(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan nsz <16 x float> @llvm.minnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @minnum_v16f32_nnan(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan <16 x float> @llvm.minnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <8 x double> @minnum_v8f64(<8 x double> %a, <8 x double> %b) #0 {
  %r = call <8 x double> @llvm.minnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @minnum_v8f64_fast(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan nsz <8 x double> @llvm.minnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @minnum_v8f64_nnan(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan <8 x double> @llvm.minnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <16 x float> @maximum_v16f32(<16 x float> %a, <16 x float> %b) #0 {
  %r = call <16 x float> @llvm.maximum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @maximum_v16f32_fast(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan nsz <16 x float> @llvm.maximum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @maximum_v16f32_nnan(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan <16 x float> @llvm.maximum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <8 x double> @maximum_v8f64(<8 x double> %a, <8 x double> %b) #0 {
  %r = call <8 x double> @llvm.maximum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @maximum_v8f64_fast(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan nsz <8 x double> @llvm.maximum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @maximum_v8f64_nnan(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan <8 x double> @llvm.maximum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <16 x float> @minimum_v16f32(<16 x float> %a, <16 x float> %b) #0 {
  %r = call <16 x float> @llvm.minimum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @minimum_v16f32_fast(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan nsz <16 x float> @llvm.minimum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @minimum_v16f32_nnan(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan <16 x float> @llvm.minimum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <8 x double> @minimum_v8f64(<8 x double> %a, <8 x double> %b) #0 {
  %r = call <8 x double> @llvm.minimum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @minimum_v8f64_fast(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan nsz <8 x double> @llvm.minimum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @minimum_v8f64_nnan(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan <8 x double> @llvm.minimum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <16 x float> @maximumnum_v16f32(<16 x float> %a, <16 x float> %b) #0 {
  %r = call <16 x float> @llvm.maximumnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @maximumnum_v16f32_fast(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan nsz <16 x float> @llvm.maximumnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @maximumnum_v16f32_nnan(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan <16 x float> @llvm.maximumnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <8 x double> @maximumnum_v8f64(<8 x double> %a, <8 x double> %b) #0 {
  %r = call <8 x double> @llvm.maximumnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @maximumnum_v8f64_fast(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan nsz <8 x double> @llvm.maximumnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @maximumnum_v8f64_nnan(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan <8 x double> @llvm.maximumnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <16 x float> @minimumnum_v16f32(<16 x float> %a, <16 x float> %b) #0 {
  %r = call <16 x float> @llvm.minimumnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @minimumnum_v16f32_fast(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan nsz <16 x float> @llvm.minimumnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <16 x float> @minimumnum_v16f32_nnan(<16 x float> %a, <16 x float> %b) #0 {
  %r = call nnan <16 x float> @llvm.minimumnum.v16f32(<16 x float> %a, <16 x float> %b)
  ret <16 x float> %r
}

define <8 x double> @minimumnum_v8f64(<8 x double> %a, <8 x double> %b) #0 {
  %r = call <8 x double> @llvm.minimumnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @minimumnum_v8f64_fast(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan nsz <8 x double> @llvm.minimumnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define <8 x double> @minimumnum_v8f64_nnan(<8 x double> %a, <8 x double> %b) #0 {
  %r = call nnan <8 x double> @llvm.minimumnum.v8f64(<8 x double> %a, <8 x double> %b)
  ret <8 x double> %r
}

define float @reduce_fmax_v16f32(<16 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fmax.v16f32(<16 x float> %a)
  ret float %r
}

define float @reduce_fmax_v16f32_fast(<16 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fmax.v16f32(<16 x float> %a)
  ret float %r
}

define float @reduce_fmax_v16f32_nnan(<16 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fmax.v16f32(<16 x float> %a)
  ret float %r
}

define double @reduce_fmax_v8f64(<8 x double> %a) #0 {
  %r = call double @llvm.vector.reduce.fmax.v8f64(<8 x double> %a)
  ret double %r
}

define double @reduce_fmax_v8f64_fast(<8 x double> %a) #0 {
  %r = call nnan nsz double @llvm.vector.reduce.fmax.v8f64(<8 x double> %a)
  ret double %r
}

define double @reduce_fmax_v8f64_nnan(<8 x double> %a) #0 {
  %r = call nnan double @llvm.vector.reduce.fmax.v8f64(<8 x double> %a)
  ret double %r
}

define float @reduce_fmin_v16f32(<16 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fmin.v16f32(<16 x float> %a)
  ret float %r
}

define float @reduce_fmin_v16f32_fast(<16 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fmin.v16f32(<16 x float> %a)
  ret float %r
}

define float @reduce_fmin_v16f32_nnan(<16 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fmin.v16f32(<16 x float> %a)
  ret float %r
}

define double @reduce_fmin_v8f64(<8 x double> %a) #0 {
  %r = call double @llvm.vector.reduce.fmin.v8f64(<8 x double> %a)
  ret double %r
}

define double @reduce_fmin_v8f64_fast(<8 x double> %a) #0 {
  %r = call nnan nsz double @llvm.vector.reduce.fmin.v8f64(<8 x double> %a)
  ret double %r
}

define double @reduce_fmin_v8f64_nnan(<8 x double> %a) #0 {
  %r = call nnan double @llvm.vector.reduce.fmin.v8f64(<8 x double> %a)
  ret double %r
}

define float @reduce_fmaximum_v16f32(<16 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fmaximum.v16f32(<16 x float> %a)
  ret float %r
}

define float @reduce_fmaximum_v16f32_fast(<16 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fmaximum.v16f32(<16 x float> %a)
  ret float %r
}

define float @reduce_fmaximum_v16f32_nnan(<16 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fmaximum.v16f32(<16 x float> %a)
  ret float %r
}

define double @reduce_fmaximum_v8f64(<8 x double> %a) #0 {
  %r = call double @llvm.vector.reduce.fmaximum.v8f64(<8 x double> %a)
  ret double %r
}

define double @reduce_fmaximum_v8f64_fast(<8 x double> %a) #0 {
  %r = call nnan nsz double @llvm.vector.reduce.fmaximum.v8f64(<8 x double> %a)
  ret double %r
}

define double @reduce_fmaximum_v8f64_nnan(<8 x double> %a) #0 {
  %r = call nnan double @llvm.vector.reduce.fmaximum.v8f64(<8 x double> %a)
  ret double %r
}

define float @reduce_fminimum_v16f32(<16 x float> %a) #0 {
  %r = call float @llvm.vector.reduce.fminimum.v16f32(<16 x float> %a)
  ret float %r
}

define float @reduce_fminimum_v16f32_fast(<16 x float> %a) #0 {
  %r = call nnan nsz float @llvm.vector.reduce.fminimum.v16f32(<16 x float> %a)
  ret float %r
}

define float @reduce_fminimum_v16f32_nnan(<16 x float> %a) #0 {
  %r = call nnan float @llvm.vector.reduce.fminimum.v16f32(<16 x float> %a)
  ret float %r
}

define double @reduce_fminimum_v8f64(<8 x double> %a) #0 {
  %r = call double @llvm.vector.reduce.fminimum.v8f64(<8 x double> %a)
  ret double %r
}

define double @reduce_fminimum_v8f64_fast(<8 x double> %a) #0 {
  %r = call nnan nsz double @llvm.vector.reduce.fminimum.v8f64(<8 x double> %a)
  ret double %r
}

define double @reduce_fminimum_v8f64_nnan(<8 x double> %a) #0 {
  %r = call nnan double @llvm.vector.reduce.fminimum.v8f64(<8 x double> %a)
  ret double %r
}

declare <16 x float> @llvm.maxnum.v16f32(<16 x float>, <16 x float>)
declare <8 x double> @llvm.maxnum.v8f64(<8 x double>, <8 x double>)
declare <16 x float> @llvm.minnum.v16f32(<16 x float>, <16 x float>)
declare <8 x double> @llvm.minnum.v8f64(<8 x double>, <8 x double>)
declare <16 x float> @llvm.maximum.v16f32(<16 x float>, <16 x float>)
declare <8 x double> @llvm.maximum.v8f64(<8 x double>, <8 x double>)
declare <16 x float> @llvm.minimum.v16f32(<16 x float>, <16 x float>)
declare <8 x double> @llvm.minimum.v8f64(<8 x double>, <8 x double>)
declare <16 x float> @llvm.maximumnum.v16f32(<16 x float>, <16 x float>)
declare <8 x double> @llvm.maximumnum.v8f64(<8 x double>, <8 x double>)
declare <16 x float> @llvm.minimumnum.v16f32(<16 x float>, <16 x float>)
declare <8 x double> @llvm.minimumnum.v8f64(<8 x double>, <8 x double>)
declare float @llvm.vector.reduce.fmax.v16f32(<16 x float>)
declare double @llvm.vector.reduce.fmax.v8f64(<8 x double>)
declare float @llvm.vector.reduce.fmin.v16f32(<16 x float>)
declare double @llvm.vector.reduce.fmin.v8f64(<8 x double>)
declare float @llvm.vector.reduce.fmaximum.v16f32(<16 x float>)
declare double @llvm.vector.reduce.fmaximum.v8f64(<8 x double>)
declare float @llvm.vector.reduce.fminimum.v16f32(<16 x float>)
declare double @llvm.vector.reduce.fminimum.v8f64(<8 x double>)

attributes #0 = { "target-cpu"="znver5" "tune-cpu"="znver5" "prefer-vector-width"="512" "min-legal-vector-width"="512" }
