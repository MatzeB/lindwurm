; PAQ8p's Mixer::p on Zen 4: the dot product of words as PMADDWD of ZMM
; registers and its reduction, and the update of the weights with a splat,
; extensions, shifts and a clamp to words; the same products in YMM halves
; where a graph or the CPU does not take ZMM pieces.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @llvm.vector.reduce.add.v16i32(<16 x i32>)
declare <16 x i32> @llvm.smax.v16i32(<16 x i32>, <16 x i32>)
declare <16 x i32> @llvm.smin.v16i32(<16 x i32>, <16 x i32>)

; sum((t[2i] * w[2i] + t[2i+1] * w[2i+1]) >> 8) over 32 words.
define i32 @dot_product(ptr %t, ptr %w) #0 {
  %a = load <32 x i16>, ptr %t, align 2
  %b = load <32 x i16>, ptr %w, align 2
  %a0 = shufflevector <32 x i16> %a, <32 x i16> poison, <16 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30>
  %a1 = shufflevector <32 x i16> %a, <32 x i16> poison, <16 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15, i32 17, i32 19, i32 21, i32 23, i32 25, i32 27, i32 29, i32 31>
  %b0 = shufflevector <32 x i16> %b, <32 x i16> poison, <16 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30>
  %b1 = shufflevector <32 x i16> %b, <32 x i16> poison, <16 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15, i32 17, i32 19, i32 21, i32 23, i32 25, i32 27, i32 29, i32 31>
  %ea0 = sext <16 x i16> %a0 to <16 x i32>
  %ea1 = sext <16 x i16> %a1 to <16 x i32>
  %eb0 = sext <16 x i16> %b0 to <16 x i32>
  %eb1 = sext <16 x i16> %b1 to <16 x i32>
  %p0 = mul nsw <16 x i32> %eb0, %ea0
  %p1 = mul nsw <16 x i32> %eb1, %ea1
  %s = add nsw <16 x i32> %p1, %p0
  %q = ashr <16 x i32> %s, splat (i32 8)
  %r = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %q)
  ret i32 %r
}

; w[i] = clamp(w[i] + ((t[i] * err >> 15) + 1 >> 1)) for 16 words.
define void @train(ptr %t, ptr %w, i32 %err) #0 {
  %i = insertelement <16 x i32> poison, i32 %err, i64 0
  %e = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %tv = load <16 x i16>, ptr %t, align 2
  %wv = load <16 x i16>, ptr %w, align 2
  %te = sext <16 x i16> %tv to <16 x i32>
  %we = sext <16 x i16> %wv to <16 x i32>
  %m = mul nsw <16 x i32> %e, %te
  %s1 = ashr <16 x i32> %m, splat (i32 15)
  %s2 = add nsw <16 x i32> %s1, splat (i32 1)
  %s3 = ashr <16 x i32> %s2, splat (i32 1)
  %s4 = add nsw <16 x i32> %s3, %we
  %c1 = call <16 x i32> @llvm.smax.v16i32(<16 x i32> %s4, <16 x i32> splat (i32 -32768))
  %c2 = call <16 x i32> @llvm.smin.v16i32(<16 x i32> %c1, <16 x i32> splat (i32 32767))
  %n = trunc nsw <16 x i32> %c2 to <16 x i16>
  store <16 x i16> %n, ptr %w, align 2
  ret void
}

; A scalar in lane 0 of zeros, the start of an accumulator, and a sum.
define void @accumulate(ptr %p, i32 %x, ptr %out) #0 {
  %start = insertelement <16 x i32> <i32 poison, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0>, i32 %x, i64 0
  %v = load <16 x i32>, ptr %p, align 4
  %s = add <16 x i32> %start, %v
  store <16 x i32> %s, ptr %out, align 4
  ret void
}

; A graph with a shuffle across the halves of one vector: the product of 16
; lanes and the `vpermd` in ZMM registers.
define void @dot_reversed(ptr %t, ptr %w, ptr %out) #0 {
  %a = load <32 x i16>, ptr %t, align 2
  %b = load <32 x i16>, ptr %w, align 2
  %a0 = shufflevector <32 x i16> %a, <32 x i16> poison, <16 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30>
  %a1 = shufflevector <32 x i16> %a, <32 x i16> poison, <16 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15, i32 17, i32 19, i32 21, i32 23, i32 25, i32 27, i32 29, i32 31>
  %b0 = shufflevector <32 x i16> %b, <32 x i16> poison, <16 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30>
  %b1 = shufflevector <32 x i16> %b, <32 x i16> poison, <16 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15, i32 17, i32 19, i32 21, i32 23, i32 25, i32 27, i32 29, i32 31>
  %ea0 = sext <16 x i16> %a0 to <16 x i32>
  %ea1 = sext <16 x i16> %a1 to <16 x i32>
  %eb0 = sext <16 x i16> %b0 to <16 x i32>
  %eb1 = sext <16 x i16> %b1 to <16 x i32>
  %p0 = mul nsw <16 x i32> %eb0, %ea0
  %p1 = mul nsw <16 x i32> %eb1, %ea1
  %s = add nsw <16 x i32> %p1, %p0
  %r = shufflevector <16 x i32> %s, <16 x i32> poison, <16 x i32> <i32 15, i32 14, i32 13, i32 12, i32 11, i32 10, i32 9, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  store <16 x i32> %r, ptr %out, align 4
  ret void
}

; The dot product where the CPU prefers YMM registers, and with AVX2 only.
define i32 @dot_product_prefer256(ptr %t, ptr %w) #1 {
  %a = load <32 x i16>, ptr %t, align 2
  %b = load <32 x i16>, ptr %w, align 2
  %a0 = shufflevector <32 x i16> %a, <32 x i16> poison, <16 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30>
  %a1 = shufflevector <32 x i16> %a, <32 x i16> poison, <16 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15, i32 17, i32 19, i32 21, i32 23, i32 25, i32 27, i32 29, i32 31>
  %b0 = shufflevector <32 x i16> %b, <32 x i16> poison, <16 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30>
  %b1 = shufflevector <32 x i16> %b, <32 x i16> poison, <16 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15, i32 17, i32 19, i32 21, i32 23, i32 25, i32 27, i32 29, i32 31>
  %ea0 = sext <16 x i16> %a0 to <16 x i32>
  %ea1 = sext <16 x i16> %a1 to <16 x i32>
  %eb0 = sext <16 x i16> %b0 to <16 x i32>
  %eb1 = sext <16 x i16> %b1 to <16 x i32>
  %p0 = mul nsw <16 x i32> %eb0, %ea0
  %p1 = mul nsw <16 x i32> %eb1, %ea1
  %s = add nsw <16 x i32> %p1, %p0
  %r = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %s)
  ret i32 %r
}

define i32 @dot_product_avx2(ptr %t, ptr %w) #2 {
  %a = load <32 x i16>, ptr %t, align 2
  %b = load <32 x i16>, ptr %w, align 2
  %a0 = shufflevector <32 x i16> %a, <32 x i16> poison, <16 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30>
  %a1 = shufflevector <32 x i16> %a, <32 x i16> poison, <16 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15, i32 17, i32 19, i32 21, i32 23, i32 25, i32 27, i32 29, i32 31>
  %b0 = shufflevector <32 x i16> %b, <32 x i16> poison, <16 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30>
  %b1 = shufflevector <32 x i16> %b, <32 x i16> poison, <16 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15, i32 17, i32 19, i32 21, i32 23, i32 25, i32 27, i32 29, i32 31>
  %ea0 = sext <16 x i16> %a0 to <16 x i32>
  %ea1 = sext <16 x i16> %a1 to <16 x i32>
  %eb0 = sext <16 x i16> %b0 to <16 x i32>
  %eb1 = sext <16 x i16> %b1 to <16 x i32>
  %p0 = mul nsw <16 x i32> %eb0, %ea0
  %p1 = mul nsw <16 x i32> %eb1, %ea1
  %s = add nsw <16 x i32> %p1, %p0
  %r = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %s)
  ret i32 %r
}

attributes #0 = { nounwind "target-cpu"="znver4" }
attributes #1 = { nounwind "min-legal-vector-width"="0" "target-cpu"="skylake-avx512" }
attributes #2 = { nounwind "target-cpu"="znver2" }
