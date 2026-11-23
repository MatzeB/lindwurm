define void @f(ptr %p, ptr %q, ptr %r) {
  store <2 x double> splat (double f0xC7EFFFFFE091FF3D), ptr %p, align 8
  store <4 x float> <float f0x3F800000, float 2.000000e+00, float 0x3FF8000000000000, float f0xBF800000>, ptr %q, align 4
  store <2 x double> <double 1.500000e+00, double f0x4000000000000000>, ptr %r, align 8
  ret void
}
