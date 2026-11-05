target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
declare i32 @puts(ptr)
@failures = global i32 0
@out = global [3 x i64] zeroinitializer
@values32 = constant [8 x i32] [i32 0, i32 2147483648, i32 1065353216, i32 3212836864, i32 2139095040, i32 4286578688, i32 2143363909, i32 2139095041]
@values64 = constant [8 x i64] [i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13830554455654793216, i64 9218868437227405312, i64 18442240474082181120, i64 9221140253039434428, i64 9218868437227405313]
declare void @cross_sse2_64_32(i64, i64, i32, i32, ptr)
@name_cross_sse2_64_32 = private constant [17 x i8] c"cross_sse2_64_32\00"
declare void @cross_sse2_32_64(i32, i32, i64, i64, ptr)
@name_cross_sse2_32_64 = private constant [17 x i8] c"cross_sse2_32_64\00"
declare void @cross_sse41_64_32(i64, i64, i32, i32, ptr)
@name_cross_sse41_64_32 = private constant [18 x i8] c"cross_sse41_64_32\00"
declare void @cross_sse41_32_64(i32, i32, i64, i64, ptr)
@name_cross_sse41_32_64 = private constant [18 x i8] c"cross_sse41_32_64\00"
declare void @cross_avx_64_32(i64, i64, i32, i32, ptr)
@name_cross_avx_64_32 = private constant [16 x i8] c"cross_avx_64_32\00"
declare void @cross_avx_32_64(i32, i32, i64, i64, ptr)
@name_cross_avx_32_64 = private constant [16 x i8] c"cross_avx_32_64\00"
define void @test_64_32() {
entry:
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %loop]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %sum = add i64 %i, %j
  %ti = urem i64 %sum, 8
  %fi0 = add i64 %sum, 3
  %fi = urem i64 %fi0, 8
  %ap = getelementptr i64, ptr @values64, i64 %i
  %bp = getelementptr i64, ptr @values64, i64 %j
  %tp = getelementptr i32, ptr @values32, i64 %ti
  %fp = getelementptr i32, ptr @values32, i64 %fi
  %a = load i64, ptr %ap
  %b = load i64, ptr %bp
  %t = load i32, ptr %tp
  %f = load i32, ptr %fp
  %af = bitcast i64 %a to double
  %bf = bitcast i64 %b to double
  %c0 = fcmp olt double %af, %bf
  %want0 = select i1 %c0, i32 %t, i32 %f
  %c1 = fcmp uge double %af, %bf
  %want1 = select i1 %c1, i32 %t, i32 %f
  %c2 = fcmp one double %af, %bf
  %want2 = select i1 %c2, i32 %t, i32 %f
  call void @cross_sse2_64_32(i64 %a, i64 %b, i32 %t, i32 %f, ptr @out)
  %sse2_p0 = getelementptr i32, ptr @out, i64 0
  %sse2_v0 = load i32, ptr %sse2_p0
  %sse2_ok0 = icmp eq i32 %sse2_v0, %want0
  call void @check(i1 %sse2_ok0, ptr @name_cross_sse2_64_32)
  %sse2_p1 = getelementptr i32, ptr @out, i64 1
  %sse2_v1 = load i32, ptr %sse2_p1
  %sse2_ok1 = icmp eq i32 %sse2_v1, %want1
  call void @check(i1 %sse2_ok1, ptr @name_cross_sse2_64_32)
  %sse2_p2 = getelementptr i32, ptr @out, i64 2
  %sse2_v2 = load i32, ptr %sse2_p2
  %sse2_ok2 = icmp eq i32 %sse2_v2, %want2
  call void @check(i1 %sse2_ok2, ptr @name_cross_sse2_64_32)
  call void @cross_sse41_64_32(i64 %a, i64 %b, i32 %t, i32 %f, ptr @out)
  %sse41_p0 = getelementptr i32, ptr @out, i64 0
  %sse41_v0 = load i32, ptr %sse41_p0
  %sse41_ok0 = icmp eq i32 %sse41_v0, %want0
  call void @check(i1 %sse41_ok0, ptr @name_cross_sse41_64_32)
  %sse41_p1 = getelementptr i32, ptr @out, i64 1
  %sse41_v1 = load i32, ptr %sse41_p1
  %sse41_ok1 = icmp eq i32 %sse41_v1, %want1
  call void @check(i1 %sse41_ok1, ptr @name_cross_sse41_64_32)
  %sse41_p2 = getelementptr i32, ptr @out, i64 2
  %sse41_v2 = load i32, ptr %sse41_p2
  %sse41_ok2 = icmp eq i32 %sse41_v2, %want2
  call void @check(i1 %sse41_ok2, ptr @name_cross_sse41_64_32)
  call void @cross_avx_64_32(i64 %a, i64 %b, i32 %t, i32 %f, ptr @out)
  %avx_p0 = getelementptr i32, ptr @out, i64 0
  %avx_v0 = load i32, ptr %avx_p0
  %avx_ok0 = icmp eq i32 %avx_v0, %want0
  call void @check(i1 %avx_ok0, ptr @name_cross_avx_64_32)
  %avx_p1 = getelementptr i32, ptr @out, i64 1
  %avx_v1 = load i32, ptr %avx_p1
  %avx_ok1 = icmp eq i32 %avx_v1, %want1
  call void @check(i1 %avx_ok1, ptr @name_cross_avx_64_32)
  %avx_p2 = getelementptr i32, ptr @out, i64 2
  %avx_v2 = load i32, ptr %avx_p2
  %avx_ok2 = icmp eq i32 %avx_v2, %want2
  call void @check(i1 %avx_ok2, ptr @name_cross_avx_64_32)
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
define void @test_32_64() {
entry:
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %loop]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %sum = add i64 %i, %j
  %ti = urem i64 %sum, 8
  %fi0 = add i64 %sum, 3
  %fi = urem i64 %fi0, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  %tp = getelementptr i64, ptr @values64, i64 %ti
  %fp = getelementptr i64, ptr @values64, i64 %fi
  %a = load i32, ptr %ap
  %b = load i32, ptr %bp
  %t = load i64, ptr %tp
  %f = load i64, ptr %fp
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c0 = fcmp olt float %af, %bf
  %want0 = select i1 %c0, i64 %t, i64 %f
  %c1 = fcmp uge float %af, %bf
  %want1 = select i1 %c1, i64 %t, i64 %f
  %c2 = fcmp one float %af, %bf
  %want2 = select i1 %c2, i64 %t, i64 %f
  call void @cross_sse2_32_64(i32 %a, i32 %b, i64 %t, i64 %f, ptr @out)
  %sse2_p0 = getelementptr i64, ptr @out, i64 0
  %sse2_v0 = load i64, ptr %sse2_p0
  %sse2_ok0 = icmp eq i64 %sse2_v0, %want0
  call void @check(i1 %sse2_ok0, ptr @name_cross_sse2_32_64)
  %sse2_p1 = getelementptr i64, ptr @out, i64 1
  %sse2_v1 = load i64, ptr %sse2_p1
  %sse2_ok1 = icmp eq i64 %sse2_v1, %want1
  call void @check(i1 %sse2_ok1, ptr @name_cross_sse2_32_64)
  %sse2_p2 = getelementptr i64, ptr @out, i64 2
  %sse2_v2 = load i64, ptr %sse2_p2
  %sse2_ok2 = icmp eq i64 %sse2_v2, %want2
  call void @check(i1 %sse2_ok2, ptr @name_cross_sse2_32_64)
  call void @cross_sse41_32_64(i32 %a, i32 %b, i64 %t, i64 %f, ptr @out)
  %sse41_p0 = getelementptr i64, ptr @out, i64 0
  %sse41_v0 = load i64, ptr %sse41_p0
  %sse41_ok0 = icmp eq i64 %sse41_v0, %want0
  call void @check(i1 %sse41_ok0, ptr @name_cross_sse41_32_64)
  %sse41_p1 = getelementptr i64, ptr @out, i64 1
  %sse41_v1 = load i64, ptr %sse41_p1
  %sse41_ok1 = icmp eq i64 %sse41_v1, %want1
  call void @check(i1 %sse41_ok1, ptr @name_cross_sse41_32_64)
  %sse41_p2 = getelementptr i64, ptr @out, i64 2
  %sse41_v2 = load i64, ptr %sse41_p2
  %sse41_ok2 = icmp eq i64 %sse41_v2, %want2
  call void @check(i1 %sse41_ok2, ptr @name_cross_sse41_32_64)
  call void @cross_avx_32_64(i32 %a, i32 %b, i64 %t, i64 %f, ptr @out)
  %avx_p0 = getelementptr i64, ptr @out, i64 0
  %avx_v0 = load i64, ptr %avx_p0
  %avx_ok0 = icmp eq i64 %avx_v0, %want0
  call void @check(i1 %avx_ok0, ptr @name_cross_avx_32_64)
  %avx_p1 = getelementptr i64, ptr @out, i64 1
  %avx_v1 = load i64, ptr %avx_p1
  %avx_ok1 = icmp eq i64 %avx_v1, %want1
  call void @check(i1 %avx_ok1, ptr @name_cross_avx_32_64)
  %avx_p2 = getelementptr i64, ptr @out, i64 2
  %avx_v2 = load i64, ptr %avx_p2
  %avx_ok2 = icmp eq i64 %avx_v2, %want2
  call void @check(i1 %avx_ok2, ptr @name_cross_avx_32_64)
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
define void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %exit, label %fail
fail:
  call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %exit
exit:
  ret void
}
define i32 @main() {
  call void @test_64_32()
  call void @test_32_64()
  %n = load i32, ptr @failures
  ret i32 %n
}
