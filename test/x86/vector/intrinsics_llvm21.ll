target triple = "x86_64-unknown-linux-gnu"

declare float @llvm.convert.from.fp16.f32(i16)
declare i16 @llvm.convert.to.fp16.f32(float)
declare <4 x i32> @llvm.vector.splice.v4i32(<4 x i32>, <4 x i32>, i32 immarg)

define float @decode_half(i16 %bits) #0 {
  %r = call float @llvm.convert.from.fp16.f32(i16 %bits)
  ret float %r
}

define i16 @encode_half(float %value) #0 {
  %r = call i16 @llvm.convert.to.fp16.f32(float %value)
  ret i16 %r
}

define <4 x i32> @splice_left(<4 x i32> %a, <4 x i32> %b) #0 {
  %r = call <4 x i32> @llvm.vector.splice.v4i32(<4 x i32> %a, <4 x i32> %b, i32 1)
  ret <4 x i32> %r
}

define <4 x i32> @splice_right(<4 x i32> %a, <4 x i32> %b) #0 {
  %r = call <4 x i32> @llvm.vector.splice.v4i32(<4 x i32> %a, <4 x i32> %b, i32 -1)
  ret <4 x i32> %r
}

attributes #0 = { "target-features"="+avx2,+f16c" }
