; Fixed incoming registers need preservation when shifts, division, or argument
; permutations reuse them. A later call can still force a preserved value out.

declare i64 @mix(i64, i64, i64)
declare double @mix_fp(double, double, double)

define i64 @preserve_rcx(i64 %x, i64 %amount, i64 %unused, i64 %keep) {
  %shifted = shl i64 %x, %amount
  %sum = add i64 %shifted, %keep
  ret i64 %sum
}

define i64 @preserve_rdx(i64 %x, i64 %divisor, i64 %keep) {
  %quotient = udiv i64 %x, %divisor
  %sum = add i64 %quotient, %keep
  ret i64 %sum
}

define i64 @permute(i64 %a, i64 %b) {
  %result = call i64 @mix(i64 %b, i64 %a, i64 %a)
  ret i64 %result
}

define double @permute_fp(double %a, double %b) {
  %result = call double @mix_fp(double %b, double %a, double %a)
  ret double %result
}

define i64 @preserve_then_spill(i64 %x, i64 %amount, i64 %unused, i64 %keep) {
  %shifted = shl i64 %x, %amount
  %result = call i64 @mix(i64 %shifted, i64 2, i64 3)
  %sum = add i64 %result, %keep
  ret i64 %sum
}
