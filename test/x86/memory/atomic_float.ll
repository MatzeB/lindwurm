target triple = "x86_64-unknown-linux-gnu"

define double @read_double(ptr %p) {
  %v = load atomic double, ptr %p acquire, align 8
  ret double %v
}

define void @write_double(ptr %p, double %v) {
  store atomic double %v, ptr %p seq_cst, align 8
  ret void
}

define float @read_float(ptr %p) {
  %v = load atomic volatile float, ptr %p monotonic, align 4
  ret float %v
}

define void @write_float(ptr %p, float %v) {
  store atomic float %v, ptr %p release, align 4
  ret void
}
