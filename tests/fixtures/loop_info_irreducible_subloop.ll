define void @f(i1 %condition) {
entry:
  br i1 %condition, label %a, label %b
a:
  br i1 %condition, label %a, label %b
b:
  br i1 %condition, label %a, label %exit
exit:
  ret void
}
