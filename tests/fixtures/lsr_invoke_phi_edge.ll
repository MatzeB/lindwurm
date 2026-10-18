define i32 @produce(i32 %x) {
entry:
  ret i32 %x
}
define i32 @personality(...) {
entry:
  ret i32 0
}
define i32 @f(i32 %x) personality ptr @personality {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%next, %join]
  %value = invoke i32 @produce(i32 %x) to label %join unwind label %unwind
join:
  %result = phi i32 [%value, %loop]
  %next = add i8 %i, 1
  %again = icmp ult i8 %next, 2
  br i1 %again, label %loop, label %exit
unwind:
  %exception = landingpad {ptr, i32} cleanup
  resume {ptr, i32} %exception
exit:
  ret i32 %result
}
