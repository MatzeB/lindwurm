; Runs the functions of system_state.ll that user code may run on a machine with
; AVX: a failed check prints its name, and the exit status counts the
; failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @extended_control(i32)
declare i32 @puts(ptr)

@failures = internal global i32 0
@name_control = private constant [17 x i8] c"extended_control\00"

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %fail

fail:
  %printed = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures, align 4
  %next = add i32 %count, 1
  store i32 %next, ptr @failures, align 4
  br label %done

done:
  ret void
}

; XCR0 always enables the x87 state, on a machine with AVX the SSE and AVX
; states as well, and has no bits from 63 up.
define internal void @check_control() {
  %xcr0 = call i64 @extended_control(i32 0)
  %bits = and i64 %xcr0, -9223372036854775801
  %ok = icmp eq i64 %bits, 7
  call void @check(i1 %ok, ptr @name_control)
  ret void
}

define i32 @main() {
  call void @check_control()
  %failures = load i32, ptr @failures, align 4
  ret i32 %failures
}
