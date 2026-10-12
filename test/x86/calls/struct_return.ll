; A struct of scalars returns member by member, as LLVM does for x86-64:
; integers and pointers in RAX, RDX and RCX, float and double in XMM0 and
; XMM1, through calls, tail calls and invokes alike.

declare { double, double } @__muldc3(double, double, double, double)
declare { ptr, ptr } @pair(ptr)
declare i32 @__gxx_personality_v0(...)

define double @complex_square(double %re, double %im) {
  %c = call { double, double } @__muldc3(double %re, double %im, double %re, double %im)
  %r = extractvalue { double, double } %c, 0
  %i = extractvalue { double, double } %c, 1
  %s = fadd double %r, %i
  ret double %s
}

define { ptr, ptr } @swap(ptr %a, ptr %b) {
  %x = insertvalue { ptr, ptr } poison, ptr %b, 0
  %y = insertvalue { ptr, ptr } %x, ptr %a, 1
  ret { ptr, ptr } %y
}

define { i64, double } @mixed(i64 %a, double %b) {
  %x = insertvalue { i64, double } undef, i64 %a, 0
  %y = insertvalue { i64, double } %x, double %b, 1
  ret { i64, double } %y
}

define { double, double } @zero() {
  ret { double, double } zeroinitializer
}

define { i32, ptr } @constant(ptr %p) {
  ret { i32, ptr } { i32 7, ptr null }
}

define { ptr, ptr } @forward(ptr %p) {
  %r = tail call { ptr, ptr } @pair(ptr %p)
  ret { ptr, ptr } %r
}

define ptr @invoke_pair(ptr %p) personality ptr @__gxx_personality_v0 {
entry:
  %r = invoke { ptr, ptr } @pair(ptr %p) to label %ok unwind label %pad
ok:
  %second = extractvalue { ptr, ptr } %r, 1
  ret ptr %second
pad:
  %lp = landingpad { ptr, i32 } cleanup
  ret ptr null
}
