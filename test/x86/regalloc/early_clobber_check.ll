; The checker of early_clobber.ll: calls each function and compares with
; what its template computes; the exit status is the number of failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@cell = global i32 23
@array = global [4 x i32] [i32 1, i32 2, i32 3, i32 4]
@sum3_name = private constant [5 x i8] c"sum3\00"
@sum3_negative_name = private constant [14 x i8] c"sum3_negative\00"
@tied_same_name = private constant [10 x i8] c"tied_same\00"
@two_outputs_name = private constant [12 x i8] c"two_outputs\00"
@memory_name = private constant [7 x i8] c"memory\00"
@pressure_name = private constant [9 x i8] c"pressure\00"
@byte_name = private constant [5 x i8] c"byte\00"
@loop_name = private constant [5 x i8] c"loop\00"
@fixed_beside_name = private constant [13 x i8] c"fixed_beside\00"
@class_beside_fixed_name = private constant [19 x i8] c"class_beside_fixed\00"
@class_beside_clobber_name = private constant [21 x i8] c"class_beside_clobber\00"

declare i32 @sum3(i32, i32)
declare i32 @tied_same(i32)
declare i32 @two_outputs(i32, i32)
declare i32 @memory(ptr)
declare i64 @pressure(i64, i64, i64, i64)
declare i8 @byte(i8)
declare i32 @loop(ptr, i64)
declare i32 @fixed_beside(i32, i32)
declare i32 @class_beside_fixed(i32, i32)
declare i32 @class_beside_clobber(i32, i32)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %v0 = call i32 @sum3(i32 5, i32 30)
  %c0 = icmp eq i32 %v0, 42
  %e0 = call i32 @check(i1 %c0, ptr @sum3_name)
  %s0 = add i32 0, %e0
  %v1 = call i32 @sum3(i32 -10, i32 1000)
  %c1 = icmp eq i32 %v1, 997
  %e1 = call i32 @check(i1 %c1, ptr @sum3_negative_name)
  %s1 = add i32 %s0, %e1
  %v2 = call i32 @tied_same(i32 20)
  %c2 = icmp eq i32 %v2, 41
  %e2 = call i32 @check(i1 %c2, ptr @tied_same_name)
  %s2 = add i32 %s1, %e2
  %v3 = call i32 @two_outputs(i32 4, i32 9)
  %c3 = icmp eq i32 %v3, 48
  %e3 = call i32 @check(i1 %c3, ptr @two_outputs_name)
  %s3 = add i32 %s2, %e3
  %v4 = call i32 @memory(ptr @cell)
  %c4 = icmp eq i32 %v4, 123
  %e4 = call i32 @check(i1 %c4, ptr @memory_name)
  %s4 = add i32 %s3, %e4
  %v5 = call i64 @pressure(i64 3, i64 1000, i64 70000, i64 9000000)
  %c5 = icmp eq i64 %v5, 38358503534420447
  %e5 = call i32 @check(i1 %c5, ptr @pressure_name)
  %s5 = add i32 %s4, %e5
  %v6 = call i8 @byte(i8 39)
  %c6 = icmp eq i8 %v6, 42
  %e6 = call i32 @check(i1 %c6, ptr @byte_name)
  %s6 = add i32 %s5, %e6
  %v7 = call i32 @loop(ptr @array, i64 4)
  %c7 = icmp eq i32 %v7, 38
  %e7 = call i32 @check(i1 %c7, ptr @loop_name)
  %s7 = add i32 %s6, %e7
  %v8 = call i32 @fixed_beside(i32 2, i32 3)
  %c8 = icmp eq i32 %v8, 1884
  %e8 = call i32 @check(i1 %c8, ptr @fixed_beside_name)
  %s8 = add i32 %s7, %e8
  %v9 = call i32 @class_beside_fixed(i32 20, i32 1000)
  %c9 = icmp eq i32 %v9, 1480
  %e9 = call i32 @check(i1 %c9, ptr @class_beside_fixed_name)
  %s9 = add i32 %s8, %e9
  %v10 = call i32 @class_beside_clobber(i32 20, i32 1000)
  %c10 = icmp eq i32 %v10, 1507
  %e10 = call i32 @check(i1 %c10, ptr @class_beside_clobber_name)
  %s10 = add i32 %s9, %e10
  ret i32 %s10
}

; a + 3 * b + 7 * c + 15 * d.
define i32 @weigh(i32 %a, i32 %b, i32 %c, i32 %d) {
  %b3 = mul i32 %b, 3
  %c7 = mul i32 %c, 7
  %d15 = mul i32 %d, 15
  %s0 = add i32 %a, %b3
  %s1 = add i32 %s0, %c7
  %s2 = add i32 %s1, %d15
  ret i32 %s2
}
