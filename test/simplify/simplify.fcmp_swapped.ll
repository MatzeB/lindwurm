; A floating comparison whose select or PHI operand is on the right is
; threaded with the operands exchanged and its predicate swapped as a
; floating one (fp_swapped): neither folds, as with LLVM.
define i1 @select_right(i1 %c, double %a, double %b) {
  %s = select i1 %c, double %a, double %b
  %r = fcmp olt double %a, %s
  ret i1 %r
}

define i1 @phi_right(i1 %c, double %a) {
entry:
  br i1 %c, label %one, label %two
one:
  br label %join
two:
  br label %join
join:
  %p = phi double [1.0, %one], [2.0, %two]
  %r = fcmp olt double %a, %p
  ret i1 %r
}
