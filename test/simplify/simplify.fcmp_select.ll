; Threading a floating comparison over a select whose condition compares
; the same operands swaps the condition's predicate as a floating one, as
; LLVM's simplifyCmpSelCase does: @swapped is its condition, @kept stays.
define i1 @swapped(double %a, double %b) {
  %c = fcmp ogt double %b, %a
  %s = select i1 %c, double %a, double %b
  %r = fcmp olt double %s, %b
  ret i1 %r
}

define i1 @kept(double %a, double %b) {
  %c = fcmp olt double %a, %b
  %s = select i1 %c, double %a, double %b
  %r = fcmp oge double %s, %b
  ret i1 %r
}
