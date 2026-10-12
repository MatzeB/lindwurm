; An outer loop that is left from a conditional branch in its body, with an
; inner loop carrying more values than there are registers, so that %k,
; which only the code after the loops reads, is spilled inside it, and a
; path around the inner loop on which %k stays in its register. The
; reload of %k for the code after the loops belongs in the exit block, not
; in front of the outer loop's exit branch, where every round of the outer
; loop would execute it.
target triple = "x86_64-unknown-linux-gnu"

define i64 @loop_exit_restore(ptr %p, i64 %n, i64 %k) {
entry:
  br label %outer

outer:
  %i = phi i64 [ %n, %entry ], [ %i.dec, %inner.exit ]
  %y0 = phi i64 [ 0, %entry ], [ %x0, %inner.exit ]
  %y1 = phi i64 [ 0, %entry ], [ %x1, %inner.exit ]
  %y2 = phi i64 [ 0, %entry ], [ %x2, %inner.exit ]
  %y3 = phi i64 [ 0, %entry ], [ %x3, %inner.exit ]
  %y4 = phi i64 [ 0, %entry ], [ %x4, %inner.exit ]
  %y5 = phi i64 [ 0, %entry ], [ %x5, %inner.exit ]
  %y6 = phi i64 [ 0, %entry ], [ %x6, %inner.exit ]
  %y7 = phi i64 [ 0, %entry ], [ %x7, %inner.exit ]
  %y8 = phi i64 [ 0, %entry ], [ %x8, %inner.exit ]
  %y9 = phi i64 [ 0, %entry ], [ %x9, %inner.exit ]
  %y10 = phi i64 [ 0, %entry ], [ %x10, %inner.exit ]
  %y11 = phi i64 [ 0, %entry ], [ %x11, %inner.exit ]
  %small = icmp ult i64 %i, 3
  br i1 %small, label %inner.exit, label %outer.body

outer.body:
  br label %inner

inner:
  %j = phi i64 [ 0, %outer.body ], [ %j.next, %inner ]
  %a0 = phi i64 [ 0, %outer.body ], [ %a0.next, %inner ]
  %a1 = phi i64 [ 0, %outer.body ], [ %a1.next, %inner ]
  %a2 = phi i64 [ 0, %outer.body ], [ %a2.next, %inner ]
  %a3 = phi i64 [ 0, %outer.body ], [ %a3.next, %inner ]
  %a4 = phi i64 [ 0, %outer.body ], [ %a4.next, %inner ]
  %a5 = phi i64 [ 0, %outer.body ], [ %a5.next, %inner ]
  %a6 = phi i64 [ 0, %outer.body ], [ %a6.next, %inner ]
  %a7 = phi i64 [ 0, %outer.body ], [ %a7.next, %inner ]
  %a8 = phi i64 [ 0, %outer.body ], [ %a8.next, %inner ]
  %a9 = phi i64 [ 0, %outer.body ], [ %a9.next, %inner ]
  %a10 = phi i64 [ 0, %outer.body ], [ %a10.next, %inner ]
  %a11 = phi i64 [ 0, %outer.body ], [ %a11.next, %inner ]
  %row = mul i64 %j, 12
  %q = getelementptr i64, ptr %p, i64 %row
  %p0 = getelementptr i64, ptr %q, i64 0
  %v0 = load i64, ptr %p0
  %a0.next = add i64 %a0, %v0
  %p1 = getelementptr i64, ptr %q, i64 1
  %v1 = load i64, ptr %p1
  %a1.next = add i64 %a1, %v1
  %p2 = getelementptr i64, ptr %q, i64 2
  %v2 = load i64, ptr %p2
  %a2.next = add i64 %a2, %v2
  %p3 = getelementptr i64, ptr %q, i64 3
  %v3 = load i64, ptr %p3
  %a3.next = add i64 %a3, %v3
  %p4 = getelementptr i64, ptr %q, i64 4
  %v4 = load i64, ptr %p4
  %a4.next = add i64 %a4, %v4
  %p5 = getelementptr i64, ptr %q, i64 5
  %v5 = load i64, ptr %p5
  %a5.next = add i64 %a5, %v5
  %p6 = getelementptr i64, ptr %q, i64 6
  %v6 = load i64, ptr %p6
  %a6.next = add i64 %a6, %v6
  %p7 = getelementptr i64, ptr %q, i64 7
  %v7 = load i64, ptr %p7
  %a7.next = add i64 %a7, %v7
  %p8 = getelementptr i64, ptr %q, i64 8
  %v8 = load i64, ptr %p8
  %a8.next = add i64 %a8, %v8
  %p9 = getelementptr i64, ptr %q, i64 9
  %v9 = load i64, ptr %p9
  %a9.next = add i64 %a9, %v9
  %p10 = getelementptr i64, ptr %q, i64 10
  %v10 = load i64, ptr %p10
  %a10.next = add i64 %a10, %v10
  %p11 = getelementptr i64, ptr %q, i64 11
  %v11 = load i64, ptr %p11
  %a11.next = add i64 %a11, %v11
  %j.next = add i64 %j, 1
  %more = icmp ult i64 %j.next, %i
  br i1 %more, label %inner, label %inner.exit

inner.exit:
  %x0 = phi i64 [ %a0.next, %inner ], [ %y0, %outer ]
  %x1 = phi i64 [ %a1.next, %inner ], [ %y1, %outer ]
  %x2 = phi i64 [ %a2.next, %inner ], [ %y2, %outer ]
  %x3 = phi i64 [ %a3.next, %inner ], [ %y3, %outer ]
  %x4 = phi i64 [ %a4.next, %inner ], [ %y4, %outer ]
  %x5 = phi i64 [ %a5.next, %inner ], [ %y5, %outer ]
  %x6 = phi i64 [ %a6.next, %inner ], [ %y6, %outer ]
  %x7 = phi i64 [ %a7.next, %inner ], [ %y7, %outer ]
  %x8 = phi i64 [ %a8.next, %inner ], [ %y8, %outer ]
  %x9 = phi i64 [ %a9.next, %inner ], [ %y9, %outer ]
  %x10 = phi i64 [ %a10.next, %inner ], [ %y10, %outer ]
  %x11 = phi i64 [ %a11.next, %inner ], [ %y11, %outer ]
  %i.dec = add i64 %i, -1
  %done = icmp eq i64 %i.dec, 1
  br i1 %done, label %exit, label %outer

exit:
  %s0 = add i64 %x0, %k
  %s1 = add i64 %s0, %x1
  %s2 = add i64 %s1, %x2
  %s3 = add i64 %s2, %x3
  %s4 = add i64 %s3, %x4
  %s5 = add i64 %s4, %x5
  %s6 = add i64 %s5, %x6
  %s7 = add i64 %s6, %x7
  %s8 = add i64 %s7, %x8
  %s9 = add i64 %s8, %x9
  %s10 = add i64 %s9, %x10
  %s11 = add i64 %s10, %x11
  ret i64 %s11
}
