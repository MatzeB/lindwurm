define i64 @count(i64 %seed, i1 %cond) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %seed, %entry ], [ %next, %loop ]
  %next = add i64 %i, %seed
  br i1 %cond, label %loop, label %exit
exit:
  ret i64 %next
}
