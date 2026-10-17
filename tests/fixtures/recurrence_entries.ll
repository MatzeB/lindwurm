define i32 @multiple(i1 %choose, i32 %stride) {
entry:
  br i1 %choose, label %left, label %right
left:
  br label %loop
right:
  br label %loop
loop:
  %iv = phi i32 [7, %left], [7, %right], [%next, %loop]
  %next = add i32 %iv, %stride
  br i1 %choose, label %loop, label %exit
exit:
  ret i32 %next
}

define i32 @conflicting(i1 %choose) {
entry:
  br i1 %choose, label %left, label %right
left:
  br label %loop
right:
  br label %loop
loop:
  %iv = phi i32 [0, %left], [1, %right], [%next, %loop]
  %next = add i32 %iv, 1
  br i1 %choose, label %loop, label %exit
exit:
  ret i32 %next
}

define i32 @constant(i1 %choose) {
entry:
  br label %loop
loop:
  %iv = phi i32 [7, %entry], [%next, %loop]
  %next = add i32 %iv, 0
  br i1 %choose, label %loop, label %exit
exit:
  ret i32 %next
}
