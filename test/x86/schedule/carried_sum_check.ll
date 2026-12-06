target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@data = private constant [4 x i16] [i16 3, i16 -1, i16 2, i16 11], align 2
@failures = internal global i32 0
@label = private constant [17 x i8] c"loop-carried sum\00"

declare i32 @sum(ptr, i64, i16, i32)
declare i32 @unobserved_sum(ptr, i64, i32)
declare i32 @puts(ptr)

define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %bad
bad:
  %unused = call i32 @puts(ptr @label)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %r1 = call i32 @sum(ptr @data, i64 1, i16 7, i32 13)
  %ok1 = icmp eq i32 %r1, 23
  call void @check(i1 %ok1)
  %r2 = call i32 @sum(ptr @data, i64 4, i16 -1, i32 -3)
  %ok2 = icmp eq i32 %r2, 327688
  call void @check(i1 %ok2)
  %r3 = call i32 @unobserved_sum(ptr @data, i64 1, i32 5)
  %ok3 = icmp eq i32 %r3, 65545
  call void @check(i1 %ok3)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
