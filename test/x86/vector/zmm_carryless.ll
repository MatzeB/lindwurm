; 512-bit carry-less multiplication and ternary logic, as folly's
; crc32_hw_aligned_vpclmul512 folds 64 bytes per step: on a CPU that uses
; ZMM registers (Zen 4) one `vpclmulqdq` and `vpternlogq` of ZMM
; registers each, on one that prefers 256-bit vectors (Icelake-Server)
; two of YMM ones. A shuffle that keeps the low 128 bits and zeroes the
; rest is a VEX move of the XMM register.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64>, <8 x i64>, i8)
declare <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64>, <8 x i64>, <8 x i64>, i32)

; One folding step: the low and high products of the state with the
; constant, and both XORed into the next 64 bytes.
define void @fold_step(ptr %sp, ptr %kp, ptr %p, ptr %out) #0 {
  %state = load <8 x i64>, ptr %sp, align 64
  %k = load <8 x i64>, ptr %kp, align 64
  %next = load <8 x i64>, ptr %p, align 64
  %lo = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %state, <8 x i64> %k, i8 0)
  %hi = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %state, <8 x i64> %k, i8 17)
  %r = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %lo, <8 x i64> %hi, <8 x i64> %next, i32 150)
  store <8 x i64> %r, ptr %out, align 64
  ret void
}

define void @fold_step_ymm(ptr %sp, ptr %kp, ptr %p, ptr %out) #1 {
  %state = load <8 x i64>, ptr %sp, align 64
  %k = load <8 x i64>, ptr %kp, align 64
  %next = load <8 x i64>, ptr %p, align 64
  %lo = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %state, <8 x i64> %k, i8 0)
  %hi = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %state, <8 x i64> %k, i8 17)
  %r = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %lo, <8 x i64> %hi, <8 x i64> %next, i32 150)
  store <8 x i64> %r, ptr %out, align 64
  ret void
}

; The initial CRC in the low dword, the rest of the first block zero, as
; the kernel's start: the low 128 bits kept, zeros above.
define void @first_block(ptr %vp, ptr %kp, ptr %out) #0 {
  %v = load <16 x i32>, ptr %vp, align 64
  %k = load <8 x i64>, ptr %kp, align 64
  %low = shufflevector <16 x i32> %v, <16 x i32> <i32 poison, i32 poison, i32 poison, i32 poison, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0>, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31>
  %q = bitcast <16 x i32> %low to <8 x i64>
  %r = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %q, <8 x i64> %k, i8 0)
  store <8 x i64> %r, ptr %out, align 64
  ret void
}

attributes #0 = { nounwind "target-cpu"="znver4" "min-legal-vector-width"="512" }
attributes #1 = { nounwind "target-cpu"="icelake-server" "min-legal-vector-width"="256" }
