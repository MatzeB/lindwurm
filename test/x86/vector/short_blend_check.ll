target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
declare i32 @puts(ptr)
@failures = global i32 0
@a = global [2 x i32] zeroinitializer
@b = global [2 x i32] zeroinitializer
@out = global [2 x i32] zeroinitializer
@values = constant [8 x i32] [i32 0, i32 -1, i32 -2147483648, i32 2143363909, i32 2139095041, i32 305419896, i32 -19088744, i32 1065353216]
declare void @blend_sse2_float2(ptr, ptr, ptr)
@name_blend_sse2_float2 = private constant [18 x i8] c"blend_sse2_float2\00"
declare void @blend_sse2_word2(ptr, ptr, ptr)
@name_blend_sse2_word2 = private constant [17 x i8] c"blend_sse2_word2\00"
declare void @blend_sse2_word4(ptr, ptr, ptr)
@name_blend_sse2_word4 = private constant [17 x i8] c"blend_sse2_word4\00"
declare void @blend_ssse3_float2(ptr, ptr, ptr)
@name_blend_ssse3_float2 = private constant [19 x i8] c"blend_ssse3_float2\00"
declare void @blend_ssse3_word2(ptr, ptr, ptr)
@name_blend_ssse3_word2 = private constant [18 x i8] c"blend_ssse3_word2\00"
declare void @blend_ssse3_word4(ptr, ptr, ptr)
@name_blend_ssse3_word4 = private constant [18 x i8] c"blend_ssse3_word4\00"
declare void @blend_sse41_float2(ptr, ptr, ptr)
@name_blend_sse41_float2 = private constant [19 x i8] c"blend_sse41_float2\00"
declare void @blend_sse41_word2(ptr, ptr, ptr)
@name_blend_sse41_word2 = private constant [18 x i8] c"blend_sse41_word2\00"
declare void @blend_sse41_word4(ptr, ptr, ptr)
@name_blend_sse41_word4 = private constant [18 x i8] c"blend_sse41_word4\00"
declare void @blend_avx2_float2(ptr, ptr, ptr)
@name_blend_avx2_float2 = private constant [18 x i8] c"blend_avx2_float2\00"
declare void @blend_avx2_word2(ptr, ptr, ptr)
@name_blend_avx2_word2 = private constant [17 x i8] c"blend_avx2_word2\00"
declare void @blend_avx2_word4(ptr, ptr, ptr)
@name_blend_avx2_word4 = private constant [17 x i8] c"blend_avx2_word4\00"
define i32 @main() {
entry:
  %a1p = getelementptr i32, ptr @a, i64 1
  %b1p = getelementptr i32, ptr @b, i64 1
  %o1p = getelementptr i32, ptr @out, i64 1
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %loop]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values, i64 %i
  %bp = getelementptr i32, ptr @values, i64 %j
  %a0 = load i32, ptr %ap
  %b0 = load i32, ptr %bp
  %a1 = xor i32 %a0, 1431655765
  %b1 = xor i32 %b0, -1431655766
  store i32 %a0, ptr @a
  store i32 %a1, ptr %a1p
  store i32 %b0, ptr @b
  store i32 %b1, ptr %b1p
  %al0 = and i32 %a0, 65535
  %bh0 = and i32 %b0, -65536
  %want0 = or i32 %al0, %bh0
  %al1 = and i32 %a1, 65535
  %bh1 = and i32 %b1, -65536
  %want1 = or i32 %al1, %bh1
  call void @blend_sse2_float2(ptr @a, ptr @b, ptr @out)
  %blend_sse2_float2_v0 = load i32, ptr @out
  %blend_sse2_float2_ok0 = icmp eq i32 %blend_sse2_float2_v0, %a0
  call void @check(i1 %blend_sse2_float2_ok0, ptr @name_blend_sse2_float2)
  %blend_sse2_float2_v1 = load i32, ptr %o1p
  %blend_sse2_float2_ok1 = icmp eq i32 %blend_sse2_float2_v1, %b1
  call void @check(i1 %blend_sse2_float2_ok1, ptr @name_blend_sse2_float2)
  call void @blend_sse2_word2(ptr @a, ptr @b, ptr @out)
  %blend_sse2_word2_v0 = load i32, ptr @out
  %blend_sse2_word2_ok0 = icmp eq i32 %blend_sse2_word2_v0, %want0
  call void @check(i1 %blend_sse2_word2_ok0, ptr @name_blend_sse2_word2)
  call void @blend_sse2_word4(ptr @a, ptr @b, ptr @out)
  %blend_sse2_word4_v0 = load i32, ptr @out
  %blend_sse2_word4_ok0 = icmp eq i32 %blend_sse2_word4_v0, %want0
  call void @check(i1 %blend_sse2_word4_ok0, ptr @name_blend_sse2_word4)
  %blend_sse2_word4_v1 = load i32, ptr %o1p
  %blend_sse2_word4_ok1 = icmp eq i32 %blend_sse2_word4_v1, %want1
  call void @check(i1 %blend_sse2_word4_ok1, ptr @name_blend_sse2_word4)
  call void @blend_ssse3_float2(ptr @a, ptr @b, ptr @out)
  %blend_ssse3_float2_v0 = load i32, ptr @out
  %blend_ssse3_float2_ok0 = icmp eq i32 %blend_ssse3_float2_v0, %a0
  call void @check(i1 %blend_ssse3_float2_ok0, ptr @name_blend_ssse3_float2)
  %blend_ssse3_float2_v1 = load i32, ptr %o1p
  %blend_ssse3_float2_ok1 = icmp eq i32 %blend_ssse3_float2_v1, %b1
  call void @check(i1 %blend_ssse3_float2_ok1, ptr @name_blend_ssse3_float2)
  call void @blend_ssse3_word2(ptr @a, ptr @b, ptr @out)
  %blend_ssse3_word2_v0 = load i32, ptr @out
  %blend_ssse3_word2_ok0 = icmp eq i32 %blend_ssse3_word2_v0, %want0
  call void @check(i1 %blend_ssse3_word2_ok0, ptr @name_blend_ssse3_word2)
  call void @blend_ssse3_word4(ptr @a, ptr @b, ptr @out)
  %blend_ssse3_word4_v0 = load i32, ptr @out
  %blend_ssse3_word4_ok0 = icmp eq i32 %blend_ssse3_word4_v0, %want0
  call void @check(i1 %blend_ssse3_word4_ok0, ptr @name_blend_ssse3_word4)
  %blend_ssse3_word4_v1 = load i32, ptr %o1p
  %blend_ssse3_word4_ok1 = icmp eq i32 %blend_ssse3_word4_v1, %want1
  call void @check(i1 %blend_ssse3_word4_ok1, ptr @name_blend_ssse3_word4)
  call void @blend_sse41_float2(ptr @a, ptr @b, ptr @out)
  %blend_sse41_float2_v0 = load i32, ptr @out
  %blend_sse41_float2_ok0 = icmp eq i32 %blend_sse41_float2_v0, %a0
  call void @check(i1 %blend_sse41_float2_ok0, ptr @name_blend_sse41_float2)
  %blend_sse41_float2_v1 = load i32, ptr %o1p
  %blend_sse41_float2_ok1 = icmp eq i32 %blend_sse41_float2_v1, %b1
  call void @check(i1 %blend_sse41_float2_ok1, ptr @name_blend_sse41_float2)
  call void @blend_sse41_word2(ptr @a, ptr @b, ptr @out)
  %blend_sse41_word2_v0 = load i32, ptr @out
  %blend_sse41_word2_ok0 = icmp eq i32 %blend_sse41_word2_v0, %want0
  call void @check(i1 %blend_sse41_word2_ok0, ptr @name_blend_sse41_word2)
  call void @blend_sse41_word4(ptr @a, ptr @b, ptr @out)
  %blend_sse41_word4_v0 = load i32, ptr @out
  %blend_sse41_word4_ok0 = icmp eq i32 %blend_sse41_word4_v0, %want0
  call void @check(i1 %blend_sse41_word4_ok0, ptr @name_blend_sse41_word4)
  %blend_sse41_word4_v1 = load i32, ptr %o1p
  %blend_sse41_word4_ok1 = icmp eq i32 %blend_sse41_word4_v1, %want1
  call void @check(i1 %blend_sse41_word4_ok1, ptr @name_blend_sse41_word4)
  call void @blend_avx2_float2(ptr @a, ptr @b, ptr @out)
  %blend_avx2_float2_v0 = load i32, ptr @out
  %blend_avx2_float2_ok0 = icmp eq i32 %blend_avx2_float2_v0, %a0
  call void @check(i1 %blend_avx2_float2_ok0, ptr @name_blend_avx2_float2)
  %blend_avx2_float2_v1 = load i32, ptr %o1p
  %blend_avx2_float2_ok1 = icmp eq i32 %blend_avx2_float2_v1, %b1
  call void @check(i1 %blend_avx2_float2_ok1, ptr @name_blend_avx2_float2)
  call void @blend_avx2_word2(ptr @a, ptr @b, ptr @out)
  %blend_avx2_word2_v0 = load i32, ptr @out
  %blend_avx2_word2_ok0 = icmp eq i32 %blend_avx2_word2_v0, %want0
  call void @check(i1 %blend_avx2_word2_ok0, ptr @name_blend_avx2_word2)
  call void @blend_avx2_word4(ptr @a, ptr @b, ptr @out)
  %blend_avx2_word4_v0 = load i32, ptr @out
  %blend_avx2_word4_ok0 = icmp eq i32 %blend_avx2_word4_v0, %want0
  call void @check(i1 %blend_avx2_word4_ok0, ptr @name_blend_avx2_word4)
  %blend_avx2_word4_v1 = load i32, ptr %o1p
  %blend_avx2_word4_ok1 = icmp eq i32 %blend_avx2_word4_v1, %want1
  call void @check(i1 %blend_avx2_word4_ok1, ptr @name_blend_avx2_word4)
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  %bad = load i32, ptr @failures
  ret i32 %bad
}
define void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %exit, label %fail
fail:
  call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %exit
exit:
  ret void
}
