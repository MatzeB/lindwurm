; xmm16 to xmm31 under AVX-512 (x86/evex.py): loop invariants beyond the
; sixteen VEX registers stay in registers rather than going to the stack.
; evex_registers_asm.mi holds the assembly; cg.evex_registers.t runs
; evex_registers_check.ll on CPUs with AVX-512VL.
target triple = "x86_64-unknown-linux-gnu"

declare void @clobber()
declare float @llvm.floor.f32(float)

; A polynomial of degree 19 in x with invariant coefficients, and x added
; at the end: twenty floats live through the loop.
define void @poly(ptr %out, ptr %in, ptr %c, i64 %n) #0 {
entry:
  %c0 = load float, ptr %c
  %p1 = getelementptr float, ptr %c, i64 1
  %c1 = load float, ptr %p1
  %p2 = getelementptr float, ptr %c, i64 2
  %c2 = load float, ptr %p2
  %p3 = getelementptr float, ptr %c, i64 3
  %c3 = load float, ptr %p3
  %p4 = getelementptr float, ptr %c, i64 4
  %c4 = load float, ptr %p4
  %p5 = getelementptr float, ptr %c, i64 5
  %c5 = load float, ptr %p5
  %p6 = getelementptr float, ptr %c, i64 6
  %c6 = load float, ptr %p6
  %p7 = getelementptr float, ptr %c, i64 7
  %c7 = load float, ptr %p7
  %p8 = getelementptr float, ptr %c, i64 8
  %c8 = load float, ptr %p8
  %p9 = getelementptr float, ptr %c, i64 9
  %c9 = load float, ptr %p9
  %p10 = getelementptr float, ptr %c, i64 10
  %c10 = load float, ptr %p10
  %p11 = getelementptr float, ptr %c, i64 11
  %c11 = load float, ptr %p11
  %p12 = getelementptr float, ptr %c, i64 12
  %c12 = load float, ptr %p12
  %p13 = getelementptr float, ptr %c, i64 13
  %c13 = load float, ptr %p13
  %p14 = getelementptr float, ptr %c, i64 14
  %c14 = load float, ptr %p14
  %p15 = getelementptr float, ptr %c, i64 15
  %c15 = load float, ptr %p15
  %p16 = getelementptr float, ptr %c, i64 16
  %c16 = load float, ptr %p16
  %p17 = getelementptr float, ptr %c, i64 17
  %c17 = load float, ptr %p17
  %p18 = getelementptr float, ptr %c, i64 18
  %c18 = load float, ptr %p18
  %p19 = getelementptr float, ptr %c, i64 19
  %c19 = load float, ptr %p19
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %pin = getelementptr float, ptr %in, i64 %i
  %x = load float, ptr %pin
  %h1 = fmul float %x, %c19
  %s1 = fadd float %h1, %c18
  %h2 = fmul float %s1, %x
  %s2 = fadd float %h2, %c17
  %h3 = fmul float %s2, %x
  %s3 = fadd float %h3, %c16
  %h4 = fmul float %s3, %x
  %s4 = fadd float %h4, %c15
  %h5 = fmul float %s4, %x
  %s5 = fadd float %h5, %c14
  %h6 = fmul float %s5, %x
  %s6 = fadd float %h6, %c13
  %h7 = fmul float %s6, %x
  %s7 = fadd float %h7, %c12
  %h8 = fmul float %s7, %x
  %s8 = fadd float %h8, %c11
  %h9 = fmul float %s8, %x
  %s9 = fadd float %h9, %c10
  %h10 = fmul float %s9, %x
  %s10 = fadd float %h10, %c9
  %h11 = fmul float %s10, %x
  %s11 = fadd float %h11, %c8
  %h12 = fmul float %s11, %x
  %s12 = fadd float %h12, %c7
  %h13 = fmul float %s12, %x
  %s13 = fadd float %h13, %c6
  %h14 = fmul float %s13, %x
  %s14 = fadd float %h14, %c5
  %h15 = fmul float %s14, %x
  %s15 = fadd float %h15, %c4
  %h16 = fmul float %s15, %x
  %s16 = fadd float %h16, %c3
  %h17 = fmul float %s16, %x
  %s17 = fadd float %h17, %c2
  %h18 = fmul float %s17, %x
  %s18 = fadd float %h18, %c1
  %h19 = fmul float %s18, %x
  %s19 = fadd float %h19, %c0
  %pout = getelementptr float, ptr %out, i64 %i
  store float %s19, ptr %pout
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; The same with a call in the loop: xmm16 to xmm31 do not survive calls,
; so the coefficients are kept in the frame around it.
define void @poly_call(ptr %out, ptr %in, ptr %c, i64 %n) #0 {
entry:
  %c0 = load float, ptr %c
  %p1 = getelementptr float, ptr %c, i64 1
  %c1 = load float, ptr %p1
  %p2 = getelementptr float, ptr %c, i64 2
  %c2 = load float, ptr %p2
  %p3 = getelementptr float, ptr %c, i64 3
  %c3 = load float, ptr %p3
  %p4 = getelementptr float, ptr %c, i64 4
  %c4 = load float, ptr %p4
  %p5 = getelementptr float, ptr %c, i64 5
  %c5 = load float, ptr %p5
  %p6 = getelementptr float, ptr %c, i64 6
  %c6 = load float, ptr %p6
  %p7 = getelementptr float, ptr %c, i64 7
  %c7 = load float, ptr %p7
  %p8 = getelementptr float, ptr %c, i64 8
  %c8 = load float, ptr %p8
  %p9 = getelementptr float, ptr %c, i64 9
  %c9 = load float, ptr %p9
  %p10 = getelementptr float, ptr %c, i64 10
  %c10 = load float, ptr %p10
  %p11 = getelementptr float, ptr %c, i64 11
  %c11 = load float, ptr %p11
  %p12 = getelementptr float, ptr %c, i64 12
  %c12 = load float, ptr %p12
  %p13 = getelementptr float, ptr %c, i64 13
  %c13 = load float, ptr %p13
  %p14 = getelementptr float, ptr %c, i64 14
  %c14 = load float, ptr %p14
  %p15 = getelementptr float, ptr %c, i64 15
  %c15 = load float, ptr %p15
  %p16 = getelementptr float, ptr %c, i64 16
  %c16 = load float, ptr %p16
  %p17 = getelementptr float, ptr %c, i64 17
  %c17 = load float, ptr %p17
  %p18 = getelementptr float, ptr %c, i64 18
  %c18 = load float, ptr %p18
  %p19 = getelementptr float, ptr %c, i64 19
  %c19 = load float, ptr %p19
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %pin = getelementptr float, ptr %in, i64 %i
  %x = load float, ptr %pin
  %h1 = fmul float %x, %c19
  %s1 = fadd float %h1, %c18
  %h2 = fmul float %s1, %x
  %s2 = fadd float %h2, %c17
  %h3 = fmul float %s2, %x
  %s3 = fadd float %h3, %c16
  %h4 = fmul float %s3, %x
  %s4 = fadd float %h4, %c15
  %h5 = fmul float %s4, %x
  %s5 = fadd float %h5, %c14
  %h6 = fmul float %s5, %x
  %s6 = fadd float %h6, %c13
  %h7 = fmul float %s6, %x
  %s7 = fadd float %h7, %c12
  %h8 = fmul float %s7, %x
  %s8 = fadd float %h8, %c11
  %h9 = fmul float %s8, %x
  %s9 = fadd float %h9, %c10
  %h10 = fmul float %s9, %x
  %s10 = fadd float %h10, %c9
  call void @clobber()
  %h11 = fmul float %s10, %x
  %s11 = fadd float %h11, %c8
  %h12 = fmul float %s11, %x
  %s12 = fadd float %h12, %c7
  %h13 = fmul float %s12, %x
  %s13 = fadd float %h13, %c6
  %h14 = fmul float %s13, %x
  %s14 = fadd float %h14, %c5
  %h15 = fmul float %s14, %x
  %s15 = fadd float %h15, %c4
  %h16 = fmul float %s15, %x
  %s16 = fadd float %h16, %c3
  %h17 = fmul float %s16, %x
  %s17 = fadd float %h17, %c2
  %h18 = fmul float %s17, %x
  %s18 = fadd float %h18, %c1
  %h19 = fmul float %s18, %x
  %s19 = fadd float %h19, %c0
  %pout = getelementptr float, ptr %out, i64 %i
  store float %s19, ptr %pout
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; vroundss has no EVEX form: what it reads stays in xmm0 to xmm15, while
; the seventeen invariants around it may use the rest.
define void @floor_mixed(ptr %out, ptr %in, ptr %c, i64 %n) #0 {
entry:
  %c0 = load float, ptr %c
  %p1 = getelementptr float, ptr %c, i64 1
  %c1 = load float, ptr %p1
  %p2 = getelementptr float, ptr %c, i64 2
  %c2 = load float, ptr %p2
  %p3 = getelementptr float, ptr %c, i64 3
  %c3 = load float, ptr %p3
  %p4 = getelementptr float, ptr %c, i64 4
  %c4 = load float, ptr %p4
  %p5 = getelementptr float, ptr %c, i64 5
  %c5 = load float, ptr %p5
  %p6 = getelementptr float, ptr %c, i64 6
  %c6 = load float, ptr %p6
  %p7 = getelementptr float, ptr %c, i64 7
  %c7 = load float, ptr %p7
  %p8 = getelementptr float, ptr %c, i64 8
  %c8 = load float, ptr %p8
  %p9 = getelementptr float, ptr %c, i64 9
  %c9 = load float, ptr %p9
  %p10 = getelementptr float, ptr %c, i64 10
  %c10 = load float, ptr %p10
  %p11 = getelementptr float, ptr %c, i64 11
  %c11 = load float, ptr %p11
  %p12 = getelementptr float, ptr %c, i64 12
  %c12 = load float, ptr %p12
  %p13 = getelementptr float, ptr %c, i64 13
  %c13 = load float, ptr %p13
  %p14 = getelementptr float, ptr %c, i64 14
  %c14 = load float, ptr %p14
  %p15 = getelementptr float, ptr %c, i64 15
  %c15 = load float, ptr %p15
  %p16 = getelementptr float, ptr %c, i64 16
  %c16 = load float, ptr %p16
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %pin = getelementptr float, ptr %in, i64 %i
  %x = load float, ptr %pin
  %h1 = fmul float %x, %c16
  %s1 = fadd float %h1, %c15
  %h2 = fmul float %s1, %x
  %s2 = fadd float %h2, %c14
  %h3 = fmul float %s2, %x
  %s3 = fadd float %h3, %c13
  %h4 = fmul float %s3, %x
  %s4 = fadd float %h4, %c12
  %f4 = call float @llvm.floor.f32(float %s4)
  %h5 = fmul float %f4, %x
  %s5 = fadd float %h5, %c11
  %h6 = fmul float %s5, %x
  %s6 = fadd float %h6, %c10
  %h7 = fmul float %s6, %x
  %s7 = fadd float %h7, %c9
  %h8 = fmul float %s7, %x
  %s8 = fadd float %h8, %c8
  %h9 = fmul float %s8, %x
  %s9 = fadd float %h9, %c7
  %h10 = fmul float %s9, %x
  %s10 = fadd float %h10, %c6
  %h11 = fmul float %s10, %x
  %s11 = fadd float %h11, %c5
  %h12 = fmul float %s11, %x
  %s12 = fadd float %h12, %c4
  %h13 = fmul float %s12, %x
  %s13 = fadd float %h13, %c3
  %h14 = fmul float %s13, %x
  %s14 = fadd float %h14, %c2
  %h15 = fmul float %s14, %x
  %s15 = fadd float %h15, %c1
  %h16 = fmul float %s15, %x
  %s16 = fadd float %h16, %c0
  %pout = getelementptr float, ptr %out, i64 %i
  store float %s16, ptr %pout
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; Eighteen invariant YMM vectors: ymm16 to ymm31 as well.
define void @poly8(ptr %out, ptr %in, ptr %c, i64 %n) #0 {
entry:
  %c0 = load <8 x float>, ptr %c, align 4
  %p1 = getelementptr <8 x float>, ptr %c, i64 1
  %c1 = load <8 x float>, ptr %p1, align 4
  %p2 = getelementptr <8 x float>, ptr %c, i64 2
  %c2 = load <8 x float>, ptr %p2, align 4
  %p3 = getelementptr <8 x float>, ptr %c, i64 3
  %c3 = load <8 x float>, ptr %p3, align 4
  %p4 = getelementptr <8 x float>, ptr %c, i64 4
  %c4 = load <8 x float>, ptr %p4, align 4
  %p5 = getelementptr <8 x float>, ptr %c, i64 5
  %c5 = load <8 x float>, ptr %p5, align 4
  %p6 = getelementptr <8 x float>, ptr %c, i64 6
  %c6 = load <8 x float>, ptr %p6, align 4
  %p7 = getelementptr <8 x float>, ptr %c, i64 7
  %c7 = load <8 x float>, ptr %p7, align 4
  %p8 = getelementptr <8 x float>, ptr %c, i64 8
  %c8 = load <8 x float>, ptr %p8, align 4
  %p9 = getelementptr <8 x float>, ptr %c, i64 9
  %c9 = load <8 x float>, ptr %p9, align 4
  %p10 = getelementptr <8 x float>, ptr %c, i64 10
  %c10 = load <8 x float>, ptr %p10, align 4
  %p11 = getelementptr <8 x float>, ptr %c, i64 11
  %c11 = load <8 x float>, ptr %p11, align 4
  %p12 = getelementptr <8 x float>, ptr %c, i64 12
  %c12 = load <8 x float>, ptr %p12, align 4
  %p13 = getelementptr <8 x float>, ptr %c, i64 13
  %c13 = load <8 x float>, ptr %p13, align 4
  %p14 = getelementptr <8 x float>, ptr %c, i64 14
  %c14 = load <8 x float>, ptr %p14, align 4
  %p15 = getelementptr <8 x float>, ptr %c, i64 15
  %c15 = load <8 x float>, ptr %p15, align 4
  %p16 = getelementptr <8 x float>, ptr %c, i64 16
  %c16 = load <8 x float>, ptr %p16, align 4
  %p17 = getelementptr <8 x float>, ptr %c, i64 17
  %c17 = load <8 x float>, ptr %p17, align 4
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %pin = getelementptr <8 x float>, ptr %in, i64 %i
  %x = load <8 x float>, ptr %pin, align 4
  %h1 = fmul <8 x float> %x, %c17
  %s1 = fadd <8 x float> %h1, %c16
  %h2 = fmul <8 x float> %s1, %x
  %s2 = fadd <8 x float> %h2, %c15
  %h3 = fmul <8 x float> %s2, %x
  %s3 = fadd <8 x float> %h3, %c14
  %h4 = fmul <8 x float> %s3, %x
  %s4 = fadd <8 x float> %h4, %c13
  %h5 = fmul <8 x float> %s4, %x
  %s5 = fadd <8 x float> %h5, %c12
  %h6 = fmul <8 x float> %s5, %x
  %s6 = fadd <8 x float> %h6, %c11
  %h7 = fmul <8 x float> %s6, %x
  %s7 = fadd <8 x float> %h7, %c10
  %h8 = fmul <8 x float> %s7, %x
  %s8 = fadd <8 x float> %h8, %c9
  %h9 = fmul <8 x float> %s8, %x
  %s9 = fadd <8 x float> %h9, %c8
  %h10 = fmul <8 x float> %s9, %x
  %s10 = fadd <8 x float> %h10, %c7
  %h11 = fmul <8 x float> %s10, %x
  %s11 = fadd <8 x float> %h11, %c6
  %h12 = fmul <8 x float> %s11, %x
  %s12 = fadd <8 x float> %h12, %c5
  %h13 = fmul <8 x float> %s12, %x
  %s13 = fadd <8 x float> %h13, %c4
  %h14 = fmul <8 x float> %s13, %x
  %s14 = fadd <8 x float> %h14, %c3
  %h15 = fmul <8 x float> %s14, %x
  %s15 = fadd <8 x float> %h15, %c2
  %h16 = fmul <8 x float> %s15, %x
  %s16 = fadd <8 x float> %h16, %c1
  %h17 = fmul <8 x float> %s16, %x
  %s17 = fadd <8 x float> %h17, %c0
  %pout = getelementptr <8 x float>, ptr %out, i64 %i
  store <8 x float> %s17, ptr %pout, align 4
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; Eighteen invariant vectors multiplied in by vpmullq, an instruction that
; is EVEX already and takes ymm16 to ymm31 without a VEX pair.
define void @mullq(ptr %out, ptr %in, ptr %c, i64 %n) #0 {
entry:
  %c0 = load <4 x i64>, ptr %c, align 8
  %p1 = getelementptr <4 x i64>, ptr %c, i64 1
  %c1 = load <4 x i64>, ptr %p1, align 8
  %p2 = getelementptr <4 x i64>, ptr %c, i64 2
  %c2 = load <4 x i64>, ptr %p2, align 8
  %p3 = getelementptr <4 x i64>, ptr %c, i64 3
  %c3 = load <4 x i64>, ptr %p3, align 8
  %p4 = getelementptr <4 x i64>, ptr %c, i64 4
  %c4 = load <4 x i64>, ptr %p4, align 8
  %p5 = getelementptr <4 x i64>, ptr %c, i64 5
  %c5 = load <4 x i64>, ptr %p5, align 8
  %p6 = getelementptr <4 x i64>, ptr %c, i64 6
  %c6 = load <4 x i64>, ptr %p6, align 8
  %p7 = getelementptr <4 x i64>, ptr %c, i64 7
  %c7 = load <4 x i64>, ptr %p7, align 8
  %p8 = getelementptr <4 x i64>, ptr %c, i64 8
  %c8 = load <4 x i64>, ptr %p8, align 8
  %p9 = getelementptr <4 x i64>, ptr %c, i64 9
  %c9 = load <4 x i64>, ptr %p9, align 8
  %p10 = getelementptr <4 x i64>, ptr %c, i64 10
  %c10 = load <4 x i64>, ptr %p10, align 8
  %p11 = getelementptr <4 x i64>, ptr %c, i64 11
  %c11 = load <4 x i64>, ptr %p11, align 8
  %p12 = getelementptr <4 x i64>, ptr %c, i64 12
  %c12 = load <4 x i64>, ptr %p12, align 8
  %p13 = getelementptr <4 x i64>, ptr %c, i64 13
  %c13 = load <4 x i64>, ptr %p13, align 8
  %p14 = getelementptr <4 x i64>, ptr %c, i64 14
  %c14 = load <4 x i64>, ptr %p14, align 8
  %p15 = getelementptr <4 x i64>, ptr %c, i64 15
  %c15 = load <4 x i64>, ptr %p15, align 8
  %p16 = getelementptr <4 x i64>, ptr %c, i64 16
  %c16 = load <4 x i64>, ptr %p16, align 8
  %p17 = getelementptr <4 x i64>, ptr %c, i64 17
  %c17 = load <4 x i64>, ptr %p17, align 8
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %pin = getelementptr <4 x i64>, ptr %in, i64 %i
  %x = load <4 x i64>, ptr %pin, align 8
  %m0 = mul <4 x i64> %x, %c17
  %a0 = add <4 x i64> %m0, %c16
  %m1 = mul <4 x i64> %a0, %c15
  %a1 = add <4 x i64> %m1, %c14
  %m2 = mul <4 x i64> %a1, %c13
  %a2 = add <4 x i64> %m2, %c12
  %m3 = mul <4 x i64> %a2, %c11
  %a3 = add <4 x i64> %m3, %c10
  %m4 = mul <4 x i64> %a3, %c9
  %a4 = add <4 x i64> %m4, %c8
  %m5 = mul <4 x i64> %a4, %c7
  %a5 = add <4 x i64> %m5, %c6
  %m6 = mul <4 x i64> %a5, %c5
  %a6 = add <4 x i64> %m6, %c4
  %m7 = mul <4 x i64> %a6, %c3
  %a7 = add <4 x i64> %m7, %c2
  %m8 = mul <4 x i64> %a7, %c1
  %a8 = add <4 x i64> %m8, %c0
  %pout = getelementptr <4 x i64>, ptr %out, i64 %i
  store <4 x i64> %a8, ptr %pout, align 8
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; The source of vcvtsi2ss that only the upper lanes come from, which the
; false dependency breaking picks, stays in xmm0 to xmm15 with the
; destination there: xmm16 to xmm31 would need the EVEX opcode.
define void @convert(ptr %out, ptr %in, i64 %n) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %pin = getelementptr i32, ptr %in, i64 %i
  %x = load i32, ptr %pin
  %f = sitofp i32 %x to float
  %pout = getelementptr float, ptr %out, i64 %i
  store float %f, ptr %pout
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

attributes #0 = { "target-features"="+avx2,+avx512f,+avx512vl,+avx512dq,+avx512bw,+sse4.1" "min-legal-vector-width"="256" }
