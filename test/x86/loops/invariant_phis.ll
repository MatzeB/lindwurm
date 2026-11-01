; Operations on block arguments of loop invariants, copied into the edges
; that feed them by the generic rewrite (isel/invariant_phis.py):
; invariant_phis.mi, cg.invariant_phis.t; invariant_phis_check.ll runs them.
target triple = "x86_64-unknown-linux-gnu"

; Eight values step by one of two sets of eight invariants, chosen by the
; counter's lowest bit: more invariants than registers. The steps are phis
; of two invariants in %join; each path adds its own steps from their slots.
define void @steps8(ptr %out, i64 %n, ptr %even, ptr %odd) {
entry:
  %e0 = load i32, ptr %even
  %pe1 = getelementptr i32, ptr %even, i64 1
  %e1 = load i32, ptr %pe1
  %pe2 = getelementptr i32, ptr %even, i64 2
  %e2 = load i32, ptr %pe2
  %pe3 = getelementptr i32, ptr %even, i64 3
  %e3 = load i32, ptr %pe3
  %pe4 = getelementptr i32, ptr %even, i64 4
  %e4 = load i32, ptr %pe4
  %pe5 = getelementptr i32, ptr %even, i64 5
  %e5 = load i32, ptr %pe5
  %pe6 = getelementptr i32, ptr %even, i64 6
  %e6 = load i32, ptr %pe6
  %pe7 = getelementptr i32, ptr %even, i64 7
  %e7 = load i32, ptr %pe7
  %o0 = load i32, ptr %odd
  %po1 = getelementptr i32, ptr %odd, i64 1
  %o1 = load i32, ptr %po1
  %po2 = getelementptr i32, ptr %odd, i64 2
  %o2 = load i32, ptr %po2
  %po3 = getelementptr i32, ptr %odd, i64 3
  %o3 = load i32, ptr %po3
  %po4 = getelementptr i32, ptr %odd, i64 4
  %o4 = load i32, ptr %po4
  %po5 = getelementptr i32, ptr %odd, i64 5
  %o5 = load i32, ptr %po5
  %po6 = getelementptr i32, ptr %odd, i64 6
  %o6 = load i32, ptr %po6
  %po7 = getelementptr i32, ptr %odd, i64 7
  %o7 = load i32, ptr %po7
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %join ]
  %v0 = phi i32 [ 0, %entry ], [ %w0, %join ]
  %v1 = phi i32 [ 1, %entry ], [ %w1, %join ]
  %v2 = phi i32 [ 2, %entry ], [ %w2, %join ]
  %v3 = phi i32 [ 3, %entry ], [ %w3, %join ]
  %v4 = phi i32 [ 4, %entry ], [ %w4, %join ]
  %v5 = phi i32 [ 5, %entry ], [ %w5, %join ]
  %v6 = phi i32 [ 6, %entry ], [ %w6, %join ]
  %v7 = phi i32 [ 7, %entry ], [ %w7, %join ]
  %row = getelementptr [8 x i32], ptr %out, i64 %i
  store i32 %v0, ptr %row
  %r1 = getelementptr i32, ptr %row, i64 1
  store i32 %v1, ptr %r1
  %r2 = getelementptr i32, ptr %row, i64 2
  store i32 %v2, ptr %r2
  %r3 = getelementptr i32, ptr %row, i64 3
  store i32 %v3, ptr %r3
  %r4 = getelementptr i32, ptr %row, i64 4
  store i32 %v4, ptr %r4
  %r5 = getelementptr i32, ptr %row, i64 5
  store i32 %v5, ptr %r5
  %r6 = getelementptr i32, ptr %row, i64 6
  store i32 %v6, ptr %r6
  %r7 = getelementptr i32, ptr %row, i64 7
  store i32 %v7, ptr %r7
  %bit = and i64 %i, 1
  %is.odd = icmp ne i64 %bit, 0
  br i1 %is.odd, label %odd.path, label %join

odd.path:
  br label %join

join:
  %s0 = phi i32 [ %o0, %odd.path ], [ %e0, %loop ]
  %s1 = phi i32 [ %o1, %odd.path ], [ %e1, %loop ]
  %s2 = phi i32 [ %o2, %odd.path ], [ %e2, %loop ]
  %s3 = phi i32 [ %o3, %odd.path ], [ %e3, %loop ]
  %s4 = phi i32 [ %o4, %odd.path ], [ %e4, %loop ]
  %s5 = phi i32 [ %o5, %odd.path ], [ %e5, %loop ]
  %s6 = phi i32 [ %o6, %odd.path ], [ %e6, %loop ]
  %s7 = phi i32 [ %o7, %odd.path ], [ %e7, %loop ]
  %w0 = add nsw i32 %s0, %v0
  %w1 = add nsw i32 %s1, %v1
  %w2 = add nsw i32 %s2, %v2
  %w3 = add nsw i32 %s3, %v3
  %w4 = add nsw i32 %s4, %v4
  %w5 = add nsw i32 %s5, %v5
  %w6 = add nsw i32 %s6, %v6
  %w7 = add nsw i32 %s7, %v7
  %i.next = add nuw i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; A subtraction keeps its operand order: the invariant is subtracted on
; one path and subtracted from on the other. A constant counts as invariant.
define i32 @sub_both_ways(i32 %n, i32 %a, i32 %b, i1 %c) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %join ]
  %x = phi i32 [ 100, %entry ], [ %y, %join ]
  br i1 %c, label %then, label %join

then:
  br label %join

join:
  %s = phi i32 [ %a, %then ], [ 7, %loop ]
  %t = phi i32 [ %b, %then ], [ %a, %loop ]
  %d = sub i32 %x, %s
  %y = sub i32 %t, %d
  %i.next = add i32 %i, 1
  %done = icmp eq i32 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i32 %y
}

; Floating point keeps its flags.
define float @fadd_flags(i32 %n, float %a, float %b) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %join ]
  %x = phi float [ 0.0, %entry ], [ %y, %join ]
  %bit = and i32 %i, 1
  %c = icmp eq i32 %bit, 0
  br i1 %c, label %then, label %else

then:
  br label %join

else:
  br label %join

join:
  %s = phi float [ %a, %then ], [ %b, %else ]
  %y = fadd nnan float %x, %s
  %i.next = add i32 %i, 1
  %done = icmp eq i32 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret float %y
}

; Left alone: an input computed in the loop, a phi with two users, an
; operation in another block, a division, and a join outside any loop.
define i32 @unchanged(i32 %n, i32 %a, i32 %b, i1 %c) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %latch ]
  %x = phi i32 [ 1, %entry ], [ %x5, %latch ]
  %ia = add i32 %i, %a
  br i1 %c, label %then, label %join

then:
  br label %join

join:
  %varying = phi i32 [ %ia, %then ], [ %b, %loop ]
  %shared = phi i32 [ %a, %then ], [ %b, %loop ]
  %elsewhere = phi i32 [ %b, %then ], [ %a, %loop ]
  %divisor = phi i32 [ 3, %then ], [ 5, %loop ]
  %x1 = add i32 %x, %varying
  %x2 = add i32 %x1, %shared
  %x3 = mul i32 %x2, %shared
  %x4 = udiv i32 %x3, %divisor
  br label %latch

latch:
  %x5 = xor i32 %x4, %elsewhere
  %i.next = add i32 %i, 1
  %done = icmp eq i32 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  br i1 %c, label %one, label %two

one:
  br label %after

two:
  br label %after

after:
  %outside = phi i32 [ %a, %one ], [ %b, %two ]
  %r = add i32 %x5, %outside
  ret i32 %r
}

; Constants on both operands fold to the constant computed in the width of
; the operation: no multiply runs on either path.
define i32 @constants(i32 %n, i1 %c) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %join ]
  %x = phi i32 [ 0, %entry ], [ %y, %join ]
  br i1 %c, label %then, label %join

then:
  br label %join

join:
  %s = phi i32 [ 3, %then ], [ -5, %loop ]
  %s8 = phi i8 [ 100, %then ], [ 120, %loop ]
  %d = mul i32 %s, 1000
  %d8 = mul i8 %s8, 3
  %z = zext i8 %d8 to i32
  %xd = add i32 %x, %d
  %y = add i32 %xd, %z
  %i.next = add i32 %i, 1
  %done = icmp eq i32 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i32 %y
}
