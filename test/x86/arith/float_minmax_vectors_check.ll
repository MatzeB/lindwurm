; Execution checker for float_minmax_vectors.ll: each lane of each vector
; form against the scalar intrinsic of the same lanes, which
; float_minmax_check.ll checks, over zeros of both signs, numbers,
; infinities, a subnormal and quiet and signaling NaNs. A NaN result may
; be any NaN. Where maxnum or minnum, nsz or a reduction leave the zero
; open, either zero is right. With nnan the lanes hold no NaN.
; A failed function prints its name; main returns the failures.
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

@values_f32 = internal constant [11 x i32] [i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 2139095041]

; Whether %got is %expected, or a NaN where %expected is one, or any zero
; where %expected is a zero and %any_zero is set.
define internal i1 @same_f32(float %got, float %expected, i1 %any_zero) {
  %e_nan = fcmp uno float %expected, %expected
  %g_nan = fcmp uno float %got, %got
  %gi = bitcast float %got to i32
  %ei = bitcast float %expected to i32
  %equal = icmp eq i32 %gi, %ei
  %e_zero = fcmp oeq float %expected, 0.0
  %g_zero = fcmp oeq float %got, 0.0
  %zeros = and i1 %e_zero, %g_zero
  %open = and i1 %zeros, %any_zero
  %fine = or i1 %equal, %open
  %result = select i1 %e_nan, i1 %g_nan, i1 %fine
  ret i1 %result
}

define internal float @value_f32(i32 %index, i32 %count) {
  %k = urem i32 %index, %count
  %p = getelementptr [11 x i32], ptr @values_f32, i32 0, i32 %k
  %bits = load i32, ptr %p
  %v = bitcast i32 %bits to float
  ret float %v
}
@values_f64 = internal constant [11 x i64] [i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13830554455654793216, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 9218868437227405313]

; Whether %got is %expected, or a NaN where %expected is one, or any zero
; where %expected is a zero and %any_zero is set.
define internal i1 @same_f64(double %got, double %expected, i1 %any_zero) {
  %e_nan = fcmp uno double %expected, %expected
  %g_nan = fcmp uno double %got, %got
  %gi = bitcast double %got to i64
  %ei = bitcast double %expected to i64
  %equal = icmp eq i64 %gi, %ei
  %e_zero = fcmp oeq double %expected, 0.0
  %g_zero = fcmp oeq double %got, 0.0
  %zeros = and i1 %e_zero, %g_zero
  %open = and i1 %zeros, %any_zero
  %fine = or i1 %equal, %open
  %result = select i1 %e_nan, i1 %g_nan, i1 %fine
  ret i1 %result
}

define internal double @value_f64(i32 %index, i32 %count) {
  %k = urem i32 %index, %count
  %p = getelementptr [11 x i64], ptr @values_f64, i32 0, i32 %k
  %bits = load i64, ptr %p
  %v = bitcast i64 %bits to double
  ret double %v
}
@name_1 = private constant [13 x i8] c"maxnum_v4f32\00"
@name_2 = private constant [18 x i8] c"maxnum_v4f32_fast\00"
@name_3 = private constant [18 x i8] c"maxnum_v4f32_nnan\00"
@name_4 = private constant [13 x i8] c"maxnum_v2f64\00"
@name_5 = private constant [18 x i8] c"maxnum_v2f64_fast\00"
@name_6 = private constant [18 x i8] c"maxnum_v2f64_nnan\00"
@name_7 = private constant [13 x i8] c"maxnum_v8f32\00"
@name_8 = private constant [18 x i8] c"maxnum_v8f32_fast\00"
@name_9 = private constant [18 x i8] c"maxnum_v8f32_nnan\00"
@name_10 = private constant [13 x i8] c"maxnum_v4f64\00"
@name_11 = private constant [18 x i8] c"maxnum_v4f64_fast\00"
@name_12 = private constant [18 x i8] c"maxnum_v4f64_nnan\00"
@name_13 = private constant [13 x i8] c"minnum_v4f32\00"
@name_14 = private constant [18 x i8] c"minnum_v4f32_fast\00"
@name_15 = private constant [18 x i8] c"minnum_v4f32_nnan\00"
@name_16 = private constant [13 x i8] c"minnum_v2f64\00"
@name_17 = private constant [18 x i8] c"minnum_v2f64_fast\00"
@name_18 = private constant [18 x i8] c"minnum_v2f64_nnan\00"
@name_19 = private constant [13 x i8] c"minnum_v8f32\00"
@name_20 = private constant [18 x i8] c"minnum_v8f32_fast\00"
@name_21 = private constant [18 x i8] c"minnum_v8f32_nnan\00"
@name_22 = private constant [13 x i8] c"minnum_v4f64\00"
@name_23 = private constant [18 x i8] c"minnum_v4f64_fast\00"
@name_24 = private constant [18 x i8] c"minnum_v4f64_nnan\00"
@name_25 = private constant [14 x i8] c"maximum_v4f32\00"
@name_26 = private constant [19 x i8] c"maximum_v4f32_fast\00"
@name_27 = private constant [19 x i8] c"maximum_v4f32_nnan\00"
@name_28 = private constant [14 x i8] c"maximum_v2f64\00"
@name_29 = private constant [19 x i8] c"maximum_v2f64_fast\00"
@name_30 = private constant [19 x i8] c"maximum_v2f64_nnan\00"
@name_31 = private constant [14 x i8] c"maximum_v8f32\00"
@name_32 = private constant [19 x i8] c"maximum_v8f32_fast\00"
@name_33 = private constant [19 x i8] c"maximum_v8f32_nnan\00"
@name_34 = private constant [14 x i8] c"maximum_v4f64\00"
@name_35 = private constant [19 x i8] c"maximum_v4f64_fast\00"
@name_36 = private constant [19 x i8] c"maximum_v4f64_nnan\00"
@name_37 = private constant [14 x i8] c"minimum_v4f32\00"
@name_38 = private constant [19 x i8] c"minimum_v4f32_fast\00"
@name_39 = private constant [19 x i8] c"minimum_v4f32_nnan\00"
@name_40 = private constant [14 x i8] c"minimum_v2f64\00"
@name_41 = private constant [19 x i8] c"minimum_v2f64_fast\00"
@name_42 = private constant [19 x i8] c"minimum_v2f64_nnan\00"
@name_43 = private constant [14 x i8] c"minimum_v8f32\00"
@name_44 = private constant [19 x i8] c"minimum_v8f32_fast\00"
@name_45 = private constant [19 x i8] c"minimum_v8f32_nnan\00"
@name_46 = private constant [14 x i8] c"minimum_v4f64\00"
@name_47 = private constant [19 x i8] c"minimum_v4f64_fast\00"
@name_48 = private constant [19 x i8] c"minimum_v4f64_nnan\00"
@name_49 = private constant [17 x i8] c"maximumnum_v4f32\00"
@name_50 = private constant [22 x i8] c"maximumnum_v4f32_fast\00"
@name_51 = private constant [22 x i8] c"maximumnum_v4f32_nnan\00"
@name_52 = private constant [17 x i8] c"maximumnum_v2f64\00"
@name_53 = private constant [22 x i8] c"maximumnum_v2f64_fast\00"
@name_54 = private constant [22 x i8] c"maximumnum_v2f64_nnan\00"
@name_55 = private constant [17 x i8] c"maximumnum_v8f32\00"
@name_56 = private constant [22 x i8] c"maximumnum_v8f32_fast\00"
@name_57 = private constant [22 x i8] c"maximumnum_v8f32_nnan\00"
@name_58 = private constant [17 x i8] c"maximumnum_v4f64\00"
@name_59 = private constant [22 x i8] c"maximumnum_v4f64_fast\00"
@name_60 = private constant [22 x i8] c"maximumnum_v4f64_nnan\00"
@name_61 = private constant [17 x i8] c"minimumnum_v4f32\00"
@name_62 = private constant [22 x i8] c"minimumnum_v4f32_fast\00"
@name_63 = private constant [22 x i8] c"minimumnum_v4f32_nnan\00"
@name_64 = private constant [17 x i8] c"minimumnum_v2f64\00"
@name_65 = private constant [22 x i8] c"minimumnum_v2f64_fast\00"
@name_66 = private constant [22 x i8] c"minimumnum_v2f64_nnan\00"
@name_67 = private constant [17 x i8] c"minimumnum_v8f32\00"
@name_68 = private constant [22 x i8] c"minimumnum_v8f32_fast\00"
@name_69 = private constant [22 x i8] c"minimumnum_v8f32_nnan\00"
@name_70 = private constant [17 x i8] c"minimumnum_v4f64\00"
@name_71 = private constant [22 x i8] c"minimumnum_v4f64_fast\00"
@name_72 = private constant [22 x i8] c"minimumnum_v4f64_nnan\00"
@name_73 = private constant [18 x i8] c"reduce_fmax_v4f32\00"
@name_74 = private constant [23 x i8] c"reduce_fmax_v4f32_fast\00"
@name_75 = private constant [23 x i8] c"reduce_fmax_v4f32_nnan\00"
@name_76 = private constant [18 x i8] c"reduce_fmax_v4f64\00"
@name_77 = private constant [23 x i8] c"reduce_fmax_v4f64_fast\00"
@name_78 = private constant [23 x i8] c"reduce_fmax_v4f64_nnan\00"
@name_79 = private constant [18 x i8] c"reduce_fmax_v8f32\00"
@name_80 = private constant [23 x i8] c"reduce_fmax_v8f32_fast\00"
@name_81 = private constant [23 x i8] c"reduce_fmax_v8f32_nnan\00"
@name_82 = private constant [18 x i8] c"reduce_fmin_v4f32\00"
@name_83 = private constant [23 x i8] c"reduce_fmin_v4f32_fast\00"
@name_84 = private constant [23 x i8] c"reduce_fmin_v4f32_nnan\00"
@name_85 = private constant [18 x i8] c"reduce_fmin_v4f64\00"
@name_86 = private constant [23 x i8] c"reduce_fmin_v4f64_fast\00"
@name_87 = private constant [23 x i8] c"reduce_fmin_v4f64_nnan\00"
@name_88 = private constant [18 x i8] c"reduce_fmin_v8f32\00"
@name_89 = private constant [23 x i8] c"reduce_fmin_v8f32_fast\00"
@name_90 = private constant [23 x i8] c"reduce_fmin_v8f32_nnan\00"
@name_91 = private constant [22 x i8] c"reduce_fmaximum_v4f32\00"
@name_92 = private constant [27 x i8] c"reduce_fmaximum_v4f32_fast\00"
@name_93 = private constant [27 x i8] c"reduce_fmaximum_v4f32_nnan\00"
@name_94 = private constant [22 x i8] c"reduce_fmaximum_v4f64\00"
@name_95 = private constant [27 x i8] c"reduce_fmaximum_v4f64_fast\00"
@name_96 = private constant [27 x i8] c"reduce_fmaximum_v4f64_nnan\00"
@name_97 = private constant [22 x i8] c"reduce_fmaximum_v8f32\00"
@name_98 = private constant [27 x i8] c"reduce_fmaximum_v8f32_fast\00"
@name_99 = private constant [27 x i8] c"reduce_fmaximum_v8f32_nnan\00"
@name_100 = private constant [22 x i8] c"reduce_fminimum_v4f32\00"
@name_101 = private constant [27 x i8] c"reduce_fminimum_v4f32_fast\00"
@name_102 = private constant [27 x i8] c"reduce_fminimum_v4f32_nnan\00"
@name_103 = private constant [22 x i8] c"reduce_fminimum_v4f64\00"
@name_104 = private constant [27 x i8] c"reduce_fminimum_v4f64_fast\00"
@name_105 = private constant [27 x i8] c"reduce_fminimum_v4f64_nnan\00"
@name_106 = private constant [22 x i8] c"reduce_fminimum_v8f32\00"
@name_107 = private constant [27 x i8] c"reduce_fminimum_v8f32_fast\00"
@name_108 = private constant [27 x i8] c"reduce_fminimum_v8f32_nnan\00"

define internal void @test_maxnum_v4f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @maxnum_v4f32(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.maxnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_1)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v4f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @maxnum_v4f32_fast(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.maxnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_2)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v4f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @maxnum_v4f32_nnan(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.maxnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_3)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v2f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @maxnum_v2f64(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.maxnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_4)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v2f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @maxnum_v2f64_fast(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.maxnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_5)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v2f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @maxnum_v2f64_nnan(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.maxnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_6)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v8f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @maxnum_v8f32(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.maxnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_7)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v8f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @maxnum_v8f32_fast(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.maxnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_8)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v8f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @maxnum_v8f32_nnan(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.maxnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_9)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v4f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @maxnum_v4f64(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.maxnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_10)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v4f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @maxnum_v4f64_fast(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.maxnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_11)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maxnum_v4f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @maxnum_v4f64_nnan(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.maxnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_12)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v4f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @minnum_v4f32(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.minnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_13)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v4f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @minnum_v4f32_fast(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.minnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_14)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v4f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @minnum_v4f32_nnan(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.minnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_15)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v2f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @minnum_v2f64(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.minnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_16)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v2f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @minnum_v2f64_fast(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.minnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_17)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v2f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @minnum_v2f64_nnan(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.minnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_18)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v8f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @minnum_v8f32(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.minnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_19)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v8f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @minnum_v8f32_fast(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.minnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_20)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v8f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @minnum_v8f32_nnan(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.minnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_21)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v4f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @minnum_v4f64(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.minnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_22)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v4f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @minnum_v4f64_fast(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.minnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_23)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minnum_v4f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @minnum_v4f64_nnan(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.minnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_24)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v4f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @maximum_v4f32(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.maximum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_25)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v4f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @maximum_v4f32_fast(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.maximum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_26)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v4f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @maximum_v4f32_nnan(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.maximum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_27)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v2f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @maximum_v2f64(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.maximum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_28)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v2f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @maximum_v2f64_fast(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.maximum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_29)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v2f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @maximum_v2f64_nnan(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.maximum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_30)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v8f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @maximum_v8f32(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.maximum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_31)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v8f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @maximum_v8f32_fast(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.maximum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_32)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v8f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @maximum_v8f32_nnan(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.maximum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_33)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v4f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @maximum_v4f64(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.maximum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_34)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v4f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @maximum_v4f64_fast(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.maximum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_35)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximum_v4f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @maximum_v4f64_nnan(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.maximum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_36)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v4f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @minimum_v4f32(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.minimum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_37)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v4f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @minimum_v4f32_fast(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.minimum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_38)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v4f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @minimum_v4f32_nnan(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.minimum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_39)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v2f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @minimum_v2f64(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.minimum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_40)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v2f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @minimum_v2f64_fast(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.minimum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_41)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v2f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @minimum_v2f64_nnan(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.minimum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_42)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v8f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @minimum_v8f32(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.minimum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_43)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v8f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @minimum_v8f32_fast(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.minimum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_44)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v8f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @minimum_v8f32_nnan(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.minimum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_45)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v4f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @minimum_v4f64(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.minimum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_46)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v4f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @minimum_v4f64_fast(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.minimum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_47)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimum_v4f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @minimum_v4f64_nnan(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.minimum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_48)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v4f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @maximumnum_v4f32(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.maximumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_49)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v4f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @maximumnum_v4f32_fast(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.maximumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_50)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v4f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @maximumnum_v4f32_nnan(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.maximumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_51)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v2f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @maximumnum_v2f64(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.maximumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_52)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v2f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @maximumnum_v2f64_fast(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.maximumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_53)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v2f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @maximumnum_v2f64_nnan(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.maximumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_54)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v8f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @maximumnum_v8f32(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.maximumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_55)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v8f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @maximumnum_v8f32_fast(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.maximumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_56)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v8f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @maximumnum_v8f32_nnan(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.maximumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_57)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v4f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @maximumnum_v4f64(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.maximumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_58)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v4f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @maximumnum_v4f64_fast(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.maximumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_59)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_maximumnum_v4f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @maximumnum_v4f64_nnan(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.maximumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_60)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v4f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @minimumnum_v4f32(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.minimumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_61)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v4f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @minimumnum_v4f32_fast(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.minimumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_62)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v4f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %b2 = insertelement <4 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x float> @minimumnum_v4f32_nnan(<4 x float> %a2, <4 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x float> %a2, i32 %m
  %y = extractelement <4 x float> %b2, i32 %m
  %got = extractelement <4 x float> %r, i32 %m
  %want = call float @llvm.minimumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_63)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v2f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @minimumnum_v2f64(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.minimumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_64)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v2f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @minimumnum_v2f64_fast(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.minimumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_65)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v2f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <2 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <2 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <2 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <2 x double> %a, double %va, i32 %l
  %b2 = insertelement <2 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 2
  br i1 %more, label %fill, label %call
call:
  %r = call <2 x double> @minimumnum_v2f64_nnan(<2 x double> %a2, <2 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <2 x double> %a2, i32 %m
  %y = extractelement <2 x double> %b2, i32 %m
  %got = extractelement <2 x double> %r, i32 %m
  %want = call double @llvm.minimumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_66)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 2
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v8f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 11)
  %vb = call float @value_f32(i32 %ib, i32 11)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @minimumnum_v8f32(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.minimumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_67)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v8f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @minimumnum_v8f32_fast(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.minimumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 true)
  call void @check(i1 %ok, ptr @name_68)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v8f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <8 x float> poison, float 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <8 x float> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call float @value_f32(i32 %ia, i32 8)
  %vb = call float @value_f32(i32 %ib, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %b2 = insertelement <8 x float> %b, float %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %call
call:
  %r = call <8 x float> @minimumnum_v8f32_nnan(<8 x float> %a2, <8 x float> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <8 x float> %a2, i32 %m
  %y = extractelement <8 x float> %b2, i32 %m
  %got = extractelement <8 x float> %r, i32 %m
  %want = call float @llvm.minimumnum.f32(float %x, float %y)
  %ok = call i1 @same_f32(float %got, float %want, i1 false)
  call void @check(i1 %ok, ptr @name_69)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 8
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v4f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 11
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 11)
  %vb = call double @value_f64(i32 %ib, i32 11)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @minimumnum_v4f64(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.minimumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_70)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 121
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v4f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @minimumnum_v4f64_fast(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.minimumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 true)
  call void @check(i1 %ok, ptr @name_71)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_minimumnum_v4f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %a0 = insertelement <4 x double> poison, double 0.0, i32 0
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ %a0, %loop ], [ %a2, %fill ]
  %b = phi <4 x double> [ %a0, %loop ], [ %b2, %fill ]
  %ia = add i32 %i, %l
  %ib0 = mul i32 %l, 7
  %ib1 = udiv i32 %i, 8
  %ib = add i32 %ib0, %ib1
  %va = call double @value_f64(i32 %ia, i32 8)
  %vb = call double @value_f64(i32 %ib, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %b2 = insertelement <4 x double> %b, double %vb, i32 %l
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %call
call:
  %r = call <4 x double> @minimumnum_v4f64_nnan(<4 x double> %a2, <4 x double> %b2)
  br label %lanes
lanes:
  %m = phi i32 [ 0, %call ], [ %m1, %lanes ]
  %x = extractelement <4 x double> %a2, i32 %m
  %y = extractelement <4 x double> %b2, i32 %m
  %got = extractelement <4 x double> %r, i32 %m
  %want = call double @llvm.minimumnum.f64(double %x, double %y)
  %ok = call i1 @same_f64(double %got, double %want, i1 false)
  call void @check(i1 %ok, ptr @name_72)
  %m1 = add i32 %m, 1
  %lmore = icmp ult i32 %m1, 4
  br i1 %lmore, label %lanes, label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmax_v4f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 11)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maxnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmax_v4f32(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_73)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmax_v4f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maxnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmax_v4f32_fast(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_74)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmax_v4f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maxnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmax_v4f32_nnan(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_75)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmax_v4f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 11)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.maxnum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fmax_v4f64(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 true)
  call void @check(i1 %ok, ptr @name_76)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmax_v4f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.maxnum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fmax_v4f64_fast(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 true)
  call void @check(i1 %ok, ptr @name_77)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmax_v4f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.maxnum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fmax_v4f64_nnan(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 true)
  call void @check(i1 %ok, ptr @name_78)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmax_v8f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 11)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maxnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmax_v8f32(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_79)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmax_v8f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maxnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmax_v8f32_fast(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_80)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmax_v8f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maxnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmax_v8f32_nnan(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_81)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmin_v4f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 11)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmin_v4f32(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_82)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmin_v4f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmin_v4f32_fast(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_83)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmin_v4f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmin_v4f32_nnan(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_84)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmin_v4f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 11)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.minnum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fmin_v4f64(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 true)
  call void @check(i1 %ok, ptr @name_85)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmin_v4f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.minnum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fmin_v4f64_fast(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 true)
  call void @check(i1 %ok, ptr @name_86)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmin_v4f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.minnum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fmin_v4f64_nnan(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 true)
  call void @check(i1 %ok, ptr @name_87)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmin_v8f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 11)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmin_v8f32(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_88)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmin_v8f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmin_v8f32_fast(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_89)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmin_v8f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minnum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmin_v8f32_nnan(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_90)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmaximum_v4f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 11)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maximum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmaximum_v4f32(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 false)
  call void @check(i1 %ok, ptr @name_91)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmaximum_v4f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maximum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmaximum_v4f32_fast(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_92)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmaximum_v4f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maximum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmaximum_v4f32_nnan(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 false)
  call void @check(i1 %ok, ptr @name_93)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmaximum_v4f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 11)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.maximum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fmaximum_v4f64(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 false)
  call void @check(i1 %ok, ptr @name_94)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmaximum_v4f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.maximum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fmaximum_v4f64_fast(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 true)
  call void @check(i1 %ok, ptr @name_95)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmaximum_v4f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.maximum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fmaximum_v4f64_nnan(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 false)
  call void @check(i1 %ok, ptr @name_96)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmaximum_v8f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 11)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maximum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmaximum_v8f32(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 false)
  call void @check(i1 %ok, ptr @name_97)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmaximum_v8f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maximum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmaximum_v8f32_fast(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_98)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fmaximum_v8f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.maximum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fmaximum_v8f32_nnan(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 false)
  call void @check(i1 %ok, ptr @name_99)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fminimum_v4f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 11)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minimum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fminimum_v4f32(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 false)
  call void @check(i1 %ok, ptr @name_100)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fminimum_v4f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minimum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fminimum_v4f32_fast(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_101)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fminimum_v4f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <4 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minimum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fminimum_v4f32_nnan(<4 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 false)
  call void @check(i1 %ok, ptr @name_102)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fminimum_v4f64() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 11)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.minimum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fminimum_v4f64(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 false)
  call void @check(i1 %ok, ptr @name_103)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fminimum_v4f64_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.minimum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fminimum_v4f64_fast(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 true)
  call void @check(i1 %ok, ptr @name_104)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fminimum_v4f64_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <4 x double> [ poison, %loop ], [ %a2, %fill ]
  %s = phi double [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 5
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call double @value_f64(i32 %ia, i32 8)
  %a2 = insertelement <4 x double> %a, double %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call double @llvm.minimum.f64(double %s, double %va)
  %s2 = select i1 %first, double %va, double %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 4
  br i1 %more, label %fill, label %fold
fold:
  %got = call double @reduce_fminimum_v4f64_nnan(<4 x double> %a2)
  %ok = call i1 @same_f64(double %got, double %s2, i1 false)
  call void @check(i1 %ok, ptr @name_105)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fminimum_v8f32() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 11)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minimum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fminimum_v8f32(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 false)
  call void @check(i1 %ok, ptr @name_106)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fminimum_v8f32_fast() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minimum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fminimum_v8f32_fast(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 true)
  call void @check(i1 %ok, ptr @name_107)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal void @test_reduce_fminimum_v8f32_nnan() #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %fold ]
  br label %fill
fill:
  %l = phi i32 [ 0, %loop ], [ %l1, %fill ]
  %a = phi <8 x float> [ poison, %loop ], [ %a2, %fill ]
  %s = phi float [ 0.0, %loop ], [ %s2, %fill ]
  %h = mul i32 %i, 9
  %ia0 = mul i32 %l, %h
  %ia1 = add i32 %ia0, %i
  %ia = add i32 %ia1, %l
  %va = call float @value_f32(i32 %ia, i32 8)
  %a2 = insertelement <8 x float> %a, float %va, i32 %l
  %first = icmp eq i32 %l, 0
  %step = call float @llvm.minimum.f32(float %s, float %va)
  %s2 = select i1 %first, float %va, float %step
  %l1 = add i32 %l, 1
  %more = icmp ult i32 %l1, 8
  br i1 %more, label %fill, label %fold
fold:
  %got = call float @reduce_fminimum_v8f32_nnan(<8 x float> %a2)
  %ok = call i1 @same_f32(float %got, float %s2, i1 false)
  call void @check(i1 %ok, ptr @name_108)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @main() #0 {
  call void @test_maxnum_v4f32()
  call void @test_maxnum_v4f32_fast()
  call void @test_maxnum_v4f32_nnan()
  call void @test_maxnum_v2f64()
  call void @test_maxnum_v2f64_fast()
  call void @test_maxnum_v2f64_nnan()
  call void @test_maxnum_v8f32()
  call void @test_maxnum_v8f32_fast()
  call void @test_maxnum_v8f32_nnan()
  call void @test_maxnum_v4f64()
  call void @test_maxnum_v4f64_fast()
  call void @test_maxnum_v4f64_nnan()
  call void @test_minnum_v4f32()
  call void @test_minnum_v4f32_fast()
  call void @test_minnum_v4f32_nnan()
  call void @test_minnum_v2f64()
  call void @test_minnum_v2f64_fast()
  call void @test_minnum_v2f64_nnan()
  call void @test_minnum_v8f32()
  call void @test_minnum_v8f32_fast()
  call void @test_minnum_v8f32_nnan()
  call void @test_minnum_v4f64()
  call void @test_minnum_v4f64_fast()
  call void @test_minnum_v4f64_nnan()
  call void @test_maximum_v4f32()
  call void @test_maximum_v4f32_fast()
  call void @test_maximum_v4f32_nnan()
  call void @test_maximum_v2f64()
  call void @test_maximum_v2f64_fast()
  call void @test_maximum_v2f64_nnan()
  call void @test_maximum_v8f32()
  call void @test_maximum_v8f32_fast()
  call void @test_maximum_v8f32_nnan()
  call void @test_maximum_v4f64()
  call void @test_maximum_v4f64_fast()
  call void @test_maximum_v4f64_nnan()
  call void @test_minimum_v4f32()
  call void @test_minimum_v4f32_fast()
  call void @test_minimum_v4f32_nnan()
  call void @test_minimum_v2f64()
  call void @test_minimum_v2f64_fast()
  call void @test_minimum_v2f64_nnan()
  call void @test_minimum_v8f32()
  call void @test_minimum_v8f32_fast()
  call void @test_minimum_v8f32_nnan()
  call void @test_minimum_v4f64()
  call void @test_minimum_v4f64_fast()
  call void @test_minimum_v4f64_nnan()
  call void @test_maximumnum_v4f32()
  call void @test_maximumnum_v4f32_fast()
  call void @test_maximumnum_v4f32_nnan()
  call void @test_maximumnum_v2f64()
  call void @test_maximumnum_v2f64_fast()
  call void @test_maximumnum_v2f64_nnan()
  call void @test_maximumnum_v8f32()
  call void @test_maximumnum_v8f32_fast()
  call void @test_maximumnum_v8f32_nnan()
  call void @test_maximumnum_v4f64()
  call void @test_maximumnum_v4f64_fast()
  call void @test_maximumnum_v4f64_nnan()
  call void @test_minimumnum_v4f32()
  call void @test_minimumnum_v4f32_fast()
  call void @test_minimumnum_v4f32_nnan()
  call void @test_minimumnum_v2f64()
  call void @test_minimumnum_v2f64_fast()
  call void @test_minimumnum_v2f64_nnan()
  call void @test_minimumnum_v8f32()
  call void @test_minimumnum_v8f32_fast()
  call void @test_minimumnum_v8f32_nnan()
  call void @test_minimumnum_v4f64()
  call void @test_minimumnum_v4f64_fast()
  call void @test_minimumnum_v4f64_nnan()
  call void @test_reduce_fmax_v4f32()
  call void @test_reduce_fmax_v4f32_fast()
  call void @test_reduce_fmax_v4f32_nnan()
  call void @test_reduce_fmax_v4f64()
  call void @test_reduce_fmax_v4f64_fast()
  call void @test_reduce_fmax_v4f64_nnan()
  call void @test_reduce_fmax_v8f32()
  call void @test_reduce_fmax_v8f32_fast()
  call void @test_reduce_fmax_v8f32_nnan()
  call void @test_reduce_fmin_v4f32()
  call void @test_reduce_fmin_v4f32_fast()
  call void @test_reduce_fmin_v4f32_nnan()
  call void @test_reduce_fmin_v4f64()
  call void @test_reduce_fmin_v4f64_fast()
  call void @test_reduce_fmin_v4f64_nnan()
  call void @test_reduce_fmin_v8f32()
  call void @test_reduce_fmin_v8f32_fast()
  call void @test_reduce_fmin_v8f32_nnan()
  call void @test_reduce_fmaximum_v4f32()
  call void @test_reduce_fmaximum_v4f32_fast()
  call void @test_reduce_fmaximum_v4f32_nnan()
  call void @test_reduce_fmaximum_v4f64()
  call void @test_reduce_fmaximum_v4f64_fast()
  call void @test_reduce_fmaximum_v4f64_nnan()
  call void @test_reduce_fmaximum_v8f32()
  call void @test_reduce_fmaximum_v8f32_fast()
  call void @test_reduce_fmaximum_v8f32_nnan()
  call void @test_reduce_fminimum_v4f32()
  call void @test_reduce_fminimum_v4f32_fast()
  call void @test_reduce_fminimum_v4f32_nnan()
  call void @test_reduce_fminimum_v4f64()
  call void @test_reduce_fminimum_v4f64_fast()
  call void @test_reduce_fminimum_v4f64_nnan()
  call void @test_reduce_fminimum_v8f32()
  call void @test_reduce_fminimum_v8f32_fast()
  call void @test_reduce_fminimum_v8f32_nnan()
  %f = load i32, ptr @failures
  ret i32 %f
}

declare <4 x float> @maxnum_v4f32(<4 x float>, <4 x float>)
declare float @llvm.maxnum.f32(float, float)
declare <4 x float> @maxnum_v4f32_fast(<4 x float>, <4 x float>)
declare <4 x float> @maxnum_v4f32_nnan(<4 x float>, <4 x float>)
declare <2 x double> @maxnum_v2f64(<2 x double>, <2 x double>)
declare double @llvm.maxnum.f64(double, double)
declare <2 x double> @maxnum_v2f64_fast(<2 x double>, <2 x double>)
declare <2 x double> @maxnum_v2f64_nnan(<2 x double>, <2 x double>)
declare <8 x float> @maxnum_v8f32(<8 x float>, <8 x float>)
declare <8 x float> @maxnum_v8f32_fast(<8 x float>, <8 x float>)
declare <8 x float> @maxnum_v8f32_nnan(<8 x float>, <8 x float>)
declare <4 x double> @maxnum_v4f64(<4 x double>, <4 x double>)
declare <4 x double> @maxnum_v4f64_fast(<4 x double>, <4 x double>)
declare <4 x double> @maxnum_v4f64_nnan(<4 x double>, <4 x double>)
declare <4 x float> @minnum_v4f32(<4 x float>, <4 x float>)
declare float @llvm.minnum.f32(float, float)
declare <4 x float> @minnum_v4f32_fast(<4 x float>, <4 x float>)
declare <4 x float> @minnum_v4f32_nnan(<4 x float>, <4 x float>)
declare <2 x double> @minnum_v2f64(<2 x double>, <2 x double>)
declare double @llvm.minnum.f64(double, double)
declare <2 x double> @minnum_v2f64_fast(<2 x double>, <2 x double>)
declare <2 x double> @minnum_v2f64_nnan(<2 x double>, <2 x double>)
declare <8 x float> @minnum_v8f32(<8 x float>, <8 x float>)
declare <8 x float> @minnum_v8f32_fast(<8 x float>, <8 x float>)
declare <8 x float> @minnum_v8f32_nnan(<8 x float>, <8 x float>)
declare <4 x double> @minnum_v4f64(<4 x double>, <4 x double>)
declare <4 x double> @minnum_v4f64_fast(<4 x double>, <4 x double>)
declare <4 x double> @minnum_v4f64_nnan(<4 x double>, <4 x double>)
declare <4 x float> @maximum_v4f32(<4 x float>, <4 x float>)
declare float @llvm.maximum.f32(float, float)
declare <4 x float> @maximum_v4f32_fast(<4 x float>, <4 x float>)
declare <4 x float> @maximum_v4f32_nnan(<4 x float>, <4 x float>)
declare <2 x double> @maximum_v2f64(<2 x double>, <2 x double>)
declare double @llvm.maximum.f64(double, double)
declare <2 x double> @maximum_v2f64_fast(<2 x double>, <2 x double>)
declare <2 x double> @maximum_v2f64_nnan(<2 x double>, <2 x double>)
declare <8 x float> @maximum_v8f32(<8 x float>, <8 x float>)
declare <8 x float> @maximum_v8f32_fast(<8 x float>, <8 x float>)
declare <8 x float> @maximum_v8f32_nnan(<8 x float>, <8 x float>)
declare <4 x double> @maximum_v4f64(<4 x double>, <4 x double>)
declare <4 x double> @maximum_v4f64_fast(<4 x double>, <4 x double>)
declare <4 x double> @maximum_v4f64_nnan(<4 x double>, <4 x double>)
declare <4 x float> @minimum_v4f32(<4 x float>, <4 x float>)
declare float @llvm.minimum.f32(float, float)
declare <4 x float> @minimum_v4f32_fast(<4 x float>, <4 x float>)
declare <4 x float> @minimum_v4f32_nnan(<4 x float>, <4 x float>)
declare <2 x double> @minimum_v2f64(<2 x double>, <2 x double>)
declare double @llvm.minimum.f64(double, double)
declare <2 x double> @minimum_v2f64_fast(<2 x double>, <2 x double>)
declare <2 x double> @minimum_v2f64_nnan(<2 x double>, <2 x double>)
declare <8 x float> @minimum_v8f32(<8 x float>, <8 x float>)
declare <8 x float> @minimum_v8f32_fast(<8 x float>, <8 x float>)
declare <8 x float> @minimum_v8f32_nnan(<8 x float>, <8 x float>)
declare <4 x double> @minimum_v4f64(<4 x double>, <4 x double>)
declare <4 x double> @minimum_v4f64_fast(<4 x double>, <4 x double>)
declare <4 x double> @minimum_v4f64_nnan(<4 x double>, <4 x double>)
declare <4 x float> @maximumnum_v4f32(<4 x float>, <4 x float>)
declare float @llvm.maximumnum.f32(float, float)
declare <4 x float> @maximumnum_v4f32_fast(<4 x float>, <4 x float>)
declare <4 x float> @maximumnum_v4f32_nnan(<4 x float>, <4 x float>)
declare <2 x double> @maximumnum_v2f64(<2 x double>, <2 x double>)
declare double @llvm.maximumnum.f64(double, double)
declare <2 x double> @maximumnum_v2f64_fast(<2 x double>, <2 x double>)
declare <2 x double> @maximumnum_v2f64_nnan(<2 x double>, <2 x double>)
declare <8 x float> @maximumnum_v8f32(<8 x float>, <8 x float>)
declare <8 x float> @maximumnum_v8f32_fast(<8 x float>, <8 x float>)
declare <8 x float> @maximumnum_v8f32_nnan(<8 x float>, <8 x float>)
declare <4 x double> @maximumnum_v4f64(<4 x double>, <4 x double>)
declare <4 x double> @maximumnum_v4f64_fast(<4 x double>, <4 x double>)
declare <4 x double> @maximumnum_v4f64_nnan(<4 x double>, <4 x double>)
declare <4 x float> @minimumnum_v4f32(<4 x float>, <4 x float>)
declare float @llvm.minimumnum.f32(float, float)
declare <4 x float> @minimumnum_v4f32_fast(<4 x float>, <4 x float>)
declare <4 x float> @minimumnum_v4f32_nnan(<4 x float>, <4 x float>)
declare <2 x double> @minimumnum_v2f64(<2 x double>, <2 x double>)
declare double @llvm.minimumnum.f64(double, double)
declare <2 x double> @minimumnum_v2f64_fast(<2 x double>, <2 x double>)
declare <2 x double> @minimumnum_v2f64_nnan(<2 x double>, <2 x double>)
declare <8 x float> @minimumnum_v8f32(<8 x float>, <8 x float>)
declare <8 x float> @minimumnum_v8f32_fast(<8 x float>, <8 x float>)
declare <8 x float> @minimumnum_v8f32_nnan(<8 x float>, <8 x float>)
declare <4 x double> @minimumnum_v4f64(<4 x double>, <4 x double>)
declare <4 x double> @minimumnum_v4f64_fast(<4 x double>, <4 x double>)
declare <4 x double> @minimumnum_v4f64_nnan(<4 x double>, <4 x double>)
declare float @reduce_fmax_v4f32(<4 x float>)
declare float @reduce_fmax_v4f32_fast(<4 x float>)
declare float @reduce_fmax_v4f32_nnan(<4 x float>)
declare double @reduce_fmax_v4f64(<4 x double>)
declare double @reduce_fmax_v4f64_fast(<4 x double>)
declare double @reduce_fmax_v4f64_nnan(<4 x double>)
declare float @reduce_fmax_v8f32(<8 x float>)
declare float @reduce_fmax_v8f32_fast(<8 x float>)
declare float @reduce_fmax_v8f32_nnan(<8 x float>)
declare float @reduce_fmin_v4f32(<4 x float>)
declare float @reduce_fmin_v4f32_fast(<4 x float>)
declare float @reduce_fmin_v4f32_nnan(<4 x float>)
declare double @reduce_fmin_v4f64(<4 x double>)
declare double @reduce_fmin_v4f64_fast(<4 x double>)
declare double @reduce_fmin_v4f64_nnan(<4 x double>)
declare float @reduce_fmin_v8f32(<8 x float>)
declare float @reduce_fmin_v8f32_fast(<8 x float>)
declare float @reduce_fmin_v8f32_nnan(<8 x float>)
declare float @reduce_fmaximum_v4f32(<4 x float>)
declare float @reduce_fmaximum_v4f32_fast(<4 x float>)
declare float @reduce_fmaximum_v4f32_nnan(<4 x float>)
declare double @reduce_fmaximum_v4f64(<4 x double>)
declare double @reduce_fmaximum_v4f64_fast(<4 x double>)
declare double @reduce_fmaximum_v4f64_nnan(<4 x double>)
declare float @reduce_fmaximum_v8f32(<8 x float>)
declare float @reduce_fmaximum_v8f32_fast(<8 x float>)
declare float @reduce_fmaximum_v8f32_nnan(<8 x float>)
declare float @reduce_fminimum_v4f32(<4 x float>)
declare float @reduce_fminimum_v4f32_fast(<4 x float>)
declare float @reduce_fminimum_v4f32_nnan(<4 x float>)
declare double @reduce_fminimum_v4f64(<4 x double>)
declare double @reduce_fminimum_v4f64_fast(<4 x double>)
declare double @reduce_fminimum_v4f64_nnan(<4 x double>)
declare float @reduce_fminimum_v8f32(<8 x float>)
declare float @reduce_fminimum_v8f32_fast(<8 x float>)
declare float @reduce_fminimum_v8f32_nnan(<8 x float>)

; The ABI of the vectors of float_minmax_vectors.ll: in YMM registers.
attributes #0 = { "target-cpu"="haswell" "tune-cpu"="znver4" }
