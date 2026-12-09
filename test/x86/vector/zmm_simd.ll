; 512-bit SSE/AVX-style intrinsics that work within 128-bit lanes: one ZMM
; instruction where the graph takes ZMM pieces, two YMM ones on the halves
; where an operation without a ZMM form (a byte multiply) keeps it on YMM
; pieces. AVX-512 is on per function in a Haswell module, as in simdjson.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @pshufb(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = call <64 x i8> @llvm.x86.avx512.pshuf.b.512(<64 x i8> %x, <64 x i8> %y)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

; Times `%c`, a byte multiply, which has no ZMM form.
define void @pshufb_narrow(ptr %out, ptr %a, ptr %b, ptr %c) #0 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %z = load <64 x i8>, ptr %c, align 1
  %r = call <64 x i8> @llvm.x86.avx512.pshuf.b.512(<64 x i8> %x, <64 x i8> %y)
  %m = mul <64 x i8> %r, %z
  store <64 x i8> %m, ptr %out, align 1
  ret void
}

define void @packuswb(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <32 x i16>, ptr %a, align 1
  %y = load <32 x i16>, ptr %b, align 1
  %r = call <64 x i8> @llvm.x86.avx512.packuswb.512(<32 x i16> %x, <32 x i16> %y)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @packuswb_narrow(ptr %out, ptr %a, ptr %b, ptr %c) #0 {
  %x = load <32 x i16>, ptr %a, align 1
  %y = load <32 x i16>, ptr %b, align 1
  %z = load <64 x i8>, ptr %c, align 1
  %r = call <64 x i8> @llvm.x86.avx512.packuswb.512(<32 x i16> %x, <32 x i16> %y)
  %m = mul <64 x i8> %r, %z
  store <64 x i8> %m, ptr %out, align 1
  ret void
}

define void @others(ptr %out, ptr %a, ptr %b) #0 {
  %bytes = load <64 x i8>, ptr %a, align 1
  %bytes2 = load <64 x i8>, ptr %b, align 1
  %sad = call <8 x i64> @llvm.x86.avx512.psad.bw.512(<64 x i8> %bytes, <64 x i8> %bytes2)
  %qwords = bitcast <64 x i8> %bytes2 to <8 x i64>
  %shifted = call <8 x i64> @llvm.x86.avx512.psllv.q.512(<8 x i64> %sad, <8 x i64> %qwords)
  %floats = bitcast <8 x i64> %shifted to <16 x float>
  %dwords = bitcast <64 x i8> %bytes to <16 x i32>
  %permuted = call <16 x float> @llvm.x86.avx512.vpermilvar.ps.512(<16 x float> %floats, <16 x i32> %dwords)
  %words = bitcast <16 x float> %permuted to <32 x i16>
  %words2 = bitcast <64 x i8> %bytes2 to <32 x i16>
  %rounded = call <32 x i16> @llvm.x86.avx512.pmul.hr.sw.512(<32 x i16> %words, <32 x i16> %words2)
  store <32 x i16> %rounded, ptr %out, align 1
  ret void
}

declare <64 x i8> @llvm.x86.avx512.pshuf.b.512(<64 x i8>, <64 x i8>)
declare <64 x i8> @llvm.x86.avx512.packuswb.512(<32 x i16>, <32 x i16>)
declare <8 x i64> @llvm.x86.avx512.psad.bw.512(<64 x i8>, <64 x i8>)
declare <8 x i64> @llvm.x86.avx512.psllv.q.512(<8 x i64>, <8 x i64>)
declare <16 x float> @llvm.x86.avx512.vpermilvar.ps.512(<16 x float>, <16 x i32>)
declare <32 x i16> @llvm.x86.avx512.pmul.hr.sw.512(<32 x i16>, <32 x i16>)

attributes #0 = { nounwind "min-legal-vector-width"="512" "target-cpu"="haswell" "target-features"="+avx,+avx2,+avx512bw,+avx512dq,+avx512f,+avx512vl,+bmi,+bmi2,+evex512" }
