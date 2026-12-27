; Calls whose target is in its stack slot only, after two calls, read it
; from there (`call *mem`, x86/mutate.py:fold_reload()): with an argument
; and a result, stack arguments, a dynamic allocation, a variadic call, and
; two results. call_target_reload_check.ll runs them.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @g()

@keep = global ptr null

define i64 @folded(ptr %p, i64 %x) {
  call void @g()
  call void @g()
  %r = call i64 %p(i64 %x)
  %s = add i64 %r, %x
  ret i64 %s
}

define i64 @read_after(ptr %p, i64 %x) {
  call void @g()
  call void @g()
  %r = call i64 %p(i64 %x)
  store ptr %p, ptr @keep
  %s = add i64 %r, %x
  ret i64 %s
}

define i64 @stack_arguments(ptr %p, i64 %x) {
  call void @g()
  call void @g()
  %r = call i64 %p(i64 %x, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7)
  %s = add i64 %r, %x
  ret i64 %s
}

define i64 @dynamic(ptr %p, i64 %x, i64 %n) {
  %a = alloca i8, i64 %n
  store i8 7, ptr %a
  call void @g()
  call void @g()
  %r = call i64 %p(ptr %a)
  %s = add i64 %r, %x
  ret i64 %s
}

define i64 @variadic(ptr %p, i64 %x) {
  call void @g()
  call void @g()
  %r = call i64 (i64, ...) %p(i64 %x, double 2.0)
  %s = add i64 %r, %x
  ret i64 %s
}

define i64 @pair(ptr %p, i64 %x) {
  call void @g()
  call void @g()
  %r = call { i64, i64 } %p(i64 %x)
  %a = extractvalue { i64, i64 } %r, 0
  %b = extractvalue { i64, i64 } %r, 1
  %c = mul i64 %a, %b
  %s = add i64 %c, %x
  ret i64 %s
}
