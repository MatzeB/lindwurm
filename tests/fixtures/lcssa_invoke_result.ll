declare i32 @produce()
declare i32 @personality(...)
define i32 @f() personality ptr @personality {
entry:
  br label %loop
loop:
  %value = invoke i32 @produce() to label %exit unwind label %retry
retry:
  %exception = landingpad {ptr, i32} cleanup
  br label %loop
exit:
  ret i32 %value
}
