; Runs the functions of vector_piece_fallback.ll on values that convert
; exactly: a failed check prints its number, and the exit status counts the
; failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"
@d = global [4 x double] [double 1.5, double -2.25, double 3.0e10, double 0.0], align 8
@f = global [4 x float] zeroinitializer, align 4
@d2 = global [4 x double] zeroinitializer, align 8

declare i32 @printf(ptr, ...)
declare void @narrow(ptr, ptr)
declare void @widen(ptr, ptr)

define i32 @check(i32 %number, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %r = add i32 %failures, 1
  ret i32 %r
pass:
  ret i32 %failures
}

define i32 @lane(i32 %number, i64 %i, i32 %failures) {
  %dp = getelementptr inbounds [4 x double], ptr @d, i64 0, i64 %i
  %dv = load double, ptr %dp
  %fp = getelementptr inbounds [4 x float], ptr @f, i64 0, i64 %i
  %fv = load float, ptr %fp
  %wp = getelementptr inbounds [4 x double], ptr @d2, i64 0, i64 %i
  %wv = load double, ptr %wp
  %fe = fpext float %fv to double
  %c1 = fcmp oeq double %fe, %dv
  %c2 = fcmp oeq double %wv, %dv
  %ok = and i1 %c1, %c2
  %r = call i32 @check(i32 %number, i1 %ok, i32 %failures)
  ret i32 %r
}

define i32 @main() {
  call void @narrow(ptr @d, ptr @f)
  call void @widen(ptr @f, ptr @d2)
  %f0 = call i32 @lane(i32 1, i64 0, i32 0)
  %f1 = call i32 @lane(i32 2, i64 1, i32 %f0)
  %f2 = call i32 @lane(i32 3, i64 2, i32 %f1)
  %f3 = call i32 @lane(i32 4, i64 3, i32 %f2)
  ret i32 %f3
}
