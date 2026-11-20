; AES-NI: llvm.x86.aesni.* as clang's _mm_aes*_si128 call them, for SSE
; (AESENC and its kin), AVX (the VEX forms) and VAES's 256-bit rounds. Each
; does FIPS-197's AES-128: the key schedule by AESKEYGENASSIST with every
; round constant, encryption by AESENC/AESENCLAST, the decryption schedule
; by AESIMC and decryption by AESDEC/AESDECLAST. Round keys are loaded:
; a load only the call reads is the memory operand, aligned for SSE.
; aes_check.ll runs them against FIPS-197 Appendix C.1. The rounds are
; unrolled, as clang unrolls them.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @expand_key_sse(ptr %keys, <2 x i64> %key) #0 {
  store <2 x i64> %key, ptr %keys, align 16
  %t1 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %key, i8 1)
  %t1.d = bitcast <2 x i64> %t1 to <4 x i32>
  %w1 = shufflevector <4 x i32> %t1.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k1.0 = bitcast <2 x i64> %key to <4 x i32>
  %k1.s0 = shufflevector <4 x i32> %k1.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k1.1 = xor <4 x i32> %k1.0, %k1.s0
  %k1.s1 = shufflevector <4 x i32> %k1.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k1.2 = xor <4 x i32> %k1.1, %k1.s1
  %k1.s2 = shufflevector <4 x i32> %k1.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k1.3 = xor <4 x i32> %k1.2, %k1.s2
  %k1.x = xor <4 x i32> %k1.3, %w1
  %k1 = bitcast <4 x i32> %k1.x to <2 x i64>
  %p1 = getelementptr <2 x i64>, ptr %keys, i64 1
  store <2 x i64> %k1, ptr %p1, align 16
  %t2 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k1, i8 2)
  %t2.d = bitcast <2 x i64> %t2 to <4 x i32>
  %w2 = shufflevector <4 x i32> %t2.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k2.0 = bitcast <2 x i64> %k1 to <4 x i32>
  %k2.s0 = shufflevector <4 x i32> %k2.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k2.1 = xor <4 x i32> %k2.0, %k2.s0
  %k2.s1 = shufflevector <4 x i32> %k2.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k2.2 = xor <4 x i32> %k2.1, %k2.s1
  %k2.s2 = shufflevector <4 x i32> %k2.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k2.3 = xor <4 x i32> %k2.2, %k2.s2
  %k2.x = xor <4 x i32> %k2.3, %w2
  %k2 = bitcast <4 x i32> %k2.x to <2 x i64>
  %p2 = getelementptr <2 x i64>, ptr %keys, i64 2
  store <2 x i64> %k2, ptr %p2, align 16
  %t3 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k2, i8 4)
  %t3.d = bitcast <2 x i64> %t3 to <4 x i32>
  %w3 = shufflevector <4 x i32> %t3.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k3.0 = bitcast <2 x i64> %k2 to <4 x i32>
  %k3.s0 = shufflevector <4 x i32> %k3.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k3.1 = xor <4 x i32> %k3.0, %k3.s0
  %k3.s1 = shufflevector <4 x i32> %k3.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k3.2 = xor <4 x i32> %k3.1, %k3.s1
  %k3.s2 = shufflevector <4 x i32> %k3.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k3.3 = xor <4 x i32> %k3.2, %k3.s2
  %k3.x = xor <4 x i32> %k3.3, %w3
  %k3 = bitcast <4 x i32> %k3.x to <2 x i64>
  %p3 = getelementptr <2 x i64>, ptr %keys, i64 3
  store <2 x i64> %k3, ptr %p3, align 16
  %t4 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k3, i8 8)
  %t4.d = bitcast <2 x i64> %t4 to <4 x i32>
  %w4 = shufflevector <4 x i32> %t4.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k4.0 = bitcast <2 x i64> %k3 to <4 x i32>
  %k4.s0 = shufflevector <4 x i32> %k4.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k4.1 = xor <4 x i32> %k4.0, %k4.s0
  %k4.s1 = shufflevector <4 x i32> %k4.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k4.2 = xor <4 x i32> %k4.1, %k4.s1
  %k4.s2 = shufflevector <4 x i32> %k4.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k4.3 = xor <4 x i32> %k4.2, %k4.s2
  %k4.x = xor <4 x i32> %k4.3, %w4
  %k4 = bitcast <4 x i32> %k4.x to <2 x i64>
  %p4 = getelementptr <2 x i64>, ptr %keys, i64 4
  store <2 x i64> %k4, ptr %p4, align 16
  %t5 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k4, i8 16)
  %t5.d = bitcast <2 x i64> %t5 to <4 x i32>
  %w5 = shufflevector <4 x i32> %t5.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k5.0 = bitcast <2 x i64> %k4 to <4 x i32>
  %k5.s0 = shufflevector <4 x i32> %k5.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k5.1 = xor <4 x i32> %k5.0, %k5.s0
  %k5.s1 = shufflevector <4 x i32> %k5.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k5.2 = xor <4 x i32> %k5.1, %k5.s1
  %k5.s2 = shufflevector <4 x i32> %k5.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k5.3 = xor <4 x i32> %k5.2, %k5.s2
  %k5.x = xor <4 x i32> %k5.3, %w5
  %k5 = bitcast <4 x i32> %k5.x to <2 x i64>
  %p5 = getelementptr <2 x i64>, ptr %keys, i64 5
  store <2 x i64> %k5, ptr %p5, align 16
  %t6 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k5, i8 32)
  %t6.d = bitcast <2 x i64> %t6 to <4 x i32>
  %w6 = shufflevector <4 x i32> %t6.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k6.0 = bitcast <2 x i64> %k5 to <4 x i32>
  %k6.s0 = shufflevector <4 x i32> %k6.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k6.1 = xor <4 x i32> %k6.0, %k6.s0
  %k6.s1 = shufflevector <4 x i32> %k6.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k6.2 = xor <4 x i32> %k6.1, %k6.s1
  %k6.s2 = shufflevector <4 x i32> %k6.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k6.3 = xor <4 x i32> %k6.2, %k6.s2
  %k6.x = xor <4 x i32> %k6.3, %w6
  %k6 = bitcast <4 x i32> %k6.x to <2 x i64>
  %p6 = getelementptr <2 x i64>, ptr %keys, i64 6
  store <2 x i64> %k6, ptr %p6, align 16
  %t7 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k6, i8 64)
  %t7.d = bitcast <2 x i64> %t7 to <4 x i32>
  %w7 = shufflevector <4 x i32> %t7.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k7.0 = bitcast <2 x i64> %k6 to <4 x i32>
  %k7.s0 = shufflevector <4 x i32> %k7.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k7.1 = xor <4 x i32> %k7.0, %k7.s0
  %k7.s1 = shufflevector <4 x i32> %k7.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k7.2 = xor <4 x i32> %k7.1, %k7.s1
  %k7.s2 = shufflevector <4 x i32> %k7.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k7.3 = xor <4 x i32> %k7.2, %k7.s2
  %k7.x = xor <4 x i32> %k7.3, %w7
  %k7 = bitcast <4 x i32> %k7.x to <2 x i64>
  %p7 = getelementptr <2 x i64>, ptr %keys, i64 7
  store <2 x i64> %k7, ptr %p7, align 16
  %t8 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k7, i8 128)
  %t8.d = bitcast <2 x i64> %t8 to <4 x i32>
  %w8 = shufflevector <4 x i32> %t8.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k8.0 = bitcast <2 x i64> %k7 to <4 x i32>
  %k8.s0 = shufflevector <4 x i32> %k8.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k8.1 = xor <4 x i32> %k8.0, %k8.s0
  %k8.s1 = shufflevector <4 x i32> %k8.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k8.2 = xor <4 x i32> %k8.1, %k8.s1
  %k8.s2 = shufflevector <4 x i32> %k8.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k8.3 = xor <4 x i32> %k8.2, %k8.s2
  %k8.x = xor <4 x i32> %k8.3, %w8
  %k8 = bitcast <4 x i32> %k8.x to <2 x i64>
  %p8 = getelementptr <2 x i64>, ptr %keys, i64 8
  store <2 x i64> %k8, ptr %p8, align 16
  %t9 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k8, i8 27)
  %t9.d = bitcast <2 x i64> %t9 to <4 x i32>
  %w9 = shufflevector <4 x i32> %t9.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k9.0 = bitcast <2 x i64> %k8 to <4 x i32>
  %k9.s0 = shufflevector <4 x i32> %k9.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k9.1 = xor <4 x i32> %k9.0, %k9.s0
  %k9.s1 = shufflevector <4 x i32> %k9.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k9.2 = xor <4 x i32> %k9.1, %k9.s1
  %k9.s2 = shufflevector <4 x i32> %k9.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k9.3 = xor <4 x i32> %k9.2, %k9.s2
  %k9.x = xor <4 x i32> %k9.3, %w9
  %k9 = bitcast <4 x i32> %k9.x to <2 x i64>
  %p9 = getelementptr <2 x i64>, ptr %keys, i64 9
  store <2 x i64> %k9, ptr %p9, align 16
  %t10 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k9, i8 54)
  %t10.d = bitcast <2 x i64> %t10 to <4 x i32>
  %w10 = shufflevector <4 x i32> %t10.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k10.0 = bitcast <2 x i64> %k9 to <4 x i32>
  %k10.s0 = shufflevector <4 x i32> %k10.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k10.1 = xor <4 x i32> %k10.0, %k10.s0
  %k10.s1 = shufflevector <4 x i32> %k10.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k10.2 = xor <4 x i32> %k10.1, %k10.s1
  %k10.s2 = shufflevector <4 x i32> %k10.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k10.3 = xor <4 x i32> %k10.2, %k10.s2
  %k10.x = xor <4 x i32> %k10.3, %w10
  %k10 = bitcast <4 x i32> %k10.x to <2 x i64>
  %p10 = getelementptr <2 x i64>, ptr %keys, i64 10
  store <2 x i64> %k10, ptr %p10, align 16
  ret void
}

define <2 x i64> @encrypt_sse(ptr %keys, <2 x i64> %block) #0 {
  %k0 = load <2 x i64>, ptr %keys, align 16
  %b0 = xor <2 x i64> %block, %k0
  %p1 = getelementptr <2 x i64>, ptr %keys, i64 1
  %k1 = load <2 x i64>, ptr %p1, align 16
  %b1 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b0, <2 x i64> %k1)
  %p2 = getelementptr <2 x i64>, ptr %keys, i64 2
  %k2 = load <2 x i64>, ptr %p2, align 16
  %b2 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b1, <2 x i64> %k2)
  %p3 = getelementptr <2 x i64>, ptr %keys, i64 3
  %k3 = load <2 x i64>, ptr %p3, align 16
  %b3 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b2, <2 x i64> %k3)
  %p4 = getelementptr <2 x i64>, ptr %keys, i64 4
  %k4 = load <2 x i64>, ptr %p4, align 16
  %b4 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b3, <2 x i64> %k4)
  %p5 = getelementptr <2 x i64>, ptr %keys, i64 5
  %k5 = load <2 x i64>, ptr %p5, align 16
  %b5 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b4, <2 x i64> %k5)
  %p6 = getelementptr <2 x i64>, ptr %keys, i64 6
  %k6 = load <2 x i64>, ptr %p6, align 16
  %b6 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b5, <2 x i64> %k6)
  %p7 = getelementptr <2 x i64>, ptr %keys, i64 7
  %k7 = load <2 x i64>, ptr %p7, align 16
  %b7 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b6, <2 x i64> %k7)
  %p8 = getelementptr <2 x i64>, ptr %keys, i64 8
  %k8 = load <2 x i64>, ptr %p8, align 16
  %b8 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b7, <2 x i64> %k8)
  %p9 = getelementptr <2 x i64>, ptr %keys, i64 9
  %k9 = load <2 x i64>, ptr %p9, align 16
  %b9 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b8, <2 x i64> %k9)
  %p10 = getelementptr <2 x i64>, ptr %keys, i64 10
  %k10 = load <2 x i64>, ptr %p10, align 16
  %b10 = call <2 x i64> @llvm.x86.aesni.aesenclast(<2 x i64> %b9, <2 x i64> %k10)
  ret <2 x i64> %b10
}

; The decryption schedule: the round keys reversed, AESIMC of the inner ones.
define void @decrypt_keys_sse(ptr %dec, ptr %enc) #0 {
  %e0 = getelementptr <2 x i64>, ptr %enc, i64 10
  %d0 = getelementptr <2 x i64>, ptr %dec, i64 0
  %k0 = load <2 x i64>, ptr %e0, align 16
  store <2 x i64> %k0, ptr %d0, align 16
  %e1 = getelementptr <2 x i64>, ptr %enc, i64 9
  %d1 = getelementptr <2 x i64>, ptr %dec, i64 1
  %k1 = load <2 x i64>, ptr %e1, align 16
  %m1 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k1)
  store <2 x i64> %m1, ptr %d1, align 16
  %e2 = getelementptr <2 x i64>, ptr %enc, i64 8
  %d2 = getelementptr <2 x i64>, ptr %dec, i64 2
  %k2 = load <2 x i64>, ptr %e2, align 16
  %m2 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k2)
  store <2 x i64> %m2, ptr %d2, align 16
  %e3 = getelementptr <2 x i64>, ptr %enc, i64 7
  %d3 = getelementptr <2 x i64>, ptr %dec, i64 3
  %k3 = load <2 x i64>, ptr %e3, align 16
  %m3 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k3)
  store <2 x i64> %m3, ptr %d3, align 16
  %e4 = getelementptr <2 x i64>, ptr %enc, i64 6
  %d4 = getelementptr <2 x i64>, ptr %dec, i64 4
  %k4 = load <2 x i64>, ptr %e4, align 16
  %m4 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k4)
  store <2 x i64> %m4, ptr %d4, align 16
  %e5 = getelementptr <2 x i64>, ptr %enc, i64 5
  %d5 = getelementptr <2 x i64>, ptr %dec, i64 5
  %k5 = load <2 x i64>, ptr %e5, align 16
  %m5 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k5)
  store <2 x i64> %m5, ptr %d5, align 16
  %e6 = getelementptr <2 x i64>, ptr %enc, i64 4
  %d6 = getelementptr <2 x i64>, ptr %dec, i64 6
  %k6 = load <2 x i64>, ptr %e6, align 16
  %m6 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k6)
  store <2 x i64> %m6, ptr %d6, align 16
  %e7 = getelementptr <2 x i64>, ptr %enc, i64 3
  %d7 = getelementptr <2 x i64>, ptr %dec, i64 7
  %k7 = load <2 x i64>, ptr %e7, align 16
  %m7 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k7)
  store <2 x i64> %m7, ptr %d7, align 16
  %e8 = getelementptr <2 x i64>, ptr %enc, i64 2
  %d8 = getelementptr <2 x i64>, ptr %dec, i64 8
  %k8 = load <2 x i64>, ptr %e8, align 16
  %m8 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k8)
  store <2 x i64> %m8, ptr %d8, align 16
  %e9 = getelementptr <2 x i64>, ptr %enc, i64 1
  %d9 = getelementptr <2 x i64>, ptr %dec, i64 9
  %k9 = load <2 x i64>, ptr %e9, align 16
  %m9 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k9)
  store <2 x i64> %m9, ptr %d9, align 16
  %e10 = getelementptr <2 x i64>, ptr %enc, i64 0
  %d10 = getelementptr <2 x i64>, ptr %dec, i64 10
  %k10 = load <2 x i64>, ptr %e10, align 16
  store <2 x i64> %k10, ptr %d10, align 16
  ret void
}

define <2 x i64> @decrypt_sse(ptr %keys, <2 x i64> %block) #0 {
  %k0 = load <2 x i64>, ptr %keys, align 16
  %b0 = xor <2 x i64> %block, %k0
  %p1 = getelementptr <2 x i64>, ptr %keys, i64 1
  %k1 = load <2 x i64>, ptr %p1, align 16
  %b1 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b0, <2 x i64> %k1)
  %p2 = getelementptr <2 x i64>, ptr %keys, i64 2
  %k2 = load <2 x i64>, ptr %p2, align 16
  %b2 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b1, <2 x i64> %k2)
  %p3 = getelementptr <2 x i64>, ptr %keys, i64 3
  %k3 = load <2 x i64>, ptr %p3, align 16
  %b3 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b2, <2 x i64> %k3)
  %p4 = getelementptr <2 x i64>, ptr %keys, i64 4
  %k4 = load <2 x i64>, ptr %p4, align 16
  %b4 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b3, <2 x i64> %k4)
  %p5 = getelementptr <2 x i64>, ptr %keys, i64 5
  %k5 = load <2 x i64>, ptr %p5, align 16
  %b5 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b4, <2 x i64> %k5)
  %p6 = getelementptr <2 x i64>, ptr %keys, i64 6
  %k6 = load <2 x i64>, ptr %p6, align 16
  %b6 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b5, <2 x i64> %k6)
  %p7 = getelementptr <2 x i64>, ptr %keys, i64 7
  %k7 = load <2 x i64>, ptr %p7, align 16
  %b7 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b6, <2 x i64> %k7)
  %p8 = getelementptr <2 x i64>, ptr %keys, i64 8
  %k8 = load <2 x i64>, ptr %p8, align 16
  %b8 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b7, <2 x i64> %k8)
  %p9 = getelementptr <2 x i64>, ptr %keys, i64 9
  %k9 = load <2 x i64>, ptr %p9, align 16
  %b9 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b8, <2 x i64> %k9)
  %p10 = getelementptr <2 x i64>, ptr %keys, i64 10
  %k10 = load <2 x i64>, ptr %p10, align 16
  %b10 = call <2 x i64> @llvm.x86.aesni.aesdeclast(<2 x i64> %b9, <2 x i64> %k10)
  ret <2 x i64> %b10
}

define <2 x i64> @keygen_sse(<2 x i64> %key) #0 {
  %r = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %key, i8 27)
  ret <2 x i64> %r
}

define <2 x i64> @keygen_load_sse(ptr %p) #0 {
  %key = load <2 x i64>, ptr %p, align 16
  %r = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %key, i8 27)
  ret <2 x i64> %r
}

; SSE's memory operand must be aligned: this round key stays a load.
define <2 x i64> @encrypt_unaligned_sse(<2 x i64> %block, ptr %p) #0 {
  %key = load <2 x i64>, ptr %p, align 1
  %r = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %block, <2 x i64> %key)
  ret <2 x i64> %r
}

; The state is no memory operand: LLVM does not commute AESENC.
define <2 x i64> @encrypt_state_load_sse(ptr %p, <2 x i64> %key) #0 {
  %block = load <2 x i64>, ptr %p, align 16
  %r = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %block, <2 x i64> %key)
  ret <2 x i64> %r
}

define void @expand_key_avx(ptr %keys, <2 x i64> %key) #1 {
  store <2 x i64> %key, ptr %keys, align 16
  %t1 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %key, i8 1)
  %t1.d = bitcast <2 x i64> %t1 to <4 x i32>
  %w1 = shufflevector <4 x i32> %t1.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k1.0 = bitcast <2 x i64> %key to <4 x i32>
  %k1.s0 = shufflevector <4 x i32> %k1.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k1.1 = xor <4 x i32> %k1.0, %k1.s0
  %k1.s1 = shufflevector <4 x i32> %k1.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k1.2 = xor <4 x i32> %k1.1, %k1.s1
  %k1.s2 = shufflevector <4 x i32> %k1.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k1.3 = xor <4 x i32> %k1.2, %k1.s2
  %k1.x = xor <4 x i32> %k1.3, %w1
  %k1 = bitcast <4 x i32> %k1.x to <2 x i64>
  %p1 = getelementptr <2 x i64>, ptr %keys, i64 1
  store <2 x i64> %k1, ptr %p1, align 16
  %t2 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k1, i8 2)
  %t2.d = bitcast <2 x i64> %t2 to <4 x i32>
  %w2 = shufflevector <4 x i32> %t2.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k2.0 = bitcast <2 x i64> %k1 to <4 x i32>
  %k2.s0 = shufflevector <4 x i32> %k2.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k2.1 = xor <4 x i32> %k2.0, %k2.s0
  %k2.s1 = shufflevector <4 x i32> %k2.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k2.2 = xor <4 x i32> %k2.1, %k2.s1
  %k2.s2 = shufflevector <4 x i32> %k2.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k2.3 = xor <4 x i32> %k2.2, %k2.s2
  %k2.x = xor <4 x i32> %k2.3, %w2
  %k2 = bitcast <4 x i32> %k2.x to <2 x i64>
  %p2 = getelementptr <2 x i64>, ptr %keys, i64 2
  store <2 x i64> %k2, ptr %p2, align 16
  %t3 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k2, i8 4)
  %t3.d = bitcast <2 x i64> %t3 to <4 x i32>
  %w3 = shufflevector <4 x i32> %t3.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k3.0 = bitcast <2 x i64> %k2 to <4 x i32>
  %k3.s0 = shufflevector <4 x i32> %k3.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k3.1 = xor <4 x i32> %k3.0, %k3.s0
  %k3.s1 = shufflevector <4 x i32> %k3.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k3.2 = xor <4 x i32> %k3.1, %k3.s1
  %k3.s2 = shufflevector <4 x i32> %k3.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k3.3 = xor <4 x i32> %k3.2, %k3.s2
  %k3.x = xor <4 x i32> %k3.3, %w3
  %k3 = bitcast <4 x i32> %k3.x to <2 x i64>
  %p3 = getelementptr <2 x i64>, ptr %keys, i64 3
  store <2 x i64> %k3, ptr %p3, align 16
  %t4 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k3, i8 8)
  %t4.d = bitcast <2 x i64> %t4 to <4 x i32>
  %w4 = shufflevector <4 x i32> %t4.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k4.0 = bitcast <2 x i64> %k3 to <4 x i32>
  %k4.s0 = shufflevector <4 x i32> %k4.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k4.1 = xor <4 x i32> %k4.0, %k4.s0
  %k4.s1 = shufflevector <4 x i32> %k4.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k4.2 = xor <4 x i32> %k4.1, %k4.s1
  %k4.s2 = shufflevector <4 x i32> %k4.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k4.3 = xor <4 x i32> %k4.2, %k4.s2
  %k4.x = xor <4 x i32> %k4.3, %w4
  %k4 = bitcast <4 x i32> %k4.x to <2 x i64>
  %p4 = getelementptr <2 x i64>, ptr %keys, i64 4
  store <2 x i64> %k4, ptr %p4, align 16
  %t5 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k4, i8 16)
  %t5.d = bitcast <2 x i64> %t5 to <4 x i32>
  %w5 = shufflevector <4 x i32> %t5.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k5.0 = bitcast <2 x i64> %k4 to <4 x i32>
  %k5.s0 = shufflevector <4 x i32> %k5.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k5.1 = xor <4 x i32> %k5.0, %k5.s0
  %k5.s1 = shufflevector <4 x i32> %k5.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k5.2 = xor <4 x i32> %k5.1, %k5.s1
  %k5.s2 = shufflevector <4 x i32> %k5.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k5.3 = xor <4 x i32> %k5.2, %k5.s2
  %k5.x = xor <4 x i32> %k5.3, %w5
  %k5 = bitcast <4 x i32> %k5.x to <2 x i64>
  %p5 = getelementptr <2 x i64>, ptr %keys, i64 5
  store <2 x i64> %k5, ptr %p5, align 16
  %t6 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k5, i8 32)
  %t6.d = bitcast <2 x i64> %t6 to <4 x i32>
  %w6 = shufflevector <4 x i32> %t6.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k6.0 = bitcast <2 x i64> %k5 to <4 x i32>
  %k6.s0 = shufflevector <4 x i32> %k6.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k6.1 = xor <4 x i32> %k6.0, %k6.s0
  %k6.s1 = shufflevector <4 x i32> %k6.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k6.2 = xor <4 x i32> %k6.1, %k6.s1
  %k6.s2 = shufflevector <4 x i32> %k6.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k6.3 = xor <4 x i32> %k6.2, %k6.s2
  %k6.x = xor <4 x i32> %k6.3, %w6
  %k6 = bitcast <4 x i32> %k6.x to <2 x i64>
  %p6 = getelementptr <2 x i64>, ptr %keys, i64 6
  store <2 x i64> %k6, ptr %p6, align 16
  %t7 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k6, i8 64)
  %t7.d = bitcast <2 x i64> %t7 to <4 x i32>
  %w7 = shufflevector <4 x i32> %t7.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k7.0 = bitcast <2 x i64> %k6 to <4 x i32>
  %k7.s0 = shufflevector <4 x i32> %k7.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k7.1 = xor <4 x i32> %k7.0, %k7.s0
  %k7.s1 = shufflevector <4 x i32> %k7.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k7.2 = xor <4 x i32> %k7.1, %k7.s1
  %k7.s2 = shufflevector <4 x i32> %k7.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k7.3 = xor <4 x i32> %k7.2, %k7.s2
  %k7.x = xor <4 x i32> %k7.3, %w7
  %k7 = bitcast <4 x i32> %k7.x to <2 x i64>
  %p7 = getelementptr <2 x i64>, ptr %keys, i64 7
  store <2 x i64> %k7, ptr %p7, align 16
  %t8 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k7, i8 128)
  %t8.d = bitcast <2 x i64> %t8 to <4 x i32>
  %w8 = shufflevector <4 x i32> %t8.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k8.0 = bitcast <2 x i64> %k7 to <4 x i32>
  %k8.s0 = shufflevector <4 x i32> %k8.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k8.1 = xor <4 x i32> %k8.0, %k8.s0
  %k8.s1 = shufflevector <4 x i32> %k8.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k8.2 = xor <4 x i32> %k8.1, %k8.s1
  %k8.s2 = shufflevector <4 x i32> %k8.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k8.3 = xor <4 x i32> %k8.2, %k8.s2
  %k8.x = xor <4 x i32> %k8.3, %w8
  %k8 = bitcast <4 x i32> %k8.x to <2 x i64>
  %p8 = getelementptr <2 x i64>, ptr %keys, i64 8
  store <2 x i64> %k8, ptr %p8, align 16
  %t9 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k8, i8 27)
  %t9.d = bitcast <2 x i64> %t9 to <4 x i32>
  %w9 = shufflevector <4 x i32> %t9.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k9.0 = bitcast <2 x i64> %k8 to <4 x i32>
  %k9.s0 = shufflevector <4 x i32> %k9.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k9.1 = xor <4 x i32> %k9.0, %k9.s0
  %k9.s1 = shufflevector <4 x i32> %k9.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k9.2 = xor <4 x i32> %k9.1, %k9.s1
  %k9.s2 = shufflevector <4 x i32> %k9.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k9.3 = xor <4 x i32> %k9.2, %k9.s2
  %k9.x = xor <4 x i32> %k9.3, %w9
  %k9 = bitcast <4 x i32> %k9.x to <2 x i64>
  %p9 = getelementptr <2 x i64>, ptr %keys, i64 9
  store <2 x i64> %k9, ptr %p9, align 16
  %t10 = call <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64> %k9, i8 54)
  %t10.d = bitcast <2 x i64> %t10 to <4 x i32>
  %w10 = shufflevector <4 x i32> %t10.d, <4 x i32> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %k10.0 = bitcast <2 x i64> %k9 to <4 x i32>
  %k10.s0 = shufflevector <4 x i32> %k10.0, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k10.1 = xor <4 x i32> %k10.0, %k10.s0
  %k10.s1 = shufflevector <4 x i32> %k10.1, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k10.2 = xor <4 x i32> %k10.1, %k10.s1
  %k10.s2 = shufflevector <4 x i32> %k10.2, <4 x i32> zeroinitializer, <4 x i32> <i32 4, i32 0, i32 1, i32 2>
  %k10.3 = xor <4 x i32> %k10.2, %k10.s2
  %k10.x = xor <4 x i32> %k10.3, %w10
  %k10 = bitcast <4 x i32> %k10.x to <2 x i64>
  %p10 = getelementptr <2 x i64>, ptr %keys, i64 10
  store <2 x i64> %k10, ptr %p10, align 16
  ret void
}

; VEX folds any alignment.
define <2 x i64> @encrypt_avx(ptr %keys, <2 x i64> %block) #1 {
  %k0 = load <2 x i64>, ptr %keys, align 1
  %b0 = xor <2 x i64> %block, %k0
  %p1 = getelementptr <2 x i64>, ptr %keys, i64 1
  %k1 = load <2 x i64>, ptr %p1, align 1
  %b1 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b0, <2 x i64> %k1)
  %p2 = getelementptr <2 x i64>, ptr %keys, i64 2
  %k2 = load <2 x i64>, ptr %p2, align 1
  %b2 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b1, <2 x i64> %k2)
  %p3 = getelementptr <2 x i64>, ptr %keys, i64 3
  %k3 = load <2 x i64>, ptr %p3, align 1
  %b3 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b2, <2 x i64> %k3)
  %p4 = getelementptr <2 x i64>, ptr %keys, i64 4
  %k4 = load <2 x i64>, ptr %p4, align 1
  %b4 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b3, <2 x i64> %k4)
  %p5 = getelementptr <2 x i64>, ptr %keys, i64 5
  %k5 = load <2 x i64>, ptr %p5, align 1
  %b5 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b4, <2 x i64> %k5)
  %p6 = getelementptr <2 x i64>, ptr %keys, i64 6
  %k6 = load <2 x i64>, ptr %p6, align 1
  %b6 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b5, <2 x i64> %k6)
  %p7 = getelementptr <2 x i64>, ptr %keys, i64 7
  %k7 = load <2 x i64>, ptr %p7, align 1
  %b7 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b6, <2 x i64> %k7)
  %p8 = getelementptr <2 x i64>, ptr %keys, i64 8
  %k8 = load <2 x i64>, ptr %p8, align 1
  %b8 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b7, <2 x i64> %k8)
  %p9 = getelementptr <2 x i64>, ptr %keys, i64 9
  %k9 = load <2 x i64>, ptr %p9, align 1
  %b9 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %b8, <2 x i64> %k9)
  %p10 = getelementptr <2 x i64>, ptr %keys, i64 10
  %k10 = load <2 x i64>, ptr %p10, align 1
  %b10 = call <2 x i64> @llvm.x86.aesni.aesenclast(<2 x i64> %b9, <2 x i64> %k10)
  ret <2 x i64> %b10
}

; The decryption schedule: the round keys reversed, AESIMC of the inner ones.
define void @decrypt_keys_avx(ptr %dec, ptr %enc) #1 {
  %e0 = getelementptr <2 x i64>, ptr %enc, i64 10
  %d0 = getelementptr <2 x i64>, ptr %dec, i64 0
  %k0 = load <2 x i64>, ptr %e0, align 1
  store <2 x i64> %k0, ptr %d0, align 1
  %e1 = getelementptr <2 x i64>, ptr %enc, i64 9
  %d1 = getelementptr <2 x i64>, ptr %dec, i64 1
  %k1 = load <2 x i64>, ptr %e1, align 1
  %m1 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k1)
  store <2 x i64> %m1, ptr %d1, align 1
  %e2 = getelementptr <2 x i64>, ptr %enc, i64 8
  %d2 = getelementptr <2 x i64>, ptr %dec, i64 2
  %k2 = load <2 x i64>, ptr %e2, align 1
  %m2 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k2)
  store <2 x i64> %m2, ptr %d2, align 1
  %e3 = getelementptr <2 x i64>, ptr %enc, i64 7
  %d3 = getelementptr <2 x i64>, ptr %dec, i64 3
  %k3 = load <2 x i64>, ptr %e3, align 1
  %m3 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k3)
  store <2 x i64> %m3, ptr %d3, align 1
  %e4 = getelementptr <2 x i64>, ptr %enc, i64 6
  %d4 = getelementptr <2 x i64>, ptr %dec, i64 4
  %k4 = load <2 x i64>, ptr %e4, align 1
  %m4 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k4)
  store <2 x i64> %m4, ptr %d4, align 1
  %e5 = getelementptr <2 x i64>, ptr %enc, i64 5
  %d5 = getelementptr <2 x i64>, ptr %dec, i64 5
  %k5 = load <2 x i64>, ptr %e5, align 1
  %m5 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k5)
  store <2 x i64> %m5, ptr %d5, align 1
  %e6 = getelementptr <2 x i64>, ptr %enc, i64 4
  %d6 = getelementptr <2 x i64>, ptr %dec, i64 6
  %k6 = load <2 x i64>, ptr %e6, align 1
  %m6 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k6)
  store <2 x i64> %m6, ptr %d6, align 1
  %e7 = getelementptr <2 x i64>, ptr %enc, i64 3
  %d7 = getelementptr <2 x i64>, ptr %dec, i64 7
  %k7 = load <2 x i64>, ptr %e7, align 1
  %m7 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k7)
  store <2 x i64> %m7, ptr %d7, align 1
  %e8 = getelementptr <2 x i64>, ptr %enc, i64 2
  %d8 = getelementptr <2 x i64>, ptr %dec, i64 8
  %k8 = load <2 x i64>, ptr %e8, align 1
  %m8 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k8)
  store <2 x i64> %m8, ptr %d8, align 1
  %e9 = getelementptr <2 x i64>, ptr %enc, i64 1
  %d9 = getelementptr <2 x i64>, ptr %dec, i64 9
  %k9 = load <2 x i64>, ptr %e9, align 1
  %m9 = call <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64> %k9)
  store <2 x i64> %m9, ptr %d9, align 1
  %e10 = getelementptr <2 x i64>, ptr %enc, i64 0
  %d10 = getelementptr <2 x i64>, ptr %dec, i64 10
  %k10 = load <2 x i64>, ptr %e10, align 1
  store <2 x i64> %k10, ptr %d10, align 1
  ret void
}

define <2 x i64> @decrypt_avx(ptr %keys, <2 x i64> %block) #1 {
  %k0 = load <2 x i64>, ptr %keys, align 1
  %b0 = xor <2 x i64> %block, %k0
  %p1 = getelementptr <2 x i64>, ptr %keys, i64 1
  %k1 = load <2 x i64>, ptr %p1, align 1
  %b1 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b0, <2 x i64> %k1)
  %p2 = getelementptr <2 x i64>, ptr %keys, i64 2
  %k2 = load <2 x i64>, ptr %p2, align 1
  %b2 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b1, <2 x i64> %k2)
  %p3 = getelementptr <2 x i64>, ptr %keys, i64 3
  %k3 = load <2 x i64>, ptr %p3, align 1
  %b3 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b2, <2 x i64> %k3)
  %p4 = getelementptr <2 x i64>, ptr %keys, i64 4
  %k4 = load <2 x i64>, ptr %p4, align 1
  %b4 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b3, <2 x i64> %k4)
  %p5 = getelementptr <2 x i64>, ptr %keys, i64 5
  %k5 = load <2 x i64>, ptr %p5, align 1
  %b5 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b4, <2 x i64> %k5)
  %p6 = getelementptr <2 x i64>, ptr %keys, i64 6
  %k6 = load <2 x i64>, ptr %p6, align 1
  %b6 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b5, <2 x i64> %k6)
  %p7 = getelementptr <2 x i64>, ptr %keys, i64 7
  %k7 = load <2 x i64>, ptr %p7, align 1
  %b7 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b6, <2 x i64> %k7)
  %p8 = getelementptr <2 x i64>, ptr %keys, i64 8
  %k8 = load <2 x i64>, ptr %p8, align 1
  %b8 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b7, <2 x i64> %k8)
  %p9 = getelementptr <2 x i64>, ptr %keys, i64 9
  %k9 = load <2 x i64>, ptr %p9, align 1
  %b9 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %b8, <2 x i64> %k9)
  %p10 = getelementptr <2 x i64>, ptr %keys, i64 10
  %k10 = load <2 x i64>, ptr %p10, align 1
  %b10 = call <2 x i64> @llvm.x86.aesni.aesdeclast(<2 x i64> %b9, <2 x i64> %k10)
  ret <2 x i64> %b10
}

; Two blocks at once, each round key in both halves.
define void @encrypt2_vaes(ptr %out, ptr %in, ptr %keys) #2 {
  %blocks = load <4 x i64>, ptr %in, align 1
  %p0 = getelementptr <2 x i64>, ptr %keys, i64 0
  %h0 = load <2 x i64>, ptr %p0, align 16
  %k0 = shufflevector <2 x i64> %h0, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p1 = getelementptr <2 x i64>, ptr %keys, i64 1
  %h1 = load <2 x i64>, ptr %p1, align 16
  %k1 = shufflevector <2 x i64> %h1, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p2 = getelementptr <2 x i64>, ptr %keys, i64 2
  %h2 = load <2 x i64>, ptr %p2, align 16
  %k2 = shufflevector <2 x i64> %h2, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p3 = getelementptr <2 x i64>, ptr %keys, i64 3
  %h3 = load <2 x i64>, ptr %p3, align 16
  %k3 = shufflevector <2 x i64> %h3, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p4 = getelementptr <2 x i64>, ptr %keys, i64 4
  %h4 = load <2 x i64>, ptr %p4, align 16
  %k4 = shufflevector <2 x i64> %h4, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p5 = getelementptr <2 x i64>, ptr %keys, i64 5
  %h5 = load <2 x i64>, ptr %p5, align 16
  %k5 = shufflevector <2 x i64> %h5, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p6 = getelementptr <2 x i64>, ptr %keys, i64 6
  %h6 = load <2 x i64>, ptr %p6, align 16
  %k6 = shufflevector <2 x i64> %h6, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p7 = getelementptr <2 x i64>, ptr %keys, i64 7
  %h7 = load <2 x i64>, ptr %p7, align 16
  %k7 = shufflevector <2 x i64> %h7, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p8 = getelementptr <2 x i64>, ptr %keys, i64 8
  %h8 = load <2 x i64>, ptr %p8, align 16
  %k8 = shufflevector <2 x i64> %h8, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p9 = getelementptr <2 x i64>, ptr %keys, i64 9
  %h9 = load <2 x i64>, ptr %p9, align 16
  %k9 = shufflevector <2 x i64> %h9, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p10 = getelementptr <2 x i64>, ptr %keys, i64 10
  %h10 = load <2 x i64>, ptr %p10, align 16
  %k10 = shufflevector <2 x i64> %h10, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %b0 = xor <4 x i64> %blocks, %k0
  %b1 = call <4 x i64> @llvm.x86.aesni.aesenc.256(<4 x i64> %b0, <4 x i64> %k1)
  %b2 = call <4 x i64> @llvm.x86.aesni.aesenc.256(<4 x i64> %b1, <4 x i64> %k2)
  %b3 = call <4 x i64> @llvm.x86.aesni.aesenc.256(<4 x i64> %b2, <4 x i64> %k3)
  %b4 = call <4 x i64> @llvm.x86.aesni.aesenc.256(<4 x i64> %b3, <4 x i64> %k4)
  %b5 = call <4 x i64> @llvm.x86.aesni.aesenc.256(<4 x i64> %b4, <4 x i64> %k5)
  %b6 = call <4 x i64> @llvm.x86.aesni.aesenc.256(<4 x i64> %b5, <4 x i64> %k6)
  %b7 = call <4 x i64> @llvm.x86.aesni.aesenc.256(<4 x i64> %b6, <4 x i64> %k7)
  %b8 = call <4 x i64> @llvm.x86.aesni.aesenc.256(<4 x i64> %b7, <4 x i64> %k8)
  %b9 = call <4 x i64> @llvm.x86.aesni.aesenc.256(<4 x i64> %b8, <4 x i64> %k9)
  %b10 = call <4 x i64> @llvm.x86.aesni.aesenclast.256(<4 x i64> %b9, <4 x i64> %k10)
  store <4 x i64> %b10, ptr %out, align 1
  ret void
}

; Two blocks at once, each round key in both halves.
define void @decrypt2_vaes(ptr %out, ptr %in, ptr %keys) #2 {
  %blocks = load <4 x i64>, ptr %in, align 1
  %p0 = getelementptr <2 x i64>, ptr %keys, i64 0
  %h0 = load <2 x i64>, ptr %p0, align 16
  %k0 = shufflevector <2 x i64> %h0, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p1 = getelementptr <2 x i64>, ptr %keys, i64 1
  %h1 = load <2 x i64>, ptr %p1, align 16
  %k1 = shufflevector <2 x i64> %h1, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p2 = getelementptr <2 x i64>, ptr %keys, i64 2
  %h2 = load <2 x i64>, ptr %p2, align 16
  %k2 = shufflevector <2 x i64> %h2, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p3 = getelementptr <2 x i64>, ptr %keys, i64 3
  %h3 = load <2 x i64>, ptr %p3, align 16
  %k3 = shufflevector <2 x i64> %h3, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p4 = getelementptr <2 x i64>, ptr %keys, i64 4
  %h4 = load <2 x i64>, ptr %p4, align 16
  %k4 = shufflevector <2 x i64> %h4, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p5 = getelementptr <2 x i64>, ptr %keys, i64 5
  %h5 = load <2 x i64>, ptr %p5, align 16
  %k5 = shufflevector <2 x i64> %h5, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p6 = getelementptr <2 x i64>, ptr %keys, i64 6
  %h6 = load <2 x i64>, ptr %p6, align 16
  %k6 = shufflevector <2 x i64> %h6, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p7 = getelementptr <2 x i64>, ptr %keys, i64 7
  %h7 = load <2 x i64>, ptr %p7, align 16
  %k7 = shufflevector <2 x i64> %h7, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p8 = getelementptr <2 x i64>, ptr %keys, i64 8
  %h8 = load <2 x i64>, ptr %p8, align 16
  %k8 = shufflevector <2 x i64> %h8, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p9 = getelementptr <2 x i64>, ptr %keys, i64 9
  %h9 = load <2 x i64>, ptr %p9, align 16
  %k9 = shufflevector <2 x i64> %h9, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %p10 = getelementptr <2 x i64>, ptr %keys, i64 10
  %h10 = load <2 x i64>, ptr %p10, align 16
  %k10 = shufflevector <2 x i64> %h10, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 1>
  %b0 = xor <4 x i64> %blocks, %k0
  %b1 = call <4 x i64> @llvm.x86.aesni.aesdec.256(<4 x i64> %b0, <4 x i64> %k1)
  %b2 = call <4 x i64> @llvm.x86.aesni.aesdec.256(<4 x i64> %b1, <4 x i64> %k2)
  %b3 = call <4 x i64> @llvm.x86.aesni.aesdec.256(<4 x i64> %b2, <4 x i64> %k3)
  %b4 = call <4 x i64> @llvm.x86.aesni.aesdec.256(<4 x i64> %b3, <4 x i64> %k4)
  %b5 = call <4 x i64> @llvm.x86.aesni.aesdec.256(<4 x i64> %b4, <4 x i64> %k5)
  %b6 = call <4 x i64> @llvm.x86.aesni.aesdec.256(<4 x i64> %b5, <4 x i64> %k6)
  %b7 = call <4 x i64> @llvm.x86.aesni.aesdec.256(<4 x i64> %b6, <4 x i64> %k7)
  %b8 = call <4 x i64> @llvm.x86.aesni.aesdec.256(<4 x i64> %b7, <4 x i64> %k8)
  %b9 = call <4 x i64> @llvm.x86.aesni.aesdec.256(<4 x i64> %b8, <4 x i64> %k9)
  %b10 = call <4 x i64> @llvm.x86.aesni.aesdeclast.256(<4 x i64> %b9, <4 x i64> %k10)
  store <4 x i64> %b10, ptr %out, align 1
  ret void
}

declare <2 x i64> @llvm.x86.aesni.aeskeygenassist(<2 x i64>, i8 immarg)
declare <2 x i64> @llvm.x86.aesni.aesimc(<2 x i64>)
declare <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.x86.aesni.aesenclast(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.x86.aesni.aesdeclast(<2 x i64>, <2 x i64>)
declare <4 x i64> @llvm.x86.aesni.aesenc.256(<4 x i64>, <4 x i64>)
declare <4 x i64> @llvm.x86.aesni.aesenclast.256(<4 x i64>, <4 x i64>)
declare <4 x i64> @llvm.x86.aesni.aesdec.256(<4 x i64>, <4 x i64>)
declare <4 x i64> @llvm.x86.aesni.aesdeclast.256(<4 x i64>, <4 x i64>)

attributes #0 = { nounwind "target-features"="+aes,+sse4.2" }
attributes #1 = { nounwind "target-features"="+aes,+avx" }
attributes #2 = { nounwind "target-features"="+aes,+avx2,+vaes" }
