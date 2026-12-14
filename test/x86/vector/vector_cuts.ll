target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @t_permvar_qi(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <64 x i8>, ptr %a0.p, align 1
  %a0.b0 = bitcast <64 x i8> %a0 to <64 x i8>
  %a0.n0 = and <64 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <64 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <64 x i8>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <64 x i8>, ptr %a1.p, align 1
  %a1.b0 = bitcast <64 x i8> %a1 to <64 x i8>
  %a1.n0 = and <64 x i8> %a1.b0, splat (i8 7)
  %a1.s0 = shl <64 x i8> %a1.b0, %a1.n0
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <64 x i8>
  %r = call <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8> %a0.h0, <64 x i8> %a1.h0)
  %r.b1 = bitcast <64 x i8> %r to <64 x i8>
  %r.n1 = and <64 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <64 x i8> %r.b1, %r.n1
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <64 x i8>
  store <64 x i8> %r.h1, ptr %out, align 1
  ret void
}

define void @t_min_ps(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <16 x float>, ptr %a0.p, align 1
  %a0.b0 = bitcast <16 x float> %a0 to <64 x i8>
  %a0.n0 = and <64 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <64 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <16 x float>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <16 x float>, ptr %a1.p, align 1
  %a1.b0 = bitcast <16 x float> %a1 to <64 x i8>
  %a1.n0 = and <64 x i8> %a1.b0, splat (i8 7)
  %a1.s0 = shl <64 x i8> %a1.b0, %a1.n0
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <16 x float>
  %r = call <16 x float> @llvm.x86.avx512.min.ps.512(<16 x float> %a0.h0, <16 x float> %a1.h0, i32 4)
  %r.b1 = bitcast <16 x float> %r to <64 x i8>
  %r.n1 = and <64 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <64 x i8> %r.b1, %r.n1
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <16 x float>
  store <16 x float> %r.h1, ptr %out, align 1
  ret void
}

define void @t_rndscale_pd(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x double>, ptr %a0.p, align 1
  %a0.b0 = bitcast <8 x double> %a0 to <64 x i8>
  %a0.n0 = and <64 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <64 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <8 x double>
  %r = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %a0.h0, i32 9, <8 x double> zeroinitializer, i8 -1, i32 4)
  %r.b1 = bitcast <8 x double> %r to <64 x i8>
  %r.n1 = and <64 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <64 x i8> %r.b1, %r.n1
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <8 x double>
  store <8 x double> %r.h1, ptr %out, align 1
  ret void
}

define void @t_permi2d(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <16 x i32>, ptr %a0.p, align 1
  %a0.b0 = bitcast <16 x i32> %a0 to <64 x i8>
  %a0.n0 = and <64 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <64 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <16 x i32>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <16 x i32>, ptr %a1.p, align 1
  %a1.b0 = bitcast <16 x i32> %a1 to <64 x i8>
  %a1.n0 = and <64 x i8> %a1.b0, splat (i8 7)
  %a1.s0 = shl <64 x i8> %a1.b0, %a1.n0
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <16 x i32>
  %a2.p = getelementptr i8, ptr %in, i64 128
  %a2 = load <16 x i32>, ptr %a2.p, align 1
  %a2.b0 = bitcast <16 x i32> %a2 to <64 x i8>
  %a2.n0 = and <64 x i8> %a2.b0, splat (i8 7)
  %a2.s0 = shl <64 x i8> %a2.b0, %a2.n0
  %a2.x0 = xor <64 x i8> %a2.s0, splat (i8 9)
  %a2.h0 = bitcast <64 x i8> %a2.x0 to <16 x i32>
  %r = call <16 x i32> @llvm.x86.avx512.vpermi2var.d.512(<16 x i32> %a0.h0, <16 x i32> %a1.h0, <16 x i32> %a2.h0)
  %r.b1 = bitcast <16 x i32> %r to <64 x i8>
  %r.n1 = and <64 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <64 x i8> %r.b1, %r.n1
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <16 x i32>
  store <16 x i32> %r.h1, ptr %out, align 1
  ret void
}

define void @t_pmovus_db(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <16 x i32>, ptr %a0.p, align 1
  %a0.b0 = bitcast <16 x i32> %a0 to <64 x i8>
  %a0.n0 = and <64 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <64 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <16 x i32>
  %r = call <16 x i8> @llvm.x86.avx512.mask.pmovus.db.512(<16 x i32> %a0.h0, <16 x i8> zeroinitializer, i16 -1)
  %r.b1 = bitcast <16 x i8> %r to <16 x i8>
  %r.n1 = and <16 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <16 x i8> %r.b1, %r.n1
  %r.x1 = xor <16 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <16 x i8> %r.x1 to <16 x i8>
  store <16 x i8> %r.h1, ptr %out, align 1
  ret void
}

define void @t_packsswb(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <32 x i16>, ptr %a0.p, align 1
  %a0.b0 = bitcast <32 x i16> %a0 to <64 x i8>
  %a0.n0 = and <64 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <64 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <32 x i16>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <32 x i16>, ptr %a1.p, align 1
  %a1.b0 = bitcast <32 x i16> %a1 to <64 x i8>
  %a1.n0 = and <64 x i8> %a1.b0, splat (i8 7)
  %a1.s0 = shl <64 x i8> %a1.b0, %a1.n0
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <32 x i16>
  %r = call <64 x i8> @llvm.x86.avx512.packsswb.512(<32 x i16> %a0.h0, <32 x i16> %a1.h0)
  %r.b1 = bitcast <64 x i8> %r to <64 x i8>
  %r.n1 = and <64 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <64 x i8> %r.b1, %r.n1
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <64 x i8>
  store <64 x i8> %r.h1, ptr %out, align 1
  ret void
}

define void @t_affine(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <64 x i8>, ptr %a0.p, align 1
  %a0.b0 = bitcast <64 x i8> %a0 to <64 x i8>
  %a0.n0 = and <64 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <64 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <64 x i8>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <64 x i8>, ptr %a1.p, align 1
  %a1.b0 = bitcast <64 x i8> %a1 to <64 x i8>
  %a1.n0 = and <64 x i8> %a1.b0, splat (i8 7)
  %a1.s0 = shl <64 x i8> %a1.b0, %a1.n0
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <64 x i8>
  %r = call <64 x i8> @llvm.x86.vgf2p8affineqb.512(<64 x i8> %a0.h0, <64 x i8> %a1.h0, i8 3)
  %r.b1 = bitcast <64 x i8> %r to <64 x i8>
  %r.n1 = and <64 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <64 x i8> %r.b1, %r.n1
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <64 x i8>
  store <64 x i8> %r.h1, ptr %out, align 1
  ret void
}

define void @t_permd(ptr %in, ptr %out) #3 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x i32>, ptr %a0.p, align 1
  %a0.b0 = bitcast <8 x i32> %a0 to <32 x i8>
  %a0.n0 = and <32 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <32 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <32 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <32 x i8> %a0.x0 to <8 x i32>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <8 x i32>, ptr %a1.p, align 1
  %a1.b0 = bitcast <8 x i32> %a1 to <32 x i8>
  %a1.n0 = and <32 x i8> %a1.b0, splat (i8 7)
  %a1.s0 = shl <32 x i8> %a1.b0, %a1.n0
  %a1.x0 = xor <32 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <32 x i8> %a1.x0 to <8 x i32>
  %r = call <8 x i32> @llvm.x86.avx2.permd(<8 x i32> %a0.h0, <8 x i32> %a1.h0)
  %r.b1 = bitcast <8 x i32> %r to <32 x i8>
  %r.n1 = and <32 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <32 x i8> %r.b1, %r.n1
  %r.x1 = xor <32 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <32 x i8> %r.x1 to <8 x i32>
  store <8 x i32> %r.h1, ptr %out, align 1
  ret void
}

define void @t_avx_max_ps(ptr %in, ptr %out) #1 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %a0.p, align 1
  %a0.b0 = bitcast <8 x float> %a0 to <32 x i8>
  %a0.n0 = and <32 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <32 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <32 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <32 x i8> %a0.x0 to <8 x float>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <8 x float>, ptr %a1.p, align 1
  %a1.b0 = bitcast <8 x float> %a1 to <32 x i8>
  %a1.n0 = and <32 x i8> %a1.b0, splat (i8 7)
  %a1.s0 = shl <32 x i8> %a1.b0, %a1.n0
  %a1.x0 = xor <32 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <32 x i8> %a1.x0 to <8 x float>
  %r = call <8 x float> @llvm.x86.avx.max.ps.256(<8 x float> %a0.h0, <8 x float> %a1.h0)
  %r.b1 = bitcast <8 x float> %r to <32 x i8>
  %r.n1 = and <32 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <32 x i8> %r.b1, %r.n1
  %r.x1 = xor <32 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <32 x i8> %r.x1 to <8 x float>
  store <8 x float> %r.h1, ptr %out, align 1
  ret void
}

define void @t_avx_cvtps2dq(ptr %in, ptr %out) #1 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %a0.p, align 1
  %a0.b0 = bitcast <8 x float> %a0 to <32 x i8>
  %a0.n0 = and <32 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <32 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <32 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <32 x i8> %a0.x0 to <8 x float>
  %r = call <8 x i32> @llvm.x86.avx.cvt.ps2dq.256(<8 x float> %a0.h0)
  %r.b1 = bitcast <8 x i32> %r to <32 x i8>
  %r.n1 = and <32 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <32 x i8> %r.b1, %r.n1
  %r.x1 = xor <32 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <32 x i8> %r.x1 to <8 x i32>
  store <8 x i32> %r.h1, ptr %out, align 1
  ret void
}

define void @t_avx_ptest(ptr %in, ptr %out) #1 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %a0.p, align 1
  %a0.b0 = bitcast <8 x float> %a0 to <32 x i8>
  %a0.n0 = and <32 x i8> %a0.b0, splat (i8 7)
  %a0.s0 = shl <32 x i8> %a0.b0, %a0.n0
  %a0.x0 = xor <32 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <32 x i8> %a0.x0 to <8 x float>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <8 x float>, ptr %a1.p, align 1
  %a1.b0 = bitcast <8 x float> %a1 to <32 x i8>
  %a1.n0 = and <32 x i8> %a1.b0, splat (i8 7)
  %a1.s0 = shl <32 x i8> %a1.b0, %a1.n0
  %a1.x0 = xor <32 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <32 x i8> %a1.x0 to <8 x float>
  %r = call i32 @llvm.x86.avx.vtestz.ps.256(<8 x float> %a0.h0, <8 x float> %a1.h0)
  store i32 %r, ptr %out, align 1
  ret void
}

define void @t_loop_permvar(ptr %in, ptr %out) #0 {
entry:
  %first.p = getelementptr i8, ptr %in, i64 0
  %first = load <64 x i8>, ptr %first.p, align 1
  %k.p = getelementptr i8, ptr %in, i64 64
  %k = load <64 x i8>, ptr %k.p, align 1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = phi <64 x i8> [ %first, %entry ], [ %r.h1, %loop ]
  %r = call <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8> %v, <64 x i8> %k)
  %r.b1 = bitcast <64 x i8> %r to <64 x i8>
  %r.n1 = and <64 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <64 x i8> %r.b1, %r.n1
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <64 x i8>
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 5
  br i1 %more, label %loop, label %done
done:
  store <64 x i8> %r, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <64 x i8> %r.h1, ptr %out1, align 1
  ret void
}

define void @t_loop_avx_max(ptr %in, ptr %out) #1 {
entry:
  %first.p = getelementptr i8, ptr %in, i64 0
  %first = load <8 x float>, ptr %first.p, align 1
  %k.p = getelementptr i8, ptr %in, i64 64
  %k = load <8 x float>, ptr %k.p, align 1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = phi <8 x float> [ %first, %entry ], [ %r.h1, %loop ]
  %r = call <8 x float> @llvm.x86.avx.max.ps.256(<8 x float> %v, <8 x float> %k)
  %r.b1 = bitcast <8 x float> %r to <32 x i8>
  %r.n1 = and <32 x i8> %r.b1, splat (i8 7)
  %r.s1 = shl <32 x i8> %r.b1, %r.n1
  %r.x1 = xor <32 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <32 x i8> %r.x1 to <8 x float>
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 5
  br i1 %more, label %loop, label %done
done:
  store <8 x float> %r, ptr %out, align 1
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r.h1, ptr %out1, align 1
  ret void
}

declare <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8>, <64 x i8>)
declare <16 x float> @llvm.x86.avx512.min.ps.512(<16 x float>, <16 x float>, i32 immarg)
declare <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double>, i32 immarg, <8 x double>, i8, i32 immarg)
declare <16 x i32> @llvm.x86.avx512.vpermi2var.d.512(<16 x i32>, <16 x i32>, <16 x i32>)
declare <16 x i8> @llvm.x86.avx512.mask.pmovus.db.512(<16 x i32>, <16 x i8>, i16)
declare <64 x i8> @llvm.x86.avx512.packsswb.512(<32 x i16>, <32 x i16>)
declare <64 x i8> @llvm.x86.vgf2p8affineqb.512(<64 x i8>, <64 x i8>, i8 immarg)
declare <8 x i32> @llvm.x86.avx2.permd(<8 x i32>, <8 x i32>)
declare <8 x float> @llvm.x86.avx.max.ps.256(<8 x float>, <8 x float>)
declare <8 x i32> @llvm.x86.avx.cvt.ps2dq.256(<8 x float>)
declare i32 @llvm.x86.avx.vtestz.ps.256(<8 x float>, <8 x float>)

attributes #0 = { nounwind "target-features"="+avx512f,+avx512bw,+avx512dq,+avx512vl,+avx512vbmi,+gfni,+avx,+avx2" }
attributes #1 = { nounwind "target-features"="+avx" }
attributes #2 = { nounwind }
attributes #3 = { nounwind "target-features"="+avx2" }
