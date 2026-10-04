; Runs @nest of lsr_nested_base.ll on four rows of twelve doubles and
; compares every element with the result worked out beforehand: a failed
; check prints its number, and the exit status counts the failures.
; Generated.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"

@row0 = global [12 x double] [double 0x0000000000000000, double 0x3FF0000000000000, double 0x4000000000000000, double 0x4008000000000000, double 0x4010000000000000, double 0x4014000000000000, double 0x4018000000000000, double 0x401C000000000000, double 0x4020000000000000, double 0x4022000000000000, double 0x4024000000000000, double 0x4026000000000000], align 8
@row1 = global [12 x double] [double 0x4059000000000000, double 0x4059400000000000, double 0x4059800000000000, double 0x4059C00000000000, double 0x405A000000000000, double 0x405A400000000000, double 0x405A800000000000, double 0x405AC00000000000, double 0x405B000000000000, double 0x405B400000000000, double 0x405B800000000000, double 0x405BC00000000000], align 8
@row2 = global [12 x double] [double 0x4069000000000000, double 0x4069200000000000, double 0x4069400000000000, double 0x4069600000000000, double 0x4069800000000000, double 0x4069A00000000000, double 0x4069C00000000000, double 0x4069E00000000000, double 0x406A000000000000, double 0x406A200000000000, double 0x406A400000000000, double 0x406A600000000000], align 8
@row3 = global [12 x double] [double 0x4072C00000000000, double 0x4072D00000000000, double 0x4072E00000000000, double 0x4072F00000000000, double 0x4073000000000000, double 0x4073100000000000, double 0x4073200000000000, double 0x4073300000000000, double 0x4073400000000000, double 0x4073500000000000, double 0x4073600000000000, double 0x4073700000000000], align 8
@rows = global [4 x ptr] [ptr @row0, ptr @row1, ptr @row2, ptr @row3], align 8

declare i32 @printf(ptr, ...)
declare void @nest(ptr, i64)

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
  call void @nest(ptr @rows, i64 3)
  %p1 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 0
  %v1 = load double, ptr %p1
  %c1 = fcmp oeq double %v1, 0x4059000000000000
  %f1 = call i32 @check(i32 1, i1 %c1, i32 0)
  %p2 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 1
  %v2 = load double, ptr %p2
  %c2 = fcmp oeq double %v2, 0x4086100000000000
  %f2 = call i32 @check(i32 2, i1 %c2, i32 %f1)
  %p3 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 2
  %v3 = load double, ptr %p3
  %c3 = fcmp oeq double %v3, 0x40B2280000000000
  %f3 = call i32 @check(i32 3, i1 %c3, i32 %f2)
  %p4 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 3
  %v4 = load double, ptr %p4
  %c4 = fcmp oeq double %v4, 0x40D09D4000000000
  %f4 = call i32 @check(i32 4, i1 %c4, i32 %f3)
  %p5 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 4
  %v5 = load double, ptr %p5
  %c5 = fcmp oeq double %v5, 0x40E0048000000000
  %f5 = call i32 @check(i32 5, i1 %c5, i32 %f4)
  %p6 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 5
  %v6 = load double, ptr %p6
  %c6 = fcmp oeq double %v6, 0x40DDF38000000000
  %f6 = call i32 @check(i32 6, i1 %c6, i32 %f5)
  %p7 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 6
  %v7 = load double, ptr %p7
  %c7 = fcmp oeq double %v7, 0x40CA930000000000
  %f7 = call i32 @check(i32 7, i1 %c7, i32 %f6)
  %p8 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 7
  %v8 = load double, ptr %p8
  %c8 = fcmp oeq double %v8, 0x40A2840000000000
  %f8 = call i32 @check(i32 8, i1 %c8, i32 %f7)
  %p9 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 8
  %v9 = load double, ptr %p9
  %c9 = fcmp oeq double %v9, 0x4020000000000000
  %f9 = call i32 @check(i32 9, i1 %c9, i32 %f8)
  %p10 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 9
  %v10 = load double, ptr %p10
  %c10 = fcmp oeq double %v10, 0x4022000000000000
  %f10 = call i32 @check(i32 10, i1 %c10, i32 %f9)
  %p11 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 10
  %v11 = load double, ptr %p11
  %c11 = fcmp oeq double %v11, 0x4024000000000000
  %f11 = call i32 @check(i32 11, i1 %c11, i32 %f10)
  %p12 = getelementptr inbounds [12 x double], ptr @row0, i64 0, i64 11
  %v12 = load double, ptr %p12
  %c12 = fcmp oeq double %v12, 0x4026000000000000
  %f12 = call i32 @check(i32 12, i1 %c12, i32 %f11)
  %p13 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 0
  %v13 = load double, ptr %p13
  %c13 = fcmp oeq double %v13, 0x4059000000000000
  %f13 = call i32 @check(i32 13, i1 %c13, i32 %f12)
  %p14 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 1
  %v14 = load double, ptr %p14
  %c14 = fcmp oeq double %v14, 0x4072E00000000000
  %f14 = call i32 @check(i32 14, i1 %c14, i32 %f13)
  %p15 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 2
  %v15 = load double, ptr %p15
  %c15 = fcmp oeq double %v15, 0x4094800000000000
  %f15 = call i32 @check(i32 15, i1 %c15, i32 %f14)
  %p16 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 3
  %v16 = load double, ptr %p16
  %c16 = fcmp oeq double %v16, 0x40B22E0000000000
  %f16 = call i32 @check(i32 16, i1 %c16, i32 %f15)
  %p17 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 4
  %v17 = load double, ptr %p17
  %c17 = fcmp oeq double %v17, 0x40C2D40000000000
  %f17 = call i32 @check(i32 17, i1 %c17, i32 %f16)
  %p18 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 5
  %v18 = load double, ptr %p18
  %c18 = fcmp oeq double %v18, 0x40C8DA8000000000
  %f18 = call i32 @check(i32 18, i1 %c18, i32 %f17)
  %p19 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 6
  %v19 = load double, ptr %p19
  %c19 = fcmp oeq double %v19, 0x40C2290000000000
  %f19 = call i32 @check(i32 19, i1 %c19, i32 %f18)
  %p20 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 7
  %v20 = load double, ptr %p20
  %c20 = fcmp oeq double %v20, 0x40B0090000000000
  %f20 = call i32 @check(i32 20, i1 %c20, i32 %f19)
  %p21 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 8
  %v21 = load double, ptr %p21
  %c21 = fcmp oeq double %v21, 0x408D200000000000
  %f21 = call i32 @check(i32 21, i1 %c21, i32 %f20)
  %p22 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 9
  %v22 = load double, ptr %p22
  %c22 = fcmp oeq double %v22, 0x405B400000000000
  %f22 = call i32 @check(i32 22, i1 %c22, i32 %f21)
  %p23 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 10
  %v23 = load double, ptr %p23
  %c23 = fcmp oeq double %v23, 0x405B800000000000
  %f23 = call i32 @check(i32 23, i1 %c23, i32 %f22)
  %p24 = getelementptr inbounds [12 x double], ptr @row1, i64 0, i64 11
  %v24 = load double, ptr %p24
  %c24 = fcmp oeq double %v24, 0x405BC00000000000
  %f24 = call i32 @check(i32 24, i1 %c24, i32 %f23)
  %p25 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 0
  %v25 = load double, ptr %p25
  %c25 = fcmp oeq double %v25, 0x4069000000000000
  %f25 = call i32 @check(i32 25, i1 %c25, i32 %f24)
  %p26 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 1
  %v26 = load double, ptr %p26
  %c26 = fcmp oeq double %v26, 0x4069200000000000
  %f26 = call i32 @check(i32 26, i1 %c26, i32 %f25)
  %p27 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 2
  %v27 = load double, ptr %p27
  %c27 = fcmp oeq double %v27, 0x407F800000000000
  %f27 = call i32 @check(i32 27, i1 %c27, i32 %f26)
  %p28 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 3
  %v28 = load double, ptr %p28
  %c28 = fcmp oeq double %v28, 0x4091600000000000
  %f28 = call i32 @check(i32 28, i1 %c28, i32 %f27)
  %p29 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 4
  %v29 = load double, ptr %p29
  %c29 = fcmp oeq double %v29, 0x409FB00000000000
  %f29 = call i32 @check(i32 29, i1 %c29, i32 %f28)
  %p30 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 5
  %v30 = load double, ptr %p30
  %c30 = fcmp oeq double %v30, 0x40A4AA0000000000
  %f30 = call i32 @check(i32 30, i1 %c30, i32 %f29)
  %p31 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 6
  %v31 = load double, ptr %p31
  %c31 = fcmp oeq double %v31, 0x40A4BC0000000000
  %f31 = call i32 @check(i32 31, i1 %c31, i32 %f30)
  %p32 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 7
  %v32 = load double, ptr %p32
  %c32 = fcmp oeq double %v32, 0x40A0020000000000
  %f32 = call i32 @check(i32 32, i1 %c32, i32 %f31)
  %p33 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 8
  %v33 = load double, ptr %p33
  %c33 = fcmp oeq double %v33, 0x4091B00000000000
  %f33 = call i32 @check(i32 33, i1 %c33, i32 %f32)
  %p34 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 9
  %v34 = load double, ptr %p34
  %c34 = fcmp oeq double %v34, 0x4080300000000000
  %f34 = call i32 @check(i32 34, i1 %c34, i32 %f33)
  %p35 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 10
  %v35 = load double, ptr %p35
  %c35 = fcmp oeq double %v35, 0x406A400000000000
  %f35 = call i32 @check(i32 35, i1 %c35, i32 %f34)
  %p36 = getelementptr inbounds [12 x double], ptr @row2, i64 0, i64 11
  %v36 = load double, ptr %p36
  %c36 = fcmp oeq double %v36, 0x406A600000000000
  %f36 = call i32 @check(i32 36, i1 %c36, i32 %f35)
  %p37 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 0
  %v37 = load double, ptr %p37
  %c37 = fcmp oeq double %v37, 0x4072C00000000000
  %f37 = call i32 @check(i32 37, i1 %c37, i32 %f36)
  %p38 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 1
  %v38 = load double, ptr %p38
  %c38 = fcmp oeq double %v38, 0x4072D00000000000
  %f38 = call i32 @check(i32 38, i1 %c38, i32 %f37)
  %p39 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 2
  %v39 = load double, ptr %p39
  %c39 = fcmp oeq double %v39, 0x4072E00000000000
  %f39 = call i32 @check(i32 39, i1 %c39, i32 %f38)
  %p40 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 3
  %v40 = load double, ptr %p40
  %c40 = fcmp oeq double %v40, 0x4072F00000000000
  %f40 = call i32 @check(i32 40, i1 %c40, i32 %f39)
  %p41 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 4
  %v41 = load double, ptr %p41
  %c41 = fcmp oeq double %v41, 0x4073000000000000
  %f41 = call i32 @check(i32 41, i1 %c41, i32 %f40)
  %p42 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 5
  %v42 = load double, ptr %p42
  %c42 = fcmp oeq double %v42, 0x4073100000000000
  %f42 = call i32 @check(i32 42, i1 %c42, i32 %f41)
  %p43 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 6
  %v43 = load double, ptr %p43
  %c43 = fcmp oeq double %v43, 0x4073200000000000
  %f43 = call i32 @check(i32 43, i1 %c43, i32 %f42)
  %p44 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 7
  %v44 = load double, ptr %p44
  %c44 = fcmp oeq double %v44, 0x4073300000000000
  %f44 = call i32 @check(i32 44, i1 %c44, i32 %f43)
  %p45 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 8
  %v45 = load double, ptr %p45
  %c45 = fcmp oeq double %v45, 0x4073400000000000
  %f45 = call i32 @check(i32 45, i1 %c45, i32 %f44)
  %p46 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 9
  %v46 = load double, ptr %p46
  %c46 = fcmp oeq double %v46, 0x4073500000000000
  %f46 = call i32 @check(i32 46, i1 %c46, i32 %f45)
  %p47 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 10
  %v47 = load double, ptr %p47
  %c47 = fcmp oeq double %v47, 0x4073600000000000
  %f47 = call i32 @check(i32 47, i1 %c47, i32 %f46)
  %p48 = getelementptr inbounds [12 x double], ptr @row3, i64 0, i64 11
  %v48 = load double, ptr %p48
  %c48 = fcmp oeq double %v48, 0x4073700000000000
  %f48 = call i32 @check(i32 48, i1 %c48, i32 %f47)
  ret i32 %f48
}
