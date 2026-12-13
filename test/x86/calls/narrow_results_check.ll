; Calls the functions of narrow_results.ll, and counts the results that are
; not extended as LLVM's callers rely on.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@memory = global { i64, i64 } zeroinitializer
@failures = internal global i32 0

declare i32 @puts(ptr)
declare zeroext i1 @bool_vector(<4 x float>, i32)
declare zeroext i1 @bool_stack(i64, i64, i64, i64, i64, i64, i32)
declare zeroext i1 @bool_byval(ptr byval({ i64, i64 }), i32)
declare zeroext i1 @bool_variadic(i32, ...)
declare signext i7 @signed_wide(i128, i32)
declare signext i17 @signed_constant(i32)

define internal void @check(i32 %got, i32 %want, ptr %name) {
  %ok = icmp eq i32 %got, %want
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

@name_bool_vector = private constant [12 x i8] c"bool_vector\00"
@name_bool_stack = private constant [11 x i8] c"bool_stack\00"
@name_bool_byval = private constant [11 x i8] c"bool_byval\00"
@name_bool_variadic = private constant [14 x i8] c"bool_variadic\00"
@name_signed_wide = private constant [12 x i8] c"signed_wide\00"
@name_signed_constant = private constant [16 x i8] c"signed_constant\00"

define i32 @main() {
  %r0 = call zeroext i1 @bool_vector(<4 x float> zeroinitializer, i32 2)
  %e0 = zext i1 %r0 to i32
  call void @check(i32 %e0, i32 0, ptr @name_bool_vector)
  %r1 = call zeroext i1 @bool_stack(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i32 2)
  %e1 = zext i1 %r1 to i32
  call void @check(i32 %e1, i32 0, ptr @name_bool_stack)
  %r2 = call zeroext i1 @bool_byval(ptr byval({ i64, i64 }) @memory, i32 2)
  %e2 = zext i1 %r2 to i32
  call void @check(i32 %e2, i32 0, ptr @name_bool_byval)
  %r3 = call zeroext i1 (i32, ...) @bool_variadic(i32 2)
  %e3 = zext i1 %r3 to i32
  call void @check(i32 %e3, i32 0, ptr @name_bool_variadic)
  %r4 = call signext i7 @signed_wide(i128 1, i32 123)
  %e4 = sext i7 %r4 to i32
  call void @check(i32 %e4, i32 -5, ptr @name_signed_wide)
  %r5 = call signext i17 @signed_constant(i32 1)
  %e5 = sext i17 %r5 to i32
  call void @check(i32 %e5, i32 -5, ptr @name_signed_constant)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
