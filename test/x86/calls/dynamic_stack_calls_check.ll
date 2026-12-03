; Calls the functions of dynamic_stack_calls.ll: a failed check prints its
; name, and the exit status counts the failures. A leaked argument area moves
; RSP by 16 bytes per invoke; one the landing pad left would by 16 per catch.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@leak = external global i64
@failures = internal global i32 0
@invoke_name = private constant [12 x i8] c"invoke_loop\00"
@leak_name = private constant [5 x i8] c"leak\00"
@musttail_name = private constant [14 x i8] c"musttail_swap\00"
@tail_name = private constant [9 x i8] c"tail_vla\00"

declare i64 @invoke_loop(i64, i64)
declare i64 @musttail_swap(i64, i64, i64, i64, i64, i64, i64, i64)
declare i64 @tail_vla(i64)
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %r0 = call i64 @invoke_loop(i64 40, i64 100000)
  %ok0 = icmp eq i64 %r0, 34324656755
  call void @check(i1 %ok0, ptr @invoke_name)
  %moved = load i64, ptr @leak
  %ok1 = icmp eq i64 %moved, 0
  call void @check(i1 %ok1, ptr @leak_name)
  %r2 = call i64 @musttail_swap(i64 24, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8)
  %ok2 = icmp eq i64 %r2, 418
  call void @check(i1 %ok2, ptr @musttail_name)
  %r3 = call i64 @tail_vla(i64 33)
  %ok3 = icmp eq i64 %r3, 850
  call void @check(i1 %ok3, ptr @tail_name)
  %count = load i32, ptr @failures
  ret i32 %count
}
