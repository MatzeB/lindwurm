; Scalar and vector `half` held as its bits (isel/half_promotion.py):
; conversions to and from float, comparisons, loads and stores, by
; compiler-rt's __extendhfsf2 and __truncsfhf2 (@soft_*, no F16C, as llc
; calls them) and by F16C's VCVTPH2PS and VCVTPS2PH (@f16c_*,
; x86/isel/half_conversions.py), as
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

define void @f16c_ext4_mem(ptr %d, ptr %p) #0 {
  %h = load <4 x half>, ptr %p, align 1
  %f = fpext <4 x half> %h to <4 x float>
  store <4 x float> %f, ptr %d
  ret void
}

define void @f16c_ext4_volatile(ptr %d, ptr %p) #0 {
  %h = load volatile <4 x half>, ptr %p, align 1
  %f = fpext <4 x half> %h to <4 x float>
  store <4 x float> %f, ptr %d
  ret void
}

define void @f16c_ext16(ptr %d, ptr %p) #0 {
  %h = load <16 x half>, ptr %p
  %f = fpext <16 x half> %h to <16 x float>
  store <16 x float> %f, ptr %d
  ret void
}

; `half` and `<8 x half>` arguments and results in XMM registers, as SysV
; passes them; fptrunc of a double rounds once (__truncdfhf2).
define float @soft_widen_arg(half %h) {
  %f = fpext half %h to float
  ret float %f
}

define half @f16c_narrow_ret(float %f) #0 {
  %h = fptrunc float %f to half
  ret half %h
}

define i16 @soft_trunc_double(double %d) {
  %h = fptrunc double %d to half
  %b = bitcast half %h to i16
  ret i16 %b
}

define <8 x half> @f16c_trunc8_ret(<8 x float> %f) #0 {
  %h = fptrunc <8 x float> %f to <8 x half>
  ret <8 x half> %h
}

define <8 x float> @f16c_ext8_arg(<8 x half> %h) #0 {
  %f = fpext <8 x half> %h to <8 x float>
  ret <8 x float> %f
}

; Lanes as the loop vectorizer leaves them, with F16C and lane by lane
; through the runtime library without it.
define void @f16c_trunc4(ptr %d, ptr %s) #0 {
  %f = load <4 x float>, ptr %s
  %h = fptrunc <4 x float> %f to <4 x half>
  store <4 x half> %h, ptr %d
  ret void
}

define void @f16c_trunc16(ptr %d, ptr %s) #0 {
  %f = load <16 x float>, ptr %s
  %h = fptrunc <16 x float> %f to <16 x half>
  store <16 x half> %h, ptr %d
  ret void
}

define void @soft_ext8(ptr %d, ptr %p) {
  %h = load <8 x half>, ptr %p
  %f = fpext <8 x half> %h to <8 x float>
  store <8 x float> %f, ptr %d
  ret void
}

define void @soft_trunc8(ptr %d, ptr %s) {
  %f = load <8 x float>, ptr %s
  %h = fptrunc <8 x float> %f to <8 x half>
  store <8 x half> %h, ptr %d
  ret void
}

; Arithmetic in float, rounded back; fneg flips the sign bit; a select
; of half lanes chooses between their bits.
define void @f16c_arith8(ptr %d, ptr %a, ptr %b) #0 {
  %x = load <8 x half>, ptr %a
  %y = load <8 x half>, ptr %b
  %p = fmul <8 x half> %x, %y
  %n = fneg <8 x half> %p
  %c = fcmp olt <8 x half> %x, %y
  %r = select <8 x i1> %c, <8 x half> %n, <8 x half> %x
  store <8 x half> %r, ptr %d
  ret void
}

define half @soft_add_select(i1 %c, half %a, half %b) {
  %s = fadd half %a, %b
  %n = fneg half %a
  %r = select i1 %c, half %s, half %n
  ret half %r
}

attributes #0 = { "target-cpu"="haswell" "target-features"="+avx,+avx2,+f16c,+fma" }
