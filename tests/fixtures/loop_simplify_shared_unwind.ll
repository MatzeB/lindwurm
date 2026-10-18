declare void @callee()
declare i32 @personality(...)
define void @f(i32 %path, i1 %condition) personality ptr @personality {
entry:
  switch i32 %path, label %outside_a [i32 0, label %outside_b i32 1, label %outside_invoke]
outside_a:
  br label %loop
outside_b:
  br label %loop
outside_invoke:
  invoke void @callee() to label %exit unwind label %unwind
latch:
  br i1 %condition, label %loop, label %exit
loop:
  invoke void @callee() to label %latch unwind label %unwind
exit:
  ret void
unwind:
  %exception = landingpad {ptr, i32} cleanup
  resume {ptr, i32} %exception
}
