; The rounding intrinsics as SSE4.1's roundss/roundsd/roundps/roundpd, round
; as trunc of the argument plus 0.5 - ulp with its sign, and
; in the AVX2 functions as their VEX forms, on YMM registers for 256-bit
; vectors, reading an aligned (SSE) or any (VEX) vector load from memory;
; rounding_check.ll compares them with libm.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define double @floor_f64(double %x) #0 {
  %r = call double @llvm.floor.f64(double %x)
  ret double %r
}

define float @floor_f32(float %x) #0 {
  %r = call float @llvm.floor.f32(float %x)
  ret float %r
}

define double @ceil_f64(double %x) #0 {
  %r = call double @llvm.ceil.f64(double %x)
  ret double %r
}

define float @ceil_f32(float %x) #0 {
  %r = call float @llvm.ceil.f32(float %x)
  ret float %r
}

define double @trunc_f64(double %x) #0 {
  %r = call double @llvm.trunc.f64(double %x)
  ret double %r
}

define float @trunc_f32(float %x) #0 {
  %r = call float @llvm.trunc.f32(float %x)
  ret float %r
}

define double @rint_f64(double %x) #0 {
  %r = call double @llvm.rint.f64(double %x)
  ret double %r
}

define float @rint_f32(float %x) #0 {
  %r = call float @llvm.rint.f32(float %x)
  ret float %r
}

define double @nearbyint_f64(double %x) #0 {
  %r = call double @llvm.nearbyint.f64(double %x)
  ret double %r
}

define float @nearbyint_f32(float %x) #0 {
  %r = call float @llvm.nearbyint.f32(float %x)
  ret float %r
}

define double @roundeven_f64(double %x) #0 {
  %r = call double @llvm.roundeven.f64(double %x)
  ret double %r
}

define float @roundeven_f32(float %x) #0 {
  %r = call float @llvm.roundeven.f32(float %x)
  ret float %r
}

define double @round_f64(double %x) #0 {
  %r = call double @llvm.round.f64(double %x)
  ret double %r
}

define float @round_f32(float %x) #0 {
  %r = call float @llvm.round.f32(float %x)
  ret float %r
}

define double @floor_f64_avx(double %x) #1 {
  %r = call double @llvm.floor.f64(double %x)
  ret double %r
}

define float @nearbyint_f32_avx(float %x) #1 {
  %r = call float @llvm.nearbyint.f32(float %x)
  ret float %r
}

define void @floor_v2f64(ptr %o, ptr %a, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pa = getelementptr inbounds double, ptr %a, i64 %i
  %x = load <2 x double>, ptr %pa, align 16
  %r = call <2 x double> @llvm.floor.v2f64(<2 x double> %x)
  %po = getelementptr inbounds double, ptr %o, i64 %i
  store <2 x double> %r, ptr %po, align 4
  %next = add i64 %i, 2
  %done = icmp uge i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @nearbyint_v4f32(ptr %o, ptr %a, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pa = getelementptr inbounds float, ptr %a, i64 %i
  %x = load <4 x float>, ptr %pa, align 16
  %r = call <4 x float> @llvm.nearbyint.v4f32(<4 x float> %x)
  %po = getelementptr inbounds float, ptr %o, i64 %i
  store <4 x float> %r, ptr %po, align 4
  %next = add i64 %i, 4
  %done = icmp uge i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @trunc_v4f64(ptr %o, ptr %a, i64 %n) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pa = getelementptr inbounds double, ptr %a, i64 %i
  %x = load <4 x double>, ptr %pa, align 4
  %r = call <4 x double> @llvm.trunc.v4f64(<4 x double> %x)
  %po = getelementptr inbounds double, ptr %o, i64 %i
  store <4 x double> %r, ptr %po, align 4
  %next = add i64 %i, 4
  %done = icmp uge i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @roundeven_v8f32(ptr %o, ptr %a, i64 %n) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pa = getelementptr inbounds float, ptr %a, i64 %i
  %x = load <8 x float>, ptr %pa, align 4
  %r = call <8 x float> @llvm.roundeven.v8f32(<8 x float> %x)
  %po = getelementptr inbounds float, ptr %o, i64 %i
  store <8 x float> %r, ptr %po, align 4
  %next = add i64 %i, 8
  %done = icmp uge i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @ceil_v2f64(ptr %o, ptr %a, i64 %n) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pa = getelementptr inbounds double, ptr %a, i64 %i
  %x = load <2 x double>, ptr %pa, align 4
  %r = call <2 x double> @llvm.ceil.v2f64(<2 x double> %x)
  %po = getelementptr inbounds double, ptr %o, i64 %i
  store <2 x double> %r, ptr %po, align 4
  %next = add i64 %i, 2
  %done = icmp uge i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @rint_v4f32(ptr %o, ptr %a, i64 %n) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pa = getelementptr inbounds float, ptr %a, i64 %i
  %x = load <4 x float>, ptr %pa, align 4
  %r = call <4 x float> @llvm.rint.v4f32(<4 x float> %x)
  %po = getelementptr inbounds float, ptr %o, i64 %i
  store <4 x float> %r, ptr %po, align 4
  %next = add i64 %i, 4
  %done = icmp uge i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @round_v2f64(ptr %o, ptr %a, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pa = getelementptr inbounds double, ptr %a, i64 %i
  %x = load <2 x double>, ptr %pa, align 16
  %r = call <2 x double> @llvm.round.v2f64(<2 x double> %x)
  %po = getelementptr inbounds double, ptr %o, i64 %i
  store <2 x double> %r, ptr %po, align 4
  %next = add i64 %i, 2
  %done = icmp uge i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @round_v8f32(ptr %o, ptr %a, i64 %n) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pa = getelementptr inbounds float, ptr %a, i64 %i
  %x = load <8 x float>, ptr %pa, align 4
  %r = call <8 x float> @llvm.round.v8f32(<8 x float> %x)
  %po = getelementptr inbounds float, ptr %o, i64 %i
  store <8 x float> %r, ptr %po, align 4
  %next = add i64 %i, 8
  %done = icmp uge i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

declare double @llvm.floor.f64(double)
declare float @llvm.floor.f32(float)
declare double @llvm.ceil.f64(double)
declare float @llvm.ceil.f32(float)
declare double @llvm.trunc.f64(double)
declare float @llvm.trunc.f32(float)
declare double @llvm.rint.f64(double)
declare float @llvm.rint.f32(float)
declare double @llvm.nearbyint.f64(double)
declare float @llvm.nearbyint.f32(float)
declare double @llvm.roundeven.f64(double)
declare float @llvm.roundeven.f32(float)
declare double @llvm.round.f64(double)
declare float @llvm.round.f32(float)
declare <2 x double> @llvm.floor.v2f64(<2 x double>)
declare <4 x float> @llvm.nearbyint.v4f32(<4 x float>)
declare <4 x double> @llvm.trunc.v4f64(<4 x double>)
declare <8 x float> @llvm.roundeven.v8f32(<8 x float>)
declare <2 x double> @llvm.ceil.v2f64(<2 x double>)
declare <4 x float> @llvm.rint.v4f32(<4 x float>)
declare <2 x double> @llvm.round.v2f64(<2 x double>)
declare <8 x float> @llvm.round.v8f32(<8 x float>)

attributes #0 = { nounwind "target-features"="+sse4.1" }
attributes #1 = { nounwind "target-features"="+avx2" }
