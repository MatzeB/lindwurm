define <2 x i64> @split_splat(double %a, double %b) #0 {
  %v0 = insertelement <2 x double> poison, double %a, i64 0
  %v1 = insertelement <2 x double> %v0, double %b, i64 1
  %s = fadd <2 x double> %v1, splat (double 0xC1E0000000000000)
  %i = fptosi <2 x double> %s to <2 x i64>
  %r = add nsw <2 x i64> %i, splat (i64 2147483648)
  ret <2 x i64> %r
}

define <4 x float> @bits(<4 x float> %x) #0 {
  %r = fmul <4 x float> %x, <float f0x3F800000, float 2.000000e+00, float 0x3FF8000000000000, float f0xBF800000>
  ret <4 x float> %r
}

attributes #0 = { "target-cpu"="raptorlake" "target-features"="+avx,+avx2,+sse4.2" }
