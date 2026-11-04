; Scalar conversions from floating point to an integer and back. The signed
; i32 round trips stay in an XMM register with SSE2 (cvttps2dq/cvtdq2ps and
; their double forms); the others need AVX-512DQ with VL, and without it
; still go through a GPR. fp_round_trip_check.ll compares them with
; conversions in separate functions, which the rule does not see.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define float @sse2_f32_i32_f32(float %x) {
  %i = fptosi float %x to i32
  %r = sitofp i32 %i to float
  ret float %r
}

define double @sse2_f64_i32_f64(double %x) {
  %i = fptosi double %x to i32
  %r = sitofp i32 %i to double
  ret double %r
}

define double @sse2_f32_i32_f64(float %x) {
  %i = fptosi float %x to i32
  %r = sitofp i32 %i to double
  ret double %r
}

define float @sse2_f64_i32_f32(double %x) {
  %i = fptosi double %x to i32
  %r = sitofp i32 %i to float
  ret float %r
}

; A non-negative unsigned conversion is a signed one.
define float @sse2_nneg(float %x) {
  %i = fptosi float %x to i32
  %r = uitofp nneg i32 %i to float
  ret float %r
}

; The integer has another reader, which keeps the scalar conversion.
define float @sse2_shared(float %x, ptr %p) {
  %i = fptosi float %x to i32
  store i32 %i, ptr %p
  %r = sitofp i32 %i to float
  ret float %r
}

; Without AVX-512DQ, i64 and unsigned round trips go through a GPR.
define float @sse2_f32_i64_f32(float %x) {
  %i = fptosi float %x to i64
  %r = sitofp i64 %i to float
  ret float %r
}

define float @sse2_f32_u32_f32(float %x) {
  %i = fptoui float %x to i32
  %r = uitofp i32 %i to float
  ret float %r
}

; Conversions in different blocks combine too; LLVM sees one block at a time.
define float @sse2_blocks(float %x, i1 %c) {
entry:
  %i = fptosi float %x to i32
  br i1 %c, label %convert, label %zero
convert:
  %r = sitofp i32 %i to float
  ret float %r
zero:
  ret float 0.0
}

define float @dq_f32_i64_f32(float %x) #0 {
  %i = fptosi float %x to i64
  %r = sitofp i64 %i to float
  ret float %r
}

define double @dq_f64_i64_f64(double %x) #0 {
  %i = fptosi double %x to i64
  %r = sitofp i64 %i to double
  ret double %r
}

define double @dq_f32_i64_f64(float %x) #0 {
  %i = fptosi float %x to i64
  %r = sitofp i64 %i to double
  ret double %r
}

define float @dq_f64_i64_f32(double %x) #0 {
  %i = fptosi double %x to i64
  %r = sitofp i64 %i to float
  ret float %r
}

define float @dq_f32_u32_f32(float %x) #0 {
  %i = fptoui float %x to i32
  %r = uitofp i32 %i to float
  ret float %r
}

define double @dq_f64_u32_f64(double %x) #0 {
  %i = fptoui double %x to i32
  %r = uitofp i32 %i to double
  ret double %r
}

; A signed integer read as unsigned: vcvttps2qq, then vcvtuqq2ps.
define float @dq_f32_i64_u64_f32(float %x) #0 {
  %i = fptosi float %x to i64
  %r = uitofp i64 %i to float
  ret float %r
}

; With AVX-512, i32 round trips keep the SSE2 instructions (VEX encoded).
define float @dq_f32_i32_f32(float %x) #0 {
  %i = fptosi float %x to i32
  %r = sitofp i32 %i to float
  ret float %r
}

attributes #0 = { "target-features"="+avx2,+avx512f,+avx512dq,+avx512vl" }
