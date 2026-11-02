; Allocation's own copies, reloads and rematerializations in xmm16 to xmm31
; under AVX-512 (x86/evex.py, admit_extended_registers()): they take their
; class from the value they stand in for, which may be one of xmm0 to xmm15
; only, and their register from where they go. oourafft's cft1st failed
; verification with such a copy in ymm16. evex_moves_asm.mi holds the
; assembly; cg.evex_moves.t runs evex_moves_check.ll on AVX-512 CPUs.
target triple = "x86_64-unknown-linux-gnu"

declare <4 x double> @llvm.fma.v4f64(<4 x double>, <4 x double>, <4 x double>)
declare <2 x double> @llvm.fma.v2f64(<2 x double>, <2 x double>, <2 x double>)
declare void @clobber()

; A copy for a tied operand: %x feeds both FMAs' tied operand, and %f2's
; result goes to vblendpd, which is VEX only, so %x is narrowed to x.vr256
; through the tie. The copy %f1 needs gets %f1's register, ymm16 and up
; once the invariants take ymm0 to ymm15.
define void @tie_copy_ymm(ptr %out, ptr %in, ptr %c, i64 %n) #0 {
entry:
  %p0 = getelementptr <4 x double>, ptr %c, i64 0
  %c0 = load <4 x double>, ptr %p0
  %p1 = getelementptr <4 x double>, ptr %c, i64 1
  %c1 = load <4 x double>, ptr %p1
  %p2 = getelementptr <4 x double>, ptr %c, i64 2
  %c2 = load <4 x double>, ptr %p2
  %p3 = getelementptr <4 x double>, ptr %c, i64 3
  %c3 = load <4 x double>, ptr %p3
  %p4 = getelementptr <4 x double>, ptr %c, i64 4
  %c4 = load <4 x double>, ptr %p4
  %p5 = getelementptr <4 x double>, ptr %c, i64 5
  %c5 = load <4 x double>, ptr %p5
  %p6 = getelementptr <4 x double>, ptr %c, i64 6
  %c6 = load <4 x double>, ptr %p6
  %p7 = getelementptr <4 x double>, ptr %c, i64 7
  %c7 = load <4 x double>, ptr %p7
  %p8 = getelementptr <4 x double>, ptr %c, i64 8
  %c8 = load <4 x double>, ptr %p8
  %p9 = getelementptr <4 x double>, ptr %c, i64 9
  %c9 = load <4 x double>, ptr %p9
  %p10 = getelementptr <4 x double>, ptr %c, i64 10
  %c10 = load <4 x double>, ptr %p10
  %p11 = getelementptr <4 x double>, ptr %c, i64 11
  %c11 = load <4 x double>, ptr %p11
  %p12 = getelementptr <4 x double>, ptr %c, i64 12
  %c12 = load <4 x double>, ptr %p12
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%i.next, %loop]
  %pa = getelementptr <4 x double>, ptr %in, i64 %i
  %a = load <4 x double>, ptr %pa
  %pb = getelementptr <4 x double>, ptr %pa, i64 1
  %b = load <4 x double>, ptr %pb
  %pc = getelementptr <4 x double>, ptr %pa, i64 2
  %d = load <4 x double>, ptr %pc
  %x = fadd <4 x double> %a, %a
  %f1 = call <4 x double> @llvm.fma.v4f64(<4 x double> %x, <4 x double> %b, <4 x double> %d)
  %f2 = call <4 x double> @llvm.fma.v4f64(<4 x double> %x, <4 x double> %d, <4 x double> %b)
  %v = shufflevector <4 x double> %f2, <4 x double> %b, <4 x i32> <i32 0, i32 1, i32 4, i32 5>
  %s0 = fmul <4 x double> %f1, %c0
  %s1 = fmul <4 x double> %s0, %c1
  %s2 = fmul <4 x double> %s1, %c2
  %s3 = fmul <4 x double> %s2, %c3
  %s4 = fmul <4 x double> %s3, %c4
  %s5 = fmul <4 x double> %s4, %c5
  %s6 = fmul <4 x double> %s5, %c6
  %s7 = fmul <4 x double> %s6, %c7
  %s8 = fmul <4 x double> %s7, %c8
  %s9 = fmul <4 x double> %s8, %c9
  %s10 = fmul <4 x double> %s9, %c10
  %s11 = fmul <4 x double> %s10, %c11
  %s12 = fmul <4 x double> %s11, %c12
  %r = fadd <4 x double> %s12, %v
  %dst = getelementptr <4 x double>, ptr %out, i64 %i
  store <4 x double> %r, ptr %dst
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; The same in XMM registers, where the copy starts as SSE's movaps.
define void @tie_copy_xmm(ptr %out, ptr %in, ptr %c, i64 %n) #0 {
entry:
  %p0 = getelementptr <2 x double>, ptr %c, i64 0
  %c0 = load <2 x double>, ptr %p0
  %p1 = getelementptr <2 x double>, ptr %c, i64 1
  %c1 = load <2 x double>, ptr %p1
  %p2 = getelementptr <2 x double>, ptr %c, i64 2
  %c2 = load <2 x double>, ptr %p2
  %p3 = getelementptr <2 x double>, ptr %c, i64 3
  %c3 = load <2 x double>, ptr %p3
  %p4 = getelementptr <2 x double>, ptr %c, i64 4
  %c4 = load <2 x double>, ptr %p4
  %p5 = getelementptr <2 x double>, ptr %c, i64 5
  %c5 = load <2 x double>, ptr %p5
  %p6 = getelementptr <2 x double>, ptr %c, i64 6
  %c6 = load <2 x double>, ptr %p6
  %p7 = getelementptr <2 x double>, ptr %c, i64 7
  %c7 = load <2 x double>, ptr %p7
  %p8 = getelementptr <2 x double>, ptr %c, i64 8
  %c8 = load <2 x double>, ptr %p8
  %p9 = getelementptr <2 x double>, ptr %c, i64 9
  %c9 = load <2 x double>, ptr %p9
  %p10 = getelementptr <2 x double>, ptr %c, i64 10
  %c10 = load <2 x double>, ptr %p10
  %p11 = getelementptr <2 x double>, ptr %c, i64 11
  %c11 = load <2 x double>, ptr %p11
  %p12 = getelementptr <2 x double>, ptr %c, i64 12
  %c12 = load <2 x double>, ptr %p12
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%i.next, %loop]
  %pa = getelementptr <2 x double>, ptr %in, i64 %i
  %a = load <2 x double>, ptr %pa
  %pb = getelementptr <2 x double>, ptr %pa, i64 1
  %b = load <2 x double>, ptr %pb
  %pc = getelementptr <2 x double>, ptr %pa, i64 2
  %d = load <2 x double>, ptr %pc
  %x = fadd <2 x double> %a, %a
  %f1 = call <2 x double> @llvm.fma.v2f64(<2 x double> %x, <2 x double> %b, <2 x double> %d)
  %f2 = call <2 x double> @llvm.fma.v2f64(<2 x double> %x, <2 x double> %d, <2 x double> %b)
  %v = shufflevector <2 x double> %f2, <2 x double> %b, <2 x i32> <i32 0, i32 3>
  %s0 = fmul <2 x double> %f1, %c0
  %s1 = fmul <2 x double> %s0, %c1
  %s2 = fmul <2 x double> %s1, %c2
  %s3 = fmul <2 x double> %s2, %c3
  %s4 = fmul <2 x double> %s3, %c4
  %s5 = fmul <2 x double> %s4, %c5
  %s6 = fmul <2 x double> %s5, %c6
  %s7 = fmul <2 x double> %s6, %c7
  %s8 = fmul <2 x double> %s7, %c8
  %s9 = fmul <2 x double> %s8, %c9
  %s10 = fmul <2 x double> %s9, %c10
  %s11 = fmul <2 x double> %s10, %c11
  %s12 = fmul <2 x double> %s11, %c12
  %r = fadd <2 x double> %s12, %v
  %dst = getelementptr <2 x double>, ptr %out, i64 %i
  store <2 x double> %r, ptr %dst
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; A zero for the tied operand: vxorps (AVX_SET0) has no EVEX form; its
; rematerialization in ymm16 and up is vpxord.
define void @tie_zero(ptr %out, ptr %in, ptr %c, i64 %n) #0 {
entry:
  %p0 = getelementptr <4 x double>, ptr %c, i64 0
  %c0 = load <4 x double>, ptr %p0
  %p1 = getelementptr <4 x double>, ptr %c, i64 1
  %c1 = load <4 x double>, ptr %p1
  %p2 = getelementptr <4 x double>, ptr %c, i64 2
  %c2 = load <4 x double>, ptr %p2
  %p3 = getelementptr <4 x double>, ptr %c, i64 3
  %c3 = load <4 x double>, ptr %p3
  %p4 = getelementptr <4 x double>, ptr %c, i64 4
  %c4 = load <4 x double>, ptr %p4
  %p5 = getelementptr <4 x double>, ptr %c, i64 5
  %c5 = load <4 x double>, ptr %p5
  %p6 = getelementptr <4 x double>, ptr %c, i64 6
  %c6 = load <4 x double>, ptr %p6
  %p7 = getelementptr <4 x double>, ptr %c, i64 7
  %c7 = load <4 x double>, ptr %p7
  %p8 = getelementptr <4 x double>, ptr %c, i64 8
  %c8 = load <4 x double>, ptr %p8
  %p9 = getelementptr <4 x double>, ptr %c, i64 9
  %c9 = load <4 x double>, ptr %p9
  %p10 = getelementptr <4 x double>, ptr %c, i64 10
  %c10 = load <4 x double>, ptr %p10
  %p11 = getelementptr <4 x double>, ptr %c, i64 11
  %c11 = load <4 x double>, ptr %p11
  %p12 = getelementptr <4 x double>, ptr %c, i64 12
  %c12 = load <4 x double>, ptr %p12
  %p13 = getelementptr <4 x double>, ptr %c, i64 13
  %c13 = load <4 x double>, ptr %p13
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%i.next, %loop]
  %pa = getelementptr <4 x double>, ptr %in, i64 %i
  %a = load <4 x double>, ptr %pa
  %pb = getelementptr <4 x double>, ptr %pa, i64 1
  %b = load <4 x double>, ptr %pb
  %pc = getelementptr <4 x double>, ptr %pa, i64 2
  %d = load <4 x double>, ptr %pc
  %x = fadd <4 x double> %a, %a
  %f1 = call <4 x double> @llvm.fma.v4f64(<4 x double> %b, <4 x double> %d, <4 x double> zeroinitializer)
  %f2 = call <4 x double> @llvm.fma.v4f64(<4 x double> %d, <4 x double> %a, <4 x double> zeroinitializer)
  %v = shufflevector <4 x double> %f2, <4 x double> %b, <4 x i32> <i32 0, i32 1, i32 4, i32 5>
  %s0 = fmul <4 x double> %f1, %c0
  %s1 = fmul <4 x double> %s0, %c1
  %s2 = fmul <4 x double> %s1, %c2
  %s3 = fmul <4 x double> %s2, %c3
  %s4 = fmul <4 x double> %s3, %c4
  %s5 = fmul <4 x double> %s4, %c5
  %s6 = fmul <4 x double> %s5, %c6
  %s7 = fmul <4 x double> %s6, %c7
  %s8 = fmul <4 x double> %s7, %c8
  %s9 = fmul <4 x double> %s8, %c9
  %s10 = fmul <4 x double> %s9, %c10
  %s11 = fmul <4 x double> %s10, %c11
  %s12 = fmul <4 x double> %s11, %c12
  %s13 = fmul <4 x double> %s12, %c13
  %r0 = fadd <4 x double> %s13, %v
  %r1 = fadd <4 x double> %r0, %b
  %r2 = fadd <4 x double> %r1, %d
  %r = fadd <4 x double> %r2, %a
  %dst = getelementptr <4 x double>, ptr %out, i64 %i
  store <4 x double> %r, ptr %dst
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; All ones the same way: vpcmpeqd (AVX2_SETALLONES) becomes vpternlogd.
define void @tie_ones(ptr %out, ptr %in, ptr %c, i64 %n) #0 {
entry:
  %p0 = getelementptr <4 x double>, ptr %c, i64 0
  %c0 = load <4 x double>, ptr %p0
  %p1 = getelementptr <4 x double>, ptr %c, i64 1
  %c1 = load <4 x double>, ptr %p1
  %p2 = getelementptr <4 x double>, ptr %c, i64 2
  %c2 = load <4 x double>, ptr %p2
  %p3 = getelementptr <4 x double>, ptr %c, i64 3
  %c3 = load <4 x double>, ptr %p3
  %p4 = getelementptr <4 x double>, ptr %c, i64 4
  %c4 = load <4 x double>, ptr %p4
  %p5 = getelementptr <4 x double>, ptr %c, i64 5
  %c5 = load <4 x double>, ptr %p5
  %p6 = getelementptr <4 x double>, ptr %c, i64 6
  %c6 = load <4 x double>, ptr %p6
  %p7 = getelementptr <4 x double>, ptr %c, i64 7
  %c7 = load <4 x double>, ptr %p7
  %p8 = getelementptr <4 x double>, ptr %c, i64 8
  %c8 = load <4 x double>, ptr %p8
  %p9 = getelementptr <4 x double>, ptr %c, i64 9
  %c9 = load <4 x double>, ptr %p9
  %p10 = getelementptr <4 x double>, ptr %c, i64 10
  %c10 = load <4 x double>, ptr %p10
  %p11 = getelementptr <4 x double>, ptr %c, i64 11
  %c11 = load <4 x double>, ptr %p11
  %p12 = getelementptr <4 x double>, ptr %c, i64 12
  %c12 = load <4 x double>, ptr %p12
  %p13 = getelementptr <4 x double>, ptr %c, i64 13
  %c13 = load <4 x double>, ptr %p13
  br label %loop
loop:
  %ones = bitcast <4 x i64> <i64 -1, i64 -1, i64 -1, i64 -1> to <4 x double>
  %i = phi i64 [0, %entry], [%i.next, %loop]
  %pa = getelementptr <4 x double>, ptr %in, i64 %i
  %a = load <4 x double>, ptr %pa
  %pb = getelementptr <4 x double>, ptr %pa, i64 1
  %b = load <4 x double>, ptr %pb
  %pc = getelementptr <4 x double>, ptr %pa, i64 2
  %d = load <4 x double>, ptr %pc
  %x = fadd <4 x double> %a, %a
  %f1 = call <4 x double> @llvm.fma.v4f64(<4 x double> %b, <4 x double> %d, <4 x double> %ones)
  %f2 = call <4 x double> @llvm.fma.v4f64(<4 x double> %d, <4 x double> %a, <4 x double> %ones)
  %v = shufflevector <4 x double> %f2, <4 x double> %b, <4 x i32> <i32 0, i32 1, i32 4, i32 5>
  %s0 = fmul <4 x double> %f1, %c0
  %s1 = fmul <4 x double> %s0, %c1
  %s2 = fmul <4 x double> %s1, %c2
  %s3 = fmul <4 x double> %s2, %c3
  %s4 = fmul <4 x double> %s3, %c4
  %s5 = fmul <4 x double> %s4, %c5
  %s6 = fmul <4 x double> %s5, %c6
  %s7 = fmul <4 x double> %s6, %c7
  %s8 = fmul <4 x double> %s7, %c8
  %s9 = fmul <4 x double> %s8, %c9
  %s10 = fmul <4 x double> %s9, %c10
  %s11 = fmul <4 x double> %s10, %c11
  %s12 = fmul <4 x double> %s11, %c12
  %s13 = fmul <4 x double> %s12, %c13
  %r0 = fadd <4 x double> %s13, %v
  %r1 = fadd <4 x double> %r0, %b
  %r2 = fadd <4 x double> %r1, %d
  %r = fadd <4 x double> %r2, %a
  %dst = getelementptr <4 x double>, ptr %out, i64 %i
  store <4 x double> %r, ptr %dst
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; A reload for the tied operand: %x is in its slot after the call and goes
; straight into %f1's register.
define void @tie_reload(ptr %out, ptr %in) #0 {
entry:
  %x = load volatile <4 x double>, ptr %in
  call void @clobber()
  %p0 = getelementptr <4 x double>, ptr %in, i64 3
  %c0 = load volatile <4 x double>, ptr %p0
  %p1 = getelementptr <4 x double>, ptr %in, i64 4
  %c1 = load volatile <4 x double>, ptr %p1
  %p2 = getelementptr <4 x double>, ptr %in, i64 5
  %c2 = load volatile <4 x double>, ptr %p2
  %p3 = getelementptr <4 x double>, ptr %in, i64 6
  %c3 = load volatile <4 x double>, ptr %p3
  %p4 = getelementptr <4 x double>, ptr %in, i64 7
  %c4 = load volatile <4 x double>, ptr %p4
  %p5 = getelementptr <4 x double>, ptr %in, i64 8
  %c5 = load volatile <4 x double>, ptr %p5
  %p6 = getelementptr <4 x double>, ptr %in, i64 9
  %c6 = load volatile <4 x double>, ptr %p6
  %p7 = getelementptr <4 x double>, ptr %in, i64 10
  %c7 = load volatile <4 x double>, ptr %p7
  %p8 = getelementptr <4 x double>, ptr %in, i64 11
  %c8 = load volatile <4 x double>, ptr %p8
  %p9 = getelementptr <4 x double>, ptr %in, i64 12
  %c9 = load volatile <4 x double>, ptr %p9
  %p10 = getelementptr <4 x double>, ptr %in, i64 13
  %c10 = load volatile <4 x double>, ptr %p10
  %p11 = getelementptr <4 x double>, ptr %in, i64 14
  %c11 = load volatile <4 x double>, ptr %p11
  %p12 = getelementptr <4 x double>, ptr %in, i64 15
  %c12 = load volatile <4 x double>, ptr %p12
  %p13 = getelementptr <4 x double>, ptr %in, i64 16
  %c13 = load volatile <4 x double>, ptr %p13
  %pb = getelementptr <4 x double>, ptr %in, i64 1
  %b = load volatile <4 x double>, ptr %pb
  %pd = getelementptr <4 x double>, ptr %in, i64 2
  %d = load volatile <4 x double>, ptr %pd
  %f1 = call <4 x double> @llvm.fma.v4f64(<4 x double> %x, <4 x double> %b, <4 x double> %d)
  %f2 = call <4 x double> @llvm.fma.v4f64(<4 x double> %x, <4 x double> %d, <4 x double> %b)
  %v = shufflevector <4 x double> %f2, <4 x double> %b, <4 x i32> <i32 0, i32 1, i32 4, i32 5>
  %s0 = fmul <4 x double> %f1, %c0
  %s1 = fmul <4 x double> %s0, %c1
  %s2 = fmul <4 x double> %s1, %c2
  %s3 = fmul <4 x double> %s2, %c3
  %s4 = fmul <4 x double> %s3, %c4
  %s5 = fmul <4 x double> %s4, %c5
  %s6 = fmul <4 x double> %s5, %c6
  %s7 = fmul <4 x double> %s6, %c7
  %s8 = fmul <4 x double> %s7, %c8
  %s9 = fmul <4 x double> %s8, %c9
  %s10 = fmul <4 x double> %s9, %c10
  %s11 = fmul <4 x double> %s10, %c11
  %s12 = fmul <4 x double> %s11, %c12
  %s13 = fmul <4 x double> %s12, %c13
  %r = fadd <4 x double> %s13, %v
  store <4 x double> %r, ptr %out
  ret void
}

; Edge copies from %init, narrowed by the blends that read it, into the
; loop-carried %acc in ymm16 and up.
define void @edge(ptr %out, ptr %c, i64 %n) #0 {
entry:
  %p0 = getelementptr <4 x double>, ptr %c, i64 0
  %c0 = load <4 x double>, ptr %p0
  %p1 = getelementptr <4 x double>, ptr %c, i64 1
  %c1 = load <4 x double>, ptr %p1
  %p2 = getelementptr <4 x double>, ptr %c, i64 2
  %c2 = load <4 x double>, ptr %p2
  %p3 = getelementptr <4 x double>, ptr %c, i64 3
  %c3 = load <4 x double>, ptr %p3
  %p4 = getelementptr <4 x double>, ptr %c, i64 4
  %c4 = load <4 x double>, ptr %p4
  %p5 = getelementptr <4 x double>, ptr %c, i64 5
  %c5 = load <4 x double>, ptr %p5
  %p6 = getelementptr <4 x double>, ptr %c, i64 6
  %c6 = load <4 x double>, ptr %p6
  %p7 = getelementptr <4 x double>, ptr %c, i64 7
  %c7 = load <4 x double>, ptr %p7
  %p8 = getelementptr <4 x double>, ptr %c, i64 8
  %c8 = load <4 x double>, ptr %p8
  %p9 = getelementptr <4 x double>, ptr %c, i64 9
  %c9 = load <4 x double>, ptr %p9
  %p10 = getelementptr <4 x double>, ptr %c, i64 10
  %c10 = load <4 x double>, ptr %p10
  %p11 = getelementptr <4 x double>, ptr %c, i64 11
  %c11 = load <4 x double>, ptr %p11
  %p12 = getelementptr <4 x double>, ptr %c, i64 12
  %c12 = load <4 x double>, ptr %p12
  %p13 = getelementptr <4 x double>, ptr %c, i64 13
  %c13 = load <4 x double>, ptr %p13
  %p14 = getelementptr <4 x double>, ptr %c, i64 14
  %c14 = load <4 x double>, ptr %p14
  %p15 = getelementptr <4 x double>, ptr %c, i64 15
  %c15 = load <4 x double>, ptr %p15
  %p16 = getelementptr <4 x double>, ptr %c, i64 16
  %c16 = load <4 x double>, ptr %p16
  %p17 = getelementptr <4 x double>, ptr %c, i64 17
  %c17 = load <4 x double>, ptr %p17
  %init = shufflevector <4 x double> %c0, <4 x double> %c1, <4 x i32> <i32 0, i32 5, i32 2, i32 7>
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%i.next, %loop]
  %acc = phi <4 x double> [%init, %entry], [%next, %loop]
  %s0 = fmul <4 x double> %acc, %c0
  %s1 = fmul <4 x double> %s0, %c1
  %s2 = fmul <4 x double> %s1, %c2
  %s3 = fmul <4 x double> %s2, %c3
  %s4 = fmul <4 x double> %s3, %c4
  %s5 = fmul <4 x double> %s4, %c5
  %s6 = fmul <4 x double> %s5, %c6
  %s7 = fmul <4 x double> %s6, %c7
  %s8 = fmul <4 x double> %s7, %c8
  %s9 = fmul <4 x double> %s8, %c9
  %s10 = fmul <4 x double> %s9, %c10
  %s11 = fmul <4 x double> %s10, %c11
  %s12 = fmul <4 x double> %s11, %c12
  %s13 = fmul <4 x double> %s12, %c13
  %s14 = fmul <4 x double> %s13, %c14
  %s15 = fmul <4 x double> %s14, %c15
  %s16 = fmul <4 x double> %s15, %c16
  %s17 = fmul <4 x double> %s16, %c17
  %next = fadd <4 x double> %s17, %acc
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  %r = shufflevector <4 x double> %init, <4 x double> %next, <4 x i32> <i32 0, i32 5, i32 2, i32 7>
  store <4 x double> %r, ptr %out
  ret void
}

attributes #0 = { "target-features"="+avx2,+fma,+avx512f,+avx512vl,+avx512dq,+avx512bw" "min-legal-vector-width"="256" }
