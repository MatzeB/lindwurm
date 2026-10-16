declare i32 @callee()
define i32 @invoke_result() {
entry:
  %result = invoke i32 @callee()
          to label %normal unwind label %exception
normal:
  ret i32 %result
exception:
  ret i32 0
}
define i32 @callbr_result() {
entry:
  %result = callbr i32 asm "", "=r,!i"()
          to label %normal [label %indirect]
normal:
  ret i32 %result
indirect:
  ret i32 0
}
