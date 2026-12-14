target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @t_mask_rndscale_ps_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %x, i32 0, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r1, ptr %o0, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %rx, i32 0, <4 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r2, ptr %o1, align 1
  %r3 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %x, i32 9, <4 x float> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r3, ptr %o2, align 1
  %r4 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %rx, i32 9, <4 x float> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x float> %r4, ptr %o3, align 1
  %r5 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %x, i32 10, <4 x float> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x float> %r5, ptr %o4, align 1
  %r6 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %rx, i32 10, <4 x float> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x float> %r6, ptr %o5, align 1
  %r7 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %x, i32 27, <4 x float> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x float> %r7, ptr %o6, align 1
  %r8 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %rx, i32 27, <4 x float> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x float> %r8, ptr %o7, align 1
  %r9 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %x, i32 36, <4 x float> poison, i8 -1)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <4 x float> %r9, ptr %o8, align 1
  %r10 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %rx, i32 36, <4 x float> poison, i8 -1)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <4 x float> %r10, ptr %o9, align 1
  %r11 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %x, i32 36, <4 x float> zeroinitializer, i8 %mi)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <4 x float> %r11, ptr %o10, align 1
  %r12 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %x, i32 36, <4 x float> %u, i8 %mi)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <4 x float> %r12, ptr %o11, align 1
  %r13 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %rx, i32 36, <4 x float> %u, i8 5)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <4 x float> %r13, ptr %o12, align 1
  %r14 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %rx, i32 36, <4 x float> zeroinitializer, i8 6)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <4 x float> %r14, ptr %o13, align 1
  ret void
}

define void @t_mask_rndscale_ps_128_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x float>, ptr %z0.p, align 1
  %r0 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %z0, i32 36, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x float>, ptr %z1.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %z1, i32 36, <4 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x float>, ptr %z2.p, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float> %z2, i32 36, <4 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_rndscale_ps_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %x, i32 0, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r1, ptr %o0, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %rx, i32 0, <8 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r2, ptr %o1, align 1
  %r3 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %x, i32 9, <8 x float> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r3, ptr %o2, align 1
  %r4 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %rx, i32 9, <8 x float> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x float> %r4, ptr %o3, align 1
  %r5 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %x, i32 10, <8 x float> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x float> %r5, ptr %o4, align 1
  %r6 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %rx, i32 10, <8 x float> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x float> %r6, ptr %o5, align 1
  %r7 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %x, i32 27, <8 x float> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x float> %r7, ptr %o6, align 1
  %r8 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %rx, i32 27, <8 x float> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x float> %r8, ptr %o7, align 1
  %r9 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %x, i32 36, <8 x float> poison, i8 -1)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x float> %r9, ptr %o8, align 1
  %r10 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %rx, i32 36, <8 x float> poison, i8 -1)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x float> %r10, ptr %o9, align 1
  %r11 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %x, i32 36, <8 x float> zeroinitializer, i8 %mi)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x float> %r11, ptr %o10, align 1
  %r12 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %x, i32 36, <8 x float> %u, i8 %mi)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x float> %r12, ptr %o11, align 1
  %r13 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %rx, i32 36, <8 x float> %u, i8 5)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <8 x float> %r13, ptr %o12, align 1
  %r14 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %rx, i32 36, <8 x float> zeroinitializer, i8 6)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <8 x float> %r14, ptr %o13, align 1
  ret void
}

define void @t_mask_rndscale_ps_256_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x float>, ptr %z0.p, align 1
  %r0 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %z0, i32 36, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x float>, ptr %z1.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %z1, i32 36, <8 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x float>, ptr %z2.p, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float> %z2, i32 36, <8 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_rndscale_ps_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <16 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <16 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <16 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %x, i32 0, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r1, ptr %o0, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %rx, i32 0, <16 x float> poison, i16 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r2, ptr %o1, align 1
  %r3 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %x, i32 9, <16 x float> poison, i16 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r3, ptr %o2, align 1
  %r4 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %rx, i32 9, <16 x float> poison, i16 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x float> %r4, ptr %o3, align 1
  %r5 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %x, i32 10, <16 x float> poison, i16 -1, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x float> %r5, ptr %o4, align 1
  %r6 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %rx, i32 10, <16 x float> poison, i16 -1, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x float> %r6, ptr %o5, align 1
  %r7 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %x, i32 27, <16 x float> poison, i16 -1, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <16 x float> %r7, ptr %o6, align 1
  %r8 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %rx, i32 27, <16 x float> poison, i16 -1, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <16 x float> %r8, ptr %o7, align 1
  %r9 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %x, i32 36, <16 x float> poison, i16 -1, i32 4)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <16 x float> %r9, ptr %o8, align 1
  %r10 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %rx, i32 36, <16 x float> poison, i16 -1, i32 4)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <16 x float> %r10, ptr %o9, align 1
  %r11 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %x, i32 36, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <16 x float> %r11, ptr %o10, align 1
  %r12 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %x, i32 36, <16 x float> %u, i16 %mi, i32 4)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <16 x float> %r12, ptr %o11, align 1
  %r13 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %rx, i32 36, <16 x float> %u, i16 5, i32 4)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <16 x float> %r13, ptr %o12, align 1
  %r14 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %rx, i32 36, <16 x float> zeroinitializer, i16 6, i32 4)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <16 x float> %r14, ptr %o13, align 1
  %r15 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %x, i32 36, <16 x float> %u, i16 -1, i32 8)
  %o14 = getelementptr i8, ptr %out, i64 896
  store <16 x float> %r15, ptr %o14, align 1
  %r16 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %rx, i32 36, <16 x float> zeroinitializer, i16 %mi, i32 8)
  %o15 = getelementptr i8, ptr %out, i64 960
  store <16 x float> %r16, ptr %o15, align 1
  %r17 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %x, i32 36, <16 x float> %u, i16 -1, i32 12)
  %o16 = getelementptr i8, ptr %out, i64 1024
  store <16 x float> %r17, ptr %o16, align 1
  %r18 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %rx, i32 36, <16 x float> zeroinitializer, i16 %mi, i32 12)
  %o17 = getelementptr i8, ptr %out, i64 1088
  store <16 x float> %r18, ptr %o17, align 1
  %r19 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %rx, i32 36, <16 x float> %u, i16 %mi, i32 8)
  %o18 = getelementptr i8, ptr %out, i64 1152
  store <16 x float> %r19, ptr %o18, align 1
  ret void
}

define void @t_mask_rndscale_ps_512_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <16 x float>, ptr %z0.p, align 1
  %r0 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %z0, i32 36, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <16 x float>, ptr %z1.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %z1, i32 36, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <16 x float>, ptr %z2.p, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %z2, i32 36, <16 x float> %u, i16 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getexp_ps_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r1, ptr %o0, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %rx, <4 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r2, ptr %o1, align 1
  %r3 = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> zeroinitializer, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r3, ptr %o2, align 1
  %r4 = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %u, i8 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x float> %r4, ptr %o3, align 1
  %r5 = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %rx, <4 x float> %u, i8 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x float> %r5, ptr %o4, align 1
  %r6 = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %rx, <4 x float> zeroinitializer, i8 6)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x float> %r6, ptr %o5, align 1
  ret void
}

define void @t_mask_getexp_ps_128_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x float>, ptr %z0.p, align 1
  %r0 = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %z0, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x float>, ptr %z1.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %z1, <4 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x float>, ptr %z2.p, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %z2, <4 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getexp_ps_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r1, ptr %o0, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %rx, <8 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r2, ptr %o1, align 1
  %r3 = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> zeroinitializer, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r3, ptr %o2, align 1
  %r4 = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %u, i8 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x float> %r4, ptr %o3, align 1
  %r5 = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %rx, <8 x float> %u, i8 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x float> %r5, ptr %o4, align 1
  %r6 = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %rx, <8 x float> zeroinitializer, i8 6)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x float> %r6, ptr %o5, align 1
  ret void
}

define void @t_mask_getexp_ps_256_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x float>, ptr %z0.p, align 1
  %r0 = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %z0, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x float>, ptr %z1.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %z1, <8 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x float>, ptr %z2.p, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %z2, <8 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getexp_ps_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <16 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <16 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <16 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r1, ptr %o0, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %rx, <16 x float> poison, i16 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r2, ptr %o1, align 1
  %r3 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r3, ptr %o2, align 1
  %r4 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %u, i16 %mi, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x float> %r4, ptr %o3, align 1
  %r5 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %rx, <16 x float> %u, i16 5, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x float> %r5, ptr %o4, align 1
  %r6 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %rx, <16 x float> zeroinitializer, i16 6, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x float> %r6, ptr %o5, align 1
  %r7 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %u, i16 -1, i32 8)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <16 x float> %r7, ptr %o6, align 1
  %r8 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %rx, <16 x float> zeroinitializer, i16 %mi, i32 8)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <16 x float> %r8, ptr %o7, align 1
  %r9 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %u, i16 -1, i32 12)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <16 x float> %r9, ptr %o8, align 1
  %r10 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %rx, <16 x float> zeroinitializer, i16 %mi, i32 12)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <16 x float> %r10, ptr %o9, align 1
  %r11 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %rx, <16 x float> %u, i16 %mi, i32 8)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <16 x float> %r11, ptr %o10, align 1
  ret void
}

define void @t_mask_getexp_ps_512_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <16 x float>, ptr %z0.p, align 1
  %r0 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %z0, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <16 x float>, ptr %z1.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %z1, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <16 x float>, ptr %z2.p, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %z2, <16 x float> %u, i16 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getmant_ps_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %x, i32 0, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r1, ptr %o0, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %rx, i32 0, <4 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r2, ptr %o1, align 1
  %r3 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %x, i32 1, <4 x float> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r3, ptr %o2, align 1
  %r4 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %rx, i32 1, <4 x float> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x float> %r4, ptr %o3, align 1
  %r5 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %x, i32 6, <4 x float> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x float> %r5, ptr %o4, align 1
  %r6 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %rx, i32 6, <4 x float> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x float> %r6, ptr %o5, align 1
  %r7 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %x, i32 11, <4 x float> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x float> %r7, ptr %o6, align 1
  %r8 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %rx, i32 11, <4 x float> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x float> %r8, ptr %o7, align 1
  %r9 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %x, i32 11, <4 x float> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <4 x float> %r9, ptr %o8, align 1
  %r10 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %x, i32 11, <4 x float> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <4 x float> %r10, ptr %o9, align 1
  %r11 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %rx, i32 11, <4 x float> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <4 x float> %r11, ptr %o10, align 1
  %r12 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %rx, i32 11, <4 x float> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <4 x float> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_getmant_ps_128_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x float>, ptr %z0.p, align 1
  %r0 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %z0, i32 11, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x float>, ptr %z1.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %z1, i32 11, <4 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x float>, ptr %z2.p, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float> %z2, i32 11, <4 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getmant_ps_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %x, i32 0, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r1, ptr %o0, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %rx, i32 0, <8 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r2, ptr %o1, align 1
  %r3 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %x, i32 1, <8 x float> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r3, ptr %o2, align 1
  %r4 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %rx, i32 1, <8 x float> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x float> %r4, ptr %o3, align 1
  %r5 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %x, i32 6, <8 x float> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x float> %r5, ptr %o4, align 1
  %r6 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %rx, i32 6, <8 x float> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x float> %r6, ptr %o5, align 1
  %r7 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %x, i32 11, <8 x float> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x float> %r7, ptr %o6, align 1
  %r8 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %rx, i32 11, <8 x float> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x float> %r8, ptr %o7, align 1
  %r9 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %x, i32 11, <8 x float> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x float> %r9, ptr %o8, align 1
  %r10 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %x, i32 11, <8 x float> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x float> %r10, ptr %o9, align 1
  %r11 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %rx, i32 11, <8 x float> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x float> %r11, ptr %o10, align 1
  %r12 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %rx, i32 11, <8 x float> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x float> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_getmant_ps_256_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x float>, ptr %z0.p, align 1
  %r0 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %z0, i32 11, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x float>, ptr %z1.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %z1, i32 11, <8 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x float>, ptr %z2.p, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float> %z2, i32 11, <8 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getmant_ps_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <16 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <16 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <16 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %x, i32 0, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r1, ptr %o0, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %rx, i32 0, <16 x float> poison, i16 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r2, ptr %o1, align 1
  %r3 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %x, i32 1, <16 x float> poison, i16 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r3, ptr %o2, align 1
  %r4 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %rx, i32 1, <16 x float> poison, i16 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x float> %r4, ptr %o3, align 1
  %r5 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %x, i32 6, <16 x float> poison, i16 -1, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x float> %r5, ptr %o4, align 1
  %r6 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %rx, i32 6, <16 x float> poison, i16 -1, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x float> %r6, ptr %o5, align 1
  %r7 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %x, i32 11, <16 x float> poison, i16 -1, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <16 x float> %r7, ptr %o6, align 1
  %r8 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %rx, i32 11, <16 x float> poison, i16 -1, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <16 x float> %r8, ptr %o7, align 1
  %r9 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %x, i32 11, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <16 x float> %r9, ptr %o8, align 1
  %r10 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %x, i32 11, <16 x float> %u, i16 %mi, i32 4)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <16 x float> %r10, ptr %o9, align 1
  %r11 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %rx, i32 11, <16 x float> %u, i16 5, i32 4)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <16 x float> %r11, ptr %o10, align 1
  %r12 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %rx, i32 11, <16 x float> zeroinitializer, i16 6, i32 4)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <16 x float> %r12, ptr %o11, align 1
  %r13 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %x, i32 11, <16 x float> %u, i16 -1, i32 8)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <16 x float> %r13, ptr %o12, align 1
  %r14 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %rx, i32 11, <16 x float> zeroinitializer, i16 %mi, i32 8)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <16 x float> %r14, ptr %o13, align 1
  %r15 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %x, i32 11, <16 x float> %u, i16 -1, i32 12)
  %o14 = getelementptr i8, ptr %out, i64 896
  store <16 x float> %r15, ptr %o14, align 1
  %r16 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %rx, i32 11, <16 x float> zeroinitializer, i16 %mi, i32 12)
  %o15 = getelementptr i8, ptr %out, i64 960
  store <16 x float> %r16, ptr %o15, align 1
  %r17 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %rx, i32 11, <16 x float> %u, i16 %mi, i32 8)
  %o16 = getelementptr i8, ptr %out, i64 1024
  store <16 x float> %r17, ptr %o16, align 1
  ret void
}

define void @t_mask_getmant_ps_512_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <16 x float>, ptr %z0.p, align 1
  %r0 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %z0, i32 11, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <16 x float>, ptr %z1.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %z1, i32 11, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <16 x float>, ptr %z2.p, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float> %z2, i32 11, <16 x float> %u, i16 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_reduce_ps_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %x, i32 0, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r1, ptr %o0, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %rx, i32 0, <4 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r2, ptr %o1, align 1
  %r3 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %x, i32 9, <4 x float> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r3, ptr %o2, align 1
  %r4 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %rx, i32 9, <4 x float> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x float> %r4, ptr %o3, align 1
  %r5 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %x, i32 20, <4 x float> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x float> %r5, ptr %o4, align 1
  %r6 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %rx, i32 20, <4 x float> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x float> %r6, ptr %o5, align 1
  %r7 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %x, i32 59, <4 x float> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x float> %r7, ptr %o6, align 1
  %r8 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %rx, i32 59, <4 x float> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x float> %r8, ptr %o7, align 1
  %r9 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %x, i32 59, <4 x float> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <4 x float> %r9, ptr %o8, align 1
  %r10 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %x, i32 59, <4 x float> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <4 x float> %r10, ptr %o9, align 1
  %r11 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %rx, i32 59, <4 x float> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <4 x float> %r11, ptr %o10, align 1
  %r12 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %rx, i32 59, <4 x float> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <4 x float> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_reduce_ps_128_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x float>, ptr %z0.p, align 1
  %r0 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %z0, i32 59, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x float>, ptr %z1.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %z1, i32 59, <4 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x float>, ptr %z2.p, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float> %z2, i32 59, <4 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_reduce_ps_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %x, i32 0, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r1, ptr %o0, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %rx, i32 0, <8 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r2, ptr %o1, align 1
  %r3 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %x, i32 9, <8 x float> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r3, ptr %o2, align 1
  %r4 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %rx, i32 9, <8 x float> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x float> %r4, ptr %o3, align 1
  %r5 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %x, i32 20, <8 x float> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x float> %r5, ptr %o4, align 1
  %r6 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %rx, i32 20, <8 x float> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x float> %r6, ptr %o5, align 1
  %r7 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %x, i32 59, <8 x float> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x float> %r7, ptr %o6, align 1
  %r8 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %rx, i32 59, <8 x float> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x float> %r8, ptr %o7, align 1
  %r9 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %x, i32 59, <8 x float> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x float> %r9, ptr %o8, align 1
  %r10 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %x, i32 59, <8 x float> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x float> %r10, ptr %o9, align 1
  %r11 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %rx, i32 59, <8 x float> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x float> %r11, ptr %o10, align 1
  %r12 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %rx, i32 59, <8 x float> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x float> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_reduce_ps_256_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x float>, ptr %z0.p, align 1
  %r0 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %z0, i32 59, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x float>, ptr %z1.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %z1, i32 59, <8 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x float>, ptr %z2.p, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float> %z2, i32 59, <8 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_reduce_ps_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <16 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <16 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <16 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %x, i32 0, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r1, ptr %o0, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %rx, i32 0, <16 x float> poison, i16 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r2, ptr %o1, align 1
  %r3 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %x, i32 9, <16 x float> poison, i16 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r3, ptr %o2, align 1
  %r4 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %rx, i32 9, <16 x float> poison, i16 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x float> %r4, ptr %o3, align 1
  %r5 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %x, i32 20, <16 x float> poison, i16 -1, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x float> %r5, ptr %o4, align 1
  %r6 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %rx, i32 20, <16 x float> poison, i16 -1, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x float> %r6, ptr %o5, align 1
  %r7 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %x, i32 59, <16 x float> poison, i16 -1, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <16 x float> %r7, ptr %o6, align 1
  %r8 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %rx, i32 59, <16 x float> poison, i16 -1, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <16 x float> %r8, ptr %o7, align 1
  %r9 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %x, i32 59, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <16 x float> %r9, ptr %o8, align 1
  %r10 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %x, i32 59, <16 x float> %u, i16 %mi, i32 4)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <16 x float> %r10, ptr %o9, align 1
  %r11 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %rx, i32 59, <16 x float> %u, i16 5, i32 4)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <16 x float> %r11, ptr %o10, align 1
  %r12 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %rx, i32 59, <16 x float> zeroinitializer, i16 6, i32 4)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <16 x float> %r12, ptr %o11, align 1
  %r13 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %x, i32 59, <16 x float> %u, i16 -1, i32 8)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <16 x float> %r13, ptr %o12, align 1
  %r14 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %rx, i32 59, <16 x float> zeroinitializer, i16 %mi, i32 8)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <16 x float> %r14, ptr %o13, align 1
  %r15 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %x, i32 59, <16 x float> %u, i16 -1, i32 12)
  %o14 = getelementptr i8, ptr %out, i64 896
  store <16 x float> %r15, ptr %o14, align 1
  %r16 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %rx, i32 59, <16 x float> zeroinitializer, i16 %mi, i32 12)
  %o15 = getelementptr i8, ptr %out, i64 960
  store <16 x float> %r16, ptr %o15, align 1
  %r17 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %rx, i32 59, <16 x float> %u, i16 %mi, i32 8)
  %o16 = getelementptr i8, ptr %out, i64 1024
  store <16 x float> %r17, ptr %o16, align 1
  ret void
}

define void @t_mask_reduce_ps_512_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <16 x float>, ptr %z0.p, align 1
  %r0 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %z0, i32 59, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <16 x float>, ptr %z1.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %z1, i32 59, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <16 x float>, ptr %z2.p, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float> %z2, i32 59, <16 x float> %u, i16 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_range_ps_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %x, <4 x float> %y, i32 0, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r1, ptr %o0, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %rx, <4 x float> %ry, i32 0, <4 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r2, ptr %o1, align 1
  %r3 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %x, <4 x float> %y, i32 1, <4 x float> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r3, ptr %o2, align 1
  %r4 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %rx, <4 x float> %ry, i32 1, <4 x float> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x float> %r4, ptr %o3, align 1
  %r5 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %x, <4 x float> %y, i32 5, <4 x float> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x float> %r5, ptr %o4, align 1
  %r6 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %rx, <4 x float> %ry, i32 5, <4 x float> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x float> %r6, ptr %o5, align 1
  %r7 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %x, <4 x float> %y, i32 14, <4 x float> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x float> %r7, ptr %o6, align 1
  %r8 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %rx, <4 x float> %ry, i32 14, <4 x float> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x float> %r8, ptr %o7, align 1
  %r9 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %x, <4 x float> %y, i32 14, <4 x float> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <4 x float> %r9, ptr %o8, align 1
  %r10 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %x, <4 x float> %y, i32 14, <4 x float> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <4 x float> %r10, ptr %o9, align 1
  %r11 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %rx, <4 x float> %ry, i32 14, <4 x float> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <4 x float> %r11, ptr %o10, align 1
  %r12 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %rx, <4 x float> %ry, i32 14, <4 x float> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <4 x float> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_range_ps_128_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <4 x float>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x float>, ptr %z0.p, align 1
  %r0 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %x, <4 x float> %z0, i32 14, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x float>, ptr %z1.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %x, <4 x float> %z1, i32 14, <4 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x float>, ptr %z2.p, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float> %x, <4 x float> %z2, i32 14, <4 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_range_ps_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %x, <8 x float> %y, i32 0, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r1, ptr %o0, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %rx, <8 x float> %ry, i32 0, <8 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r2, ptr %o1, align 1
  %r3 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %x, <8 x float> %y, i32 1, <8 x float> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r3, ptr %o2, align 1
  %r4 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %rx, <8 x float> %ry, i32 1, <8 x float> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x float> %r4, ptr %o3, align 1
  %r5 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %x, <8 x float> %y, i32 5, <8 x float> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x float> %r5, ptr %o4, align 1
  %r6 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %rx, <8 x float> %ry, i32 5, <8 x float> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x float> %r6, ptr %o5, align 1
  %r7 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %x, <8 x float> %y, i32 14, <8 x float> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x float> %r7, ptr %o6, align 1
  %r8 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %rx, <8 x float> %ry, i32 14, <8 x float> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x float> %r8, ptr %o7, align 1
  %r9 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %x, <8 x float> %y, i32 14, <8 x float> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x float> %r9, ptr %o8, align 1
  %r10 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %x, <8 x float> %y, i32 14, <8 x float> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x float> %r10, ptr %o9, align 1
  %r11 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %rx, <8 x float> %ry, i32 14, <8 x float> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x float> %r11, ptr %o10, align 1
  %r12 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %rx, <8 x float> %ry, i32 14, <8 x float> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x float> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_range_ps_256_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <8 x float>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x float>, ptr %z0.p, align 1
  %r0 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %x, <8 x float> %z0, i32 14, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x float>, ptr %z1.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %x, <8 x float> %z1, i32 14, <8 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x float>, ptr %z2.p, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float> %x, <8 x float> %z2, i32 14, <8 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_range_ps_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <16 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <16 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <16 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %y, i32 0, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r1, ptr %o0, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %rx, <16 x float> %ry, i32 0, <16 x float> poison, i16 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r2, ptr %o1, align 1
  %r3 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %y, i32 1, <16 x float> poison, i16 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r3, ptr %o2, align 1
  %r4 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %rx, <16 x float> %ry, i32 1, <16 x float> poison, i16 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x float> %r4, ptr %o3, align 1
  %r5 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %y, i32 5, <16 x float> poison, i16 -1, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x float> %r5, ptr %o4, align 1
  %r6 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %rx, <16 x float> %ry, i32 5, <16 x float> poison, i16 -1, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x float> %r6, ptr %o5, align 1
  %r7 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %y, i32 14, <16 x float> poison, i16 -1, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <16 x float> %r7, ptr %o6, align 1
  %r8 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %rx, <16 x float> %ry, i32 14, <16 x float> poison, i16 -1, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <16 x float> %r8, ptr %o7, align 1
  %r9 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %y, i32 14, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <16 x float> %r9, ptr %o8, align 1
  %r10 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %y, i32 14, <16 x float> %u, i16 %mi, i32 4)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <16 x float> %r10, ptr %o9, align 1
  %r11 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %rx, <16 x float> %ry, i32 14, <16 x float> %u, i16 5, i32 4)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <16 x float> %r11, ptr %o10, align 1
  %r12 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %rx, <16 x float> %ry, i32 14, <16 x float> zeroinitializer, i16 6, i32 4)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <16 x float> %r12, ptr %o11, align 1
  %r13 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %y, i32 14, <16 x float> %u, i16 -1, i32 8)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <16 x float> %r13, ptr %o12, align 1
  %r14 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %rx, <16 x float> %ry, i32 14, <16 x float> zeroinitializer, i16 %mi, i32 8)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <16 x float> %r14, ptr %o13, align 1
  %r15 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %y, i32 14, <16 x float> %u, i16 -1, i32 12)
  %o14 = getelementptr i8, ptr %out, i64 896
  store <16 x float> %r15, ptr %o14, align 1
  %r16 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %rx, <16 x float> %ry, i32 14, <16 x float> zeroinitializer, i16 %mi, i32 12)
  %o15 = getelementptr i8, ptr %out, i64 960
  store <16 x float> %r16, ptr %o15, align 1
  %r17 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %rx, <16 x float> %ry, i32 14, <16 x float> %u, i16 %mi, i32 8)
  %o16 = getelementptr i8, ptr %out, i64 1024
  store <16 x float> %r17, ptr %o16, align 1
  ret void
}

define void @t_mask_range_ps_512_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <16 x float>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <16 x float>, ptr %z0.p, align 1
  %r0 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %z0, i32 14, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <16 x float>, ptr %z1.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %z1, i32 14, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <16 x float>, ptr %z2.p, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float> %x, <16 x float> %z2, i32 14, <16 x float> %u, i16 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_scalef_ps_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.scalef.ps.128(<4 x float> %x, <4 x float> %y, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r1, ptr %o0, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.scalef.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r2, ptr %o1, align 1
  %r3 = call <4 x float> @llvm.x86.avx512.mask.scalef.ps.128(<4 x float> %x, <4 x float> %y, <4 x float> zeroinitializer, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r3, ptr %o2, align 1
  %r4 = call <4 x float> @llvm.x86.avx512.mask.scalef.ps.128(<4 x float> %x, <4 x float> %y, <4 x float> %u, i8 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x float> %r4, ptr %o3, align 1
  %r5 = call <4 x float> @llvm.x86.avx512.mask.scalef.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x float> %u, i8 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x float> %r5, ptr %o4, align 1
  %r6 = call <4 x float> @llvm.x86.avx512.mask.scalef.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x float> zeroinitializer, i8 6)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x float> %r6, ptr %o5, align 1
  ret void
}

define void @t_mask_scalef_ps_128_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <4 x float>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x float>, ptr %z0.p, align 1
  %r0 = call <4 x float> @llvm.x86.avx512.mask.scalef.ps.128(<4 x float> %x, <4 x float> %z0, <4 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x float>, ptr %z1.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.scalef.ps.128(<4 x float> %x, <4 x float> %z1, <4 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x float>, ptr %z2.p, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.scalef.ps.128(<4 x float> %x, <4 x float> %z2, <4 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_scalef_ps_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.scalef.ps.256(<8 x float> %x, <8 x float> %y, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r1, ptr %o0, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.scalef.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x float> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r2, ptr %o1, align 1
  %r3 = call <8 x float> @llvm.x86.avx512.mask.scalef.ps.256(<8 x float> %x, <8 x float> %y, <8 x float> zeroinitializer, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r3, ptr %o2, align 1
  %r4 = call <8 x float> @llvm.x86.avx512.mask.scalef.ps.256(<8 x float> %x, <8 x float> %y, <8 x float> %u, i8 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x float> %r4, ptr %o3, align 1
  %r5 = call <8 x float> @llvm.x86.avx512.mask.scalef.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x float> %u, i8 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x float> %r5, ptr %o4, align 1
  %r6 = call <8 x float> @llvm.x86.avx512.mask.scalef.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x float> zeroinitializer, i8 6)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x float> %r6, ptr %o5, align 1
  ret void
}

define void @t_mask_scalef_ps_256_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <8 x float>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x float>, ptr %z0.p, align 1
  %r0 = call <8 x float> @llvm.x86.avx512.mask.scalef.ps.256(<8 x float> %x, <8 x float> %z0, <8 x float> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x float>, ptr %z1.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.scalef.ps.256(<8 x float> %x, <8 x float> %z1, <8 x float> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x float>, ptr %z2.p, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.scalef.ps.256(<8 x float> %x, <8 x float> %z2, <8 x float> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_scalef_ps_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <16 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <16 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <16 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r1, ptr %o0, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x float> poison, i16 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r2, ptr %o1, align 1
  %r3 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r3, ptr %o2, align 1
  %r4 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> %u, i16 %mi, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x float> %r4, ptr %o3, align 1
  %r5 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x float> %u, i16 5, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x float> %r5, ptr %o4, align 1
  %r6 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x float> zeroinitializer, i16 6, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x float> %r6, ptr %o5, align 1
  %r7 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> %u, i16 -1, i32 8)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <16 x float> %r7, ptr %o6, align 1
  %r8 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x float> zeroinitializer, i16 %mi, i32 8)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <16 x float> %r8, ptr %o7, align 1
  %r9 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> %u, i16 -1, i32 9)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <16 x float> %r9, ptr %o8, align 1
  %r10 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x float> zeroinitializer, i16 %mi, i32 9)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <16 x float> %r10, ptr %o9, align 1
  %r11 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> %u, i16 -1, i32 10)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <16 x float> %r11, ptr %o10, align 1
  %r12 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x float> zeroinitializer, i16 %mi, i32 10)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <16 x float> %r12, ptr %o11, align 1
  %r13 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> %u, i16 -1, i32 11)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <16 x float> %r13, ptr %o12, align 1
  %r14 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x float> zeroinitializer, i16 %mi, i32 11)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <16 x float> %r14, ptr %o13, align 1
  %r15 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x float> %u, i16 %mi, i32 11)
  %o14 = getelementptr i8, ptr %out, i64 896
  store <16 x float> %r15, ptr %o14, align 1
  ret void
}

define void @t_mask_scalef_ps_512_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <16 x float>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <16 x float>, ptr %z0.p, align 1
  %r0 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %z0, <16 x float> poison, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <16 x float>, ptr %z1.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %z1, <16 x float> zeroinitializer, i16 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <16 x float>, ptr %z2.p, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %z2, <16 x float> %u, i16 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_fixupimm_ps_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <4 x i32>, ptr %tb.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %tb, i32 0, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r1, ptr %o0, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x i32> %tb, i32 0, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r2, ptr %o1, align 1
  %r3 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %tb, i32 55, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r3, ptr %o2, align 1
  %r4 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x i32> %tb, i32 55, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x float> %r4, ptr %o3, align 1
  %r5 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %tb, i32 55, i8 %mi)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x float> %r5, ptr %o4, align 1
  %r6 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %tb, i32 55, i8 %mi)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x float> %r6, ptr %o5, align 1
  %r7 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x i32> %tb, i32 55, i8 5)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x float> %r7, ptr %o6, align 1
  %r8 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x i32> %tb, i32 55, i8 6)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x float> %r8, ptr %o7, align 1
  ret void
}

define void @t_mask_fixupimm_ps_128_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <4 x float>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <4 x i32>, ptr %z0.p, align 1
  %r0 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %z0, i32 55, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <4 x i32>, ptr %z1.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %z1, i32 55, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <4 x i32>, ptr %z2.p, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %z2, i32 55, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_maskz_fixupimm_ps_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <4 x i32>, ptr %tb.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %tb, i32 0, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r1, ptr %o0, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x i32> %tb, i32 0, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r2, ptr %o1, align 1
  %r3 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %tb, i32 55, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r3, ptr %o2, align 1
  %r4 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x i32> %tb, i32 55, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x float> %r4, ptr %o3, align 1
  %r5 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %tb, i32 55, i8 %mi)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x float> %r5, ptr %o4, align 1
  %r6 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %tb, i32 55, i8 %mi)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x float> %r6, ptr %o5, align 1
  %r7 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x i32> %tb, i32 55, i8 5)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x float> %r7, ptr %o6, align 1
  %r8 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %rx, <4 x float> %ry, <4 x i32> %tb, i32 55, i8 6)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x float> %r8, ptr %o7, align 1
  ret void
}

define void @t_maskz_fixupimm_ps_128_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <4 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <4 x float>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <4 x i32>, ptr %z0.p, align 1
  %r0 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %z0, i32 55, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <4 x i32>, ptr %z1.p, align 1
  %r1 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %z1, i32 55, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <4 x i32>, ptr %z2.p, align 1
  %r2 = call <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float> %x, <4 x float> %y, <4 x i32> %z2, i32 55, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_fixupimm_ps_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <8 x i32>, ptr %tb.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %tb, i32 0, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r1, ptr %o0, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x i32> %tb, i32 0, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r2, ptr %o1, align 1
  %r3 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %tb, i32 55, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r3, ptr %o2, align 1
  %r4 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x i32> %tb, i32 55, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x float> %r4, ptr %o3, align 1
  %r5 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %tb, i32 55, i8 %mi)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x float> %r5, ptr %o4, align 1
  %r6 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %tb, i32 55, i8 %mi)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x float> %r6, ptr %o5, align 1
  %r7 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x i32> %tb, i32 55, i8 5)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x float> %r7, ptr %o6, align 1
  %r8 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x i32> %tb, i32 55, i8 6)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x float> %r8, ptr %o7, align 1
  ret void
}

define void @t_mask_fixupimm_ps_256_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <8 x float>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <8 x i32>, ptr %z0.p, align 1
  %r0 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %z0, i32 55, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <8 x i32>, ptr %z1.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %z1, i32 55, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <8 x i32>, ptr %z2.p, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %z2, i32 55, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_maskz_fixupimm_ps_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <8 x i32>, ptr %tb.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %tb, i32 0, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r1, ptr %o0, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x i32> %tb, i32 0, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r2, ptr %o1, align 1
  %r3 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %tb, i32 55, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r3, ptr %o2, align 1
  %r4 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x i32> %tb, i32 55, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x float> %r4, ptr %o3, align 1
  %r5 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %tb, i32 55, i8 %mi)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x float> %r5, ptr %o4, align 1
  %r6 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %tb, i32 55, i8 %mi)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x float> %r6, ptr %o5, align 1
  %r7 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x i32> %tb, i32 55, i8 5)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x float> %r7, ptr %o6, align 1
  %r8 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %rx, <8 x float> %ry, <8 x i32> %tb, i32 55, i8 6)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x float> %r8, ptr %o7, align 1
  ret void
}

define void @t_maskz_fixupimm_ps_256_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <8 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <8 x float>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <8 x i32>, ptr %z0.p, align 1
  %r0 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %z0, i32 55, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <8 x i32>, ptr %z1.p, align 1
  %r1 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %z1, i32 55, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <8 x i32>, ptr %z2.p, align 1
  %r2 = call <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float> %x, <8 x float> %y, <8 x i32> %z2, i32 55, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_fixupimm_ps_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <16 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <16 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <16 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <16 x i32>, ptr %tb.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 0, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r1, ptr %o0, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 0, i16 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r2, ptr %o1, align 1
  %r3 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 55, i16 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r3, ptr %o2, align 1
  %r4 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x float> %r4, ptr %o3, align 1
  %r5 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 55, i16 %mi, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x float> %r5, ptr %o4, align 1
  %r6 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 55, i16 %mi, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x float> %r6, ptr %o5, align 1
  %r7 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 5, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <16 x float> %r7, ptr %o6, align 1
  %r8 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 6, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <16 x float> %r8, ptr %o7, align 1
  %r9 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 55, i16 -1, i32 8)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <16 x float> %r9, ptr %o8, align 1
  %r10 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 %mi, i32 8)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <16 x float> %r10, ptr %o9, align 1
  %r11 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 55, i16 -1, i32 12)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <16 x float> %r11, ptr %o10, align 1
  %r12 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 %mi, i32 12)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <16 x float> %r12, ptr %o11, align 1
  %r13 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 %mi, i32 8)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <16 x float> %r13, ptr %o12, align 1
  ret void
}

define void @t_mask_fixupimm_ps_512_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <16 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <16 x float>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <16 x i32>, ptr %z0.p, align 1
  %r0 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %z0, i32 55, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <16 x i32>, ptr %z1.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %z1, i32 55, i16 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <16 x i32>, ptr %z2.p, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %z2, i32 55, i16 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_maskz_fixupimm_ps_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <16 x float>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <16 x float>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <16 x float>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <16 x i32>, ptr %tb.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 0, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r1, ptr %o0, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 0, i16 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r2, ptr %o1, align 1
  %r3 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 55, i16 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r3, ptr %o2, align 1
  %r4 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x float> %r4, ptr %o3, align 1
  %r5 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 55, i16 %mi, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x float> %r5, ptr %o4, align 1
  %r6 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 55, i16 %mi, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x float> %r6, ptr %o5, align 1
  %r7 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 5, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <16 x float> %r7, ptr %o6, align 1
  %r8 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 6, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <16 x float> %r8, ptr %o7, align 1
  %r9 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 55, i16 -1, i32 8)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <16 x float> %r9, ptr %o8, align 1
  %r10 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 %mi, i32 8)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <16 x float> %r10, ptr %o9, align 1
  %r11 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %tb, i32 55, i16 -1, i32 12)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <16 x float> %r11, ptr %o10, align 1
  %r12 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 %mi, i32 12)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <16 x float> %r12, ptr %o11, align 1
  %r13 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %rx, <16 x float> %ry, <16 x i32> %tb, i32 55, i16 %mi, i32 8)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <16 x float> %r13, ptr %o12, align 1
  ret void
}

define void @t_maskz_fixupimm_ps_512_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <16 x float>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <16 x float>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <16 x i32>, ptr %z0.p, align 1
  %r0 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %z0, i32 55, i16 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <16 x i32>, ptr %z1.p, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %z1, i32 55, i16 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <16 x i32>, ptr %z2.p, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float> %x, <16 x float> %y, <16 x i32> %z2, i32 55, i16 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r2, ptr %o2, align 1
  ret void
}

define void @t_fpclass_ps_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x float>, ptr %rx.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x float>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x float>, ptr %u.p, align 1
  %c0 = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 1)
  %i0.w = shufflevector <4 x i1> %c0, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i0 = bitcast <8 x i1> %i0.w to i8
  %o0 = getelementptr i8, ptr %out, i64 0
  store i8 %i0, ptr %o0, align 1
  %c1 = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 6)
  %i1.w = shufflevector <4 x i1> %c1, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i1 = bitcast <8 x i1> %i1.w to i8
  %o1 = getelementptr i8, ptr %out, i64 64
  store i8 %i1, ptr %o1, align 1
  %c2 = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 24)
  %i2.w = shufflevector <4 x i1> %c2, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i2 = bitcast <8 x i1> %i2.w to i8
  %o2 = getelementptr i8, ptr %out, i64 128
  store i8 %i2, ptr %o2, align 1
  %c3 = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 32)
  %i3.w = shufflevector <4 x i1> %c3, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i3 = bitcast <8 x i1> %i3.w to i8
  %o3 = getelementptr i8, ptr %out, i64 192
  store i8 %i3, ptr %o3, align 1
  %c4 = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %i4.w = shufflevector <4 x i1> %c4, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i4 = bitcast <8 x i1> %i4.w to i8
  %o4 = getelementptr i8, ptr %out, i64 256
  store i8 %i4, ptr %o4, align 1
  %c5 = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 129)
  %i5.w = shufflevector <4 x i1> %c5, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i5 = bitcast <8 x i1> %i5.w to i8
  %o5 = getelementptr i8, ptr %out, i64 320
  store i8 %i5, ptr %o5, align 1
  %c6 = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %rx, i32 255)
  %i6.w = shufflevector <4 x i1> %c6, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i6 = bitcast <8 x i1> %i6.w to i8
  %o6 = getelementptr i8, ptr %out, i64 384
  store i8 %i6, ptr %o6, align 1
  %c7 = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %rx, i32 0)
  %i7.w = shufflevector <4 x i1> %c7, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i7 = bitcast <8 x i1> %i7.w to i8
  %o7 = getelementptr i8, ptr %out, i64 448
  store i8 %i7, ptr %o7, align 1
  %q = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 153)
  %sel = select <4 x i1> %q, <4 x float> %y, <4 x float> %u
  %o8 = getelementptr i8, ptr %out, i64 512
  store <4 x float> %sel, ptr %o8, align 1
  %lm.p = getelementptr i8, ptr %in, i64 1088
  %lm = load <4 x float>, ptr %lm.p, align 1
  %qm = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %lm, i32 7)
  %an = and <4 x i1> %qm, %c1
  %an.x = sext <4 x i1> %an to <4 x i32>
  %o9 = getelementptr i8, ptr %out, i64 576
  store <4 x i32> %an.x, ptr %o9, align 1
  %any.w = shufflevector <4 x i1> %c2, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %any = bitcast <8 x i1> %any.w to i8
  %z = icmp eq i8 %any, 0
  %zz = zext i1 %z to i32
  %o10 = getelementptr i8, ptr %out, i64 640
  store i32 %zz, ptr %o10, align 1
  %nt = xor <4 x i1> %c3, splat (i1 true)
  %sel2 = select <4 x i1> %nt, <4 x float> %x, <4 x float> zeroinitializer
  %o11 = getelementptr i8, ptr %out, i64 704
  store <4 x float> %sel2, ptr %o11, align 1
  ret void
}

define void @t_fpclass_ps_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x float>, ptr %rx.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x float>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x float>, ptr %u.p, align 1
  %c0 = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 1)
  %i0 = bitcast <8 x i1> %c0 to i8
  %o0 = getelementptr i8, ptr %out, i64 0
  store i8 %i0, ptr %o0, align 1
  %c1 = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 6)
  %i1 = bitcast <8 x i1> %c1 to i8
  %o1 = getelementptr i8, ptr %out, i64 64
  store i8 %i1, ptr %o1, align 1
  %c2 = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 24)
  %i2 = bitcast <8 x i1> %c2 to i8
  %o2 = getelementptr i8, ptr %out, i64 128
  store i8 %i2, ptr %o2, align 1
  %c3 = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 32)
  %i3 = bitcast <8 x i1> %c3 to i8
  %o3 = getelementptr i8, ptr %out, i64 192
  store i8 %i3, ptr %o3, align 1
  %c4 = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %i4 = bitcast <8 x i1> %c4 to i8
  %o4 = getelementptr i8, ptr %out, i64 256
  store i8 %i4, ptr %o4, align 1
  %c5 = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 129)
  %i5 = bitcast <8 x i1> %c5 to i8
  %o5 = getelementptr i8, ptr %out, i64 320
  store i8 %i5, ptr %o5, align 1
  %c6 = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %rx, i32 255)
  %i6 = bitcast <8 x i1> %c6 to i8
  %o6 = getelementptr i8, ptr %out, i64 384
  store i8 %i6, ptr %o6, align 1
  %c7 = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %rx, i32 0)
  %i7 = bitcast <8 x i1> %c7 to i8
  %o7 = getelementptr i8, ptr %out, i64 448
  store i8 %i7, ptr %o7, align 1
  %q = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 153)
  %sel = select <8 x i1> %q, <8 x float> %y, <8 x float> %u
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x float> %sel, ptr %o8, align 1
  %lm.p = getelementptr i8, ptr %in, i64 1088
  %lm = load <8 x float>, ptr %lm.p, align 1
  %qm = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %lm, i32 7)
  %an = and <8 x i1> %qm, %c1
  %an.x = sext <8 x i1> %an to <8 x i32>
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x i32> %an.x, ptr %o9, align 1
  %any = bitcast <8 x i1> %c2 to i8
  %z = icmp eq i8 %any, 0
  %zz = zext i1 %z to i32
  %o10 = getelementptr i8, ptr %out, i64 640
  store i32 %zz, ptr %o10, align 1
  %nt = xor <8 x i1> %c3, splat (i1 true)
  %sel2 = select <8 x i1> %nt, <8 x float> %x, <8 x float> zeroinitializer
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x float> %sel2, ptr %o11, align 1
  ret void
}

define void @t_fpclass_ps_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <16 x float>, ptr %rx.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x float>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <16 x float>, ptr %u.p, align 1
  %c0 = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 1)
  %i0 = bitcast <16 x i1> %c0 to i16
  %o0 = getelementptr i8, ptr %out, i64 0
  store i16 %i0, ptr %o0, align 1
  %c1 = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 6)
  %i1 = bitcast <16 x i1> %c1 to i16
  %o1 = getelementptr i8, ptr %out, i64 64
  store i16 %i1, ptr %o1, align 1
  %c2 = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 24)
  %i2 = bitcast <16 x i1> %c2 to i16
  %o2 = getelementptr i8, ptr %out, i64 128
  store i16 %i2, ptr %o2, align 1
  %c3 = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 32)
  %i3 = bitcast <16 x i1> %c3 to i16
  %o3 = getelementptr i8, ptr %out, i64 192
  store i16 %i3, ptr %o3, align 1
  %c4 = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %i4 = bitcast <16 x i1> %c4 to i16
  %o4 = getelementptr i8, ptr %out, i64 256
  store i16 %i4, ptr %o4, align 1
  %c5 = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 129)
  %i5 = bitcast <16 x i1> %c5 to i16
  %o5 = getelementptr i8, ptr %out, i64 320
  store i16 %i5, ptr %o5, align 1
  %c6 = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %rx, i32 255)
  %i6 = bitcast <16 x i1> %c6 to i16
  %o6 = getelementptr i8, ptr %out, i64 384
  store i16 %i6, ptr %o6, align 1
  %c7 = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %rx, i32 0)
  %i7 = bitcast <16 x i1> %c7 to i16
  %o7 = getelementptr i8, ptr %out, i64 448
  store i16 %i7, ptr %o7, align 1
  %q = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 153)
  %sel = select <16 x i1> %q, <16 x float> %y, <16 x float> %u
  %o8 = getelementptr i8, ptr %out, i64 512
  store <16 x float> %sel, ptr %o8, align 1
  %lm.p = getelementptr i8, ptr %in, i64 1088
  %lm = load <16 x float>, ptr %lm.p, align 1
  %qm = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %lm, i32 7)
  %an = and <16 x i1> %qm, %c1
  %an.x = sext <16 x i1> %an to <16 x i32>
  %o9 = getelementptr i8, ptr %out, i64 576
  store <16 x i32> %an.x, ptr %o9, align 1
  %any = bitcast <16 x i1> %c2 to i16
  %z = icmp eq i16 %any, 0
  %zz = zext i1 %z to i32
  %o10 = getelementptr i8, ptr %out, i64 640
  store i32 %zz, ptr %o10, align 1
  %nt = xor <16 x i1> %c3, splat (i1 true)
  %sel2 = select <16 x i1> %nt, <16 x float> %x, <16 x float> zeroinitializer
  %o11 = getelementptr i8, ptr %out, i64 704
  store <16 x float> %sel2, ptr %o11, align 1
  ret void
}

define void @t_vfmaddsub_ps_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %y.i.p = getelementptr i8, ptr %in, i64 0
  %y.i = load <16 x i32>, ptr %y.i.p, align 1
  %y.s = ashr <16 x i32> %y.i, splat (i32 20)
  %y.f = sitofp <16 x i32> %y.s to <16 x float>
  %y = fdiv <16 x float> %y.f, splat (float 7.0)
  %z.i.p = getelementptr i8, ptr %in, i64 64
  %z.i = load <16 x i32>, ptr %z.i.p, align 1
  %z.s = ashr <16 x i32> %z.i, splat (i32 20)
  %z.f = sitofp <16 x i32> %z.s to <16 x float>
  %z = fdiv <16 x float> %z.f, splat (float 7.0)
  %r0 = call <16 x float> @llvm.x86.avx512.vfmaddsub.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> %z, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r0, ptr %o0, align 1
  %r1 = call <16 x float> @llvm.x86.avx512.vfmaddsub.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> %z, i32 8)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x float> %r1, ptr %o1, align 1
  %r2 = call <16 x float> @llvm.x86.avx512.vfmaddsub.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> %z, i32 9)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x float> %r2, ptr %o2, align 1
  %r3 = call <16 x float> @llvm.x86.avx512.vfmaddsub.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> %z, i32 10)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x float> %r3, ptr %o3, align 1
  %r4 = call <16 x float> @llvm.x86.avx512.vfmaddsub.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> %z, i32 11)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x float> %r4, ptr %o4, align 1
  %zm.p = getelementptr i8, ptr %in, i64 1088
  %zm = load <16 x float>, ptr %zm.p, align 1
  %rm = call <16 x float> @llvm.x86.avx512.vfmaddsub.ps.512(<16 x float> %y, <16 x float> %z, <16 x float> %zm, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x float> %rm, ptr %o5, align 1
  ret void
}

define void @t_mask_rndscale_pd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <2 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <2 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %x, i32 0, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r1, ptr %o0, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %rx, i32 0, <2 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r2, ptr %o1, align 1
  %r3 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %x, i32 9, <2 x double> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r3, ptr %o2, align 1
  %r4 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %rx, i32 9, <2 x double> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <2 x double> %r4, ptr %o3, align 1
  %r5 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %x, i32 10, <2 x double> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <2 x double> %r5, ptr %o4, align 1
  %r6 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %rx, i32 10, <2 x double> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <2 x double> %r6, ptr %o5, align 1
  %r7 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %x, i32 27, <2 x double> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <2 x double> %r7, ptr %o6, align 1
  %r8 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %rx, i32 27, <2 x double> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <2 x double> %r8, ptr %o7, align 1
  %r9 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %x, i32 36, <2 x double> poison, i8 -1)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <2 x double> %r9, ptr %o8, align 1
  %r10 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %rx, i32 36, <2 x double> poison, i8 -1)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <2 x double> %r10, ptr %o9, align 1
  %r11 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %x, i32 36, <2 x double> zeroinitializer, i8 %mi)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <2 x double> %r11, ptr %o10, align 1
  %r12 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %x, i32 36, <2 x double> %u, i8 %mi)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <2 x double> %r12, ptr %o11, align 1
  %r13 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %rx, i32 36, <2 x double> %u, i8 5)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <2 x double> %r13, ptr %o12, align 1
  %r14 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %rx, i32 36, <2 x double> zeroinitializer, i8 6)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <2 x double> %r14, ptr %o13, align 1
  ret void
}

define void @t_mask_rndscale_pd_128_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <2 x double>, ptr %z0.p, align 1
  %r0 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %z0, i32 36, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <2 x double>, ptr %z1.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %z1, i32 36, <2 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <2 x double>, ptr %z2.p, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double> %z2, i32 36, <2 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_rndscale_pd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %x, i32 0, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r1, ptr %o0, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %rx, i32 0, <4 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r2, ptr %o1, align 1
  %r3 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %x, i32 9, <4 x double> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r3, ptr %o2, align 1
  %r4 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %rx, i32 9, <4 x double> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x double> %r4, ptr %o3, align 1
  %r5 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %x, i32 10, <4 x double> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x double> %r5, ptr %o4, align 1
  %r6 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %rx, i32 10, <4 x double> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x double> %r6, ptr %o5, align 1
  %r7 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %x, i32 27, <4 x double> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x double> %r7, ptr %o6, align 1
  %r8 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %rx, i32 27, <4 x double> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x double> %r8, ptr %o7, align 1
  %r9 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %x, i32 36, <4 x double> poison, i8 -1)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <4 x double> %r9, ptr %o8, align 1
  %r10 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %rx, i32 36, <4 x double> poison, i8 -1)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <4 x double> %r10, ptr %o9, align 1
  %r11 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %x, i32 36, <4 x double> zeroinitializer, i8 %mi)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <4 x double> %r11, ptr %o10, align 1
  %r12 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %x, i32 36, <4 x double> %u, i8 %mi)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <4 x double> %r12, ptr %o11, align 1
  %r13 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %rx, i32 36, <4 x double> %u, i8 5)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <4 x double> %r13, ptr %o12, align 1
  %r14 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %rx, i32 36, <4 x double> zeroinitializer, i8 6)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <4 x double> %r14, ptr %o13, align 1
  ret void
}

define void @t_mask_rndscale_pd_256_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x double>, ptr %z0.p, align 1
  %r0 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %z0, i32 36, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x double>, ptr %z1.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %z1, i32 36, <4 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x double>, ptr %z2.p, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double> %z2, i32 36, <4 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_rndscale_pd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %x, i32 0, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r1, ptr %o0, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %rx, i32 0, <8 x double> poison, i8 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r2, ptr %o1, align 1
  %r3 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %x, i32 9, <8 x double> poison, i8 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r3, ptr %o2, align 1
  %r4 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %rx, i32 9, <8 x double> poison, i8 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x double> %r4, ptr %o3, align 1
  %r5 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %x, i32 10, <8 x double> poison, i8 -1, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x double> %r5, ptr %o4, align 1
  %r6 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %rx, i32 10, <8 x double> poison, i8 -1, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x double> %r6, ptr %o5, align 1
  %r7 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %x, i32 27, <8 x double> poison, i8 -1, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x double> %r7, ptr %o6, align 1
  %r8 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %rx, i32 27, <8 x double> poison, i8 -1, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x double> %r8, ptr %o7, align 1
  %r9 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %x, i32 36, <8 x double> poison, i8 -1, i32 4)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x double> %r9, ptr %o8, align 1
  %r10 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %rx, i32 36, <8 x double> poison, i8 -1, i32 4)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x double> %r10, ptr %o9, align 1
  %r11 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %x, i32 36, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x double> %r11, ptr %o10, align 1
  %r12 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %x, i32 36, <8 x double> %u, i8 %mi, i32 4)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x double> %r12, ptr %o11, align 1
  %r13 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %rx, i32 36, <8 x double> %u, i8 5, i32 4)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <8 x double> %r13, ptr %o12, align 1
  %r14 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %rx, i32 36, <8 x double> zeroinitializer, i8 6, i32 4)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <8 x double> %r14, ptr %o13, align 1
  %r15 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %x, i32 36, <8 x double> %u, i8 -1, i32 8)
  %o14 = getelementptr i8, ptr %out, i64 896
  store <8 x double> %r15, ptr %o14, align 1
  %r16 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %rx, i32 36, <8 x double> zeroinitializer, i8 %mi, i32 8)
  %o15 = getelementptr i8, ptr %out, i64 960
  store <8 x double> %r16, ptr %o15, align 1
  %r17 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %x, i32 36, <8 x double> %u, i8 -1, i32 12)
  %o16 = getelementptr i8, ptr %out, i64 1024
  store <8 x double> %r17, ptr %o16, align 1
  %r18 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %rx, i32 36, <8 x double> zeroinitializer, i8 %mi, i32 12)
  %o17 = getelementptr i8, ptr %out, i64 1088
  store <8 x double> %r18, ptr %o17, align 1
  %r19 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %rx, i32 36, <8 x double> %u, i8 %mi, i32 8)
  %o18 = getelementptr i8, ptr %out, i64 1152
  store <8 x double> %r19, ptr %o18, align 1
  ret void
}

define void @t_mask_rndscale_pd_512_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x double>, ptr %z0.p, align 1
  %r0 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %z0, i32 36, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x double>, ptr %z1.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %z1, i32 36, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x double>, ptr %z2.p, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double> %z2, i32 36, <8 x double> %u, i8 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getexp_pd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <2 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <2 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double> %x, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r1, ptr %o0, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double> %rx, <2 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r2, ptr %o1, align 1
  %r3 = call <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double> %x, <2 x double> zeroinitializer, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r3, ptr %o2, align 1
  %r4 = call <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double> %x, <2 x double> %u, i8 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <2 x double> %r4, ptr %o3, align 1
  %r5 = call <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double> %rx, <2 x double> %u, i8 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <2 x double> %r5, ptr %o4, align 1
  %r6 = call <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double> %rx, <2 x double> zeroinitializer, i8 6)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <2 x double> %r6, ptr %o5, align 1
  ret void
}

define void @t_mask_getexp_pd_128_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <2 x double>, ptr %z0.p, align 1
  %r0 = call <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double> %z0, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <2 x double>, ptr %z1.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double> %z1, <2 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <2 x double>, ptr %z2.p, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double> %z2, <2 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getexp_pd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.getexp.pd.256(<4 x double> %x, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r1, ptr %o0, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.getexp.pd.256(<4 x double> %rx, <4 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r2, ptr %o1, align 1
  %r3 = call <4 x double> @llvm.x86.avx512.mask.getexp.pd.256(<4 x double> %x, <4 x double> zeroinitializer, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r3, ptr %o2, align 1
  %r4 = call <4 x double> @llvm.x86.avx512.mask.getexp.pd.256(<4 x double> %x, <4 x double> %u, i8 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x double> %r4, ptr %o3, align 1
  %r5 = call <4 x double> @llvm.x86.avx512.mask.getexp.pd.256(<4 x double> %rx, <4 x double> %u, i8 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x double> %r5, ptr %o4, align 1
  %r6 = call <4 x double> @llvm.x86.avx512.mask.getexp.pd.256(<4 x double> %rx, <4 x double> zeroinitializer, i8 6)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x double> %r6, ptr %o5, align 1
  ret void
}

define void @t_mask_getexp_pd_256_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x double>, ptr %z0.p, align 1
  %r0 = call <4 x double> @llvm.x86.avx512.mask.getexp.pd.256(<4 x double> %z0, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x double>, ptr %z1.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.getexp.pd.256(<4 x double> %z1, <4 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x double>, ptr %z2.p, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.getexp.pd.256(<4 x double> %z2, <4 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getexp_pd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %x, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r1, ptr %o0, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %rx, <8 x double> poison, i8 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r2, ptr %o1, align 1
  %r3 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %x, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r3, ptr %o2, align 1
  %r4 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %x, <8 x double> %u, i8 %mi, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x double> %r4, ptr %o3, align 1
  %r5 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %rx, <8 x double> %u, i8 5, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x double> %r5, ptr %o4, align 1
  %r6 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %rx, <8 x double> zeroinitializer, i8 6, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x double> %r6, ptr %o5, align 1
  %r7 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %x, <8 x double> %u, i8 -1, i32 8)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x double> %r7, ptr %o6, align 1
  %r8 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %rx, <8 x double> zeroinitializer, i8 %mi, i32 8)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x double> %r8, ptr %o7, align 1
  %r9 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %x, <8 x double> %u, i8 -1, i32 12)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x double> %r9, ptr %o8, align 1
  %r10 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %rx, <8 x double> zeroinitializer, i8 %mi, i32 12)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x double> %r10, ptr %o9, align 1
  %r11 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %rx, <8 x double> %u, i8 %mi, i32 8)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x double> %r11, ptr %o10, align 1
  ret void
}

define void @t_mask_getexp_pd_512_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x double>, ptr %z0.p, align 1
  %r0 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %z0, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x double>, ptr %z1.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %z1, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x double>, ptr %z2.p, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %z2, <8 x double> %u, i8 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getmant_pd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <2 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <2 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %x, i32 0, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r1, ptr %o0, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %rx, i32 0, <2 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r2, ptr %o1, align 1
  %r3 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %x, i32 1, <2 x double> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r3, ptr %o2, align 1
  %r4 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %rx, i32 1, <2 x double> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <2 x double> %r4, ptr %o3, align 1
  %r5 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %x, i32 6, <2 x double> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <2 x double> %r5, ptr %o4, align 1
  %r6 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %rx, i32 6, <2 x double> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <2 x double> %r6, ptr %o5, align 1
  %r7 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %x, i32 11, <2 x double> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <2 x double> %r7, ptr %o6, align 1
  %r8 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %rx, i32 11, <2 x double> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <2 x double> %r8, ptr %o7, align 1
  %r9 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %x, i32 11, <2 x double> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <2 x double> %r9, ptr %o8, align 1
  %r10 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %x, i32 11, <2 x double> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <2 x double> %r10, ptr %o9, align 1
  %r11 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %rx, i32 11, <2 x double> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <2 x double> %r11, ptr %o10, align 1
  %r12 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %rx, i32 11, <2 x double> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <2 x double> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_getmant_pd_128_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <2 x double>, ptr %z0.p, align 1
  %r0 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %z0, i32 11, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <2 x double>, ptr %z1.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %z1, i32 11, <2 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <2 x double>, ptr %z2.p, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double> %z2, i32 11, <2 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getmant_pd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %x, i32 0, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r1, ptr %o0, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %rx, i32 0, <4 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r2, ptr %o1, align 1
  %r3 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %x, i32 1, <4 x double> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r3, ptr %o2, align 1
  %r4 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %rx, i32 1, <4 x double> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x double> %r4, ptr %o3, align 1
  %r5 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %x, i32 6, <4 x double> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x double> %r5, ptr %o4, align 1
  %r6 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %rx, i32 6, <4 x double> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x double> %r6, ptr %o5, align 1
  %r7 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %x, i32 11, <4 x double> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x double> %r7, ptr %o6, align 1
  %r8 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %rx, i32 11, <4 x double> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x double> %r8, ptr %o7, align 1
  %r9 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %x, i32 11, <4 x double> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <4 x double> %r9, ptr %o8, align 1
  %r10 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %x, i32 11, <4 x double> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <4 x double> %r10, ptr %o9, align 1
  %r11 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %rx, i32 11, <4 x double> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <4 x double> %r11, ptr %o10, align 1
  %r12 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %rx, i32 11, <4 x double> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <4 x double> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_getmant_pd_256_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x double>, ptr %z0.p, align 1
  %r0 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %z0, i32 11, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x double>, ptr %z1.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %z1, i32 11, <4 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x double>, ptr %z2.p, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double> %z2, i32 11, <4 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_getmant_pd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %x, i32 0, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r1, ptr %o0, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %rx, i32 0, <8 x double> poison, i8 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r2, ptr %o1, align 1
  %r3 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %x, i32 1, <8 x double> poison, i8 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r3, ptr %o2, align 1
  %r4 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %rx, i32 1, <8 x double> poison, i8 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x double> %r4, ptr %o3, align 1
  %r5 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %x, i32 6, <8 x double> poison, i8 -1, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x double> %r5, ptr %o4, align 1
  %r6 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %rx, i32 6, <8 x double> poison, i8 -1, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x double> %r6, ptr %o5, align 1
  %r7 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %x, i32 11, <8 x double> poison, i8 -1, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x double> %r7, ptr %o6, align 1
  %r8 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %rx, i32 11, <8 x double> poison, i8 -1, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x double> %r8, ptr %o7, align 1
  %r9 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %x, i32 11, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x double> %r9, ptr %o8, align 1
  %r10 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %x, i32 11, <8 x double> %u, i8 %mi, i32 4)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x double> %r10, ptr %o9, align 1
  %r11 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %rx, i32 11, <8 x double> %u, i8 5, i32 4)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x double> %r11, ptr %o10, align 1
  %r12 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %rx, i32 11, <8 x double> zeroinitializer, i8 6, i32 4)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x double> %r12, ptr %o11, align 1
  %r13 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %x, i32 11, <8 x double> %u, i8 -1, i32 8)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <8 x double> %r13, ptr %o12, align 1
  %r14 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %rx, i32 11, <8 x double> zeroinitializer, i8 %mi, i32 8)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <8 x double> %r14, ptr %o13, align 1
  %r15 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %x, i32 11, <8 x double> %u, i8 -1, i32 12)
  %o14 = getelementptr i8, ptr %out, i64 896
  store <8 x double> %r15, ptr %o14, align 1
  %r16 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %rx, i32 11, <8 x double> zeroinitializer, i8 %mi, i32 12)
  %o15 = getelementptr i8, ptr %out, i64 960
  store <8 x double> %r16, ptr %o15, align 1
  %r17 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %rx, i32 11, <8 x double> %u, i8 %mi, i32 8)
  %o16 = getelementptr i8, ptr %out, i64 1024
  store <8 x double> %r17, ptr %o16, align 1
  ret void
}

define void @t_mask_getmant_pd_512_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x double>, ptr %z0.p, align 1
  %r0 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %z0, i32 11, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x double>, ptr %z1.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %z1, i32 11, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x double>, ptr %z2.p, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %z2, i32 11, <8 x double> %u, i8 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_reduce_pd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <2 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <2 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %x, i32 0, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r1, ptr %o0, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %rx, i32 0, <2 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r2, ptr %o1, align 1
  %r3 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %x, i32 9, <2 x double> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r3, ptr %o2, align 1
  %r4 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %rx, i32 9, <2 x double> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <2 x double> %r4, ptr %o3, align 1
  %r5 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %x, i32 20, <2 x double> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <2 x double> %r5, ptr %o4, align 1
  %r6 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %rx, i32 20, <2 x double> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <2 x double> %r6, ptr %o5, align 1
  %r7 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %x, i32 59, <2 x double> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <2 x double> %r7, ptr %o6, align 1
  %r8 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %rx, i32 59, <2 x double> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <2 x double> %r8, ptr %o7, align 1
  %r9 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %x, i32 59, <2 x double> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <2 x double> %r9, ptr %o8, align 1
  %r10 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %x, i32 59, <2 x double> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <2 x double> %r10, ptr %o9, align 1
  %r11 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %rx, i32 59, <2 x double> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <2 x double> %r11, ptr %o10, align 1
  %r12 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %rx, i32 59, <2 x double> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <2 x double> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_reduce_pd_128_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <2 x double>, ptr %z0.p, align 1
  %r0 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %z0, i32 59, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <2 x double>, ptr %z1.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %z1, i32 59, <2 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <2 x double>, ptr %z2.p, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double> %z2, i32 59, <2 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_reduce_pd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %x, i32 0, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r1, ptr %o0, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %rx, i32 0, <4 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r2, ptr %o1, align 1
  %r3 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %x, i32 9, <4 x double> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r3, ptr %o2, align 1
  %r4 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %rx, i32 9, <4 x double> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x double> %r4, ptr %o3, align 1
  %r5 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %x, i32 20, <4 x double> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x double> %r5, ptr %o4, align 1
  %r6 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %rx, i32 20, <4 x double> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x double> %r6, ptr %o5, align 1
  %r7 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %x, i32 59, <4 x double> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x double> %r7, ptr %o6, align 1
  %r8 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %rx, i32 59, <4 x double> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x double> %r8, ptr %o7, align 1
  %r9 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %x, i32 59, <4 x double> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <4 x double> %r9, ptr %o8, align 1
  %r10 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %x, i32 59, <4 x double> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <4 x double> %r10, ptr %o9, align 1
  %r11 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %rx, i32 59, <4 x double> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <4 x double> %r11, ptr %o10, align 1
  %r12 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %rx, i32 59, <4 x double> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <4 x double> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_reduce_pd_256_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x double>, ptr %z0.p, align 1
  %r0 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %z0, i32 59, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x double>, ptr %z1.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %z1, i32 59, <4 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x double>, ptr %z2.p, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double> %z2, i32 59, <4 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_reduce_pd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %x, i32 0, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r1, ptr %o0, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %rx, i32 0, <8 x double> poison, i8 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r2, ptr %o1, align 1
  %r3 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %x, i32 9, <8 x double> poison, i8 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r3, ptr %o2, align 1
  %r4 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %rx, i32 9, <8 x double> poison, i8 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x double> %r4, ptr %o3, align 1
  %r5 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %x, i32 20, <8 x double> poison, i8 -1, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x double> %r5, ptr %o4, align 1
  %r6 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %rx, i32 20, <8 x double> poison, i8 -1, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x double> %r6, ptr %o5, align 1
  %r7 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %x, i32 59, <8 x double> poison, i8 -1, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x double> %r7, ptr %o6, align 1
  %r8 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %rx, i32 59, <8 x double> poison, i8 -1, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x double> %r8, ptr %o7, align 1
  %r9 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %x, i32 59, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x double> %r9, ptr %o8, align 1
  %r10 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %x, i32 59, <8 x double> %u, i8 %mi, i32 4)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x double> %r10, ptr %o9, align 1
  %r11 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %rx, i32 59, <8 x double> %u, i8 5, i32 4)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x double> %r11, ptr %o10, align 1
  %r12 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %rx, i32 59, <8 x double> zeroinitializer, i8 6, i32 4)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x double> %r12, ptr %o11, align 1
  %r13 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %x, i32 59, <8 x double> %u, i8 -1, i32 8)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <8 x double> %r13, ptr %o12, align 1
  %r14 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %rx, i32 59, <8 x double> zeroinitializer, i8 %mi, i32 8)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <8 x double> %r14, ptr %o13, align 1
  %r15 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %x, i32 59, <8 x double> %u, i8 -1, i32 12)
  %o14 = getelementptr i8, ptr %out, i64 896
  store <8 x double> %r15, ptr %o14, align 1
  %r16 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %rx, i32 59, <8 x double> zeroinitializer, i8 %mi, i32 12)
  %o15 = getelementptr i8, ptr %out, i64 960
  store <8 x double> %r16, ptr %o15, align 1
  %r17 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %rx, i32 59, <8 x double> %u, i8 %mi, i32 8)
  %o16 = getelementptr i8, ptr %out, i64 1024
  store <8 x double> %r17, ptr %o16, align 1
  ret void
}

define void @t_mask_reduce_pd_512_mem(ptr %in, ptr %out) #0 {
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x double>, ptr %z0.p, align 1
  %r0 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %z0, i32 59, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x double>, ptr %z1.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %z1, i32 59, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x double>, ptr %z2.p, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double> %z2, i32 59, <8 x double> %u, i8 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_range_pd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <2 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <2 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %x, <2 x double> %y, i32 0, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r1, ptr %o0, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %rx, <2 x double> %ry, i32 0, <2 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r2, ptr %o1, align 1
  %r3 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %x, <2 x double> %y, i32 1, <2 x double> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r3, ptr %o2, align 1
  %r4 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %rx, <2 x double> %ry, i32 1, <2 x double> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <2 x double> %r4, ptr %o3, align 1
  %r5 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %x, <2 x double> %y, i32 5, <2 x double> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <2 x double> %r5, ptr %o4, align 1
  %r6 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %rx, <2 x double> %ry, i32 5, <2 x double> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <2 x double> %r6, ptr %o5, align 1
  %r7 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %x, <2 x double> %y, i32 14, <2 x double> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <2 x double> %r7, ptr %o6, align 1
  %r8 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %rx, <2 x double> %ry, i32 14, <2 x double> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <2 x double> %r8, ptr %o7, align 1
  %r9 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %x, <2 x double> %y, i32 14, <2 x double> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <2 x double> %r9, ptr %o8, align 1
  %r10 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %x, <2 x double> %y, i32 14, <2 x double> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <2 x double> %r10, ptr %o9, align 1
  %r11 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %rx, <2 x double> %ry, i32 14, <2 x double> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <2 x double> %r11, ptr %o10, align 1
  %r12 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %rx, <2 x double> %ry, i32 14, <2 x double> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <2 x double> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_range_pd_128_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <2 x double>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <2 x double>, ptr %z0.p, align 1
  %r0 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %x, <2 x double> %z0, i32 14, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <2 x double>, ptr %z1.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %x, <2 x double> %z1, i32 14, <2 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <2 x double>, ptr %z2.p, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double> %x, <2 x double> %z2, i32 14, <2 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_range_pd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %x, <4 x double> %y, i32 0, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r1, ptr %o0, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %rx, <4 x double> %ry, i32 0, <4 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r2, ptr %o1, align 1
  %r3 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %x, <4 x double> %y, i32 1, <4 x double> poison, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r3, ptr %o2, align 1
  %r4 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %rx, <4 x double> %ry, i32 1, <4 x double> poison, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x double> %r4, ptr %o3, align 1
  %r5 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %x, <4 x double> %y, i32 5, <4 x double> poison, i8 -1)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x double> %r5, ptr %o4, align 1
  %r6 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %rx, <4 x double> %ry, i32 5, <4 x double> poison, i8 -1)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x double> %r6, ptr %o5, align 1
  %r7 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %x, <4 x double> %y, i32 14, <4 x double> poison, i8 -1)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x double> %r7, ptr %o6, align 1
  %r8 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %rx, <4 x double> %ry, i32 14, <4 x double> poison, i8 -1)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x double> %r8, ptr %o7, align 1
  %r9 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %x, <4 x double> %y, i32 14, <4 x double> zeroinitializer, i8 %mi)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <4 x double> %r9, ptr %o8, align 1
  %r10 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %x, <4 x double> %y, i32 14, <4 x double> %u, i8 %mi)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <4 x double> %r10, ptr %o9, align 1
  %r11 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %rx, <4 x double> %ry, i32 14, <4 x double> %u, i8 5)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <4 x double> %r11, ptr %o10, align 1
  %r12 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %rx, <4 x double> %ry, i32 14, <4 x double> zeroinitializer, i8 6)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <4 x double> %r12, ptr %o11, align 1
  ret void
}

define void @t_mask_range_pd_256_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <4 x double>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x double>, ptr %z0.p, align 1
  %r0 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %x, <4 x double> %z0, i32 14, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x double>, ptr %z1.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %x, <4 x double> %z1, i32 14, <4 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x double>, ptr %z2.p, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %x, <4 x double> %z2, i32 14, <4 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_range_pd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %y, i32 0, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r1, ptr %o0, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %rx, <8 x double> %ry, i32 0, <8 x double> poison, i8 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r2, ptr %o1, align 1
  %r3 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %y, i32 1, <8 x double> poison, i8 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r3, ptr %o2, align 1
  %r4 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %rx, <8 x double> %ry, i32 1, <8 x double> poison, i8 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x double> %r4, ptr %o3, align 1
  %r5 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %y, i32 5, <8 x double> poison, i8 -1, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x double> %r5, ptr %o4, align 1
  %r6 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %rx, <8 x double> %ry, i32 5, <8 x double> poison, i8 -1, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x double> %r6, ptr %o5, align 1
  %r7 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %y, i32 14, <8 x double> poison, i8 -1, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x double> %r7, ptr %o6, align 1
  %r8 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %rx, <8 x double> %ry, i32 14, <8 x double> poison, i8 -1, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x double> %r8, ptr %o7, align 1
  %r9 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %y, i32 14, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x double> %r9, ptr %o8, align 1
  %r10 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %y, i32 14, <8 x double> %u, i8 %mi, i32 4)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x double> %r10, ptr %o9, align 1
  %r11 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %rx, <8 x double> %ry, i32 14, <8 x double> %u, i8 5, i32 4)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x double> %r11, ptr %o10, align 1
  %r12 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %rx, <8 x double> %ry, i32 14, <8 x double> zeroinitializer, i8 6, i32 4)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x double> %r12, ptr %o11, align 1
  %r13 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %y, i32 14, <8 x double> %u, i8 -1, i32 8)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <8 x double> %r13, ptr %o12, align 1
  %r14 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %rx, <8 x double> %ry, i32 14, <8 x double> zeroinitializer, i8 %mi, i32 8)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <8 x double> %r14, ptr %o13, align 1
  %r15 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %y, i32 14, <8 x double> %u, i8 -1, i32 12)
  %o14 = getelementptr i8, ptr %out, i64 896
  store <8 x double> %r15, ptr %o14, align 1
  %r16 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %rx, <8 x double> %ry, i32 14, <8 x double> zeroinitializer, i8 %mi, i32 12)
  %o15 = getelementptr i8, ptr %out, i64 960
  store <8 x double> %r16, ptr %o15, align 1
  %r17 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %rx, <8 x double> %ry, i32 14, <8 x double> %u, i8 %mi, i32 8)
  %o16 = getelementptr i8, ptr %out, i64 1024
  store <8 x double> %r17, ptr %o16, align 1
  ret void
}

define void @t_mask_range_pd_512_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <8 x double>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x double>, ptr %z0.p, align 1
  %r0 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %z0, i32 14, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x double>, ptr %z1.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %z1, i32 14, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x double>, ptr %z2.p, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double> %x, <8 x double> %z2, i32 14, <8 x double> %u, i8 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_scalef_pd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <2 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <2 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.scalef.pd.128(<2 x double> %x, <2 x double> %y, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r1, ptr %o0, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.scalef.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r2, ptr %o1, align 1
  %r3 = call <2 x double> @llvm.x86.avx512.mask.scalef.pd.128(<2 x double> %x, <2 x double> %y, <2 x double> zeroinitializer, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r3, ptr %o2, align 1
  %r4 = call <2 x double> @llvm.x86.avx512.mask.scalef.pd.128(<2 x double> %x, <2 x double> %y, <2 x double> %u, i8 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <2 x double> %r4, ptr %o3, align 1
  %r5 = call <2 x double> @llvm.x86.avx512.mask.scalef.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x double> %u, i8 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <2 x double> %r5, ptr %o4, align 1
  %r6 = call <2 x double> @llvm.x86.avx512.mask.scalef.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x double> zeroinitializer, i8 6)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <2 x double> %r6, ptr %o5, align 1
  ret void
}

define void @t_mask_scalef_pd_128_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <2 x double>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <2 x double>, ptr %z0.p, align 1
  %r0 = call <2 x double> @llvm.x86.avx512.mask.scalef.pd.128(<2 x double> %x, <2 x double> %z0, <2 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <2 x double>, ptr %z1.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.scalef.pd.128(<2 x double> %x, <2 x double> %z1, <2 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <2 x double>, ptr %z2.p, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.scalef.pd.128(<2 x double> %x, <2 x double> %z2, <2 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_scalef_pd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.scalef.pd.256(<4 x double> %x, <4 x double> %y, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r1, ptr %o0, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.scalef.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x double> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r2, ptr %o1, align 1
  %r3 = call <4 x double> @llvm.x86.avx512.mask.scalef.pd.256(<4 x double> %x, <4 x double> %y, <4 x double> zeroinitializer, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r3, ptr %o2, align 1
  %r4 = call <4 x double> @llvm.x86.avx512.mask.scalef.pd.256(<4 x double> %x, <4 x double> %y, <4 x double> %u, i8 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x double> %r4, ptr %o3, align 1
  %r5 = call <4 x double> @llvm.x86.avx512.mask.scalef.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x double> %u, i8 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x double> %r5, ptr %o4, align 1
  %r6 = call <4 x double> @llvm.x86.avx512.mask.scalef.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x double> zeroinitializer, i8 6)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x double> %r6, ptr %o5, align 1
  ret void
}

define void @t_mask_scalef_pd_256_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <4 x double>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <4 x double>, ptr %z0.p, align 1
  %r0 = call <4 x double> @llvm.x86.avx512.mask.scalef.pd.256(<4 x double> %x, <4 x double> %z0, <4 x double> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <4 x double>, ptr %z1.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.scalef.pd.256(<4 x double> %x, <4 x double> %z1, <4 x double> zeroinitializer, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <4 x double>, ptr %z2.p, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.scalef.pd.256(<4 x double> %x, <4 x double> %z2, <4 x double> %u, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_scalef_pd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r1, ptr %o0, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x double> poison, i8 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r2, ptr %o1, align 1
  %r3 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r3, ptr %o2, align 1
  %r4 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> %u, i8 %mi, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x double> %r4, ptr %o3, align 1
  %r5 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x double> %u, i8 5, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x double> %r5, ptr %o4, align 1
  %r6 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x double> zeroinitializer, i8 6, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x double> %r6, ptr %o5, align 1
  %r7 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> %u, i8 -1, i32 8)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x double> %r7, ptr %o6, align 1
  %r8 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x double> zeroinitializer, i8 %mi, i32 8)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x double> %r8, ptr %o7, align 1
  %r9 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> %u, i8 -1, i32 9)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x double> %r9, ptr %o8, align 1
  %r10 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x double> zeroinitializer, i8 %mi, i32 9)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x double> %r10, ptr %o9, align 1
  %r11 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> %u, i8 -1, i32 10)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x double> %r11, ptr %o10, align 1
  %r12 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x double> zeroinitializer, i8 %mi, i32 10)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x double> %r12, ptr %o11, align 1
  %r13 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> %u, i8 -1, i32 11)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <8 x double> %r13, ptr %o12, align 1
  %r14 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x double> zeroinitializer, i8 %mi, i32 11)
  %o13 = getelementptr i8, ptr %out, i64 832
  store <8 x double> %r14, ptr %o13, align 1
  %r15 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x double> %u, i8 %mi, i32 11)
  %o14 = getelementptr i8, ptr %out, i64 896
  store <8 x double> %r15, ptr %o14, align 1
  ret void
}

define void @t_mask_scalef_pd_512_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <8 x double>, ptr %x.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 1024
  %z0 = load <8 x double>, ptr %z0.p, align 1
  %r0 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %x, <8 x double> %z0, <8 x double> poison, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 1024
  %z1 = load <8 x double>, ptr %z1.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %x, <8 x double> %z1, <8 x double> zeroinitializer, i8 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 1024
  %z2 = load <8 x double>, ptr %z2.p, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double> %x, <8 x double> %z2, <8 x double> %u, i8 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_fixupimm_pd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <2 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <2 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <2 x i64>, ptr %tb.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %tb, i32 0, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r1, ptr %o0, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x i64> %tb, i32 0, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r2, ptr %o1, align 1
  %r3 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %tb, i32 55, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r3, ptr %o2, align 1
  %r4 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x i64> %tb, i32 55, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <2 x double> %r4, ptr %o3, align 1
  %r5 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %tb, i32 55, i8 %mi)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <2 x double> %r5, ptr %o4, align 1
  %r6 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %tb, i32 55, i8 %mi)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <2 x double> %r6, ptr %o5, align 1
  %r7 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x i64> %tb, i32 55, i8 5)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <2 x double> %r7, ptr %o6, align 1
  %r8 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x i64> %tb, i32 55, i8 6)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <2 x double> %r8, ptr %o7, align 1
  ret void
}

define void @t_mask_fixupimm_pd_128_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <2 x double>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <2 x i64>, ptr %z0.p, align 1
  %r0 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %z0, i32 55, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <2 x i64>, ptr %z1.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %z1, i32 55, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <2 x i64>, ptr %z2.p, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %z2, i32 55, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_maskz_fixupimm_pd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <2 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <2 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <2 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <2 x i64>, ptr %tb.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %tb, i32 0, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r1, ptr %o0, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x i64> %tb, i32 0, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r2, ptr %o1, align 1
  %r3 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %tb, i32 55, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r3, ptr %o2, align 1
  %r4 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x i64> %tb, i32 55, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <2 x double> %r4, ptr %o3, align 1
  %r5 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %tb, i32 55, i8 %mi)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <2 x double> %r5, ptr %o4, align 1
  %r6 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %tb, i32 55, i8 %mi)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <2 x double> %r6, ptr %o5, align 1
  %r7 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x i64> %tb, i32 55, i8 5)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <2 x double> %r7, ptr %o6, align 1
  %r8 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %rx, <2 x double> %ry, <2 x i64> %tb, i32 55, i8 6)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <2 x double> %r8, ptr %o7, align 1
  ret void
}

define void @t_maskz_fixupimm_pd_128_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <2 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <2 x double>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <2 x i64>, ptr %z0.p, align 1
  %r0 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %z0, i32 55, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <2 x i64>, ptr %z1.p, align 1
  %r1 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %z1, i32 55, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <2 x i64>, ptr %z2.p, align 1
  %r2 = call <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double> %x, <2 x double> %y, <2 x i64> %z2, i32 55, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_fixupimm_pd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <4 x i64>, ptr %tb.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %tb, i32 0, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r1, ptr %o0, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x i64> %tb, i32 0, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r2, ptr %o1, align 1
  %r3 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %tb, i32 55, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r3, ptr %o2, align 1
  %r4 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x i64> %tb, i32 55, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x double> %r4, ptr %o3, align 1
  %r5 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %tb, i32 55, i8 %mi)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x double> %r5, ptr %o4, align 1
  %r6 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %tb, i32 55, i8 %mi)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x double> %r6, ptr %o5, align 1
  %r7 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x i64> %tb, i32 55, i8 5)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x double> %r7, ptr %o6, align 1
  %r8 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x i64> %tb, i32 55, i8 6)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x double> %r8, ptr %o7, align 1
  ret void
}

define void @t_mask_fixupimm_pd_256_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <4 x double>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <4 x i64>, ptr %z0.p, align 1
  %r0 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %z0, i32 55, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <4 x i64>, ptr %z1.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %z1, i32 55, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <4 x i64>, ptr %z2.p, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %z2, i32 55, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_maskz_fixupimm_pd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <4 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <4 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <4 x i64>, ptr %tb.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %tb, i32 0, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r1, ptr %o0, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x i64> %tb, i32 0, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r2, ptr %o1, align 1
  %r3 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %tb, i32 55, i8 -1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r3, ptr %o2, align 1
  %r4 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x i64> %tb, i32 55, i8 -1)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x double> %r4, ptr %o3, align 1
  %r5 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %tb, i32 55, i8 %mi)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x double> %r5, ptr %o4, align 1
  %r6 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %tb, i32 55, i8 %mi)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x double> %r6, ptr %o5, align 1
  %r7 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x i64> %tb, i32 55, i8 5)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x double> %r7, ptr %o6, align 1
  %r8 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %rx, <4 x double> %ry, <4 x i64> %tb, i32 55, i8 6)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x double> %r8, ptr %o7, align 1
  ret void
}

define void @t_maskz_fixupimm_pd_256_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <4 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <4 x double>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <4 x i64>, ptr %z0.p, align 1
  %r0 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %z0, i32 55, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <4 x i64>, ptr %z1.p, align 1
  %r1 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %z1, i32 55, i8 %mi)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <4 x i64>, ptr %z2.p, align 1
  %r2 = call <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double> %x, <4 x double> %y, <4 x i64> %z2, i32 55, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_mask_fixupimm_pd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <8 x i64>, ptr %tb.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 0, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r1, ptr %o0, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 0, i8 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r2, ptr %o1, align 1
  %r3 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 55, i8 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r3, ptr %o2, align 1
  %r4 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x double> %r4, ptr %o3, align 1
  %r5 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 55, i8 %mi, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x double> %r5, ptr %o4, align 1
  %r6 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 55, i8 %mi, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x double> %r6, ptr %o5, align 1
  %r7 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 5, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x double> %r7, ptr %o6, align 1
  %r8 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 6, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x double> %r8, ptr %o7, align 1
  %r9 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 55, i8 -1, i32 8)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x double> %r9, ptr %o8, align 1
  %r10 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 %mi, i32 8)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x double> %r10, ptr %o9, align 1
  %r11 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 55, i8 -1, i32 12)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x double> %r11, ptr %o10, align 1
  %r12 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 %mi, i32 12)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x double> %r12, ptr %o11, align 1
  %r13 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 %mi, i32 8)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <8 x double> %r13, ptr %o12, align 1
  ret void
}

define void @t_mask_fixupimm_pd_512_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <8 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <8 x double>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <8 x i64>, ptr %z0.p, align 1
  %r0 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %z0, i32 55, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <8 x i64>, ptr %z1.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %z1, i32 55, i8 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <8 x i64>, ptr %z2.p, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %z2, i32 55, i8 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_maskz_fixupimm_pd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1088
  %y = load <8 x double>, ptr %y.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x double>, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 64
  %ry = load <8 x double>, ptr %ry.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %tb.p = getelementptr i8, ptr %in, i64 128
  %tb = load <8 x i64>, ptr %tb.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 0, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r1, ptr %o0, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 0, i8 -1, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r2, ptr %o1, align 1
  %r3 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 55, i8 -1, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r3, ptr %o2, align 1
  %r4 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 -1, i32 4)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x double> %r4, ptr %o3, align 1
  %r5 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 55, i8 %mi, i32 4)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x double> %r5, ptr %o4, align 1
  %r6 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 55, i8 %mi, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x double> %r6, ptr %o5, align 1
  %r7 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 5, i32 4)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x double> %r7, ptr %o6, align 1
  %r8 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 6, i32 4)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <8 x double> %r8, ptr %o7, align 1
  %r9 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 55, i8 -1, i32 8)
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x double> %r9, ptr %o8, align 1
  %r10 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 %mi, i32 8)
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x double> %r10, ptr %o9, align 1
  %r11 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %tb, i32 55, i8 -1, i32 12)
  %o10 = getelementptr i8, ptr %out, i64 640
  store <8 x double> %r11, ptr %o10, align 1
  %r12 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 %mi, i32 12)
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x double> %r12, ptr %o11, align 1
  %r13 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %rx, <8 x double> %ry, <8 x i64> %tb, i32 55, i8 %mi, i32 8)
  %o12 = getelementptr i8, ptr %out, i64 768
  store <8 x double> %r13, ptr %o12, align 1
  ret void
}

define void @t_maskz_fixupimm_pd_512_mem(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1088
  %x = load <8 x double>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 1024
  %y = load <8 x double>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %z0.p = getelementptr i8, ptr %in, i64 320
  %z0 = load <8 x i64>, ptr %z0.p, align 1
  %r0 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %z0, i32 55, i8 -1, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r0, ptr %o0, align 1
  %z1.p = getelementptr i8, ptr %in, i64 320
  %z1 = load <8 x i64>, ptr %z1.p, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %z1, i32 55, i8 %mi, i32 4)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r1, ptr %o1, align 1
  %z2.p = getelementptr i8, ptr %in, i64 320
  %z2 = load <8 x i64>, ptr %z2.p, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double> %x, <8 x double> %y, <8 x i64> %z2, i32 55, i8 %mi, i32 4)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r2, ptr %o2, align 1
  ret void
}

define void @t_fpclass_pd_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <2 x double>, ptr %x.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <2 x double>, ptr %rx.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x double>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <2 x double>, ptr %u.p, align 1
  %c0 = call <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double> %x, i32 1)
  %i0.w = shufflevector <2 x i1> %c0, <2 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2>
  %i0 = bitcast <8 x i1> %i0.w to i8
  %o0 = getelementptr i8, ptr %out, i64 0
  store i8 %i0, ptr %o0, align 1
  %c1 = call <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double> %x, i32 6)
  %i1.w = shufflevector <2 x i1> %c1, <2 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2>
  %i1 = bitcast <8 x i1> %i1.w to i8
  %o1 = getelementptr i8, ptr %out, i64 64
  store i8 %i1, ptr %o1, align 1
  %c2 = call <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double> %x, i32 24)
  %i2.w = shufflevector <2 x i1> %c2, <2 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2>
  %i2 = bitcast <8 x i1> %i2.w to i8
  %o2 = getelementptr i8, ptr %out, i64 128
  store i8 %i2, ptr %o2, align 1
  %c3 = call <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double> %x, i32 32)
  %i3.w = shufflevector <2 x i1> %c3, <2 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2>
  %i3 = bitcast <8 x i1> %i3.w to i8
  %o3 = getelementptr i8, ptr %out, i64 192
  store i8 %i3, ptr %o3, align 1
  %c4 = call <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double> %x, i32 64)
  %i4.w = shufflevector <2 x i1> %c4, <2 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2>
  %i4 = bitcast <8 x i1> %i4.w to i8
  %o4 = getelementptr i8, ptr %out, i64 256
  store i8 %i4, ptr %o4, align 1
  %c5 = call <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double> %x, i32 129)
  %i5.w = shufflevector <2 x i1> %c5, <2 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2>
  %i5 = bitcast <8 x i1> %i5.w to i8
  %o5 = getelementptr i8, ptr %out, i64 320
  store i8 %i5, ptr %o5, align 1
  %c6 = call <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double> %rx, i32 255)
  %i6.w = shufflevector <2 x i1> %c6, <2 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2>
  %i6 = bitcast <8 x i1> %i6.w to i8
  %o6 = getelementptr i8, ptr %out, i64 384
  store i8 %i6, ptr %o6, align 1
  %c7 = call <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double> %rx, i32 0)
  %i7.w = shufflevector <2 x i1> %c7, <2 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2>
  %i7 = bitcast <8 x i1> %i7.w to i8
  %o7 = getelementptr i8, ptr %out, i64 448
  store i8 %i7, ptr %o7, align 1
  %q = call <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double> %x, i32 153)
  %sel = select <2 x i1> %q, <2 x double> %y, <2 x double> %u
  %o8 = getelementptr i8, ptr %out, i64 512
  store <2 x double> %sel, ptr %o8, align 1
  %lm.p = getelementptr i8, ptr %in, i64 1088
  %lm = load <2 x double>, ptr %lm.p, align 1
  %qm = call <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double> %lm, i32 7)
  %an = and <2 x i1> %qm, %c1
  %an.x = sext <2 x i1> %an to <2 x i64>
  %o9 = getelementptr i8, ptr %out, i64 576
  store <2 x i64> %an.x, ptr %o9, align 1
  %any.w = shufflevector <2 x i1> %c2, <2 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 2, i32 2, i32 2, i32 2, i32 2>
  %any = bitcast <8 x i1> %any.w to i8
  %z = icmp eq i8 %any, 0
  %zz = zext i1 %z to i32
  %o10 = getelementptr i8, ptr %out, i64 640
  store i32 %zz, ptr %o10, align 1
  %nt = xor <2 x i1> %c3, splat (i1 true)
  %sel2 = select <2 x i1> %nt, <2 x double> %x, <2 x double> zeroinitializer
  %o11 = getelementptr i8, ptr %out, i64 704
  store <2 x double> %sel2, ptr %o11, align 1
  ret void
}

define void @t_fpclass_pd_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x double>, ptr %x.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x double>, ptr %rx.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x double>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <4 x double>, ptr %u.p, align 1
  %c0 = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %x, i32 1)
  %i0.w = shufflevector <4 x i1> %c0, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i0 = bitcast <8 x i1> %i0.w to i8
  %o0 = getelementptr i8, ptr %out, i64 0
  store i8 %i0, ptr %o0, align 1
  %c1 = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %x, i32 6)
  %i1.w = shufflevector <4 x i1> %c1, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i1 = bitcast <8 x i1> %i1.w to i8
  %o1 = getelementptr i8, ptr %out, i64 64
  store i8 %i1, ptr %o1, align 1
  %c2 = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %x, i32 24)
  %i2.w = shufflevector <4 x i1> %c2, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i2 = bitcast <8 x i1> %i2.w to i8
  %o2 = getelementptr i8, ptr %out, i64 128
  store i8 %i2, ptr %o2, align 1
  %c3 = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %x, i32 32)
  %i3.w = shufflevector <4 x i1> %c3, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i3 = bitcast <8 x i1> %i3.w to i8
  %o3 = getelementptr i8, ptr %out, i64 192
  store i8 %i3, ptr %o3, align 1
  %c4 = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %x, i32 64)
  %i4.w = shufflevector <4 x i1> %c4, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i4 = bitcast <8 x i1> %i4.w to i8
  %o4 = getelementptr i8, ptr %out, i64 256
  store i8 %i4, ptr %o4, align 1
  %c5 = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %x, i32 129)
  %i5.w = shufflevector <4 x i1> %c5, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i5 = bitcast <8 x i1> %i5.w to i8
  %o5 = getelementptr i8, ptr %out, i64 320
  store i8 %i5, ptr %o5, align 1
  %c6 = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %rx, i32 255)
  %i6.w = shufflevector <4 x i1> %c6, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i6 = bitcast <8 x i1> %i6.w to i8
  %o6 = getelementptr i8, ptr %out, i64 384
  store i8 %i6, ptr %o6, align 1
  %c7 = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %rx, i32 0)
  %i7.w = shufflevector <4 x i1> %c7, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %i7 = bitcast <8 x i1> %i7.w to i8
  %o7 = getelementptr i8, ptr %out, i64 448
  store i8 %i7, ptr %o7, align 1
  %q = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %x, i32 153)
  %sel = select <4 x i1> %q, <4 x double> %y, <4 x double> %u
  %o8 = getelementptr i8, ptr %out, i64 512
  store <4 x double> %sel, ptr %o8, align 1
  %lm.p = getelementptr i8, ptr %in, i64 1088
  %lm = load <4 x double>, ptr %lm.p, align 1
  %qm = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %lm, i32 7)
  %an = and <4 x i1> %qm, %c1
  %an.x = sext <4 x i1> %an to <4 x i64>
  %o9 = getelementptr i8, ptr %out, i64 576
  store <4 x i64> %an.x, ptr %o9, align 1
  %any.w = shufflevector <4 x i1> %c2, <4 x i1> zeroinitializer, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 4, i32 4, i32 4>
  %any = bitcast <8 x i1> %any.w to i8
  %z = icmp eq i8 %any, 0
  %zz = zext i1 %z to i32
  %o10 = getelementptr i8, ptr %out, i64 640
  store i32 %zz, ptr %o10, align 1
  %nt = xor <4 x i1> %c3, splat (i1 true)
  %sel2 = select <4 x i1> %nt, <4 x double> %x, <4 x double> zeroinitializer
  %o11 = getelementptr i8, ptr %out, i64 704
  store <4 x double> %sel2, ptr %o11, align 1
  ret void
}

define void @t_fpclass_pd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x double>, ptr %x.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x double>, ptr %rx.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x double>, ptr %y.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 256
  %u = load <8 x double>, ptr %u.p, align 1
  %c0 = call <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double> %x, i32 1)
  %i0 = bitcast <8 x i1> %c0 to i8
  %o0 = getelementptr i8, ptr %out, i64 0
  store i8 %i0, ptr %o0, align 1
  %c1 = call <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double> %x, i32 6)
  %i1 = bitcast <8 x i1> %c1 to i8
  %o1 = getelementptr i8, ptr %out, i64 64
  store i8 %i1, ptr %o1, align 1
  %c2 = call <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double> %x, i32 24)
  %i2 = bitcast <8 x i1> %c2 to i8
  %o2 = getelementptr i8, ptr %out, i64 128
  store i8 %i2, ptr %o2, align 1
  %c3 = call <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double> %x, i32 32)
  %i3 = bitcast <8 x i1> %c3 to i8
  %o3 = getelementptr i8, ptr %out, i64 192
  store i8 %i3, ptr %o3, align 1
  %c4 = call <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double> %x, i32 64)
  %i4 = bitcast <8 x i1> %c4 to i8
  %o4 = getelementptr i8, ptr %out, i64 256
  store i8 %i4, ptr %o4, align 1
  %c5 = call <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double> %x, i32 129)
  %i5 = bitcast <8 x i1> %c5 to i8
  %o5 = getelementptr i8, ptr %out, i64 320
  store i8 %i5, ptr %o5, align 1
  %c6 = call <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double> %rx, i32 255)
  %i6 = bitcast <8 x i1> %c6 to i8
  %o6 = getelementptr i8, ptr %out, i64 384
  store i8 %i6, ptr %o6, align 1
  %c7 = call <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double> %rx, i32 0)
  %i7 = bitcast <8 x i1> %c7 to i8
  %o7 = getelementptr i8, ptr %out, i64 448
  store i8 %i7, ptr %o7, align 1
  %q = call <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double> %x, i32 153)
  %sel = select <8 x i1> %q, <8 x double> %y, <8 x double> %u
  %o8 = getelementptr i8, ptr %out, i64 512
  store <8 x double> %sel, ptr %o8, align 1
  %lm.p = getelementptr i8, ptr %in, i64 1088
  %lm = load <8 x double>, ptr %lm.p, align 1
  %qm = call <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double> %lm, i32 7)
  %an = and <8 x i1> %qm, %c1
  %an.x = sext <8 x i1> %an to <8 x i64>
  %o9 = getelementptr i8, ptr %out, i64 576
  store <8 x i64> %an.x, ptr %o9, align 1
  %any = bitcast <8 x i1> %c2 to i8
  %z = icmp eq i8 %any, 0
  %zz = zext i1 %z to i32
  %o10 = getelementptr i8, ptr %out, i64 640
  store i32 %zz, ptr %o10, align 1
  %nt = xor <8 x i1> %c3, splat (i1 true)
  %sel2 = select <8 x i1> %nt, <8 x double> %x, <8 x double> zeroinitializer
  %o11 = getelementptr i8, ptr %out, i64 704
  store <8 x double> %sel2, ptr %o11, align 1
  ret void
}

define void @t_vfmaddsub_pd_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x double>, ptr %x.p, align 1
  %y.i.p = getelementptr i8, ptr %in, i64 0
  %y.i = load <8 x i64>, ptr %y.i.p, align 1
  %y.s = ashr <8 x i64> %y.i, splat (i64 52)
  %y.f = sitofp <8 x i64> %y.s to <8 x double>
  %y = fdiv <8 x double> %y.f, splat (double 7.0)
  %z.i.p = getelementptr i8, ptr %in, i64 64
  %z.i = load <8 x i64>, ptr %z.i.p, align 1
  %z.s = ashr <8 x i64> %z.i, splat (i64 52)
  %z.f = sitofp <8 x i64> %z.s to <8 x double>
  %z = fdiv <8 x double> %z.f, splat (double 7.0)
  %r0 = call <8 x double> @llvm.x86.avx512.vfmaddsub.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> %z, i32 4)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r0, ptr %o0, align 1
  %r1 = call <8 x double> @llvm.x86.avx512.vfmaddsub.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> %z, i32 8)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x double> %r1, ptr %o1, align 1
  %r2 = call <8 x double> @llvm.x86.avx512.vfmaddsub.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> %z, i32 9)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x double> %r2, ptr %o2, align 1
  %r3 = call <8 x double> @llvm.x86.avx512.vfmaddsub.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> %z, i32 10)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x double> %r3, ptr %o3, align 1
  %r4 = call <8 x double> @llvm.x86.avx512.vfmaddsub.pd.512(<8 x double> %x, <8 x double> %y, <8 x double> %z, i32 11)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x double> %r4, ptr %o4, align 1
  %zm.p = getelementptr i8, ptr %in, i64 1088
  %zm = load <8 x double>, ptr %zm.p, align 1
  %rm = call <8 x double> @llvm.x86.avx512.vfmaddsub.pd.512(<8 x double> %y, <8 x double> %z, <8 x double> %zm, i32 4)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x double> %rm, ptr %o5, align 1
  ret void
}

define void @t_vcvtps2ph_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <4 x float>, ptr %x.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <4 x float>, ptr %rx.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 64
  %u = load <8 x i16>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r0 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.128(<4 x float> %x, i32 0, <8 x i16> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %r0, ptr %o0, align 1
  %r1 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.128(<4 x float> %rx, i32 4, <8 x i16> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %r1, ptr %o1, align 1
  %r2 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.128(<4 x float> %x, i32 11, <8 x i16> zeroinitializer, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %r2, ptr %o2, align 1
  %r3 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.128(<4 x float> %x, i32 2, <8 x i16> %u, i8 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x i16> %r3, ptr %o3, align 1
  %r4 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.128(<4 x float> %rx, i32 8, <8 x i16> %u, i8 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x i16> %r4, ptr %o4, align 1
  %r5 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.128(<4 x float> %rx, i32 3, <8 x i16> %u, i8 15)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x i16> %r5, ptr %o5, align 1
  ret void
}

define void @t_psllv_w_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %cnt = and <8 x i16> %y, splat (i16 31)
  %a = call <8 x i16> @llvm.x86.avx512.psllv.w.128(<8 x i16> %x, <8 x i16> %cnt)
  %b = call <8 x i16> @llvm.x86.avx512.psllv.w.128(<8 x i16> %x, <8 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <8 x i16>, ptr %c.p, align 1
  %d = call <8 x i16> @llvm.x86.avx512.psllv.w.128(<8 x i16> %x, <8 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_psrlv_w_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %cnt = and <8 x i16> %y, splat (i16 31)
  %a = call <8 x i16> @llvm.x86.avx512.psrlv.w.128(<8 x i16> %x, <8 x i16> %cnt)
  %b = call <8 x i16> @llvm.x86.avx512.psrlv.w.128(<8 x i16> %x, <8 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <8 x i16>, ptr %c.p, align 1
  %d = call <8 x i16> @llvm.x86.avx512.psrlv.w.128(<8 x i16> %x, <8 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_psrav_w_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i16>, ptr %y.p, align 1
  %cnt = and <8 x i16> %y, splat (i16 31)
  %a = call <8 x i16> @llvm.x86.avx512.psrav.w.128(<8 x i16> %x, <8 x i16> %cnt)
  %b = call <8 x i16> @llvm.x86.avx512.psrav.w.128(<8 x i16> %x, <8 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <8 x i16>, ptr %c.p, align 1
  %d = call <8 x i16> @llvm.x86.avx512.psrav.w.128(<8 x i16> %x, <8 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_psrav_q_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x i64>, ptr %y.p, align 1
  %cnt = and <2 x i64> %y, splat (i64 127)
  %a = call <2 x i64> @llvm.x86.avx512.psrav.q.128(<2 x i64> %x, <2 x i64> %cnt)
  %b = call <2 x i64> @llvm.x86.avx512.psrav.q.128(<2 x i64> %x, <2 x i64> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x i64> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x i64> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <2 x i64>, ptr %c.p, align 1
  %d = call <2 x i64> @llvm.x86.avx512.psrav.q.128(<2 x i64> %x, <2 x i64> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x i64> %d, ptr %o2, align 1
  ret void
}

define void @t_dbpsadbw_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i8>, ptr %y.p, align 1
  %r0 = call <8 x i16> @llvm.x86.avx512.dbpsadbw.128(<16 x i8> %x, <16 x i8> %y, i32 0)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %r0, ptr %o0, align 1
  %r1 = call <8 x i16> @llvm.x86.avx512.dbpsadbw.128(<16 x i8> %x, <16 x i8> %y, i32 1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %r1, ptr %o1, align 1
  %r2 = call <8 x i16> @llvm.x86.avx512.dbpsadbw.128(<16 x i8> %x, <16 x i8> %y, i32 85)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %r2, ptr %o2, align 1
  %r3 = call <8 x i16> @llvm.x86.avx512.dbpsadbw.128(<16 x i8> %x, <16 x i8> %y, i32 170)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x i16> %r3, ptr %o3, align 1
  %r4 = call <8 x i16> @llvm.x86.avx512.dbpsadbw.128(<16 x i8> %x, <16 x i8> %y, i32 228)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x i16> %r4, ptr %o4, align 1
  %r5 = call <8 x i16> @llvm.x86.avx512.dbpsadbw.128(<16 x i8> %x, <16 x i8> %y, i32 255)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x i16> %r5, ptr %o5, align 1
  %z.p = getelementptr i8, ptr %in, i64 128
  %z = load <16 x i8>, ptr %z.p, align 1
  %rm = call <8 x i16> @llvm.x86.avx512.dbpsadbw.128(<16 x i8> %x, <16 x i8> %z, i32 27)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <8 x i16> %rm, ptr %o6, align 1
  ret void
}

define void @t_psra_q_128(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <2 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x i64>, ptr %y.p, align 1
  %n.p = getelementptr i8, ptr %in, i64 64
  %n = load i32, ptr %n.p, align 1
  %c = and <2 x i64> %y, splat (i64 127)
  %k = and i32 %n, 127
  %r0 = call <2 x i64> @llvm.x86.avx512.psra.q.128(<2 x i64> %x, <2 x i64> %c)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x i64> %r0, ptr %o0, align 1
  %r1 = call <2 x i64> @llvm.x86.avx512.psra.q.128(<2 x i64> %x, <2 x i64> %y)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <2 x i64> %r1, ptr %o1, align 1
  %r2 = call <2 x i64> @llvm.x86.avx512.psrai.q.128(<2 x i64> %x, i32 1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <2 x i64> %r2, ptr %o2, align 1
  %r3 = call <2 x i64> @llvm.x86.avx512.psrai.q.128(<2 x i64> %x, i32 63)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <2 x i64> %r3, ptr %o3, align 1
  %r4 = call <2 x i64> @llvm.x86.avx512.psrai.q.128(<2 x i64> %x, i32 64)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <2 x i64> %r4, ptr %o4, align 1
  %r5 = call <2 x i64> @llvm.x86.avx512.psrai.q.128(<2 x i64> %x, i32 300)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <2 x i64> %r5, ptr %o5, align 1
  %r6 = call <2 x i64> @llvm.x86.avx512.psrai.q.128(<2 x i64> %x, i32 %k)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <2 x i64> %r6, ptr %o6, align 1
  %cm.p = getelementptr i8, ptr %in, i64 1024
  %cm = load <2 x i64>, ptr %cm.p, align 1
  %rm = call <2 x i64> @llvm.x86.avx512.psra.q.128(<2 x i64> %x, <2 x i64> %cm)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <2 x i64> %rm, ptr %o7, align 1
  ret void
}

define void @t_vcvtps2ph_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <8 x float>, ptr %x.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <8 x float>, ptr %rx.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 64
  %u = load <8 x i16>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i8, ptr %mi.p, align 1
  %r0 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.256(<8 x float> %x, i32 0, <8 x i16> poison, i8 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %r0, ptr %o0, align 1
  %r1 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.256(<8 x float> %rx, i32 4, <8 x i16> poison, i8 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x i16> %r1, ptr %o1, align 1
  %r2 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.256(<8 x float> %x, i32 11, <8 x i16> zeroinitializer, i8 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x i16> %r2, ptr %o2, align 1
  %r3 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.256(<8 x float> %x, i32 2, <8 x i16> %u, i8 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <8 x i16> %r3, ptr %o3, align 1
  %r4 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.256(<8 x float> %rx, i32 8, <8 x i16> %u, i8 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <8 x i16> %r4, ptr %o4, align 1
  %r5 = call <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.256(<8 x float> %rx, i32 3, <8 x i16> %u, i8 15)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <8 x i16> %r5, ptr %o5, align 1
  ret void
}

define void @t_psllv_w_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i16>, ptr %y.p, align 1
  %cnt = and <16 x i16> %y, splat (i16 31)
  %a = call <16 x i16> @llvm.x86.avx512.psllv.w.256(<16 x i16> %x, <16 x i16> %cnt)
  %b = call <16 x i16> @llvm.x86.avx512.psllv.w.256(<16 x i16> %x, <16 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <16 x i16>, ptr %c.p, align 1
  %d = call <16 x i16> @llvm.x86.avx512.psllv.w.256(<16 x i16> %x, <16 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_psrlv_w_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i16>, ptr %y.p, align 1
  %cnt = and <16 x i16> %y, splat (i16 31)
  %a = call <16 x i16> @llvm.x86.avx512.psrlv.w.256(<16 x i16> %x, <16 x i16> %cnt)
  %b = call <16 x i16> @llvm.x86.avx512.psrlv.w.256(<16 x i16> %x, <16 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <16 x i16>, ptr %c.p, align 1
  %d = call <16 x i16> @llvm.x86.avx512.psrlv.w.256(<16 x i16> %x, <16 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_psrav_w_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <16 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <16 x i16>, ptr %y.p, align 1
  %cnt = and <16 x i16> %y, splat (i16 31)
  %a = call <16 x i16> @llvm.x86.avx512.psrav.w.256(<16 x i16> %x, <16 x i16> %cnt)
  %b = call <16 x i16> @llvm.x86.avx512.psrav.w.256(<16 x i16> %x, <16 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <16 x i16>, ptr %c.p, align 1
  %d = call <16 x i16> @llvm.x86.avx512.psrav.w.256(<16 x i16> %x, <16 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_psrav_q_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <4 x i64>, ptr %y.p, align 1
  %cnt = and <4 x i64> %y, splat (i64 127)
  %a = call <4 x i64> @llvm.x86.avx512.psrav.q.256(<4 x i64> %x, <4 x i64> %cnt)
  %b = call <4 x i64> @llvm.x86.avx512.psrav.q.256(<4 x i64> %x, <4 x i64> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x i64> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x i64> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <4 x i64>, ptr %c.p, align 1
  %d = call <4 x i64> @llvm.x86.avx512.psrav.q.256(<4 x i64> %x, <4 x i64> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x i64> %d, ptr %o2, align 1
  ret void
}

define void @t_dbpsadbw_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i8>, ptr %y.p, align 1
  %r0 = call <16 x i16> @llvm.x86.avx512.dbpsadbw.256(<32 x i8> %x, <32 x i8> %y, i32 0)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i16> %r0, ptr %o0, align 1
  %r1 = call <16 x i16> @llvm.x86.avx512.dbpsadbw.256(<32 x i8> %x, <32 x i8> %y, i32 1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %r1, ptr %o1, align 1
  %r2 = call <16 x i16> @llvm.x86.avx512.dbpsadbw.256(<32 x i8> %x, <32 x i8> %y, i32 85)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x i16> %r2, ptr %o2, align 1
  %r3 = call <16 x i16> @llvm.x86.avx512.dbpsadbw.256(<32 x i8> %x, <32 x i8> %y, i32 170)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x i16> %r3, ptr %o3, align 1
  %r4 = call <16 x i16> @llvm.x86.avx512.dbpsadbw.256(<32 x i8> %x, <32 x i8> %y, i32 228)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x i16> %r4, ptr %o4, align 1
  %r5 = call <16 x i16> @llvm.x86.avx512.dbpsadbw.256(<32 x i8> %x, <32 x i8> %y, i32 255)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x i16> %r5, ptr %o5, align 1
  %z.p = getelementptr i8, ptr %in, i64 128
  %z = load <32 x i8>, ptr %z.p, align 1
  %rm = call <16 x i16> @llvm.x86.avx512.dbpsadbw.256(<32 x i8> %x, <32 x i8> %z, i32 27)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <16 x i16> %rm, ptr %o6, align 1
  ret void
}

define void @t_psra_q_256(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <4 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <2 x i64>, ptr %y.p, align 1
  %n.p = getelementptr i8, ptr %in, i64 64
  %n = load i32, ptr %n.p, align 1
  %c = and <2 x i64> %y, splat (i64 127)
  %k = and i32 %n, 127
  %r0 = call <4 x i64> @llvm.x86.avx512.psra.q.256(<4 x i64> %x, <2 x i64> %c)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x i64> %r0, ptr %o0, align 1
  %r1 = call <4 x i64> @llvm.x86.avx512.psra.q.256(<4 x i64> %x, <2 x i64> %y)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <4 x i64> %r1, ptr %o1, align 1
  %r2 = call <4 x i64> @llvm.x86.avx512.psrai.q.256(<4 x i64> %x, i32 1)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <4 x i64> %r2, ptr %o2, align 1
  %r3 = call <4 x i64> @llvm.x86.avx512.psrai.q.256(<4 x i64> %x, i32 63)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <4 x i64> %r3, ptr %o3, align 1
  %r4 = call <4 x i64> @llvm.x86.avx512.psrai.q.256(<4 x i64> %x, i32 64)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <4 x i64> %r4, ptr %o4, align 1
  %r5 = call <4 x i64> @llvm.x86.avx512.psrai.q.256(<4 x i64> %x, i32 300)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <4 x i64> %r5, ptr %o5, align 1
  %r6 = call <4 x i64> @llvm.x86.avx512.psrai.q.256(<4 x i64> %x, i32 %k)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <4 x i64> %r6, ptr %o6, align 1
  %cm.p = getelementptr i8, ptr %in, i64 1024
  %cm = load <2 x i64>, ptr %cm.p, align 1
  %rm = call <4 x i64> @llvm.x86.avx512.psra.q.256(<4 x i64> %x, <2 x i64> %cm)
  %o7 = getelementptr i8, ptr %out, i64 448
  store <4 x i64> %rm, ptr %o7, align 1
  ret void
}

define void @t_vcvtps2ph_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 1024
  %x = load <16 x float>, ptr %x.p, align 1
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load <16 x float>, ptr %rx.p, align 1
  %u.p = getelementptr i8, ptr %in, i64 64
  %u = load <16 x i16>, ptr %u.p, align 1
  %mi.p = getelementptr i8, ptr %in, i64 192
  %mi = load i16, ptr %mi.p, align 1
  %r0 = call <16 x i16> @llvm.x86.avx512.mask.vcvtps2ph.512(<16 x float> %x, i32 0, <16 x i16> poison, i16 -1)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i16> %r0, ptr %o0, align 1
  %r1 = call <16 x i16> @llvm.x86.avx512.mask.vcvtps2ph.512(<16 x float> %rx, i32 4, <16 x i16> poison, i16 -1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %r1, ptr %o1, align 1
  %r2 = call <16 x i16> @llvm.x86.avx512.mask.vcvtps2ph.512(<16 x float> %x, i32 11, <16 x i16> zeroinitializer, i16 %mi)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <16 x i16> %r2, ptr %o2, align 1
  %r3 = call <16 x i16> @llvm.x86.avx512.mask.vcvtps2ph.512(<16 x float> %x, i32 2, <16 x i16> %u, i16 %mi)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <16 x i16> %r3, ptr %o3, align 1
  %r4 = call <16 x i16> @llvm.x86.avx512.mask.vcvtps2ph.512(<16 x float> %rx, i32 8, <16 x i16> %u, i16 5)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <16 x i16> %r4, ptr %o4, align 1
  %r5 = call <16 x i16> @llvm.x86.avx512.mask.vcvtps2ph.512(<16 x float> %rx, i32 3, <16 x i16> %u, i16 15)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <16 x i16> %r5, ptr %o5, align 1
  ret void
}

define void @t_psllv_w_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i16>, ptr %y.p, align 1
  %cnt = and <32 x i16> %y, splat (i16 31)
  %a = call <32 x i16> @llvm.x86.avx512.psllv.w.512(<32 x i16> %x, <32 x i16> %cnt)
  %b = call <32 x i16> @llvm.x86.avx512.psllv.w.512(<32 x i16> %x, <32 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <32 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <32 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <32 x i16>, ptr %c.p, align 1
  %d = call <32 x i16> @llvm.x86.avx512.psllv.w.512(<32 x i16> %x, <32 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <32 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_psrlv_w_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i16>, ptr %y.p, align 1
  %cnt = and <32 x i16> %y, splat (i16 31)
  %a = call <32 x i16> @llvm.x86.avx512.psrlv.w.512(<32 x i16> %x, <32 x i16> %cnt)
  %b = call <32 x i16> @llvm.x86.avx512.psrlv.w.512(<32 x i16> %x, <32 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <32 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <32 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <32 x i16>, ptr %c.p, align 1
  %d = call <32 x i16> @llvm.x86.avx512.psrlv.w.512(<32 x i16> %x, <32 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <32 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_psrav_w_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i16>, ptr %y.p, align 1
  %cnt = and <32 x i16> %y, splat (i16 31)
  %a = call <32 x i16> @llvm.x86.avx512.psrav.w.512(<32 x i16> %x, <32 x i16> %cnt)
  %b = call <32 x i16> @llvm.x86.avx512.psrav.w.512(<32 x i16> %x, <32 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <32 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <32 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <32 x i16>, ptr %c.p, align 1
  %d = call <32 x i16> @llvm.x86.avx512.psrav.w.512(<32 x i16> %x, <32 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <32 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_psrav_q_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <8 x i64>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <8 x i64>, ptr %y.p, align 1
  %cnt = and <8 x i64> %y, splat (i64 127)
  %a = call <8 x i64> @llvm.x86.avx512.psrav.q.512(<8 x i64> %x, <8 x i64> %cnt)
  %b = call <8 x i64> @llvm.x86.avx512.psrav.q.512(<8 x i64> %x, <8 x i64> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i64> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <8 x i64> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <8 x i64>, ptr %c.p, align 1
  %d = call <8 x i64> @llvm.x86.avx512.psrav.q.512(<8 x i64> %x, <8 x i64> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <8 x i64> %d, ptr %o2, align 1
  ret void
}

define void @t_pmulh_w_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i16>, ptr %y.p, align 1
  %cnt = and <32 x i16> %y, splat (i16 31)
  %a = call <32 x i16> @llvm.x86.avx512.pmulh.w.512(<32 x i16> %x, <32 x i16> %cnt)
  %b = call <32 x i16> @llvm.x86.avx512.pmulh.w.512(<32 x i16> %x, <32 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <32 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <32 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <32 x i16>, ptr %c.p, align 1
  %d = call <32 x i16> @llvm.x86.avx512.pmulh.w.512(<32 x i16> %x, <32 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <32 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_pmulhu_w_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <32 x i16>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <32 x i16>, ptr %y.p, align 1
  %cnt = and <32 x i16> %y, splat (i16 31)
  %a = call <32 x i16> @llvm.x86.avx512.pmulhu.w.512(<32 x i16> %x, <32 x i16> %cnt)
  %b = call <32 x i16> @llvm.x86.avx512.pmulhu.w.512(<32 x i16> %x, <32 x i16> %y)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <32 x i16> %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 64
  store <32 x i16> %b, ptr %o1, align 1
  %c.p = getelementptr i8, ptr %in, i64 128
  %c = load <32 x i16>, ptr %c.p, align 1
  %d = call <32 x i16> @llvm.x86.avx512.pmulhu.w.512(<32 x i16> %x, <32 x i16> %c)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <32 x i16> %d, ptr %o2, align 1
  ret void
}

define void @t_dbpsadbw_512(ptr %in, ptr %out) #0 {
  %x.p = getelementptr i8, ptr %in, i64 0
  %x = load <64 x i8>, ptr %x.p, align 1
  %y.p = getelementptr i8, ptr %in, i64 64
  %y = load <64 x i8>, ptr %y.p, align 1
  %r0 = call <32 x i16> @llvm.x86.avx512.dbpsadbw.512(<64 x i8> %x, <64 x i8> %y, i32 0)
  %o0 = getelementptr i8, ptr %out, i64 0
  store <32 x i16> %r0, ptr %o0, align 1
  %r1 = call <32 x i16> @llvm.x86.avx512.dbpsadbw.512(<64 x i8> %x, <64 x i8> %y, i32 1)
  %o1 = getelementptr i8, ptr %out, i64 64
  store <32 x i16> %r1, ptr %o1, align 1
  %r2 = call <32 x i16> @llvm.x86.avx512.dbpsadbw.512(<64 x i8> %x, <64 x i8> %y, i32 85)
  %o2 = getelementptr i8, ptr %out, i64 128
  store <32 x i16> %r2, ptr %o2, align 1
  %r3 = call <32 x i16> @llvm.x86.avx512.dbpsadbw.512(<64 x i8> %x, <64 x i8> %y, i32 170)
  %o3 = getelementptr i8, ptr %out, i64 192
  store <32 x i16> %r3, ptr %o3, align 1
  %r4 = call <32 x i16> @llvm.x86.avx512.dbpsadbw.512(<64 x i8> %x, <64 x i8> %y, i32 228)
  %o4 = getelementptr i8, ptr %out, i64 256
  store <32 x i16> %r4, ptr %o4, align 1
  %r5 = call <32 x i16> @llvm.x86.avx512.dbpsadbw.512(<64 x i8> %x, <64 x i8> %y, i32 255)
  %o5 = getelementptr i8, ptr %out, i64 320
  store <32 x i16> %r5, ptr %o5, align 1
  %z.p = getelementptr i8, ptr %in, i64 128
  %z = load <64 x i8>, ptr %z.p, align 1
  %rm = call <32 x i16> @llvm.x86.avx512.dbpsadbw.512(<64 x i8> %x, <64 x i8> %z, i32 27)
  %o6 = getelementptr i8, ptr %out, i64 384
  store <32 x i16> %rm, ptr %o6, align 1
  ret void
}

define void @t_cut_scalef(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <16 x float>, ptr %a0.p, align 1
  %a0.b0 = bitcast <16 x float> %a0 to <64 x i8>
  %a0.s0 = lshr <64 x i8> %a0.b0, splat (i8 1)
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <16 x float>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <16 x float>, ptr %a1.p, align 1
  %a1.b0 = bitcast <16 x float> %a1 to <64 x i8>
  %a1.s0 = lshr <64 x i8> %a1.b0, splat (i8 1)
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <16 x float>
  %r = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %a0.h0, <16 x float> %a1.h0, <16 x float> zeroinitializer, i16 -1, i32 4)
  %r.b1 = bitcast <16 x float> %r to <64 x i8>
  %r.s1 = lshr <64 x i8> %r.b1, splat (i8 1)
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <16 x float>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r.h1, ptr %o0, align 1
  ret void
}

define void @t_cut_range(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x double>, ptr %a0.p, align 1
  %a0.b0 = bitcast <4 x double> %a0 to <32 x i8>
  %a0.s0 = lshr <32 x i8> %a0.b0, splat (i8 1)
  %a0.x0 = xor <32 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <32 x i8> %a0.x0 to <4 x double>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <4 x double>, ptr %a1.p, align 1
  %a1.b0 = bitcast <4 x double> %a1 to <32 x i8>
  %a1.s0 = lshr <32 x i8> %a1.b0, splat (i8 1)
  %a1.x0 = xor <32 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <32 x i8> %a1.x0 to <4 x double>
  %r = call <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double> %a0.h0, <4 x double> %a1.h0, i32 5, <4 x double> zeroinitializer, i8 -1)
  %r.b1 = bitcast <4 x double> %r to <32 x i8>
  %r.s1 = lshr <32 x i8> %r.b1, splat (i8 1)
  %r.x1 = xor <32 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <32 x i8> %r.x1 to <4 x double>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %r.h1, ptr %o0, align 1
  ret void
}

define void @t_cut_dbpsadbw(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <64 x i8>, ptr %a0.p, align 1
  %a0.b0 = bitcast <64 x i8> %a0 to <64 x i8>
  %a0.s0 = lshr <64 x i8> %a0.b0, splat (i8 1)
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <64 x i8>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <64 x i8>, ptr %a1.p, align 1
  %a1.b0 = bitcast <64 x i8> %a1 to <64 x i8>
  %a1.s0 = lshr <64 x i8> %a1.b0, splat (i8 1)
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <64 x i8>
  %r = call <32 x i16> @llvm.x86.avx512.dbpsadbw.512(<64 x i8> %a0.h0, <64 x i8> %a1.h0, i32 9)
  %r.b1 = bitcast <32 x i16> %r to <64 x i8>
  %r.s1 = lshr <64 x i8> %r.b1, splat (i8 1)
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <32 x i16>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <32 x i16> %r.h1, ptr %o0, align 1
  ret void
}

define void @t_cut_psllv(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <32 x i16>, ptr %a0.p, align 1
  %a0.b0 = bitcast <32 x i16> %a0 to <64 x i8>
  %a0.s0 = lshr <64 x i8> %a0.b0, splat (i8 1)
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <32 x i16>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <32 x i16>, ptr %a1.p, align 1
  %a1.b0 = bitcast <32 x i16> %a1 to <64 x i8>
  %a1.s0 = lshr <64 x i8> %a1.b0, splat (i8 1)
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <32 x i16>
  %r = call <32 x i16> @llvm.x86.avx512.psllv.w.512(<32 x i16> %a0.h0, <32 x i16> %a1.h0)
  %r.b1 = bitcast <32 x i16> %r to <64 x i8>
  %r.s1 = lshr <64 x i8> %r.b1, splat (i8 1)
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <32 x i16>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <32 x i16> %r.h1, ptr %o0, align 1
  ret void
}

define void @t_cut_pmulh(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <32 x i16>, ptr %a0.p, align 1
  %a0.b0 = bitcast <32 x i16> %a0 to <64 x i8>
  %a0.s0 = lshr <64 x i8> %a0.b0, splat (i8 1)
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <32 x i16>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <32 x i16>, ptr %a1.p, align 1
  %a1.b0 = bitcast <32 x i16> %a1 to <64 x i8>
  %a1.s0 = lshr <64 x i8> %a1.b0, splat (i8 1)
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <32 x i16>
  %r = call <32 x i16> @llvm.x86.avx512.pmulh.w.512(<32 x i16> %a0.h0, <32 x i16> %a1.h0)
  %r.b1 = bitcast <32 x i16> %r to <64 x i8>
  %r.s1 = lshr <64 x i8> %r.b1, splat (i8 1)
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <32 x i16>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <32 x i16> %r.h1, ptr %o0, align 1
  ret void
}

define void @t_cut_psrav(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <4 x i64>, ptr %a0.p, align 1
  %a0.b0 = bitcast <4 x i64> %a0 to <32 x i8>
  %a0.s0 = lshr <32 x i8> %a0.b0, splat (i8 1)
  %a0.x0 = xor <32 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <32 x i8> %a0.x0 to <4 x i64>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <4 x i64>, ptr %a1.p, align 1
  %a1.b0 = bitcast <4 x i64> %a1 to <32 x i8>
  %a1.s0 = lshr <32 x i8> %a1.b0, splat (i8 1)
  %a1.x0 = xor <32 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <32 x i8> %a1.x0 to <4 x i64>
  %r = call <4 x i64> @llvm.x86.avx512.psrav.q.256(<4 x i64> %a0.h0, <4 x i64> %a1.h0)
  %r.b1 = bitcast <4 x i64> %r to <32 x i8>
  %r.s1 = lshr <32 x i8> %r.b1, splat (i8 1)
  %r.x1 = xor <32 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <32 x i8> %r.x1 to <4 x i64>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x i64> %r.h1, ptr %o0, align 1
  ret void
}

define void @t_cut_vfmaddsub(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <8 x double>, ptr %a0.p, align 1
  %a0.b0 = bitcast <8 x double> %a0 to <64 x i8>
  %a0.s0 = lshr <64 x i8> %a0.b0, splat (i8 1)
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <8 x double>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <8 x double>, ptr %a1.p, align 1
  %a1.b0 = bitcast <8 x double> %a1 to <64 x i8>
  %a1.s0 = lshr <64 x i8> %a1.b0, splat (i8 1)
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <8 x double>
  %a2.p = getelementptr i8, ptr %in, i64 128
  %a2 = load <8 x double>, ptr %a2.p, align 1
  %a2.b0 = bitcast <8 x double> %a2 to <64 x i8>
  %a2.s0 = lshr <64 x i8> %a2.b0, splat (i8 1)
  %a2.x0 = xor <64 x i8> %a2.s0, splat (i8 9)
  %a2.h0 = bitcast <64 x i8> %a2.x0 to <8 x double>
  %r = call <8 x double> @llvm.x86.avx512.vfmaddsub.pd.512(<8 x double> %a0.h0, <8 x double> %a1.h0, <8 x double> %a2.h0, i32 4)
  %r.b1 = bitcast <8 x double> %r to <64 x i8>
  %r.s1 = lshr <64 x i8> %r.b1, splat (i8 1)
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <8 x double>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x double> %r.h1, ptr %o0, align 1
  ret void
}

define void @t_cut_fixupimm(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <16 x float>, ptr %a0.p, align 1
  %a0.b0 = bitcast <16 x float> %a0 to <64 x i8>
  %a0.s0 = lshr <64 x i8> %a0.b0, splat (i8 1)
  %a0.x0 = xor <64 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <64 x i8> %a0.x0 to <16 x float>
  %a1.p = getelementptr i8, ptr %in, i64 64
  %a1 = load <16 x float>, ptr %a1.p, align 1
  %a1.b0 = bitcast <16 x float> %a1 to <64 x i8>
  %a1.s0 = lshr <64 x i8> %a1.b0, splat (i8 1)
  %a1.x0 = xor <64 x i8> %a1.s0, splat (i8 9)
  %a1.h0 = bitcast <64 x i8> %a1.x0 to <16 x float>
  %a2.p = getelementptr i8, ptr %in, i64 128
  %a2 = load <16 x i32>, ptr %a2.p, align 1
  %a2.b0 = bitcast <16 x i32> %a2 to <64 x i8>
  %a2.s0 = lshr <64 x i8> %a2.b0, splat (i8 1)
  %a2.x0 = xor <64 x i8> %a2.s0, splat (i8 9)
  %a2.h0 = bitcast <64 x i8> %a2.x0 to <16 x i32>
  %r = call <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float> %a0.h0, <16 x float> %a1.h0, <16 x i32> %a2.h0, i32 0, i16 -1, i32 4)
  %r.b1 = bitcast <16 x float> %r to <64 x i8>
  %r.s1 = lshr <64 x i8> %r.b1, splat (i8 1)
  %r.x1 = xor <64 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <64 x i8> %r.x1 to <16 x float>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %r.h1, ptr %o0, align 1
  ret void
}

define void @t_cut_getexp(ptr %in, ptr %out) #0 {
  %a0.p = getelementptr i8, ptr %in, i64 0
  %a0 = load <2 x double>, ptr %a0.p, align 1
  %a0.b0 = bitcast <2 x double> %a0 to <16 x i8>
  %a0.s0 = lshr <16 x i8> %a0.b0, splat (i8 1)
  %a0.x0 = xor <16 x i8> %a0.s0, splat (i8 9)
  %a0.h0 = bitcast <16 x i8> %a0.x0 to <2 x double>
  %r = call <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double> %a0.h0, <2 x double> zeroinitializer, i8 -1)
  %r.b1 = bitcast <2 x double> %r to <16 x i8>
  %r.s1 = lshr <16 x i8> %r.b1, splat (i8 1)
  %r.x1 = xor <16 x i8> %r.s1, splat (i8 9)
  %r.h1 = bitcast <16 x i8> %r.x1 to <2 x double>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %r.h1, ptr %o0, align 1
  ret void
}

define void @t_cut_fpclass_ps_512(ptr %in, ptr %out) #0 {
  %a.p = getelementptr i8, ptr %in, i64 1024
  %a = load <16 x float>, ptr %a.p, align 1
  %a.b0 = bitcast <16 x float> %a to <64 x i8>
  %a.s0 = lshr <64 x i8> %a.b0, splat (i8 1)
  %a.x0 = xor <64 x i8> %a.s0, splat (i8 9)
  %a.h0 = bitcast <64 x i8> %a.x0 to <16 x float>
  %q = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %a.h0, i32 153)
  %s = select <16 x i1> %q, <16 x float> %a, <16 x float> %a.h0
  %s.b1 = bitcast <16 x float> %s to <64 x i8>
  %s.s1 = lshr <64 x i8> %s.b1, splat (i8 1)
  %s.x1 = xor <64 x i8> %s.s1, splat (i8 9)
  %s.h1 = bitcast <64 x i8> %s.x1 to <16 x float>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x float> %s.h1, ptr %o0, align 1
  ret void
}

define void @t_cut_fpclass_pd_256(ptr %in, ptr %out) #0 {
  %a.p = getelementptr i8, ptr %in, i64 1024
  %a = load <4 x double>, ptr %a.p, align 1
  %a.b0 = bitcast <4 x double> %a to <32 x i8>
  %a.s0 = lshr <32 x i8> %a.b0, splat (i8 1)
  %a.x0 = xor <32 x i8> %a.s0, splat (i8 9)
  %a.h0 = bitcast <32 x i8> %a.x0 to <4 x double>
  %q = call <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double> %a.h0, i32 153)
  %s = select <4 x i1> %q, <4 x double> %a, <4 x double> %a.h0
  %s.b1 = bitcast <4 x double> %s to <32 x i8>
  %s.s1 = lshr <32 x i8> %s.b1, splat (i8 1)
  %s.x1 = xor <32 x i8> %s.s1, splat (i8 9)
  %s.h1 = bitcast <32 x i8> %s.x1 to <4 x double>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x double> %s.h1, ptr %o0, align 1
  ret void
}

declare <4 x float> @llvm.x86.avx512.mask.rndscale.ps.128(<4 x float>, i32 immarg, <4 x float>, i8)
declare <8 x float> @llvm.x86.avx512.mask.rndscale.ps.256(<8 x float>, i32 immarg, <8 x float>, i8)
declare <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float>, i32 immarg, <16 x float>, i16, i32 immarg)
declare <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float>, <4 x float>, i8)
declare <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float>, <8 x float>, i8)
declare <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float>, <16 x float>, i16, i32 immarg)
declare <4 x float> @llvm.x86.avx512.mask.getmant.ps.128(<4 x float>, i32 immarg, <4 x float>, i8)
declare <8 x float> @llvm.x86.avx512.mask.getmant.ps.256(<8 x float>, i32 immarg, <8 x float>, i8)
declare <16 x float> @llvm.x86.avx512.mask.getmant.ps.512(<16 x float>, i32 immarg, <16 x float>, i16, i32 immarg)
declare <4 x float> @llvm.x86.avx512.mask.reduce.ps.128(<4 x float>, i32 immarg, <4 x float>, i8)
declare <8 x float> @llvm.x86.avx512.mask.reduce.ps.256(<8 x float>, i32 immarg, <8 x float>, i8)
declare <16 x float> @llvm.x86.avx512.mask.reduce.ps.512(<16 x float>, i32 immarg, <16 x float>, i16, i32 immarg)
declare <4 x float> @llvm.x86.avx512.mask.range.ps.128(<4 x float>, <4 x float>, i32 immarg, <4 x float>, i8)
declare <8 x float> @llvm.x86.avx512.mask.range.ps.256(<8 x float>, <8 x float>, i32 immarg, <8 x float>, i8)
declare <16 x float> @llvm.x86.avx512.mask.range.ps.512(<16 x float>, <16 x float>, i32 immarg, <16 x float>, i16, i32 immarg)
declare <4 x float> @llvm.x86.avx512.mask.scalef.ps.128(<4 x float>, <4 x float>, <4 x float>, i8)
declare <8 x float> @llvm.x86.avx512.mask.scalef.ps.256(<8 x float>, <8 x float>, <8 x float>, i8)
declare <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float>, <16 x float>, <16 x float>, i16, i32 immarg)
declare <4 x float> @llvm.x86.avx512.mask.fixupimm.ps.128(<4 x float>, <4 x float>, <4 x i32>, i32 immarg, i8)
declare <4 x float> @llvm.x86.avx512.maskz.fixupimm.ps.128(<4 x float>, <4 x float>, <4 x i32>, i32 immarg, i8)
declare <8 x float> @llvm.x86.avx512.mask.fixupimm.ps.256(<8 x float>, <8 x float>, <8 x i32>, i32 immarg, i8)
declare <8 x float> @llvm.x86.avx512.maskz.fixupimm.ps.256(<8 x float>, <8 x float>, <8 x i32>, i32 immarg, i8)
declare <16 x float> @llvm.x86.avx512.mask.fixupimm.ps.512(<16 x float>, <16 x float>, <16 x i32>, i32 immarg, i16, i32 immarg)
declare <16 x float> @llvm.x86.avx512.maskz.fixupimm.ps.512(<16 x float>, <16 x float>, <16 x i32>, i32 immarg, i16, i32 immarg)
declare <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float>, i32 immarg)
declare <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float>, i32 immarg)
declare <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float>, i32 immarg)
declare <16 x float> @llvm.x86.avx512.vfmaddsub.ps.512(<16 x float>, <16 x float>, <16 x float>, i32 immarg)
declare <2 x double> @llvm.x86.avx512.mask.rndscale.pd.128(<2 x double>, i32 immarg, <2 x double>, i8)
declare <4 x double> @llvm.x86.avx512.mask.rndscale.pd.256(<4 x double>, i32 immarg, <4 x double>, i8)
declare <8 x double> @llvm.x86.avx512.mask.rndscale.pd.512(<8 x double>, i32 immarg, <8 x double>, i8, i32 immarg)
declare <2 x double> @llvm.x86.avx512.mask.getexp.pd.128(<2 x double>, <2 x double>, i8)
declare <4 x double> @llvm.x86.avx512.mask.getexp.pd.256(<4 x double>, <4 x double>, i8)
declare <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double>, <8 x double>, i8, i32 immarg)
declare <2 x double> @llvm.x86.avx512.mask.getmant.pd.128(<2 x double>, i32 immarg, <2 x double>, i8)
declare <4 x double> @llvm.x86.avx512.mask.getmant.pd.256(<4 x double>, i32 immarg, <4 x double>, i8)
declare <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double>, i32 immarg, <8 x double>, i8, i32 immarg)
declare <2 x double> @llvm.x86.avx512.mask.reduce.pd.128(<2 x double>, i32 immarg, <2 x double>, i8)
declare <4 x double> @llvm.x86.avx512.mask.reduce.pd.256(<4 x double>, i32 immarg, <4 x double>, i8)
declare <8 x double> @llvm.x86.avx512.mask.reduce.pd.512(<8 x double>, i32 immarg, <8 x double>, i8, i32 immarg)
declare <2 x double> @llvm.x86.avx512.mask.range.pd.128(<2 x double>, <2 x double>, i32 immarg, <2 x double>, i8)
declare <4 x double> @llvm.x86.avx512.mask.range.pd.256(<4 x double>, <4 x double>, i32 immarg, <4 x double>, i8)
declare <8 x double> @llvm.x86.avx512.mask.range.pd.512(<8 x double>, <8 x double>, i32 immarg, <8 x double>, i8, i32 immarg)
declare <2 x double> @llvm.x86.avx512.mask.scalef.pd.128(<2 x double>, <2 x double>, <2 x double>, i8)
declare <4 x double> @llvm.x86.avx512.mask.scalef.pd.256(<4 x double>, <4 x double>, <4 x double>, i8)
declare <8 x double> @llvm.x86.avx512.mask.scalef.pd.512(<8 x double>, <8 x double>, <8 x double>, i8, i32 immarg)
declare <2 x double> @llvm.x86.avx512.mask.fixupimm.pd.128(<2 x double>, <2 x double>, <2 x i64>, i32 immarg, i8)
declare <2 x double> @llvm.x86.avx512.maskz.fixupimm.pd.128(<2 x double>, <2 x double>, <2 x i64>, i32 immarg, i8)
declare <4 x double> @llvm.x86.avx512.mask.fixupimm.pd.256(<4 x double>, <4 x double>, <4 x i64>, i32 immarg, i8)
declare <4 x double> @llvm.x86.avx512.maskz.fixupimm.pd.256(<4 x double>, <4 x double>, <4 x i64>, i32 immarg, i8)
declare <8 x double> @llvm.x86.avx512.mask.fixupimm.pd.512(<8 x double>, <8 x double>, <8 x i64>, i32 immarg, i8, i32 immarg)
declare <8 x double> @llvm.x86.avx512.maskz.fixupimm.pd.512(<8 x double>, <8 x double>, <8 x i64>, i32 immarg, i8, i32 immarg)
declare <2 x i1> @llvm.x86.avx512.fpclass.pd.128(<2 x double>, i32 immarg)
declare <4 x i1> @llvm.x86.avx512.fpclass.pd.256(<4 x double>, i32 immarg)
declare <8 x i1> @llvm.x86.avx512.fpclass.pd.512(<8 x double>, i32 immarg)
declare <8 x double> @llvm.x86.avx512.vfmaddsub.pd.512(<8 x double>, <8 x double>, <8 x double>, i32 immarg)
declare <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.128(<4 x float>, i32 immarg, <8 x i16>, i8)
declare <8 x i16> @llvm.x86.avx512.psllv.w.128(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.x86.avx512.psrlv.w.128(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.x86.avx512.psrav.w.128(<8 x i16>, <8 x i16>)
declare <2 x i64> @llvm.x86.avx512.psrav.q.128(<2 x i64>, <2 x i64>)
declare <8 x i16> @llvm.x86.avx512.dbpsadbw.128(<16 x i8>, <16 x i8>, i32 immarg)
declare <2 x i64> @llvm.x86.avx512.psra.q.128(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.x86.avx512.psrai.q.128(<2 x i64>, i32)
declare <8 x i16> @llvm.x86.avx512.mask.vcvtps2ph.256(<8 x float>, i32 immarg, <8 x i16>, i8)
declare <16 x i16> @llvm.x86.avx512.psllv.w.256(<16 x i16>, <16 x i16>)
declare <16 x i16> @llvm.x86.avx512.psrlv.w.256(<16 x i16>, <16 x i16>)
declare <16 x i16> @llvm.x86.avx512.psrav.w.256(<16 x i16>, <16 x i16>)
declare <4 x i64> @llvm.x86.avx512.psrav.q.256(<4 x i64>, <4 x i64>)
declare <16 x i16> @llvm.x86.avx512.dbpsadbw.256(<32 x i8>, <32 x i8>, i32 immarg)
declare <4 x i64> @llvm.x86.avx512.psra.q.256(<4 x i64>, <2 x i64>)
declare <4 x i64> @llvm.x86.avx512.psrai.q.256(<4 x i64>, i32)
declare <16 x i16> @llvm.x86.avx512.mask.vcvtps2ph.512(<16 x float>, i32 immarg, <16 x i16>, i16)
declare <32 x i16> @llvm.x86.avx512.psllv.w.512(<32 x i16>, <32 x i16>)
declare <32 x i16> @llvm.x86.avx512.psrlv.w.512(<32 x i16>, <32 x i16>)
declare <32 x i16> @llvm.x86.avx512.psrav.w.512(<32 x i16>, <32 x i16>)
declare <8 x i64> @llvm.x86.avx512.psrav.q.512(<8 x i64>, <8 x i64>)
declare <32 x i16> @llvm.x86.avx512.pmulh.w.512(<32 x i16>, <32 x i16>)
declare <32 x i16> @llvm.x86.avx512.pmulhu.w.512(<32 x i16>, <32 x i16>)
declare <32 x i16> @llvm.x86.avx512.dbpsadbw.512(<64 x i8>, <64 x i8>, i32 immarg)

attributes #0 = { nounwind "target-features"="+avx512f,+avx512bw,+avx512dq,+avx512vl,+avx,+avx2,+fma,+f16c" }
