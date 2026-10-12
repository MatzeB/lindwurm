; Runs Ack of regalloc_carried_call_result.ll: Ack(1, n) = n + 2,
; Ack(2, n) = 2n + 3, Ack(3, n) = 2^(n + 3) - 3. A failed check prints its
; number, and the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"

declare i32 @printf(ptr, ...)
declare i32 @Ack(i32, i32)

define i32 @check(i32 %number, i32 %m, i32 %n, i32 %expected, i32 %failures) {
  %r = call i32 @Ack(i32 %m, i32 %n)
  %ok = icmp eq i32 %r, %expected
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %f = add i32 %failures, 1
  ret i32 %f
pass:
  ret i32 %failures
}

define i32 @main() {
  %f1 = call i32 @check(i32 1, i32 0, i32 0, i32 1, i32 0)
  %f2 = call i32 @check(i32 2, i32 0, i32 41, i32 42, i32 %f1)
  %f3 = call i32 @check(i32 3, i32 1, i32 0, i32 2, i32 %f2)
  %f4 = call i32 @check(i32 4, i32 1, i32 5, i32 7, i32 %f3)
  %f5 = call i32 @check(i32 5, i32 2, i32 3, i32 9, i32 %f4)
  %f6 = call i32 @check(i32 6, i32 3, i32 3, i32 61, i32 %f5)
  %f7 = call i32 @check(i32 7, i32 3, i32 7, i32 1021, i32 %f6)
  ret i32 %f7
}
