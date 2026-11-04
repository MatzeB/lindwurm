; Consecutive loaded lanes may be reread only after proving state stability.
; The negative cases retain aliases, volatile accesses and shared shuffles.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @window_mutate(ptr)

define void @shifted_window_f64(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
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

define void @shifted_window_f32(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr float, ptr %base, i64 %index
  %prefix = getelementptr float, ptr %p, i64 0
  %prior = getelementptr float, ptr %p, i64 -2
  %written = getelementptr float, ptr %p, i64 -1
  %next = getelementptr float, ptr %p, i64 1
  %old = load float, ptr %prefix, align 1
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

define void @window_f64x2(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  store double %update, ptr %written, align 1
  %packed = load <2 x double>, ptr %next, align 1
  %shifted = shufflevector <2 x double> %packed, <2 x double> poison, <2 x i32> <i32 poison, i32 0>
  %window = insertelement <2 x double> %shifted, double %old, i64 0
  %product = fmul <2 x double> %packed, %window
  store <2 x double> %product, ptr %out, align 1
  ret void
}

define void @window_f32x8(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr float, ptr %base, i64 %index
  %prefix = getelementptr float, ptr %p, i64 0
  %prior = getelementptr float, ptr %p, i64 -2
  %written = getelementptr float, ptr %p, i64 -1
  %next = getelementptr float, ptr %p, i64 1
  %old = load float, ptr %prefix, align 1
  %factor = load float, ptr %prior, align 1
  %update = fmul float %old, %factor
  store float %update, ptr %written, align 1
  %packed = load <8 x float>, ptr %next, align 1
  %shifted = shufflevector <8 x float> %packed, <8 x float> poison, <8 x i32> <i32 poison, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6>
  %window = insertelement <8 x float> %shifted, float %old, i64 0
  %product = fmul <8 x float> %packed, %window
  store <8 x float> %product, ptr %out, align 1
  ret void
}

define void @window_i8(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr i8, ptr %base, i64 %index
  %prefix = getelementptr i8, ptr %p, i64 0
  %prior = getelementptr i8, ptr %p, i64 -2
  %written = getelementptr i8, ptr %p, i64 -1
  %next = getelementptr i8, ptr %p, i64 1
  %old = load i8, ptr %prefix, align 1
  %factor = load i8, ptr %prior, align 1
  %update = xor i8 %old, %factor
  store i8 %update, ptr %written, align 1
  %packed = load <16 x i8>, ptr %next, align 1
  %shifted = shufflevector <16 x i8> %packed, <16 x i8> poison, <16 x i32> <i32 poison, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %window = insertelement <16 x i8> %shifted, i8 %old, i64 0
  %product = xor <16 x i8> %packed, %window
  store <16 x i8> %product, ptr %out, align 1
  ret void
}

define void @window_i16(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr i16, ptr %base, i64 %index
  %prefix = getelementptr i16, ptr %p, i64 0
  %prior = getelementptr i16, ptr %p, i64 -2
  %written = getelementptr i16, ptr %p, i64 -1
  %next = getelementptr i16, ptr %p, i64 1
  %old = load i16, ptr %prefix, align 1
  %factor = load i16, ptr %prior, align 1
  %update = xor i16 %old, %factor
  store i16 %update, ptr %written, align 1
  %packed = load <8 x i16>, ptr %next, align 1
  %shifted = shufflevector <8 x i16> %packed, <8 x i16> poison, <8 x i32> <i32 poison, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6>
  %window = insertelement <8 x i16> %shifted, i16 %old, i64 0
  %product = xor <8 x i16> %packed, %window
  store <8 x i16> %product, ptr %out, align 1
  ret void
}

define void @window_i32(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr i32, ptr %base, i64 %index
  %prefix = getelementptr i32, ptr %p, i64 0
  %prior = getelementptr i32, ptr %p, i64 -2
  %written = getelementptr i32, ptr %p, i64 -1
  %next = getelementptr i32, ptr %p, i64 1
  %old = load i32, ptr %prefix, align 1
  %factor = load i32, ptr %prior, align 1
  %update = xor i32 %old, %factor
  store i32 %update, ptr %written, align 1
  %packed = load <4 x i32>, ptr %next, align 1
  %shifted = shufflevector <4 x i32> %packed, <4 x i32> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x i32> %shifted, i32 %old, i64 0
  %product = xor <4 x i32> %packed, %window
  store <4 x i32> %product, ptr %out, align 1
  ret void
}

define void @window_i64(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr i64, ptr %base, i64 %index
  %prefix = getelementptr i64, ptr %p, i64 0
  %prior = getelementptr i64, ptr %p, i64 -2
  %written = getelementptr i64, ptr %p, i64 -1
  %next = getelementptr i64, ptr %p, i64 1
  %old = load i64, ptr %prefix, align 1
  %factor = load i64, ptr %prior, align 1
  %update = xor i64 %old, %factor
  store i64 %update, ptr %written, align 1
  %packed = load <2 x i64>, ptr %next, align 1
  %shifted = shufflevector <2 x i64> %packed, <2 x i64> poison, <2 x i32> <i32 poison, i32 0>
  %window = insertelement <2 x i64> %shifted, i64 %old, i64 0
  %product = xor <2 x i64> %packed, %window
  store <2 x i64> %product, ptr %out, align 1
  ret void
}

define void @window_overlap(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 0
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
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

define void @window_future_store(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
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

define void @window_partial_overlap(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  %byte = getelementptr i8, ptr %p, i64 3
  store i8 83, ptr %byte, align 1
  %packed = load <4 x double>, ptr %next, align 1
  %shifted = shufflevector <4 x double> %packed, <4 x double> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x double> %shifted, double %old, i64 0
  %product = fmul <4 x double> %packed, %window
  store <4 x double> %product, ptr %out, align 1
  ret void
}

define void @window_call(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  call void @window_mutate(ptr %p)
  %packed = load <4 x double>, ptr %next, align 1
  %shifted = shufflevector <4 x double> %packed, <4 x double> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x double> %shifted, double %old, i64 0
  %product = fmul <4 x double> %packed, %window
  store <4 x double> %product, ptr %out, align 1
  ret void
}

define void @window_unknown(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  store double %update, ptr %q, align 1
  %packed = load <4 x double>, ptr %next, align 1
  %shifted = shufflevector <4 x double> %packed, <4 x double> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x double> %shifted, double %old, i64 0
  %product = fmul <4 x double> %packed, %window
  store <4 x double> %product, ptr %out, align 1
  ret void
}

define void @window_volatile_scalar(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load volatile double, ptr %prefix, align 1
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

define void @window_volatile_vector(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  store double %update, ptr %written, align 1
  %packed = load volatile <4 x double>, ptr %next, align 1
  %shifted = shufflevector <4 x double> %packed, <4 x double> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x double> %shifted, double %old, i64 0
  %product = fmul <4 x double> %packed, %window
  store <4 x double> %product, ptr %out, align 1
  ret void
}

define void @window_permutation(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  store double %update, ptr %written, align 1
  %packed = load <4 x double>, ptr %next, align 1
  %shifted = shufflevector <4 x double> %packed, <4 x double> poison, <4 x i32> <i32 poison, i32 1, i32 0, i32 2>
  %window = insertelement <4 x double> %shifted, double %old, i64 0
  %product = fmul <4 x double> %packed, %window
  store <4 x double> %product, ptr %out, align 1
  ret void
}

define void @window_wrong_prefix(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 -2
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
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

define void @window_shared_shift(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  store double %update, ptr %written, align 1
  %packed = load <4 x double>, ptr %next, align 1
  %shifted = shufflevector <4 x double> %packed, <4 x double> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x double> %shifted, double %old, i64 0
  %shared = extractelement <4 x double> %shifted, i64 1
  store double %shared, ptr %q, align 1
  %product = fmul <4 x double> %packed, %window
  store <4 x double> %product, ptr %out, align 1
  ret void
}

define void @window_ordered_use(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  store double %update, ptr %written, align 1
  %packed = load <4 x double>, ptr %next, align 1
  %shifted = shufflevector <4 x double> %packed, <4 x double> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x double> %shifted, double %old, i64 0
  store <4 x double> %packed, ptr %p, align 1
  %product = fmul <4 x double> %packed, %window
  store <4 x double> %product, ptr %out, align 1
  ret void
}

define void @window_raw_bits(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
  store double 0.0, ptr %written, align 1
  %packed = load <4 x double>, ptr %next, align 1
  %shifted = shufflevector <4 x double> %packed, <4 x double> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x double> %shifted, double %old, i64 0
  store <4 x double> %packed, ptr %p, align 1
  store <4 x double> %window, ptr %out, align 1
  ret void
}

define void @window_raw_bits_f32(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr float, ptr %base, i64 %index
  %prefix = getelementptr float, ptr %p, i64 0
  %prior = getelementptr float, ptr %p, i64 -2
  %written = getelementptr float, ptr %p, i64 -1
  %next = getelementptr float, ptr %p, i64 1
  %old = load float, ptr %prefix, align 1
  store float 0.0, ptr %written, align 1
  %packed = load <4 x float>, ptr %next, align 1
  %shifted = shufflevector <4 x float> %packed, <4 x float> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %window = insertelement <4 x float> %shifted, float %old, i64 0
  store <4 x float> %packed, ptr %p, align 1
  store <4 x float> %window, ptr %out, align 1
  ret void
}

define void @shuffle_window_f32(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr float, ptr %base, i64 %index
  %prefix = getelementptr float, ptr %p, i64 0
  %prior = getelementptr float, ptr %p, i64 -2
  %written = getelementptr float, ptr %p, i64 -1
  %next = getelementptr float, ptr %p, i64 1
  %old = load float, ptr %prefix, align 1
  %factor = load float, ptr %prior, align 1
  %update = fmul float %old, %factor
  store float %update, ptr %written, align 1
  %packed = load <4 x float>, ptr %next, align 1
  %inserted = insertelement <4 x float> poison, float %old, i64 0
  %window = shufflevector <4 x float> %inserted, <4 x float> %packed, <4 x i32> <i32 0, i32 4, i32 5, i32 6>
  %product = fmul <4 x float> %packed, %window
  store <4 x float> %product, ptr %out, align 1
  ret void
}

define void @shuffle_window_f64(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %prefix, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  store double %update, ptr %written, align 1
  %packed = load <4 x double>, ptr %next, align 1
  %inserted = insertelement <4 x double> poison, double %old, i64 0
  %window = shufflevector <4 x double> %inserted, <4 x double> %packed, <4 x i32> <i32 0, i32 4, i32 5, i32 6>
  %product = fmul <4 x double> %packed, %window
  store <4 x double> %product, ptr %out, align 1
  ret void
}

define void @shuffle_window_bad_mask(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr float, ptr %base, i64 %index
  %prefix = getelementptr float, ptr %p, i64 0
  %prior = getelementptr float, ptr %p, i64 -2
  %written = getelementptr float, ptr %p, i64 -1
  %next = getelementptr float, ptr %p, i64 1
  %old = load float, ptr %prefix, align 1
  %factor = load float, ptr %prior, align 1
  %update = fmul float %old, %factor
  store float %update, ptr %written, align 1
  %packed = load <4 x float>, ptr %next, align 1
  %inserted = insertelement <4 x float> poison, float %old, i64 0
  %window = shufflevector <4 x float> %inserted, <4 x float> %packed, <4 x i32> <i32 0, i32 5, i32 4, i32 6>
  %product = fmul <4 x float> %packed, %window
  store <4 x float> %product, ptr %out, align 1
  ret void
}

define void @shuffle_window_volatile(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr double, ptr %base, i64 %index
  %prefix = getelementptr double, ptr %p, i64 0
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %next = getelementptr double, ptr %p, i64 1
  %old = load volatile double, ptr %prefix, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  store double %update, ptr %written, align 1
  %packed = load <4 x double>, ptr %next, align 1
  %inserted = insertelement <4 x double> poison, double %old, i64 0
  %window = shufflevector <4 x double> %inserted, <4 x double> %packed, <4 x i32> <i32 0, i32 4, i32 5, i32 6>
  %product = fmul <4 x double> %packed, %window
  store <4 x double> %product, ptr %out, align 1
  ret void
}

define void @shuffle_window_raw_bits(ptr %base, ptr %out, i64 %index, ptr %q) #0 {
entry:
  %p = getelementptr float, ptr %base, i64 %index
  %prefix = getelementptr float, ptr %p, i64 0
  %prior = getelementptr float, ptr %p, i64 -2
  %written = getelementptr float, ptr %p, i64 -1
  %next = getelementptr float, ptr %p, i64 1
  %old = load float, ptr %prefix, align 1
  store float 0.0, ptr %written, align 1
  %packed = load <4 x float>, ptr %next, align 1
  %inserted = insertelement <4 x float> poison, float %old, i64 0
  %window = shufflevector <4 x float> %inserted, <4 x float> %packed, <4 x i32> <i32 0, i32 4, i32 5, i32 6>
  store <4 x float> %packed, ptr %p, align 1
  store <4 x float> %window, ptr %out, align 1
  ret void
}

attributes #0 = { "target-features"="+sse2,+sse4.1,+avx,+avx2" }
