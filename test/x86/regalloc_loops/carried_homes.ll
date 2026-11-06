target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Loops in the shape of n-body's advance() after ThinLTO: each round moves
; every velocity by differences of positions, then every position by its new
; velocity, `p + v * dt` with dt folded into the FMA as a memory operand.
; More values are carried than there are XMM registers.

; Eight bodies, one difference each. A position spilled across the round
; dies in the FMA that moves it, while the velocity it reads lives on to the
; back edge: the FMA is commuted so the reload goes straight into the tied
; operand (vfmadd231sd), instead of copying the velocity (vfmadd132sd).
define void @move_bodies(ptr %p, ptr %v, i32 %rounds) #0 {
entry:
  %pp0 = getelementptr inbounds double, ptr %p, i64 0
  %p0.0 = load double, ptr %pp0, align 8
  %vp0 = getelementptr inbounds double, ptr %v, i64 0
  %v0.0 = load double, ptr %vp0, align 8
  %pp1 = getelementptr inbounds double, ptr %p, i64 1
  %p0.1 = load double, ptr %pp1, align 8
  %vp1 = getelementptr inbounds double, ptr %v, i64 1
  %v0.1 = load double, ptr %vp1, align 8
  %pp2 = getelementptr inbounds double, ptr %p, i64 2
  %p0.2 = load double, ptr %pp2, align 8
  %vp2 = getelementptr inbounds double, ptr %v, i64 2
  %v0.2 = load double, ptr %vp2, align 8
  %pp3 = getelementptr inbounds double, ptr %p, i64 3
  %p0.3 = load double, ptr %pp3, align 8
  %vp3 = getelementptr inbounds double, ptr %v, i64 3
  %v0.3 = load double, ptr %vp3, align 8
  %pp4 = getelementptr inbounds double, ptr %p, i64 4
  %p0.4 = load double, ptr %pp4, align 8
  %vp4 = getelementptr inbounds double, ptr %v, i64 4
  %v0.4 = load double, ptr %vp4, align 8
  %pp5 = getelementptr inbounds double, ptr %p, i64 5
  %p0.5 = load double, ptr %pp5, align 8
  %vp5 = getelementptr inbounds double, ptr %v, i64 5
  %v0.5 = load double, ptr %vp5, align 8
  %pp6 = getelementptr inbounds double, ptr %p, i64 6
  %p0.6 = load double, ptr %pp6, align 8
  %vp6 = getelementptr inbounds double, ptr %v, i64 6
  %v0.6 = load double, ptr %vp6, align 8
  %pp7 = getelementptr inbounds double, ptr %p, i64 7
  %p0.7 = load double, ptr %pp7, align 8
  %vp7 = getelementptr inbounds double, ptr %v, i64 7
  %v0.7 = load double, ptr %vp7, align 8
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %p0 = phi double [ %p0.0, %entry ], [ %pn0, %loop ]
  %v0 = phi double [ %v0.0, %entry ], [ %vn0, %loop ]
  %p1 = phi double [ %p0.1, %entry ], [ %pn1, %loop ]
  %v1 = phi double [ %v0.1, %entry ], [ %vn1, %loop ]
  %p2 = phi double [ %p0.2, %entry ], [ %pn2, %loop ]
  %v2 = phi double [ %v0.2, %entry ], [ %vn2, %loop ]
  %p3 = phi double [ %p0.3, %entry ], [ %pn3, %loop ]
  %v3 = phi double [ %v0.3, %entry ], [ %vn3, %loop ]
  %p4 = phi double [ %p0.4, %entry ], [ %pn4, %loop ]
  %v4 = phi double [ %v0.4, %entry ], [ %vn4, %loop ]
  %p5 = phi double [ %p0.5, %entry ], [ %pn5, %loop ]
  %v5 = phi double [ %v0.5, %entry ], [ %vn5, %loop ]
  %p6 = phi double [ %p0.6, %entry ], [ %pn6, %loop ]
  %v6 = phi double [ %v0.6, %entry ], [ %vn6, %loop ]
  %p7 = phi double [ %p0.7, %entry ], [ %pn7, %loop ]
  %v7 = phi double [ %v0.7, %entry ], [ %vn7, %loop ]
  %d0 = fsub double %p1, %p0
  %vn0 = call double @llvm.fmuladd.f64(double %d0, double 1.000000e-03, double %v0)
  %d1 = fsub double %p2, %p1
  %vn1 = call double @llvm.fmuladd.f64(double %d1, double 1.000000e-03, double %v1)
  %d2 = fsub double %p3, %p2
  %vn2 = call double @llvm.fmuladd.f64(double %d2, double 1.000000e-03, double %v2)
  %d3 = fsub double %p4, %p3
  %vn3 = call double @llvm.fmuladd.f64(double %d3, double 1.000000e-03, double %v3)
  %d4 = fsub double %p5, %p4
  %vn4 = call double @llvm.fmuladd.f64(double %d4, double 1.000000e-03, double %v4)
  %d5 = fsub double %p6, %p5
  %vn5 = call double @llvm.fmuladd.f64(double %d5, double 1.000000e-03, double %v5)
  %d6 = fsub double %p7, %p6
  %vn6 = call double @llvm.fmuladd.f64(double %d6, double 1.000000e-03, double %v6)
  %d7 = fsub double %p0, %p7
  %vn7 = call double @llvm.fmuladd.f64(double %d7, double 1.000000e-03, double %v7)
  %pn0 = call double @llvm.fmuladd.f64(double %vn0, double 1.000000e-02, double %p0)
  %pn1 = call double @llvm.fmuladd.f64(double %vn1, double 1.000000e-02, double %p1)
  %pn2 = call double @llvm.fmuladd.f64(double %vn2, double 1.000000e-02, double %p2)
  %pn3 = call double @llvm.fmuladd.f64(double %vn3, double 1.000000e-02, double %p3)
  %pn4 = call double @llvm.fmuladd.f64(double %vn4, double 1.000000e-02, double %p4)
  %pn5 = call double @llvm.fmuladd.f64(double %vn5, double 1.000000e-02, double %p5)
  %pn6 = call double @llvm.fmuladd.f64(double %vn6, double 1.000000e-02, double %p6)
  %pn7 = call double @llvm.fmuladd.f64(double %vn7, double 1.000000e-02, double %p7)
  %i.next = add i32 %i, 1
  %done = icmp eq i32 %i.next, %rounds
  br i1 %done, label %exit, label %loop
exit:
  store double %pn0, ptr %pp0, align 8
  store double %vn0, ptr %vp0, align 8
  store double %pn1, ptr %pp1, align 8
  store double %vn1, ptr %vp1, align 8
  store double %pn2, ptr %pp2, align 8
  store double %vn2, ptr %vp2, align 8
  store double %pn3, ptr %pp3, align 8
  store double %vn3, ptr %vp3, align 8
  store double %pn4, ptr %pp4, align 8
  store double %vn4, ptr %vp4, align 8
  store double %pn5, ptr %pp5, align 8
  store double %vn5, ptr %vp5, align 8
  store double %pn6, ptr %pp6, align 8
  store double %vn6, ptr %vp6, align 8
  store double %pn7, ptr %pp7, align 8
  store double %vn7, ptr %vp7, align 8
  ret void
}

; Ten bodies, two differences each. Some velocities are carried in their
; slots: once the FMA moving their position has read them, all that is left
; is the store on the back edge. Made where a position's result wants their
; register, the store frees it, and the position needs no copy on the back
; edge.
define void @pull_bodies(ptr %p, ptr %v, i32 %rounds) #0 {
entry:
  %pp0 = getelementptr inbounds double, ptr %p, i64 0
  %p0.0 = load double, ptr %pp0, align 8
  %vp0 = getelementptr inbounds double, ptr %v, i64 0
  %v0.0 = load double, ptr %vp0, align 8
  %pp1 = getelementptr inbounds double, ptr %p, i64 1
  %p0.1 = load double, ptr %pp1, align 8
  %vp1 = getelementptr inbounds double, ptr %v, i64 1
  %v0.1 = load double, ptr %vp1, align 8
  %pp2 = getelementptr inbounds double, ptr %p, i64 2
  %p0.2 = load double, ptr %pp2, align 8
  %vp2 = getelementptr inbounds double, ptr %v, i64 2
  %v0.2 = load double, ptr %vp2, align 8
  %pp3 = getelementptr inbounds double, ptr %p, i64 3
  %p0.3 = load double, ptr %pp3, align 8
  %vp3 = getelementptr inbounds double, ptr %v, i64 3
  %v0.3 = load double, ptr %vp3, align 8
  %pp4 = getelementptr inbounds double, ptr %p, i64 4
  %p0.4 = load double, ptr %pp4, align 8
  %vp4 = getelementptr inbounds double, ptr %v, i64 4
  %v0.4 = load double, ptr %vp4, align 8
  %pp5 = getelementptr inbounds double, ptr %p, i64 5
  %p0.5 = load double, ptr %pp5, align 8
  %vp5 = getelementptr inbounds double, ptr %v, i64 5
  %v0.5 = load double, ptr %vp5, align 8
  %pp6 = getelementptr inbounds double, ptr %p, i64 6
  %p0.6 = load double, ptr %pp6, align 8
  %vp6 = getelementptr inbounds double, ptr %v, i64 6
  %v0.6 = load double, ptr %vp6, align 8
  %pp7 = getelementptr inbounds double, ptr %p, i64 7
  %p0.7 = load double, ptr %pp7, align 8
  %vp7 = getelementptr inbounds double, ptr %v, i64 7
  %v0.7 = load double, ptr %vp7, align 8
  %pp8 = getelementptr inbounds double, ptr %p, i64 8
  %p0.8 = load double, ptr %pp8, align 8
  %vp8 = getelementptr inbounds double, ptr %v, i64 8
  %v0.8 = load double, ptr %vp8, align 8
  %pp9 = getelementptr inbounds double, ptr %p, i64 9
  %p0.9 = load double, ptr %pp9, align 8
  %vp9 = getelementptr inbounds double, ptr %v, i64 9
  %v0.9 = load double, ptr %vp9, align 8
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %p0 = phi double [ %p0.0, %entry ], [ %pn0, %loop ]
  %v0 = phi double [ %v0.0, %entry ], [ %vn0, %loop ]
  %p1 = phi double [ %p0.1, %entry ], [ %pn1, %loop ]
  %v1 = phi double [ %v0.1, %entry ], [ %vn1, %loop ]
  %p2 = phi double [ %p0.2, %entry ], [ %pn2, %loop ]
  %v2 = phi double [ %v0.2, %entry ], [ %vn2, %loop ]
  %p3 = phi double [ %p0.3, %entry ], [ %pn3, %loop ]
  %v3 = phi double [ %v0.3, %entry ], [ %vn3, %loop ]
  %p4 = phi double [ %p0.4, %entry ], [ %pn4, %loop ]
  %v4 = phi double [ %v0.4, %entry ], [ %vn4, %loop ]
  %p5 = phi double [ %p0.5, %entry ], [ %pn5, %loop ]
  %v5 = phi double [ %v0.5, %entry ], [ %vn5, %loop ]
  %p6 = phi double [ %p0.6, %entry ], [ %pn6, %loop ]
  %v6 = phi double [ %v0.6, %entry ], [ %vn6, %loop ]
  %p7 = phi double [ %p0.7, %entry ], [ %pn7, %loop ]
  %v7 = phi double [ %v0.7, %entry ], [ %vn7, %loop ]
  %p8 = phi double [ %p0.8, %entry ], [ %pn8, %loop ]
  %v8 = phi double [ %v0.8, %entry ], [ %vn8, %loop ]
  %p9 = phi double [ %p0.9, %entry ], [ %pn9, %loop ]
  %v9 = phi double [ %v0.9, %entry ], [ %vn9, %loop ]
  %t0 = fsub double %p3, %p8
  %a0 = call double @llvm.fmuladd.f64(double %t0, double 1.000000e-03, double %v0)
  %t1 = fsub double %p2, %p5
  %vn0 = call double @llvm.fmuladd.f64(double %t1, double 1.000000e-03, double %a0)
  %t2 = fsub double %p9, %p7
  %a2 = call double @llvm.fmuladd.f64(double %t2, double 1.000000e-03, double %v1)
  %t3 = fsub double %p9, %p1
  %vn1 = call double @llvm.fmuladd.f64(double %t3, double 1.000000e-03, double %a2)
  %t4 = fsub double %p9, %p0
  %a4 = call double @llvm.fmuladd.f64(double %t4, double 1.000000e-03, double %v2)
  %t5 = fsub double %p7, %p4
  %vn2 = call double @llvm.fmuladd.f64(double %t5, double 1.000000e-03, double %a4)
  %t6 = fsub double %p8, %p3
  %a6 = call double @llvm.fmuladd.f64(double %t6, double 1.000000e-03, double %v3)
  %t7 = fsub double %p3, %p7
  %vn3 = call double @llvm.fmuladd.f64(double %t7, double 1.000000e-03, double %a6)
  %t8 = fsub double %p8, %p9
  %a8 = call double @llvm.fmuladd.f64(double %t8, double 1.000000e-03, double %v4)
  %t9 = fsub double %p7, %p6
  %vn4 = call double @llvm.fmuladd.f64(double %t9, double 1.000000e-03, double %a8)
  %t10 = fsub double %p2, %p3
  %a10 = call double @llvm.fmuladd.f64(double %t10, double 1.000000e-03, double %v5)
  %t11 = fsub double %p2, %p8
  %vn5 = call double @llvm.fmuladd.f64(double %t11, double 1.000000e-03, double %a10)
  %t12 = fsub double %p6, %p0
  %a12 = call double @llvm.fmuladd.f64(double %t12, double 1.000000e-03, double %v6)
  %t13 = fsub double %p1, %p2
  %vn6 = call double @llvm.fmuladd.f64(double %t13, double 1.000000e-03, double %a12)
  %t14 = fsub double %p9, %p0
  %a14 = call double @llvm.fmuladd.f64(double %t14, double 1.000000e-03, double %v7)
  %t15 = fsub double %p4, %p0
  %vn7 = call double @llvm.fmuladd.f64(double %t15, double 1.000000e-03, double %a14)
  %t16 = fsub double %p4, %p7
  %a16 = call double @llvm.fmuladd.f64(double %t16, double 1.000000e-03, double %v8)
  %t17 = fsub double %p9, %p6
  %vn8 = call double @llvm.fmuladd.f64(double %t17, double 1.000000e-03, double %a16)
  %t18 = fsub double %p6, %p9
  %a18 = call double @llvm.fmuladd.f64(double %t18, double 1.000000e-03, double %v9)
  %t19 = fsub double %p9, %p7
  %vn9 = call double @llvm.fmuladd.f64(double %t19, double 1.000000e-03, double %a18)
  %pn6 = call double @llvm.fmuladd.f64(double %vn6, double 1.000000e-02, double %p6)
  %pn9 = call double @llvm.fmuladd.f64(double %vn9, double 1.000000e-02, double %p9)
  %pn4 = call double @llvm.fmuladd.f64(double %vn4, double 1.000000e-02, double %p4)
  %pn8 = call double @llvm.fmuladd.f64(double %vn8, double 1.000000e-02, double %p8)
  %pn3 = call double @llvm.fmuladd.f64(double %vn3, double 1.000000e-02, double %p3)
  %pn7 = call double @llvm.fmuladd.f64(double %vn7, double 1.000000e-02, double %p7)
  %pn0 = call double @llvm.fmuladd.f64(double %vn0, double 1.000000e-02, double %p0)
  %pn1 = call double @llvm.fmuladd.f64(double %vn1, double 1.000000e-02, double %p1)
  %pn5 = call double @llvm.fmuladd.f64(double %vn5, double 1.000000e-02, double %p5)
  %pn2 = call double @llvm.fmuladd.f64(double %vn2, double 1.000000e-02, double %p2)
  %i.next = add i32 %i, 1
  %done = icmp eq i32 %i.next, %rounds
  br i1 %done, label %exit, label %loop
exit:
  store double %pn0, ptr %pp0, align 8
  store double %vn0, ptr %vp0, align 8
  store double %pn1, ptr %pp1, align 8
  store double %vn1, ptr %vp1, align 8
  store double %pn2, ptr %pp2, align 8
  store double %vn2, ptr %vp2, align 8
  store double %pn3, ptr %pp3, align 8
  store double %vn3, ptr %vp3, align 8
  store double %pn4, ptr %pp4, align 8
  store double %vn4, ptr %vp4, align 8
  store double %pn5, ptr %pp5, align 8
  store double %vn5, ptr %vp5, align 8
  store double %pn6, ptr %pp6, align 8
  store double %vn6, ptr %vp6, align 8
  store double %pn7, ptr %pp7, align 8
  store double %vn7, ptr %vp7, align 8
  store double %pn8, ptr %pp8, align 8
  store double %vn8, ptr %vp8, align 8
  store double %pn9, ptr %pp9, align 8
  store double %vn9, ptr %vp9, align 8
  ret void
}

declare double @llvm.fmuladd.f64(double, double, double)

attributes #0 = { nounwind "target-cpu"="haswell" }
