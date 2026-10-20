; SPDX-License-Identifier: BSD-3-Clause
; Two application threads execute the same branch-heavy function.
target triple = "x86_64-unknown-linux-gnu"
declare i32 @pthread_create(ptr, ptr, ptr, ptr)
declare i32 @pthread_join(i64, ptr)
define ptr @work(ptr %arg) noinline {
entry:
  br label %loop
loop:
  %i = phi i32 [100000, %entry], [%next, %loop]
  %next = sub i32 %i, 1
  %again = icmp ne i32 %next, 0
  br i1 %again, label %loop, label %exit
exit:
  ret ptr null
}
define i32 @main() {
  %tid1 = alloca i64
  %tid2 = alloca i64
  %c1 = call i32 @pthread_create(ptr %tid1, ptr null, ptr @work, ptr null)
  %c2 = call i32 @pthread_create(ptr %tid2, ptr null, ptr @work, ptr null)
  %t1 = load i64, ptr %tid1
  %t2 = load i64, ptr %tid2
  %j1 = call i32 @pthread_join(i64 %t1, ptr null)
  %j2 = call i32 @pthread_join(i64 %t2, ptr null)
  %r1 = or i32 %c1, %c2
  %r2 = or i32 %j1, %j2
  %r = or i32 %r1, %r2
  ret i32 %r
}
