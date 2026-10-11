; YMM registers under AVX2 (doc/x86_vectors.md): broadcasts of scalars,
; reductions, conversions, a loop carrying a 256-bit value, more live 256-bit
; values than registers, which spill to 32-byte slots across a call, and one
; live across a call. vector_ymm_check.ll runs them against llc's results.

define void @loop_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %acc = phi <8 x i32> [ zeroinitializer, %entry ], [ %acc.next, %loop ]
  %p = getelementptr i32, ptr %in, i64 %i
  %v = load <8 x i32>, ptr %p, align 4
  %m = mul <8 x i32> %v, splat (i32 7)
  %acc.next = add <8 x i32> %acc, %m
  %i.next = add i64 %i, 8
  %c = icmp ult i64 %i.next, 56
  br i1 %c, label %loop, label %done
done:
  store <8 x i32> %acc.next, ptr %out, align 4
  ret void
}

define void @pressure_v8f32(ptr %in, ptr %in2, ptr %out) #0 {
  %p0 = getelementptr float, ptr %in, i64 0
  %a0 = load <8 x float>, ptr %p0, align 4
  %q0 = getelementptr float, ptr %in2, i64 0
  %b0 = load <8 x float>, ptr %q0, align 4
  %x0 = fmul <8 x float> %a0, %b0
  %p1 = getelementptr float, ptr %in, i64 2
  %a1 = load <8 x float>, ptr %p1, align 4
  %q1 = getelementptr float, ptr %in2, i64 1
  %b1 = load <8 x float>, ptr %q1, align 4
  %x1 = fmul <8 x float> %a1, %b1
  %p2 = getelementptr float, ptr %in, i64 4
  %a2 = load <8 x float>, ptr %p2, align 4
  %q2 = getelementptr float, ptr %in2, i64 2
  %b2 = load <8 x float>, ptr %q2, align 4
  %x2 = fmul <8 x float> %a2, %b2
  %p3 = getelementptr float, ptr %in, i64 6
  %a3 = load <8 x float>, ptr %p3, align 4
  %q3 = getelementptr float, ptr %in2, i64 3
  %b3 = load <8 x float>, ptr %q3, align 4
  %x3 = fmul <8 x float> %a3, %b3
  %p4 = getelementptr float, ptr %in, i64 8
  %a4 = load <8 x float>, ptr %p4, align 4
  %q4 = getelementptr float, ptr %in2, i64 4
  %b4 = load <8 x float>, ptr %q4, align 4
  %x4 = fmul <8 x float> %a4, %b4
  %p5 = getelementptr float, ptr %in, i64 10
  %a5 = load <8 x float>, ptr %p5, align 4
  %q5 = getelementptr float, ptr %in2, i64 5
  %b5 = load <8 x float>, ptr %q5, align 4
  %x5 = fmul <8 x float> %a5, %b5
  %p6 = getelementptr float, ptr %in, i64 12
  %a6 = load <8 x float>, ptr %p6, align 4
  %q6 = getelementptr float, ptr %in2, i64 6
  %b6 = load <8 x float>, ptr %q6, align 4
  %x6 = fmul <8 x float> %a6, %b6
  %p7 = getelementptr float, ptr %in, i64 14
  %a7 = load <8 x float>, ptr %p7, align 4
  %q7 = getelementptr float, ptr %in2, i64 7
  %b7 = load <8 x float>, ptr %q7, align 4
  %x7 = fmul <8 x float> %a7, %b7
  %p8 = getelementptr float, ptr %in, i64 16
  %a8 = load <8 x float>, ptr %p8, align 4
  %q8 = getelementptr float, ptr %in2, i64 8
  %b8 = load <8 x float>, ptr %q8, align 4
  %x8 = fmul <8 x float> %a8, %b8
  %p9 = getelementptr float, ptr %in, i64 18
  %a9 = load <8 x float>, ptr %p9, align 4
  %q9 = getelementptr float, ptr %in2, i64 9
  %b9 = load <8 x float>, ptr %q9, align 4
  %x9 = fmul <8 x float> %a9, %b9
  %p10 = getelementptr float, ptr %in, i64 20
  %a10 = load <8 x float>, ptr %p10, align 4
  %q10 = getelementptr float, ptr %in2, i64 10
  %b10 = load <8 x float>, ptr %q10, align 4
  %x10 = fmul <8 x float> %a10, %b10
  %p11 = getelementptr float, ptr %in, i64 22
  %a11 = load <8 x float>, ptr %p11, align 4
  %q11 = getelementptr float, ptr %in2, i64 11
  %b11 = load <8 x float>, ptr %q11, align 4
  %x11 = fmul <8 x float> %a11, %b11
  %p12 = getelementptr float, ptr %in, i64 24
  %a12 = load <8 x float>, ptr %p12, align 4
  %q12 = getelementptr float, ptr %in2, i64 12
  %b12 = load <8 x float>, ptr %q12, align 4
  %x12 = fmul <8 x float> %a12, %b12
  %p13 = getelementptr float, ptr %in, i64 26
  %a13 = load <8 x float>, ptr %p13, align 4
  %q13 = getelementptr float, ptr %in2, i64 13
  %b13 = load <8 x float>, ptr %q13, align 4
  %x13 = fmul <8 x float> %a13, %b13
  %p14 = getelementptr float, ptr %in, i64 28
  %a14 = load <8 x float>, ptr %p14, align 4
  %q14 = getelementptr float, ptr %in2, i64 14
  %b14 = load <8 x float>, ptr %q14, align 4
  %x14 = fmul <8 x float> %a14, %b14
  %p15 = getelementptr float, ptr %in, i64 30
  %a15 = load <8 x float>, ptr %p15, align 4
  %q15 = getelementptr float, ptr %in2, i64 15
  %b15 = load <8 x float>, ptr %q15, align 4
  %x15 = fmul <8 x float> %a15, %b15
  %p16 = getelementptr float, ptr %in, i64 32
  %a16 = load <8 x float>, ptr %p16, align 4
  %q16 = getelementptr float, ptr %in2, i64 16
  %b16 = load <8 x float>, ptr %q16, align 4
  %x16 = fmul <8 x float> %a16, %b16
  %p17 = getelementptr float, ptr %in, i64 34
  %a17 = load <8 x float>, ptr %p17, align 4
  %q17 = getelementptr float, ptr %in2, i64 17
  %b17 = load <8 x float>, ptr %q17, align 4
  %x17 = fmul <8 x float> %a17, %b17
  %p18 = getelementptr float, ptr %in, i64 36
  %a18 = load <8 x float>, ptr %p18, align 4
  %q18 = getelementptr float, ptr %in2, i64 18
  %b18 = load <8 x float>, ptr %q18, align 4
  %x18 = fmul <8 x float> %a18, %b18
  %p19 = getelementptr float, ptr %in, i64 38
  %a19 = load <8 x float>, ptr %p19, align 4
  %q19 = getelementptr float, ptr %in2, i64 19
  %b19 = load <8 x float>, ptr %q19, align 4
  %x19 = fmul <8 x float> %a19, %b19
  call void @opaque()
  %y = load <8 x float>, ptr %out, align 4
  %t0 = fadd <8 x float> %x0, %y
  %t1 = fadd <8 x float> %x1, %y
  %t2 = fadd <8 x float> %x2, %y
  %t3 = fadd <8 x float> %x3, %y
  %t4 = fadd <8 x float> %x4, %y
  %t5 = fadd <8 x float> %x5, %y
  %t6 = fadd <8 x float> %x6, %y
  %t7 = fadd <8 x float> %x7, %y
  %t8 = fadd <8 x float> %x8, %y
  %t9 = fadd <8 x float> %x9, %y
  %t10 = fadd <8 x float> %x10, %y
  %t11 = fadd <8 x float> %x11, %y
  %t12 = fadd <8 x float> %x12, %y
  %t13 = fadd <8 x float> %x13, %y
  %t14 = fadd <8 x float> %x14, %y
  %t15 = fadd <8 x float> %x15, %y
  %t16 = fadd <8 x float> %x16, %y
  %t17 = fadd <8 x float> %x17, %y
  %t18 = fadd <8 x float> %x18, %y
  %t19 = fadd <8 x float> %x19, %y
  %s18 = fsub <8 x float> %t18, %t19
  %s17 = fsub <8 x float> %t17, %s18
  %s16 = fsub <8 x float> %t16, %s17
  %s15 = fsub <8 x float> %t15, %s16
  %s14 = fsub <8 x float> %t14, %s15
  %s13 = fsub <8 x float> %t13, %s14
  %s12 = fsub <8 x float> %t12, %s13
  %s11 = fsub <8 x float> %t11, %s12
  %s10 = fsub <8 x float> %t10, %s11
  %s9 = fsub <8 x float> %t9, %s10
  %s8 = fsub <8 x float> %t8, %s9
  %s7 = fsub <8 x float> %t7, %s8
  %s6 = fsub <8 x float> %t6, %s7
  %s5 = fsub <8 x float> %t5, %s6
  %s4 = fsub <8 x float> %t4, %s5
  %s3 = fsub <8 x float> %t3, %s4
  %s2 = fsub <8 x float> %t2, %s3
  %s1 = fsub <8 x float> %t1, %s2
  %s0 = fsub <8 x float> %t0, %s1
  store <8 x float> %s0, ptr %out, align 4
  ret void
}

declare void @opaque()

define void @call_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 8
  %b = load <4 x i64>, ptr %in2, align 8
  %c = add <4 x i64> %a, %b
  call void @opaque()
  %d = mul <4 x i64> %c, %a
  store <4 x i64> %d, ptr %out, align 8
  ret void
}

define void @splat_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %x = load i32, ptr %in2, align 4
  %a = load <8 x i32>, ptr %in, align 4
  %i = insertelement <8 x i32> poison, i32 %x, i64 0
  %s = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = mul <8 x i32> %a, %s
  store <8 x i32> %r, ptr %out, align 4
  ret void
}

define void @splat_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %x = load double, ptr %in2, align 8
  %a = load <4 x double>, ptr %in, align 8
  %i = insertelement <4 x double> poison, double %x, i64 0
  %s = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %r = fmul <4 x double> %a, %s
  store <4 x double> %r, ptr %out, align 8
  ret void
}

define void @splat_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %x = load i8, ptr %in2, align 1
  %a = load <32 x i8>, ptr %in, align 1
  %i = insertelement <32 x i8> poison, i8 %x, i64 0
  %s = shufflevector <32 x i8> %i, <32 x i8> poison, <32 x i32> zeroinitializer
  %r = add <32 x i8> %a, %s
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @splat_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %x = load i16, ptr %in2, align 2
  %a = load <16 x i16>, ptr %in, align 2
  %i = insertelement <16 x i16> poison, i16 %x, i64 0
  %s = shufflevector <16 x i16> %i, <16 x i16> poison, <16 x i32> zeroinitializer
  %r = mul <16 x i16> %a, %s
  store <16 x i16> %r, ptr %out, align 2
  ret void
}

define void @splat_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %x = load i64, ptr %in2, align 8
  %a = load <4 x i64>, ptr %in, align 8
  %i = insertelement <4 x i64> poison, i64 %x, i64 0
  %s = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %r = mul <4 x i64> %a, %s
  store <4 x i64> %r, ptr %out, align 8
  ret void
}

define void @splat_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %x = load float, ptr %in2, align 4
  %a = load <8 x float>, ptr %in, align 4
  %i = insertelement <8 x float> poison, float %x, i64 0
  %s = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %r = fmul <8 x float> %a, %s
  store <8 x float> %r, ptr %out, align 4
  ret void
}

define void @reduce_add_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 4
  %b = load <8 x i32>, ptr %in2, align 4
  %c = mul <8 x i32> %a, %b
  %r = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %c)
  store i32 %r, ptr %out, align 4
  ret void
}

define void @reduce_add_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 8
  %b = load <4 x i64>, ptr %in2, align 8
  %c = mul <4 x i64> %a, %b
  %r = call i64 @llvm.vector.reduce.add.v4i64(<4 x i64> %c)
  store i64 %r, ptr %out, align 8
  ret void
}

define void @reduce_xor_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %c = mul <32 x i8> %a, %b
  %r = call i8 @llvm.vector.reduce.xor.v32i8(<32 x i8> %c)
  store i8 %r, ptr %out, align 1
  ret void
}

define void @reduce_or_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 2
  %b = load <16 x i16>, ptr %in2, align 2
  %c = mul <16 x i16> %a, %b
  %r = call i16 @llvm.vector.reduce.or.v16i16(<16 x i16> %c)
  store i16 %r, ptr %out, align 2
  ret void
}

define void @reduce_add_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 4
  %b = load <16 x i32>, ptr %in2, align 4
  %c = mul <16 x i32> %a, %b
  %r = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %c)
  store i32 %r, ptr %out, align 4
  ret void
}

define void @reduce_and_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 4
  %b = load <8 x i32>, ptr %in2, align 4
  %c = mul <8 x i32> %a, %b
  %r = call i32 @llvm.vector.reduce.and.v8i32(<8 x i32> %c)
  store i32 %r, ptr %out, align 4
  ret void
}

; Conversions between i32 and float lanes, which keep their width.
define void @sitofp_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 4
  %f = sitofp <8 x i32> %a to <8 x float>
  %g = fmul <8 x float> %f, splat (float 0.5)
  store <8 x float> %g, ptr %out, align 4
  ret void
}
define void @uitofp_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 4
  %f = uitofp <8 x i32> %a to <8 x float>
  store <8 x float> %f, ptr %out, align 4
  ret void
}
define void @fptosi_v8f32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 4
  %s = ashr <8 x i32> %a, splat (i32 8)
  %f = sitofp <8 x i32> %s to <8 x float>
  %h = fmul <8 x float> %f, splat (float 0.25)
  %r = fptosi <8 x float> %h to <8 x i32>
  store <8 x i32> %r, ptr %out, align 4
  ret void
}
; Conversions between 128-bit vectors in XMM registers and 256-bit ones in
; YMM registers, and wider ones taken apart and put together in halves.
define void @zext_v4i32_i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 4
  %r = zext <4 x i32> %a to <4 x i64>
  %s = add <4 x i64> %r, splat (i64 3)
  store <4 x i64> %s, ptr %out, align 8
  ret void
}

define void @sext_v8i16_i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 2
  %r = sext <8 x i16> %a to <8 x i32>
  %s = mul <8 x i32> %r, %r
  store <8 x i32> %s, ptr %out, align 4
  ret void
}

define void @zext_v8i8_i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %r = zext <8 x i8> %a to <8 x i32>
  %s = add <8 x i32> %r, splat (i32 9)
  store <8 x i32> %s, ptr %out, align 4
  ret void
}

define void @zext_v8i32_i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 4
  %b = add <8 x i32> %a, splat (i32 5)
  %r = zext <8 x i32> %b to <8 x i64>
  store <8 x i64> %r, ptr %out, align 8
  ret void
}

define void @trunc_v4i64_i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 8
  %b = mul <4 x i64> %a, splat (i64 7)
  %r = trunc <4 x i64> %b to <4 x i32>
  store <4 x i32> %r, ptr %out, align 4
  ret void
}

define void @trunc_v8i32_i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 4
  %b = add <8 x i32> %a, splat (i32 1)
  %r = trunc <8 x i32> %b to <8 x i16>
  store <8 x i16> %r, ptr %out, align 2
  ret void
}

define void @trunc_v16i16_i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 2
  %b = add <16 x i16> %a, splat (i16 1)
  %r = trunc <16 x i16> %b to <16 x i8>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @trunc_v8i64_i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i64>, ptr %in, align 8
  %b = add <8 x i64> %a, splat (i64 1)
  %r = trunc <8 x i64> %b to <8 x i32>
  %s = add <8 x i32> %r, splat (i32 2)
  store <8 x i32> %s, ptr %out, align 4
  ret void
}

define void @trunc_v4i64_i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 8
  %b = add <4 x i64> %a, splat (i64 1)
  %r = trunc <4 x i64> %b to <4 x i8>
  store <4 x i8> %r, ptr %out, align 1
  ret void
}

define void @fpext_v4f32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x float>, ptr %in, align 4
  %r = fpext <4 x float> %a to <4 x double>
  %s = fmul <4 x double> %r, splat (double 3.0)
  store <4 x double> %s, ptr %out, align 8
  ret void
}

define void @fptrunc_v4f64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x double>, ptr %in, align 8
  %b = fmul <4 x double> %a, splat (double 0.5)
  %r = fptrunc <4 x double> %b to <4 x float>
  store <4 x float> %r, ptr %out, align 4
  ret void
}

define void @sitofp_v4i32_f64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 4
  %r = sitofp <4 x i32> %a to <4 x double>
  %s = fadd <4 x double> %r, splat (double 0.25)
  store <4 x double> %s, ptr %out, align 8
  ret void
}

define void @fptosi_v4f64_i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 4
  %d = sitofp <4 x i32> %a to <4 x double>
  %h = fmul <4 x double> %d, splat (double 0.75)
  %r = fptosi <4 x double> %h to <4 x i32>
  store <4 x i32> %r, ptr %out, align 4
  ret void
}
define void @zext_v16i16_i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 2
  %b = add <16 x i16> %a, splat (i16 1)
  %r = zext <16 x i16> %b to <16 x i64>
  store <16 x i64> %r, ptr %out, align 8
  ret void
}
define void @trunc_v16i64_i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i64>, ptr %in, align 8
  %b = add <16 x i64> %a, splat (i64 1)
  %r = trunc <16 x i64> %b to <16 x i16>
  %s = add <16 x i16> %r, splat (i16 3)
  store <16 x i16> %s, ptr %out, align 2
  ret void
}
; A splat of lane 0 of a loaded vector, no broadcast of a scalar: the graph
; stays on 128-bit pieces.
define void @splat_lane_v8f32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x float>, ptr %in, align 4
  %s = shufflevector <8 x float> %a, <8 x float> poison, <8 x i32> zeroinitializer
  %b = load <8 x float>, ptr %in2, align 4
  %r = fadd <8 x float> %s, %b
  store <8 x float> %r, ptr %out, align 4
  ret void
}

; Lanes taken out of and put into the 128-bit half that holds them.
define void @extract_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 4
  %b = load <8 x i32>, ptr %in2, align 4
  %c = mul <8 x i32> %a, %b
  %x = extractelement <8 x i32> %c, i64 6
  %y = extractelement <8 x i32> %c, i64 1
  %z = add i32 %x, %y
  store i32 %z, ptr %out, align 4
  ret void
}
define void @extract_v4f64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x double>, ptr %in, align 8
  %c = fmul <4 x double> %a, %a
  %x = extractelement <4 x double> %c, i64 3
  %y = extractelement <4 x double> %c, i64 0
  %z = fadd double %x, %y
  store double %z, ptr %out, align 8
  ret void
}
define void @build_v4f64(ptr %in, ptr %in2, ptr %out) #0 {
  %x0 = load double, ptr %in, align 8
  %p1 = getelementptr double, ptr %in, i64 3
  %x1 = load double, ptr %p1, align 8
  %p2 = getelementptr double, ptr %in, i64 5
  %x2 = load double, ptr %p2, align 8
  %p3 = getelementptr double, ptr %in, i64 7
  %x3 = load double, ptr %p3, align 8
  %v0 = insertelement <4 x double> poison, double %x0, i64 0
  %v1 = insertelement <4 x double> %v0, double %x1, i64 1
  %v2 = insertelement <4 x double> %v1, double %x2, i64 2
  %v3 = insertelement <4 x double> %v2, double %x3, i64 3
  %b = load <4 x double>, ptr %in2, align 8
  %r = fmul <4 x double> %v3, %b
  store <4 x double> %r, ptr %out, align 8
  ret void
}
define void @build_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %b = load <8 x i32>, ptr %in2, align 4
  %x = load i32, ptr %in, align 4
  %p = getelementptr i32, ptr %in, i64 9
  %y = load i32, ptr %p, align 4
  %v = insertelement <8 x i32> %b, i32 %x, i64 2
  %w = insertelement <8 x i32> %v, i32 %y, i64 5
  %r = add <8 x i32> %w, %b
  store <8 x i32> %r, ptr %out, align 4
  ret void
}
define void @extract_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %c = add <32 x i8> %a, %a
  %x = extractelement <32 x i8> %c, i64 30
  %y = extractelement <32 x i8> %c, i64 7
  %z = xor i8 %x, %y
  store i8 %z, ptr %out, align 1
  ret void
}
; Twenty broadcasts live in a loop of tied multiply-adds: XMM and YMM values
; take registers from each other.
define void @splat_pressure(ptr %in, ptr %in2, ptr %out) #0 {
entry:
  %p0 = getelementptr float, ptr %in2, i64 0
  %f0 = load float, ptr %p0, align 4
  %g0 = fmul float %f0, %f0
  %i0 = insertelement <8 x float> poison, float %g0, i64 0
  %b0 = shufflevector <8 x float> %i0, <8 x float> poison, <8 x i32> zeroinitializer
  %p1 = getelementptr float, ptr %in2, i64 1
  %f1 = load float, ptr %p1, align 4
  %g1 = fmul float %f1, %f1
  %i1 = insertelement <8 x float> poison, float %g1, i64 0
  %b1 = shufflevector <8 x float> %i1, <8 x float> poison, <8 x i32> zeroinitializer
  %p2 = getelementptr float, ptr %in2, i64 2
  %f2 = load float, ptr %p2, align 4
  %g2 = fmul float %f2, %f2
  %i2 = insertelement <8 x float> poison, float %g2, i64 0
  %b2 = shufflevector <8 x float> %i2, <8 x float> poison, <8 x i32> zeroinitializer
  %p3 = getelementptr float, ptr %in2, i64 3
  %f3 = load float, ptr %p3, align 4
  %g3 = fmul float %f3, %f3
  %i3 = insertelement <8 x float> poison, float %g3, i64 0
  %b3 = shufflevector <8 x float> %i3, <8 x float> poison, <8 x i32> zeroinitializer
  %p4 = getelementptr float, ptr %in2, i64 4
  %f4 = load float, ptr %p4, align 4
  %g4 = fmul float %f4, %f4
  %i4 = insertelement <8 x float> poison, float %g4, i64 0
  %b4 = shufflevector <8 x float> %i4, <8 x float> poison, <8 x i32> zeroinitializer
  %p5 = getelementptr float, ptr %in2, i64 5
  %f5 = load float, ptr %p5, align 4
  %g5 = fmul float %f5, %f5
  %i5 = insertelement <8 x float> poison, float %g5, i64 0
  %b5 = shufflevector <8 x float> %i5, <8 x float> poison, <8 x i32> zeroinitializer
  %p6 = getelementptr float, ptr %in2, i64 6
  %f6 = load float, ptr %p6, align 4
  %g6 = fmul float %f6, %f6
  %i6 = insertelement <8 x float> poison, float %g6, i64 0
  %b6 = shufflevector <8 x float> %i6, <8 x float> poison, <8 x i32> zeroinitializer
  %p7 = getelementptr float, ptr %in2, i64 7
  %f7 = load float, ptr %p7, align 4
  %g7 = fmul float %f7, %f7
  %i7 = insertelement <8 x float> poison, float %g7, i64 0
  %b7 = shufflevector <8 x float> %i7, <8 x float> poison, <8 x i32> zeroinitializer
  %p8 = getelementptr float, ptr %in2, i64 8
  %f8 = load float, ptr %p8, align 4
  %g8 = fmul float %f8, %f8
  %i8 = insertelement <8 x float> poison, float %g8, i64 0
  %b8 = shufflevector <8 x float> %i8, <8 x float> poison, <8 x i32> zeroinitializer
  %p9 = getelementptr float, ptr %in2, i64 9
  %f9 = load float, ptr %p9, align 4
  %g9 = fmul float %f9, %f9
  %i9 = insertelement <8 x float> poison, float %g9, i64 0
  %b9 = shufflevector <8 x float> %i9, <8 x float> poison, <8 x i32> zeroinitializer
  %p10 = getelementptr float, ptr %in2, i64 10
  %f10 = load float, ptr %p10, align 4
  %g10 = fmul float %f10, %f10
  %i10 = insertelement <8 x float> poison, float %g10, i64 0
  %b10 = shufflevector <8 x float> %i10, <8 x float> poison, <8 x i32> zeroinitializer
  %p11 = getelementptr float, ptr %in2, i64 11
  %f11 = load float, ptr %p11, align 4
  %g11 = fmul float %f11, %f11
  %i11 = insertelement <8 x float> poison, float %g11, i64 0
  %b11 = shufflevector <8 x float> %i11, <8 x float> poison, <8 x i32> zeroinitializer
  %p12 = getelementptr float, ptr %in2, i64 12
  %f12 = load float, ptr %p12, align 4
  %g12 = fmul float %f12, %f12
  %i12 = insertelement <8 x float> poison, float %g12, i64 0
  %b12 = shufflevector <8 x float> %i12, <8 x float> poison, <8 x i32> zeroinitializer
  %p13 = getelementptr float, ptr %in2, i64 13
  %f13 = load float, ptr %p13, align 4
  %g13 = fmul float %f13, %f13
  %i13 = insertelement <8 x float> poison, float %g13, i64 0
  %b13 = shufflevector <8 x float> %i13, <8 x float> poison, <8 x i32> zeroinitializer
  %p14 = getelementptr float, ptr %in2, i64 14
  %f14 = load float, ptr %p14, align 4
  %g14 = fmul float %f14, %f14
  %i14 = insertelement <8 x float> poison, float %g14, i64 0
  %b14 = shufflevector <8 x float> %i14, <8 x float> poison, <8 x i32> zeroinitializer
  %p15 = getelementptr float, ptr %in2, i64 15
  %f15 = load float, ptr %p15, align 4
  %g15 = fmul float %f15, %f15
  %i15 = insertelement <8 x float> poison, float %g15, i64 0
  %b15 = shufflevector <8 x float> %i15, <8 x float> poison, <8 x i32> zeroinitializer
  %p16 = getelementptr float, ptr %in2, i64 16
  %f16 = load float, ptr %p16, align 4
  %g16 = fmul float %f16, %f16
  %i16 = insertelement <8 x float> poison, float %g16, i64 0
  %b16 = shufflevector <8 x float> %i16, <8 x float> poison, <8 x i32> zeroinitializer
  %p17 = getelementptr float, ptr %in2, i64 17
  %f17 = load float, ptr %p17, align 4
  %g17 = fmul float %f17, %f17
  %i17 = insertelement <8 x float> poison, float %g17, i64 0
  %b17 = shufflevector <8 x float> %i17, <8 x float> poison, <8 x i32> zeroinitializer
  %p18 = getelementptr float, ptr %in2, i64 18
  %f18 = load float, ptr %p18, align 4
  %g18 = fmul float %f18, %f18
  %i18 = insertelement <8 x float> poison, float %g18, i64 0
  %b18 = shufflevector <8 x float> %i18, <8 x float> poison, <8 x i32> zeroinitializer
  %p19 = getelementptr float, ptr %in2, i64 19
  %f19 = load float, ptr %p19, align 4
  %g19 = fmul float %f19, %f19
  %i19 = insertelement <8 x float> poison, float %g19, i64 0
  %b19 = shufflevector <8 x float> %i19, <8 x float> poison, <8 x i32> zeroinitializer
  br label %loop
loop:
  %j = phi i64 [ 0, %entry ], [ %j.next, %loop ]
  %acc = phi <8 x float> [ zeroinitializer, %entry ], [ %a19, %loop ]
  %o0 = add i64 %j, 0
  %q0 = getelementptr float, ptr %in, i64 %o0
  %v0 = load <8 x float>, ptr %q0, align 4
  %a0 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b0, <8 x float> %v0, <8 x float> %acc)
  %o1 = add i64 %j, 1
  %q1 = getelementptr float, ptr %in, i64 %o1
  %v1 = load <8 x float>, ptr %q1, align 4
  %a1 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b1, <8 x float> %v1, <8 x float> %a0)
  %o2 = add i64 %j, 2
  %q2 = getelementptr float, ptr %in, i64 %o2
  %v2 = load <8 x float>, ptr %q2, align 4
  %a2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b2, <8 x float> %v2, <8 x float> %a1)
  %o3 = add i64 %j, 3
  %q3 = getelementptr float, ptr %in, i64 %o3
  %v3 = load <8 x float>, ptr %q3, align 4
  %a3 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b3, <8 x float> %v3, <8 x float> %a2)
  %o4 = add i64 %j, 4
  %q4 = getelementptr float, ptr %in, i64 %o4
  %v4 = load <8 x float>, ptr %q4, align 4
  %a4 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b4, <8 x float> %v4, <8 x float> %a3)
  %o5 = add i64 %j, 5
  %q5 = getelementptr float, ptr %in, i64 %o5
  %v5 = load <8 x float>, ptr %q5, align 4
  %a5 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b5, <8 x float> %v5, <8 x float> %a4)
  %o6 = add i64 %j, 6
  %q6 = getelementptr float, ptr %in, i64 %o6
  %v6 = load <8 x float>, ptr %q6, align 4
  %a6 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b6, <8 x float> %v6, <8 x float> %a5)
  %o7 = add i64 %j, 7
  %q7 = getelementptr float, ptr %in, i64 %o7
  %v7 = load <8 x float>, ptr %q7, align 4
  %a7 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b7, <8 x float> %v7, <8 x float> %a6)
  %o8 = add i64 %j, 8
  %q8 = getelementptr float, ptr %in, i64 %o8
  %v8 = load <8 x float>, ptr %q8, align 4
  %a8 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b8, <8 x float> %v8, <8 x float> %a7)
  %o9 = add i64 %j, 9
  %q9 = getelementptr float, ptr %in, i64 %o9
  %v9 = load <8 x float>, ptr %q9, align 4
  %a9 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b9, <8 x float> %v9, <8 x float> %a8)
  %o10 = add i64 %j, 10
  %q10 = getelementptr float, ptr %in, i64 %o10
  %v10 = load <8 x float>, ptr %q10, align 4
  %a10 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b10, <8 x float> %v10, <8 x float> %a9)
  %o11 = add i64 %j, 11
  %q11 = getelementptr float, ptr %in, i64 %o11
  %v11 = load <8 x float>, ptr %q11, align 4
  %a11 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b11, <8 x float> %v11, <8 x float> %a10)
  %o12 = add i64 %j, 12
  %q12 = getelementptr float, ptr %in, i64 %o12
  %v12 = load <8 x float>, ptr %q12, align 4
  %a12 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b12, <8 x float> %v12, <8 x float> %a11)
  %o13 = add i64 %j, 13
  %q13 = getelementptr float, ptr %in, i64 %o13
  %v13 = load <8 x float>, ptr %q13, align 4
  %a13 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b13, <8 x float> %v13, <8 x float> %a12)
  %o14 = add i64 %j, 14
  %q14 = getelementptr float, ptr %in, i64 %o14
  %v14 = load <8 x float>, ptr %q14, align 4
  %a14 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b14, <8 x float> %v14, <8 x float> %a13)
  %o15 = add i64 %j, 15
  %q15 = getelementptr float, ptr %in, i64 %o15
  %v15 = load <8 x float>, ptr %q15, align 4
  %a15 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b15, <8 x float> %v15, <8 x float> %a14)
  %o16 = add i64 %j, 16
  %q16 = getelementptr float, ptr %in, i64 %o16
  %v16 = load <8 x float>, ptr %q16, align 4
  %a16 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b16, <8 x float> %v16, <8 x float> %a15)
  %o17 = add i64 %j, 17
  %q17 = getelementptr float, ptr %in, i64 %o17
  %v17 = load <8 x float>, ptr %q17, align 4
  %a17 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b17, <8 x float> %v17, <8 x float> %a16)
  %o18 = add i64 %j, 18
  %q18 = getelementptr float, ptr %in, i64 %o18
  %v18 = load <8 x float>, ptr %q18, align 4
  %a18 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b18, <8 x float> %v18, <8 x float> %a17)
  %o19 = add i64 %j, 19
  %q19 = getelementptr float, ptr %in, i64 %o19
  %v19 = load <8 x float>, ptr %q19, align 4
  %a19 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b19, <8 x float> %v19, <8 x float> %a18)
  %j.next = add i64 %j, 1
  %c = icmp ult i64 %j.next, 32
  br i1 %c, label %loop, label %done
done:
  store <8 x float> %a19, ptr %out, align 4
  ret void
}

declare <8 x float> @llvm.fmuladd.v8f32(<8 x float>, <8 x float>, <8 x float>)

attributes #0 = { "target-cpu"="haswell" }
