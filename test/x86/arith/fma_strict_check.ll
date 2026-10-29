; The checker of fma_strict.ll: x * x - round(x * x) for x = 1 + 2^-30
; (double) and 1 + 2^-12 (float), which is 2^-60 and 2^-24 fused and 0 with
; the product rounded first; alternate lanes negate a factor and the addend.
; The functions for FMA3 run with an argument, where the CPU has it. The
; exit status is the number of failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare double @fma_f64(double, double, double)
declare float @fma_f32(float, float, float)
declare double @fma_f64_fma(double, double, double)
declare float @fma_f32_fma(float, float, float)
declare double @fma_negated_fma(double, double, double)
declare void @fma_v2f64(ptr, ptr, ptr, ptr)
declare void @fma_v4f32(ptr, ptr, ptr, ptr)
declare void @fma_v4f64(ptr, ptr, ptr, ptr)
declare void @fma_v2f64_fma(ptr, ptr, ptr, ptr)
declare void @fma_v4f32_fma(ptr, ptr, ptr, ptr)
declare void @fma_v4f64_fma(ptr, ptr, ptr, ptr)
declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

@a2 = private constant [2 x double] [double 0x3FF0000000400000, double 0xBFF0000000400000]
@b2 = private constant [2 x double] [double 0x3FF0000000400000, double 0x3FF0000000400000]
@c2 = private constant [2 x double] [double 0xBFF0000000800000, double 0x3FF0000000800000]
@e2 = private constant [2 x double] [double 0x3C30000000000000, double 0xBC30000000000000]
@a4 = private constant [4 x double] [double 0x3FF0000000400000, double 0xBFF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000400000]
@b4 = private constant [4 x double] [double 0x3FF0000000400000, double 0x3FF0000000400000, double 0x3FF0000000400000, double 0x3FF0000000400000]
@c4 = private constant [4 x double] [double 0xBFF0000000800000, double 0x3FF0000000800000, double 0xBFF0000000800000, double 0x3FF0000000800000]
@e4 = private constant [4 x double] [double 0x3C30000000000000, double 0xBC30000000000000, double 0x3C30000000000000, double 0xBC30000000000000]
@af = private constant [4 x float] [float 0x3FF0010000000000, float 0xBFF0010000000000, float 0x3FF0010000000000, float 0xBFF0010000000000]
@bf = private constant [4 x float] [float 0x3FF0010000000000, float 0x3FF0010000000000, float 0x3FF0010000000000, float 0x3FF0010000000000]
@cf = private constant [4 x float] [float 0xBFF0020000000000, float 0x3FF0020000000000, float 0xBFF0020000000000, float 0x3FF0020000000000]
@ef = private constant [4 x float] [float 0x3E70000000000000, float 0xBE70000000000000, float 0x3E70000000000000, float 0xBE70000000000000]
@n_fma_f64 = private constant [8 x i8] c"fma_f64\00"
@n_fma_f32 = private constant [8 x i8] c"fma_f32\00"
@n_fma_v2f64 = private constant [10 x i8] c"fma_v2f64\00"
@n_fma_v4f32 = private constant [10 x i8] c"fma_v4f32\00"
@n_fma_v4f64 = private constant [10 x i8] c"fma_v4f64\00"
@n_fma_f64_fma = private constant [12 x i8] c"fma_f64_fma\00"
@n_fma_f32_fma = private constant [12 x i8] c"fma_f32_fma\00"
@n_fma_negated_fma = private constant [16 x i8] c"fma_negated_fma\00"
@n_fma_v2f64_fma = private constant [14 x i8] c"fma_v2f64_fma\00"
@n_fma_v4f32_fma = private constant [14 x i8] c"fma_v4f32_fma\00"
@n_fma_v4f64_fma = private constant [14 x i8] c"fma_v4f64_fma\00"

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %out = alloca [4 x double], align 32
  %fma_f64.r = call double @fma_f64(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %fma_f64.bits = bitcast double %fma_f64.r to i64
  %fma_f64.ok = icmp eq i64 %fma_f64.bits, 4336966441157787648
  %fma_f64.f = call i32 @check(i1 %fma_f64.ok, ptr @n_fma_f64)
  %fma_f32.r = call float @fma_f32(float 0x3FF0010000000000, float 0x3FF0010000000000, float 0xBFF0020000000000)
  %fma_f32.bits = bitcast float %fma_f32.r to i32
  %fma_f32.ok = icmp eq i32 %fma_f32.bits, 864026624
  %fma_f32.f = call i32 @check(i1 %fma_f32.ok, ptr @n_fma_f32)
  call void @fma_v2f64(ptr %out, ptr @a2, ptr @b2, ptr @c2)
  %fma_v2f64.cmp = call i32 @memcmp(ptr %out, ptr @e2, i64 16)
  %fma_v2f64.ok = icmp eq i32 %fma_v2f64.cmp, 0
  %fma_v2f64.f = call i32 @check(i1 %fma_v2f64.ok, ptr @n_fma_v2f64)
  call void @fma_v4f32(ptr %out, ptr @af, ptr @bf, ptr @cf)
  %fma_v4f32.cmp = call i32 @memcmp(ptr %out, ptr @ef, i64 16)
  %fma_v4f32.ok = icmp eq i32 %fma_v4f32.cmp, 0
  %fma_v4f32.f = call i32 @check(i1 %fma_v4f32.ok, ptr @n_fma_v4f32)
  call void @fma_v4f64(ptr %out, ptr @a4, ptr @b4, ptr @c4)
  %fma_v4f64.cmp = call i32 @memcmp(ptr %out, ptr @e4, i64 32)
  %fma_v4f64.ok = icmp eq i32 %fma_v4f64.cmp, 0
  %fma_v4f64.f = call i32 @check(i1 %fma_v4f64.ok, ptr @n_fma_v4f64)
  %sum.0 = add i32 0, %fma_f64.f
  %sum.1 = add i32 %sum.0, %fma_f32.f
  %sum.2 = add i32 %sum.1, %fma_v2f64.f
  %sum.3 = add i32 %sum.2, %fma_v4f32.f
  %sum.4 = add i32 %sum.3, %fma_v4f64.f
  %with_fma = icmp sgt i32 %argc, 1
  br i1 %with_fma, label %fma, label %done
fma:
  %fma_f64_fma.r = call double @fma_f64_fma(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %fma_f64_fma.bits = bitcast double %fma_f64_fma.r to i64
  %fma_f64_fma.ok = icmp eq i64 %fma_f64_fma.bits, 4336966441157787648
  %fma_f64_fma.f = call i32 @check(i1 %fma_f64_fma.ok, ptr @n_fma_f64_fma)
  %fma_f32_fma.r = call float @fma_f32_fma(float 0x3FF0010000000000, float 0x3FF0010000000000, float 0xBFF0020000000000)
  %fma_f32_fma.bits = bitcast float %fma_f32_fma.r to i32
  %fma_f32_fma.ok = icmp eq i32 %fma_f32_fma.bits, 864026624
  %fma_f32_fma.f = call i32 @check(i1 %fma_f32_fma.ok, ptr @n_fma_f32_fma)
  %fma_negated_fma.r = call double @fma_negated_fma(double 0x3FF0000000400000, double 0x3FF0000000400000, double 0xBFF0000000800000)
  %fma_negated_fma.bits = bitcast double %fma_negated_fma.r to i64
  %fma_negated_fma.ok = icmp eq i64 %fma_negated_fma.bits, -4886405595696988160
  %fma_negated_fma.f = call i32 @check(i1 %fma_negated_fma.ok, ptr @n_fma_negated_fma)
  call void @fma_v2f64_fma(ptr %out, ptr @a2, ptr @b2, ptr @c2)
  %fma_v2f64_fma.cmp = call i32 @memcmp(ptr %out, ptr @e2, i64 16)
  %fma_v2f64_fma.ok = icmp eq i32 %fma_v2f64_fma.cmp, 0
  %fma_v2f64_fma.f = call i32 @check(i1 %fma_v2f64_fma.ok, ptr @n_fma_v2f64_fma)
  call void @fma_v4f32_fma(ptr %out, ptr @af, ptr @bf, ptr @cf)
  %fma_v4f32_fma.cmp = call i32 @memcmp(ptr %out, ptr @ef, i64 16)
  %fma_v4f32_fma.ok = icmp eq i32 %fma_v4f32_fma.cmp, 0
  %fma_v4f32_fma.f = call i32 @check(i1 %fma_v4f32_fma.ok, ptr @n_fma_v4f32_fma)
  call void @fma_v4f64_fma(ptr %out, ptr @a4, ptr @b4, ptr @c4)
  %fma_v4f64_fma.cmp = call i32 @memcmp(ptr %out, ptr @e4, i64 32)
  %fma_v4f64_fma.ok = icmp eq i32 %fma_v4f64_fma.cmp, 0
  %fma_v4f64_fma.f = call i32 @check(i1 %fma_v4f64_fma.ok, ptr @n_fma_v4f64_fma)
  %sum_fma.0 = add i32 %sum.4, %fma_f64_fma.f
  %sum_fma.1 = add i32 %sum_fma.0, %fma_f32_fma.f
  %sum_fma.2 = add i32 %sum_fma.1, %fma_negated_fma.f
  %sum_fma.3 = add i32 %sum_fma.2, %fma_v2f64_fma.f
  %sum_fma.4 = add i32 %sum_fma.3, %fma_v4f32_fma.f
  %sum_fma.5 = add i32 %sum_fma.4, %fma_v4f64_fma.f
  br label %done
done:
  %failures = phi i32 [ %sum.4, %entry ], [ %sum_fma.5, %fma ]
  ret i32 %failures
}
