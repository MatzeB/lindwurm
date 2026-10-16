define void @f(ptr %p, i64 %i, i1 %c) {
entry:
  br label %loop
loop:
  %a = getelementptr i32, ptr %p, i64 %i
  store i32 1, ptr %a
  br i1 %c, label %exit, label %loop
exit:
  ret void
}
