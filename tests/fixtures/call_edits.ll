declare i32 @old(i32, i32)
declare i32 @unary(i32)
declare i32 @wide(i64, i32)
declare i32 @personality(...)

define i32 @ordinary(i32 %x) {
entry:
  %r = call i32 @old(i32 %x, i32 %x) ["deopt"(i32 %x)], !custom !{i32 %x}
  %sum = add i32 %r, %x
  ret i32 %sum
  uselistorder i32 %x, {3, 2, 1, 0}
}

define i32 @invoker(i32 %x, i64 %y) personality ptr @personality {
entry:
  %r = invoke i32 @unary(i32 %x) ["deopt"(i32 %x)] to label %normal unwind label %unwind, !custom !{i32 %x}
normal:
  %p = phi i32 [%r, %entry]
  ret i32 %p
unwind:
  %lp = landingpad {ptr, i32} cleanup
  resume {ptr, i32} %lp
}
