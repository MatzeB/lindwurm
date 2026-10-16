declare i32 @callee(i32)
define i32 @gaps(i32 %a) {
  %5 = add i32 %a, 1
  br label %9
9:
  %20 = mul i32 %5, %5
  ret i32 %20
}
define i32 @implicit(ptr %p) {
  call i32 @callee(i32 1)
  load i32, ptr %p
  %3 = add i32 %1, %2
  ret i32 %3
}
define i32 @unnamed_arguments(i32, i32) {
  %3 = add i32 %0, %1
  ret i32 %3
}
