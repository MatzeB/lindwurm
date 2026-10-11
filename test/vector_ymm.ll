; YMM registers under AVX2 (doc/x86_vectors.md): broadcasts of scalars,
; reductions, a loop carrying a 256-bit value, more live 256-bit values than
; registers, which spill to 32-byte slots across a call, and one live across
; a call. vector_ymm_check.ll runs them against llc's results.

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

attributes #0 = { "target-cpu"="haswell" }
