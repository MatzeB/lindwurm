declare noundef ptr @callee(ptr noundef)
declare i32 @personality(...)
define ptr @invoke_call(ptr %p) personality ptr @personality {
entry:
  %r = invoke noundef ptr @callee(ptr noundef %p) to label %normal unwind label %exception
normal:
  ret ptr %r
exception:
  %lp = landingpad {ptr, i32} cleanup
  resume {ptr, i32} %lp
}
define void @callbr_asm(ptr %p) {
entry:
  callbr void asm sideeffect "", "r,!i"(ptr noundef %p) to label %normal [label %other]
normal:
  ret void
other:
  ret void
}
