target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
define void @shared_sse2_32(i32 %abits, i32 %bbits, i32 %tbits, i32 %fbits, ptr %out, ptr %flag) "target-features"="+sse2,-sse4.1,-avx" {
 %a = bitcast i32 %abits to float
 %b = bitcast i32 %bbits to float
 %t = bitcast i32 %tbits to float
 %f = bitcast i32 %fbits to float
 %c = fcmp olt float %a, %b
 %r = select i1 %c, float %t, float %f
 %s = select i1 %c, float %f, float %t
 %min = select i1 %c, float %a, float %b
 store float %r, ptr %out
 %p1 = getelementptr float, ptr %out, i64 1
 store float %s, ptr %p1
 %p2 = getelementptr float, ptr %out, i64 2
 store float %min, ptr %p2
 %bool = zext i1 %c to i32
 store i32 %bool, ptr %flag
 ret void
}
define void @shared_sse2_64(i64 %abits, i64 %bbits, i64 %tbits, i64 %fbits, ptr %out, ptr %flag) "target-features"="+sse2,-sse4.1,-avx" {
 %a = bitcast i64 %abits to double
 %b = bitcast i64 %bbits to double
 %t = bitcast i64 %tbits to double
 %f = bitcast i64 %fbits to double
 %c = fcmp olt double %a, %b
 %r = select i1 %c, double %t, double %f
 %s = select i1 %c, double %f, double %t
 %min = select i1 %c, double %a, double %b
 store double %r, ptr %out
 %p1 = getelementptr double, ptr %out, i64 1
 store double %s, ptr %p1
 %p2 = getelementptr double, ptr %out, i64 2
 store double %min, ptr %p2
 %bool = zext i1 %c to i32
 store i32 %bool, ptr %flag
 ret void
}
define void @shared_sse41_32(i32 %abits, i32 %bbits, i32 %tbits, i32 %fbits, ptr %out, ptr %flag) "target-features"="+sse4.1,-avx" {
 %a = bitcast i32 %abits to float
 %b = bitcast i32 %bbits to float
 %t = bitcast i32 %tbits to float
 %f = bitcast i32 %fbits to float
 %c = fcmp olt float %a, %b
 %r = select i1 %c, float %t, float %f
 %s = select i1 %c, float %f, float %t
 %min = select i1 %c, float %a, float %b
 store float %r, ptr %out
 %p1 = getelementptr float, ptr %out, i64 1
 store float %s, ptr %p1
 %p2 = getelementptr float, ptr %out, i64 2
 store float %min, ptr %p2
 %bool = zext i1 %c to i32
 store i32 %bool, ptr %flag
 ret void
}
define void @shared_sse41_64(i64 %abits, i64 %bbits, i64 %tbits, i64 %fbits, ptr %out, ptr %flag) "target-features"="+sse4.1,-avx" {
 %a = bitcast i64 %abits to double
 %b = bitcast i64 %bbits to double
 %t = bitcast i64 %tbits to double
 %f = bitcast i64 %fbits to double
 %c = fcmp olt double %a, %b
 %r = select i1 %c, double %t, double %f
 %s = select i1 %c, double %f, double %t
 %min = select i1 %c, double %a, double %b
 store double %r, ptr %out
 %p1 = getelementptr double, ptr %out, i64 1
 store double %s, ptr %p1
 %p2 = getelementptr double, ptr %out, i64 2
 store double %min, ptr %p2
 %bool = zext i1 %c to i32
 store i32 %bool, ptr %flag
 ret void
}
define void @shared_avx_32(i32 %abits, i32 %bbits, i32 %tbits, i32 %fbits, ptr %out, ptr %flag) "target-features"="+avx" {
 %a = bitcast i32 %abits to float
 %b = bitcast i32 %bbits to float
 %t = bitcast i32 %tbits to float
 %f = bitcast i32 %fbits to float
 %c = fcmp olt float %a, %b
 %r = select i1 %c, float %t, float %f
 %s = select i1 %c, float %f, float %t
 %min = select i1 %c, float %a, float %b
 store float %r, ptr %out
 %p1 = getelementptr float, ptr %out, i64 1
 store float %s, ptr %p1
 %p2 = getelementptr float, ptr %out, i64 2
 store float %min, ptr %p2
 %bool = zext i1 %c to i32
 store i32 %bool, ptr %flag
 ret void
}
define void @shared_avx_64(i64 %abits, i64 %bbits, i64 %tbits, i64 %fbits, ptr %out, ptr %flag) "target-features"="+avx" {
 %a = bitcast i64 %abits to double
 %b = bitcast i64 %bbits to double
 %t = bitcast i64 %tbits to double
 %f = bitcast i64 %fbits to double
 %c = fcmp olt double %a, %b
 %r = select i1 %c, double %t, double %f
 %s = select i1 %c, double %f, double %t
 %min = select i1 %c, double %a, double %b
 store double %r, ptr %out
 %p1 = getelementptr double, ptr %out, i64 1
 store double %s, ptr %p1
 %p2 = getelementptr double, ptr %out, i64 2
 store double %min, ptr %p2
 %bool = zext i1 %c to i32
 store i32 %bool, ptr %flag
 ret void
}
