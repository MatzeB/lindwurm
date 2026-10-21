; Min/max of vectors of an odd lane count where x86 has no instruction
; for them: a compare and a select, as for a power of two lanes
; (`_expanded_minmax()` in x86/isel/vector_legalize.py), whose mask
; splits along the widened data. Where x86 has the instruction, it stays.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <3 x i32> @llvm.smin.v3i32(<3 x i32>, <3 x i32>)
declare <5 x i16> @llvm.umax.v5i16(<5 x i16>, <5 x i16>)
declare <7 x i8> @llvm.smax.v7i8(<7 x i8>, <7 x i8>)
declare <3 x i32> @llvm.umin.v3i32(<3 x i32>, <3 x i32>)
declare <6 x i32> @llvm.smin.v6i32(<6 x i32>, <6 x i32>)
declare <5 x i32> @llvm.smax.v5i32(<5 x i32>, <5 x i32>)

; SSE2 has no dword min/max: pcmpgtd and a blend.
define void @smin_3xi32(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %s = call <3 x i32> @llvm.smin.v3i32(<3 x i32> %a, <3 x i32> %b)
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

; Unsigned words: sign bits flipped, pcmpgtw, a blend.
define void @umax_5xi16(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %s = call <5 x i16> @llvm.umax.v5i16(<5 x i16> %a, <5 x i16> %b)
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @smax_7xi8(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %s = call <7 x i8> @llvm.smax.v7i8(<7 x i8> %a, <7 x i8> %b)
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

; SSE4.1's pminud: no expansion.
define void @umin_3xi32_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %s = call <3 x i32> @llvm.umin.v3i32(<3 x i32> %a, <3 x i32> %b)
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @smin_6xi32(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <6 x i32>, ptr %p, align 1
  %b = load <6 x i32>, ptr %q, align 1
  %s = call <6 x i32> @llvm.smin.v6i32(<6 x i32> %a, <6 x i32> %b)
  store <6 x i32> %s, ptr %o, align 1
  ret void
}

; A <5 x i32> splits into four lanes and one; each piece expands.
define void @smax_5xi32(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i32>, ptr %p, align 1
  %b = load <5 x i32>, ptr %q, align 1
  %s = call <5 x i32> @llvm.smax.v5i32(<5 x i32> %a, <5 x i32> %b)
  store <5 x i32> %s, ptr %o, align 1
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64" }
attributes #1 = { nounwind "target-cpu"="x86-64-v2" }
