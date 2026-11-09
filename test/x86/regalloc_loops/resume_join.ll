; Loops with a second entry in the middle, in the shape of bzip2's GET_MTF_VAL:
; a state machine resumes at a `case` label inside the loop. More values live
; through the loop than there are registers and nothing in it reads them, so
; the header keeps most in their slots. The resumption edge is rare and brings
; values in registers; the loop edge brings them in memory on every round.
; See resume_join.mi.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; The rare edge brings registers, the loop brings memory. %done, the block that
; reads them, is mostly reached by %bypass with values unrelated to the loop.
define i32 @resume_cold(ptr %s, i32 %state, ptr %data, i32 %n) nounwind {
entry:
  %a0.p = getelementptr inbounds i32, ptr %s, i64 0
  %a0 = load i32, ptr %a0.p, align 4
  %a1.p = getelementptr inbounds i32, ptr %s, i64 1
  %a1 = load i32, ptr %a1.p, align 4
  %a2.p = getelementptr inbounds i32, ptr %s, i64 2
  %a2 = load i32, ptr %a2.p, align 4
  %a3.p = getelementptr inbounds i32, ptr %s, i64 3
  %a3 = load i32, ptr %a3.p, align 4
  %a4.p = getelementptr inbounds i32, ptr %s, i64 4
  %a4 = load i32, ptr %a4.p, align 4
  %a5.p = getelementptr inbounds i32, ptr %s, i64 5
  %a5 = load i32, ptr %a5.p, align 4
  %a6.p = getelementptr inbounds i32, ptr %s, i64 6
  %a6 = load i32, ptr %a6.p, align 4
  %a7.p = getelementptr inbounds i32, ptr %s, i64 7
  %a7 = load i32, ptr %a7.p, align 4
  %a8.p = getelementptr inbounds i32, ptr %s, i64 8
  %a8 = load i32, ptr %a8.p, align 4
  %a9.p = getelementptr inbounds i32, ptr %s, i64 9
  %a9 = load i32, ptr %a9.p, align 4
  %a10.p = getelementptr inbounds i32, ptr %s, i64 10
  %a10 = load i32, ptr %a10.p, align 4
  %a11.p = getelementptr inbounds i32, ptr %s, i64 11
  %a11 = load i32, ptr %a11.p, align 4
  %a12.p = getelementptr inbounds i32, ptr %s, i64 12
  %a12 = load i32, ptr %a12.p, align 4
  %a13.p = getelementptr inbounds i32, ptr %s, i64 13
  %a13 = load i32, ptr %a13.p, align 4
  %a14.p = getelementptr inbounds i32, ptr %s, i64 14
  %a14 = load i32, ptr %a14.p, align 4
  %a15.p = getelementptr inbounds i32, ptr %s, i64 15
  %a15 = load i32, ptr %a15.p, align 4
  %active = icmp ne i32 %state, 0
  br i1 %active, label %dispatch, label %bypass, !prof !0
bypass:
  br label %done
dispatch:
  %fresh = icmp ne i32 %state, 41
  br i1 %fresh, label %begin, label %resume, !prof !1
begin:
  br label %head
resume:
  %r8.p = getelementptr inbounds i32, ptr %s, i64 40
  %r8 = load i32, ptr %r8.p, align 4
  %r9.p = getelementptr inbounds i32, ptr %s, i64 41
  %r9 = load i32, ptr %r9.p, align 4
  %r10.p = getelementptr inbounds i32, ptr %s, i64 42
  %r10 = load i32, ptr %r10.p, align 4
  %r11.p = getelementptr inbounds i32, ptr %s, i64 43
  %r11 = load i32, ptr %r11.p, align 4
  %r12.p = getelementptr inbounds i32, ptr %s, i64 44
  %r12 = load i32, ptr %r12.p, align 4
  %r13.p = getelementptr inbounds i32, ptr %s, i64 45
  %r13 = load i32, ptr %r13.p, align 4
  %r14.p = getelementptr inbounds i32, ptr %s, i64 46
  %r14 = load i32, ptr %r14.p, align 4
  %r15.p = getelementptr inbounds i32, ptr %s, i64 47
  %r15 = load i32, ptr %r15.p, align 4
  br label %mid
head:
  %h0 = phi i32 [ %a0, %begin ], [ %m0, %latch ]
  %h1 = phi i32 [ %a1, %begin ], [ %m1, %latch ]
  %h2 = phi i32 [ %a2, %begin ], [ %m2, %latch ]
  %h3 = phi i32 [ %a3, %begin ], [ %m3, %latch ]
  %h4 = phi i32 [ %a4, %begin ], [ %m4, %latch ]
  %h5 = phi i32 [ %a5, %begin ], [ %m5, %latch ]
  %h6 = phi i32 [ %a6, %begin ], [ %m6, %latch ]
  %h7 = phi i32 [ %a7, %begin ], [ %m7, %latch ]
  %h8 = phi i32 [ %a8, %begin ], [ %m8, %latch ]
  %h9 = phi i32 [ %a9, %begin ], [ %m9, %latch ]
  %h10 = phi i32 [ %a10, %begin ], [ %m10, %latch ]
  %h11 = phi i32 [ %a11, %begin ], [ %m11, %latch ]
  %h12 = phi i32 [ %a12, %begin ], [ %m12, %latch ]
  %h13 = phi i32 [ %a13, %begin ], [ %m13, %latch ]
  %h14 = phi i32 [ %a14, %begin ], [ %m14, %latch ]
  %h15 = phi i32 [ %a15, %begin ], [ %m15, %latch ]
  %i = phi i32 [ 0, %begin ], [ %i.next, %latch ]
  %acc = phi i32 [ 0, %begin ], [ %acc.next, %latch ]
  %more = icmp slt i32 %i, %n
  br i1 %more, label %step, label %out1, !prof !3
step:
  %i2 = add i32 %i, 1
  br label %mid
mid:
  %m0 = phi i32 [ %a0, %resume ], [ %h0, %step ]
  %m1 = phi i32 [ %a1, %resume ], [ %h1, %step ]
  %m2 = phi i32 [ %a2, %resume ], [ %h2, %step ]
  %m3 = phi i32 [ %a3, %resume ], [ %h3, %step ]
  %m4 = phi i32 [ %a4, %resume ], [ %h4, %step ]
  %m5 = phi i32 [ %a5, %resume ], [ %h5, %step ]
  %m6 = phi i32 [ %a6, %resume ], [ %h6, %step ]
  %m7 = phi i32 [ %a7, %resume ], [ %h7, %step ]
  %m8 = phi i32 [ %r8, %resume ], [ %h8, %step ]
  %m9 = phi i32 [ %r9, %resume ], [ %h9, %step ]
  %m10 = phi i32 [ %r10, %resume ], [ %h10, %step ]
  %m11 = phi i32 [ %r11, %resume ], [ %h11, %step ]
  %m12 = phi i32 [ %r12, %resume ], [ %h12, %step ]
  %m13 = phi i32 [ %r13, %resume ], [ %h13, %step ]
  %m14 = phi i32 [ %r14, %resume ], [ %h14, %step ]
  %m15 = phi i32 [ %r15, %resume ], [ %h15, %step ]
  %j = phi i32 [ 0, %resume ], [ %i2, %step ]
  %b = phi i32 [ 0, %resume ], [ %acc, %step ]
  %jx = zext i32 %j to i64
  %jm = and i64 %jx, 63
  %q = getelementptr inbounds i32, ptr %data, i64 %jm
  %v = load i32, ptr %q, align 4
  %stop = icmp eq i32 %v, -1
  br i1 %stop, label %out2, label %latch, !prof !4
latch:
  %lp0 = getelementptr inbounds i32, ptr %data, i64 1
  %lt0 = load i32, ptr %lp0, align 4
  %lp1 = getelementptr inbounds i32, ptr %data, i64 2
  %lt1 = load i32, ptr %lp1, align 4
  %lp2 = getelementptr inbounds i32, ptr %data, i64 3
  %lt2 = load i32, ptr %lp2, align 4
  %lp3 = getelementptr inbounds i32, ptr %data, i64 4
  %lt3 = load i32, ptr %lp3, align 4
  %lp4 = getelementptr inbounds i32, ptr %data, i64 5
  %lt4 = load i32, ptr %lp4, align 4
  %lp5 = getelementptr inbounds i32, ptr %data, i64 6
  %lt5 = load i32, ptr %lp5, align 4
  %lp6 = getelementptr inbounds i32, ptr %data, i64 7
  %lt6 = load i32, ptr %lp6, align 4
  %lp7 = getelementptr inbounds i32, ptr %data, i64 8
  %lt7 = load i32, ptr %lp7, align 4
  %ls0 = add i32 %v, %lt0
  %ls1 = add i32 %ls0, %lt1
  %ls2 = add i32 %ls1, %lt2
  %ls3 = add i32 %ls2, %lt3
  %ls4 = add i32 %ls3, %lt4
  %ls5 = add i32 %ls4, %lt5
  %ls6 = add i32 %ls5, %lt6
  %ls7 = add i32 %ls6, %lt7
  %lu7 = xor i32 %ls7, %lt7
  %lu6 = xor i32 %lu7, %lt6
  %lu5 = xor i32 %lu6, %lt5
  %lu4 = xor i32 %lu5, %lt4
  %lu3 = xor i32 %lu4, %lt3
  %lu2 = xor i32 %lu3, %lt2
  %lu1 = xor i32 %lu2, %lt1
  %lu0 = xor i32 %lu1, %lt0
  %acc.next = add i32 %b, %lu0
  %i.next = add i32 %j, 1
  br label %head
out1:
  br label %done
out2:
  br label %done
done:
  %e0 = phi i32 [ %a0, %bypass ], [ %h0, %out1 ], [ %m0, %out2 ]
  %e1 = phi i32 [ %a1, %bypass ], [ %h1, %out1 ], [ %m1, %out2 ]
  %e2 = phi i32 [ %a2, %bypass ], [ %h2, %out1 ], [ %m2, %out2 ]
  %e3 = phi i32 [ %a3, %bypass ], [ %h3, %out1 ], [ %m3, %out2 ]
  %e4 = phi i32 [ %a4, %bypass ], [ %h4, %out1 ], [ %m4, %out2 ]
  %e5 = phi i32 [ %a5, %bypass ], [ %h5, %out1 ], [ %m5, %out2 ]
  %e6 = phi i32 [ %a6, %bypass ], [ %h6, %out1 ], [ %m6, %out2 ]
  %e7 = phi i32 [ %a7, %bypass ], [ %h7, %out1 ], [ %m7, %out2 ]
  %e8 = phi i32 [ %a8, %bypass ], [ %h8, %out1 ], [ %m8, %out2 ]
  %e9 = phi i32 [ %a9, %bypass ], [ %h9, %out1 ], [ %m9, %out2 ]
  %e10 = phi i32 [ %a10, %bypass ], [ %h10, %out1 ], [ %m10, %out2 ]
  %e11 = phi i32 [ %a11, %bypass ], [ %h11, %out1 ], [ %m11, %out2 ]
  %e12 = phi i32 [ %a12, %bypass ], [ %h12, %out1 ], [ %m12, %out2 ]
  %e13 = phi i32 [ %a13, %bypass ], [ %h13, %out1 ], [ %m13, %out2 ]
  %e14 = phi i32 [ %a14, %bypass ], [ %h14, %out1 ], [ %m14, %out2 ]
  %e15 = phi i32 [ %a15, %bypass ], [ %h15, %out1 ], [ %m15, %out2 ]
  %r = phi i32 [ 1, %bypass ], [ %acc, %out1 ], [ %b, %out2 ]
  %x0 = mul i32 %r, 31
  %y0 = add i32 %x0, %e0
  %x1 = mul i32 %y0, 31
  %y1 = add i32 %x1, %e1
  %x2 = mul i32 %y1, 31
  %y2 = add i32 %x2, %e2
  %x3 = mul i32 %y2, 31
  %y3 = add i32 %x3, %e3
  %x4 = mul i32 %y3, 31
  %y4 = add i32 %x4, %e4
  %x5 = mul i32 %y4, 31
  %y5 = add i32 %x5, %e5
  %x6 = mul i32 %y5, 31
  %y6 = add i32 %x6, %e6
  %x7 = mul i32 %y6, 31
  %y7 = add i32 %x7, %e7
  %x8 = mul i32 %y7, 31
  %y8 = add i32 %x8, %e8
  %x9 = mul i32 %y8, 31
  %y9 = add i32 %x9, %e9
  %x10 = mul i32 %y9, 31
  %y10 = add i32 %x10, %e10
  %x11 = mul i32 %y10, 31
  %y11 = add i32 %x11, %e11
  %x12 = mul i32 %y11, 31
  %y12 = add i32 %x12, %e12
  %x13 = mul i32 %y12, 31
  %y13 = add i32 %x13, %e13
  %x14 = mul i32 %y13, 31
  %y14 = add i32 %x14, %e14
  %x15 = mul i32 %y14, 31
  %y15 = add i32 %x15, %e15
  ret i32 %y15
}

; The latch reads %m15: that one is not only waiting for the exit.
define i32 @read_in_loop(ptr %s, i32 %state, ptr %data, i32 %n) nounwind {
entry:
  %a0.p = getelementptr inbounds i32, ptr %s, i64 0
  %a0 = load i32, ptr %a0.p, align 4
  %a1.p = getelementptr inbounds i32, ptr %s, i64 1
  %a1 = load i32, ptr %a1.p, align 4
  %a2.p = getelementptr inbounds i32, ptr %s, i64 2
  %a2 = load i32, ptr %a2.p, align 4
  %a3.p = getelementptr inbounds i32, ptr %s, i64 3
  %a3 = load i32, ptr %a3.p, align 4
  %a4.p = getelementptr inbounds i32, ptr %s, i64 4
  %a4 = load i32, ptr %a4.p, align 4
  %a5.p = getelementptr inbounds i32, ptr %s, i64 5
  %a5 = load i32, ptr %a5.p, align 4
  %a6.p = getelementptr inbounds i32, ptr %s, i64 6
  %a6 = load i32, ptr %a6.p, align 4
  %a7.p = getelementptr inbounds i32, ptr %s, i64 7
  %a7 = load i32, ptr %a7.p, align 4
  %a8.p = getelementptr inbounds i32, ptr %s, i64 8
  %a8 = load i32, ptr %a8.p, align 4
  %a9.p = getelementptr inbounds i32, ptr %s, i64 9
  %a9 = load i32, ptr %a9.p, align 4
  %a10.p = getelementptr inbounds i32, ptr %s, i64 10
  %a10 = load i32, ptr %a10.p, align 4
  %a11.p = getelementptr inbounds i32, ptr %s, i64 11
  %a11 = load i32, ptr %a11.p, align 4
  %a12.p = getelementptr inbounds i32, ptr %s, i64 12
  %a12 = load i32, ptr %a12.p, align 4
  %a13.p = getelementptr inbounds i32, ptr %s, i64 13
  %a13 = load i32, ptr %a13.p, align 4
  %a14.p = getelementptr inbounds i32, ptr %s, i64 14
  %a14 = load i32, ptr %a14.p, align 4
  %a15.p = getelementptr inbounds i32, ptr %s, i64 15
  %a15 = load i32, ptr %a15.p, align 4
  %active = icmp ne i32 %state, 0
  br i1 %active, label %dispatch, label %bypass, !prof !0
bypass:
  br label %done
dispatch:
  %fresh = icmp ne i32 %state, 41
  br i1 %fresh, label %begin, label %resume, !prof !1
begin:
  br label %head
resume:
  %r8.p = getelementptr inbounds i32, ptr %s, i64 40
  %r8 = load i32, ptr %r8.p, align 4
  %r9.p = getelementptr inbounds i32, ptr %s, i64 41
  %r9 = load i32, ptr %r9.p, align 4
  %r10.p = getelementptr inbounds i32, ptr %s, i64 42
  %r10 = load i32, ptr %r10.p, align 4
  %r11.p = getelementptr inbounds i32, ptr %s, i64 43
  %r11 = load i32, ptr %r11.p, align 4
  %r12.p = getelementptr inbounds i32, ptr %s, i64 44
  %r12 = load i32, ptr %r12.p, align 4
  %r13.p = getelementptr inbounds i32, ptr %s, i64 45
  %r13 = load i32, ptr %r13.p, align 4
  %r14.p = getelementptr inbounds i32, ptr %s, i64 46
  %r14 = load i32, ptr %r14.p, align 4
  %r15.p = getelementptr inbounds i32, ptr %s, i64 47
  %r15 = load i32, ptr %r15.p, align 4
  br label %mid
head:
  %h0 = phi i32 [ %a0, %begin ], [ %m0, %latch ]
  %h1 = phi i32 [ %a1, %begin ], [ %m1, %latch ]
  %h2 = phi i32 [ %a2, %begin ], [ %m2, %latch ]
  %h3 = phi i32 [ %a3, %begin ], [ %m3, %latch ]
  %h4 = phi i32 [ %a4, %begin ], [ %m4, %latch ]
  %h5 = phi i32 [ %a5, %begin ], [ %m5, %latch ]
  %h6 = phi i32 [ %a6, %begin ], [ %m6, %latch ]
  %h7 = phi i32 [ %a7, %begin ], [ %m7, %latch ]
  %h8 = phi i32 [ %a8, %begin ], [ %m8, %latch ]
  %h9 = phi i32 [ %a9, %begin ], [ %m9, %latch ]
  %h10 = phi i32 [ %a10, %begin ], [ %m10, %latch ]
  %h11 = phi i32 [ %a11, %begin ], [ %m11, %latch ]
  %h12 = phi i32 [ %a12, %begin ], [ %m12, %latch ]
  %h13 = phi i32 [ %a13, %begin ], [ %m13, %latch ]
  %h14 = phi i32 [ %a14, %begin ], [ %m14, %latch ]
  %h15 = phi i32 [ %a15, %begin ], [ %m15, %latch ]
  %i = phi i32 [ 0, %begin ], [ %i.next, %latch ]
  %acc = phi i32 [ 0, %begin ], [ %acc.next, %latch ]
  %more = icmp slt i32 %i, %n
  br i1 %more, label %step, label %out1, !prof !3
step:
  %i2 = add i32 %i, 1
  br label %mid
mid:
  %m0 = phi i32 [ %a0, %resume ], [ %h0, %step ]
  %m1 = phi i32 [ %a1, %resume ], [ %h1, %step ]
  %m2 = phi i32 [ %a2, %resume ], [ %h2, %step ]
  %m3 = phi i32 [ %a3, %resume ], [ %h3, %step ]
  %m4 = phi i32 [ %a4, %resume ], [ %h4, %step ]
  %m5 = phi i32 [ %a5, %resume ], [ %h5, %step ]
  %m6 = phi i32 [ %a6, %resume ], [ %h6, %step ]
  %m7 = phi i32 [ %a7, %resume ], [ %h7, %step ]
  %m8 = phi i32 [ %r8, %resume ], [ %h8, %step ]
  %m9 = phi i32 [ %r9, %resume ], [ %h9, %step ]
  %m10 = phi i32 [ %r10, %resume ], [ %h10, %step ]
  %m11 = phi i32 [ %r11, %resume ], [ %h11, %step ]
  %m12 = phi i32 [ %r12, %resume ], [ %h12, %step ]
  %m13 = phi i32 [ %r13, %resume ], [ %h13, %step ]
  %m14 = phi i32 [ %r14, %resume ], [ %h14, %step ]
  %m15 = phi i32 [ %r15, %resume ], [ %h15, %step ]
  %j = phi i32 [ 0, %resume ], [ %i2, %step ]
  %b = phi i32 [ 0, %resume ], [ %acc, %step ]
  %jx = zext i32 %j to i64
  %jm = and i64 %jx, 63
  %q = getelementptr inbounds i32, ptr %data, i64 %jm
  %v = load i32, ptr %q, align 4
  %stop = icmp eq i32 %v, -1
  br i1 %stop, label %out2, label %latch, !prof !4
latch:
  %lp0 = getelementptr inbounds i32, ptr %data, i64 1
  %lt0 = load i32, ptr %lp0, align 4
  %lp1 = getelementptr inbounds i32, ptr %data, i64 2
  %lt1 = load i32, ptr %lp1, align 4
  %lp2 = getelementptr inbounds i32, ptr %data, i64 3
  %lt2 = load i32, ptr %lp2, align 4
  %lp3 = getelementptr inbounds i32, ptr %data, i64 4
  %lt3 = load i32, ptr %lp3, align 4
  %lp4 = getelementptr inbounds i32, ptr %data, i64 5
  %lt4 = load i32, ptr %lp4, align 4
  %lp5 = getelementptr inbounds i32, ptr %data, i64 6
  %lt5 = load i32, ptr %lp5, align 4
  %lp6 = getelementptr inbounds i32, ptr %data, i64 7
  %lt6 = load i32, ptr %lp6, align 4
  %lp7 = getelementptr inbounds i32, ptr %data, i64 8
  %lt7 = load i32, ptr %lp7, align 4
  %ls0 = add i32 %v, %lt0
  %ls1 = add i32 %ls0, %lt1
  %ls2 = add i32 %ls1, %lt2
  %ls3 = add i32 %ls2, %lt3
  %ls4 = add i32 %ls3, %lt4
  %ls5 = add i32 %ls4, %lt5
  %ls6 = add i32 %ls5, %lt6
  %ls7 = add i32 %ls6, %lt7
  %lu7 = xor i32 %ls7, %lt7
  %lu6 = xor i32 %lu7, %lt6
  %lu5 = xor i32 %lu6, %lt5
  %lu4 = xor i32 %lu5, %lt4
  %lu3 = xor i32 %lu4, %lt3
  %lu2 = xor i32 %lu3, %lt2
  %lu1 = xor i32 %lu2, %lt1
  %lu0 = xor i32 %lu1, %lt0
  %rd = add i32 %lu0, %m15
  %acc.next = add i32 %b, %rd
  %i.next = add i32 %j, 1
  br label %head
out1:
  br label %done
out2:
  br label %done
done:
  %e0 = phi i32 [ %a0, %bypass ], [ %h0, %out1 ], [ %m0, %out2 ]
  %e1 = phi i32 [ %a1, %bypass ], [ %h1, %out1 ], [ %m1, %out2 ]
  %e2 = phi i32 [ %a2, %bypass ], [ %h2, %out1 ], [ %m2, %out2 ]
  %e3 = phi i32 [ %a3, %bypass ], [ %h3, %out1 ], [ %m3, %out2 ]
  %e4 = phi i32 [ %a4, %bypass ], [ %h4, %out1 ], [ %m4, %out2 ]
  %e5 = phi i32 [ %a5, %bypass ], [ %h5, %out1 ], [ %m5, %out2 ]
  %e6 = phi i32 [ %a6, %bypass ], [ %h6, %out1 ], [ %m6, %out2 ]
  %e7 = phi i32 [ %a7, %bypass ], [ %h7, %out1 ], [ %m7, %out2 ]
  %e8 = phi i32 [ %a8, %bypass ], [ %h8, %out1 ], [ %m8, %out2 ]
  %e9 = phi i32 [ %a9, %bypass ], [ %h9, %out1 ], [ %m9, %out2 ]
  %e10 = phi i32 [ %a10, %bypass ], [ %h10, %out1 ], [ %m10, %out2 ]
  %e11 = phi i32 [ %a11, %bypass ], [ %h11, %out1 ], [ %m11, %out2 ]
  %e12 = phi i32 [ %a12, %bypass ], [ %h12, %out1 ], [ %m12, %out2 ]
  %e13 = phi i32 [ %a13, %bypass ], [ %h13, %out1 ], [ %m13, %out2 ]
  %e14 = phi i32 [ %a14, %bypass ], [ %h14, %out1 ], [ %m14, %out2 ]
  %e15 = phi i32 [ %a15, %bypass ], [ %h15, %out1 ], [ %m15, %out2 ]
  %r = phi i32 [ 1, %bypass ], [ %acc, %out1 ], [ %b, %out2 ]
  %x0 = mul i32 %r, 31
  %y0 = add i32 %x0, %e0
  %x1 = mul i32 %y0, 31
  %y1 = add i32 %x1, %e1
  %x2 = mul i32 %y1, 31
  %y2 = add i32 %x2, %e2
  %x3 = mul i32 %y2, 31
  %y3 = add i32 %x3, %e3
  %x4 = mul i32 %y3, 31
  %y4 = add i32 %x4, %e4
  %x5 = mul i32 %y4, 31
  %y5 = add i32 %x5, %e5
  %x6 = mul i32 %y5, 31
  %y6 = add i32 %x6, %e6
  %x7 = mul i32 %y6, 31
  %y7 = add i32 %x7, %e7
  %x8 = mul i32 %y7, 31
  %y8 = add i32 %x8, %e8
  %x9 = mul i32 %y8, 31
  %y9 = add i32 %x9, %e9
  %x10 = mul i32 %y9, 31
  %y10 = add i32 %x10, %e10
  %x11 = mul i32 %y10, 31
  %y11 = add i32 %x11, %e11
  %x12 = mul i32 %y11, 31
  %y12 = add i32 %x12, %e12
  %x13 = mul i32 %y12, 31
  %y13 = add i32 %x13, %e13
  %x14 = mul i32 %y13, 31
  %y14 = add i32 %x14, %e14
  %x15 = mul i32 %y14, 31
  %y15 = add i32 %x15, %e15
  ret i32 %y15
}

; %zm changes on every round: the loop edge brings it in a register.
define i32 @updated_value(ptr %s, i32 %state, ptr %data, i32 %n) nounwind {
entry:
  %a0.p = getelementptr inbounds i32, ptr %s, i64 0
  %a0 = load i32, ptr %a0.p, align 4
  %a1.p = getelementptr inbounds i32, ptr %s, i64 1
  %a1 = load i32, ptr %a1.p, align 4
  %a2.p = getelementptr inbounds i32, ptr %s, i64 2
  %a2 = load i32, ptr %a2.p, align 4
  %a3.p = getelementptr inbounds i32, ptr %s, i64 3
  %a3 = load i32, ptr %a3.p, align 4
  %a4.p = getelementptr inbounds i32, ptr %s, i64 4
  %a4 = load i32, ptr %a4.p, align 4
  %a5.p = getelementptr inbounds i32, ptr %s, i64 5
  %a5 = load i32, ptr %a5.p, align 4
  %a6.p = getelementptr inbounds i32, ptr %s, i64 6
  %a6 = load i32, ptr %a6.p, align 4
  %a7.p = getelementptr inbounds i32, ptr %s, i64 7
  %a7 = load i32, ptr %a7.p, align 4
  %a8.p = getelementptr inbounds i32, ptr %s, i64 8
  %a8 = load i32, ptr %a8.p, align 4
  %a9.p = getelementptr inbounds i32, ptr %s, i64 9
  %a9 = load i32, ptr %a9.p, align 4
  %a10.p = getelementptr inbounds i32, ptr %s, i64 10
  %a10 = load i32, ptr %a10.p, align 4
  %a11.p = getelementptr inbounds i32, ptr %s, i64 11
  %a11 = load i32, ptr %a11.p, align 4
  %a12.p = getelementptr inbounds i32, ptr %s, i64 12
  %a12 = load i32, ptr %a12.p, align 4
  %a13.p = getelementptr inbounds i32, ptr %s, i64 13
  %a13 = load i32, ptr %a13.p, align 4
  %a14.p = getelementptr inbounds i32, ptr %s, i64 14
  %a14 = load i32, ptr %a14.p, align 4
  %a15.p = getelementptr inbounds i32, ptr %s, i64 15
  %a15 = load i32, ptr %a15.p, align 4
  %active = icmp ne i32 %state, 0
  br i1 %active, label %dispatch, label %bypass, !prof !0
bypass:
  br label %done
dispatch:
  %fresh = icmp ne i32 %state, 41
  br i1 %fresh, label %begin, label %resume, !prof !1
begin:
  br label %head
resume:
  %r8.p = getelementptr inbounds i32, ptr %s, i64 40
  %r8 = load i32, ptr %r8.p, align 4
  %r9.p = getelementptr inbounds i32, ptr %s, i64 41
  %r9 = load i32, ptr %r9.p, align 4
  %r10.p = getelementptr inbounds i32, ptr %s, i64 42
  %r10 = load i32, ptr %r10.p, align 4
  %r11.p = getelementptr inbounds i32, ptr %s, i64 43
  %r11 = load i32, ptr %r11.p, align 4
  %r12.p = getelementptr inbounds i32, ptr %s, i64 44
  %r12 = load i32, ptr %r12.p, align 4
  %r13.p = getelementptr inbounds i32, ptr %s, i64 45
  %r13 = load i32, ptr %r13.p, align 4
  %r14.p = getelementptr inbounds i32, ptr %s, i64 46
  %r14 = load i32, ptr %r14.p, align 4
  %r15.p = getelementptr inbounds i32, ptr %s, i64 47
  %r15 = load i32, ptr %r15.p, align 4
  br label %mid
head:
  %h0 = phi i32 [ %a0, %begin ], [ %m0, %latch ]
  %h1 = phi i32 [ %a1, %begin ], [ %m1, %latch ]
  %h2 = phi i32 [ %a2, %begin ], [ %m2, %latch ]
  %h3 = phi i32 [ %a3, %begin ], [ %m3, %latch ]
  %h4 = phi i32 [ %a4, %begin ], [ %m4, %latch ]
  %h5 = phi i32 [ %a5, %begin ], [ %m5, %latch ]
  %h6 = phi i32 [ %a6, %begin ], [ %m6, %latch ]
  %h7 = phi i32 [ %a7, %begin ], [ %m7, %latch ]
  %h8 = phi i32 [ %a8, %begin ], [ %m8, %latch ]
  %h9 = phi i32 [ %a9, %begin ], [ %m9, %latch ]
  %h10 = phi i32 [ %a10, %begin ], [ %m10, %latch ]
  %h11 = phi i32 [ %a11, %begin ], [ %m11, %latch ]
  %h12 = phi i32 [ %a12, %begin ], [ %m12, %latch ]
  %h13 = phi i32 [ %a13, %begin ], [ %m13, %latch ]
  %h14 = phi i32 [ %a14, %begin ], [ %m14, %latch ]
  %h15 = phi i32 [ %a15, %begin ], [ %m15, %latch ]
  %i = phi i32 [ 0, %begin ], [ %i.next, %latch ]
  %acc = phi i32 [ 0, %begin ], [ %acc.next, %latch ]
  %z = phi i32 [ 7, %begin ], [ %z.next, %latch ]
  %more = icmp slt i32 %i, %n
  br i1 %more, label %step, label %out1, !prof !3
step:
  %i2 = add i32 %i, 1
  %z.step = mul i32 %z, 17
  br label %mid
mid:
  %m0 = phi i32 [ %a0, %resume ], [ %h0, %step ]
  %m1 = phi i32 [ %a1, %resume ], [ %h1, %step ]
  %m2 = phi i32 [ %a2, %resume ], [ %h2, %step ]
  %m3 = phi i32 [ %a3, %resume ], [ %h3, %step ]
  %m4 = phi i32 [ %a4, %resume ], [ %h4, %step ]
  %m5 = phi i32 [ %a5, %resume ], [ %h5, %step ]
  %m6 = phi i32 [ %a6, %resume ], [ %h6, %step ]
  %m7 = phi i32 [ %a7, %resume ], [ %h7, %step ]
  %m8 = phi i32 [ %r8, %resume ], [ %h8, %step ]
  %m9 = phi i32 [ %r9, %resume ], [ %h9, %step ]
  %m10 = phi i32 [ %r10, %resume ], [ %h10, %step ]
  %m11 = phi i32 [ %r11, %resume ], [ %h11, %step ]
  %m12 = phi i32 [ %r12, %resume ], [ %h12, %step ]
  %m13 = phi i32 [ %r13, %resume ], [ %h13, %step ]
  %m14 = phi i32 [ %r14, %resume ], [ %h14, %step ]
  %m15 = phi i32 [ %r15, %resume ], [ %h15, %step ]
  %j = phi i32 [ 0, %resume ], [ %i2, %step ]
  %b = phi i32 [ 0, %resume ], [ %acc, %step ]
  %zm = phi i32 [ 9, %resume ], [ %z.step, %step ]
  %jx = zext i32 %j to i64
  %jm = and i64 %jx, 63
  %q = getelementptr inbounds i32, ptr %data, i64 %jm
  %v = load i32, ptr %q, align 4
  %stop = icmp eq i32 %v, -1
  br i1 %stop, label %out2, label %latch, !prof !4
latch:
  %lp0 = getelementptr inbounds i32, ptr %data, i64 1
  %lt0 = load i32, ptr %lp0, align 4
  %lp1 = getelementptr inbounds i32, ptr %data, i64 2
  %lt1 = load i32, ptr %lp1, align 4
  %lp2 = getelementptr inbounds i32, ptr %data, i64 3
  %lt2 = load i32, ptr %lp2, align 4
  %lp3 = getelementptr inbounds i32, ptr %data, i64 4
  %lt3 = load i32, ptr %lp3, align 4
  %lp4 = getelementptr inbounds i32, ptr %data, i64 5
  %lt4 = load i32, ptr %lp4, align 4
  %lp5 = getelementptr inbounds i32, ptr %data, i64 6
  %lt5 = load i32, ptr %lp5, align 4
  %lp6 = getelementptr inbounds i32, ptr %data, i64 7
  %lt6 = load i32, ptr %lp6, align 4
  %lp7 = getelementptr inbounds i32, ptr %data, i64 8
  %lt7 = load i32, ptr %lp7, align 4
  %ls0 = add i32 %v, %lt0
  %ls1 = add i32 %ls0, %lt1
  %ls2 = add i32 %ls1, %lt2
  %ls3 = add i32 %ls2, %lt3
  %ls4 = add i32 %ls3, %lt4
  %ls5 = add i32 %ls4, %lt5
  %ls6 = add i32 %ls5, %lt6
  %ls7 = add i32 %ls6, %lt7
  %lu7 = xor i32 %ls7, %lt7
  %lu6 = xor i32 %lu7, %lt6
  %lu5 = xor i32 %lu6, %lt5
  %lu4 = xor i32 %lu5, %lt4
  %lu3 = xor i32 %lu4, %lt3
  %lu2 = xor i32 %lu3, %lt2
  %lu1 = xor i32 %lu2, %lt1
  %lu0 = xor i32 %lu1, %lt0
  %acc.next = add i32 %b, %lu0
  %i.next = add i32 %j, 1
  %z.next = add i32 %zm, %v
  br label %head
out1:
  br label %done
out2:
  br label %done
done:
  %e0 = phi i32 [ %a0, %bypass ], [ %h0, %out1 ], [ %m0, %out2 ]
  %e1 = phi i32 [ %a1, %bypass ], [ %h1, %out1 ], [ %m1, %out2 ]
  %e2 = phi i32 [ %a2, %bypass ], [ %h2, %out1 ], [ %m2, %out2 ]
  %e3 = phi i32 [ %a3, %bypass ], [ %h3, %out1 ], [ %m3, %out2 ]
  %e4 = phi i32 [ %a4, %bypass ], [ %h4, %out1 ], [ %m4, %out2 ]
  %e5 = phi i32 [ %a5, %bypass ], [ %h5, %out1 ], [ %m5, %out2 ]
  %e6 = phi i32 [ %a6, %bypass ], [ %h6, %out1 ], [ %m6, %out2 ]
  %e7 = phi i32 [ %a7, %bypass ], [ %h7, %out1 ], [ %m7, %out2 ]
  %e8 = phi i32 [ %a8, %bypass ], [ %h8, %out1 ], [ %m8, %out2 ]
  %e9 = phi i32 [ %a9, %bypass ], [ %h9, %out1 ], [ %m9, %out2 ]
  %e10 = phi i32 [ %a10, %bypass ], [ %h10, %out1 ], [ %m10, %out2 ]
  %e11 = phi i32 [ %a11, %bypass ], [ %h11, %out1 ], [ %m11, %out2 ]
  %e12 = phi i32 [ %a12, %bypass ], [ %h12, %out1 ], [ %m12, %out2 ]
  %e13 = phi i32 [ %a13, %bypass ], [ %h13, %out1 ], [ %m13, %out2 ]
  %e14 = phi i32 [ %a14, %bypass ], [ %h14, %out1 ], [ %m14, %out2 ]
  %e15 = phi i32 [ %a15, %bypass ], [ %h15, %out1 ], [ %m15, %out2 ]
  %r = phi i32 [ 1, %bypass ], [ %acc, %out1 ], [ %b, %out2 ]
  %ez = phi i32 [ 1, %bypass ], [ %z, %out1 ], [ %zm, %out2 ]
  %x0 = mul i32 %r, 31
  %y0 = add i32 %x0, %e0
  %x1 = mul i32 %y0, 31
  %y1 = add i32 %x1, %e1
  %x2 = mul i32 %y1, 31
  %y2 = add i32 %x2, %e2
  %x3 = mul i32 %y2, 31
  %y3 = add i32 %x3, %e3
  %x4 = mul i32 %y3, 31
  %y4 = add i32 %x4, %e4
  %x5 = mul i32 %y4, 31
  %y5 = add i32 %x5, %e5
  %x6 = mul i32 %y5, 31
  %y6 = add i32 %x6, %e6
  %x7 = mul i32 %y6, 31
  %y7 = add i32 %x7, %e7
  %x8 = mul i32 %y7, 31
  %y8 = add i32 %x8, %e8
  %x9 = mul i32 %y8, 31
  %y9 = add i32 %x9, %e9
  %x10 = mul i32 %y9, 31
  %y10 = add i32 %x10, %e10
  %x11 = mul i32 %y10, 31
  %y11 = add i32 %x11, %e11
  %x12 = mul i32 %y11, 31
  %y12 = add i32 %x12, %e12
  %x13 = mul i32 %y12, 31
  %y13 = add i32 %x13, %e13
  %x14 = mul i32 %y13, 31
  %y14 = add i32 %x14, %e14
  %x15 = mul i32 %y14, 31
  %y15 = add i32 %x15, %e15
  %fin = xor i32 %y15, %ez
  ret i32 %fin
}

; The loop runs about one round: the restores on its ways out cost more than
; the ones the loop edge saves.
define i32 @hot_exit(ptr %s, i32 %state, ptr %data, i32 %n) nounwind {
entry:
  %a0.p = getelementptr inbounds i32, ptr %s, i64 0
  %a0 = load i32, ptr %a0.p, align 4
  %a1.p = getelementptr inbounds i32, ptr %s, i64 1
  %a1 = load i32, ptr %a1.p, align 4
  %a2.p = getelementptr inbounds i32, ptr %s, i64 2
  %a2 = load i32, ptr %a2.p, align 4
  %a3.p = getelementptr inbounds i32, ptr %s, i64 3
  %a3 = load i32, ptr %a3.p, align 4
  %a4.p = getelementptr inbounds i32, ptr %s, i64 4
  %a4 = load i32, ptr %a4.p, align 4
  %a5.p = getelementptr inbounds i32, ptr %s, i64 5
  %a5 = load i32, ptr %a5.p, align 4
  %a6.p = getelementptr inbounds i32, ptr %s, i64 6
  %a6 = load i32, ptr %a6.p, align 4
  %a7.p = getelementptr inbounds i32, ptr %s, i64 7
  %a7 = load i32, ptr %a7.p, align 4
  %a8.p = getelementptr inbounds i32, ptr %s, i64 8
  %a8 = load i32, ptr %a8.p, align 4
  %a9.p = getelementptr inbounds i32, ptr %s, i64 9
  %a9 = load i32, ptr %a9.p, align 4
  %a10.p = getelementptr inbounds i32, ptr %s, i64 10
  %a10 = load i32, ptr %a10.p, align 4
  %a11.p = getelementptr inbounds i32, ptr %s, i64 11
  %a11 = load i32, ptr %a11.p, align 4
  %a12.p = getelementptr inbounds i32, ptr %s, i64 12
  %a12 = load i32, ptr %a12.p, align 4
  %a13.p = getelementptr inbounds i32, ptr %s, i64 13
  %a13 = load i32, ptr %a13.p, align 4
  %a14.p = getelementptr inbounds i32, ptr %s, i64 14
  %a14 = load i32, ptr %a14.p, align 4
  %a15.p = getelementptr inbounds i32, ptr %s, i64 15
  %a15 = load i32, ptr %a15.p, align 4
  %active = icmp ne i32 %state, 0
  br i1 %active, label %dispatch, label %bypass, !prof !0
bypass:
  br label %done
dispatch:
  %fresh = icmp ne i32 %state, 41
  br i1 %fresh, label %begin, label %resume, !prof !1
begin:
  br label %head
resume:
  %r8.p = getelementptr inbounds i32, ptr %s, i64 40
  %r8 = load i32, ptr %r8.p, align 4
  %r9.p = getelementptr inbounds i32, ptr %s, i64 41
  %r9 = load i32, ptr %r9.p, align 4
  %r10.p = getelementptr inbounds i32, ptr %s, i64 42
  %r10 = load i32, ptr %r10.p, align 4
  %r11.p = getelementptr inbounds i32, ptr %s, i64 43
  %r11 = load i32, ptr %r11.p, align 4
  %r12.p = getelementptr inbounds i32, ptr %s, i64 44
  %r12 = load i32, ptr %r12.p, align 4
  %r13.p = getelementptr inbounds i32, ptr %s, i64 45
  %r13 = load i32, ptr %r13.p, align 4
  %r14.p = getelementptr inbounds i32, ptr %s, i64 46
  %r14 = load i32, ptr %r14.p, align 4
  %r15.p = getelementptr inbounds i32, ptr %s, i64 47
  %r15 = load i32, ptr %r15.p, align 4
  br label %mid
head:
  %h0 = phi i32 [ %a0, %begin ], [ %m0, %latch ]
  %h1 = phi i32 [ %a1, %begin ], [ %m1, %latch ]
  %h2 = phi i32 [ %a2, %begin ], [ %m2, %latch ]
  %h3 = phi i32 [ %a3, %begin ], [ %m3, %latch ]
  %h4 = phi i32 [ %a4, %begin ], [ %m4, %latch ]
  %h5 = phi i32 [ %a5, %begin ], [ %m5, %latch ]
  %h6 = phi i32 [ %a6, %begin ], [ %m6, %latch ]
  %h7 = phi i32 [ %a7, %begin ], [ %m7, %latch ]
  %h8 = phi i32 [ %a8, %begin ], [ %m8, %latch ]
  %h9 = phi i32 [ %a9, %begin ], [ %m9, %latch ]
  %h10 = phi i32 [ %a10, %begin ], [ %m10, %latch ]
  %h11 = phi i32 [ %a11, %begin ], [ %m11, %latch ]
  %h12 = phi i32 [ %a12, %begin ], [ %m12, %latch ]
  %h13 = phi i32 [ %a13, %begin ], [ %m13, %latch ]
  %h14 = phi i32 [ %a14, %begin ], [ %m14, %latch ]
  %h15 = phi i32 [ %a15, %begin ], [ %m15, %latch ]
  %i = phi i32 [ 0, %begin ], [ %i.next, %latch ]
  %acc = phi i32 [ 0, %begin ], [ %acc.next, %latch ]
  %more = icmp slt i32 %i, %n
  br i1 %more, label %step, label %out1, !prof !2
step:
  %i2 = add i32 %i, 1
  br label %mid
mid:
  %m0 = phi i32 [ %a0, %resume ], [ %h0, %step ]
  %m1 = phi i32 [ %a1, %resume ], [ %h1, %step ]
  %m2 = phi i32 [ %a2, %resume ], [ %h2, %step ]
  %m3 = phi i32 [ %a3, %resume ], [ %h3, %step ]
  %m4 = phi i32 [ %a4, %resume ], [ %h4, %step ]
  %m5 = phi i32 [ %a5, %resume ], [ %h5, %step ]
  %m6 = phi i32 [ %a6, %resume ], [ %h6, %step ]
  %m7 = phi i32 [ %a7, %resume ], [ %h7, %step ]
  %m8 = phi i32 [ %r8, %resume ], [ %h8, %step ]
  %m9 = phi i32 [ %r9, %resume ], [ %h9, %step ]
  %m10 = phi i32 [ %r10, %resume ], [ %h10, %step ]
  %m11 = phi i32 [ %r11, %resume ], [ %h11, %step ]
  %m12 = phi i32 [ %r12, %resume ], [ %h12, %step ]
  %m13 = phi i32 [ %r13, %resume ], [ %h13, %step ]
  %m14 = phi i32 [ %r14, %resume ], [ %h14, %step ]
  %m15 = phi i32 [ %r15, %resume ], [ %h15, %step ]
  %j = phi i32 [ 0, %resume ], [ %i2, %step ]
  %b = phi i32 [ 0, %resume ], [ %acc, %step ]
  %jx = zext i32 %j to i64
  %jm = and i64 %jx, 63
  %q = getelementptr inbounds i32, ptr %data, i64 %jm
  %v = load i32, ptr %q, align 4
  %stop = icmp eq i32 %v, -1
  br i1 %stop, label %out2, label %latch, !prof !5
latch:
  %lp0 = getelementptr inbounds i32, ptr %data, i64 1
  %lt0 = load i32, ptr %lp0, align 4
  %lp1 = getelementptr inbounds i32, ptr %data, i64 2
  %lt1 = load i32, ptr %lp1, align 4
  %lp2 = getelementptr inbounds i32, ptr %data, i64 3
  %lt2 = load i32, ptr %lp2, align 4
  %lp3 = getelementptr inbounds i32, ptr %data, i64 4
  %lt3 = load i32, ptr %lp3, align 4
  %lp4 = getelementptr inbounds i32, ptr %data, i64 5
  %lt4 = load i32, ptr %lp4, align 4
  %lp5 = getelementptr inbounds i32, ptr %data, i64 6
  %lt5 = load i32, ptr %lp5, align 4
  %lp6 = getelementptr inbounds i32, ptr %data, i64 7
  %lt6 = load i32, ptr %lp6, align 4
  %lp7 = getelementptr inbounds i32, ptr %data, i64 8
  %lt7 = load i32, ptr %lp7, align 4
  %ls0 = add i32 %v, %lt0
  %ls1 = add i32 %ls0, %lt1
  %ls2 = add i32 %ls1, %lt2
  %ls3 = add i32 %ls2, %lt3
  %ls4 = add i32 %ls3, %lt4
  %ls5 = add i32 %ls4, %lt5
  %ls6 = add i32 %ls5, %lt6
  %ls7 = add i32 %ls6, %lt7
  %lu7 = xor i32 %ls7, %lt7
  %lu6 = xor i32 %lu7, %lt6
  %lu5 = xor i32 %lu6, %lt5
  %lu4 = xor i32 %lu5, %lt4
  %lu3 = xor i32 %lu4, %lt3
  %lu2 = xor i32 %lu3, %lt2
  %lu1 = xor i32 %lu2, %lt1
  %lu0 = xor i32 %lu1, %lt0
  %acc.next = add i32 %b, %lu0
  %i.next = add i32 %j, 1
  br label %head
out1:
  br label %done
out2:
  br label %done
done:
  %e0 = phi i32 [ %a0, %bypass ], [ %h0, %out1 ], [ %m0, %out2 ]
  %e1 = phi i32 [ %a1, %bypass ], [ %h1, %out1 ], [ %m1, %out2 ]
  %e2 = phi i32 [ %a2, %bypass ], [ %h2, %out1 ], [ %m2, %out2 ]
  %e3 = phi i32 [ %a3, %bypass ], [ %h3, %out1 ], [ %m3, %out2 ]
  %e4 = phi i32 [ %a4, %bypass ], [ %h4, %out1 ], [ %m4, %out2 ]
  %e5 = phi i32 [ %a5, %bypass ], [ %h5, %out1 ], [ %m5, %out2 ]
  %e6 = phi i32 [ %a6, %bypass ], [ %h6, %out1 ], [ %m6, %out2 ]
  %e7 = phi i32 [ %a7, %bypass ], [ %h7, %out1 ], [ %m7, %out2 ]
  %e8 = phi i32 [ %a8, %bypass ], [ %h8, %out1 ], [ %m8, %out2 ]
  %e9 = phi i32 [ %a9, %bypass ], [ %h9, %out1 ], [ %m9, %out2 ]
  %e10 = phi i32 [ %a10, %bypass ], [ %h10, %out1 ], [ %m10, %out2 ]
  %e11 = phi i32 [ %a11, %bypass ], [ %h11, %out1 ], [ %m11, %out2 ]
  %e12 = phi i32 [ %a12, %bypass ], [ %h12, %out1 ], [ %m12, %out2 ]
  %e13 = phi i32 [ %a13, %bypass ], [ %h13, %out1 ], [ %m13, %out2 ]
  %e14 = phi i32 [ %a14, %bypass ], [ %h14, %out1 ], [ %m14, %out2 ]
  %e15 = phi i32 [ %a15, %bypass ], [ %h15, %out1 ], [ %m15, %out2 ]
  %r = phi i32 [ 1, %bypass ], [ %acc, %out1 ], [ %b, %out2 ]
  %x0 = mul i32 %r, 31
  %y0 = add i32 %x0, %e0
  %x1 = mul i32 %y0, 31
  %y1 = add i32 %x1, %e1
  %x2 = mul i32 %y1, 31
  %y2 = add i32 %x2, %e2
  %x3 = mul i32 %y2, 31
  %y3 = add i32 %x3, %e3
  %x4 = mul i32 %y3, 31
  %y4 = add i32 %x4, %e4
  %x5 = mul i32 %y4, 31
  %y5 = add i32 %x5, %e5
  %x6 = mul i32 %y5, 31
  %y6 = add i32 %x6, %e6
  %x7 = mul i32 %y6, 31
  %y7 = add i32 %x7, %e7
  %x8 = mul i32 %y7, 31
  %y8 = add i32 %x8, %e8
  %x9 = mul i32 %y8, 31
  %y9 = add i32 %x9, %e9
  %x10 = mul i32 %y9, 31
  %y10 = add i32 %x10, %e10
  %x11 = mul i32 %y10, 31
  %y11 = add i32 %x11, %e11
  %x12 = mul i32 %y11, 31
  %y12 = add i32 %x12, %e12
  %x13 = mul i32 %y12, 31
  %y13 = add i32 %x13, %e13
  %x14 = mul i32 %y13, 31
  %y14 = add i32 %x14, %e14
  %x15 = mul i32 %y14, 31
  %y15 = add i32 %x15, %e15
  ret i32 %y15
}

; Few enough values that the header keeps all but %h6 in registers: only that
; one has a demoted home in memory, whatever the rare edge brings.
define i32 @header_register(ptr %s, i32 %state, ptr %data, i32 %n) nounwind {
entry:
  %a0.p = getelementptr inbounds i32, ptr %s, i64 0
  %a0 = load i32, ptr %a0.p, align 4
  %a1.p = getelementptr inbounds i32, ptr %s, i64 1
  %a1 = load i32, ptr %a1.p, align 4
  %a2.p = getelementptr inbounds i32, ptr %s, i64 2
  %a2 = load i32, ptr %a2.p, align 4
  %a3.p = getelementptr inbounds i32, ptr %s, i64 3
  %a3 = load i32, ptr %a3.p, align 4
  %a4.p = getelementptr inbounds i32, ptr %s, i64 4
  %a4 = load i32, ptr %a4.p, align 4
  %a5.p = getelementptr inbounds i32, ptr %s, i64 5
  %a5 = load i32, ptr %a5.p, align 4
  %a6.p = getelementptr inbounds i32, ptr %s, i64 6
  %a6 = load i32, ptr %a6.p, align 4
  %active = icmp ne i32 %state, 0
  br i1 %active, label %dispatch, label %bypass, !prof !0
bypass:
  br label %done
dispatch:
  %fresh = icmp ne i32 %state, 41
  br i1 %fresh, label %begin, label %resume, !prof !1
begin:
  br label %head
resume:
  %r0.p = getelementptr inbounds i32, ptr %s, i64 32
  %r0 = load i32, ptr %r0.p, align 4
  %r1.p = getelementptr inbounds i32, ptr %s, i64 33
  %r1 = load i32, ptr %r1.p, align 4
  %r2.p = getelementptr inbounds i32, ptr %s, i64 34
  %r2 = load i32, ptr %r2.p, align 4
  %r3.p = getelementptr inbounds i32, ptr %s, i64 35
  %r3 = load i32, ptr %r3.p, align 4
  %r4.p = getelementptr inbounds i32, ptr %s, i64 36
  %r4 = load i32, ptr %r4.p, align 4
  %r5.p = getelementptr inbounds i32, ptr %s, i64 37
  %r5 = load i32, ptr %r5.p, align 4
  %r6.p = getelementptr inbounds i32, ptr %s, i64 38
  %r6 = load i32, ptr %r6.p, align 4
  br label %mid
head:
  %h0 = phi i32 [ %a0, %begin ], [ %m0, %latch ]
  %h1 = phi i32 [ %a1, %begin ], [ %m1, %latch ]
  %h2 = phi i32 [ %a2, %begin ], [ %m2, %latch ]
  %h3 = phi i32 [ %a3, %begin ], [ %m3, %latch ]
  %h4 = phi i32 [ %a4, %begin ], [ %m4, %latch ]
  %h5 = phi i32 [ %a5, %begin ], [ %m5, %latch ]
  %h6 = phi i32 [ %a6, %begin ], [ %m6, %latch ]
  %i = phi i32 [ 0, %begin ], [ %i.next, %latch ]
  %acc = phi i32 [ 0, %begin ], [ %acc.next, %latch ]
  %more = icmp slt i32 %i, %n
  br i1 %more, label %step, label %out1, !prof !3
step:
  %i2 = add i32 %i, 1
  %dq = udiv i32 %i2, %n
  %dv = add i32 %i2, %dq
  br label %mid
mid:
  %m0 = phi i32 [ %r0, %resume ], [ %h0, %step ]
  %m1 = phi i32 [ %r1, %resume ], [ %h1, %step ]
  %m2 = phi i32 [ %r2, %resume ], [ %h2, %step ]
  %m3 = phi i32 [ %r3, %resume ], [ %h3, %step ]
  %m4 = phi i32 [ %r4, %resume ], [ %h4, %step ]
  %m5 = phi i32 [ %r5, %resume ], [ %h5, %step ]
  %m6 = phi i32 [ %r6, %resume ], [ %h6, %step ]
  %j = phi i32 [ 0, %resume ], [ %dv, %step ]
  %b = phi i32 [ 0, %resume ], [ %acc, %step ]
  %jx = zext i32 %j to i64
  %jm = and i64 %jx, 63
  %q = getelementptr inbounds i32, ptr %data, i64 %jm
  %v = load i32, ptr %q, align 4
  %stop = icmp eq i32 %v, -1
  br i1 %stop, label %out2, label %latch, !prof !4
latch:
  %acc.next = add i32 %b, %v
  %i.next = add i32 %j, 1
  br label %head
out1:
  br label %done
out2:
  br label %done
done:
  %e0 = phi i32 [ %a0, %bypass ], [ %h0, %out1 ], [ %m0, %out2 ]
  %e1 = phi i32 [ %a1, %bypass ], [ %h1, %out1 ], [ %m1, %out2 ]
  %e2 = phi i32 [ %a2, %bypass ], [ %h2, %out1 ], [ %m2, %out2 ]
  %e3 = phi i32 [ %a3, %bypass ], [ %h3, %out1 ], [ %m3, %out2 ]
  %e4 = phi i32 [ %a4, %bypass ], [ %h4, %out1 ], [ %m4, %out2 ]
  %e5 = phi i32 [ %a5, %bypass ], [ %h5, %out1 ], [ %m5, %out2 ]
  %e6 = phi i32 [ %a6, %bypass ], [ %h6, %out1 ], [ %m6, %out2 ]
  %r = phi i32 [ 1, %bypass ], [ %acc, %out1 ], [ %b, %out2 ]
  %x0 = mul i32 %r, 31
  %y0 = add i32 %x0, %e0
  %x1 = mul i32 %y0, 31
  %y1 = add i32 %x1, %e1
  %x2 = mul i32 %y1, 31
  %y2 = add i32 %x2, %e2
  %x3 = mul i32 %y2, 31
  %y3 = add i32 %x3, %e3
  %x4 = mul i32 %y3, 31
  %y4 = add i32 %x4, %e4
  %x5 = mul i32 %y4, 31
  %y5 = add i32 %x5, %e5
  %x6 = mul i32 %y5, 31
  %y6 = add i32 %x6, %e6
  ret i32 %y6
}

; Behind the inner loop a join takes the old value or a new one. Its result is
; read in the outer loop and never gets to the inner back edge, whose store is
; what the join in the inner loop weighs.
define i32 @dead_end_join(ptr %s, ptr %data, i32 %n) nounwind {
entry:
  %a0.p = getelementptr inbounds i32, ptr %s, i64 0
  %a0 = load i32, ptr %a0.p, align 4
  %a1.p = getelementptr inbounds i32, ptr %s, i64 1
  %a1 = load i32, ptr %a1.p, align 4
  %a2.p = getelementptr inbounds i32, ptr %s, i64 2
  %a2 = load i32, ptr %a2.p, align 4
  %a3.p = getelementptr inbounds i32, ptr %s, i64 3
  %a3 = load i32, ptr %a3.p, align 4
  %a4.p = getelementptr inbounds i32, ptr %s, i64 4
  %a4 = load i32, ptr %a4.p, align 4
  %a5.p = getelementptr inbounds i32, ptr %s, i64 5
  %a5 = load i32, ptr %a5.p, align 4
  %a6.p = getelementptr inbounds i32, ptr %s, i64 6
  %a6 = load i32, ptr %a6.p, align 4
  %a7.p = getelementptr inbounds i32, ptr %s, i64 7
  %a7 = load i32, ptr %a7.p, align 4
  %a8.p = getelementptr inbounds i32, ptr %s, i64 8
  %a8 = load i32, ptr %a8.p, align 4
  %a9.p = getelementptr inbounds i32, ptr %s, i64 9
  %a9 = load i32, ptr %a9.p, align 4
  %a10.p = getelementptr inbounds i32, ptr %s, i64 10
  %a10 = load i32, ptr %a10.p, align 4
  %a11.p = getelementptr inbounds i32, ptr %s, i64 11
  %a11 = load i32, ptr %a11.p, align 4
  %a12.p = getelementptr inbounds i32, ptr %s, i64 12
  %a12 = load i32, ptr %a12.p, align 4
  %a13.p = getelementptr inbounds i32, ptr %s, i64 13
  %a13 = load i32, ptr %a13.p, align 4
  %a14.p = getelementptr inbounds i32, ptr %s, i64 14
  %a14 = load i32, ptr %a14.p, align 4
  %a15.p = getelementptr inbounds i32, ptr %s, i64 15
  %a15 = load i32, ptr %a15.p, align 4
  br label %outer
outer:
  %o0 = phi i32 [ %a0, %entry ], [ %o0, %olatch ]
  %o1 = phi i32 [ %a1, %entry ], [ %o1, %olatch ]
  %o2 = phi i32 [ %a2, %entry ], [ %o2, %olatch ]
  %o3 = phi i32 [ %a3, %entry ], [ %o3, %olatch ]
  %o4 = phi i32 [ %a4, %entry ], [ %o4, %olatch ]
  %o5 = phi i32 [ %a5, %entry ], [ %o5, %olatch ]
  %o6 = phi i32 [ %a6, %entry ], [ %o6, %olatch ]
  %o7 = phi i32 [ %a7, %entry ], [ %o7, %olatch ]
  %o8 = phi i32 [ %a8, %entry ], [ %o8, %olatch ]
  %o9 = phi i32 [ %a9, %entry ], [ %o9, %olatch ]
  %o10 = phi i32 [ %a10, %entry ], [ %o10, %olatch ]
  %o11 = phi i32 [ %a11, %entry ], [ %o11, %olatch ]
  %o12 = phi i32 [ %a12, %entry ], [ %o12, %olatch ]
  %o13 = phi i32 [ %a13, %entry ], [ %o13, %olatch ]
  %o14 = phi i32 [ %a14, %entry ], [ %o14, %olatch ]
  %o15 = phi i32 [ %a15, %entry ], [ %o15, %olatch ]
  %oi = phi i32 [ 0, %entry ], [ %oi.next, %olatch ]
  %osum = phi i32 [ 0, %entry ], [ %osum.next, %olatch ]
  %omore = icmp slt i32 %oi, %n
  br i1 %omore, label %pre, label %done, !prof !3
pre:
  %pick = and i32 %oi, 255
  %normal = icmp ne i32 %pick, 41
  br i1 %normal, label %head, label %resume, !prof !1
resume:
  %r8.p = getelementptr inbounds i32, ptr %s, i64 40
  %r8 = load i32, ptr %r8.p, align 4
  %r9.p = getelementptr inbounds i32, ptr %s, i64 41
  %r9 = load i32, ptr %r9.p, align 4
  %r10.p = getelementptr inbounds i32, ptr %s, i64 42
  %r10 = load i32, ptr %r10.p, align 4
  %r11.p = getelementptr inbounds i32, ptr %s, i64 43
  %r11 = load i32, ptr %r11.p, align 4
  %r12.p = getelementptr inbounds i32, ptr %s, i64 44
  %r12 = load i32, ptr %r12.p, align 4
  %r13.p = getelementptr inbounds i32, ptr %s, i64 45
  %r13 = load i32, ptr %r13.p, align 4
  %r14.p = getelementptr inbounds i32, ptr %s, i64 46
  %r14 = load i32, ptr %r14.p, align 4
  %r15.p = getelementptr inbounds i32, ptr %s, i64 47
  %r15 = load i32, ptr %r15.p, align 4
  br label %mid
head:
  %h0 = phi i32 [ %o0, %pre ], [ %m0, %latch ]
  %h1 = phi i32 [ %o1, %pre ], [ %m1, %latch ]
  %h2 = phi i32 [ %o2, %pre ], [ %m2, %latch ]
  %h3 = phi i32 [ %o3, %pre ], [ %m3, %latch ]
  %h4 = phi i32 [ %o4, %pre ], [ %m4, %latch ]
  %h5 = phi i32 [ %o5, %pre ], [ %m5, %latch ]
  %h6 = phi i32 [ %o6, %pre ], [ %m6, %latch ]
  %h7 = phi i32 [ %o7, %pre ], [ %m7, %latch ]
  %h8 = phi i32 [ %o8, %pre ], [ %m8, %latch ]
  %h9 = phi i32 [ %o9, %pre ], [ %m9, %latch ]
  %h10 = phi i32 [ %o10, %pre ], [ %m10, %latch ]
  %h11 = phi i32 [ %o11, %pre ], [ %m11, %latch ]
  %h12 = phi i32 [ %o12, %pre ], [ %m12, %latch ]
  %h13 = phi i32 [ %o13, %pre ], [ %m13, %latch ]
  %h14 = phi i32 [ %o14, %pre ], [ %m14, %latch ]
  %h15 = phi i32 [ %o15, %pre ], [ %m15, %latch ]
  %i = phi i32 [ 0, %pre ], [ %i.next, %latch ]
  %acc = phi i32 [ 0, %pre ], [ %acc.next, %latch ]
  br label %step
step:
  %i2 = add i32 %i, 1
  br label %mid
mid:
  %m0 = phi i32 [ %o0, %resume ], [ %h0, %step ]
  %m1 = phi i32 [ %o1, %resume ], [ %h1, %step ]
  %m2 = phi i32 [ %o2, %resume ], [ %h2, %step ]
  %m3 = phi i32 [ %o3, %resume ], [ %h3, %step ]
  %m4 = phi i32 [ %o4, %resume ], [ %h4, %step ]
  %m5 = phi i32 [ %o5, %resume ], [ %h5, %step ]
  %m6 = phi i32 [ %o6, %resume ], [ %h6, %step ]
  %m7 = phi i32 [ %o7, %resume ], [ %h7, %step ]
  %m8 = phi i32 [ %r8, %resume ], [ %h8, %step ]
  %m9 = phi i32 [ %r9, %resume ], [ %h9, %step ]
  %m10 = phi i32 [ %r10, %resume ], [ %h10, %step ]
  %m11 = phi i32 [ %r11, %resume ], [ %h11, %step ]
  %m12 = phi i32 [ %r12, %resume ], [ %h12, %step ]
  %m13 = phi i32 [ %r13, %resume ], [ %h13, %step ]
  %m14 = phi i32 [ %r14, %resume ], [ %h14, %step ]
  %m15 = phi i32 [ %r15, %resume ], [ %h15, %step ]
  %j = phi i32 [ 0, %resume ], [ %i2, %step ]
  %b = phi i32 [ 0, %resume ], [ %acc, %step ]
  %jx = zext i32 %j to i64
  %jm = and i64 %jx, 63
  %q = getelementptr inbounds i32, ptr %data, i64 %jm
  %v = load i32, ptr %q, align 4
  %more = icmp slt i32 %j, 3
  br i1 %more, label %latch, label %iout, !prof !2
latch:
  %lp0 = getelementptr inbounds i32, ptr %data, i64 1
  %lt0 = load i32, ptr %lp0, align 4
  %lp1 = getelementptr inbounds i32, ptr %data, i64 2
  %lt1 = load i32, ptr %lp1, align 4
  %lp2 = getelementptr inbounds i32, ptr %data, i64 3
  %lt2 = load i32, ptr %lp2, align 4
  %lp3 = getelementptr inbounds i32, ptr %data, i64 4
  %lt3 = load i32, ptr %lp3, align 4
  %lp4 = getelementptr inbounds i32, ptr %data, i64 5
  %lt4 = load i32, ptr %lp4, align 4
  %lp5 = getelementptr inbounds i32, ptr %data, i64 6
  %lt5 = load i32, ptr %lp5, align 4
  %lp6 = getelementptr inbounds i32, ptr %data, i64 7
  %lt6 = load i32, ptr %lp6, align 4
  %lp7 = getelementptr inbounds i32, ptr %data, i64 8
  %lt7 = load i32, ptr %lp7, align 4
  %ls0 = add i32 %v, %lt0
  %ls1 = add i32 %ls0, %lt1
  %ls2 = add i32 %ls1, %lt2
  %ls3 = add i32 %ls2, %lt3
  %ls4 = add i32 %ls3, %lt4
  %ls5 = add i32 %ls4, %lt5
  %ls6 = add i32 %ls5, %lt6
  %ls7 = add i32 %ls6, %lt7
  %lu7 = xor i32 %ls7, %lt7
  %lu6 = xor i32 %lu7, %lt6
  %lu5 = xor i32 %lu6, %lt5
  %lu4 = xor i32 %lu5, %lt4
  %lu3 = xor i32 %lu4, %lt3
  %lu2 = xor i32 %lu3, %lt2
  %lu1 = xor i32 %lu2, %lt1
  %lu0 = xor i32 %lu1, %lt0
  %acc.next = add i32 %b, %lu0
  %i.next = add i32 %j, 1
  br label %head
iout:
  %c0 = icmp ne i32 %b, 0
  br i1 %c0, label %side0, label %join0, !prof !1
side0:
  %new0.0 = add i32 %m0, 1
  %new0.1 = add i32 %m1, 1
  %new0.2 = add i32 %m2, 1
  %new0.3 = add i32 %m3, 1
  %new0.4 = add i32 %m4, 1
  %new0.5 = add i32 %m5, 1
  %new0.6 = add i32 %m6, 1
  %new0.7 = add i32 %m7, 1
  %new0.8 = add i32 %m8, 1
  %new0.9 = add i32 %m9, 1
  %new0.10 = add i32 %m10, 1
  %new0.11 = add i32 %m11, 1
  %new0.12 = add i32 %m12, 1
  %new0.13 = add i32 %m13, 1
  %new0.14 = add i32 %m14, 1
  %new0.15 = add i32 %m15, 1
  br label %join0
join0:
  %jv0.0 = phi i32 [ %m0, %iout ], [ %new0.0, %side0 ]
  %jv0.1 = phi i32 [ %m1, %iout ], [ %new0.1, %side0 ]
  %jv0.2 = phi i32 [ %m2, %iout ], [ %new0.2, %side0 ]
  %jv0.3 = phi i32 [ %m3, %iout ], [ %new0.3, %side0 ]
  %jv0.4 = phi i32 [ %m4, %iout ], [ %new0.4, %side0 ]
  %jv0.5 = phi i32 [ %m5, %iout ], [ %new0.5, %side0 ]
  %jv0.6 = phi i32 [ %m6, %iout ], [ %new0.6, %side0 ]
  %jv0.7 = phi i32 [ %m7, %iout ], [ %new0.7, %side0 ]
  %jv0.8 = phi i32 [ %m8, %iout ], [ %new0.8, %side0 ]
  %jv0.9 = phi i32 [ %m9, %iout ], [ %new0.9, %side0 ]
  %jv0.10 = phi i32 [ %m10, %iout ], [ %new0.10, %side0 ]
  %jv0.11 = phi i32 [ %m11, %iout ], [ %new0.11, %side0 ]
  %jv0.12 = phi i32 [ %m12, %iout ], [ %new0.12, %side0 ]
  %jv0.13 = phi i32 [ %m13, %iout ], [ %new0.13, %side0 ]
  %jv0.14 = phi i32 [ %m14, %iout ], [ %new0.14, %side0 ]
  %jv0.15 = phi i32 [ %m15, %iout ], [ %new0.15, %side0 ]
  br label %olatch
olatch:
  %rd0 = add i32 %osum, %jv0.0
  %rd1 = add i32 %rd0, %jv0.1
  %rd2 = add i32 %rd1, %jv0.2
  %rd3 = add i32 %rd2, %jv0.3
  %rd4 = add i32 %rd3, %jv0.4
  %rd5 = add i32 %rd4, %jv0.5
  %rd6 = add i32 %rd5, %jv0.6
  %rd7 = add i32 %rd6, %jv0.7
  %rd8 = add i32 %rd7, %jv0.8
  %rd9 = add i32 %rd8, %jv0.9
  %rd10 = add i32 %rd9, %jv0.10
  %rd11 = add i32 %rd10, %jv0.11
  %rd12 = add i32 %rd11, %jv0.12
  %rd13 = add i32 %rd12, %jv0.13
  %rd14 = add i32 %rd13, %jv0.14
  %rd15 = add i32 %rd14, %jv0.15
  %osum.next = add i32 %rd15, %b
  %oi.next = add i32 %oi, 1
  br label %outer
done:
  %x0 = mul i32 %osum, 31
  %y0 = add i32 %x0, %o0
  %x1 = mul i32 %y0, 31
  %y1 = add i32 %x1, %o1
  %x2 = mul i32 %y1, 31
  %y2 = add i32 %x2, %o2
  %x3 = mul i32 %y2, 31
  %y3 = add i32 %x3, %o3
  %x4 = mul i32 %y3, 31
  %y4 = add i32 %x4, %o4
  %x5 = mul i32 %y4, 31
  %y5 = add i32 %x5, %o5
  %x6 = mul i32 %y5, 31
  %y6 = add i32 %x6, %o6
  %x7 = mul i32 %y6, 31
  %y7 = add i32 %x7, %o7
  %x8 = mul i32 %y7, 31
  %y8 = add i32 %x8, %o8
  %x9 = mul i32 %y8, 31
  %y9 = add i32 %x9, %o9
  %x10 = mul i32 %y9, 31
  %y10 = add i32 %x10, %o10
  %x11 = mul i32 %y10, 31
  %y11 = add i32 %x11, %o11
  %x12 = mul i32 %y11, 31
  %y12 = add i32 %x12, %o12
  %x13 = mul i32 %y12, 31
  %y13 = add i32 %x13, %o13
  %x14 = mul i32 %y13, 31
  %y14 = add i32 %x14, %o14
  %x15 = mul i32 %y14, 31
  %y15 = add i32 %x15, %o15
  ret i32 %y15
}

; The value leaves the inner loop through three updating joins to the outer
; back edge, a store that counts too: those joins do have to keep the copy.
define i32 @nested_outer(ptr %s, ptr %data, i32 %n) nounwind {
entry:
  %a0.p = getelementptr inbounds i32, ptr %s, i64 0
  %a0 = load i32, ptr %a0.p, align 4
  %a1.p = getelementptr inbounds i32, ptr %s, i64 1
  %a1 = load i32, ptr %a1.p, align 4
  %a2.p = getelementptr inbounds i32, ptr %s, i64 2
  %a2 = load i32, ptr %a2.p, align 4
  %a3.p = getelementptr inbounds i32, ptr %s, i64 3
  %a3 = load i32, ptr %a3.p, align 4
  %a4.p = getelementptr inbounds i32, ptr %s, i64 4
  %a4 = load i32, ptr %a4.p, align 4
  %a5.p = getelementptr inbounds i32, ptr %s, i64 5
  %a5 = load i32, ptr %a5.p, align 4
  %a6.p = getelementptr inbounds i32, ptr %s, i64 6
  %a6 = load i32, ptr %a6.p, align 4
  %a7.p = getelementptr inbounds i32, ptr %s, i64 7
  %a7 = load i32, ptr %a7.p, align 4
  %a8.p = getelementptr inbounds i32, ptr %s, i64 8
  %a8 = load i32, ptr %a8.p, align 4
  %a9.p = getelementptr inbounds i32, ptr %s, i64 9
  %a9 = load i32, ptr %a9.p, align 4
  %a10.p = getelementptr inbounds i32, ptr %s, i64 10
  %a10 = load i32, ptr %a10.p, align 4
  %a11.p = getelementptr inbounds i32, ptr %s, i64 11
  %a11 = load i32, ptr %a11.p, align 4
  %a12.p = getelementptr inbounds i32, ptr %s, i64 12
  %a12 = load i32, ptr %a12.p, align 4
  %a13.p = getelementptr inbounds i32, ptr %s, i64 13
  %a13 = load i32, ptr %a13.p, align 4
  %a14.p = getelementptr inbounds i32, ptr %s, i64 14
  %a14 = load i32, ptr %a14.p, align 4
  %a15.p = getelementptr inbounds i32, ptr %s, i64 15
  %a15 = load i32, ptr %a15.p, align 4
  br label %outer
outer:
  %o0 = phi i32 [ %a0, %entry ], [ %jv2.0, %olatch ]
  %o1 = phi i32 [ %a1, %entry ], [ %jv2.1, %olatch ]
  %o2 = phi i32 [ %a2, %entry ], [ %jv2.2, %olatch ]
  %o3 = phi i32 [ %a3, %entry ], [ %jv2.3, %olatch ]
  %o4 = phi i32 [ %a4, %entry ], [ %jv2.4, %olatch ]
  %o5 = phi i32 [ %a5, %entry ], [ %jv2.5, %olatch ]
  %o6 = phi i32 [ %a6, %entry ], [ %jv2.6, %olatch ]
  %o7 = phi i32 [ %a7, %entry ], [ %jv2.7, %olatch ]
  %o8 = phi i32 [ %a8, %entry ], [ %jv2.8, %olatch ]
  %o9 = phi i32 [ %a9, %entry ], [ %jv2.9, %olatch ]
  %o10 = phi i32 [ %a10, %entry ], [ %jv2.10, %olatch ]
  %o11 = phi i32 [ %a11, %entry ], [ %jv2.11, %olatch ]
  %o12 = phi i32 [ %a12, %entry ], [ %jv2.12, %olatch ]
  %o13 = phi i32 [ %a13, %entry ], [ %jv2.13, %olatch ]
  %o14 = phi i32 [ %a14, %entry ], [ %jv2.14, %olatch ]
  %o15 = phi i32 [ %a15, %entry ], [ %jv2.15, %olatch ]
  %oi = phi i32 [ 0, %entry ], [ %oi.next, %olatch ]
  %osum = phi i32 [ 0, %entry ], [ %osum.next, %olatch ]
  %omore = icmp slt i32 %oi, %n
  br i1 %omore, label %pre, label %done, !prof !3
pre:
  %pick = and i32 %oi, 255
  %normal = icmp ne i32 %pick, 41
  br i1 %normal, label %head, label %resume, !prof !1
resume:
  %r8.p = getelementptr inbounds i32, ptr %s, i64 40
  %r8 = load i32, ptr %r8.p, align 4
  %r9.p = getelementptr inbounds i32, ptr %s, i64 41
  %r9 = load i32, ptr %r9.p, align 4
  %r10.p = getelementptr inbounds i32, ptr %s, i64 42
  %r10 = load i32, ptr %r10.p, align 4
  %r11.p = getelementptr inbounds i32, ptr %s, i64 43
  %r11 = load i32, ptr %r11.p, align 4
  %r12.p = getelementptr inbounds i32, ptr %s, i64 44
  %r12 = load i32, ptr %r12.p, align 4
  %r13.p = getelementptr inbounds i32, ptr %s, i64 45
  %r13 = load i32, ptr %r13.p, align 4
  %r14.p = getelementptr inbounds i32, ptr %s, i64 46
  %r14 = load i32, ptr %r14.p, align 4
  %r15.p = getelementptr inbounds i32, ptr %s, i64 47
  %r15 = load i32, ptr %r15.p, align 4
  br label %mid
head:
  %h0 = phi i32 [ %o0, %pre ], [ %m0, %latch ]
  %h1 = phi i32 [ %o1, %pre ], [ %m1, %latch ]
  %h2 = phi i32 [ %o2, %pre ], [ %m2, %latch ]
  %h3 = phi i32 [ %o3, %pre ], [ %m3, %latch ]
  %h4 = phi i32 [ %o4, %pre ], [ %m4, %latch ]
  %h5 = phi i32 [ %o5, %pre ], [ %m5, %latch ]
  %h6 = phi i32 [ %o6, %pre ], [ %m6, %latch ]
  %h7 = phi i32 [ %o7, %pre ], [ %m7, %latch ]
  %h8 = phi i32 [ %o8, %pre ], [ %m8, %latch ]
  %h9 = phi i32 [ %o9, %pre ], [ %m9, %latch ]
  %h10 = phi i32 [ %o10, %pre ], [ %m10, %latch ]
  %h11 = phi i32 [ %o11, %pre ], [ %m11, %latch ]
  %h12 = phi i32 [ %o12, %pre ], [ %m12, %latch ]
  %h13 = phi i32 [ %o13, %pre ], [ %m13, %latch ]
  %h14 = phi i32 [ %o14, %pre ], [ %m14, %latch ]
  %h15 = phi i32 [ %o15, %pre ], [ %m15, %latch ]
  %i = phi i32 [ 0, %pre ], [ %i.next, %latch ]
  %acc = phi i32 [ 0, %pre ], [ %acc.next, %latch ]
  br label %step
step:
  %i2 = add i32 %i, 1
  br label %mid
mid:
  %m0 = phi i32 [ %o0, %resume ], [ %h0, %step ]
  %m1 = phi i32 [ %o1, %resume ], [ %h1, %step ]
  %m2 = phi i32 [ %o2, %resume ], [ %h2, %step ]
  %m3 = phi i32 [ %o3, %resume ], [ %h3, %step ]
  %m4 = phi i32 [ %o4, %resume ], [ %h4, %step ]
  %m5 = phi i32 [ %o5, %resume ], [ %h5, %step ]
  %m6 = phi i32 [ %o6, %resume ], [ %h6, %step ]
  %m7 = phi i32 [ %o7, %resume ], [ %h7, %step ]
  %m8 = phi i32 [ %r8, %resume ], [ %h8, %step ]
  %m9 = phi i32 [ %r9, %resume ], [ %h9, %step ]
  %m10 = phi i32 [ %r10, %resume ], [ %h10, %step ]
  %m11 = phi i32 [ %r11, %resume ], [ %h11, %step ]
  %m12 = phi i32 [ %r12, %resume ], [ %h12, %step ]
  %m13 = phi i32 [ %r13, %resume ], [ %h13, %step ]
  %m14 = phi i32 [ %r14, %resume ], [ %h14, %step ]
  %m15 = phi i32 [ %r15, %resume ], [ %h15, %step ]
  %j = phi i32 [ 0, %resume ], [ %i2, %step ]
  %b = phi i32 [ 0, %resume ], [ %acc, %step ]
  %jx = zext i32 %j to i64
  %jm = and i64 %jx, 63
  %q = getelementptr inbounds i32, ptr %data, i64 %jm
  %v = load i32, ptr %q, align 4
  %more = icmp slt i32 %j, 3
  br i1 %more, label %latch, label %iout, !prof !2
latch:
  %lp0 = getelementptr inbounds i32, ptr %data, i64 1
  %lt0 = load i32, ptr %lp0, align 4
  %lp1 = getelementptr inbounds i32, ptr %data, i64 2
  %lt1 = load i32, ptr %lp1, align 4
  %lp2 = getelementptr inbounds i32, ptr %data, i64 3
  %lt2 = load i32, ptr %lp2, align 4
  %lp3 = getelementptr inbounds i32, ptr %data, i64 4
  %lt3 = load i32, ptr %lp3, align 4
  %lp4 = getelementptr inbounds i32, ptr %data, i64 5
  %lt4 = load i32, ptr %lp4, align 4
  %lp5 = getelementptr inbounds i32, ptr %data, i64 6
  %lt5 = load i32, ptr %lp5, align 4
  %lp6 = getelementptr inbounds i32, ptr %data, i64 7
  %lt6 = load i32, ptr %lp6, align 4
  %lp7 = getelementptr inbounds i32, ptr %data, i64 8
  %lt7 = load i32, ptr %lp7, align 4
  %ls0 = add i32 %v, %lt0
  %ls1 = add i32 %ls0, %lt1
  %ls2 = add i32 %ls1, %lt2
  %ls3 = add i32 %ls2, %lt3
  %ls4 = add i32 %ls3, %lt4
  %ls5 = add i32 %ls4, %lt5
  %ls6 = add i32 %ls5, %lt6
  %ls7 = add i32 %ls6, %lt7
  %lu7 = xor i32 %ls7, %lt7
  %lu6 = xor i32 %lu7, %lt6
  %lu5 = xor i32 %lu6, %lt5
  %lu4 = xor i32 %lu5, %lt4
  %lu3 = xor i32 %lu4, %lt3
  %lu2 = xor i32 %lu3, %lt2
  %lu1 = xor i32 %lu2, %lt1
  %lu0 = xor i32 %lu1, %lt0
  %acc.next = add i32 %b, %lu0
  %i.next = add i32 %j, 1
  br label %head
iout:
  %c0 = icmp ne i32 %b, 0
  br i1 %c0, label %side0, label %join0, !prof !1
side0:
  %new0.0 = add i32 %m0, 1
  %new0.1 = add i32 %m1, 1
  %new0.2 = add i32 %m2, 1
  %new0.3 = add i32 %m3, 1
  %new0.4 = add i32 %m4, 1
  %new0.5 = add i32 %m5, 1
  %new0.6 = add i32 %m6, 1
  %new0.7 = add i32 %m7, 1
  %new0.8 = add i32 %m8, 1
  %new0.9 = add i32 %m9, 1
  %new0.10 = add i32 %m10, 1
  %new0.11 = add i32 %m11, 1
  %new0.12 = add i32 %m12, 1
  %new0.13 = add i32 %m13, 1
  %new0.14 = add i32 %m14, 1
  %new0.15 = add i32 %m15, 1
  br label %join0
join0:
  %jv0.0 = phi i32 [ %m0, %iout ], [ %new0.0, %side0 ]
  %jv0.1 = phi i32 [ %m1, %iout ], [ %new0.1, %side0 ]
  %jv0.2 = phi i32 [ %m2, %iout ], [ %new0.2, %side0 ]
  %jv0.3 = phi i32 [ %m3, %iout ], [ %new0.3, %side0 ]
  %jv0.4 = phi i32 [ %m4, %iout ], [ %new0.4, %side0 ]
  %jv0.5 = phi i32 [ %m5, %iout ], [ %new0.5, %side0 ]
  %jv0.6 = phi i32 [ %m6, %iout ], [ %new0.6, %side0 ]
  %jv0.7 = phi i32 [ %m7, %iout ], [ %new0.7, %side0 ]
  %jv0.8 = phi i32 [ %m8, %iout ], [ %new0.8, %side0 ]
  %jv0.9 = phi i32 [ %m9, %iout ], [ %new0.9, %side0 ]
  %jv0.10 = phi i32 [ %m10, %iout ], [ %new0.10, %side0 ]
  %jv0.11 = phi i32 [ %m11, %iout ], [ %new0.11, %side0 ]
  %jv0.12 = phi i32 [ %m12, %iout ], [ %new0.12, %side0 ]
  %jv0.13 = phi i32 [ %m13, %iout ], [ %new0.13, %side0 ]
  %jv0.14 = phi i32 [ %m14, %iout ], [ %new0.14, %side0 ]
  %jv0.15 = phi i32 [ %m15, %iout ], [ %new0.15, %side0 ]
  %c1 = icmp ne i32 %b, 1
  br i1 %c1, label %side1, label %join1, !prof !1
side1:
  %new1.0 = add i32 %jv0.0, 2
  %new1.1 = add i32 %jv0.1, 2
  %new1.2 = add i32 %jv0.2, 2
  %new1.3 = add i32 %jv0.3, 2
  %new1.4 = add i32 %jv0.4, 2
  %new1.5 = add i32 %jv0.5, 2
  %new1.6 = add i32 %jv0.6, 2
  %new1.7 = add i32 %jv0.7, 2
  %new1.8 = add i32 %jv0.8, 2
  %new1.9 = add i32 %jv0.9, 2
  %new1.10 = add i32 %jv0.10, 2
  %new1.11 = add i32 %jv0.11, 2
  %new1.12 = add i32 %jv0.12, 2
  %new1.13 = add i32 %jv0.13, 2
  %new1.14 = add i32 %jv0.14, 2
  %new1.15 = add i32 %jv0.15, 2
  br label %join1
join1:
  %jv1.0 = phi i32 [ %jv0.0, %join0 ], [ %new1.0, %side1 ]
  %jv1.1 = phi i32 [ %jv0.1, %join0 ], [ %new1.1, %side1 ]
  %jv1.2 = phi i32 [ %jv0.2, %join0 ], [ %new1.2, %side1 ]
  %jv1.3 = phi i32 [ %jv0.3, %join0 ], [ %new1.3, %side1 ]
  %jv1.4 = phi i32 [ %jv0.4, %join0 ], [ %new1.4, %side1 ]
  %jv1.5 = phi i32 [ %jv0.5, %join0 ], [ %new1.5, %side1 ]
  %jv1.6 = phi i32 [ %jv0.6, %join0 ], [ %new1.6, %side1 ]
  %jv1.7 = phi i32 [ %jv0.7, %join0 ], [ %new1.7, %side1 ]
  %jv1.8 = phi i32 [ %jv0.8, %join0 ], [ %new1.8, %side1 ]
  %jv1.9 = phi i32 [ %jv0.9, %join0 ], [ %new1.9, %side1 ]
  %jv1.10 = phi i32 [ %jv0.10, %join0 ], [ %new1.10, %side1 ]
  %jv1.11 = phi i32 [ %jv0.11, %join0 ], [ %new1.11, %side1 ]
  %jv1.12 = phi i32 [ %jv0.12, %join0 ], [ %new1.12, %side1 ]
  %jv1.13 = phi i32 [ %jv0.13, %join0 ], [ %new1.13, %side1 ]
  %jv1.14 = phi i32 [ %jv0.14, %join0 ], [ %new1.14, %side1 ]
  %jv1.15 = phi i32 [ %jv0.15, %join0 ], [ %new1.15, %side1 ]
  %c2 = icmp ne i32 %b, 2
  br i1 %c2, label %side2, label %join2, !prof !1
side2:
  %new2.0 = add i32 %jv1.0, 3
  %new2.1 = add i32 %jv1.1, 3
  %new2.2 = add i32 %jv1.2, 3
  %new2.3 = add i32 %jv1.3, 3
  %new2.4 = add i32 %jv1.4, 3
  %new2.5 = add i32 %jv1.5, 3
  %new2.6 = add i32 %jv1.6, 3
  %new2.7 = add i32 %jv1.7, 3
  %new2.8 = add i32 %jv1.8, 3
  %new2.9 = add i32 %jv1.9, 3
  %new2.10 = add i32 %jv1.10, 3
  %new2.11 = add i32 %jv1.11, 3
  %new2.12 = add i32 %jv1.12, 3
  %new2.13 = add i32 %jv1.13, 3
  %new2.14 = add i32 %jv1.14, 3
  %new2.15 = add i32 %jv1.15, 3
  br label %join2
join2:
  %jv2.0 = phi i32 [ %jv1.0, %join1 ], [ %new2.0, %side2 ]
  %jv2.1 = phi i32 [ %jv1.1, %join1 ], [ %new2.1, %side2 ]
  %jv2.2 = phi i32 [ %jv1.2, %join1 ], [ %new2.2, %side2 ]
  %jv2.3 = phi i32 [ %jv1.3, %join1 ], [ %new2.3, %side2 ]
  %jv2.4 = phi i32 [ %jv1.4, %join1 ], [ %new2.4, %side2 ]
  %jv2.5 = phi i32 [ %jv1.5, %join1 ], [ %new2.5, %side2 ]
  %jv2.6 = phi i32 [ %jv1.6, %join1 ], [ %new2.6, %side2 ]
  %jv2.7 = phi i32 [ %jv1.7, %join1 ], [ %new2.7, %side2 ]
  %jv2.8 = phi i32 [ %jv1.8, %join1 ], [ %new2.8, %side2 ]
  %jv2.9 = phi i32 [ %jv1.9, %join1 ], [ %new2.9, %side2 ]
  %jv2.10 = phi i32 [ %jv1.10, %join1 ], [ %new2.10, %side2 ]
  %jv2.11 = phi i32 [ %jv1.11, %join1 ], [ %new2.11, %side2 ]
  %jv2.12 = phi i32 [ %jv1.12, %join1 ], [ %new2.12, %side2 ]
  %jv2.13 = phi i32 [ %jv1.13, %join1 ], [ %new2.13, %side2 ]
  %jv2.14 = phi i32 [ %jv1.14, %join1 ], [ %new2.14, %side2 ]
  %jv2.15 = phi i32 [ %jv1.15, %join1 ], [ %new2.15, %side2 ]
  br label %olatch
olatch:
  %osum.next = add i32 %osum, %b
  %oi.next = add i32 %oi, 1
  br label %outer
done:
  %x0 = mul i32 %osum, 31
  %y0 = add i32 %x0, %o0
  %x1 = mul i32 %y0, 31
  %y1 = add i32 %x1, %o1
  %x2 = mul i32 %y1, 31
  %y2 = add i32 %x2, %o2
  %x3 = mul i32 %y2, 31
  %y3 = add i32 %x3, %o3
  %x4 = mul i32 %y3, 31
  %y4 = add i32 %x4, %o4
  %x5 = mul i32 %y4, 31
  %y5 = add i32 %x5, %o5
  %x6 = mul i32 %y5, 31
  %y6 = add i32 %x6, %o6
  %x7 = mul i32 %y6, 31
  %y7 = add i32 %x7, %o7
  %x8 = mul i32 %y7, 31
  %y8 = add i32 %x8, %o8
  %x9 = mul i32 %y8, 31
  %y9 = add i32 %x9, %o9
  %x10 = mul i32 %y9, 31
  %y10 = add i32 %x10, %o10
  %x11 = mul i32 %y10, 31
  %y11 = add i32 %x11, %o11
  %x12 = mul i32 %y11, 31
  %y12 = add i32 %x12, %o12
  %x13 = mul i32 %y12, 31
  %y13 = add i32 %x13, %o13
  %x14 = mul i32 %y13, 31
  %y14 = add i32 %x14, %o14
  %x15 = mul i32 %y14, 31
  %y15 = add i32 %x15, %o15
  ret i32 %y15
}

!0 = !{!"branch_weights", i32 1, i32 40}
!1 = !{!"branch_weights", i32 40, i32 1}
!2 = !{!"branch_weights", i32 1, i32 1}
!3 = !{!"branch_weights", i32 40, i32 1}
!4 = !{!"branch_weights", i32 1, i32 40}
!5 = !{!"branch_weights", i32 1, i32 1}
