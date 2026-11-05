target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
define void @cross_sse2_64_32(i64 %abits, i64 %bbits, i32 %tbits, i32 %fbits, ptr %out) "target-features"="+sse2,-sse4.1,-avx" {
  %a = bitcast i64 %abits to double
  %b = bitcast i64 %bbits to double
  %t = bitcast i32 %tbits to float
  %f = bitcast i32 %fbits to float
  %c0 = fcmp olt double %a, %b
  %v0 = select i1 %c0, float %t, float %f
  %p0 = getelementptr float, ptr %out, i64 0
  store float %v0, ptr %p0
  %c1 = fcmp uge double %a, %b
  %v1 = select i1 %c1, float %t, float %f
  %p1 = getelementptr float, ptr %out, i64 1
  store float %v1, ptr %p1
  %c2 = fcmp one double %a, %b
  %v2 = select i1 %c2, float %t, float %f
  %p2 = getelementptr float, ptr %out, i64 2
  store float %v2, ptr %p2
  ret void
}
define void @cross_sse2_32_64(i32 %abits, i32 %bbits, i64 %tbits, i64 %fbits, ptr %out) "target-features"="+sse2,-sse4.1,-avx" {
  %a = bitcast i32 %abits to float
  %b = bitcast i32 %bbits to float
  %t = bitcast i64 %tbits to double
  %f = bitcast i64 %fbits to double
  %c0 = fcmp olt float %a, %b
  %v0 = select i1 %c0, double %t, double %f
  %p0 = getelementptr double, ptr %out, i64 0
  store double %v0, ptr %p0
  %c1 = fcmp uge float %a, %b
  %v1 = select i1 %c1, double %t, double %f
  %p1 = getelementptr double, ptr %out, i64 1
  store double %v1, ptr %p1
  %c2 = fcmp one float %a, %b
  %v2 = select i1 %c2, double %t, double %f
  %p2 = getelementptr double, ptr %out, i64 2
  store double %v2, ptr %p2
  ret void
}
define void @cross_sse41_64_32(i64 %abits, i64 %bbits, i32 %tbits, i32 %fbits, ptr %out) "target-features"="+sse4.1,-avx" {
  %a = bitcast i64 %abits to double
  %b = bitcast i64 %bbits to double
  %t = bitcast i32 %tbits to float
  %f = bitcast i32 %fbits to float
  %c0 = fcmp olt double %a, %b
  %v0 = select i1 %c0, float %t, float %f
  %p0 = getelementptr float, ptr %out, i64 0
  store float %v0, ptr %p0
  %c1 = fcmp uge double %a, %b
  %v1 = select i1 %c1, float %t, float %f
  %p1 = getelementptr float, ptr %out, i64 1
  store float %v1, ptr %p1
  %c2 = fcmp one double %a, %b
  %v2 = select i1 %c2, float %t, float %f
  %p2 = getelementptr float, ptr %out, i64 2
  store float %v2, ptr %p2
  ret void
}
define void @cross_sse41_32_64(i32 %abits, i32 %bbits, i64 %tbits, i64 %fbits, ptr %out) "target-features"="+sse4.1,-avx" {
  %a = bitcast i32 %abits to float
  %b = bitcast i32 %bbits to float
  %t = bitcast i64 %tbits to double
  %f = bitcast i64 %fbits to double
  %c0 = fcmp olt float %a, %b
  %v0 = select i1 %c0, double %t, double %f
  %p0 = getelementptr double, ptr %out, i64 0
  store double %v0, ptr %p0
  %c1 = fcmp uge float %a, %b
  %v1 = select i1 %c1, double %t, double %f
  %p1 = getelementptr double, ptr %out, i64 1
  store double %v1, ptr %p1
  %c2 = fcmp one float %a, %b
  %v2 = select i1 %c2, double %t, double %f
  %p2 = getelementptr double, ptr %out, i64 2
  store double %v2, ptr %p2
  ret void
}
define void @cross_avx_64_32(i64 %abits, i64 %bbits, i32 %tbits, i32 %fbits, ptr %out) "target-features"="+avx" {
  %a = bitcast i64 %abits to double
  %b = bitcast i64 %bbits to double
  %t = bitcast i32 %tbits to float
  %f = bitcast i32 %fbits to float
  %c0 = fcmp olt double %a, %b
  %v0 = select i1 %c0, float %t, float %f
  %p0 = getelementptr float, ptr %out, i64 0
  store float %v0, ptr %p0
  %c1 = fcmp uge double %a, %b
  %v1 = select i1 %c1, float %t, float %f
  %p1 = getelementptr float, ptr %out, i64 1
  store float %v1, ptr %p1
  %c2 = fcmp one double %a, %b
  %v2 = select i1 %c2, float %t, float %f
  %p2 = getelementptr float, ptr %out, i64 2
  store float %v2, ptr %p2
  ret void
}
define void @cross_avx_32_64(i32 %abits, i32 %bbits, i64 %tbits, i64 %fbits, ptr %out) "target-features"="+avx" {
  %a = bitcast i32 %abits to float
  %b = bitcast i32 %bbits to float
  %t = bitcast i64 %tbits to double
  %f = bitcast i64 %fbits to double
  %c0 = fcmp olt float %a, %b
  %v0 = select i1 %c0, double %t, double %f
  %p0 = getelementptr double, ptr %out, i64 0
  store double %v0, ptr %p0
  %c1 = fcmp uge float %a, %b
  %v1 = select i1 %c1, double %t, double %f
  %p1 = getelementptr double, ptr %out, i64 1
  store double %v1, ptr %p1
  %c2 = fcmp one float %a, %b
  %v2 = select i1 %c2, double %t, double %f
  %p2 = getelementptr double, ptr %out, i64 2
  store double %v2, ptr %p2
  ret void
}
