; Runs the functions of vector_variable_index.ll: a failed check prints its
; number, and the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"
@i32s = global [4 x i32] [i32 10, i32 11, i32 12, i32 13], align 4
@f64s = global [4 x double] [double 1.5, double 2.5, double 3.5, double 4.5], align 8
@f32s = global [3 x float] [float 0.25, float 0.5, float 0.75], align 4
@i16s = global [8 x i16] [i16 0, i16 1, i16 2, i16 3, i16 4, i16 5, i16 6, i16 7], align 2

declare i32 @printf(ptr, ...)
declare i32 @extract_v4i32(ptr, i64)
declare double @extract_v4f64(ptr, i32)
declare float @extract_v3f32(ptr, i64)
declare void @insert_v8i16(ptr, i16, i32)
declare double @first_above(ptr, double)

define i32 @check(i32 %number, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %r = add i32 %failures, 1
  ret i32 %r
pass:
  ret i32 %failures
}

define i32 @main() {
  %a = call i32 @extract_v4i32(ptr @i32s, i64 2)
  %a.ok = icmp eq i32 %a, 12
  %f0 = call i32 @check(i32 1, i1 %a.ok, i32 0)
  %b = call double @extract_v4f64(ptr @f64s, i32 3)
  %b.ok = fcmp oeq double %b, 4.5
  %f1 = call i32 @check(i32 2, i1 %b.ok, i32 %f0)
  %c = call double @extract_v4f64(ptr @f64s, i32 0)
  %c.ok = fcmp oeq double %c, 1.5
  %f2 = call i32 @check(i32 3, i1 %c.ok, i32 %f1)
  %d = call float @extract_v3f32(ptr @f32s, i64 1)
  %d.ok = fcmp oeq float %d, 0.5
  %f3 = call i32 @check(i32 4, i1 %d.ok, i32 %f2)
  call void @insert_v8i16(ptr @i16s, i16 99, i32 5)
  %e.p = getelementptr inbounds [8 x i16], ptr @i16s, i64 0, i64 5
  %e = load i16, ptr %e.p
  %e.ok = icmp eq i16 %e, 99
  %f4 = call i32 @check(i32 5, i1 %e.ok, i32 %f3)
  %n.p = getelementptr inbounds [8 x i16], ptr @i16s, i64 0, i64 4
  %n = load i16, ptr %n.p
  %n.ok = icmp eq i16 %n, 4
  %f5 = call i32 @check(i32 6, i1 %n.ok, i32 %f4)
  %g = call double @first_above(ptr @f64s, double 3.0)
  %g.ok = fcmp oeq double %g, 3.5
  %f6 = call i32 @check(i32 7, i1 %g.ok, i32 %f5)
  %h = call double @first_above(ptr @f64s, double 1.0)
  %h.ok = fcmp oeq double %h, 1.5
  %f7 = call i32 @check(i32 8, i1 %h.ok, i32 %f6)
  ret i32 %f7
}
