target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@src = private constant [16 x double] [double 1.0, double -1.0, double 2.0, double -1.0, double 3.0, double -1.0, double 4.0, double -1.0, double 5.0, double -1.0, double 6.0, double -1.0, double 7.0, double -1.0, double 8.0, double -1.0], align 8
@scattered = private global [16 x double] zeroinitializer, align 8
@packed = private global [8 x double] zeroinitializer, align 8
@failures = internal global i32 0
@column = private constant [11 x i8] c"lane store\00"
@whole = private constant [13 x i8] c"packed store\00"
@untouched = private constant [15 x i8] c"untouched lane\00"

declare void @column_scatter(ptr, ptr)
declare void @column_packed(ptr, ptr)
declare i32 @puts(ptr)

define internal void @check(i1 %matches, ptr %message) {
  br i1 %matches, label %done, label %failed
failed:
  %unused = call i32 @puts(ptr %message)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
entry:
  call void @column_scatter(ptr @src, ptr @scattered)
  call void @column_packed(ptr @src, ptr @packed)
  br label %lanes
lanes:
  %i = phi i64 [0, %entry], [%next, %lanes]
  %even = shl i64 %i, 1
  %odd = add i64 %even, 1
  %index = add i64 %even, 2
  %want = uitofp i64 %index to double
  %p = getelementptr double, ptr @scattered, i64 %even
  %q = getelementptr double, ptr @packed, i64 %i
  %r = getelementptr double, ptr @scattered, i64 %odd
  %a = load double, ptr %p
  %b = load double, ptr %q
  %c = load double, ptr %r
  %a_ok = fcmp oeq double %want, %a
  %b_ok = fcmp oeq double %want, %b
  %c_ok = fcmp oeq double 0.0, %c
  call void @check(i1 %a_ok, ptr @column)
  call void @check(i1 %b_ok, ptr @whole)
  call void @check(i1 %c_ok, ptr @untouched)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 8
  br i1 %done, label %exit, label %lanes
exit:
  %ret = load i32, ptr @failures
  ret i32 %ret
}
