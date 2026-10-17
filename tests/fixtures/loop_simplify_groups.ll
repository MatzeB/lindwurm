define i32 @f(i32 %path, i1 %condition) {
entry:
  switch i32 %path, label %outside_a [i32 0, label %outside_b i32 1, label %skip]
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
skip:
  br label %exit
exit:
  %result = phi i32 [%next, %left], [%other, %right], [99, %skip]
  ret i32 %result
}
