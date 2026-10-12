; Same pressure as spill.ll, but the loop body forks and joins again, so
; the values have to be reconciled at a join with two predecessors rather
; than only around the back edge.
;
; The branch adds k on the first half of the iterations and subtracts it on
; the second half, which leaves every accumulator at its starting value and
; the sum at 1+2+...+20 = 210.

define i32 @main() {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %join ]
  %a1 = phi i32 [ 1, %entry ], [ %n1, %join ]
  %a2 = phi i32 [ 2, %entry ], [ %n2, %join ]
  %a3 = phi i32 [ 3, %entry ], [ %n3, %join ]
  %a4 = phi i32 [ 4, %entry ], [ %n4, %join ]
  %a5 = phi i32 [ 5, %entry ], [ %n5, %join ]
  %a6 = phi i32 [ 6, %entry ], [ %n6, %join ]
  %a7 = phi i32 [ 7, %entry ], [ %n7, %join ]
  %a8 = phi i32 [ 8, %entry ], [ %n8, %join ]
  %a9 = phi i32 [ 9, %entry ], [ %n9, %join ]
  %a10 = phi i32 [ 10, %entry ], [ %n10, %join ]
  %a11 = phi i32 [ 11, %entry ], [ %n11, %join ]
  %a12 = phi i32 [ 12, %entry ], [ %n12, %join ]
  %a13 = phi i32 [ 13, %entry ], [ %n13, %join ]
  %a14 = phi i32 [ 14, %entry ], [ %n14, %join ]
  %a15 = phi i32 [ 15, %entry ], [ %n15, %join ]
  %a16 = phi i32 [ 16, %entry ], [ %n16, %join ]
  %a17 = phi i32 [ 17, %entry ], [ %n17, %join ]
  %a18 = phi i32 [ 18, %entry ], [ %n18, %join ]
  %a19 = phi i32 [ 19, %entry ], [ %n19, %join ]
  %a20 = phi i32 [ 20, %entry ], [ %n20, %join ]
  %up = icmp slt i32 %i, 6
  br i1 %up, label %then, label %else

then:
  %t1 = add i32 %a1, 1
  %t2 = add i32 %a2, 2
  %t3 = add i32 %a3, 3
  %t4 = add i32 %a4, 4
  %t5 = add i32 %a5, 5
  %t6 = add i32 %a6, 6
  %t7 = add i32 %a7, 7
  %t8 = add i32 %a8, 8
  %t9 = add i32 %a9, 9
  %t10 = add i32 %a10, 10
  %t11 = add i32 %a11, 11
  %t12 = add i32 %a12, 12
  %t13 = add i32 %a13, 13
  %t14 = add i32 %a14, 14
  %t15 = add i32 %a15, 15
  %t16 = add i32 %a16, 16
  %t17 = add i32 %a17, 17
  %t18 = add i32 %a18, 18
  %t19 = add i32 %a19, 19
  %t20 = add i32 %a20, 20
  br label %join

else:
  %e1 = sub i32 %a1, 1
  %e2 = sub i32 %a2, 2
  %e3 = sub i32 %a3, 3
  %e4 = sub i32 %a4, 4
  %e5 = sub i32 %a5, 5
  %e6 = sub i32 %a6, 6
  %e7 = sub i32 %a7, 7
  %e8 = sub i32 %a8, 8
  %e9 = sub i32 %a9, 9
  %e10 = sub i32 %a10, 10
  %e11 = sub i32 %a11, 11
  %e12 = sub i32 %a12, 12
  %e13 = sub i32 %a13, 13
  %e14 = sub i32 %a14, 14
  %e15 = sub i32 %a15, 15
  %e16 = sub i32 %a16, 16
  %e17 = sub i32 %a17, 17
  %e18 = sub i32 %a18, 18
  %e19 = sub i32 %a19, 19
  %e20 = sub i32 %a20, 20
  br label %join

join:
  %n1 = phi i32 [ %t1, %then ], [ %e1, %else ]
  %n2 = phi i32 [ %t2, %then ], [ %e2, %else ]
  %n3 = phi i32 [ %t3, %then ], [ %e3, %else ]
  %n4 = phi i32 [ %t4, %then ], [ %e4, %else ]
  %n5 = phi i32 [ %t5, %then ], [ %e5, %else ]
  %n6 = phi i32 [ %t6, %then ], [ %e6, %else ]
  %n7 = phi i32 [ %t7, %then ], [ %e7, %else ]
  %n8 = phi i32 [ %t8, %then ], [ %e8, %else ]
  %n9 = phi i32 [ %t9, %then ], [ %e9, %else ]
  %n10 = phi i32 [ %t10, %then ], [ %e10, %else ]
  %n11 = phi i32 [ %t11, %then ], [ %e11, %else ]
  %n12 = phi i32 [ %t12, %then ], [ %e12, %else ]
  %n13 = phi i32 [ %t13, %then ], [ %e13, %else ]
  %n14 = phi i32 [ %t14, %then ], [ %e14, %else ]
  %n15 = phi i32 [ %t15, %then ], [ %e15, %else ]
  %n16 = phi i32 [ %t16, %then ], [ %e16, %else ]
  %n17 = phi i32 [ %t17, %then ], [ %e17, %else ]
  %n18 = phi i32 [ %t18, %then ], [ %e18, %else ]
  %n19 = phi i32 [ %t19, %then ], [ %e19, %else ]
  %n20 = phi i32 [ %t20, %then ], [ %e20, %else ]
  %i.next = add i32 %i, 1
  %cond = icmp slt i32 %i.next, 12
  br i1 %cond, label %loop, label %exit

exit:
  %s2 = add i32 %n1, %n2
  %s3 = add i32 %s2, %n3
  %s4 = add i32 %s3, %n4
  %s5 = add i32 %s4, %n5
  %s6 = add i32 %s5, %n6
  %s7 = add i32 %s6, %n7
  %s8 = add i32 %s7, %n8
  %s9 = add i32 %s8, %n9
  %s10 = add i32 %s9, %n10
  %s11 = add i32 %s10, %n11
  %s12 = add i32 %s11, %n12
  %s13 = add i32 %s12, %n13
  %s14 = add i32 %s13, %n14
  %s15 = add i32 %s14, %n15
  %s16 = add i32 %s15, %n16
  %s17 = add i32 %s16, %n17
  %s18 = add i32 %s17, %n18
  %s19 = add i32 %s18, %n19
  %s20 = add i32 %s19, %n20
  ret i32 %s20
}
