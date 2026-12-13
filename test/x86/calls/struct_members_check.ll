; Calls the functions of struct_members.ll and counts wrong members.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@one = global double 1.0
@failures = internal global i32 0

declare i32 @puts(ptr)
declare { <2 x double>, <2 x double>, <2 x double> } @three_vectors(double)
declare { <2 x double>, <2 x double>, <2 x double>, <2 x double> } @four_vectors(double)
declare { double, double, double } @three_doubles(double)
declare fastcc { double, double, double, double } @fast_doubles(double)
declare fastcc { float, float, float, float, float } @fast_five(double)
declare { half, half, half } @three_halves(double)
declare { double, <2 x double>, double, i32 } @mixed(double)
declare double @on_stack(<2 x double>, <2 x double>, <2 x double>, <2 x double>, <2 x double>, <2 x double>, <2 x double>, { double, <2 x double>, <2 x double> })

define internal void @check(double %got, double %want, ptr %name) {
  %ok = fcmp oeq double %got, %want
  br i1 %ok, label %done, label %failed

failed:
  %printed = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

@name_three_vectors = private constant [14 x i8] c"three_vectors\00"
@name_four_vectors = private constant [13 x i8] c"four_vectors\00"
@name_three_doubles = private constant [14 x i8] c"three_doubles\00"
@name_fast_doubles = private constant [13 x i8] c"fast_doubles\00"
@name_fast_five = private constant [10 x i8] c"fast_five\00"
@name_three_halves = private constant [13 x i8] c"three_halves\00"
@name_mixed = private constant [6 x i8] c"mixed\00"
@name_on_stack = private constant [9 x i8] c"on_stack\00"

define i32 @main() {
  %one = load double, ptr @one
  %r0 = call { <2 x double>, <2 x double>, <2 x double> } @three_vectors(double %one)
  %m0_0 = extractvalue { <2 x double>, <2 x double>, <2 x double> } %r0, 0
  %b0_0x = extractelement <2 x double> %m0_0, i32 0
  %b0_0y = extractelement <2 x double> %m0_0, i32 1
  %b0_0z = fadd double %b0_0x, %b0_0y
  %b0_0 = fmul double %b0_0z, 5.000000e-01
  call void @check(double %b0_0, double 1.0, ptr @name_three_vectors)
  %m0_1 = extractvalue { <2 x double>, <2 x double>, <2 x double> } %r0, 1
  %b0_1x = extractelement <2 x double> %m0_1, i32 0
  %b0_1y = extractelement <2 x double> %m0_1, i32 1
  %b0_1z = fadd double %b0_1x, %b0_1y
  %b0_1 = fmul double %b0_1z, 5.000000e-01
  call void @check(double %b0_1, double 2.0, ptr @name_three_vectors)
  %m0_2 = extractvalue { <2 x double>, <2 x double>, <2 x double> } %r0, 2
  %b0_2x = extractelement <2 x double> %m0_2, i32 0
  %b0_2y = extractelement <2 x double> %m0_2, i32 1
  %b0_2z = fadd double %b0_2x, %b0_2y
  %b0_2 = fmul double %b0_2z, 5.000000e-01
  call void @check(double %b0_2, double 3.0, ptr @name_three_vectors)
  %r1 = call { <2 x double>, <2 x double>, <2 x double>, <2 x double> } @four_vectors(double %one)
  %m1_0 = extractvalue { <2 x double>, <2 x double>, <2 x double>, <2 x double> } %r1, 0
  %b1_0x = extractelement <2 x double> %m1_0, i32 0
  %b1_0y = extractelement <2 x double> %m1_0, i32 1
  %b1_0z = fadd double %b1_0x, %b1_0y
  %b1_0 = fmul double %b1_0z, 5.000000e-01
  call void @check(double %b1_0, double 1.0, ptr @name_four_vectors)
  %m1_1 = extractvalue { <2 x double>, <2 x double>, <2 x double>, <2 x double> } %r1, 1
  %b1_1x = extractelement <2 x double> %m1_1, i32 0
  %b1_1y = extractelement <2 x double> %m1_1, i32 1
  %b1_1z = fadd double %b1_1x, %b1_1y
  %b1_1 = fmul double %b1_1z, 5.000000e-01
  call void @check(double %b1_1, double 2.0, ptr @name_four_vectors)
  %m1_2 = extractvalue { <2 x double>, <2 x double>, <2 x double>, <2 x double> } %r1, 2
  %b1_2x = extractelement <2 x double> %m1_2, i32 0
  %b1_2y = extractelement <2 x double> %m1_2, i32 1
  %b1_2z = fadd double %b1_2x, %b1_2y
  %b1_2 = fmul double %b1_2z, 5.000000e-01
  call void @check(double %b1_2, double 3.0, ptr @name_four_vectors)
  %m1_3 = extractvalue { <2 x double>, <2 x double>, <2 x double>, <2 x double> } %r1, 3
  %b1_3x = extractelement <2 x double> %m1_3, i32 0
  %b1_3y = extractelement <2 x double> %m1_3, i32 1
  %b1_3z = fadd double %b1_3x, %b1_3y
  %b1_3 = fmul double %b1_3z, 5.000000e-01
  call void @check(double %b1_3, double 4.0, ptr @name_four_vectors)
  %r2 = call { double, double, double } @three_doubles(double %one)
  %m2_0 = extractvalue { double, double, double } %r2, 0
  call void @check(double %m2_0, double 1.0, ptr @name_three_doubles)
  %m2_1 = extractvalue { double, double, double } %r2, 1
  call void @check(double %m2_1, double 2.0, ptr @name_three_doubles)
  %m2_2 = extractvalue { double, double, double } %r2, 2
  call void @check(double %m2_2, double 3.0, ptr @name_three_doubles)
  %r3 = call fastcc { double, double, double, double } @fast_doubles(double %one)
  %m3_0 = extractvalue { double, double, double, double } %r3, 0
  call void @check(double %m3_0, double 1.0, ptr @name_fast_doubles)
  %m3_1 = extractvalue { double, double, double, double } %r3, 1
  call void @check(double %m3_1, double 2.0, ptr @name_fast_doubles)
  %m3_2 = extractvalue { double, double, double, double } %r3, 2
  call void @check(double %m3_2, double 3.0, ptr @name_fast_doubles)
  %m3_3 = extractvalue { double, double, double, double } %r3, 3
  call void @check(double %m3_3, double 4.0, ptr @name_fast_doubles)
  %r4 = call fastcc { float, float, float, float, float } @fast_five(double %one)
  %m4_0 = extractvalue { float, float, float, float, float } %r4, 0
  %b4_0 = fpext float %m4_0 to double
  call void @check(double %b4_0, double 1.0, ptr @name_fast_five)
  %m4_1 = extractvalue { float, float, float, float, float } %r4, 1
  %b4_1 = fpext float %m4_1 to double
  call void @check(double %b4_1, double 2.0, ptr @name_fast_five)
  %m4_2 = extractvalue { float, float, float, float, float } %r4, 2
  %b4_2 = fpext float %m4_2 to double
  call void @check(double %b4_2, double 3.0, ptr @name_fast_five)
  %m4_3 = extractvalue { float, float, float, float, float } %r4, 3
  %b4_3 = fpext float %m4_3 to double
  call void @check(double %b4_3, double 4.0, ptr @name_fast_five)
  %m4_4 = extractvalue { float, float, float, float, float } %r4, 4
  %b4_4 = fpext float %m4_4 to double
  call void @check(double %b4_4, double 5.0, ptr @name_fast_five)
  %r5 = call { half, half, half } @three_halves(double %one)
  %m5_0 = extractvalue { half, half, half } %r5, 0
  %b5_0 = fpext half %m5_0 to double
  call void @check(double %b5_0, double 1.0, ptr @name_three_halves)
  %m5_1 = extractvalue { half, half, half } %r5, 1
  %b5_1 = fpext half %m5_1 to double
  call void @check(double %b5_1, double 2.0, ptr @name_three_halves)
  %m5_2 = extractvalue { half, half, half } %r5, 2
  %b5_2 = fpext half %m5_2 to double
  call void @check(double %b5_2, double 3.0, ptr @name_three_halves)
  %r6 = call { double, <2 x double>, double, i32 } @mixed(double %one)
  %m6_0 = extractvalue { double, <2 x double>, double, i32 } %r6, 0
  call void @check(double %m6_0, double 1.0, ptr @name_mixed)
  %m6_1 = extractvalue { double, <2 x double>, double, i32 } %r6, 1
  %b6_1x = extractelement <2 x double> %m6_1, i32 0
  %b6_1y = extractelement <2 x double> %m6_1, i32 1
  %b6_1z = fadd double %b6_1x, %b6_1y
  %b6_1 = fmul double %b6_1z, 5.000000e-01
  call void @check(double %b6_1, double 2.0, ptr @name_mixed)
  %m6_2 = extractvalue { double, <2 x double>, double, i32 } %r6, 2
  call void @check(double %m6_2, double 3.0, ptr @name_mixed)
  %m6_3 = extractvalue { double, <2 x double>, double, i32 } %r6, 3
  %b6_3 = sitofp i32 %m6_3 to double
  call void @check(double %b6_3, double 4.0, ptr @name_mixed)
  %p = insertelement <2 x double> poison, double 1.0, i32 0
  %q = insertelement <2 x double> %p, double 9.0, i32 1
  %u = insertelement <2 x double> %q, double 4.0, i32 0
  %t0 = insertvalue { double, <2 x double>, <2 x double> } poison, double %one, 0
  %t1 = insertvalue { double, <2 x double>, <2 x double> } %t0, <2 x double> %q, 1
  %t2 = insertvalue { double, <2 x double>, <2 x double> } %t1, <2 x double> %u, 2
  %os = call double @on_stack(<2 x double> %p, <2 x double> %p, <2 x double> %p, <2 x double> %p, <2 x double> %p, <2 x double> %p, <2 x double> %p, { double, <2 x double>, <2 x double> } %t2)
  call void @check(double %os, double 5.0, ptr @name_on_stack)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
