declare i1 @choose(i64 noundef)
define i64 @f(i64 %step) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %loop]
  %test = call i1 @choose(i64 noundef %iv)
  %next = add i64 %iv, %step
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}
