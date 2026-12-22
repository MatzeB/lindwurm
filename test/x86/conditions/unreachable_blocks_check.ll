; Execution checker for unreachable_blocks.ll. A failed check prints its
; name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)
declare i64 @dead_phi_input(i64, i64)
declare i64 @dead_loop(i64, i64)
declare ptr @dead_address(i64)
declare i64 @dead_terminators(i64)
declare i64 @forwarded_return(i64)

define i64 @twice(i64 %x) {
  %r = shl i64 %x, 1
  ret i64 %r
}

define i32 @personality(...) {
  ret i32 0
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

@n1 = private constant [15 x i8] c"dead_phi_input\00"
@n2 = private constant [10 x i8] c"dead_loop\00"
@n3 = private constant [13 x i8] c"dead_address\00"
@n4 = private constant [17 x i8] c"dead_terminators\00"
@n5 = private constant [17 x i8] c"forwarded_return\00"

define i32 @main() {
  %r1 = call i64 @dead_phi_input(i64 5, i64 100)
  %c1 = icmp eq i64 %r1, 120
  call void @check(i1 %c1, ptr @n1)
  %r2 = call i64 @dead_loop(i64 5, i64 100)
  %c2 = icmp eq i64 %r2, 110
  call void @check(i1 %c2, ptr @n2)
  %r3 = call ptr @dead_address(i64 0)
  %c3 = icmp ne ptr %r3, null
  call void @check(i1 %c3, ptr @n3)
  %r4 = call i64 @dead_terminators(i64 21)
  %c4 = icmp eq i64 %r4, 42
  call void @check(i1 %c4, ptr @n4)
  %r5 = call i64 @forwarded_return(i64 77)
  %c5 = icmp eq i64 %r5, 77
  call void @check(i1 %c5, ptr @n5)
  %f = load i32, ptr @failures
  ret i32 %f
}
