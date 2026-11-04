; A shifted packed window uses a scalar read from before a disjoint write.
; Reloading the consecutive bytes is valid only with a memory/state proof.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @shifted_window_f64(ptr %base, ptr %out, i64 %index) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %p, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  store double %update, ptr %written, align 1
  %packed = load <4 x double>, ptr %next, align 1
  %shifted = shufflevector <4 x double> %packed, <4 x double> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x double> %shifted, double %old, i64 0
  %product = fmul <4 x double> %packed, %window
  store <4 x double> %product, ptr %out, align 1
  ret void
}

define void @shifted_window_f32(ptr %base, ptr %out, i64 %index) #0 {
entry:
  %p = getelementptr float, ptr %base, i64 %index
  %prior = getelementptr float, ptr %p, i64 -2
  %written = getelementptr float, ptr %p, i64 -1
  %next = getelementptr float, ptr %p, i64 1
  %old = load float, ptr %p, align 1
  %factor = load float, ptr %prior, align 1
  %update = fmul float %old, %factor
  store float %update, ptr %written, align 1
  %packed = load <4 x float>, ptr %next, align 1
  %shifted = shufflevector <4 x float> %packed, <4 x float> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x float> %shifted, float %old, i64 0
  %product = fmul <4 x float> %packed, %window
  store <4 x float> %product, ptr %out, align 1
  ret void
}

attributes #0 = { "target-features"="+sse2,+sse4.1,+avx,+avx2" }
