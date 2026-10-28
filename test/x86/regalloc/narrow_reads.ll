; Values of 64-bit registers that are read only as 32 bits or fewer, under
; register pressure (narrow_reads() in x86/mutate.py): their copies, spills
; and reloads are 32-bit, with 4-byte slots. trunc_across keeps products of
; i64 values across a call and reads half of them truncated, the other half
; whole; phi_loop has i32 accumulators, which selection gives whole
; registers, next to i64 ones in a loop with a call; narrow_args reads i32
; arguments after calls; invariants reads the low halves of 64-bit values
; defined in front of a loop that needs more registers than there are;
; byte_fields reads bits 8 to 15 of 64-bit values, shifted in 32 bits,
; after a call; diamond reads the same values narrow on one path and whole
; on the other, so they stay whole. narrow_reads_check.ll calls them with
; known results.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @clobber()
@data64 = global [24 x i64] [i64 -7046029254386353131, i64 4436671094153332249, i64 -2527372631016533987, i64 8955327717523151393, i64 1991283992353285157, i64 -4972759732816581079, i64 6509940615723104301, i64 -454103109446761935, i64 -7418146834616628171, i64 4064553513923057209, i64 -2899490211246809027, i64 8583210137292876353, i64 1619166412123010117, i64 -5344877313046856119, i64 6137823035492829261, i64 -826220689677036975, i64 -7790264414846903211, i64 3692435933692782169, i64 -3271607791477084067, i64 8211092557062601313, i64 1247048831892735077, i64 -5716994893277131159, i64 5765705455262554221, i64 -1198338269907312015]
@sink8 = global i8 0
@sink32 = global i32 0
@sink64 = global i64 0

define i64 @trunc_across(i64 %a, i64 %b) {
  %p0 = getelementptr i64, ptr @data64, i64 0
  %l0 = load volatile i64, ptr %p0
  %m0 = mul i64 %l0, %a
  %x0 = xor i64 %m0, %b
  store volatile i64 %x0, ptr @sink64
  %p1 = getelementptr i64, ptr @data64, i64 1
  %l1 = load volatile i64, ptr %p1
  %m1 = mul i64 %l1, %a
  %x1 = xor i64 %m1, %b
  store volatile i64 %x1, ptr @sink64
  %p2 = getelementptr i64, ptr @data64, i64 2
  %l2 = load volatile i64, ptr %p2
  %m2 = mul i64 %l2, %a
  %x2 = xor i64 %m2, %b
  store volatile i64 %x2, ptr @sink64
  %p3 = getelementptr i64, ptr @data64, i64 3
  %l3 = load volatile i64, ptr %p3
  %m3 = mul i64 %l3, %a
  %x3 = xor i64 %m3, %b
  store volatile i64 %x3, ptr @sink64
  %p4 = getelementptr i64, ptr @data64, i64 4
  %l4 = load volatile i64, ptr %p4
  %m4 = mul i64 %l4, %a
  %x4 = xor i64 %m4, %b
  store volatile i64 %x4, ptr @sink64
  %p5 = getelementptr i64, ptr @data64, i64 5
  %l5 = load volatile i64, ptr %p5
  %m5 = mul i64 %l5, %a
  %x5 = xor i64 %m5, %b
  store volatile i64 %x5, ptr @sink64
  %p6 = getelementptr i64, ptr @data64, i64 6
  %l6 = load volatile i64, ptr %p6
  %m6 = mul i64 %l6, %a
  %x6 = xor i64 %m6, %b
  store volatile i64 %x6, ptr @sink64
  %p7 = getelementptr i64, ptr @data64, i64 7
  %l7 = load volatile i64, ptr %p7
  %m7 = mul i64 %l7, %a
  %x7 = xor i64 %m7, %b
  store volatile i64 %x7, ptr @sink64
  %p8 = getelementptr i64, ptr @data64, i64 8
  %l8 = load volatile i64, ptr %p8
  %m8 = mul i64 %l8, %a
  %x8 = xor i64 %m8, %b
  store volatile i64 %x8, ptr @sink64
  %p9 = getelementptr i64, ptr @data64, i64 9
  %l9 = load volatile i64, ptr %p9
  %m9 = mul i64 %l9, %a
  %x9 = xor i64 %m9, %b
  store volatile i64 %x9, ptr @sink64
  %p10 = getelementptr i64, ptr @data64, i64 10
  %l10 = load volatile i64, ptr %p10
  %m10 = mul i64 %l10, %a
  %x10 = xor i64 %m10, %b
  store volatile i64 %x10, ptr @sink64
  %p11 = getelementptr i64, ptr @data64, i64 11
  %l11 = load volatile i64, ptr %p11
  %m11 = mul i64 %l11, %a
  %x11 = xor i64 %m11, %b
  store volatile i64 %x11, ptr @sink64
  %p12 = getelementptr i64, ptr @data64, i64 12
  %l12 = load volatile i64, ptr %p12
  %m12 = mul i64 %l12, %a
  %x12 = xor i64 %m12, %b
  store volatile i64 %x12, ptr @sink64
  %p13 = getelementptr i64, ptr @data64, i64 13
  %l13 = load volatile i64, ptr %p13
  %m13 = mul i64 %l13, %a
  %x13 = xor i64 %m13, %b
  store volatile i64 %x13, ptr @sink64
  call void @clobber()
  %s32.init = add i32 0, 0
  %s64.init = add i64 0, 0
  %t0 = trunc i64 %x0 to i32
  %r0 = mul i32 %t0, 3
  %s32.0 = add i32 %s32.init, %r0
  %w1 = mul i64 %x1, 5
  %s64.1 = add i64 %s64.init, %w1
  %t2 = trunc i64 %x2 to i32
  %r2 = mul i32 %t2, 7
  %s32.2 = add i32 %s32.0, %r2
  %w3 = mul i64 %x3, 9
  %s64.3 = add i64 %s64.1, %w3
  %t4 = trunc i64 %x4 to i32
  %r4 = mul i32 %t4, 11
  %s32.4 = add i32 %s32.2, %r4
  %w5 = mul i64 %x5, 13
  %s64.5 = add i64 %s64.3, %w5
  %t6 = trunc i64 %x6 to i32
  %r6 = mul i32 %t6, 15
  %s32.6 = add i32 %s32.4, %r6
  %w7 = mul i64 %x7, 17
  %s64.7 = add i64 %s64.5, %w7
  %t8 = trunc i64 %x8 to i32
  %r8 = mul i32 %t8, 19
  %s32.8 = add i32 %s32.6, %r8
  %w9 = mul i64 %x9, 21
  %s64.9 = add i64 %s64.7, %w9
  %t10 = trunc i64 %x10 to i32
  %r10 = mul i32 %t10, 23
  %s32.10 = add i32 %s32.8, %r10
  %w11 = mul i64 %x11, 25
  %s64.11 = add i64 %s64.9, %w11
  %t12 = trunc i64 %x12 to i32
  %r12 = mul i32 %t12, 27
  %s32.12 = add i32 %s32.10, %r12
  %w13 = mul i64 %x13, 29
  %s64.13 = add i64 %s64.11, %w13
  %z = zext i32 %s32.12 to i64
  %res = xor i64 %z, %s64.13
  ret i64 %res
}

define i64 @phi_loop(i32 %n, i64 %seed) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %acc0 = phi i64 [ 1, %entry ], [ %next0, %loop ]
  %acc1 = phi i32 [ 8, %entry ], [ %next1, %loop ]
  %acc2 = phi i32 [ 15, %entry ], [ %next2, %loop ]
  %acc3 = phi i64 [ 22, %entry ], [ %next3, %loop ]
  %acc4 = phi i32 [ 29, %entry ], [ %next4, %loop ]
  %acc5 = phi i32 [ 36, %entry ], [ %next5, %loop ]
  %acc6 = phi i64 [ 43, %entry ], [ %next6, %loop ]
  %acc7 = phi i32 [ 50, %entry ], [ %next7, %loop ]
  %acc8 = phi i32 [ 57, %entry ], [ %next8, %loop ]
  %acc9 = phi i64 [ 64, %entry ], [ %next9, %loop ]
  %acc10 = phi i32 [ 71, %entry ], [ %next10, %loop ]
  %acc11 = phi i32 [ 78, %entry ], [ %next11, %loop ]
  %seed32 = trunc i64 %seed to i32
  %m0 = mul i64 %acc0, 3
  %next0 = add i64 %m0, %seed
  %m1 = mul i32 %acc1, 4
  %x1 = xor i32 %i, 1
  %a1 = add i32 %m1, %x1
  %next1 = add i32 %a1, %seed32
  %m2 = mul i32 %acc2, 5
  %x2 = xor i32 %i, 2
  %a2 = add i32 %m2, %x2
  %next2 = add i32 %a2, %seed32
  %m3 = mul i64 %acc3, 6
  %next3 = add i64 %m3, %seed
  %m4 = mul i32 %acc4, 7
  %x4 = xor i32 %i, 4
  %a4 = add i32 %m4, %x4
  %next4 = add i32 %a4, %seed32
  %m5 = mul i32 %acc5, 8
  %x5 = xor i32 %i, 5
  %a5 = add i32 %m5, %x5
  %next5 = add i32 %a5, %seed32
  %m6 = mul i64 %acc6, 9
  %next6 = add i64 %m6, %seed
  %m7 = mul i32 %acc7, 10
  %x7 = xor i32 %i, 7
  %a7 = add i32 %m7, %x7
  %next7 = add i32 %a7, %seed32
  %m8 = mul i32 %acc8, 11
  %x8 = xor i32 %i, 8
  %a8 = add i32 %m8, %x8
  %next8 = add i32 %a8, %seed32
  %m9 = mul i64 %acc9, 12
  %next9 = add i64 %m9, %seed
  %m10 = mul i32 %acc10, 13
  %x10 = xor i32 %i, 10
  %a10 = add i32 %m10, %x10
  %next10 = add i32 %a10, %seed32
  %m11 = mul i32 %acc11, 14
  %x11 = xor i32 %i, 11
  %a11 = add i32 %m11, %x11
  %next11 = add i32 %a11, %seed32
  call void @clobber()
  %i.next = add i32 %i, 1
  %done = icmp eq i32 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  %r.init = add i64 0, 0
  %r0 = add i64 %r.init, %next0
  %e1 = zext i32 %next1 to i64
  %sh1 = shl i64 %e1, 1
  %r1 = xor i64 %r0, %sh1
  %e2 = zext i32 %next2 to i64
  %sh2 = shl i64 %e2, 2
  %r2 = xor i64 %r1, %sh2
  %r3 = add i64 %r2, %next3
  %e4 = zext i32 %next4 to i64
  %sh4 = shl i64 %e4, 4
  %r4 = xor i64 %r3, %sh4
  %e5 = zext i32 %next5 to i64
  %sh5 = shl i64 %e5, 5
  %r5 = xor i64 %r4, %sh5
  %r6 = add i64 %r5, %next6
  %e7 = zext i32 %next7 to i64
  %sh7 = shl i64 %e7, 7
  %r7 = xor i64 %r6, %sh7
  %e8 = zext i32 %next8 to i64
  %sh8 = shl i64 %e8, 8
  %r8 = xor i64 %r7, %sh8
  %r9 = add i64 %r8, %next9
  %e10 = zext i32 %next10 to i64
  %sh10 = shl i64 %e10, 10
  %r10 = xor i64 %r9, %sh10
  %e11 = zext i32 %next11 to i64
  %sh11 = shl i64 %e11, 11
  %r11 = xor i64 %r10, %sh11
  ret i64 %r11
}

define i64 @narrow_args(i32 %a, i32 %b, i32 %c, i32 %d, i32 %e, i64 %f) {
  %p0 = getelementptr i64, ptr @data64, i64 3
  %l0 = load volatile i64, ptr %p0
  %p1 = getelementptr i64, ptr @data64, i64 4
  %l1 = load volatile i64, ptr %p1
  %p2 = getelementptr i64, ptr @data64, i64 5
  %l2 = load volatile i64, ptr %p2
  %p3 = getelementptr i64, ptr @data64, i64 6
  %l3 = load volatile i64, ptr %p3
  %p4 = getelementptr i64, ptr @data64, i64 7
  %l4 = load volatile i64, ptr %p4
  %p5 = getelementptr i64, ptr @data64, i64 8
  %l5 = load volatile i64, ptr %p5
  %p6 = getelementptr i64, ptr @data64, i64 9
  %l6 = load volatile i64, ptr %p6
  %p7 = getelementptr i64, ptr @data64, i64 10
  %l7 = load volatile i64, ptr %p7
  call void @clobber()
  %k1 = load volatile i64, ptr @data64
  %k1.32 = trunc i64 %k1 to i32
  %y0 = mul i32 %a, %k1.32
  %z0 = zext i32 %y0 to i64
  %q0 = add i64 %f, %z0
  %y1 = mul i32 %b, %k1.32
  %z1 = zext i32 %y1 to i64
  %q1 = add i64 %q0, %z1
  %y2 = mul i32 %c, %k1.32
  %z2 = zext i32 %y2 to i64
  %q2 = add i64 %q1, %z2
  %y3 = mul i32 %d, %k1.32
  %z3 = zext i32 %y3 to i64
  %q3 = add i64 %q2, %z3
  %y4 = mul i32 %e, %k1.32
  %z4 = zext i32 %y4 to i64
  %q4 = add i64 %q3, %z4
  call void @clobber()
  %k2 = load volatile i64, ptr @data64
  %k2.32 = trunc i64 %k2 to i32
  %t0 = trunc i64 %l0 to i32
  %s0 = add i32 %t0, %k2.32
  %u0 = add i32 %s0, %a
  %v0 = zext i32 %u0 to i64
  %h0 = shl i64 %v0, 0
  %g0 = xor i64 %q4, %h0
  %t1 = trunc i64 %l1 to i32
  %s1 = add i32 %t1, %k2.32
  %u1 = add i32 %s1, %a
  %v1 = zext i32 %u1 to i64
  %h1 = shl i64 %v1, 1
  %g1 = xor i64 %g0, %h1
  %t2 = trunc i64 %l2 to i32
  %s2 = add i32 %t2, %k2.32
  %u2 = add i32 %s2, %a
  %v2 = zext i32 %u2 to i64
  %h2 = shl i64 %v2, 2
  %g2 = xor i64 %g1, %h2
  %t3 = trunc i64 %l3 to i32
  %s3 = add i32 %t3, %k2.32
  %u3 = add i32 %s3, %a
  %v3 = zext i32 %u3 to i64
  %h3 = shl i64 %v3, 3
  %g3 = xor i64 %g2, %h3
  %t4 = trunc i64 %l4 to i32
  %s4 = add i32 %t4, %k2.32
  %u4 = add i32 %s4, %a
  %v4 = zext i32 %u4 to i64
  %h4 = shl i64 %v4, 4
  %g4 = xor i64 %g3, %h4
  %t5 = trunc i64 %l5 to i32
  %s5 = add i32 %t5, %k2.32
  %u5 = add i32 %s5, %a
  %v5 = zext i32 %u5 to i64
  %h5 = shl i64 %v5, 5
  %g5 = xor i64 %g4, %h5
  %t6 = trunc i64 %l6 to i32
  %s6 = add i32 %t6, %k2.32
  %u6 = add i32 %s6, %a
  %v6 = zext i32 %u6 to i64
  %h6 = shl i64 %v6, 6
  %g6 = xor i64 %g5, %h6
  %t7 = trunc i64 %l7 to i32
  %s7 = add i32 %t7, %k2.32
  %u7 = add i32 %s7, %a
  %v7 = zext i32 %u7 to i64
  %h7 = shl i64 %v7, 7
  %g7 = xor i64 %g6, %h7
  ret i64 %g7
}

define i64 @invariants(i32 %n, i64 %k) {
entry:
  %p0 = getelementptr i64, ptr @data64, i64 0
  %l0 = load volatile i64, ptr %p0
  %v0 = add i64 %l0, %k
  %p1 = getelementptr i64, ptr @data64, i64 1
  %l1 = load volatile i64, ptr %p1
  %v1 = add i64 %l1, %k
  %p2 = getelementptr i64, ptr @data64, i64 2
  %l2 = load volatile i64, ptr %p2
  %v2 = add i64 %l2, %k
  %p3 = getelementptr i64, ptr @data64, i64 3
  %l3 = load volatile i64, ptr %p3
  %v3 = add i64 %l3, %k
  %p4 = getelementptr i64, ptr @data64, i64 4
  %l4 = load volatile i64, ptr %p4
  %v4 = add i64 %l4, %k
  %p5 = getelementptr i64, ptr @data64, i64 5
  %l5 = load volatile i64, ptr %p5
  %v5 = add i64 %l5, %k
  %p6 = getelementptr i64, ptr @data64, i64 6
  %l6 = load volatile i64, ptr %p6
  %v6 = add i64 %l6, %k
  %p7 = getelementptr i64, ptr @data64, i64 7
  %l7 = load volatile i64, ptr %p7
  %v7 = add i64 %l7, %k
  %p8 = getelementptr i64, ptr @data64, i64 8
  %l8 = load volatile i64, ptr %p8
  %v8 = add i64 %l8, %k
  %p9 = getelementptr i64, ptr @data64, i64 9
  %l9 = load volatile i64, ptr %p9
  %v9 = add i64 %l9, %k
  %p10 = getelementptr i64, ptr @data64, i64 10
  %l10 = load volatile i64, ptr %p10
  %v10 = add i64 %l10, %k
  %p11 = getelementptr i64, ptr @data64, i64 11
  %l11 = load volatile i64, ptr %p11
  %v11 = add i64 %l11, %k
  %p12 = getelementptr i64, ptr @data64, i64 12
  %l12 = load volatile i64, ptr %p12
  %v12 = add i64 %l12, %k
  %p13 = getelementptr i64, ptr @data64, i64 13
  %l13 = load volatile i64, ptr %p13
  %v13 = add i64 %l13, %k
  %p14 = getelementptr i64, ptr @data64, i64 14
  %l14 = load volatile i64, ptr %p14
  %v14 = add i64 %l14, %k
  %p15 = getelementptr i64, ptr @data64, i64 15
  %l15 = load volatile i64, ptr %p15
  %v15 = add i64 %l15, %k
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi i32 [ 0, %entry ], [ %s.last, %loop ]
  %t0 = trunc i64 %v0 to i32
  %x0 = xor i32 %t0, %i
  %s0 = add i32 %s, %x0
  %t1 = trunc i64 %v1 to i32
  %x1 = xor i32 %t1, %i
  %s1 = add i32 %s0, %x1
  %t2 = trunc i64 %v2 to i32
  %x2 = xor i32 %t2, %i
  %s2 = add i32 %s1, %x2
  %t3 = trunc i64 %v3 to i32
  %x3 = xor i32 %t3, %i
  %s3 = add i32 %s2, %x3
  %t4 = trunc i64 %v4 to i32
  %x4 = xor i32 %t4, %i
  %s4 = add i32 %s3, %x4
  %t5 = trunc i64 %v5 to i32
  %x5 = xor i32 %t5, %i
  %s5 = add i32 %s4, %x5
  %t6 = trunc i64 %v6 to i32
  %x6 = xor i32 %t6, %i
  %s6 = add i32 %s5, %x6
  %t7 = trunc i64 %v7 to i32
  %x7 = xor i32 %t7, %i
  %s7 = add i32 %s6, %x7
  %t8 = trunc i64 %v8 to i32
  %x8 = xor i32 %t8, %i
  %s8 = add i32 %s7, %x8
  %t9 = trunc i64 %v9 to i32
  %x9 = xor i32 %t9, %i
  %s9 = add i32 %s8, %x9
  %t10 = trunc i64 %v10 to i32
  %x10 = xor i32 %t10, %i
  %s10 = add i32 %s9, %x10
  %t11 = trunc i64 %v11 to i32
  %x11 = xor i32 %t11, %i
  %s11 = add i32 %s10, %x11
  %t12 = trunc i64 %v12 to i32
  %x12 = xor i32 %t12, %i
  %s12 = add i32 %s11, %x12
  %t13 = trunc i64 %v13 to i32
  %x13 = xor i32 %t13, %i
  %s13 = add i32 %s12, %x13
  %t14 = trunc i64 %v14 to i32
  %x14 = xor i32 %t14, %i
  %s14 = add i32 %s13, %x14
  %t15 = trunc i64 %v15 to i32
  %x15 = xor i32 %t15, %i
  %s15 = add i32 %s14, %x15
  %s.last = add i32 %s15, 0
  store volatile i32 %s.last, ptr @sink32
  %i.next = add i32 %i, 1
  %done = icmp eq i32 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  %z = zext i32 %s.last to i64
  %w = mul i64 %v1, 3
  %res = add i64 %z, %w
  ret i64 %res
}

define i64 @byte_fields(i64 %a) {
  %p0 = getelementptr i64, ptr @data64, i64 5
  %l0 = load volatile i64, ptr %p0
  %v0 = xor i64 %l0, %a
  store volatile i64 %v0, ptr @sink64
  %p1 = getelementptr i64, ptr @data64, i64 6
  %l1 = load volatile i64, ptr %p1
  %v1 = xor i64 %l1, %a
  store volatile i64 %v1, ptr @sink64
  %p2 = getelementptr i64, ptr @data64, i64 7
  %l2 = load volatile i64, ptr %p2
  %v2 = xor i64 %l2, %a
  store volatile i64 %v2, ptr @sink64
  %p3 = getelementptr i64, ptr @data64, i64 8
  %l3 = load volatile i64, ptr %p3
  %v3 = xor i64 %l3, %a
  store volatile i64 %v3, ptr @sink64
  %p4 = getelementptr i64, ptr @data64, i64 9
  %l4 = load volatile i64, ptr %p4
  %v4 = xor i64 %l4, %a
  store volatile i64 %v4, ptr @sink64
  %p5 = getelementptr i64, ptr @data64, i64 10
  %l5 = load volatile i64, ptr %p5
  %v5 = xor i64 %l5, %a
  store volatile i64 %v5, ptr @sink64
  %p6 = getelementptr i64, ptr @data64, i64 11
  %l6 = load volatile i64, ptr %p6
  %v6 = xor i64 %l6, %a
  store volatile i64 %v6, ptr @sink64
  %p7 = getelementptr i64, ptr @data64, i64 12
  %l7 = load volatile i64, ptr %p7
  %v7 = xor i64 %l7, %a
  store volatile i64 %v7, ptr @sink64
  %p8 = getelementptr i64, ptr @data64, i64 13
  %l8 = load volatile i64, ptr %p8
  %v8 = xor i64 %l8, %a
  store volatile i64 %v8, ptr @sink64
  %p9 = getelementptr i64, ptr @data64, i64 14
  %l9 = load volatile i64, ptr %p9
  %v9 = xor i64 %l9, %a
  store volatile i64 %v9, ptr @sink64
  call void @clobber()
  %t0 = trunc i64 %v0 to i32
  %h0 = lshr i32 %t0, 8
  %b0 = trunc i32 %h0 to i8
  store volatile i8 %b0, ptr @sink8
  %e0 = zext i8 %b0 to i64
  %sh0 = shl i64 %e0, 0
  %r0 = xor i64 %a, %sh0
  %t1 = trunc i64 %v1 to i32
  %h1 = lshr i32 %t1, 8
  %b1 = trunc i32 %h1 to i8
  store volatile i8 %b1, ptr @sink8
  %e1 = zext i8 %b1 to i64
  %sh1 = shl i64 %e1, 5
  %r1 = xor i64 %r0, %sh1
  %t2 = trunc i64 %v2 to i32
  %h2 = lshr i32 %t2, 8
  %b2 = trunc i32 %h2 to i8
  store volatile i8 %b2, ptr @sink8
  %e2 = zext i8 %b2 to i64
  %sh2 = shl i64 %e2, 10
  %r2 = xor i64 %r1, %sh2
  %t3 = trunc i64 %v3 to i32
  %h3 = lshr i32 %t3, 8
  %b3 = trunc i32 %h3 to i8
  store volatile i8 %b3, ptr @sink8
  %e3 = zext i8 %b3 to i64
  %sh3 = shl i64 %e3, 15
  %r3 = xor i64 %r2, %sh3
  %t4 = trunc i64 %v4 to i32
  %h4 = lshr i32 %t4, 8
  %b4 = trunc i32 %h4 to i8
  store volatile i8 %b4, ptr @sink8
  %e4 = zext i8 %b4 to i64
  %sh4 = shl i64 %e4, 20
  %r4 = xor i64 %r3, %sh4
  %t5 = trunc i64 %v5 to i32
  %h5 = lshr i32 %t5, 8
  %b5 = trunc i32 %h5 to i8
  store volatile i8 %b5, ptr @sink8
  %e5 = zext i8 %b5 to i64
  %sh5 = shl i64 %e5, 25
  %r5 = xor i64 %r4, %sh5
  %t6 = trunc i64 %v6 to i32
  %h6 = lshr i32 %t6, 8
  %b6 = trunc i32 %h6 to i8
  store volatile i8 %b6, ptr @sink8
  %e6 = zext i8 %b6 to i64
  %sh6 = shl i64 %e6, 30
  %r6 = xor i64 %r5, %sh6
  %t7 = trunc i64 %v7 to i32
  %h7 = lshr i32 %t7, 8
  %b7 = trunc i32 %h7 to i8
  store volatile i8 %b7, ptr @sink8
  %e7 = zext i8 %b7 to i64
  %sh7 = shl i64 %e7, 35
  %r7 = xor i64 %r6, %sh7
  %t8 = trunc i64 %v8 to i32
  %h8 = lshr i32 %t8, 8
  %b8 = trunc i32 %h8 to i8
  store volatile i8 %b8, ptr @sink8
  %e8 = zext i8 %b8 to i64
  %sh8 = shl i64 %e8, 40
  %r8 = xor i64 %r7, %sh8
  %t9 = trunc i64 %v9 to i32
  %h9 = lshr i32 %t9, 8
  %b9 = trunc i32 %h9 to i8
  store volatile i8 %b9, ptr @sink8
  %e9 = zext i8 %b9 to i64
  %sh9 = shl i64 %e9, 45
  %r9 = xor i64 %r8, %sh9
  ret i64 %r9
}

define i64 @diamond(i1 %c, i64 %a) {
entry:
  %p0 = getelementptr i64, ptr @data64, i64 2
  %l0 = load volatile i64, ptr %p0
  %v0 = sub i64 %l0, %a
  %p1 = getelementptr i64, ptr @data64, i64 3
  %l1 = load volatile i64, ptr %p1
  %v1 = sub i64 %l1, %a
  %p2 = getelementptr i64, ptr @data64, i64 4
  %l2 = load volatile i64, ptr %p2
  %v2 = sub i64 %l2, %a
  %p3 = getelementptr i64, ptr @data64, i64 5
  %l3 = load volatile i64, ptr %p3
  %v3 = sub i64 %l3, %a
  %p4 = getelementptr i64, ptr @data64, i64 6
  %l4 = load volatile i64, ptr %p4
  %v4 = sub i64 %l4, %a
  %p5 = getelementptr i64, ptr @data64, i64 7
  %l5 = load volatile i64, ptr %p5
  %v5 = sub i64 %l5, %a
  %p6 = getelementptr i64, ptr @data64, i64 8
  %l6 = load volatile i64, ptr %p6
  %v6 = sub i64 %l6, %a
  %p7 = getelementptr i64, ptr @data64, i64 9
  %l7 = load volatile i64, ptr %p7
  %v7 = sub i64 %l7, %a
  %p8 = getelementptr i64, ptr @data64, i64 10
  %l8 = load volatile i64, ptr %p8
  %v8 = sub i64 %l8, %a
  %p9 = getelementptr i64, ptr @data64, i64 11
  %l9 = load volatile i64, ptr %p9
  %v9 = sub i64 %l9, %a
  %p10 = getelementptr i64, ptr @data64, i64 12
  %l10 = load volatile i64, ptr %p10
  %v10 = sub i64 %l10, %a
  %p11 = getelementptr i64, ptr @data64, i64 13
  %l11 = load volatile i64, ptr %p11
  %v11 = sub i64 %l11, %a
  call void @clobber()
  br i1 %c, label %left, label %right
left:
  %lt0 = trunc i64 %v0 to i32
  %ls0 = add i32 0, %lt0
  %lt1 = trunc i64 %v1 to i32
  %ls1 = add i32 %ls0, %lt1
  %lt2 = trunc i64 %v2 to i32
  %ls2 = add i32 %ls1, %lt2
  %lt3 = trunc i64 %v3 to i32
  %ls3 = add i32 %ls2, %lt3
  %lt4 = trunc i64 %v4 to i32
  %ls4 = add i32 %ls3, %lt4
  %lt5 = trunc i64 %v5 to i32
  %ls5 = add i32 %ls4, %lt5
  %lt6 = trunc i64 %v6 to i32
  %ls6 = add i32 %ls5, %lt6
  %lt7 = trunc i64 %v7 to i32
  %ls7 = add i32 %ls6, %lt7
  %lt8 = trunc i64 %v8 to i32
  %ls8 = add i32 %ls7, %lt8
  %lt9 = trunc i64 %v9 to i32
  %ls9 = add i32 %ls8, %lt9
  %lt10 = trunc i64 %v10 to i32
  %ls10 = add i32 %ls9, %lt10
  %lt11 = trunc i64 %v11 to i32
  %ls11 = add i32 %ls10, %lt11
  call void @clobber()
  %lz = zext i32 %ls11 to i64
  br label %join
right:
  %rt0 = trunc i64 %v0 to i32
  %re0 = zext i32 %rt0 to i64
  %rs0 = add i64 0, %re0
  %rs1 = add i64 %rs0, %v1
  %rt2 = trunc i64 %v2 to i32
  %re2 = zext i32 %rt2 to i64
  %rs2 = add i64 %rs1, %re2
  %rs3 = add i64 %rs2, %v3
  %rt4 = trunc i64 %v4 to i32
  %re4 = zext i32 %rt4 to i64
  %rs4 = add i64 %rs3, %re4
  %rs5 = add i64 %rs4, %v5
  %rt6 = trunc i64 %v6 to i32
  %re6 = zext i32 %rt6 to i64
  %rs6 = add i64 %rs5, %re6
  %rs7 = add i64 %rs6, %v7
  %rt8 = trunc i64 %v8 to i32
  %re8 = zext i32 %rt8 to i64
  %rs8 = add i64 %rs7, %re8
  %rs9 = add i64 %rs8, %v9
  %rt10 = trunc i64 %v10 to i32
  %re10 = zext i32 %rt10 to i64
  %rs10 = add i64 %rs9, %re10
  %rs11 = add i64 %rs10, %v11
  call void @clobber()
  br label %join
join:
  %j = phi i64 [ %lz, %left ], [ %rs11, %right ]
  ret i64 %j
}
