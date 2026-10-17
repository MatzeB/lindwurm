define i32 @f(i32 %x, double %y, { i32, i32 } %pair) {
entry:
  %a = add i32 %x, 1
  %f = fneg double %y
  %c = fptosi double %f to i32
  %v = extractvalue { i32, i32 } %pair, 1
  %inserted = insertvalue { i32, i32 } %pair, i32 %a, 0
  %r = xor i32 %a, %v
  ret i32 %r
}
