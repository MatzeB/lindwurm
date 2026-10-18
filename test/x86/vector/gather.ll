; Gathers on a CPU with fast AVX2 gathers, one function per form of
; doc/x86_vectors.md, "Gathers": the lane width, the index width, the mask
; and pass-through operands, and the address parts the pointers come from.
; gather_check.ll runs them all.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@table = dso_local global [256 x i32] zeroinitializer, align 16

; A column of a [16 x double] matrix, rows i, i+1, i+2, i+3 and four rows
; further: qword indices times the row size, one shared, the second
; gather's rows a displacement further (lu's loop): vgatherqpd.
define void @column(ptr %m, i64 %row, i64 %col, ptr %out) #0 {
  %first = insertelement <4 x i64> poison, i64 %row, i64 0
  %splat = shufflevector <4 x i64> %first, <4 x i64> poison, <4 x i32> zeroinitializer
  %rows = add <4 x i64> %splat, <i64 0, i64 1, i64 2, i64 3>
  %next = add <4 x i64> %rows, splat (i64 4)
  %p = getelementptr inbounds [16 x double], ptr %m, <4 x i64> %rows, i64 %col
  %q = getelementptr inbounds [16 x double], ptr %m, <4 x i64> %next, i64 %col
  %a = call <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr> %p, i32 8, <4 x i1> splat (i1 true), <4 x double> poison)
  %b = call <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr> %q, i32 8, <4 x i1> splat (i1 true), <4 x double> poison)
  %s = fadd <4 x double> %a, %b
  store <4 x double> %s, ptr %out, align 8
  ret void
}

; Table lookups with dword indices, sign-extended by the GEP (ReedSolomon):
; vpgatherdd from a global's address, scale 4.
define void @lookup(ptr %indices, ptr %out) #0 {
  %i = load <8 x i32>, ptr %indices, align 4
  %wide = sext <8 x i32> %i to <8 x i64>
  %p = getelementptr inbounds [256 x i32], ptr @table, i64 0, <8 x i64> %wide
  %v = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> %p, i32 4, <8 x i1> splat (i1 true), <8 x i32> poison)
  store <8 x i32> %v, ptr %out, align 4
  ret void
}

; Eight dwords at qword indices, and the next dword of each through a GEP
; of the pointer vector (loop_unroll): vpgatherqd, four lanes into an XMM
; register from a YMM index, twice, the second with displacement 4.
define void @strided(ptr %base, ptr %indices, ptr %out) #0 {
  %i = load <8 x i64>, ptr %indices, align 8
  %p = getelementptr inbounds i32, ptr %base, <8 x i64> %i
  %q = getelementptr i8, <8 x ptr> %p, i64 4
  %a = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> %p, i32 4, <8 x i1> splat (i1 true), <8 x i32> poison)
  %b = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> %q, i32 4, <8 x i1> splat (i1 true), <8 x i32> poison)
  %s = add <8 x i32> %a, %b
  store <8 x i32> %s, ptr %out, align 4
  ret void
}

; Floats at dword indices: vgatherdps.
define void @floats(ptr %base, ptr %indices, ptr %out) #0 {
  %i = load <8 x i32>, ptr %indices, align 4
  %p = getelementptr inbounds float, ptr %base, <8 x i32> %i
  %v = call <8 x float> @llvm.masked.gather.v8f32.v8p0(<8 x ptr> %p, i32 4, <8 x i1> splat (i1 true), <8 x float> poison)
  store <8 x float> %v, ptr %out, align 4
  ret void
}

; Doubles at dword indices: vgatherdpd, four lanes from an XMM index.
define void @doubles(ptr %base, ptr %indices, ptr %out) #0 {
  %i = load <4 x i32>, ptr %indices, align 4
  %p = getelementptr inbounds double, ptr %base, <4 x i32> %i
  %v = call <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr> %p, i32 8, <4 x i1> splat (i1 true), <4 x double> poison)
  store <4 x double> %v, ptr %out, align 8
  ret void
}

; Two floats at qword indices: vgatherqps into the low half of an XMM
; register.
define void @two_floats(ptr %base, ptr %indices, ptr %out) #0 {
  %i = load <2 x i64>, ptr %indices, align 8
  %p = getelementptr inbounds float, ptr %base, <2 x i64> %i
  %v = call <2 x float> @llvm.masked.gather.v2f32.v2p0(<2 x ptr> %p, i32 4, <2 x i1> splat (i1 true), <2 x float> poison)
  store <2 x float> %v, ptr %out, align 4
  ret void
}

; Two floats at dword indices: vgatherdps of four lanes, the mask clear in
; the two the index does not have.
define void @two_floats_dword(ptr %base, ptr %indices, ptr %out) #0 {
  %i = load <2 x i32>, ptr %indices, align 4
  %p = getelementptr inbounds float, ptr %base, <2 x i32> %i
  %v = call <2 x float> @llvm.masked.gather.v2f32.v2p0(<2 x ptr> %p, i32 4, <2 x i1> splat (i1 true), <2 x float> poison)
  store <2 x float> %v, ptr %out, align 4
  ret void
}

; Qwords at qword indices scaled by 8, and at dword indices scaled by 8:
; vpgatherqq and vpgatherdq.
define void @qwords(ptr %base, ptr %indices, ptr %narrow, ptr %out) #0 {
  %i = load <4 x i64>, ptr %indices, align 8
  %p = getelementptr inbounds i64, ptr %base, <4 x i64> %i
  %a = call <4 x i64> @llvm.masked.gather.v4i64.v4p0(<4 x ptr> %p, i32 8, <4 x i1> splat (i1 true), <4 x i64> poison)
  store <4 x i64> %a, ptr %out, align 8
  %j = load <2 x i32>, ptr %narrow, align 4
  %q = getelementptr inbounds i64, ptr %base, <2 x i32> %j
  %b = call <2 x i64> @llvm.masked.gather.v2i64.v2p0(<2 x ptr> %q, i32 8, <2 x i1> splat (i1 true), <2 x i64> poison)
  %o = getelementptr inbounds i8, ptr %out, i64 32
  store <2 x i64> %b, ptr %o, align 8
  ret void
}

; A constant mask: lane 1 is not loaded and keeps the pass-through value.
define void @masked(ptr %base, ptr %indices, ptr %out) #0 {
  %i = load <4 x i32>, ptr %indices, align 4
  %p = getelementptr inbounds i32, ptr %base, <4 x i32> %i
  %v = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> <i1 true, i1 false, i1 true, i1 true>, <4 x i32> splat (i32 -7))
  store <4 x i32> %v, ptr %out, align 4
  ret void
}

; Pointers that are no GEP of one base: the index is the pointers
; themselves, with no base register.
define void @pointers(ptr %pointers, ptr %out) #0 {
  %p = load <4 x ptr>, ptr %pointers, align 8
  %v = call <4 x i64> @llvm.masked.gather.v4i64.v4p0(<4 x ptr> %p, i32 8, <4 x i1> splat (i1 true), <4 x i64> poison)
  store <4 x i64> %v, ptr %out, align 8
  ret void
}

; A variable mask: the compare's dword lanes are the mask, their sign bits
; say which lanes load (vpgatherdd), and the zero pass-through stays where
; they are clear.
define void @variable_mask(ptr %base, ptr %indices, ptr %out) #0 {
  %i = load <4 x i32>, ptr %indices, align 4
  %mask = icmp sgt <4 x i32> %i, splat (i32 -1)
  %p = getelementptr inbounds i32, ptr %base, <4 x i32> %i
  %v = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> %mask, <4 x i32> zeroinitializer)
  store <4 x i32> %v, ptr %out, align 4
  ret void
}

; ReedSolomon's encoder: a table lookup where a key is not -1, the last
; lane off whatever the key, a pass-through of zeros with a poison lane.
define void @lookup_where(ptr %keys, ptr %indices, ptr %out) #0 {
  %k = load <8 x i32>, ptr %keys, align 4
  %valid = icmp ne <8 x i32> %k, splat (i32 -1)
  %mask = insertelement <8 x i1> %valid, i1 false, i64 7
  %i = load <8 x i32>, ptr %indices, align 4
  %wide = sext <8 x i32> %i to <8 x i64>
  %p = getelementptr inbounds [256 x i32], ptr @table, i64 0, <8 x i64> %wide
  %v = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> %p, i32 4, <8 x i1> %mask, <8 x i32> <i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 poison>)
  store <8 x i32> %v, ptr %out, align 4
  ret void
}

; Floats where a float compare holds, the old values elsewhere: the
; pass-through is the destination's start, no blend needed (vgatherdps).
define void @floats_where(ptr %base, ptr %indices, ptr %limits, ptr %out) #0 {
  %i = load <8 x i32>, ptr %indices, align 4
  %l = load <8 x float>, ptr %limits, align 4
  %old = load <8 x float>, ptr %out, align 4
  %mask = fcmp olt <8 x float> %l, %old
  %p = getelementptr inbounds float, ptr %base, <8 x i32> %i
  %v = call <8 x float> @llvm.masked.gather.v8f32.v8p0(<8 x ptr> %p, i32 4, <8 x i1> %mask, <8 x float> %old)
  store <8 x float> %v, ptr %out, align 4
  ret void
}

; Two floats at dword indices under a variable mask: the form gathers four
; lanes, so `vmovq` clears the mask's other two.
define void @two_floats_where(ptr %base, ptr %indices, ptr %out) #0 {
  %i = load <2 x i32>, ptr %indices, align 4
  %mask = icmp slt <2 x i32> %i, splat (i32 64)
  %p = getelementptr inbounds float, ptr %base, <2 x i32> %i
  %v = call <2 x float> @llvm.masked.gather.v2f32.v2p0(<2 x ptr> %p, i32 4, <2 x i1> %mask, <2 x float> splat (float 1.5))
  store <2 x float> %v, ptr %out, align 4
  ret void
}

; Eight dwords at qword indices under a dword compare's mask: chunks of
; four lanes, the mask's halves with them (vpgatherqd).
define void @strided_where(ptr %base, ptr %indices, ptr %keys, ptr %out) #0 {
  %i = load <8 x i64>, ptr %indices, align 8
  %k = load <8 x i32>, ptr %keys, align 4
  %mask = icmp ugt <8 x i32> %k, splat (i32 100)
  %p = getelementptr inbounds i32, ptr %base, <8 x i64> %i
  %v = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> %p, i32 4, <8 x i1> %mask, <8 x i32> %k)
  store <8 x i32> %v, ptr %out, align 4
  ret void
}

; Without fast gathers, the generic x86-64 CPU expands the gather.
define void @expanded(ptr %base, ptr %indices, ptr %out) {
  %i = load <4 x i32>, ptr %indices, align 4
  %p = getelementptr inbounds i32, ptr %base, <4 x i32> %i
  %v = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  store <4 x i32> %v, ptr %out, align 4
  ret void
}

declare <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr>, i32, <4 x i1>, <4 x double>)
declare <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr>, i32, <8 x i1>, <8 x i32>)
declare <8 x float> @llvm.masked.gather.v8f32.v8p0(<8 x ptr>, i32, <8 x i1>, <8 x float>)
declare <2 x float> @llvm.masked.gather.v2f32.v2p0(<2 x ptr>, i32, <2 x i1>, <2 x float>)
declare <4 x i64> @llvm.masked.gather.v4i64.v4p0(<4 x ptr>, i32, <4 x i1>, <4 x i64>)
declare <2 x i64> @llvm.masked.gather.v2i64.v2p0(<2 x ptr>, i32, <2 x i1>, <2 x i64>)
declare <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr>, i32, <4 x i1>, <4 x i32>)

attributes #0 = { "target-cpu"="skylake" }
