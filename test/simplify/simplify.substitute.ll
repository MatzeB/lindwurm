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

; At x = -2 the flagged sum is poison. Replacing the select with that
; sum would turn a defined result into poison.
define i8 @keep_guard(i8 %x) {
  %eq = icmp eq i8 %x, -2
  %sum = add nuw nsw i8 %x, 4
  %r = select i1 %eq, i8 2, i8 %sum
  ret i8 %r
}

; In the other arm a poison result may be refined.
define i8 @refine(i8 %x) {
  %eq = icmp eq i8 %x, -2
  %sum = add nuw nsw i8 %x, 4
  %r = select i1 %eq, i8 %sum, i8 2
  ret i8 %r
}
