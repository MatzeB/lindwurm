define i64 @f(i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ 0, %entry ], [ %next, %loop ]
  %next = add i64 %iv, 1
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
dead:
  ret i64 %iv
}
