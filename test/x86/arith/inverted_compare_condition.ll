target triple = "x86_64-unknown-linux-gnu"

define i32 @ordered_le(double %a, double %b, i32 %value) {
  %cmp = fcmp ugt double %a, %b
  %negated = xor i1 %cmp, true
  br i1 %negated, label %below, label %above
below:
  %l = add i32 %value, 3
  ret i32 %l
above:
  %r = xor i32 %value, 9
  ret i32 %r
}

define i32 @unordered_ne(double %a, double %b, i32 %value) {
  %cmp = fcmp oeq double %a, %b
  %negated = xor i1 true, %cmp
  %l = add i32 %value, 3
  %r = xor i32 %value, 9
  %result = select i1 %negated, i32 %l, i32 %r
  ret i32 %result
}

define i32 @shared_negation(i64 %a, i64 %b, ptr %out, i32 %value) {
  %cmp = icmp ult i64 %a, %b
  %negated = xor i1 %cmp, true
  store i1 %negated, ptr %out, align 1
  br i1 %negated, label %at_least, label %below
at_least:
  %l = add i32 %value, 3
  ret i32 %l
below:
  %r = xor i32 %value, 9
  ret i32 %r
}
