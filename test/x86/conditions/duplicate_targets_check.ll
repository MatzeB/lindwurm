; Execution checker for duplicate_targets.ll; the expected results are
; llc's. A failed check prints its name; main returns the number of
; failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)
declare i64 @f(i64, i64, i64, i64, i64, i64)

define i64 @g(i64 %x) {
  %m = mul i64 %x, 31
  %r = xor i64 %m, 7
  ret i64 %r
}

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

@n1 = private constant [3 x i8] c"f1\00"
@n2 = private constant [3 x i8] c"f2\00"
@n3 = private constant [3 x i8] c"f3\00"

define i32 @main() {
  %r1 = call i64 @f(i64 41, i64 7, i64 12, i64 3, i64 99, i64 5)
  %r2 = call i64 @f(i64 63, i64 -1, i64 5, i64 8, i64 1234, i64 0)
  %r3 = call i64 @f(i64 20, i64 77, i64 30, i64 1, i64 -5, i64 2)
  %c1 = icmp eq i64 %r1, -2433716604246474
  call void @check(i1 %c1, ptr @n1)
  %c2 = icmp eq i64 %r2, -1899430967027629
  call void @check(i1 %c2, ptr @n2)
  %c3 = icmp eq i64 %r3, 369129364906430
  call void @check(i1 %c3, ptr @n3)
  %f = load i32, ptr @failures
  ret i32 %f
}
