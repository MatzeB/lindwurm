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

define internal i64 @random(i64 %seed) {
entry:
  %a = shl i64 %seed, 13
  %b = xor i64 %seed, %a
  %c = lshr i64 %b, 7
  %d = xor i64 %b, %c
  %e = shl i64 %d, 17
  %next = xor i64 %d, %e
  ret i64 %next
}

@input = internal global [8193 x i8] zeroinitializer
@output = internal global [8193 x i8] zeroinitializer
@values32 = internal global [1024 x i32] zeroinitializer
@values64 = internal global [1024 x i64] zeroinitializer
@old = internal global i32 -12345
@ordered = private constant [27 x i8] c"load before aliasing store\00"
declare float @convert_before_store(ptr, ptr, i32)
@sse2_i32_f32 = private constant [13 x i8] c"sse2_i32_f32\00"
declare void @convert_sse2_i32_f32(ptr, ptr, i64, float)
define internal void @test_sse2_i32_f32() {
entry:
  %in = getelementptr i8, ptr @input, i64 1
  %out = getelementptr i8, ptr @output, i64 1
  call void @convert_sse2_i32_f32(ptr %in, ptr %out, i64 0, float 2.500000e-01)
  call void @convert_sse2_i32_f32(ptr %in, ptr %out, i64 1024, float 2.500000e-01)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %vp = getelementptr i32, ptr @values32, i64 %i
  %x = load volatile i32, ptr %vp
  %converted = sitofp i32 %x to float
  %expected = fadd float %converted, 2.500000e-01
  %bits = bitcast float %expected to i32
  %p = getelementptr i32, ptr %out, i64 %i
  %actual = load i32, ptr %p, align 1
  %ok = icmp eq i32 %actual, %bits
  call void @check(i1 %ok, ptr @sse2_i32_f32)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
@avx_i32_f32 = private constant [12 x i8] c"avx_i32_f32\00"
declare void @convert_avx_i32_f32(ptr, ptr, i64, float)
define internal void @test_avx_i32_f32() {
entry:
  %in = getelementptr i8, ptr @input, i64 1
  %out = getelementptr i8, ptr @output, i64 1
  call void @convert_avx_i32_f32(ptr %in, ptr %out, i64 0, float 2.500000e-01)
  call void @convert_avx_i32_f32(ptr %in, ptr %out, i64 1024, float 2.500000e-01)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %vp = getelementptr i32, ptr @values32, i64 %i
  %x = load volatile i32, ptr %vp
  %converted = sitofp i32 %x to float
  %expected = fadd float %converted, 2.500000e-01
  %bits = bitcast float %expected to i32
  %p = getelementptr i32, ptr %out, i64 %i
  %actual = load i32, ptr %p, align 1
  %ok = icmp eq i32 %actual, %bits
  call void @check(i1 %ok, ptr @avx_i32_f32)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
@sse2_i32_f64 = private constant [13 x i8] c"sse2_i32_f64\00"
declare void @convert_sse2_i32_f64(ptr, ptr, i64, double)
define internal void @test_sse2_i32_f64() {
entry:
  %in = getelementptr i8, ptr @input, i64 1
  %out = getelementptr i8, ptr @output, i64 1
  call void @convert_sse2_i32_f64(ptr %in, ptr %out, i64 0, double 2.500000e-01)
  call void @convert_sse2_i32_f64(ptr %in, ptr %out, i64 1024, double 2.500000e-01)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %vp = getelementptr i32, ptr @values32, i64 %i
  %x = load volatile i32, ptr %vp
  %converted = sitofp i32 %x to double
  %expected = fadd double %converted, 2.500000e-01
  %bits = bitcast double %expected to i64
  %p = getelementptr i64, ptr %out, i64 %i
  %actual = load i64, ptr %p, align 1
  %ok = icmp eq i64 %actual, %bits
  call void @check(i1 %ok, ptr @sse2_i32_f64)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
@avx_i32_f64 = private constant [12 x i8] c"avx_i32_f64\00"
declare void @convert_avx_i32_f64(ptr, ptr, i64, double)
define internal void @test_avx_i32_f64() {
entry:
  %in = getelementptr i8, ptr @input, i64 1
  %out = getelementptr i8, ptr @output, i64 1
  call void @convert_avx_i32_f64(ptr %in, ptr %out, i64 0, double 2.500000e-01)
  call void @convert_avx_i32_f64(ptr %in, ptr %out, i64 1024, double 2.500000e-01)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %vp = getelementptr i32, ptr @values32, i64 %i
  %x = load volatile i32, ptr %vp
  %converted = sitofp i32 %x to double
  %expected = fadd double %converted, 2.500000e-01
  %bits = bitcast double %expected to i64
  %p = getelementptr i64, ptr %out, i64 %i
  %actual = load i64, ptr %p, align 1
  %ok = icmp eq i64 %actual, %bits
  call void @check(i1 %ok, ptr @avx_i32_f64)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
@sse2_i64_f32 = private constant [13 x i8] c"sse2_i64_f32\00"
declare void @convert_sse2_i64_f32(ptr, ptr, i64, float)
define internal void @test_sse2_i64_f32() {
entry:
  %in = getelementptr i8, ptr @input, i64 1
  %out = getelementptr i8, ptr @output, i64 1
  call void @convert_sse2_i64_f32(ptr %in, ptr %out, i64 0, float 2.500000e-01)
  call void @convert_sse2_i64_f32(ptr %in, ptr %out, i64 1024, float 2.500000e-01)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %vp = getelementptr i64, ptr @values64, i64 %i
  %x = load volatile i64, ptr %vp
  %converted = sitofp i64 %x to float
  %expected = fadd float %converted, 2.500000e-01
  %bits = bitcast float %expected to i32
  %p = getelementptr i32, ptr %out, i64 %i
  %actual = load i32, ptr %p, align 1
  %ok = icmp eq i32 %actual, %bits
  call void @check(i1 %ok, ptr @sse2_i64_f32)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
@avx_i64_f32 = private constant [12 x i8] c"avx_i64_f32\00"
declare void @convert_avx_i64_f32(ptr, ptr, i64, float)
define internal void @test_avx_i64_f32() {
entry:
  %in = getelementptr i8, ptr @input, i64 1
  %out = getelementptr i8, ptr @output, i64 1
  call void @convert_avx_i64_f32(ptr %in, ptr %out, i64 0, float 2.500000e-01)
  call void @convert_avx_i64_f32(ptr %in, ptr %out, i64 1024, float 2.500000e-01)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %vp = getelementptr i64, ptr @values64, i64 %i
  %x = load volatile i64, ptr %vp
  %converted = sitofp i64 %x to float
  %expected = fadd float %converted, 2.500000e-01
  %bits = bitcast float %expected to i32
  %p = getelementptr i32, ptr %out, i64 %i
  %actual = load i32, ptr %p, align 1
  %ok = icmp eq i32 %actual, %bits
  call void @check(i1 %ok, ptr @avx_i64_f32)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
@sse2_i64_f64 = private constant [13 x i8] c"sse2_i64_f64\00"
declare void @convert_sse2_i64_f64(ptr, ptr, i64, double)
define internal void @test_sse2_i64_f64() {
entry:
  %in = getelementptr i8, ptr @input, i64 1
  %out = getelementptr i8, ptr @output, i64 1
  call void @convert_sse2_i64_f64(ptr %in, ptr %out, i64 0, double 2.500000e-01)
  call void @convert_sse2_i64_f64(ptr %in, ptr %out, i64 1024, double 2.500000e-01)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %vp = getelementptr i64, ptr @values64, i64 %i
  %x = load volatile i64, ptr %vp
  %converted = sitofp i64 %x to double
  %expected = fadd double %converted, 2.500000e-01
  %bits = bitcast double %expected to i64
  %p = getelementptr i64, ptr %out, i64 %i
  %actual = load i64, ptr %p, align 1
  %ok = icmp eq i64 %actual, %bits
  call void @check(i1 %ok, ptr @sse2_i64_f64)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
@avx_i64_f64 = private constant [12 x i8] c"avx_i64_f64\00"
declare void @convert_avx_i64_f64(ptr, ptr, i64, double)
define internal void @test_avx_i64_f64() {
entry:
  %in = getelementptr i8, ptr @input, i64 1
  %out = getelementptr i8, ptr @output, i64 1
  call void @convert_avx_i64_f64(ptr %in, ptr %out, i64 0, double 2.500000e-01)
  call void @convert_avx_i64_f64(ptr %in, ptr %out, i64 1024, double 2.500000e-01)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %vp = getelementptr i64, ptr @values64, i64 %i
  %x = load volatile i64, ptr %vp
  %converted = sitofp i64 %x to double
  %expected = fadd double %converted, 2.500000e-01
  %bits = bitcast double %expected to i64
  %p = getelementptr i64, ptr %out, i64 %i
  %actual = load i64, ptr %p, align 1
  %ok = icmp eq i64 %actual, %bits
  call void @check(i1 %ok, ptr @avx_i64_f64)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
define i32 @main() {
entry:
  %converted = call float @convert_before_store(ptr @old, ptr @old, i32 9999)
  %want = sitofp i32 -12345 to float
  %value_ok = fcmp oeq float %converted, %want
  %old = load i32, ptr @old
  %store_ok = icmp eq i32 %old, 9999
  %ordered = and i1 %value_ok, %store_ok
  call void @check(i1 %ordered, ptr @ordered)
  br label %init32
init32:
  %i32 = phi i64 [0, %entry], [%next32, %init32]
  %seed32 = phi i64 [1311768467463790320, %entry], [%random32, %init32]
  %random32 = call i64 @random(i64 %seed32)
  %random_value32 = trunc i64 %random32 to i32
  %zero32 = icmp eq i64 %i32, 2
  %max32 = icmp eq i64 %i32, 1
  %min32 = icmp eq i64 %i32, 0
  %v0_32 = select i1 %zero32, i32 0, i32 %random_value32
  %v1_32 = select i1 %max32, i32 2147483647, i32 %v0_32
  %v32 = select i1 %min32, i32 -2147483648, i32 %v1_32
  %vp32 = getelementptr i32, ptr @values32, i64 %i32
  store i32 %v32, ptr %vp32
  %in32 = getelementptr i8, ptr @input, i64 1
  %ip32 = getelementptr i32, ptr %in32, i64 %i32
  store i32 %v32, ptr %ip32, align 1
  %next32 = add i64 %i32, 1
  %done32 = icmp eq i64 %next32, 1024
  br i1 %done32, label %tested32, label %init32
tested32:
  call void @test_sse2_i32_f32()
  call void @test_avx_i32_f32()
  call void @test_sse2_i32_f64()
  call void @test_avx_i32_f64()
  br label %init64
init64:
  %i64 = phi i64 [0, %tested32], [%next64, %init64]
  %seed64 = phi i64 [%random32, %tested32], [%random64, %init64]
  %random64 = call i64 @random(i64 %seed64)
  %zero64 = icmp eq i64 %i64, 2
  %max64 = icmp eq i64 %i64, 1
  %min64 = icmp eq i64 %i64, 0
  %v0_64 = select i1 %zero64, i64 0, i64 %random64
  %v1_64 = select i1 %max64, i64 9223372036854775807, i64 %v0_64
  %v64 = select i1 %min64, i64 -9223372036854775808, i64 %v1_64
  %vp64 = getelementptr i64, ptr @values64, i64 %i64
  store i64 %v64, ptr %vp64
  %in64 = getelementptr i8, ptr @input, i64 1
  %ip64 = getelementptr i64, ptr %in64, i64 %i64
  store i64 %v64, ptr %ip64, align 1
  %next64 = add i64 %i64, 1
  %done64 = icmp eq i64 %next64, 1024
  br i1 %done64, label %tested64, label %init64
tested64:
  call void @test_sse2_i64_f32()
  call void @test_avx_i64_f32()
  call void @test_sse2_i64_f64()
  call void @test_avx_i64_f64()
  %failures = load i32, ptr @failures
  ret i32 %failures
}
