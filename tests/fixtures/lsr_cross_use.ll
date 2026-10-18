declare void @consume(i64)

define i64 @offsets(i64 %start, i64 %limit, ptr %base, i1 %again) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  %a = add i64 %i, -17
  %b = add i64 %i, 9
  %c = add i64 %i, 3
  %d = add i64 %i, 18
  call void @consume(i64 %a)
  call void @consume(i64 %b)
  call void @consume(i64 %c)
  call void @consume(i64 %d)
  %scaled = mul i64 %i, 4
  %p = getelementptr i8, ptr %base, i64 %scaled
  %p_plus = getelementptr i8, ptr %p, i64 68
  %p_minus = getelementptr i8, ptr %p, i64 -36
  %load_plus = load i8, ptr %p_plus
  %load_minus = load i8, ptr %p_minus
  %outside = add i64 %i, 101
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %limit
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %outside
}

define void @extremes(i64 %start, i1 %again) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  %a = add i64 %i, -9223372036854775808
  %b = add i64 %i, 9223372036854775807
  %c = add i64 %i, -1
  call void @consume(i64 %a)
  call void @consume(i64 %b)
  call void @consume(i64 %c)
  %next = add i64 %i, 1
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
