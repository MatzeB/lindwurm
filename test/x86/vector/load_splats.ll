target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define float @short_float(ptr %p, ptr %out) #0 {
  %v = load float, ptr %p, align 1
  %i = insertelement <2 x float> poison, float %v, i64 0
  %s = shufflevector <2 x float> %i, <2 x float> poison, <2 x i32> zeroinitializer
  store <2 x float> %s, ptr %out, align 1
  ret float %v
}

define float @xmm_float(ptr %p, ptr %out) #1 {
  %v = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %v, i64 0
  %s = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  store <4 x float> %s, ptr %out, align 1
  ret float %v
}

define float @ymm_float(ptr %p, ptr %out) #0 {
  %v = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %v, i64 0
  %s = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  store <8 x float> %s, ptr %out, align 1
  ret float %v
}

define double @xmm_double(ptr %p, ptr %out) #2 {
  %v = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %v, i64 0
  %s = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  store <2 x double> %s, ptr %out, align 1
  ret double %v
}

define double @ymm_double(ptr %p, ptr %out) #0 {
  %v = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %v, i64 0
  %s = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  store <4 x double> %s, ptr %out, align 1
  ret double %v
}

define float @alias_float(ptr %p, ptr %out, ptr %alias) #0 {
  %v = load float, ptr %p, align 1
  store float 9.0, ptr %alias, align 1
  %i = insertelement <4 x float> poison, float %v, i64 0
  %s = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  store <4 x float> %s, ptr %out, align 1
  ret float %v
}

define double @alias_double(ptr %p, ptr %out, ptr %alias) #0 {
  %v = load double, ptr %p, align 1
  store double 9.0, ptr %alias, align 1
  %i = insertelement <4 x double> poison, double %v, i64 0
  %s = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  store <4 x double> %s, ptr %out, align 1
  ret double %v
}

define double @call_double(ptr %p, ptr %out) #0 {
  %v = load double, ptr %p, align 1
  call void @overwrite(ptr %p)
  %i = insertelement <4 x double> poison, double %v, i64 0
  %s = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  store <4 x double> %s, ptr %out, align 1
  ret double %v
}

define float @volatile_float(ptr %p, ptr %out) #0 {
  %v = load volatile float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %v, i64 0
  %s = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  store <4 x float> %s, ptr %out, align 1
  ret float %v
}

define double @volatile_double(ptr %p, ptr %out) #0 {
  %v = load volatile double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %v, i64 0
  %s = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  store <4 x double> %s, ptr %out, align 1
  ret double %v
}

define float @sse2_float(ptr %p, ptr %out) #3 {
  %v = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %v, i64 0
  %s = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  store <4 x float> %s, ptr %out, align 1
  ret float %v
}

define double @sse2_double(ptr %p, ptr %out) #3 {
  %v = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %v, i64 0
  %s = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  store <2 x double> %s, ptr %out, align 1
  ret double %v
}

define void @overwrite(ptr %p) #4 {
  store double 9.0, ptr %p, align 1
  ret void
}

define double @mixed_widths(ptr %p, ptr %wide, ptr %narrow, ptr %alias) #0 {
  %v = load double, ptr %p, align 1
  store double 9.0, ptr %alias, align 1
  %i = insertelement <4 x double> poison, double %v, i64 0
  %s = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  store <4 x double> %s, ptr %wide, align 1
  %j = insertelement <2 x double> poison, double %v, i64 0
  %t = shufflevector <2 x double> %j, <2 x double> poison, <2 x i32> zeroinitializer
  store <2 x double> %t, ptr %narrow, align 1
  ret double %v
}

define void @cross_block(ptr %p, ptr %out, i1 %condition) #0 {
  %v = load double, ptr %p, align 1
  br i1 %condition, label %yes, label %done
yes:
  store double 9.0, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %v, i64 0
  %s = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  store <4 x double> %s, ptr %out, align 1
  br label %done
done:
  ret void
}

define void @partial_mask(ptr %p, ptr %out) #0 {
  %v = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %v, i64 0
  %s = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> <i32 0, i32 poison, i32 0, i32 poison>
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define double @conditional_widths(ptr %p, ptr %narrow, ptr %wide, i1 %condition) #0 {
  %v = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %v, i64 0
  %s = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  store <2 x double> %s, ptr %narrow, align 1
  br i1 %condition, label %yes, label %done
yes:
  store double 9.0, ptr %p, align 1
  %j = insertelement <4 x double> poison, double %v, i64 0
  %t = shufflevector <4 x double> %j, <4 x double> poison, <4 x i32> zeroinitializer
  store <4 x double> %t, ptr %wide, align 1
  br label %done
done:
  ret double %v
}

attributes #0 = { "target-cpu"="x86-64-v3" }
attributes #1 = { "target-features"="+avx,-avx2" }
attributes #2 = { "target-features"="+sse3,-avx,-avx2" }
attributes #3 = { "target-features"="+sse2,-sse3,-avx,-avx2" }
attributes #4 = { noinline }
