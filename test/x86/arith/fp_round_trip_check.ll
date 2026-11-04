; Runtime oracle for fp_round_trip.ll: each round trip against the same
; conversions in separate functions, which selection cannot combine.
; Compares the result bits. `./check` runs the SSE2 functions, and
; `./check dq` the AVX-512DQ ones too. Inputs stay in the integer's range.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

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

define internal i32 @to_fptoui_double_i32(double %x) {
  %i = fptoui double %x to i32
  ret i32 %i
}

define internal i32 @to_fptosi_double_i32(double %x) {
  %i = fptosi double %x to i32
  ret i32 %i
}

define internal i64 @to_fptosi_double_i64(double %x) {
  %i = fptosi double %x to i64
  ret i64 %i
}

define internal i32 @to_fptoui_float_i32(float %x) {
  %i = fptoui float %x to i32
  ret i32 %i
}

define internal i32 @to_fptosi_float_i32(float %x) {
  %i = fptosi float %x to i32
  ret i32 %i
}

define internal i64 @to_fptosi_float_i64(float %x) {
  %i = fptosi float %x to i64
  ret i64 %i
}

declare float @sse2_f32_i32_f32(float)
@name.sse2_f32_i32_f32 = private constant [17 x i8] c"sse2_f32_i32_f32\00"
@inputs.sse2_f32_i32_f32 = private constant [12 x float] [float 0x0000000000000000, float 0x8000000000000000, float 0x3FE0000000000000, float 0xBFE0000000000000, float 0x3FFC000000000000, float 0xBFFC000000000000, float 0x40FE240B40000000, float 0xC0F81CD660000000, float 0x41DFFFFFE0000000, float 0xC1E0000000000000, float 0x4170000000000000, float 0xC1D836E200000000]
define internal void @test_sse2_f32_i32_f32() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [12 x float], ptr @inputs.sse2_f32_i32_f32, i64 0, i64 %k
  %x = load float, ptr %p
  %r = call float @sse2_f32_i32_f32(float %x)
  %i = call i32 @to_fptosi_float_i32(float %x)
  %e = sitofp i32 %i to float
  %rb = bitcast float %r to i32
  %eb = bitcast float %e to i32
  %ok = icmp eq i32 %rb, %eb
  call void @check(i1 %ok, ptr @name.sse2_f32_i32_f32)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 12
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare double @sse2_f64_i32_f64(double)
@name.sse2_f64_i32_f64 = private constant [17 x i8] c"sse2_f64_i32_f64\00"
@inputs.sse2_f64_i32_f64 = private constant [10 x double] [double 0x0000000000000000, double 0x8000000000000000, double 0x3FE0000000000000, double 0xBFE0000000000000, double 0x3FFC000000000000, double 0xBFFC000000000000, double 0x41DFFFFFFFF9999A, double 0xC1E00000001CCCCD, double 0x40FE240C9FBE76C9, double 0xC0F81CD6E9E1B08A]
define internal void @test_sse2_f64_i32_f64() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [10 x double], ptr @inputs.sse2_f64_i32_f64, i64 0, i64 %k
  %x = load double, ptr %p
  %r = call double @sse2_f64_i32_f64(double %x)
  %i = call i32 @to_fptosi_double_i32(double %x)
  %e = sitofp i32 %i to double
  %rb = bitcast double %r to i64
  %eb = bitcast double %e to i64
  %ok = icmp eq i64 %rb, %eb
  call void @check(i1 %ok, ptr @name.sse2_f64_i32_f64)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 10
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare double @sse2_f32_i32_f64(float)
@name.sse2_f32_i32_f64 = private constant [17 x i8] c"sse2_f32_i32_f64\00"
@inputs.sse2_f32_i32_f64 = private constant [12 x float] [float 0x0000000000000000, float 0x8000000000000000, float 0x3FE0000000000000, float 0xBFE0000000000000, float 0x3FFC000000000000, float 0xBFFC000000000000, float 0x40FE240B40000000, float 0xC0F81CD660000000, float 0x41DFFFFFE0000000, float 0xC1E0000000000000, float 0x4170000000000000, float 0xC1D836E200000000]
define internal void @test_sse2_f32_i32_f64() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [12 x float], ptr @inputs.sse2_f32_i32_f64, i64 0, i64 %k
  %x = load float, ptr %p
  %r = call double @sse2_f32_i32_f64(float %x)
  %i = call i32 @to_fptosi_float_i32(float %x)
  %e = sitofp i32 %i to double
  %rb = bitcast double %r to i64
  %eb = bitcast double %e to i64
  %ok = icmp eq i64 %rb, %eb
  call void @check(i1 %ok, ptr @name.sse2_f32_i32_f64)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 12
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare float @sse2_f64_i32_f32(double)
@name.sse2_f64_i32_f32 = private constant [17 x i8] c"sse2_f64_i32_f32\00"
@inputs.sse2_f64_i32_f32 = private constant [10 x double] [double 0x0000000000000000, double 0x8000000000000000, double 0x3FE0000000000000, double 0xBFE0000000000000, double 0x3FFC000000000000, double 0xBFFC000000000000, double 0x41DFFFFFFFF9999A, double 0xC1E00000001CCCCD, double 0x40FE240C9FBE76C9, double 0xC0F81CD6E9E1B08A]
define internal void @test_sse2_f64_i32_f32() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [10 x double], ptr @inputs.sse2_f64_i32_f32, i64 0, i64 %k
  %x = load double, ptr %p
  %r = call float @sse2_f64_i32_f32(double %x)
  %i = call i32 @to_fptosi_double_i32(double %x)
  %e = sitofp i32 %i to float
  %rb = bitcast float %r to i32
  %eb = bitcast float %e to i32
  %ok = icmp eq i32 %rb, %eb
  call void @check(i1 %ok, ptr @name.sse2_f64_i32_f32)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 10
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare float @sse2_nneg(float)
@name.sse2_nneg = private constant [10 x i8] c"sse2_nneg\00"
@inputs.sse2_nneg = private constant [8 x float] [float 0x0000000000000000, float 0x8000000000000000, float 0x3FE0000000000000, float 0xBFE0000000000000, float 0x3FFC000000000000, float 0x40FE240B40000000, float 0x41DFFFFFE0000000, float 0x4170000000000000]
define internal void @test_sse2_nneg() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [8 x float], ptr @inputs.sse2_nneg, i64 0, i64 %k
  %x = load float, ptr %p
  %r = call float @sse2_nneg(float %x)
  %i = call i32 @to_fptosi_float_i32(float %x)
  %e = uitofp i32 %i to float
  %rb = bitcast float %r to i32
  %eb = bitcast float %e to i32
  %ok = icmp eq i32 %rb, %eb
  call void @check(i1 %ok, ptr @name.sse2_nneg)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 8
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare float @sse2_f32_i64_f32(float)
@name.sse2_f32_i64_f32 = private constant [17 x i8] c"sse2_f32_i64_f32\00"
@inputs.sse2_f32_i64_f32 = private constant [11 x float] [float 0x0000000000000000, float 0x8000000000000000, float 0xBFE0000000000000, float 0x3FFC000000000000, float 0xBFFC000000000000, float 0x41E65A0BC0000000, float 0xC1E65A0BC0000000, float 0x43DF399B20000000, float 0xC3DF399B20000000, float 0xC3E0000000000000, float 0x40FE240B40000000]
define internal void @test_sse2_f32_i64_f32() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [11 x float], ptr @inputs.sse2_f32_i64_f32, i64 0, i64 %k
  %x = load float, ptr %p
  %r = call float @sse2_f32_i64_f32(float %x)
  %i = call i64 @to_fptosi_float_i64(float %x)
  %e = sitofp i64 %i to float
  %rb = bitcast float %r to i32
  %eb = bitcast float %e to i32
  %ok = icmp eq i32 %rb, %eb
  call void @check(i1 %ok, ptr @name.sse2_f32_i64_f32)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 11
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare float @sse2_f32_u32_f32(float)
@name.sse2_f32_u32_f32 = private constant [17 x i8] c"sse2_f32_u32_f32\00"
@inputs.sse2_f32_u32_f32 = private constant [8 x float] [float 0x0000000000000000, float 0x3FE0000000000000, float 0x3FFC000000000000, float 0x40FE240B40000000, float 0x41E0000000000000, float 0x41EFFFFFE0000000, float 0x41E65A0BC0000000, float 0x4170000000000000]
define internal void @test_sse2_f32_u32_f32() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [8 x float], ptr @inputs.sse2_f32_u32_f32, i64 0, i64 %k
  %x = load float, ptr %p
  %r = call float @sse2_f32_u32_f32(float %x)
  %i = call i32 @to_fptoui_float_i32(float %x)
  %e = uitofp i32 %i to float
  %rb = bitcast float %r to i32
  %eb = bitcast float %e to i32
  %ok = icmp eq i32 %rb, %eb
  call void @check(i1 %ok, ptr @name.sse2_f32_u32_f32)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 8
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare float @dq_f32_i64_f32(float)
@name.dq_f32_i64_f32 = private constant [15 x i8] c"dq_f32_i64_f32\00"
@inputs.dq_f32_i64_f32 = private constant [11 x float] [float 0x0000000000000000, float 0x8000000000000000, float 0xBFE0000000000000, float 0x3FFC000000000000, float 0xBFFC000000000000, float 0x41E65A0BC0000000, float 0xC1E65A0BC0000000, float 0x43DF399B20000000, float 0xC3DF399B20000000, float 0xC3E0000000000000, float 0x40FE240B40000000]
define internal void @test_dq_f32_i64_f32() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [11 x float], ptr @inputs.dq_f32_i64_f32, i64 0, i64 %k
  %x = load float, ptr %p
  %r = call float @dq_f32_i64_f32(float %x)
  %i = call i64 @to_fptosi_float_i64(float %x)
  %e = sitofp i64 %i to float
  %rb = bitcast float %r to i32
  %eb = bitcast float %e to i32
  %ok = icmp eq i32 %rb, %eb
  call void @check(i1 %ok, ptr @name.dq_f32_i64_f32)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 11
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare double @dq_f64_i64_f64(double)
@name.dq_f64_i64_f64 = private constant [15 x i8] c"dq_f64_i64_f64\00"
@inputs.dq_f64_i64_f64 = private constant [10 x double] [double 0x0000000000000000, double 0x8000000000000000, double 0xBFE0000000000000, double 0x3FFC000000000000, double 0xBFFC000000000000, double 0x4340000000000000, double 0xC3DF399B1438A100, double 0x43DFEB3DD0676600, double 0x40FE240C9FBE76C9, double 0xC0F81CD6E9E1B08A]
define internal void @test_dq_f64_i64_f64() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [10 x double], ptr @inputs.dq_f64_i64_f64, i64 0, i64 %k
  %x = load double, ptr %p
  %r = call double @dq_f64_i64_f64(double %x)
  %i = call i64 @to_fptosi_double_i64(double %x)
  %e = sitofp i64 %i to double
  %rb = bitcast double %r to i64
  %eb = bitcast double %e to i64
  %ok = icmp eq i64 %rb, %eb
  call void @check(i1 %ok, ptr @name.dq_f64_i64_f64)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 10
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare double @dq_f32_i64_f64(float)
@name.dq_f32_i64_f64 = private constant [15 x i8] c"dq_f32_i64_f64\00"
@inputs.dq_f32_i64_f64 = private constant [11 x float] [float 0x0000000000000000, float 0x8000000000000000, float 0xBFE0000000000000, float 0x3FFC000000000000, float 0xBFFC000000000000, float 0x41E65A0BC0000000, float 0xC1E65A0BC0000000, float 0x43DF399B20000000, float 0xC3DF399B20000000, float 0xC3E0000000000000, float 0x40FE240B40000000]
define internal void @test_dq_f32_i64_f64() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [11 x float], ptr @inputs.dq_f32_i64_f64, i64 0, i64 %k
  %x = load float, ptr %p
  %r = call double @dq_f32_i64_f64(float %x)
  %i = call i64 @to_fptosi_float_i64(float %x)
  %e = sitofp i64 %i to double
  %rb = bitcast double %r to i64
  %eb = bitcast double %e to i64
  %ok = icmp eq i64 %rb, %eb
  call void @check(i1 %ok, ptr @name.dq_f32_i64_f64)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 11
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare float @dq_f64_i64_f32(double)
@name.dq_f64_i64_f32 = private constant [15 x i8] c"dq_f64_i64_f32\00"
@inputs.dq_f64_i64_f32 = private constant [10 x double] [double 0x0000000000000000, double 0x8000000000000000, double 0xBFE0000000000000, double 0x3FFC000000000000, double 0xBFFC000000000000, double 0x4340000000000000, double 0xC3DF399B1438A100, double 0x43DFEB3DD0676600, double 0x40FE240C9FBE76C9, double 0xC0F81CD6E9E1B08A]
define internal void @test_dq_f64_i64_f32() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [10 x double], ptr @inputs.dq_f64_i64_f32, i64 0, i64 %k
  %x = load double, ptr %p
  %r = call float @dq_f64_i64_f32(double %x)
  %i = call i64 @to_fptosi_double_i64(double %x)
  %e = sitofp i64 %i to float
  %rb = bitcast float %r to i32
  %eb = bitcast float %e to i32
  %ok = icmp eq i32 %rb, %eb
  call void @check(i1 %ok, ptr @name.dq_f64_i64_f32)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 10
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare float @dq_f32_u32_f32(float)
@name.dq_f32_u32_f32 = private constant [15 x i8] c"dq_f32_u32_f32\00"
@inputs.dq_f32_u32_f32 = private constant [8 x float] [float 0x0000000000000000, float 0x3FE0000000000000, float 0x3FFC000000000000, float 0x40FE240B40000000, float 0x41E0000000000000, float 0x41EFFFFFE0000000, float 0x41E65A0BC0000000, float 0x4170000000000000]
define internal void @test_dq_f32_u32_f32() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [8 x float], ptr @inputs.dq_f32_u32_f32, i64 0, i64 %k
  %x = load float, ptr %p
  %r = call float @dq_f32_u32_f32(float %x)
  %i = call i32 @to_fptoui_float_i32(float %x)
  %e = uitofp i32 %i to float
  %rb = bitcast float %r to i32
  %eb = bitcast float %e to i32
  %ok = icmp eq i32 %rb, %eb
  call void @check(i1 %ok, ptr @name.dq_f32_u32_f32)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 8
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare double @dq_f64_u32_f64(double)
@name.dq_f64_u32_f64 = private constant [15 x i8] c"dq_f64_u32_f64\00"
@inputs.dq_f64_u32_f64 = private constant [6 x double] [double 0x0000000000000000, double 0x3FE0000000000000, double 0x3FFC000000000000, double 0x41EFFFFFFFFCCCCD, double 0x41E65A0BC0000000, double 0x40FE240C9FBE76C9]
define internal void @test_dq_f64_u32_f64() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [6 x double], ptr @inputs.dq_f64_u32_f64, i64 0, i64 %k
  %x = load double, ptr %p
  %r = call double @dq_f64_u32_f64(double %x)
  %i = call i32 @to_fptoui_double_i32(double %x)
  %e = uitofp i32 %i to double
  %rb = bitcast double %r to i64
  %eb = bitcast double %e to i64
  %ok = icmp eq i64 %rb, %eb
  call void @check(i1 %ok, ptr @name.dq_f64_u32_f64)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 6
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare float @dq_f32_i64_u64_f32(float)
@name.dq_f32_i64_u64_f32 = private constant [19 x i8] c"dq_f32_i64_u64_f32\00"
@inputs.dq_f32_i64_u64_f32 = private constant [11 x float] [float 0x0000000000000000, float 0x8000000000000000, float 0xBFE0000000000000, float 0x3FFC000000000000, float 0xBFFC000000000000, float 0x41E65A0BC0000000, float 0xC1E65A0BC0000000, float 0x43DF399B20000000, float 0xC3DF399B20000000, float 0xC3E0000000000000, float 0x40FE240B40000000]
define internal void @test_dq_f32_i64_u64_f32() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [11 x float], ptr @inputs.dq_f32_i64_u64_f32, i64 0, i64 %k
  %x = load float, ptr %p
  %r = call float @dq_f32_i64_u64_f32(float %x)
  %i = call i64 @to_fptosi_float_i64(float %x)
  %e = uitofp i64 %i to float
  %rb = bitcast float %r to i32
  %eb = bitcast float %e to i32
  %ok = icmp eq i32 %rb, %eb
  call void @check(i1 %ok, ptr @name.dq_f32_i64_u64_f32)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 11
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare float @dq_f32_i32_f32(float)
@name.dq_f32_i32_f32 = private constant [15 x i8] c"dq_f32_i32_f32\00"
@inputs.dq_f32_i32_f32 = private constant [12 x float] [float 0x0000000000000000, float 0x8000000000000000, float 0x3FE0000000000000, float 0xBFE0000000000000, float 0x3FFC000000000000, float 0xBFFC000000000000, float 0x40FE240B40000000, float 0xC0F81CD660000000, float 0x41DFFFFFE0000000, float 0xC1E0000000000000, float 0x4170000000000000, float 0xC1D836E200000000]
define internal void @test_dq_f32_i32_f32() {
entry:
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr [12 x float], ptr @inputs.dq_f32_i32_f32, i64 0, i64 %k
  %x = load float, ptr %p
  %r = call float @dq_f32_i32_f32(float %x)
  %i = call i32 @to_fptosi_float_i32(float %x)
  %e = sitofp i32 %i to float
  %rb = bitcast float %r to i32
  %eb = bitcast float %e to i32
  %ok = icmp eq i32 %rb, %eb
  call void @check(i1 %ok, ptr @name.dq_f32_i32_f32)
  %next = add i64 %k, 1
  %more = icmp ult i64 %next, 12
  br i1 %more, label %loop, label %done
done:
  ret void
}

declare float @sse2_shared(float, ptr)
@name.shared_int = private constant [11 x i8] c"shared_int\00"
@name.shared_fp = private constant [10 x i8] c"shared_fp\00"
define internal void @test_shared() {
entry:
  %slot = alloca i32
  %r = call float @sse2_shared(float 0xC0934B0000000000, ptr %slot)
  %i = load i32, ptr %slot
  %int_ok = icmp eq i32 %i, -1234
  call void @check(i1 %int_ok, ptr @name.shared_int)
  %fp_ok = fcmp oeq float %r, 0xC093480000000000
  call void @check(i1 %fp_ok, ptr @name.shared_fp)
  ret void
}

declare float @sse2_blocks(float, i1)
@name.blocks = private constant [7 x i8] c"blocks\00"
define internal void @test_blocks() {
entry:
  %r = call float @sse2_blocks(float 0xC01E000000000000, i1 true)
  %ok = fcmp oeq float %r, 0xC01C000000000000
  call void @check(i1 %ok, ptr @name.blocks)
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  call void @test_sse2_f32_i32_f32()
  call void @test_sse2_f64_i32_f64()
  call void @test_sse2_f32_i32_f64()
  call void @test_sse2_f64_i32_f32()
  call void @test_sse2_nneg()
  call void @test_sse2_f32_i64_f32()
  call void @test_sse2_f32_u32_f32()
  call void @test_shared()
  call void @test_blocks()
  %dq = icmp sgt i32 %argc, 1
  br i1 %dq, label %avx512, label %done
avx512:
  call void @test_dq_f32_i64_f32()
  call void @test_dq_f64_i64_f64()
  call void @test_dq_f32_i64_f64()
  call void @test_dq_f64_i64_f32()
  call void @test_dq_f32_u32_f32()
  call void @test_dq_f64_u32_f64()
  call void @test_dq_f32_i64_u64_f32()
  call void @test_dq_f32_i32_f32()
  br label %done
done:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
