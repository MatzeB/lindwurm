; Execution checker compiled by cg_test.py, independently of the tested module.
; A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

@out = internal global [3 x i64] zeroinitializer
@flag = internal global i32 0
@values32 = private constant [7 x i32] [i32 0, i32 -2147483648, i32 1065353216, i32 -1082130432, i32 2139095040, i32 -8388608, i32 2143363909]
@sse2_32 = private constant [8 x i8] c"sse2_32\00"
declare void @shared_sse2_32(i32, i32, i32, i32, ptr, ptr)
@sse41_32 = private constant [9 x i8] c"sse41_32\00"
declare void @shared_sse41_32(i32, i32, i32, i32, ptr, ptr)
@avx_32 = private constant [7 x i8] c"avx_32\00"
declare void @shared_avx_32(i32, i32, i32, i32, ptr, ptr)
define internal void @test32() {
entry:
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %loop]
  %i = udiv i64 %n, 7
  %j = urem i64 %n, 7
  %sum = add i64 %i, %j
  %ti = urem i64 %sum, 7
  %fi0 = add i64 %sum, 3
  %fi = urem i64 %fi0, 7
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  %tp = getelementptr i32, ptr @values32, i64 %ti
  %fp = getelementptr i32, ptr @values32, i64 %fi
  %a = load i32, ptr %ap
  %b = load i32, ptr %bp
  %t = load i32, ptr %tp
  %f = load i32, ptr %fp
  %x = bitcast i32 %a to float
  %y = bitcast i32 %b to float
  %lt = fcmp olt float %x, %y
  %flag_want = zext i1 %lt to i32
  %want0 = select i1 %lt, i32 %t, i32 %f
  %want1 = select i1 %lt, i32 %f, i32 %t
  %want2 = select i1 %lt, i32 %a, i32 %b
  call void @shared_sse2_32(i32 %a, i32 %b, i32 %t, i32 %f, ptr @out, ptr @flag)
  %sse2_p0 = getelementptr i32, ptr @out, i64 0
  %sse2_v0 = load i32, ptr %sse2_p0
  %sse2_ok0 = icmp eq i32 %sse2_v0, %want0
  call void @check(i1 %sse2_ok0, ptr @sse2_32)
  %sse2_p1 = getelementptr i32, ptr @out, i64 1
  %sse2_v1 = load i32, ptr %sse2_p1
  %sse2_ok1 = icmp eq i32 %sse2_v1, %want1
  call void @check(i1 %sse2_ok1, ptr @sse2_32)
  %sse2_p2 = getelementptr i32, ptr @out, i64 2
  %sse2_v2 = load i32, ptr %sse2_p2
  %sse2_ok2 = icmp eq i32 %sse2_v2, %want2
  call void @check(i1 %sse2_ok2, ptr @sse2_32)
  %sse2_flag = load i32, ptr @flag
  %sse2_flag_ok = icmp eq i32 %sse2_flag, %flag_want
  call void @check(i1 %sse2_flag_ok, ptr @sse2_32)
  call void @shared_sse41_32(i32 %a, i32 %b, i32 %t, i32 %f, ptr @out, ptr @flag)
  %sse41_p0 = getelementptr i32, ptr @out, i64 0
  %sse41_v0 = load i32, ptr %sse41_p0
  %sse41_ok0 = icmp eq i32 %sse41_v0, %want0
  call void @check(i1 %sse41_ok0, ptr @sse41_32)
  %sse41_p1 = getelementptr i32, ptr @out, i64 1
  %sse41_v1 = load i32, ptr %sse41_p1
  %sse41_ok1 = icmp eq i32 %sse41_v1, %want1
  call void @check(i1 %sse41_ok1, ptr @sse41_32)
  %sse41_p2 = getelementptr i32, ptr @out, i64 2
  %sse41_v2 = load i32, ptr %sse41_p2
  %sse41_ok2 = icmp eq i32 %sse41_v2, %want2
  call void @check(i1 %sse41_ok2, ptr @sse41_32)
  %sse41_flag = load i32, ptr @flag
  %sse41_flag_ok = icmp eq i32 %sse41_flag, %flag_want
  call void @check(i1 %sse41_flag_ok, ptr @sse41_32)
  call void @shared_avx_32(i32 %a, i32 %b, i32 %t, i32 %f, ptr @out, ptr @flag)
  %avx_p0 = getelementptr i32, ptr @out, i64 0
  %avx_v0 = load i32, ptr %avx_p0
  %avx_ok0 = icmp eq i32 %avx_v0, %want0
  call void @check(i1 %avx_ok0, ptr @avx_32)
  %avx_p1 = getelementptr i32, ptr @out, i64 1
  %avx_v1 = load i32, ptr %avx_p1
  %avx_ok1 = icmp eq i32 %avx_v1, %want1
  call void @check(i1 %avx_ok1, ptr @avx_32)
  %avx_p2 = getelementptr i32, ptr @out, i64 2
  %avx_v2 = load i32, ptr %avx_p2
  %avx_ok2 = icmp eq i32 %avx_v2, %want2
  call void @check(i1 %avx_ok2, ptr @avx_32)
  %avx_flag = load i32, ptr @flag
  %avx_flag_ok = icmp eq i32 %avx_flag, %flag_want
  call void @check(i1 %avx_flag_ok, ptr @avx_32)
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 49
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
@values64 = private constant [7 x i64] [i64 0, i64 -9223372036854775808, i64 4607182418800017408, i64 -4616189618054758400, i64 9218868437227405312, i64 -4503599627370496, i64 9221140253039434428]
@sse2_64 = private constant [8 x i8] c"sse2_64\00"
declare void @shared_sse2_64(i64, i64, i64, i64, ptr, ptr)
@sse41_64 = private constant [9 x i8] c"sse41_64\00"
declare void @shared_sse41_64(i64, i64, i64, i64, ptr, ptr)
@avx_64 = private constant [7 x i8] c"avx_64\00"
declare void @shared_avx_64(i64, i64, i64, i64, ptr, ptr)
define internal void @test64() {
entry:
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %loop]
  %i = udiv i64 %n, 7
  %j = urem i64 %n, 7
  %sum = add i64 %i, %j
  %ti = urem i64 %sum, 7
  %fi0 = add i64 %sum, 3
  %fi = urem i64 %fi0, 7
  %ap = getelementptr i64, ptr @values64, i64 %i
  %bp = getelementptr i64, ptr @values64, i64 %j
  %tp = getelementptr i64, ptr @values64, i64 %ti
  %fp = getelementptr i64, ptr @values64, i64 %fi
  %a = load i64, ptr %ap
  %b = load i64, ptr %bp
  %t = load i64, ptr %tp
  %f = load i64, ptr %fp
  %x = bitcast i64 %a to double
  %y = bitcast i64 %b to double
  %lt = fcmp olt double %x, %y
  %flag_want = zext i1 %lt to i32
  %want0 = select i1 %lt, i64 %t, i64 %f
  %want1 = select i1 %lt, i64 %f, i64 %t
  %want2 = select i1 %lt, i64 %a, i64 %b
  call void @shared_sse2_64(i64 %a, i64 %b, i64 %t, i64 %f, ptr @out, ptr @flag)
  %sse2_p0 = getelementptr i64, ptr @out, i64 0
  %sse2_v0 = load i64, ptr %sse2_p0
  %sse2_ok0 = icmp eq i64 %sse2_v0, %want0
  call void @check(i1 %sse2_ok0, ptr @sse2_64)
  %sse2_p1 = getelementptr i64, ptr @out, i64 1
  %sse2_v1 = load i64, ptr %sse2_p1
  %sse2_ok1 = icmp eq i64 %sse2_v1, %want1
  call void @check(i1 %sse2_ok1, ptr @sse2_64)
  %sse2_p2 = getelementptr i64, ptr @out, i64 2
  %sse2_v2 = load i64, ptr %sse2_p2
  %sse2_ok2 = icmp eq i64 %sse2_v2, %want2
  call void @check(i1 %sse2_ok2, ptr @sse2_64)
  %sse2_flag = load i32, ptr @flag
  %sse2_flag_ok = icmp eq i32 %sse2_flag, %flag_want
  call void @check(i1 %sse2_flag_ok, ptr @sse2_64)
  call void @shared_sse41_64(i64 %a, i64 %b, i64 %t, i64 %f, ptr @out, ptr @flag)
  %sse41_p0 = getelementptr i64, ptr @out, i64 0
  %sse41_v0 = load i64, ptr %sse41_p0
  %sse41_ok0 = icmp eq i64 %sse41_v0, %want0
  call void @check(i1 %sse41_ok0, ptr @sse41_64)
  %sse41_p1 = getelementptr i64, ptr @out, i64 1
  %sse41_v1 = load i64, ptr %sse41_p1
  %sse41_ok1 = icmp eq i64 %sse41_v1, %want1
  call void @check(i1 %sse41_ok1, ptr @sse41_64)
  %sse41_p2 = getelementptr i64, ptr @out, i64 2
  %sse41_v2 = load i64, ptr %sse41_p2
  %sse41_ok2 = icmp eq i64 %sse41_v2, %want2
  call void @check(i1 %sse41_ok2, ptr @sse41_64)
  %sse41_flag = load i32, ptr @flag
  %sse41_flag_ok = icmp eq i32 %sse41_flag, %flag_want
  call void @check(i1 %sse41_flag_ok, ptr @sse41_64)
  call void @shared_avx_64(i64 %a, i64 %b, i64 %t, i64 %f, ptr @out, ptr @flag)
  %avx_p0 = getelementptr i64, ptr @out, i64 0
  %avx_v0 = load i64, ptr %avx_p0
  %avx_ok0 = icmp eq i64 %avx_v0, %want0
  call void @check(i1 %avx_ok0, ptr @avx_64)
  %avx_p1 = getelementptr i64, ptr @out, i64 1
  %avx_v1 = load i64, ptr %avx_p1
  %avx_ok1 = icmp eq i64 %avx_v1, %want1
  call void @check(i1 %avx_ok1, ptr @avx_64)
  %avx_p2 = getelementptr i64, ptr @out, i64 2
  %avx_v2 = load i64, ptr %avx_p2
  %avx_ok2 = icmp eq i64 %avx_v2, %want2
  call void @check(i1 %avx_ok2, ptr @avx_64)
  %avx_flag = load i32, ptr @flag
  %avx_flag_ok = icmp eq i32 %avx_flag, %flag_want
  call void @check(i1 %avx_flag_ok, ptr @avx_64)
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 49
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
define i32 @main() {
entry:
  call void @test32()
  call void @test64()
  %n = load i32, ptr @failures
  ret i32 %n
}
