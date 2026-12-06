; A CRC-like fold with AVX-512F and VPCLMULQDQ but no BW, DQ or VL.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64>, <8 x i64>, i8 immarg)
declare <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64>, <8 x i64>, <8 x i64>, i32 immarg)
declare <16 x i32> @llvm.x86.avx512.pternlog.d.512(<16 x i32>, <16 x i32>, <16 x i32>, i32 immarg)

define void @fold_foundation(ptr %out, ptr %input, ptr %key) #0 {
  %data = load <8 x i64>, ptr %input, align 64
  %factor = load <8 x i64>, ptr %key, align 64
  %incoming = load <8 x i64>, ptr %out, align 64
  %product = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %data, <8 x i64> %factor, i8 17)
  %result = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %data, <8 x i64> %product, <8 x i64> %incoming, i32 150)
  store <8 x i64> %result, ptr %out, align 64
  ret void
}

; A required width overrides the preference on a CPU that has VL.
define void @required_width(ptr %out, ptr %input, ptr %mask) #1 {
  %a = load <16 x i32>, ptr %input, align 64
  %b = load <16 x i32>, ptr %out, align 64
  %c = load <16 x i32>, ptr %mask, align 64
  %r = call <16 x i32> @llvm.x86.avx512.pternlog.d.512(<16 x i32> %a, <16 x i32> %b, <16 x i32> %c, i32 202)
  store <16 x i32> %r, ptr %out, align 64
  ret void
}

; DQ is unnecessary for bitwise logic or for full-width shifts.
define void @logical_shift(ptr %out, ptr %input, ptr %counts) #0 {
  %a = load <8 x i64>, ptr %input, align 64
  %b = load <8 x i64>, ptr %counts, align 64
  %c = load <8 x i64>, ptr %out, align 64
  %shifted = ashr <8 x i64> %a, %b
  %r = xor <8 x i64> %shifted, %c
  store <8 x i64> %r, ptr %out, align 64
  ret void
}

; The multiply needs DQ, so this graph uses narrower pieces.
define void @qword_multiply(ptr %out, ptr %input) #0 {
  %a = load <8 x i64>, ptr %input, align 64
  %b = load <8 x i64>, ptr %out, align 64
  %r = mul <8 x i64> %a, %b
  store <8 x i64> %r, ptr %out, align 64
  ret void
}

; A word sum needs BW, so this graph uses narrower pieces.
define void @word_sum(ptr %out, ptr %input) #0 {
  %a = load <32 x i16>, ptr %input, align 64
  %b = load <32 x i16>, ptr %out, align 64
  %r = add <32 x i16> %a, %b
  store <32 x i16> %r, ptr %out, align 64
  ret void
}

attributes #0 = { nounwind "target-cpu"="haswell" "tune-cpu"="znver4" "target-features"="+avx512f,+evex512,+vpclmulqdq" "min-legal-vector-width"="512" }
attributes #1 = { nounwind "target-cpu"="icelake-server" "min-legal-vector-width"="512" }
