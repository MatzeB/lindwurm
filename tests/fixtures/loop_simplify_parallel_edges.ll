define i32 @f(i1 %condition) {
entry:
  br i1 %condition, label %header, label %header
header:
  %i = phi i32 [0, %entry], [0, %entry], [%next, %latch], [%next, %latch]
  %next = add i32 %i, 1
  br i1 %condition, label %latch, label %exit
latch:
  br i1 %condition, label %header, label %header
exit:
  ret i32 %next
}
