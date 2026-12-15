; The carry loop of CPython's k_mul (Objects/longobject.c), unrolled by
; four: carry = (carry + z[i]) + a[i] * f; z[i] = carry & MASK; carry >>= 30.
; The product is computed between the two additions, so moving the carry to
; the outer one keeps z[i] and the carry live where their sum was.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @carry_loop(ptr %z, ptr %a, i64 %f, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %carry = phi i64 [ 0, %entry ], [ %c4, %loop ]
  %j0 = add i64 %i, 0
  %zp0 = getelementptr inbounds i32, ptr %z, i64 %j0
  %ap0 = getelementptr inbounds i32, ptr %a, i64 %j0
  %zv0 = load i32, ptr %zp0, align 4
  %av0 = load i32, ptr %ap0, align 4
  %zx0 = zext i32 %zv0 to i64
  %ax0 = zext i32 %av0 to i64
  %p0 = mul nuw i64 %ax0, %f
  %s0 = add nuw nsw i64 %carry, %zx0
  %t0 = add i64 %s0, %p0
  %d0 = trunc i64 %t0 to i32
  %m0 = and i32 %d0, 1073741823
  store i32 %m0, ptr %zp0, align 4
  %c1 = lshr i64 %t0, 30
  %j1 = add i64 %i, 1
  %zp1 = getelementptr inbounds i32, ptr %z, i64 %j1
  %ap1 = getelementptr inbounds i32, ptr %a, i64 %j1
  %zv1 = load i32, ptr %zp1, align 4
  %av1 = load i32, ptr %ap1, align 4
  %zx1 = zext i32 %zv1 to i64
  %ax1 = zext i32 %av1 to i64
  %p1 = mul nuw i64 %ax1, %f
  %s1 = add nuw nsw i64 %c1, %zx1
  %t1 = add i64 %s1, %p1
  %d1 = trunc i64 %t1 to i32
  %m1 = and i32 %d1, 1073741823
  store i32 %m1, ptr %zp1, align 4
  %c2 = lshr i64 %t1, 30
  %j2 = add i64 %i, 2
  %zp2 = getelementptr inbounds i32, ptr %z, i64 %j2
  %ap2 = getelementptr inbounds i32, ptr %a, i64 %j2
  %zv2 = load i32, ptr %zp2, align 4
  %av2 = load i32, ptr %ap2, align 4
  %zx2 = zext i32 %zv2 to i64
  %ax2 = zext i32 %av2 to i64
  %p2 = mul nuw i64 %ax2, %f
  %s2 = add nuw nsw i64 %c2, %zx2
  %t2 = add i64 %s2, %p2
  %d2 = trunc i64 %t2 to i32
  %m2 = and i32 %d2, 1073741823
  store i32 %m2, ptr %zp2, align 4
  %c3 = lshr i64 %t2, 30
  %j3 = add i64 %i, 3
  %zp3 = getelementptr inbounds i32, ptr %z, i64 %j3
  %ap3 = getelementptr inbounds i32, ptr %a, i64 %j3
  %zv3 = load i32, ptr %zp3, align 4
  %av3 = load i32, ptr %ap3, align 4
  %zx3 = zext i32 %zv3 to i64
  %ax3 = zext i32 %av3 to i64
  %p3 = mul nuw i64 %ax3, %f
  %s3 = add nuw nsw i64 %c3, %zx3
  %t3 = add i64 %s3, %p3
  %d3 = trunc i64 %t3 to i32
  %m3 = and i32 %d3, 1073741823
  store i32 %m3, ptr %zp3, align 4
  %c4 = lshr i64 %t3, 30
  %next = add i64 %i, 4
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %c4
}
