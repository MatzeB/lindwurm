target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; A loop vectorized and unrolled as folly's division benchmark: each step
; loads two vectors and divides them by a constant. The divisions cannot trap,
; so the loads of later steps wait for nothing but their address, and a step
; is computed while the next loads: no vector is spilled. The same with
; AVX-512 (znver5) in ZMM registers, the halves of the products put
; together by `vpermt2d`.
define i32 @sum_quotients(ptr %p, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %acc0 = phi <16 x i32> [ zeroinitializer, %entry ], [ %sum0, %loop ]
  %acc1 = phi <16 x i32> [ zeroinitializer, %entry ], [ %sum1, %loop ]
  %acc2 = phi <16 x i32> [ zeroinitializer, %entry ], [ %sum2, %loop ]
  %acc3 = phi <16 x i32> [ zeroinitializer, %entry ], [ %sum3, %loop ]
  %o0a = add i64 %i, 0
  %o0b = add i64 %i, 16
  %p0a = getelementptr inbounds i32, ptr %p, i64 %o0a
  %p0b = getelementptr inbounds i32, ptr %p, i64 %o0b
  %v0a = load <16 x i32>, ptr %p0a, align 4
  %v0b = load <16 x i32>, ptr %p0b, align 4
  %q0a = udiv <16 x i32> %v0a, splat (i32 7)
  %q0b = udiv <16 x i32> %v0b, splat (i32 7)
  %o1a = add i64 %i, 32
  %o1b = add i64 %i, 48
  %p1a = getelementptr inbounds i32, ptr %p, i64 %o1a
  %p1b = getelementptr inbounds i32, ptr %p, i64 %o1b
  %v1a = load <16 x i32>, ptr %p1a, align 4
  %v1b = load <16 x i32>, ptr %p1b, align 4
  %q1a = udiv <16 x i32> %v1a, splat (i32 7)
  %q1b = udiv <16 x i32> %v1b, splat (i32 7)
  %o2a = add i64 %i, 64
  %o2b = add i64 %i, 80
  %p2a = getelementptr inbounds i32, ptr %p, i64 %o2a
  %p2b = getelementptr inbounds i32, ptr %p, i64 %o2b
  %v2a = load <16 x i32>, ptr %p2a, align 4
  %v2b = load <16 x i32>, ptr %p2b, align 4
  %q2a = udiv <16 x i32> %v2a, splat (i32 7)
  %q2b = udiv <16 x i32> %v2b, splat (i32 7)
  %o3a = add i64 %i, 96
  %o3b = add i64 %i, 112
  %p3a = getelementptr inbounds i32, ptr %p, i64 %o3a
  %p3b = getelementptr inbounds i32, ptr %p, i64 %o3b
  %v3a = load <16 x i32>, ptr %p3a, align 4
  %v3b = load <16 x i32>, ptr %p3b, align 4
  %q3a = udiv <16 x i32> %v3a, splat (i32 7)
  %q3b = udiv <16 x i32> %v3b, splat (i32 7)
  %t0a = add <16 x i32> %acc0, %q0a
  %t0b = add <16 x i32> %acc1, %q0b
  %t1a = add <16 x i32> %acc2, %q1a
  %t1b = add <16 x i32> %acc3, %q1b
  %t2a = add <16 x i32> %t0a, %q2a
  %t2b = add <16 x i32> %t0b, %q2b
  %t3a = add <16 x i32> %t1a, %q3a
  %t3b = add <16 x i32> %t1b, %q3b
  %sum0 = add <16 x i32> %t2a, zeroinitializer
  %sum1 = add <16 x i32> %t2b, zeroinitializer
  %sum2 = add <16 x i32> %t3a, zeroinitializer
  %sum3 = add <16 x i32> %t3b, zeroinitializer
  %i.next = add i64 %i, 128
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done
done:
  %r01 = add <16 x i32> %sum0, %sum1
  %r23 = add <16 x i32> %sum2, %sum3
  %r = add <16 x i32> %r01, %r23
  %s = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %r)
  ret i32 %s
}

define i32 @sum_quotients_zen5(ptr %p, i64 %n) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %acc0 = phi <16 x i32> [ zeroinitializer, %entry ], [ %sum0, %loop ]
  %acc1 = phi <16 x i32> [ zeroinitializer, %entry ], [ %sum1, %loop ]
  %acc2 = phi <16 x i32> [ zeroinitializer, %entry ], [ %sum2, %loop ]
  %acc3 = phi <16 x i32> [ zeroinitializer, %entry ], [ %sum3, %loop ]
  %o0a = add i64 %i, 0
  %o0b = add i64 %i, 16
  %p0a = getelementptr inbounds i32, ptr %p, i64 %o0a
  %p0b = getelementptr inbounds i32, ptr %p, i64 %o0b
  %v0a = load <16 x i32>, ptr %p0a, align 4
  %v0b = load <16 x i32>, ptr %p0b, align 4
  %q0a = udiv <16 x i32> %v0a, splat (i32 7)
  %q0b = udiv <16 x i32> %v0b, splat (i32 7)
  %o1a = add i64 %i, 32
  %o1b = add i64 %i, 48
  %p1a = getelementptr inbounds i32, ptr %p, i64 %o1a
  %p1b = getelementptr inbounds i32, ptr %p, i64 %o1b
  %v1a = load <16 x i32>, ptr %p1a, align 4
  %v1b = load <16 x i32>, ptr %p1b, align 4
  %q1a = udiv <16 x i32> %v1a, splat (i32 7)
  %q1b = udiv <16 x i32> %v1b, splat (i32 7)
  %o2a = add i64 %i, 64
  %o2b = add i64 %i, 80
  %p2a = getelementptr inbounds i32, ptr %p, i64 %o2a
  %p2b = getelementptr inbounds i32, ptr %p, i64 %o2b
  %v2a = load <16 x i32>, ptr %p2a, align 4
  %v2b = load <16 x i32>, ptr %p2b, align 4
  %q2a = udiv <16 x i32> %v2a, splat (i32 7)
  %q2b = udiv <16 x i32> %v2b, splat (i32 7)
  %o3a = add i64 %i, 96
  %o3b = add i64 %i, 112
  %p3a = getelementptr inbounds i32, ptr %p, i64 %o3a
  %p3b = getelementptr inbounds i32, ptr %p, i64 %o3b
  %v3a = load <16 x i32>, ptr %p3a, align 4
  %v3b = load <16 x i32>, ptr %p3b, align 4
  %q3a = udiv <16 x i32> %v3a, splat (i32 7)
  %q3b = udiv <16 x i32> %v3b, splat (i32 7)
  %t0a = add <16 x i32> %acc0, %q0a
  %t0b = add <16 x i32> %acc1, %q0b
  %t1a = add <16 x i32> %acc2, %q1a
  %t1b = add <16 x i32> %acc3, %q1b
  %t2a = add <16 x i32> %t0a, %q2a
  %t2b = add <16 x i32> %t0b, %q2b
  %t3a = add <16 x i32> %t1a, %q3a
  %t3b = add <16 x i32> %t1b, %q3b
  %sum0 = add <16 x i32> %t2a, zeroinitializer
  %sum1 = add <16 x i32> %t2b, zeroinitializer
  %sum2 = add <16 x i32> %t3a, zeroinitializer
  %sum3 = add <16 x i32> %t3b, zeroinitializer
  %i.next = add i64 %i, 128
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done
done:
  %r01 = add <16 x i32> %sum0, %sum1
  %r23 = add <16 x i32> %sum2, %sum3
  %r = add <16 x i32> %r01, %r23
  %s = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %r)
  ret i32 %s
}

declare i32 @llvm.vector.reduce.add.v16i32(<16 x i32>)

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
attributes #1 = { nounwind "target-cpu"="znver5" }
