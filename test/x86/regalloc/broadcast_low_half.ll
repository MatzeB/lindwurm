; Six floats per row, each broadcast for a vector FMA and read again, as
; the low element of the broadcast, by two chains of scalar FMAs (mafft's
; Calignm1). Placement sinks the scalar FMAs, which only the last row
; feeds, into the exit block, where the broadcasts are YMM values that
; operands read through x.vr256<sub_xmm>. The allocator swaps the FMAs'
; operands; the read has to stay a read of the XMM register inside the
; YMM one wherever the value goes. It did not: an operand of x.vr128 read
; the YMM value, which the allocator copied with a 256-bit move into an
; XMM register, and verification failed.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare float @llvm.fmuladd.f32(float, float, float)
declare <8 x float> @llvm.fmuladd.v8f32(<8 x float>, <8 x float>, <8 x float>)

; Stores w * p[i][k] to acc[k] for every row i < n, and returns
; sum(q[n-1][k] * p[n-1][k]) + sum(r[n-1][k] * p[n-1][k]).
define float @mix(ptr %p, ptr %q, ptr %r, ptr %w, ptr %acc, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%i.next, %loop]
  %row = mul i64 %i, 64
  %pp = getelementptr float, ptr %p, i64 %row
  %qq = getelementptr i32, ptr %q, i64 %row
  %rr = getelementptr i32, ptr %r, i64 %row
  %wv = load <8 x float>, ptr %w, align 4
  %pa0 = getelementptr float, ptr %pp, i64 0
  %x0 = load float, ptr %pa0, align 4
  %ins0 = insertelement <8 x float> poison, float %x0, i64 0
  %b0 = shufflevector <8 x float> %ins0, <8 x float> poison, <8 x i32> zeroinitializer
  %pa1 = getelementptr float, ptr %pp, i64 1
  %x1 = load float, ptr %pa1, align 4
  %ins1 = insertelement <8 x float> poison, float %x1, i64 0
  %b1 = shufflevector <8 x float> %ins1, <8 x float> poison, <8 x i32> zeroinitializer
  %pa2 = getelementptr float, ptr %pp, i64 2
  %x2 = load float, ptr %pa2, align 4
  %ins2 = insertelement <8 x float> poison, float %x2, i64 0
  %b2 = shufflevector <8 x float> %ins2, <8 x float> poison, <8 x i32> zeroinitializer
  %pa3 = getelementptr float, ptr %pp, i64 3
  %x3 = load float, ptr %pa3, align 4
  %ins3 = insertelement <8 x float> poison, float %x3, i64 0
  %b3 = shufflevector <8 x float> %ins3, <8 x float> poison, <8 x i32> zeroinitializer
  %pa4 = getelementptr float, ptr %pp, i64 4
  %x4 = load float, ptr %pa4, align 4
  %ins4 = insertelement <8 x float> poison, float %x4, i64 0
  %b4 = shufflevector <8 x float> %ins4, <8 x float> poison, <8 x i32> zeroinitializer
  %pa5 = getelementptr float, ptr %pp, i64 5
  %x5 = load float, ptr %pa5, align 4
  %ins5 = insertelement <8 x float> poison, float %x5, i64 0
  %b5 = shufflevector <8 x float> %ins5, <8 x float> poison, <8 x i32> zeroinitializer
  %aa0 = getelementptr <8 x float>, ptr %acc, i64 0
  %nv0 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %wv, <8 x float> %b0, <8 x float> zeroinitializer)
  store <8 x float> %nv0, ptr %aa0, align 32
  %aa1 = getelementptr <8 x float>, ptr %acc, i64 1
  %nv1 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %wv, <8 x float> %b1, <8 x float> zeroinitializer)
  store <8 x float> %nv1, ptr %aa1, align 32
  %aa2 = getelementptr <8 x float>, ptr %acc, i64 2
  %nv2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %wv, <8 x float> %b2, <8 x float> zeroinitializer)
  store <8 x float> %nv2, ptr %aa2, align 32
  %aa3 = getelementptr <8 x float>, ptr %acc, i64 3
  %nv3 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %wv, <8 x float> %b3, <8 x float> zeroinitializer)
  store <8 x float> %nv3, ptr %aa3, align 32
  %aa4 = getelementptr <8 x float>, ptr %acc, i64 4
  %nv4 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %wv, <8 x float> %b4, <8 x float> zeroinitializer)
  store <8 x float> %nv4, ptr %aa4, align 32
  %aa5 = getelementptr <8 x float>, ptr %acc, i64 5
  %nv5 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %wv, <8 x float> %b5, <8 x float> zeroinitializer)
  store <8 x float> %nv5, ptr %aa5, align 32
  %qa0 = getelementptr i32, ptr %qq, i64 0
  %yi0 = load i32, ptr %qa0, align 4
  %y0 = sitofp i32 %yi0 to float
  %ra0 = getelementptr i32, ptr %rr, i64 0
  %zi0 = load i32, ptr %ra0, align 4
  %z0 = sitofp i32 %zi0 to float
  %qa1 = getelementptr i32, ptr %qq, i64 1
  %yi1 = load i32, ptr %qa1, align 4
  %y1 = sitofp i32 %yi1 to float
  %ra1 = getelementptr i32, ptr %rr, i64 1
  %zi1 = load i32, ptr %ra1, align 4
  %z1 = sitofp i32 %zi1 to float
  %qa2 = getelementptr i32, ptr %qq, i64 2
  %yi2 = load i32, ptr %qa2, align 4
  %y2 = sitofp i32 %yi2 to float
  %ra2 = getelementptr i32, ptr %rr, i64 2
  %zi2 = load i32, ptr %ra2, align 4
  %z2 = sitofp i32 %zi2 to float
  %qa3 = getelementptr i32, ptr %qq, i64 3
  %yi3 = load i32, ptr %qa3, align 4
  %y3 = sitofp i32 %yi3 to float
  %ra3 = getelementptr i32, ptr %rr, i64 3
  %zi3 = load i32, ptr %ra3, align 4
  %z3 = sitofp i32 %zi3 to float
  %qa4 = getelementptr i32, ptr %qq, i64 4
  %yi4 = load i32, ptr %qa4, align 4
  %y4 = sitofp i32 %yi4 to float
  %ra4 = getelementptr i32, ptr %rr, i64 4
  %zi4 = load i32, ptr %ra4, align 4
  %z4 = sitofp i32 %zi4 to float
  %qa5 = getelementptr i32, ptr %qq, i64 5
  %yi5 = load i32, ptr %qa5, align 4
  %y5 = sitofp i32 %yi5 to float
  %ra5 = getelementptr i32, ptr %rr, i64 5
  %zi5 = load i32, ptr %ra5, align 4
  %z5 = sitofp i32 %zi5 to float
  %s0 = call float @llvm.fmuladd.f32(float %y0, float %x0, float 0.0)
  %s1 = call float @llvm.fmuladd.f32(float %y1, float %x1, float %s0)
  %s2 = call float @llvm.fmuladd.f32(float %y2, float %x2, float %s1)
  %s3 = call float @llvm.fmuladd.f32(float %y3, float %x3, float %s2)
  %s4 = call float @llvm.fmuladd.f32(float %y4, float %x4, float %s3)
  %s5 = call float @llvm.fmuladd.f32(float %y5, float %x5, float %s4)
  %u0 = call float @llvm.fmuladd.f32(float %z0, float %x0, float 0.0)
  %u1 = call float @llvm.fmuladd.f32(float %z1, float %x1, float %u0)
  %u2 = call float @llvm.fmuladd.f32(float %z2, float %x2, float %u1)
  %u3 = call float @llvm.fmuladd.f32(float %z3, float %x3, float %u2)
  %u4 = call float @llvm.fmuladd.f32(float %z4, float %x4, float %u3)
  %u5 = call float @llvm.fmuladd.f32(float %z5, float %x5, float %u4)
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  %res = fadd float %s5, %u5
  ret float %res
}

attributes #0 = { "target-cpu"="haswell" }
