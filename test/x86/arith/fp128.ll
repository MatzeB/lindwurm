target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@t_constant = internal global fp128 0xL8469898CC51701B84000921FB54442D1, align 16

define void @t_fadd(ptr %in, ptr %out) #2 {
  %dx.p = getelementptr i8, ptr %in, i64 1024
  %dx = load double, ptr %dx.p, align 1
  %dy.p = getelementptr i8, ptr %in, i64 1032
  %dy = load double, ptr %dy.p, align 1
  %x = fpext double %dx to fp128
  %y = fpext double %dy to fp128
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load fp128, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 16
  %ry = load fp128, ptr %ry.p, align 1
  %a = fadd fp128 %x, %y
  %b = fadd fp128 %rx, %ry
  %o0 = getelementptr i8, ptr %out, i64 0
  store fp128 %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store fp128 %b, ptr %o1, align 1
  ret void
}

define void @t_fsub(ptr %in, ptr %out) #2 {
  %dx.p = getelementptr i8, ptr %in, i64 1024
  %dx = load double, ptr %dx.p, align 1
  %dy.p = getelementptr i8, ptr %in, i64 1032
  %dy = load double, ptr %dy.p, align 1
  %x = fpext double %dx to fp128
  %y = fpext double %dy to fp128
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load fp128, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 16
  %ry = load fp128, ptr %ry.p, align 1
  %a = fsub fp128 %x, %y
  %b = fsub fp128 %rx, %ry
  %o0 = getelementptr i8, ptr %out, i64 0
  store fp128 %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store fp128 %b, ptr %o1, align 1
  ret void
}

define void @t_fmul(ptr %in, ptr %out) #2 {
  %dx.p = getelementptr i8, ptr %in, i64 1024
  %dx = load double, ptr %dx.p, align 1
  %dy.p = getelementptr i8, ptr %in, i64 1032
  %dy = load double, ptr %dy.p, align 1
  %x = fpext double %dx to fp128
  %y = fpext double %dy to fp128
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load fp128, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 16
  %ry = load fp128, ptr %ry.p, align 1
  %a = fmul fp128 %x, %y
  %b = fmul fp128 %rx, %ry
  %o0 = getelementptr i8, ptr %out, i64 0
  store fp128 %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store fp128 %b, ptr %o1, align 1
  ret void
}

define void @t_fdiv(ptr %in, ptr %out) #2 {
  %dx.p = getelementptr i8, ptr %in, i64 1024
  %dx = load double, ptr %dx.p, align 1
  %dy.p = getelementptr i8, ptr %in, i64 1032
  %dy = load double, ptr %dy.p, align 1
  %x = fpext double %dx to fp128
  %y = fpext double %dy to fp128
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load fp128, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 16
  %ry = load fp128, ptr %ry.p, align 1
  %a = fdiv fp128 %x, %y
  %b = fdiv fp128 %rx, %ry
  %o0 = getelementptr i8, ptr %out, i64 0
  store fp128 %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store fp128 %b, ptr %o1, align 1
  ret void
}

define void @t_frem(ptr %in, ptr %out) #2 {
  %dx.p = getelementptr i8, ptr %in, i64 1024
  %dx = load double, ptr %dx.p, align 1
  %dy.p = getelementptr i8, ptr %in, i64 1032
  %dy = load double, ptr %dy.p, align 1
  %x = fpext double %dx to fp128
  %y = fpext double %dy to fp128
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load fp128, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 16
  %ry = load fp128, ptr %ry.p, align 1
  %a = frem fp128 %x, %y
  %b = frem fp128 %rx, %ry
  %o0 = getelementptr i8, ptr %out, i64 0
  store fp128 %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store fp128 %b, ptr %o1, align 1
  ret void
}

define void @t_compare(ptr %in, ptr %out) #2 {
  %dx.p = getelementptr i8, ptr %in, i64 1024
  %dx = load double, ptr %dx.p, align 1
  %dy.p = getelementptr i8, ptr %in, i64 1032
  %dy = load double, ptr %dy.p, align 1
  %x = fpext double %dx to fp128
  %y = fpext double %dy to fp128
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load fp128, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 16
  %ry = load fp128, ptr %ry.p, align 1
  %c0 = fcmp oeq fp128 %x, %y
  %z0 = zext i1 %c0 to i8
  %s0 = select i1 %c0, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c1 = fcmp ogt fp128 %x, %y
  %z1 = zext i1 %c1 to i8
  %s1 = select i1 %c1, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c2 = fcmp oge fp128 %x, %y
  %z2 = zext i1 %c2 to i8
  %s2 = select i1 %c2, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c3 = fcmp olt fp128 %x, %y
  %z3 = zext i1 %c3 to i8
  %s3 = select i1 %c3, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c4 = fcmp ole fp128 %x, %y
  %z4 = zext i1 %c4 to i8
  %s4 = select i1 %c4, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c5 = fcmp one fp128 %x, %y
  %z5 = zext i1 %c5 to i8
  %s5 = select i1 %c5, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c6 = fcmp ord fp128 %x, %y
  %z6 = zext i1 %c6 to i8
  %s6 = select i1 %c6, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c7 = fcmp ueq fp128 %x, %y
  %z7 = zext i1 %c7 to i8
  %s7 = select i1 %c7, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c8 = fcmp ugt fp128 %x, %y
  %z8 = zext i1 %c8 to i8
  %s8 = select i1 %c8, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c9 = fcmp uge fp128 %x, %y
  %z9 = zext i1 %c9 to i8
  %s9 = select i1 %c9, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c10 = fcmp ult fp128 %x, %y
  %z10 = zext i1 %c10 to i8
  %s10 = select i1 %c10, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c11 = fcmp ule fp128 %x, %y
  %z11 = zext i1 %c11 to i8
  %s11 = select i1 %c11, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c12 = fcmp une fp128 %x, %y
  %z12 = zext i1 %c12 to i8
  %s12 = select i1 %c12, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %c13 = fcmp uno fp128 %x, %y
  %z13 = zext i1 %c13 to i8
  %s13 = select i1 %c13, fp128 %rx, fp128 0xL00000000000000003FFF000000000000
  %o0 = getelementptr i8, ptr %out, i64 0
  store i8 %z0, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store i8 %z1, ptr %o1, align 1
  %o2 = getelementptr i8, ptr %out, i64 32
  store i8 %z2, ptr %o2, align 1
  %o3 = getelementptr i8, ptr %out, i64 48
  store i8 %z3, ptr %o3, align 1
  %o4 = getelementptr i8, ptr %out, i64 64
  store i8 %z4, ptr %o4, align 1
  %o5 = getelementptr i8, ptr %out, i64 80
  store i8 %z5, ptr %o5, align 1
  %o6 = getelementptr i8, ptr %out, i64 96
  store i8 %z6, ptr %o6, align 1
  %o7 = getelementptr i8, ptr %out, i64 112
  store i8 %z7, ptr %o7, align 1
  %o8 = getelementptr i8, ptr %out, i64 128
  store i8 %z8, ptr %o8, align 1
  %o9 = getelementptr i8, ptr %out, i64 144
  store i8 %z9, ptr %o9, align 1
  %o10 = getelementptr i8, ptr %out, i64 160
  store i8 %z10, ptr %o10, align 1
  %o11 = getelementptr i8, ptr %out, i64 176
  store i8 %z11, ptr %o11, align 1
  %o12 = getelementptr i8, ptr %out, i64 192
  store i8 %z12, ptr %o12, align 1
  %o13 = getelementptr i8, ptr %out, i64 208
  store i8 %z13, ptr %o13, align 1
  %o14 = getelementptr i8, ptr %out, i64 224
  store fp128 %s0, ptr %o14, align 1
  %o15 = getelementptr i8, ptr %out, i64 240
  store fp128 %s1, ptr %o15, align 1
  %o16 = getelementptr i8, ptr %out, i64 256
  store fp128 %s2, ptr %o16, align 1
  %o17 = getelementptr i8, ptr %out, i64 272
  store fp128 %s3, ptr %o17, align 1
  %o18 = getelementptr i8, ptr %out, i64 288
  store fp128 %s4, ptr %o18, align 1
  %o19 = getelementptr i8, ptr %out, i64 304
  store fp128 %s5, ptr %o19, align 1
  %o20 = getelementptr i8, ptr %out, i64 320
  store fp128 %s6, ptr %o20, align 1
  %o21 = getelementptr i8, ptr %out, i64 336
  store fp128 %s7, ptr %o21, align 1
  %o22 = getelementptr i8, ptr %out, i64 352
  store fp128 %s8, ptr %o22, align 1
  %o23 = getelementptr i8, ptr %out, i64 368
  store fp128 %s9, ptr %o23, align 1
  %o24 = getelementptr i8, ptr %out, i64 384
  store fp128 %s10, ptr %o24, align 1
  %o25 = getelementptr i8, ptr %out, i64 400
  store fp128 %s11, ptr %o25, align 1
  %o26 = getelementptr i8, ptr %out, i64 416
  store fp128 %s12, ptr %o26, align 1
  %o27 = getelementptr i8, ptr %out, i64 432
  store fp128 %s13, ptr %o27, align 1
  ret void
}

define void @t_bits(ptr %in, ptr %out) #2 {
  %dx.p = getelementptr i8, ptr %in, i64 1024
  %dx = load double, ptr %dx.p, align 1
  %dy.p = getelementptr i8, ptr %in, i64 1032
  %dy = load double, ptr %dy.p, align 1
  %x = fpext double %dx to fp128
  %y = fpext double %dy to fp128
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load fp128, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 16
  %ry = load fp128, ptr %ry.p, align 1
  %n = fneg fp128 %rx
  %a = call fp128 @llvm.fabs.f128(fp128 %rx)
  %c = call fp128 @llvm.copysign.f128(fp128 %rx, fp128 %ry)
  %i = bitcast fp128 %rx to i128
  %j = add i128 %i, 7
  %k = bitcast i128 %j to fp128
  %v = bitcast fp128 %k to <2 x i64>
  %w = shufflevector <2 x i64> %v, <2 x i64> %v, <2 x i32> <i32 1, i32 0>
  %u = bitcast <2 x i64> %w to fp128
  %o0 = getelementptr i8, ptr %out, i64 0
  store fp128 %n, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store fp128 %a, ptr %o1, align 1
  %o2 = getelementptr i8, ptr %out, i64 32
  store fp128 %c, ptr %o2, align 1
  %o3 = getelementptr i8, ptr %out, i64 48
  store fp128 %k, ptr %o3, align 1
  %o4 = getelementptr i8, ptr %out, i64 64
  store fp128 %u, ptr %o4, align 1
  %o5 = getelementptr i8, ptr %out, i64 80
  store i128 %j, ptr %o5, align 1
  ret void
}

define void @t_integers(ptr %in, ptr %out) #2 {
  %w.p = getelementptr i8, ptr %in, i64 0
  %w = load i128, ptr %w.p, align 1
  %t0 = trunc i128 %w to i8
  %sf0 = sitofp i8 %t0 to fp128
  %uf0 = uitofp i8 %t0 to fp128
  %h0 = fdiv fp128 %uf0, 0xL00000000000000004000800000000000
  %fs0 = fptosi fp128 %h0 to i8
  %fu0 = fptoui fp128 %uf0 to i8
  %t1 = trunc i128 %w to i16
  %sf1 = sitofp i16 %t1 to fp128
  %uf1 = uitofp i16 %t1 to fp128
  %h1 = fdiv fp128 %uf1, 0xL00000000000000004000800000000000
  %fs1 = fptosi fp128 %h1 to i16
  %fu1 = fptoui fp128 %uf1 to i16
  %t2 = trunc i128 %w to i32
  %sf2 = sitofp i32 %t2 to fp128
  %uf2 = uitofp i32 %t2 to fp128
  %h2 = fdiv fp128 %uf2, 0xL00000000000000004000800000000000
  %fs2 = fptosi fp128 %h2 to i32
  %fu2 = fptoui fp128 %uf2 to i32
  %t3 = trunc i128 %w to i64
  %sf3 = sitofp i64 %t3 to fp128
  %uf3 = uitofp i64 %t3 to fp128
  %h3 = fdiv fp128 %uf3, 0xL00000000000000004000800000000000
  %fs3 = fptosi fp128 %h3 to i64
  %fu3 = fptoui fp128 %uf3 to i64
  %t4 = add i128 %w, 0
  %sf4 = sitofp i128 %t4 to fp128
  %uf4 = uitofp i128 %t4 to fp128
  %h4 = fdiv fp128 %uf4, 0xL00000000000000004000800000000000
  %fs4 = fptosi fp128 %h4 to i128
  %fu4 = fptoui fp128 %uf4 to i128
  %o0 = getelementptr i8, ptr %out, i64 0
  store fp128 %sf0, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store fp128 %sf1, ptr %o1, align 1
  %o2 = getelementptr i8, ptr %out, i64 32
  store fp128 %sf2, ptr %o2, align 1
  %o3 = getelementptr i8, ptr %out, i64 48
  store fp128 %sf3, ptr %o3, align 1
  %o4 = getelementptr i8, ptr %out, i64 64
  store fp128 %sf4, ptr %o4, align 1
  %o5 = getelementptr i8, ptr %out, i64 80
  store fp128 %uf0, ptr %o5, align 1
  %o6 = getelementptr i8, ptr %out, i64 96
  store fp128 %uf1, ptr %o6, align 1
  %o7 = getelementptr i8, ptr %out, i64 112
  store fp128 %uf2, ptr %o7, align 1
  %o8 = getelementptr i8, ptr %out, i64 128
  store fp128 %uf3, ptr %o8, align 1
  %o9 = getelementptr i8, ptr %out, i64 144
  store fp128 %uf4, ptr %o9, align 1
  %o10 = getelementptr i8, ptr %out, i64 160
  store i8 %fs0, ptr %o10, align 1
  %o11 = getelementptr i8, ptr %out, i64 176
  store i16 %fs1, ptr %o11, align 1
  %o12 = getelementptr i8, ptr %out, i64 192
  store i32 %fs2, ptr %o12, align 1
  %o13 = getelementptr i8, ptr %out, i64 208
  store i64 %fs3, ptr %o13, align 1
  %o14 = getelementptr i8, ptr %out, i64 224
  store i128 %fs4, ptr %o14, align 1
  %o15 = getelementptr i8, ptr %out, i64 240
  store i8 %fu0, ptr %o15, align 1
  %o16 = getelementptr i8, ptr %out, i64 256
  store i16 %fu1, ptr %o16, align 1
  %o17 = getelementptr i8, ptr %out, i64 272
  store i32 %fu2, ptr %o17, align 1
  %o18 = getelementptr i8, ptr %out, i64 288
  store i64 %fu3, ptr %o18, align 1
  %o19 = getelementptr i8, ptr %out, i64 304
  store i128 %fu4, ptr %o19, align 1
  ret void
}

define void @t_formats(ptr %in, ptr %out) #2 {
  %dx.p = getelementptr i8, ptr %in, i64 1024
  %dx = load double, ptr %dx.p, align 1
  %dy.p = getelementptr i8, ptr %in, i64 1032
  %dy = load double, ptr %dy.p, align 1
  %x = fpext double %dx to fp128
  %y = fpext double %dy to fp128
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load fp128, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 16
  %ry = load fp128, ptr %ry.p, align 1
  %h = fptrunc fp128 %x to half
  %f = fptrunc fp128 %rx to float
  %d = fptrunc fp128 %rx to double
  %l = fptrunc fp128 %rx to x86_fp80
  %hx = fpext half %h to fp128
  %fx = fpext float %f to fp128
  %lx = fpext x86_fp80 %l to fp128
  %o0 = getelementptr i8, ptr %out, i64 0
  store half %h, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store float %f, ptr %o1, align 1
  %o2 = getelementptr i8, ptr %out, i64 32
  store double %d, ptr %o2, align 1
  %o3 = getelementptr i8, ptr %out, i64 48
  store fp128 %hx, ptr %o3, align 1
  %o4 = getelementptr i8, ptr %out, i64 64
  store fp128 %fx, ptr %o4, align 1
  %o5 = getelementptr i8, ptr %out, i64 80
  store fp128 %lx, ptr %o5, align 1
  ret void
}

define internal fp128 @t_pass(fp128 %a, i32 %i, fp128 %b, fp128 %c, fp128 %d, fp128 %e, fp128 %f, fp128 %g, fp128 %h, i32 %j, fp128 %s, double %z, fp128 %t) noinline nounwind {
  %x = fsub fp128 %s, %t
  %c.0 = icmp slt i32 %i, %j
  %y = select i1 %c.0, fp128 %a, fp128 %h
  %r = fadd fp128 %x, %y
  ret fp128 %r
}

define void @t_arguments(ptr %in, ptr %out) #2 {
  %dx.p = getelementptr i8, ptr %in, i64 1024
  %dx = load double, ptr %dx.p, align 1
  %dy.p = getelementptr i8, ptr %in, i64 1032
  %dy = load double, ptr %dy.p, align 1
  %x = fpext double %dx to fp128
  %y = fpext double %dy to fp128
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load fp128, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 16
  %ry = load fp128, ptr %ry.p, align 1
  %r = call fp128 @t_pass(fp128 %x, i32 3, fp128 %y, fp128 %x, fp128 %x, fp128 %x, fp128 %x, fp128 %x, fp128 0xL00000000000000004000000000000000, i32 2, fp128 %x, double %dx, fp128 %y)
  %g = load fp128, ptr @t_constant, align 16
  %o0 = getelementptr i8, ptr %out, i64 0
  store fp128 %r, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store fp128 %g, ptr %o1, align 1
  ret void
}

define internal { fp128, i64, fp128 } @t_pair(fp128 %a, i64 %n) noinline nounwind {
  %h = fmul fp128 %a, %a
  %r = insertvalue { fp128, i64, fp128 } { fp128 undef, i64 0, fp128 0xL00000000000000004000000000000000 }, fp128 %h, 0
  %s = insertvalue { fp128, i64, fp128 } %r, i64 %n, 1
  %t = insertvalue { fp128, i64, fp128 } %s, fp128 %a, 2
  ret { fp128, i64, fp128 } %t
}

define void @t_aggregates(ptr %in, ptr %out) #2 {
  %dx.p = getelementptr i8, ptr %in, i64 1024
  %dx = load double, ptr %dx.p, align 1
  %dy.p = getelementptr i8, ptr %in, i64 1032
  %dy = load double, ptr %dy.p, align 1
  %x = fpext double %dx to fp128
  %y = fpext double %dy to fp128
  %rx.p = getelementptr i8, ptr %in, i64 0
  %rx = load fp128, ptr %rx.p, align 1
  %ry.p = getelementptr i8, ptr %in, i64 16
  %ry = load fp128, ptr %ry.p, align 1
  %p = call { fp128, i64, fp128 } @t_pair(fp128 %x, i64 5)
  %a = extractvalue { fp128, i64, fp128 } %p, 0
  %n = extractvalue { fp128, i64, fp128 } %p, 1
  %b = extractvalue { fp128, i64, fp128 } %p, 2
  %o0 = getelementptr i8, ptr %out, i64 0
  store fp128 %a, ptr %o0, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store i64 %n, ptr %o1, align 1
  %o2 = getelementptr i8, ptr %out, i64 32
  store fp128 %b, ptr %o2, align 1
  ret void
}

define void @t_loop(ptr %in, ptr %out) #2 {
entry:
  %x.p = getelementptr i8, ptr %in, i64 1024
  %d = load double, ptr %x.p
  %x = fpext double %d to fp128
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi fp128 [ 0xL00000000000000000000000000000000, %entry ], [ %next, %loop ]
  %p = getelementptr i32, ptr %in, i64 %i
  %w = load i32, ptr %p
  %c = sitofp i32 %w to fp128
  %m = fmul fp128 %sum, %x
  %next = call fp128 @llvm.fmuladd.f128(fp128 %sum, fp128 %x, fp128 %c)
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 8
  br i1 %more, label %loop, label %done
done:
  %r = call fp128 @llvm.sqrt.f128(fp128 %next)
  %t = call fp128 @llvm.floor.f128(fp128 %m)
  store fp128 %next, ptr %out, align 1
  %o1 = getelementptr i8, ptr %out, i64 16
  store fp128 %r, ptr %o1, align 1
  %o2 = getelementptr i8, ptr %out, i64 32
  store fp128 %t, ptr %o2, align 1
  ret void
}

declare fp128 @llvm.fabs.f128(fp128)
declare fp128 @llvm.copysign.f128(fp128, fp128)
declare fp128 @llvm.fmuladd.f128(fp128, fp128, fp128)
declare fp128 @llvm.sqrt.f128(fp128)
declare fp128 @llvm.floor.f128(fp128)

attributes #0 = { nounwind "target-features"="+avx512f,+avx512bw,+avx512dq,+avx512vl,+avx512vbmi,+gfni,+avx,+avx2" }
attributes #1 = { nounwind "target-features"="+avx" }
attributes #2 = { nounwind }
attributes #3 = { nounwind "target-features"="+avx2" }
