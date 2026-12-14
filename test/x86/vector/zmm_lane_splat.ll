target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <16 x float> @llvm.fma.v16f32(<16 x float>, <16 x float>, <16 x float>)

define void @scale_and_bias(ptr %data, ptr %pair, i64 %index, ptr %sums) #0 {
  %slot = getelementptr <2 x float>, ptr %pair, i64 %index
  %loaded = load <2 x float>, ptr %slot, align 4
  %both = fneg <2 x float> %loaded
  %bias = shufflevector <2 x float> %both, <2 x float> poison, <16 x i32> splat (i32 1)
  %scale = shufflevector <2 x float> %both, <2 x float> poison, <16 x i32> zeroinitializer
  %bytes = load <16 x i8>, ptr %data, align 1
  %words = zext <16 x i8> %bytes to <16 x i32>
  %values = sitofp <16 x i32> %words to <16 x float>
  %sum = load <16 x float>, ptr %sums, align 4
  %product = call <16 x float> @llvm.fma.v16f32(<16 x float> %scale, <16 x float> %values, <16 x float> %sum)
  %result = fadd <16 x float> %bias, %product
  store <16 x float> %result, ptr %sums, align 4
  ret void
}

define void @upper_half(<4 x i64> %x, ptr %p) #0 {
  %splat = shufflevector <4 x i64> %x, <4 x i64> poison, <8 x i32> splat (i32 3)
  %old = load <8 x i64>, ptr %p, align 8
  %new = add <8 x i64> %old, %splat
  store <8 x i64> %new, ptr %p, align 8
  ret void
}

define void @word_of_memory(ptr %words, ptr %p) #0 {
  %x = load <16 x i16>, ptr %words, align 2
  %splat = shufflevector <16 x i16> %x, <16 x i16> poison, <32 x i32> splat (i32 9)
  %old = load <32 x i16>, ptr %p, align 2
  %new = add <32 x i16> %old, %splat
  store <32 x i16> %new, ptr %p, align 2
  ret void
}

define void @lower_half(<8 x i32> %x, ptr %p) #0 {
  %splat = shufflevector <8 x i32> %x, <8 x i32> poison, <16 x i32> zeroinitializer
  %old = load <16 x i32>, ptr %p, align 4
  %new = add <16 x i32> %old, %splat
  store <16 x i32> %new, ptr %p, align 4
  ret void
}

attributes #0 = { nounwind "target-cpu"="znver4" }
