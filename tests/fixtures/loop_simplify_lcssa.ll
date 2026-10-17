define i32 @f(i1 %condition) {
entry:
  br i1 %condition, label %outside_a, label %outside_b
outside_a:
  br label %header
outside_b:
  br label %header
header:
  %i = phi i32 [0, %outside_a], [1, %outside_b], [%next, %left], [%other, %right]
  %next = add i32 %i, 1
  %other = add i32 %i, 2
  br i1 %condition, label %left, label %right
left:
  br i1 %condition, label %header, label %exit
right:
  br i1 %condition, label %header, label %exit
exit:
  ret i32 %next
}
