target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Runtime oracle for loop_lanes.ll: the lanes of a vector a loop leaves with,
; and sums of quotients carried as lanes or as vectors, are those llc's code
; computes.
@start = private constant <2 x double> <double 1.000000e+00, double 2.000000e+00>
@exit_name = private constant [12 x i8] c"exit_vector\00"
@sum_name = private constant [12 x i8] c"carried_sum\00"
@sums_name = private constant [13 x i8] c"carried_sums\00"

declare i32 @puts(ptr)
declare double @exit_vector(ptr, <2 x double>, i32)
declare i64 @carried_sum(ptr, i64)
declare i64 @carried_sums(ptr, i64)

define i32 @check(i64 %got, i64 %want, ptr %name) {
entry:
  %ok = icmp eq i64 %got, %want
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

; a[k] = k * k + 7
define void @fill(ptr %a, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %k.next, %loop ]
  %sq = mul i64 %k, %k
  %x = add i64 %sq, 7
  %ap = getelementptr inbounds i64, ptr %a, i64 %k
  store i64 %x, ptr %ap, align 8
  %k.next = add i64 %k, 1
  %done = icmp eq i64 %k.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @main() {
  %a = alloca [32 x i64], align 16
  ; Ten rounds of x * 0.5 + step from <1, 2> with step <0.25, -0.5>, then
  ; x mod 3 and x summed over both lanes: -0.9931640625
  %e = call double @exit_vector(ptr @start, <2 x double> <double 2.500000e-01, double -5.000000e-01>, i32 10)
  %eb = bitcast double %e to i64
  %c0 = call i32 @check(i64 %eb, i64 -4616251190705913856, ptr @exit_name)
  call void @fill(ptr %a, i64 32)
  %s1 = call i64 @carried_sum(ptr %a, i64 16)
  %c1 = call i32 @check(i64 %s1, i64 264, ptr @sum_name)
  %s4 = call i64 @carried_sums(ptr %a, i64 32)
  %c2 = call i32 @check(i64 %s4, i64 2115, ptr @sums_name)
  %a0 = add i32 %c0, %c1
  %a1 = add i32 %a0, %c2
  ret i32 %a1
}
