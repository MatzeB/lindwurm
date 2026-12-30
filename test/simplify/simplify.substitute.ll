; Replacing x with 3 in the right arm makes the two unsigned
; comparisons false and true respectively.
define i1 @impossible(i32 %x) {
  %eq = icmp eq i32 %x, 3
  %s = add i32 %x, 4
  %lt = icmp ult i32 %s, 6
  %r = and i1 %eq, %lt
  ret i1 %r
}

define i1 @implied(i32 %x) {
  %eq = icmp eq i32 %x, 3
  %s = add i32 %x, 4
  %ge = icmp uge i32 %s, 6
  %r = and i1 %eq, %ge
  ret i1 %r
}
