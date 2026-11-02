; Under AVX-512 allocation takes xmm0 to xmm15 first (VEX encodes them in
; fewer bytes) but keeps four of them for values that only VEX instructions
; read, once values that may be in xmm16 to xmm31 as well fill the rest
; (x86/regalloc.py, _cheaper_registers()). Here fourteen vectors loaded at
; the top of the loop and two invariants are live, and the shuffled pairs
; feed vextracti128, which has no EVEX form of its name: taking ymm0 to
; ymm15 for the loads left nothing below 16 for it, so a load went to the
; stack around each extraction, as in libquantum's quantum_swaptheleads.
; evex_reserve_asm.mi holds the assembly.
target triple = "x86_64-unknown-linux-gnu"
define void @pairs(ptr %p, i64 %n, i64 %m, i64 %x) #0 {
entry:
  %mi = insertelement <4 x i64> poison, i64 %m, i64 0
  %mask = shufflevector <4 x i64> %mi, <4 x i64> poison, <4 x i32> zeroinitializer
  %xi = insertelement <4 x i64> poison, i64 %x, i64 0
  %flip = shufflevector <4 x i64> %xi, <4 x i64> poison, <4 x i32> zeroinitializer
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%i.next, %next]
  %base = getelementptr i64, ptr %p, i64 %i
  %a0 = getelementptr <4 x i64>, ptr %base, i64 0
  %v0 = load <4 x i64>, ptr %a0
  %a1 = getelementptr <4 x i64>, ptr %base, i64 1
  %v1 = load <4 x i64>, ptr %a1
  %a2 = getelementptr <4 x i64>, ptr %base, i64 2
  %v2 = load <4 x i64>, ptr %a2
  %a3 = getelementptr <4 x i64>, ptr %base, i64 3
  %v3 = load <4 x i64>, ptr %a3
  %a4 = getelementptr <4 x i64>, ptr %base, i64 4
  %v4 = load <4 x i64>, ptr %a4
  %a5 = getelementptr <4 x i64>, ptr %base, i64 5
  %v5 = load <4 x i64>, ptr %a5
  %a6 = getelementptr <4 x i64>, ptr %base, i64 6
  %v6 = load <4 x i64>, ptr %a6
  %a7 = getelementptr <4 x i64>, ptr %base, i64 7
  %v7 = load <4 x i64>, ptr %a7
  %a8 = getelementptr <4 x i64>, ptr %base, i64 8
  %v8 = load <4 x i64>, ptr %a8
  %a9 = getelementptr <4 x i64>, ptr %base, i64 9
  %v9 = load <4 x i64>, ptr %a9
  %a10 = getelementptr <4 x i64>, ptr %base, i64 10
  %v10 = load <4 x i64>, ptr %a10
  %a11 = getelementptr <4 x i64>, ptr %base, i64 11
  %v11 = load <4 x i64>, ptr %a11
  %a12 = getelementptr <4 x i64>, ptr %base, i64 12
  %v12 = load <4 x i64>, ptr %a12
  %a13 = getelementptr <4 x i64>, ptr %base, i64 13
  %v13 = load <4 x i64>, ptr %a13
  %s0 = shufflevector <4 x i64> %v0, <4 x i64> %v1, <4 x i32> <i32 0, i32 4, i32 2, i32 6>
  %t0 = xor <4 x i64> %s0, %flip
  %u0 = and <4 x i64> %s0, %mask
  %c0_2 = extractelement <4 x i64> %u0, i64 2
  %z0_2 = icmp eq i64 %c0_2, 0
  br i1 %z0_2, label %skip0_2, label %store0_2
store0_2:
  %e0_2 = extractelement <4 x i64> %t0, i64 2
  %q0_2 = getelementptr i64, ptr %base, i64 2
  store i64 %e0_2, ptr %q0_2
  br label %skip0_2
skip0_2:
  %c0_3 = extractelement <4 x i64> %u0, i64 3
  %z0_3 = icmp eq i64 %c0_3, 0
  br i1 %z0_3, label %skip0_3, label %store0_3
store0_3:
  %e0_3 = extractelement <4 x i64> %t0, i64 3
  %q0_3 = getelementptr i64, ptr %base, i64 3
  store i64 %e0_3, ptr %q0_3
  br label %skip0_3
skip0_3:
  %s1 = shufflevector <4 x i64> %v2, <4 x i64> %v3, <4 x i32> <i32 0, i32 4, i32 2, i32 6>
  %t1 = xor <4 x i64> %s1, %flip
  %u1 = and <4 x i64> %s1, %mask
  %c1_2 = extractelement <4 x i64> %u1, i64 2
  %z1_2 = icmp eq i64 %c1_2, 0
  br i1 %z1_2, label %skip1_2, label %store1_2
store1_2:
  %e1_2 = extractelement <4 x i64> %t1, i64 2
  %q1_2 = getelementptr i64, ptr %base, i64 10
  store i64 %e1_2, ptr %q1_2
  br label %skip1_2
skip1_2:
  %c1_3 = extractelement <4 x i64> %u1, i64 3
  %z1_3 = icmp eq i64 %c1_3, 0
  br i1 %z1_3, label %skip1_3, label %store1_3
store1_3:
  %e1_3 = extractelement <4 x i64> %t1, i64 3
  %q1_3 = getelementptr i64, ptr %base, i64 11
  store i64 %e1_3, ptr %q1_3
  br label %skip1_3
skip1_3:
  %s2 = shufflevector <4 x i64> %v4, <4 x i64> %v5, <4 x i32> <i32 0, i32 4, i32 2, i32 6>
  %t2 = xor <4 x i64> %s2, %flip
  %u2 = and <4 x i64> %s2, %mask
  %c2_2 = extractelement <4 x i64> %u2, i64 2
  %z2_2 = icmp eq i64 %c2_2, 0
  br i1 %z2_2, label %skip2_2, label %store2_2
store2_2:
  %e2_2 = extractelement <4 x i64> %t2, i64 2
  %q2_2 = getelementptr i64, ptr %base, i64 18
  store i64 %e2_2, ptr %q2_2
  br label %skip2_2
skip2_2:
  %c2_3 = extractelement <4 x i64> %u2, i64 3
  %z2_3 = icmp eq i64 %c2_3, 0
  br i1 %z2_3, label %skip2_3, label %store2_3
store2_3:
  %e2_3 = extractelement <4 x i64> %t2, i64 3
  %q2_3 = getelementptr i64, ptr %base, i64 19
  store i64 %e2_3, ptr %q2_3
  br label %skip2_3
skip2_3:
  %s3 = shufflevector <4 x i64> %v6, <4 x i64> %v7, <4 x i32> <i32 0, i32 4, i32 2, i32 6>
  %t3 = xor <4 x i64> %s3, %flip
  %u3 = and <4 x i64> %s3, %mask
  %c3_2 = extractelement <4 x i64> %u3, i64 2
  %z3_2 = icmp eq i64 %c3_2, 0
  br i1 %z3_2, label %skip3_2, label %store3_2
store3_2:
  %e3_2 = extractelement <4 x i64> %t3, i64 2
  %q3_2 = getelementptr i64, ptr %base, i64 26
  store i64 %e3_2, ptr %q3_2
  br label %skip3_2
skip3_2:
  %c3_3 = extractelement <4 x i64> %u3, i64 3
  %z3_3 = icmp eq i64 %c3_3, 0
  br i1 %z3_3, label %skip3_3, label %store3_3
store3_3:
  %e3_3 = extractelement <4 x i64> %t3, i64 3
  %q3_3 = getelementptr i64, ptr %base, i64 27
  store i64 %e3_3, ptr %q3_3
  br label %skip3_3
skip3_3:
  %s4 = shufflevector <4 x i64> %v8, <4 x i64> %v9, <4 x i32> <i32 0, i32 4, i32 2, i32 6>
  %t4 = xor <4 x i64> %s4, %flip
  %u4 = and <4 x i64> %s4, %mask
  %c4_2 = extractelement <4 x i64> %u4, i64 2
  %z4_2 = icmp eq i64 %c4_2, 0
  br i1 %z4_2, label %skip4_2, label %store4_2
store4_2:
  %e4_2 = extractelement <4 x i64> %t4, i64 2
  %q4_2 = getelementptr i64, ptr %base, i64 34
  store i64 %e4_2, ptr %q4_2
  br label %skip4_2
skip4_2:
  %c4_3 = extractelement <4 x i64> %u4, i64 3
  %z4_3 = icmp eq i64 %c4_3, 0
  br i1 %z4_3, label %skip4_3, label %store4_3
store4_3:
  %e4_3 = extractelement <4 x i64> %t4, i64 3
  %q4_3 = getelementptr i64, ptr %base, i64 35
  store i64 %e4_3, ptr %q4_3
  br label %skip4_3
skip4_3:
  %s5 = shufflevector <4 x i64> %v10, <4 x i64> %v11, <4 x i32> <i32 0, i32 4, i32 2, i32 6>
  %t5 = xor <4 x i64> %s5, %flip
  %u5 = and <4 x i64> %s5, %mask
  %c5_2 = extractelement <4 x i64> %u5, i64 2
  %z5_2 = icmp eq i64 %c5_2, 0
  br i1 %z5_2, label %skip5_2, label %store5_2
store5_2:
  %e5_2 = extractelement <4 x i64> %t5, i64 2
  %q5_2 = getelementptr i64, ptr %base, i64 42
  store i64 %e5_2, ptr %q5_2
  br label %skip5_2
skip5_2:
  %c5_3 = extractelement <4 x i64> %u5, i64 3
  %z5_3 = icmp eq i64 %c5_3, 0
  br i1 %z5_3, label %skip5_3, label %store5_3
store5_3:
  %e5_3 = extractelement <4 x i64> %t5, i64 3
  %q5_3 = getelementptr i64, ptr %base, i64 43
  store i64 %e5_3, ptr %q5_3
  br label %skip5_3
skip5_3:
  %s6 = shufflevector <4 x i64> %v12, <4 x i64> %v13, <4 x i32> <i32 0, i32 4, i32 2, i32 6>
  %t6 = xor <4 x i64> %s6, %flip
  %u6 = and <4 x i64> %s6, %mask
  %c6_2 = extractelement <4 x i64> %u6, i64 2
  %z6_2 = icmp eq i64 %c6_2, 0
  br i1 %z6_2, label %skip6_2, label %store6_2
store6_2:
  %e6_2 = extractelement <4 x i64> %t6, i64 2
  %q6_2 = getelementptr i64, ptr %base, i64 50
  store i64 %e6_2, ptr %q6_2
  br label %skip6_2
skip6_2:
  %c6_3 = extractelement <4 x i64> %u6, i64 3
  %z6_3 = icmp eq i64 %c6_3, 0
  br i1 %z6_3, label %skip6_3, label %store6_3
store6_3:
  %e6_3 = extractelement <4 x i64> %t6, i64 3
  %q6_3 = getelementptr i64, ptr %base, i64 51
  store i64 %e6_3, ptr %q6_3
  br label %skip6_3
skip6_3:
  br label %next
next:
  %i.next = add i64 %i, 56
  %done = icmp uge i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

attributes #0 = { "target-cpu"="znver4" "target-features"="+avx2,+avx512f,+avx512vl,+avx512dq,+avx512bw" "min-legal-vector-width"="256" }
