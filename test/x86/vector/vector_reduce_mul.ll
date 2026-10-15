; Products of a power of two integer lanes reduce as a tree of halves, each
; step a shuffle of the upper half onto the lower one and a packed
; multiplication (doc/vector_legalization.md, step 10).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @llvm.vector.reduce.mul.v4i32(<4 x i32>)
declare i32 @llvm.vector.reduce.mul.v8i32(<8 x i32>)
declare i16 @llvm.vector.reduce.mul.v8i16(<8 x i16>)

define i32 @product_v4i32(ptr %p) #0 {
  %v = load <4 x i32>, ptr %p, align 4
  %r = call i32 @llvm.vector.reduce.mul.v4i32(<4 x i32> %v)
  ret i32 %r
}

; Split in two pieces without AVX2: the first step multiplies them.
define i32 @product_v8i32(ptr %p) #0 {
  %v = load <8 x i32>, ptr %p, align 4
  %r = call i32 @llvm.vector.reduce.mul.v8i32(<8 x i32> %v)
  ret i32 %r
}

define i16 @product_v8i16(ptr %p) {
  %v = load <8 x i16>, ptr %p, align 2
  %r = call i16 @llvm.vector.reduce.mul.v8i16(<8 x i16> %v)
  ret i16 %r
}

; Dwords multiply in one instruction with SSE4.1.
attributes #0 = { "target-cpu"="nehalem" }
