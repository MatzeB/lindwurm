define double @add(double nofpclass(nzero) %x) {
  %r = fadd double %x, 0.0
  ret double %r
}

define double @subtract(double nofpclass(nzero) %x) {
  %r = fsub double %x, -0.0
  ret double %r
}

define double @multiply(double nofpclass(nan inf) %x) {
  %r = fmul nsz double %x, 0.0
  ret double %r
}

define double @keep(double %x) {
  %r = fadd double %x, 0.0
  ret double %r
}
