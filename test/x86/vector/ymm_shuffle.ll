; Shuffles of 256-bit vectors with AVX2, as the loop vectorizer writes them
; (TSVC s128, s254, s116, ReedSolomon, loop_unroll, PAQ8p). Pointers carry
; the vectors: the calling convention has no 256-bit arguments yet.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; s128: the even lanes of eight doubles.
define void @even_v4f64(ptr %p, ptr %q) #0 {
  %v = load <8 x double>, ptr %p, align 8
  %s = shufflevector <8 x double> %v, <8 x double> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  store <4 x double> %s, ptr %q, align 8
  ret void
}

define void @odd_v4f64(ptr %p, ptr %q) #0 {
  %v = load <8 x double>, ptr %p, align 8
  %s = shufflevector <8 x double> %v, <8 x double> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  store <4 x double> %s, ptr %q, align 8
  ret void
}

; loop_unroll: the even and odd lanes of sixteen i32.
define void @even_v8i32(ptr %p, ptr %q) #0 {
  %v = load <16 x i32>, ptr %p, align 4
  %s = shufflevector <16 x i32> %v, <16 x i32> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  store <8 x i32> %s, ptr %q, align 4
  ret void
}

define void @odd_v8i32(ptr %p, ptr %q) #0 {
  %v = load <16 x i32>, ptr %p, align 4
  %s = shufflevector <16 x i32> %v, <16 x i32> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %a = add <8 x i32> %s, %s
  store <8 x i32> %a, ptr %q, align 4
  ret void
}

define void @odd_v8f32(ptr %p, ptr %q) #0 {
  %v = load <16 x float>, ptr %p, align 4
  %s = shufflevector <16 x float> %v, <16 x float> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  store <8 x float> %s, ptr %q, align 4
  ret void
}

; s254: the last lane of one vector and the first three of the next.
define void @funnel_v4f64(ptr %p, ptr %q) #0 {
  %a = load <4 x double>, ptr %p, align 32
  %r = getelementptr inbounds i8, ptr %p, i64 32
  %b = load <4 x double>, ptr %r, align 32
  %s = shufflevector <4 x double> %a, <4 x double> %b, <4 x i32> <i32 3, i32 4, i32 5, i32 6>
  %t = fadd <4 x double> %s, %b
  store <4 x double> %t, ptr %q, align 32
  ret void
}

define void @funnel_v8i32(ptr %p, ptr %q) #0 {
  %a = load <8 x i32>, ptr %p, align 32
  %r = getelementptr inbounds i8, ptr %p, i64 32
  %b = load <8 x i32>, ptr %r, align 32
  %s = shufflevector <8 x i32> %a, <8 x i32> %b, <8 x i32> <i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14>
  %t = add <8 x i32> %s, %b
  store <8 x i32> %t, ptr %q, align 32
  ret void
}

; s116: lanes moved up by one, a scalar into the first.
define void @shift_v4f64(ptr %p, ptr %q, double %x) #0 {
  %a = load <4 x double>, ptr %p, align 8
  %s = shufflevector <4 x double> %a, <4 x double> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %i = insertelement <4 x double> %s, double %x, i64 0
  %t = fmul <4 x double> %i, %a
  store <4 x double> %t, ptr %q, align 8
  ret void
}

; ReedSolomon: lanes reversed.
define void @reverse_v8i32(ptr %p, ptr %q) #0 {
  %a = load <8 x i32>, ptr %p, align 4
  %s = shufflevector <8 x i32> %a, <8 x i32> poison, <8 x i32> <i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  %t = xor <8 x i32> %s, %a
  store <8 x i32> %t, ptr %q, align 4
  ret void
}

define void @reverse_v4i64(ptr %p, ptr %q) #0 {
  %a = load <4 x i64>, ptr %p, align 8
  %s = shufflevector <4 x i64> %a, <4 x i64> poison, <4 x i32> <i32 3, i32 2, i32 1, i32 0>
  %t = add <4 x i64> %s, %a
  store <4 x i64> %t, ptr %q, align 8
  ret void
}

; The halves swapped, and the low halves of two vectors put together.
define void @swap_halves_v8f32(ptr %p, ptr %q) #0 {
  %a = load <8 x float>, ptr %p, align 4
  %s = shufflevector <8 x float> %a, <8 x float> poison, <8 x i32> <i32 4, i32 5, i32 6, i32 7, i32 0, i32 1, i32 2, i32 3>
  %t = fadd <8 x float> %s, %a
  store <8 x float> %t, ptr %q, align 4
  ret void
}

define void @low_halves_v4i64(ptr %p, ptr %q) #0 {
  %a = load <4 x i64>, ptr %p, align 8
  %r = getelementptr inbounds i8, ptr %p, i64 32
  %b = load <4 x i64>, ptr %r, align 8
  %s = shufflevector <4 x i64> %a, <4 x i64> %b, <4 x i32> <i32 0, i32 1, i32 4, i32 5>
  %t = add <4 x i64> %s, %b
  store <4 x i64> %t, ptr %q, align 8
  ret void
}

; Interleaving the low halves of two vectors (the inverse of even/odd).
define void @interleave_v4f64(ptr %p, ptr %q) #0 {
  %a = load <4 x double>, ptr %p, align 8
  %r = getelementptr inbounds i8, ptr %p, i64 32
  %b = load <4 x double>, ptr %r, align 8
  %s = shufflevector <4 x double> %a, <4 x double> %b, <4 x i32> <i32 0, i32 4, i32 1, i32 5>
  %t = fadd <4 x double> %s, %b
  store <4 x double> %t, ptr %q, align 8
  ret void
}

; A lane of each half repeated within it: in-lane, `vpermilps`/`vpshufd`.
define void @in_lane_v8i32(ptr %p, ptr %q) #0 {
  %a = load <8 x i32>, ptr %p, align 4
  %s = shufflevector <8 x i32> %a, <8 x i32> poison, <8 x i32> <i32 1, i32 0, i32 3, i32 2, i32 5, i32 4, i32 7, i32 6>
  %t = add <8 x i32> %s, %a
  store <8 x i32> %t, ptr %q, align 4
  ret void
}

; puzzle: qword lanes truncated to dwords, the even dwords of both vectors.
define void @trunc_v8i64(ptr %p, ptr %q) #0 {
  %a = load <8 x i64>, ptr %p, align 8
  %t = trunc <8 x i64> %a to <8 x i32>
  %s = add <8 x i32> %t, splat (i32 1)
  store <8 x i32> %s, ptr %q, align 4
  ret void
}

define void @trunc_v4i64(ptr %p, ptr %q) #0 {
  %a = load <4 x i64>, ptr %p, align 8
  %t = trunc <4 x i64> %a to <4 x i32>
  store <4 x i32> %t, ptr %q, align 4
  ret void
}

; puzzle: sums of qword lanes only truncated: the truncation goes first and
; the sums are dwords.
define void @trunc_sum_v8i64(ptr %p, ptr %q) #0 {
  %a = load <8 x i64>, ptr %p, align 8
  %s = add <8 x i64> %a, splat (i64 4294967297)
  %t = trunc <8 x i64> %s to <8 x i32>
  %u = trunc <8 x i64> %s to <8 x i32>
  %m = mul <8 x i32> %t, %u
  store <8 x i32> %m, ptr %q, align 4
  ret void
}

; s128: lanes stored one by one, lane 1 of each half by vmovhps.
define void @lanes_v4f64(ptr %p, ptr %q) #0 {
  %a = load <4 x double>, ptr %p, align 8
  %b = fadd <4 x double> %a, %a
  %e0 = extractelement <4 x double> %b, i64 0
  %e1 = extractelement <4 x double> %b, i64 1
  %e2 = extractelement <4 x double> %b, i64 2
  %e3 = extractelement <4 x double> %b, i64 3
  %q1 = getelementptr inbounds i8, ptr %q, i64 8
  %q2 = getelementptr inbounds i8, ptr %q, i64 16
  %q3 = getelementptr inbounds i8, ptr %q, i64 24
  store double %e0, ptr %q3, align 8
  store double %e1, ptr %q2, align 8
  store double %e2, ptr %q1, align 8
  store double %e3, ptr %q, align 8
  ret void
}

define void @lane_v2i64(ptr %p, ptr %q) #0 {
  %a = load <2 x i64>, ptr %p, align 8
  %b = add <2 x i64> %a, %a
  %e = extractelement <2 x i64> %b, i64 1
  store i64 %e, ptr %q, align 8
  ret void
}

; s293: lane 0 of a 128-bit vector in all eight lanes, one vbroadcastss
; (from memory here). When it was two 128-bit splats, the one that became
; the low half of the YMM value (x86_combine) must not merge with the other
; in CSE.
define void @splat_v8f32(ptr %p, ptr %q) #0 {
  %v = load <4 x float>, ptr %p, align 16
  %s = shufflevector <4 x float> %v, <4 x float> poison, <8 x i32> zeroinitializer
  store <8 x float> %s, ptr %q, align 4
  %r = getelementptr inbounds i8, ptr %q, i64 32
  store <8 x float> %s, ptr %r, align 4
  ret void
}

; ecbdes (des_encrypt): lane 0 of a vector whose lane 2 a scalar was
; inserted into, in all four lanes. The broadcast of an inserted scalar
; applies only to an insert into lane 0; the splat reads past this one
; (R_SKIP_UNREAD_INSERTS), and the scalar's load goes. Lane 0 of the
; widened 128-bit vector in all lanes is vpbroadcastq from its XMM register.
define void @splat_after_insert_v4i64(ptr %p, ptr %q) #0 {
  %v = load <2 x i64>, ptr %p, align 8
  %a = getelementptr inbounds i8, ptr %p, i64 16
  %x = load i64, ptr %a, align 8
  %w = shufflevector <2 x i64> %v, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 poison, i32 poison>
  %i = insertelement <4 x i64> %w, i64 %x, i64 2
  %s = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  store <4 x i64> %s, ptr %q, align 8
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
