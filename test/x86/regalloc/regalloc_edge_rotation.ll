define void @clobber() {
  ret void
}

define i64 @rotate(ptr %input, i64 %n) {
entry:
  %p0 = getelementptr i64, ptr %input, i64 0
  %s0 = load i64, ptr %p0
  %p1 = getelementptr i64, ptr %input, i64 1
  %s1 = load i64, ptr %p1
  %p2 = getelementptr i64, ptr %input, i64 2
  %s2 = load i64, ptr %p2
  %p3 = getelementptr i64, ptr %input, i64 3
  %s3 = load i64, ptr %p3
  %p4 = getelementptr i64, ptr %input, i64 4
  %s4 = load i64, ptr %p4
  %p5 = getelementptr i64, ptr %input, i64 5
  %s5 = load i64, ptr %p5
  %p6 = getelementptr i64, ptr %input, i64 6
  %s6 = load i64, ptr %p6
  %p7 = getelementptr i64, ptr %input, i64 7
  %s7 = load i64, ptr %p7
  %p8 = getelementptr i64, ptr %input, i64 8
  %s8 = load i64, ptr %p8
  %p9 = getelementptr i64, ptr %input, i64 9
  %s9 = load i64, ptr %p9
  %p10 = getelementptr i64, ptr %input, i64 10
  %s10 = load i64, ptr %p10
  %p11 = getelementptr i64, ptr %input, i64 11
  %s11 = load i64, ptr %p11
  %p12 = getelementptr i64, ptr %input, i64 12
  %s12 = load i64, ptr %p12
  %p13 = getelementptr i64, ptr %input, i64 13
  %s13 = load i64, ptr %p13
  %p14 = getelementptr i64, ptr %input, i64 14
  %s14 = load i64, ptr %p14
  %p15 = getelementptr i64, ptr %input, i64 15
  %s15 = load i64, ptr %p15
  %p16 = getelementptr i64, ptr %input, i64 16
  %s16 = load i64, ptr %p16
  %p17 = getelementptr i64, ptr %input, i64 17
  %s17 = load i64, ptr %p17
  %p18 = getelementptr i64, ptr %input, i64 18
  %s18 = load i64, ptr %p18
  %p19 = getelementptr i64, ptr %input, i64 19
  %s19 = load i64, ptr %p19
  br label %loop
loop:
  %a0 = phi i64 [ %s0, %entry ], [ %new, %loop ]
  %a1 = phi i64 [ %s1, %entry ], [ %a0, %loop ]
  %a2 = phi i64 [ %s2, %entry ], [ %a1, %loop ]
  %a3 = phi i64 [ %s3, %entry ], [ %a2, %loop ]
  %a4 = phi i64 [ %s4, %entry ], [ %a3, %loop ]
  %a5 = phi i64 [ %s5, %entry ], [ %a4, %loop ]
  %a6 = phi i64 [ %s6, %entry ], [ %a5, %loop ]
  %a7 = phi i64 [ %s7, %entry ], [ %a6, %loop ]
  %a8 = phi i64 [ %s8, %entry ], [ %a7, %loop ]
  %a9 = phi i64 [ %s9, %entry ], [ %a8, %loop ]
  %a10 = phi i64 [ %s10, %entry ], [ %a9, %loop ]
  %a11 = phi i64 [ %s11, %entry ], [ %a10, %loop ]
  %a12 = phi i64 [ %s12, %entry ], [ %a11, %loop ]
  %a13 = phi i64 [ %s13, %entry ], [ %a12, %loop ]
  %a14 = phi i64 [ %s14, %entry ], [ %a13, %loop ]
  %a15 = phi i64 [ %s15, %entry ], [ %a14, %loop ]
  %a16 = phi i64 [ %s16, %entry ], [ %a15, %loop ]
  %a17 = phi i64 [ %s17, %entry ], [ %a16, %loop ]
  %a18 = phi i64 [ %s18, %entry ], [ %a17, %loop ]
  %a19 = phi i64 [ %s19, %entry ], [ %a18, %loop ]
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  call void @clobber()
  %new = add i64 %a0, %i
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  %v0 = mul i64 %a0, 1
  %sum0 = add i64 %v0, 0
  %v1 = mul i64 %a1, 3
  %sum1 = add i64 %v1, %sum0
  %v2 = mul i64 %a2, 5
  %sum2 = add i64 %v2, %sum1
  %v3 = mul i64 %a3, 7
  %sum3 = add i64 %v3, %sum2
  %v4 = mul i64 %a4, 9
  %sum4 = add i64 %v4, %sum3
  %v5 = mul i64 %a5, 11
  %sum5 = add i64 %v5, %sum4
  %v6 = mul i64 %a6, 13
  %sum6 = add i64 %v6, %sum5
  %v7 = mul i64 %a7, 15
  %sum7 = add i64 %v7, %sum6
  %v8 = mul i64 %a8, 17
  %sum8 = add i64 %v8, %sum7
  %v9 = mul i64 %a9, 19
  %sum9 = add i64 %v9, %sum8
  %v10 = mul i64 %a10, 21
  %sum10 = add i64 %v10, %sum9
  %v11 = mul i64 %a11, 23
  %sum11 = add i64 %v11, %sum10
  %v12 = mul i64 %a12, 25
  %sum12 = add i64 %v12, %sum11
  %v13 = mul i64 %a13, 27
  %sum13 = add i64 %v13, %sum12
  %v14 = mul i64 %a14, 29
  %sum14 = add i64 %v14, %sum13
  %v15 = mul i64 %a15, 31
  %sum15 = add i64 %v15, %sum14
  %v16 = mul i64 %a16, 33
  %sum16 = add i64 %v16, %sum15
  %v17 = mul i64 %a17, 35
  %sum17 = add i64 %v17, %sum16
  %v18 = mul i64 %a18, 37
  %sum18 = add i64 %v18, %sum17
  %v19 = mul i64 %a19, 39
  %sum19 = add i64 %v19, %sum18
  ret i64 %sum19
}
