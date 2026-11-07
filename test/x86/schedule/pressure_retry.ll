; Hand-written radix-four-style dataflow: six loop invariants compete with
; pair sums/differences. Completing pairs before later loads avoids spills.
target triple = "x86_64-unknown-linux-gnu"
declare double @llvm.fma.f64(double, double, double)

define void @pressure_butterfly(ptr noalias %data, ptr noalias readonly %coeff, i64 %count) "target-cpu"="haswell" {
entry:
  %empty = icmp eq i64 %count, 0
  br i1 %empty, label %done, label %setup
setup:
  %kp0 = getelementptr double, ptr %coeff, i64 0
  %k0 = load double, ptr %kp0, align 8
  %kp1 = getelementptr double, ptr %coeff, i64 1
  %k1 = load double, ptr %kp1, align 8
  %kp2 = getelementptr double, ptr %coeff, i64 2
  %k2 = load double, ptr %kp2, align 8
  %kp3 = getelementptr double, ptr %coeff, i64 3
  %k3 = load double, ptr %kp3, align 8
  %kp4 = getelementptr double, ptr %coeff, i64 4
  %k4 = load double, ptr %kp4, align 8
  %kp5 = getelementptr double, ptr %coeff, i64 5
  %k5 = load double, ptr %kp5, align 8
  br label %loop
loop:
  %i = phi i64 [0, %setup], [%next, %loop]
  %offset = shl i64 %i, 3
  %base = getelementptr double, ptr %data, i64 %offset
  %p0 = getelementptr double, ptr %base, i64 0
  %a0 = load double, ptr %p0, align 8
  %p1 = getelementptr double, ptr %base, i64 1
  %a1 = load double, ptr %p1, align 8
  %p2 = getelementptr double, ptr %base, i64 2
  %a2 = load double, ptr %p2, align 8
  %p3 = getelementptr double, ptr %base, i64 3
  %a3 = load double, ptr %p3, align 8
  %p4 = getelementptr double, ptr %base, i64 4
  %a4 = load double, ptr %p4, align 8
  %p5 = getelementptr double, ptr %base, i64 5
  %a5 = load double, ptr %p5, align 8
  %p6 = getelementptr double, ptr %base, i64 6
  %a6 = load double, ptr %p6, align 8
  %p7 = getelementptr double, ptr %base, i64 7
  %a7 = load double, ptr %p7, align 8
  %ar = fsub double %a0, %a4
  %ai = fsub double %a1, %a5
  %br = fsub double %a2, %a6
  %bi = fsub double %a3, %a7
  %sr0 = fadd double %a0, %a4
  %si0 = fadd double %a1, %a5
  %sr1 = fadd double %a2, %a6
  %si1 = fadd double %a3, %a7
  %o0 = fadd double %sr0, %sr1
  %o1 = fadd double %si0, %si1
  %u0 = fsub double %sr0, %sr1
  %v0 = fsub double %si0, %si1
  %u1 = fadd double %ar, %bi
  %v1 = fsub double %ai, %br
  %u2 = fsub double %ar, %bi
  %v2 = fadd double %ai, %br
  %m0a = fmul double %k1, %v0
  %neg0 = fneg double %m0a
  %o2 = call double @llvm.fma.f64(double %k0, double %u0, double %neg0)
  %m0b = fmul double %k1, %u0
  %o3 = call double @llvm.fma.f64(double %k0, double %v0, double %m0b)
  %m1a = fmul double %k3, %v1
  %neg1 = fneg double %m1a
  %o4 = call double @llvm.fma.f64(double %k2, double %u1, double %neg1)
  %m1b = fmul double %k3, %u1
  %o5 = call double @llvm.fma.f64(double %k2, double %v1, double %m1b)
  %m2a = fmul double %k5, %v2
  %neg2 = fneg double %m2a
  %o6 = call double @llvm.fma.f64(double %k4, double %u2, double %neg2)
  %m2b = fmul double %k5, %u2
  %o7 = call double @llvm.fma.f64(double %k4, double %v2, double %m2b)
  store double %o0, ptr %p0, align 8
  store double %o1, ptr %p1, align 8
  store double %o2, ptr %p2, align 8
  store double %o3, ptr %p3, align 8
  store double %o4, ptr %p4, align 8
  store double %o5, ptr %p5, align 8
  store double %o6, ptr %p6, align 8
  store double %o7, ptr %p7, align 8
  %next = add nuw i64 %i, 1
  %more = icmp ult i64 %next, %count
  br i1 %more, label %loop, label %done
done:
  ret void
}
