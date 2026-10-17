; Provisional scope-test graph: ordinary LLVM MDNodes cannot contain SSA locals.
define i32 @f(i32 %x) {
entry:
  %a = add i32 %x, 1, !custom !{i32 %x}
  ret i32 %a
}
define i32 @g(i32 %y) {
entry:
  %b = sub i32 %y, 1, !custom !{i32 %y}
  ret i32 %b
}
