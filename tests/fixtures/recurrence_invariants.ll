define i64 @f(i8 %seed, i64 %limit, ptr %base) {
entry:
  %signed = sext i8 %seed to i64
  %unsigned = zext i8 %seed to i64
  %step = or disjoint i64 %unsigned, 256
  br label %loop
loop:
  %iv = phi i64 [ %signed, %entry ], [ %next, %loop ]
  %shift = shl i64 %iv, 2
  %next = add i64 %iv, %step
  %address = getelementptr i8, ptr %base, i64 %shift
  %loaded = load i64, ptr %address
  %unsupported = udiv i64 %iv, 3
  %stop = icmp eq i64 %next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %loaded
}
