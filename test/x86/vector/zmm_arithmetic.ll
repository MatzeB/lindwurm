; Lane-wise arithmetic, memory and constants of 512-bit vectors in ZMM
; registers on a CPU that uses them (Zen 4), and the YMM halves where the
; CPU prefers 256-bit vectors or an operation has no ZMM form here.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <8 x double> @llvm.fmuladd.v8f64(<8 x double>, <8 x double>, <8 x double>)
declare <16 x float> @llvm.sqrt.v16f32(<16 x float>)
declare <16 x float> @llvm.fabs.v16f32(<16 x float>)
declare void @clobber()

; IRSmk's rmatmult3: a product and multiply-adds of loaded vectors.
define void @fma_chain(ptr %a, ptr %b, ptr %c, ptr %d, ptr %out) #0 {
  %va = load <8 x double>, ptr %a, align 8
  %vb = load <8 x double>, ptr %b, align 8
  %vc = load <8 x double>, ptr %c, align 8
  %vd = load <8 x double>, ptr %d, align 8
  %p = fmul <8 x double> %va, %vb
  %s = call <8 x double> @llvm.fmuladd.v8f64(<8 x double> %vc, <8 x double> %vd, <8 x double> %p)
  store <8 x double> %s, ptr %out, align 8
  ret void
}

define void @integers(ptr %p, ptr %q, ptr %out) #0 {
  %a = load <16 x i32>, ptr %p, align 4
  %b = load <16 x i32>, ptr %q, align 4
  %sum = add <16 x i32> %a, %b
  %prod = mul <16 x i32> %sum, %a
  %diff = sub <16 x i32> %prod, <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16>
  store <16 x i32> %diff, ptr %out, align 4
  %qa = bitcast <16 x i32> %a to <8 x i64>
  %qb = bitcast <16 x i32> %b to <8 x i64>
  %qp = mul <8 x i64> %qa, %qb
  %qx = xor <8 x i64> %qp, %qa
  %qo = or <8 x i64> %qx, %qb
  %qn = and <8 x i64> %qo, <i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1>
  %out1 = getelementptr i8, ptr %out, i64 64
  store <8 x i64> %qn, ptr %out1, align 8
  %wa = bitcast <16 x i32> %a to <32 x i16>
  %wb = bitcast <16 x i32> %b to <32 x i16>
  %wp = mul <32 x i16> %wa, %wb
  %out2 = getelementptr i8, ptr %out, i64 128
  store <32 x i16> %wp, ptr %out2, align 2
  ret void
}

define void @floats(ptr %p, ptr %q, ptr %out) #0 {
  %a = load <16 x float>, ptr %p, align 4
  %b = load <16 x float>, ptr %q, align 4
  %sum = fadd <16 x float> %a, %b
  %diff = fsub <16 x float> %sum, %b
  %quot = fdiv <16 x float> %diff, %a
  %neg = fneg <16 x float> %quot
  %abs = call <16 x float> @llvm.fabs.v16f32(<16 x float> %neg)
  %root = call <16 x float> @llvm.sqrt.v16f32(<16 x float> %abs)
  %zero = fmul <16 x float> %root, zeroinitializer
  store <16 x float> %zero, ptr %out, align 4
  ret void
}

; Values live across a call, which clobbers every vector register, and
; more of them than there are ZMM registers: spills and reloads of 64 bytes.
define void @spills(ptr %p, ptr %out) #0 {
  %v0 = load <8 x double>, ptr %p, align 8
  %g1 = getelementptr <8 x double>, ptr %p, i64 1
  %v1 = load <8 x double>, ptr %g1, align 8
  %g2 = getelementptr <8 x double>, ptr %p, i64 2
  %v2 = load <8 x double>, ptr %g2, align 8
  call void @clobber()
  %s0 = fadd <8 x double> %v0, %v1
  %s1 = fadd <8 x double> %s0, %v2
  store <8 x double> %s1, ptr %out, align 8
  ret void
}

; The same chain on a CPU that prefers 256-bit vectors: YMM halves.
define void @fma_chain_prefer256(ptr %a, ptr %b, ptr %c, ptr %d, ptr %out) #1 {
  %va = load <8 x double>, ptr %a, align 8
  %vb = load <8 x double>, ptr %b, align 8
  %vc = load <8 x double>, ptr %c, align 8
  %vd = load <8 x double>, ptr %d, align 8
  %p = fmul <8 x double> %va, %vb
  %s = call <8 x double> @llvm.fmuladd.v8f64(<8 x double> %vc, <8 x double> %vd, <8 x double> %p)
  store <8 x double> %s, ptr %out, align 8
  ret void
}

; A shuffle that moves lanes across the halves of one vector: `vpermpd`
; with the lane indices from a constant.
define void @reversed(ptr %a, ptr %b, ptr %out) #0 {
  %va = load <8 x double>, ptr %a, align 8
  %vb = load <8 x double>, ptr %b, align 8
  %s = fadd <8 x double> %va, %vb
  %r = shufflevector <8 x double> %s, <8 x double> poison, <8 x i32> <i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  store <8 x double> %r, ptr %out, align 8
  ret void
}

; Lanes put together from scalars, 128 bits at a time.
define void @from_scalars(i64 %a, i64 %b, i64 %c, ptr %p, ptr %out) #0 {
  %v0 = insertelement <8 x i64> poison, i64 %a, i64 0
  %v1 = insertelement <8 x i64> %v0, i64 %b, i64 3
  %v2 = insertelement <8 x i64> %v1, i64 %c, i64 7
  %w = load <8 x i64>, ptr %p, align 8
  %s = add <8 x i64> %v2, %w
  store <8 x i64> %s, ptr %out, align 8
  ret void
}

; A blend under a mask that no compare makes: the logic itself.
define void @bit_select(ptr %m, ptr %a, ptr %b, ptr %out) #0 {
  %vm = load <8 x i64>, ptr %m, align 8
  %va = load <8 x i64>, ptr %a, align 8
  %vb = load <8 x i64>, ptr %b, align 8
  %t = and <8 x i64> %vm, %va
  %n = xor <8 x i64> %vm, <i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1>
  %f = and <8 x i64> %n, %vb
  %r = or <8 x i64> %t, %f
  store <8 x i64> %r, ptr %out, align 8
  ret void
}

; A scalar in lane 0 of zeros, read after a call: the move into the XMM
; register waits until then.
define void @start_across_call(ptr %p, i32 %x, ptr %out) #0 {
  %start = insertelement <16 x i32> zeroinitializer, i32 %x, i64 0
  call void @clobber()
  %v = load <16 x i32>, ptr %p, align 4
  %s = add <16 x i32> %start, %v
  store <16 x i32> %s, ptr %out, align 4
  ret void
}

; An extension of 64 bytes: its chunks are the 128-bit parts of a ZMM
; register, which vector legalization takes apart.
define void @byte_quarters(ptr %p, ptr %out) #0 {
  %v = load <64 x i8>, ptr %p, align 1
  %a = add <64 x i8> %v, %v
  %e = zext <64 x i8> %a to <64 x i32>
  store <64 x i32> %e, ptr %out, align 4
  ret void
}

; A reversal of 1024 bits: the ZMM shuffle rules take 512 bits only, so its
; graph keeps YMM pieces, four `vpermd`.
define void @reversed_wide(ptr %p, ptr %out) #0 {
  %v = load <32 x i32>, ptr %p, align 4
  %r = shufflevector <32 x i32> %v, <32 x i32> poison, <32 x i32> <i32 31, i32 30, i32 29, i32 28, i32 27, i32 26, i32 25, i32 24, i32 23, i32 22, i32 21, i32 20, i32 19, i32 18, i32 17, i32 16, i32 15, i32 14, i32 13, i32 12, i32 11, i32 10, i32 9, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  store <32 x i32> %r, ptr %out, align 4
  ret void
}

attributes #0 = { nounwind "target-cpu"="znver4" }
attributes #1 = { nounwind "min-legal-vector-width"="0" "target-cpu"="skylake-avx512" }
