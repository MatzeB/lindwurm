define void @insert_i8(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <16 x i8>, ptr %a, align 1
  %s = load i8, ptr %b, align 1
  %r = insertelement <16 x i8> %v, i8 %s, i32 5
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @insert_i16(ptr %a, ptr %b, ptr %out) #0 {
  %v = load <8 x i16>, ptr %a, align 1
  %s = load i16, ptr %b, align 1
  %r = insertelement <8 x i16> %v, i16 %s, i32 3
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @insert_i32(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <4 x i32>, ptr %a, align 1
  %s = load i32, ptr %b, align 1
  %r = insertelement <4 x i32> %v, i32 %s, i32 2
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @insert_i64lo(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <2 x i64>, ptr %a, align 1
  %s = load i64, ptr %b, align 1
  %r = insertelement <2 x i64> %v, i64 %s, i32 0
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @insert_i64hi(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <2 x i64>, ptr %a, align 1
  %s = load i64, ptr %b, align 1
  %r = insertelement <2 x i64> %v, i64 %s, i32 1
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @insert_f32(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <4 x float>, ptr %a, align 1
  %s = load float, ptr %b, align 1
  %r = insertelement <4 x float> %v, float %s, i32 2
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @insert_f64lo(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <2 x double>, ptr %a, align 1
  %s = load double, ptr %b, align 1
  %r = insertelement <2 x double> %v, double %s, i32 0
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @insert_f64hi(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <2 x double>, ptr %a, align 1
  %s = load double, ptr %b, align 1
  %r = insertelement <2 x double> %v, double %s, i32 1
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @insert_sse2_f64hi(ptr %a, ptr %b, ptr %out) #0 {
  %v = load <2 x double>, ptr %a, align 1
  %s = load double, ptr %b, align 1
  %r = insertelement <2 x double> %v, double %s, i32 1
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @insert_undef32(ptr %a, ptr %b, ptr %out) #1 {
  %s = load i32, ptr %b, align 1
  %r = insertelement <4 x i32> poison, i32 %s, i32 0
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @insert_undef32hi(ptr %a, ptr %b, ptr %out) #1 {
  %s = load i32, ptr %b, align 1
  %r = insertelement <4 x i32> poison, i32 %s, i32 2
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @insert_undef64hi(ptr %a, ptr %b, ptr %out) #1 {
  %s = load i64, ptr %b, align 1
  %r = insertelement <2 x i64> poison, i64 %s, i32 1
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @insert_undef8(ptr %a, ptr %b, ptr %out) #1 {
  %s = load i8, ptr %b, align 1
  %r = insertelement <16 x i8> poison, i8 %s, i32 0
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @insert_undef16(ptr %a, ptr %b, ptr %out) #1 {
  %s = load i16, ptr %b, align 1
  %r = insertelement <8 x i16> poison, i16 %s, i32 0
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @insert_volatile(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <4 x i32>, ptr %a, align 1
  %s = load volatile i32, ptr %b, align 1
  %r = insertelement <4 x i32> %v, i32 %s, i32 1
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @insert_barrier(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <4 x i32>, ptr %a, align 1
  %s = load i32, ptr %b, align 1
  store i32 99, ptr %b, align 1
  %r = insertelement <4 x i32> %v, i32 %s, i32 1
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @insert_shared(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <4 x i32>, ptr %a, align 1
  %s = load i32, ptr %b, align 1
  %r = insertelement <4 x i32> %v, i32 %s, i32 0
  %r2 = insertelement <4 x i32> %r, i32 %s, i32 3
  store <4 x i32> %r2, ptr %out, align 1
  ret void
}

attributes #0 = { "target-features"="+sse2,-sse4.1,-avx,-avx2" }

attributes #1 = { "target-features"="+avx2" }

define void @insert_i32wide(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <8 x i32>, ptr %a, align 1
  %s = load i32, ptr %b, align 1
  %r = insertelement <8 x i32> %v, i32 %s, i32 6
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @insert_f64wide(ptr %a, ptr %b, ptr %out) #1 {
  %v = load <4 x double>, ptr %a, align 1
  %s = load double, ptr %b, align 1
  %r = insertelement <4 x double> %v, double %s, i32 3
  store <4 x double> %r, ptr %out, align 1
  ret void
}
