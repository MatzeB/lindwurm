define void @f(ptr %p, i32 %i, i1 %c) {
entry:
  br label %loop
loop:
  %a = getelementptr inbounds i64, ptr %p, i32 %i
  store i64 1, ptr %a
  br i1 %c, label %exit, label %loop
exit:
  ret void
}
