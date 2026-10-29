; Target intrinsics that are one instruction (TARGET_INSTRUCTIONS in
; x86/isel/vector.py) on loaded operands, the result stored;
; target_instructions_check.ll holds their expected results.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @pshufb_128(ptr %r, ptr %a, ptr %b) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %v = call <16 x i8> @llvm.x86.ssse3.pshuf.b.128(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}
declare <16 x i8> @llvm.x86.ssse3.pshuf.b.128(<16 x i8>, <16 x i8>)

define void @pshufb_256(ptr %r, ptr %a, ptr %b) #1 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %v = call <32 x i8> @llvm.x86.avx2.pshuf.b(<32 x i8> %x, <32 x i8> %y)
  store <32 x i8> %v, ptr %r, align 1
  ret void
}
declare <32 x i8> @llvm.x86.avx2.pshuf.b(<32 x i8>, <32 x i8>)

define void @pmulhu_128(ptr %r, ptr %a, ptr %b) #2 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.pmulhu.w(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}
declare <8 x i16> @llvm.x86.sse2.pmulhu.w(<8 x i16>, <8 x i16>)

define void @pmulhu_256(ptr %r, ptr %a, ptr %b) #1 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.pmulhu.w(<16 x i16> %x, <16 x i16> %y)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}
declare <16 x i16> @llvm.x86.avx2.pmulhu.w(<16 x i16>, <16 x i16>)

define void @pmulh_128(ptr %r, ptr %a, ptr %b) #2 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %v = call <8 x i16> @llvm.x86.sse2.pmulh.w(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %v, ptr %r, align 1
  ret void
}
declare <8 x i16> @llvm.x86.sse2.pmulh.w(<8 x i16>, <8 x i16>)

define void @pmulh_256(ptr %r, ptr %a, ptr %b) #1 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %v = call <16 x i16> @llvm.x86.avx2.pmulh.w(<16 x i16> %x, <16 x i16> %y)
  store <16 x i16> %v, ptr %r, align 1
  ret void
}
declare <16 x i16> @llvm.x86.avx2.pmulh.w(<16 x i16>, <16 x i16>)

define void @pblendvb_128(ptr %r, ptr %a, ptr %b, ptr %m) #3 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %z = load <16 x i8>, ptr %m, align 1
  %v = call <16 x i8> @llvm.x86.sse41.pblendvb(<16 x i8> %x, <16 x i8> %y, <16 x i8> %z)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}
declare <16 x i8> @llvm.x86.sse41.pblendvb(<16 x i8>, <16 x i8>, <16 x i8>)

define void @pblendvb_128_avx(ptr %r, ptr %a, ptr %b, ptr %m) #4 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %z = load <16 x i8>, ptr %m, align 1
  %v = call <16 x i8> @llvm.x86.sse41.pblendvb(<16 x i8> %x, <16 x i8> %y, <16 x i8> %z)
  store <16 x i8> %v, ptr %r, align 1
  ret void
}

define void @pblendvb_256(ptr %r, ptr %a, ptr %b, ptr %m) #1 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %z = load <32 x i8>, ptr %m, align 1
  %v = call <32 x i8> @llvm.x86.avx2.pblendvb(<32 x i8> %x, <32 x i8> %y, <32 x i8> %z)
  store <32 x i8> %v, ptr %r, align 1
  ret void
}
declare <32 x i8> @llvm.x86.avx2.pblendvb(<32 x i8>, <32 x i8>, <32 x i8>)

attributes #0 = { "target-features"="+ssse3" }
attributes #1 = { "target-features"="+avx2" }
attributes #2 = { "target-features"="+sse2" }
attributes #3 = { "target-features"="+sse4.1" }
attributes #4 = { "target-features"="+avx" }
