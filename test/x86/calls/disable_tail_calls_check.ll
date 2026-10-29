; Execution checker compiled by cg_test.py, independently of the tested module.
; @probe returns the address of a local of its own: called through a function
; that jumps to it, at the depth of a direct call from main, deeper where the
; function calls it. A failed check prints its name; main returns the number
; of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@name.disabled = private constant [9 x i8] c"disabled\00"
@name.musttail = private constant [18 x i8] c"disabled_musttail\00"
@name.notail = private constant [12 x i8] c"notail_call\00"
@name.join = private constant [14 x i8] c"disabled_join\00"
@name.enabled = private constant [13 x i8] c"enabled_join\00"

declare i32 @puts(ptr)
declare i64 @jumps()
declare i64 @disabled()
declare i64 @disabled_musttail()
declare i64 @notail_call()
declare i64 @disabled_join(i1)
declare i64 @enabled_join(i1)

define i64 @probe() noinline {
  %local = alloca i8
  store volatile i8 0, ptr %local
  %address = ptrtoint ptr %local to i64
  ret i64 %address
}

define internal void @check(ptr %name, i1 %ok) {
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

define i32 @main() {
  %jump = call i64 @jumps()
  %d = call i64 @disabled()
  %d.ok = icmp ult i64 %d, %jump
  call void @check(ptr @name.disabled, i1 %d.ok)
  %m = call i64 @disabled_musttail()
  %m.ok = icmp eq i64 %m, %jump
  call void @check(ptr @name.musttail, i1 %m.ok)
  %n = call i64 @notail_call()
  %n.ok = icmp ult i64 %n, %jump
  call void @check(ptr @name.notail, i1 %n.ok)
  %j0 = call i64 @disabled_join(i1 false)
  %j0.ok = icmp ult i64 %j0, %jump
  call void @check(ptr @name.join, i1 %j0.ok)
  %j1 = call i64 @disabled_join(i1 true)
  %j1.ok = icmp ult i64 %j1, %jump
  call void @check(ptr @name.join, i1 %j1.ok)
  %e0 = call i64 @enabled_join(i1 false)
  %e0.ok = icmp eq i64 %e0, %jump
  call void @check(ptr @name.enabled, i1 %e0.ok)
  %e1 = call i64 @enabled_join(i1 true)
  %e1.ok = icmp eq i64 %e1, %jump
  call void @check(ptr @name.enabled, i1 %e1.ok)
  %result = load i32, ptr @failures
  ret i32 %result
}
