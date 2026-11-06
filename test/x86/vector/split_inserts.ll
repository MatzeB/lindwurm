; Inserts into vectors that vector legalization splits into 256-bit pieces:
; a 128-bit vector widened to the piece's width, a scalar inserted into its
; upper half, and shuffles of the pieces that skip or read the inserted lane.
; @gather_lanes is a round of ecbdes's des_encrypt: the splat of lane 0 for
; the first piece does not wait on the insert into lane 2, and the insert
; builds its half from nothing (vmovq, vinserti128) rather than from a zeroed
; upper half taken out and put back.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; The eight lanes of a DES round's table indices: u in four lanes, t in three,
; t rotated in the last.
define void @gather_lanes(ptr %out, ptr %in, i64 %x) #0 {
entry:
  %v = load <2 x i64>, ptr %in, align 8
  %i = insertelement <2 x i64> poison, i64 %x, i64 0
  %s = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %u = xor <2 x i64> %s, %v
  %t = extractelement <2 x i64> %u, i64 1
  %hi = lshr i64 %t, 4
  %lo = shl i64 %t, 28
  %r = add i64 %hi, %lo
  %w = shufflevector <2 x i64> %u, <2 x i64> poison, <8 x i32> <i32 0, i32 1, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison>
  %w2 = insertelement <8 x i64> %w, i64 %r, i64 2
  %lanes = shufflevector <8 x i64> %w2, <8 x i64> poison, <8 x i32> <i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 2>
  %shifted = lshr <8 x i64> %lanes, <i64 2, i64 10, i64 18, i64 26, i64 6, i64 14, i64 22, i64 26>
  %masked = and <8 x i64> %shifted, splat (i64 63)
  store <8 x i64> %masked, ptr %out, align 8
  ret void
}

; Two scalars into the upper half of a widened vector.
define void @upper_lanes(ptr %out, ptr %in, i64 %a, i64 %b) #0 {
entry:
  %v = load <2 x i64>, ptr %in, align 8
  %w = shufflevector <2 x i64> %v, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %w1 = insertelement <4 x i64> %w, i64 %a, i64 2
  %w2 = insertelement <4 x i64> %w1, i64 %b, i64 3
  %sum = add <4 x i64> %w2, %w2
  store <4 x i64> %sum, ptr %out, align 8
  ret void
}

; A scalar into each half of a widened vector.
define void @both_halves(ptr %out, ptr %in, i64 %a, i64 %b) #0 {
entry:
  %v = load <2 x i64>, ptr %in, align 8
  %w = shufflevector <2 x i64> %v, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 poison, i32 poison>
  %w1 = insertelement <4 x i64> %w, i64 %a, i64 1
  %w2 = insertelement <4 x i64> %w1, i64 %b, i64 2
  %sum = add <4 x i64> %w2, %w2
  store <4 x i64> %sum, ptr %out, align 8
  ret void
}

; A double into the upper half of a widened vector of doubles.
define void @upper_double(ptr %out, ptr %in, double %a) #0 {
entry:
  %v = load <2 x double>, ptr %in, align 8
  %w = shufflevector <2 x double> %v, <2 x double> poison, <4 x i32> <i32 0, i32 1, i32 poison, i32 poison>
  %w1 = insertelement <4 x double> %w, double %a, i64 2
  %sum = fadd <4 x double> %w1, %w1
  %keep = shufflevector <4 x double> %sum, <4 x double> poison, <3 x i32> <i32 0, i32 1, i32 2>
  store <3 x double> %keep, ptr %out, align 8
  ret void
}

; Splits whose first piece does read the inserted lane: lane 2 in all four
; lanes of the first piece, lane 0 in those of the second.
define void @reads_inserted(ptr %out, ptr %in, i64 %x) #0 {
entry:
  %v = load <2 x i64>, ptr %in, align 8
  %w = shufflevector <2 x i64> %v, <2 x i64> poison, <8 x i32> <i32 0, i32 1, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison>
  %w2 = insertelement <8 x i64> %w, i64 %x, i64 2
  %lanes = shufflevector <8 x i64> %w2, <8 x i64> poison, <8 x i32> <i32 2, i32 2, i32 2, i32 2, i32 0, i32 0, i32 0, i32 0>
  %sum = add <8 x i64> %lanes, %lanes
  store <8 x i64> %sum, ptr %out, align 8
  ret void
}

; A chain of inserts into eight lanes, stored whole and its low half read by
; a shuffle that reads none of the lanes the last four inserts set: the
; shuffle stays with the end of the chain, which is built as one, rather
; than reading the insert of lane 3 in its middle.
define void @chain_halves(ptr %out, ptr %low, ptr %in) #0 {
entry:
  %p1 = getelementptr inbounds i32, ptr %in, i64 1
  %p2 = getelementptr inbounds i32, ptr %in, i64 2
  %p3 = getelementptr inbounds i32, ptr %in, i64 3
  %p4 = getelementptr inbounds i32, ptr %in, i64 4
  %p5 = getelementptr inbounds i32, ptr %in, i64 5
  %p6 = getelementptr inbounds i32, ptr %in, i64 6
  %p7 = getelementptr inbounds i32, ptr %in, i64 7
  %a0 = load i32, ptr %in, align 4
  %a1 = load i32, ptr %p1, align 4
  %a2 = load i32, ptr %p2, align 4
  %a3 = load i32, ptr %p3, align 4
  %a4 = load i32, ptr %p4, align 4
  %a5 = load i32, ptr %p5, align 4
  %a6 = load i32, ptr %p6, align 4
  %a7 = load i32, ptr %p7, align 4
  %b0 = mul i32 %a0, 3
  %b1 = mul i32 %a1, 3
  %b2 = mul i32 %a2, 3
  %b3 = mul i32 %a3, 3
  %b4 = mul i32 %a4, 3
  %b5 = mul i32 %a5, 3
  %b6 = mul i32 %a6, 3
  %b7 = mul i32 %a7, 3
  %v0 = insertelement <8 x i32> poison, i32 %b0, i64 0
  %v1 = insertelement <8 x i32> %v0, i32 %b1, i64 1
  %v2 = insertelement <8 x i32> %v1, i32 %b2, i64 2
  %v3 = insertelement <8 x i32> %v2, i32 %b3, i64 3
  %v4 = insertelement <8 x i32> %v3, i32 %b4, i64 4
  %v5 = insertelement <8 x i32> %v4, i32 %b5, i64 5
  %v6 = insertelement <8 x i32> %v5, i32 %b6, i64 6
  %v7 = insertelement <8 x i32> %v6, i32 %b7, i64 7
  store <8 x i32> %v7, ptr %out, align 4
  %half = shufflevector <8 x i32> %v7, <8 x i32> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %twice = add <4 x i32> %half, %half
  store <4 x i32> %twice, ptr %low, align 4
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
