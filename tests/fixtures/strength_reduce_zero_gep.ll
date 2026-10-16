define void @f(ptr %p, i1 %c) {
entry:
  br label %loop
loop:
  %a = getelementptr i8, ptr %p, i64 0
  %b = getelementptr [4 x i32], ptr %a, i64 0, i64 0
  store i32 1, ptr %b
  br i1 %c, label %exit, label %loop
exit:
  ret void
}
