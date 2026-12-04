target triple = "x86_64-unknown-linux-gnu"

define i128 @divide_const(i128 %x) {
  %quotient = udiv i128 %x, 10000
  ret i128 %quotient
}
