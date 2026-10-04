; Runs the functions of vector_fmuladd_features.ll on operands whose
; products and sums are exact, so that one rounding or two give the same:
; a failed check prints its number, and the exit status counts the failures.
; Generated; each check compares one stored lane with a constant.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"

@ad = global [8 x double] [double 0x3FF8000000000000, double 0xC000000000000000, double 0x400A000000000000, double 0x3FE0000000000000, double 0x4018000000000000, double 0xBFE8000000000000, double 0x4004000000000000, double 0x3FF0000000000000], align 8
@af = global [8 x float] [float 0x3FF8000000000000, float 0xC000000000000000, float 0x400A000000000000, float 0x3FE0000000000000, float 0x4018000000000000, float 0xBFE8000000000000, float 0x4004000000000000, float 0x3FF0000000000000], align 8
@bd = global [8 x double] [double 0x4000000000000000, double 0x4010000000000000, double 0xBFF8000000000000, double 0x4020000000000000, double 0x3FE0000000000000, double 0x4010000000000000, double 0xC000000000000000, double 0x4008000000000000], align 8
@bf = global [8 x float] [float 0x4000000000000000, float 0x4010000000000000, float 0xBFF8000000000000, float 0x4020000000000000, float 0x3FE0000000000000, float 0x4010000000000000, float 0xC000000000000000, float 0x4008000000000000], align 8
@cd = global [8 x double] [double 0x3FD0000000000000, double 0x3FF0000000000000, double 0x4024000000000000, double 0xC008000000000000, double 0x3FF0000000000000, double 0x4000000000000000, double 0x3FE0000000000000, double 0xBFF0000000000000], align 8
@cf = global [8 x float] [float 0x3FD0000000000000, float 0x3FF0000000000000, float 0x4024000000000000, float 0xC008000000000000, float 0x3FF0000000000000, float 0x4000000000000000, float 0x3FE0000000000000, float 0xBFF0000000000000], align 8
@od = global [8 x double] zeroinitializer, align 8
@of = global [8 x float] zeroinitializer, align 8
@n = global [2 x i64] [i64 21, i64 70], align 8
@q = global [2 x i64] zeroinitializer, align 8

declare i32 @printf(ptr, ...)
declare void @v2f64_fma(ptr, ptr, ptr, ptr)
declare void @v4f64_fma(ptr, ptr, ptr, ptr)
declare void @v8f32_fma(ptr, ptr, ptr, ptr)
declare void @v2f64_nofma(ptr, ptr, ptr, ptr)
declare void @v4f64_nofma(ptr, ptr, ptr, ptr)
declare void @v8f32_nofma(ptr, ptr, ptr, ptr)
declare void @v2f64_scalarized_fma(ptr, ptr, ptr, ptr, ptr, ptr)

define i32 @check(i32 %number, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %f = add i32 %failures, 1
  ret i32 %f
pass:
  ret i32 %failures
}

define i32 @main() {
  call void @v2f64_fma(ptr @ad, ptr @bd, ptr @cd, ptr @od)
  %p1 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 0
  %v1 = load double, ptr %p1
  %c1 = fcmp oeq double %v1, 0x400A000000000000
  %f1 = call i32 @check(i32 1, i1 %c1, i32 0)
  %p2 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 1
  %v2 = load double, ptr %p2
  %c2 = fcmp oeq double %v2, 0xC01C000000000000
  %f2 = call i32 @check(i32 2, i1 %c2, i32 %f1)
  call void @v4f64_fma(ptr @ad, ptr @bd, ptr @cd, ptr @od)
  %p3 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 0
  %v3 = load double, ptr %p3
  %c3 = fcmp oeq double %v3, 0x400A000000000000
  %f3 = call i32 @check(i32 3, i1 %c3, i32 %f2)
  %p4 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 1
  %v4 = load double, ptr %p4
  %c4 = fcmp oeq double %v4, 0xC01C000000000000
  %f4 = call i32 @check(i32 4, i1 %c4, i32 %f3)
  %p5 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 2
  %v5 = load double, ptr %p5
  %c5 = fcmp oeq double %v5, 0x4014800000000000
  %f5 = call i32 @check(i32 5, i1 %c5, i32 %f4)
  %p6 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 3
  %v6 = load double, ptr %p6
  %c6 = fcmp oeq double %v6, 0x3FF0000000000000
  %f6 = call i32 @check(i32 6, i1 %c6, i32 %f5)
  call void @v8f32_fma(ptr @af, ptr @bf, ptr @cf, ptr @of)
  %p7 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 0
  %v7 = load float, ptr %p7
  %c7 = fcmp oeq float %v7, 0x400A000000000000
  %f7 = call i32 @check(i32 7, i1 %c7, i32 %f6)
  %p8 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 1
  %v8 = load float, ptr %p8
  %c8 = fcmp oeq float %v8, 0xC01C000000000000
  %f8 = call i32 @check(i32 8, i1 %c8, i32 %f7)
  %p9 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 2
  %v9 = load float, ptr %p9
  %c9 = fcmp oeq float %v9, 0x4014800000000000
  %f9 = call i32 @check(i32 9, i1 %c9, i32 %f8)
  %p10 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 3
  %v10 = load float, ptr %p10
  %c10 = fcmp oeq float %v10, 0x3FF0000000000000
  %f10 = call i32 @check(i32 10, i1 %c10, i32 %f9)
  %p11 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 4
  %v11 = load float, ptr %p11
  %c11 = fcmp oeq float %v11, 0x4010000000000000
  %f11 = call i32 @check(i32 11, i1 %c11, i32 %f10)
  %p12 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 5
  %v12 = load float, ptr %p12
  %c12 = fcmp oeq float %v12, 0xBFF0000000000000
  %f12 = call i32 @check(i32 12, i1 %c12, i32 %f11)
  %p13 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 6
  %v13 = load float, ptr %p13
  %c13 = fcmp oeq float %v13, 0xC012000000000000
  %f13 = call i32 @check(i32 13, i1 %c13, i32 %f12)
  %p14 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 7
  %v14 = load float, ptr %p14
  %c14 = fcmp oeq float %v14, 0x4000000000000000
  %f14 = call i32 @check(i32 14, i1 %c14, i32 %f13)
  call void @v2f64_nofma(ptr @ad, ptr @bd, ptr @cd, ptr @od)
  %p15 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 0
  %v15 = load double, ptr %p15
  %c15 = fcmp oeq double %v15, 0x400A000000000000
  %f15 = call i32 @check(i32 15, i1 %c15, i32 %f14)
  %p16 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 1
  %v16 = load double, ptr %p16
  %c16 = fcmp oeq double %v16, 0xC01C000000000000
  %f16 = call i32 @check(i32 16, i1 %c16, i32 %f15)
  call void @v4f64_nofma(ptr @ad, ptr @bd, ptr @cd, ptr @od)
  %p17 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 0
  %v17 = load double, ptr %p17
  %c17 = fcmp oeq double %v17, 0x400A000000000000
  %f17 = call i32 @check(i32 17, i1 %c17, i32 %f16)
  %p18 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 1
  %v18 = load double, ptr %p18
  %c18 = fcmp oeq double %v18, 0xC01C000000000000
  %f18 = call i32 @check(i32 18, i1 %c18, i32 %f17)
  %p19 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 2
  %v19 = load double, ptr %p19
  %c19 = fcmp oeq double %v19, 0x4014800000000000
  %f19 = call i32 @check(i32 19, i1 %c19, i32 %f18)
  %p20 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 3
  %v20 = load double, ptr %p20
  %c20 = fcmp oeq double %v20, 0x3FF0000000000000
  %f20 = call i32 @check(i32 20, i1 %c20, i32 %f19)
  call void @v8f32_nofma(ptr @af, ptr @bf, ptr @cf, ptr @of)
  %p21 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 0
  %v21 = load float, ptr %p21
  %c21 = fcmp oeq float %v21, 0x400A000000000000
  %f21 = call i32 @check(i32 21, i1 %c21, i32 %f20)
  %p22 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 1
  %v22 = load float, ptr %p22
  %c22 = fcmp oeq float %v22, 0xC01C000000000000
  %f22 = call i32 @check(i32 22, i1 %c22, i32 %f21)
  %p23 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 2
  %v23 = load float, ptr %p23
  %c23 = fcmp oeq float %v23, 0x4014800000000000
  %f23 = call i32 @check(i32 23, i1 %c23, i32 %f22)
  %p24 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 3
  %v24 = load float, ptr %p24
  %c24 = fcmp oeq float %v24, 0x3FF0000000000000
  %f24 = call i32 @check(i32 24, i1 %c24, i32 %f23)
  %p25 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 4
  %v25 = load float, ptr %p25
  %c25 = fcmp oeq float %v25, 0x4010000000000000
  %f25 = call i32 @check(i32 25, i1 %c25, i32 %f24)
  %p26 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 5
  %v26 = load float, ptr %p26
  %c26 = fcmp oeq float %v26, 0xBFF0000000000000
  %f26 = call i32 @check(i32 26, i1 %c26, i32 %f25)
  %p27 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 6
  %v27 = load float, ptr %p27
  %c27 = fcmp oeq float %v27, 0xC012000000000000
  %f27 = call i32 @check(i32 27, i1 %c27, i32 %f26)
  %p28 = getelementptr inbounds [8 x float], ptr @of, i64 0, i64 7
  %v28 = load float, ptr %p28
  %c28 = fcmp oeq float %v28, 0x4000000000000000
  %f28 = call i32 @check(i32 28, i1 %c28, i32 %f27)
  call void @v2f64_scalarized_fma(ptr @ad, ptr @bd, ptr @cd, ptr @od, ptr @n, ptr @q)
  %p29 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 0
  %v29 = load double, ptr %p29
  %c29 = fcmp oeq double %v29, 0x400A000000000000
  %f29 = call i32 @check(i32 29, i1 %c29, i32 %f28)
  %p30 = getelementptr inbounds [8 x double], ptr @od, i64 0, i64 1
  %v30 = load double, ptr %p30
  %c30 = fcmp oeq double %v30, 0xC01C000000000000
  %f30 = call i32 @check(i32 30, i1 %c30, i32 %f29)
  %p31 = getelementptr inbounds [2 x i64], ptr @q, i64 0, i64 0
  %v31 = load i64, ptr %p31
  %c31 = icmp eq i64 %v31, 7
  %f31 = call i32 @check(i32 31, i1 %c31, i32 %f30)
  %p32 = getelementptr inbounds [2 x i64], ptr @q, i64 0, i64 1
  %v32 = load i64, ptr %p32
  %c32 = icmp eq i64 %v32, 10
  %f32 = call i32 @check(i32 32, i1 %c32, i32 %f31)
  ret i32 %f32
}
