define void @f(i1 %c, i1 %other) {
entry:
  br i1 %other, label %pre, label %exit
pre:
  %x = add i32 1, 2
  br label %body
body:
  %v = add i32 3, 4
  br i1 %c, label %body, label %exit
exit:
  ret void
}
