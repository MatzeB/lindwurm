; Runs the functions of vector_lane_intrinsics.ll on inputs whose results
; are exact, against results worked out beforehand: a failed check prints
; its number, and the exit status counts the failures.
; Generated; each check compares one stored lane with a constant.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"

@da = global [4 x double] [double 0x3FF8000000000000, double 0xC000000000000000, double 0x400A000000000000, double 0x3FE0000000000000], align 8
@db = global [4 x double] [double 0x4000000000000000, double 0x4010000000000000, double 0xBFF8000000000000, double 0x4020000000000000], align 8
@dc = global [4 x double] [double 0x3FD0000000000000, double 0x3FF0000000000000, double 0x4024000000000000, double 0xC008000000000000], align 8
@dout = global [4 x double] zeroinitializer, align 8
@fa = global [8 x float] [float 0x3FF8000000000000, float 0xC000000000000000, float 0x400A000000000000, float 0x3FE0000000000000, float 0x4018000000000000, float 0xBFE8000000000000, float 0x4004000000000000, float 0x3FF0000000000000], align 8
@fb = global [8 x float] [float 0x4000000000000000, float 0x4010000000000000, float 0xBFF8000000000000, float 0x4020000000000000, float 0x3FE0000000000000, float 0x4010000000000000, float 0xC000000000000000, float 0x4008000000000000], align 8
@fc = global [8 x float] [float 0x3FD0000000000000, float 0x3FF0000000000000, float 0x4024000000000000, float 0xC008000000000000, float 0x3FF0000000000000, float 0x4000000000000000, float 0x3FE0000000000000, float 0xBFF0000000000000], align 8
@fout = global [8 x float] zeroinitializer, align 8
@n2 = global [2 x i64] [i64 100, i64 -1], align 8
@d2 = global [2 x i64] zeroinitializer, align 8
@dout2 = global [2 x double] zeroinitializer, align 8
@ia = global [8 x i32] [i32 5, i32 -7, i32 0, i32 2147483647, i32 -2147483648, i32 13, i32 -1, i32 42], align 8
@ib = global [8 x i32] [i32 -3, i32 -9, i32 0, i32 -1, i32 1, i32 13, i32 1, i32 41], align 8
@iout = global [8 x i32] zeroinitializer, align 8
@iout2 = global [8 x i32] zeroinitializer, align 8
@la = global [4 x i64] [i64 5, i64 -7, i64 1099511627776, i64 3], align 8
@lb = global [4 x i64] [i64 -3, i64 9, i64 2199023255552, i64 3], align 8
@lout = global [4 x i64] zeroinitializer, align 8
@sout = global [4 x i32] zeroinitializer, align 8
@rout = global [4 x i32] zeroinitializer, align 8
@aout = global [8 x i32] zeroinitializer, align 8
@sq = global [4 x double] [double 0x4010000000000000, double 0x3FD0000000000000, double 0x4062000000000000, double 0x3FF0000000000000], align 8
@qout = global [4 x double] zeroinitializer, align 8

declare i32 @printf(ptr, ...)
declare void @fmuladd_v4f64(ptr, ptr, ptr, ptr)
declare void @fmuladd_v8f32(ptr, ptr, ptr, ptr)
declare void @fmuladd_v2f64_scalarized(ptr, ptr, ptr, ptr, ptr, ptr)
declare void @smax_v8i32(ptr, ptr, ptr)
declare void @umax_v8i32(ptr, ptr, ptr)
declare void @umin_v4i64(ptr, ptr, ptr)
declare void @smin_v4i32_constant(ptr, ptr)
declare void @bitreverse_v4i32(ptr, ptr)
declare void @abs_v8i32(ptr, ptr)
declare void @sqrt_v4f64(ptr, ptr)
declare i32 @reduce_smax_v8i32(ptr)
declare i64 @reduce_umin_v4i64(ptr)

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
  call void @fmuladd_v4f64(ptr @da, ptr @db, ptr @dc, ptr @dout)
  %p1 = getelementptr inbounds [4 x double], ptr @dout, i64 0, i64 0
  %v1 = load double, ptr %p1
  %c1 = fcmp oeq double %v1, 0x400A000000000000
  %f1 = call i32 @check(i32 1, i1 %c1, i32 0)
  %p2 = getelementptr inbounds [4 x double], ptr @dout, i64 0, i64 1
  %v2 = load double, ptr %p2
  %c2 = fcmp oeq double %v2, 0xC01C000000000000
  %f2 = call i32 @check(i32 2, i1 %c2, i32 %f1)
  %p3 = getelementptr inbounds [4 x double], ptr @dout, i64 0, i64 2
  %v3 = load double, ptr %p3
  %c3 = fcmp oeq double %v3, 0x4014800000000000
  %f3 = call i32 @check(i32 3, i1 %c3, i32 %f2)
  %p4 = getelementptr inbounds [4 x double], ptr @dout, i64 0, i64 3
  %v4 = load double, ptr %p4
  %c4 = fcmp oeq double %v4, 0x3FF0000000000000
  %f4 = call i32 @check(i32 4, i1 %c4, i32 %f3)
  call void @fmuladd_v8f32(ptr @fa, ptr @fb, ptr @fc, ptr @fout)
  %p5 = getelementptr inbounds [8 x float], ptr @fout, i64 0, i64 0
  %v5 = load float, ptr %p5
  %c5 = fcmp oeq float %v5, 0x400A000000000000
  %f5 = call i32 @check(i32 5, i1 %c5, i32 %f4)
  %p6 = getelementptr inbounds [8 x float], ptr @fout, i64 0, i64 1
  %v6 = load float, ptr %p6
  %c6 = fcmp oeq float %v6, 0xC01C000000000000
  %f6 = call i32 @check(i32 6, i1 %c6, i32 %f5)
  %p7 = getelementptr inbounds [8 x float], ptr @fout, i64 0, i64 2
  %v7 = load float, ptr %p7
  %c7 = fcmp oeq float %v7, 0x4014800000000000
  %f7 = call i32 @check(i32 7, i1 %c7, i32 %f6)
  %p8 = getelementptr inbounds [8 x float], ptr @fout, i64 0, i64 3
  %v8 = load float, ptr %p8
  %c8 = fcmp oeq float %v8, 0x3FF0000000000000
  %f8 = call i32 @check(i32 8, i1 %c8, i32 %f7)
  %p9 = getelementptr inbounds [8 x float], ptr @fout, i64 0, i64 4
  %v9 = load float, ptr %p9
  %c9 = fcmp oeq float %v9, 0x4010000000000000
  %f9 = call i32 @check(i32 9, i1 %c9, i32 %f8)
  %p10 = getelementptr inbounds [8 x float], ptr @fout, i64 0, i64 5
  %v10 = load float, ptr %p10
  %c10 = fcmp oeq float %v10, 0xBFF0000000000000
  %f10 = call i32 @check(i32 10, i1 %c10, i32 %f9)
  %p11 = getelementptr inbounds [8 x float], ptr @fout, i64 0, i64 6
  %v11 = load float, ptr %p11
  %c11 = fcmp oeq float %v11, 0xC012000000000000
  %f11 = call i32 @check(i32 11, i1 %c11, i32 %f10)
  %p12 = getelementptr inbounds [8 x float], ptr @fout, i64 0, i64 7
  %v12 = load float, ptr %p12
  %c12 = fcmp oeq float %v12, 0x4000000000000000
  %f12 = call i32 @check(i32 12, i1 %c12, i32 %f11)
  call void @fmuladd_v2f64_scalarized(ptr @da, ptr @db, ptr @dc, ptr @dout2, ptr @n2, ptr @d2)
  %p13 = getelementptr inbounds [2 x double], ptr @dout2, i64 0, i64 0
  %v13 = load double, ptr %p13
  %c13 = fcmp oeq double %v13, 0x400A000000000000
  %f13 = call i32 @check(i32 13, i1 %c13, i32 %f12)
  %p14 = getelementptr inbounds [2 x double], ptr @dout2, i64 0, i64 1
  %v14 = load double, ptr %p14
  %c14 = fcmp oeq double %v14, 0xC01C000000000000
  %f14 = call i32 @check(i32 14, i1 %c14, i32 %f13)
  %p15 = getelementptr inbounds [2 x i64], ptr @d2, i64 0, i64 0
  %v15 = load i64, ptr %p15
  %c15 = icmp eq i64 %v15, 33
  %f15 = call i32 @check(i32 15, i1 %c15, i32 %f14)
  %p16 = getelementptr inbounds [2 x i64], ptr @d2, i64 0, i64 1
  %v16 = load i64, ptr %p16
  %c16 = icmp eq i64 %v16, 2635249153387078802
  %f16 = call i32 @check(i32 16, i1 %c16, i32 %f15)
  call void @smax_v8i32(ptr @ia, ptr @ib, ptr @iout)
  %p17 = getelementptr inbounds [8 x i32], ptr @iout, i64 0, i64 0
  %v17 = load i32, ptr %p17
  %c17 = icmp eq i32 %v17, 5
  %f17 = call i32 @check(i32 17, i1 %c17, i32 %f16)
  %p18 = getelementptr inbounds [8 x i32], ptr @iout, i64 0, i64 1
  %v18 = load i32, ptr %p18
  %c18 = icmp eq i32 %v18, -7
  %f18 = call i32 @check(i32 18, i1 %c18, i32 %f17)
  %p19 = getelementptr inbounds [8 x i32], ptr @iout, i64 0, i64 2
  %v19 = load i32, ptr %p19
  %c19 = icmp eq i32 %v19, 0
  %f19 = call i32 @check(i32 19, i1 %c19, i32 %f18)
  %p20 = getelementptr inbounds [8 x i32], ptr @iout, i64 0, i64 3
  %v20 = load i32, ptr %p20
  %c20 = icmp eq i32 %v20, 2147483647
  %f20 = call i32 @check(i32 20, i1 %c20, i32 %f19)
  %p21 = getelementptr inbounds [8 x i32], ptr @iout, i64 0, i64 4
  %v21 = load i32, ptr %p21
  %c21 = icmp eq i32 %v21, 1
  %f21 = call i32 @check(i32 21, i1 %c21, i32 %f20)
  %p22 = getelementptr inbounds [8 x i32], ptr @iout, i64 0, i64 5
  %v22 = load i32, ptr %p22
  %c22 = icmp eq i32 %v22, 13
  %f22 = call i32 @check(i32 22, i1 %c22, i32 %f21)
  %p23 = getelementptr inbounds [8 x i32], ptr @iout, i64 0, i64 6
  %v23 = load i32, ptr %p23
  %c23 = icmp eq i32 %v23, 1
  %f23 = call i32 @check(i32 23, i1 %c23, i32 %f22)
  %p24 = getelementptr inbounds [8 x i32], ptr @iout, i64 0, i64 7
  %v24 = load i32, ptr %p24
  %c24 = icmp eq i32 %v24, 42
  %f24 = call i32 @check(i32 24, i1 %c24, i32 %f23)
  call void @umax_v8i32(ptr @ia, ptr @ib, ptr @iout2)
  %p25 = getelementptr inbounds [8 x i32], ptr @iout2, i64 0, i64 0
  %v25 = load i32, ptr %p25
  %c25 = icmp eq i32 %v25, -3
  %f25 = call i32 @check(i32 25, i1 %c25, i32 %f24)
  %p26 = getelementptr inbounds [8 x i32], ptr @iout2, i64 0, i64 1
  %v26 = load i32, ptr %p26
  %c26 = icmp eq i32 %v26, -7
  %f26 = call i32 @check(i32 26, i1 %c26, i32 %f25)
  %p27 = getelementptr inbounds [8 x i32], ptr @iout2, i64 0, i64 2
  %v27 = load i32, ptr %p27
  %c27 = icmp eq i32 %v27, 0
  %f27 = call i32 @check(i32 27, i1 %c27, i32 %f26)
  %p28 = getelementptr inbounds [8 x i32], ptr @iout2, i64 0, i64 3
  %v28 = load i32, ptr %p28
  %c28 = icmp eq i32 %v28, -1
  %f28 = call i32 @check(i32 28, i1 %c28, i32 %f27)
  %p29 = getelementptr inbounds [8 x i32], ptr @iout2, i64 0, i64 4
  %v29 = load i32, ptr %p29
  %c29 = icmp eq i32 %v29, -2147483648
  %f29 = call i32 @check(i32 29, i1 %c29, i32 %f28)
  %p30 = getelementptr inbounds [8 x i32], ptr @iout2, i64 0, i64 5
  %v30 = load i32, ptr %p30
  %c30 = icmp eq i32 %v30, 13
  %f30 = call i32 @check(i32 30, i1 %c30, i32 %f29)
  %p31 = getelementptr inbounds [8 x i32], ptr @iout2, i64 0, i64 6
  %v31 = load i32, ptr %p31
  %c31 = icmp eq i32 %v31, -1
  %f31 = call i32 @check(i32 31, i1 %c31, i32 %f30)
  %p32 = getelementptr inbounds [8 x i32], ptr @iout2, i64 0, i64 7
  %v32 = load i32, ptr %p32
  %c32 = icmp eq i32 %v32, 42
  %f32 = call i32 @check(i32 32, i1 %c32, i32 %f31)
  call void @umin_v4i64(ptr @la, ptr @lb, ptr @lout)
  %p33 = getelementptr inbounds [4 x i64], ptr @lout, i64 0, i64 0
  %v33 = load i64, ptr %p33
  %c33 = icmp eq i64 %v33, 5
  %f33 = call i32 @check(i32 33, i1 %c33, i32 %f32)
  %p34 = getelementptr inbounds [4 x i64], ptr @lout, i64 0, i64 1
  %v34 = load i64, ptr %p34
  %c34 = icmp eq i64 %v34, 9
  %f34 = call i32 @check(i32 34, i1 %c34, i32 %f33)
  %p35 = getelementptr inbounds [4 x i64], ptr @lout, i64 0, i64 2
  %v35 = load i64, ptr %p35
  %c35 = icmp eq i64 %v35, 1099511627776
  %f35 = call i32 @check(i32 35, i1 %c35, i32 %f34)
  %p36 = getelementptr inbounds [4 x i64], ptr @lout, i64 0, i64 3
  %v36 = load i64, ptr %p36
  %c36 = icmp eq i64 %v36, 3
  %f36 = call i32 @check(i32 36, i1 %c36, i32 %f35)
  call void @smin_v4i32_constant(ptr @ia, ptr @sout)
  %p37 = getelementptr inbounds [4 x i32], ptr @sout, i64 0, i64 0
  %v37 = load i32, ptr %p37
  %c37 = icmp eq i32 %v37, 0
  %f37 = call i32 @check(i32 37, i1 %c37, i32 %f36)
  %p38 = getelementptr inbounds [4 x i32], ptr @sout, i64 0, i64 1
  %v38 = load i32, ptr %p38
  %c38 = icmp eq i32 %v38, -7
  %f38 = call i32 @check(i32 38, i1 %c38, i32 %f37)
  %p39 = getelementptr inbounds [4 x i32], ptr @sout, i64 0, i64 2
  %v39 = load i32, ptr %p39
  %c39 = icmp eq i32 %v39, 0
  %f39 = call i32 @check(i32 39, i1 %c39, i32 %f38)
  %p40 = getelementptr inbounds [4 x i32], ptr @sout, i64 0, i64 3
  %v40 = load i32, ptr %p40
  %c40 = icmp eq i32 %v40, 7
  %f40 = call i32 @check(i32 40, i1 %c40, i32 %f39)
  call void @bitreverse_v4i32(ptr @ia, ptr @rout)
  %p41 = getelementptr inbounds [4 x i32], ptr @rout, i64 0, i64 0
  %v41 = load i32, ptr %p41
  %c41 = icmp eq i32 %v41, -1610612736
  %f41 = call i32 @check(i32 41, i1 %c41, i32 %f40)
  %p42 = getelementptr inbounds [4 x i32], ptr @rout, i64 0, i64 1
  %v42 = load i32, ptr %p42
  %c42 = icmp eq i32 %v42, -1610612737
  %f42 = call i32 @check(i32 42, i1 %c42, i32 %f41)
  %p43 = getelementptr inbounds [4 x i32], ptr @rout, i64 0, i64 2
  %v43 = load i32, ptr %p43
  %c43 = icmp eq i32 %v43, 0
  %f43 = call i32 @check(i32 43, i1 %c43, i32 %f42)
  %p44 = getelementptr inbounds [4 x i32], ptr @rout, i64 0, i64 3
  %v44 = load i32, ptr %p44
  %c44 = icmp eq i32 %v44, -2
  %f44 = call i32 @check(i32 44, i1 %c44, i32 %f43)
  call void @abs_v8i32(ptr @ia, ptr @aout)
  %p45 = getelementptr inbounds [8 x i32], ptr @aout, i64 0, i64 0
  %v45 = load i32, ptr %p45
  %c45 = icmp eq i32 %v45, 5
  %f45 = call i32 @check(i32 45, i1 %c45, i32 %f44)
  %p46 = getelementptr inbounds [8 x i32], ptr @aout, i64 0, i64 1
  %v46 = load i32, ptr %p46
  %c46 = icmp eq i32 %v46, 7
  %f46 = call i32 @check(i32 46, i1 %c46, i32 %f45)
  %p47 = getelementptr inbounds [8 x i32], ptr @aout, i64 0, i64 2
  %v47 = load i32, ptr %p47
  %c47 = icmp eq i32 %v47, 0
  %f47 = call i32 @check(i32 47, i1 %c47, i32 %f46)
  %p48 = getelementptr inbounds [8 x i32], ptr @aout, i64 0, i64 3
  %v48 = load i32, ptr %p48
  %c48 = icmp eq i32 %v48, 2147483647
  %f48 = call i32 @check(i32 48, i1 %c48, i32 %f47)
  %p49 = getelementptr inbounds [8 x i32], ptr @aout, i64 0, i64 4
  %v49 = load i32, ptr %p49
  %c49 = icmp eq i32 %v49, -2147483648
  %f49 = call i32 @check(i32 49, i1 %c49, i32 %f48)
  %p50 = getelementptr inbounds [8 x i32], ptr @aout, i64 0, i64 5
  %v50 = load i32, ptr %p50
  %c50 = icmp eq i32 %v50, 13
  %f50 = call i32 @check(i32 50, i1 %c50, i32 %f49)
  %p51 = getelementptr inbounds [8 x i32], ptr @aout, i64 0, i64 6
  %v51 = load i32, ptr %p51
  %c51 = icmp eq i32 %v51, 1
  %f51 = call i32 @check(i32 51, i1 %c51, i32 %f50)
  %p52 = getelementptr inbounds [8 x i32], ptr @aout, i64 0, i64 7
  %v52 = load i32, ptr %p52
  %c52 = icmp eq i32 %v52, 42
  %f52 = call i32 @check(i32 52, i1 %c52, i32 %f51)
  call void @sqrt_v4f64(ptr @sq, ptr @qout)
  %p53 = getelementptr inbounds [4 x double], ptr @qout, i64 0, i64 0
  %v53 = load double, ptr %p53
  %c53 = fcmp oeq double %v53, 0x4000000000000000
  %f53 = call i32 @check(i32 53, i1 %c53, i32 %f52)
  %p54 = getelementptr inbounds [4 x double], ptr @qout, i64 0, i64 1
  %v54 = load double, ptr %p54
  %c54 = fcmp oeq double %v54, 0x3FE0000000000000
  %f54 = call i32 @check(i32 54, i1 %c54, i32 %f53)
  %p55 = getelementptr inbounds [4 x double], ptr @qout, i64 0, i64 2
  %v55 = load double, ptr %p55
  %c55 = fcmp oeq double %v55, 0x4028000000000000
  %f55 = call i32 @check(i32 55, i1 %c55, i32 %f54)
  %p56 = getelementptr inbounds [4 x double], ptr @qout, i64 0, i64 3
  %v56 = load double, ptr %p56
  %c56 = fcmp oeq double %v56, 0x3FF0000000000000
  %f56 = call i32 @check(i32 56, i1 %c56, i32 %f55)
  %v57 = call i32 @reduce_smax_v8i32(ptr @ia)
  %c57 = icmp eq i32 %v57, 2147483647
  %f57 = call i32 @check(i32 57, i1 %c57, i32 %f56)
  %v58 = call i64 @reduce_umin_v4i64(ptr @la)
  %c58 = icmp eq i64 %v58, 3
  %f58 = call i32 @check(i32 58, i1 %c58, i32 %f57)
  ret i32 %f58
}
