; Scalar and vector `half` held as its bits (isel/half_promotion.py):
; conversions to and from float, comparisons, loads and stores, by the
; integer arithmetic of isel/half_bits.py (@soft_*, no F16C) and by F16C's
; VCVTPH2PS and VCVTPS2PH (@f16c_*, x86/isel/half_conversions.py), as
; Clang's _cvtsh_ss(), _mm_cvtph_ps() and _mm256_cvtph_ps() emit them.
; half_conversions_check.ll compares both with each other and with known
; values.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define float @soft_ext(i16 %x) {
  %h = bitcast i16 %x to half
  %f = fpext half %h to float
  ret float %f
}

define float @f16c_ext(i16 %x) #0 {
  %h = bitcast i16 %x to half
  %f = fpext half %h to float
  ret float %f
}

define double @soft_ext_double(ptr %p) {
  %h = load half, ptr %p
  %f = fpext half %h to double
  ret double %f
}

define double @f16c_ext_double(ptr %p) #0 {
  %h = load half, ptr %p
  %f = fpext half %h to double
  ret double %f
}

define i16 @soft_trunc(float %f) {
  %h = fptrunc float %f to half
  %b = bitcast half %h to i16
  ret i16 %b
}

define void @f16c_trunc(ptr %p, float %f) #0 {
  %h = fptrunc float %f to half
  store half %h, ptr %p
  ret void
}

define i32 @soft_less(ptr %p, ptr %q) {
  %a = load half, ptr %p
  %b = load half, ptr %q
  %c = fcmp olt half %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @f16c_unordered_or_equal(ptr %p, ptr %q) #0 {
  %a = load half, ptr %p
  %b = load half, ptr %q
  %c = fcmp ueq half %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @soft_not_one(i16 %x) {
  %h = bitcast i16 %x to half
  %c = fcmp une half %h, 0xH3C00
  %r = zext i1 %c to i32
  ret i32 %r
}

define void @f16c_ext8(ptr %d, ptr %p) #0 {
  %v = load <2 x i64>, ptr %p
  %h = bitcast <2 x i64> %v to <8 x half>
  %f = fpext <8 x half> %h to <8 x float>
  store <8 x float> %f, ptr %d
  ret void
}

define void @f16c_ext4(ptr %d, ptr %p) #0 {
  %v = load <2 x i64>, ptr %p
  %h = bitcast <2 x i64> %v to <8 x half>
  %s = shufflevector <8 x half> %h, <8 x half> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %f = fpext <4 x half> %s to <4 x float>
  store <4 x float> %f, ptr %d
  ret void
}

define void @f16c_ext16(ptr %d, ptr %p) #0 {
  %h = load <16 x half>, ptr %p
  %f = fpext <16 x half> %h to <16 x float>
  store <16 x float> %f, ptr %d
  ret void
}

attributes #0 = { "target-cpu"="haswell" "target-features"="+avx,+avx2,+f16c,+fma" }
