; One of two modules that define the same inline variable, `@shared`, and
; its initializer, keyed to it in its comdat: the linker keeps one copy, and
; with it one initializer (structor_comdat_check.ll).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

$shared = comdat any

@shared = linkonce_odr global i32 0, comdat, align 4
@keyed_runs = external global i32
@plain_runs = external global i32

@llvm.global_ctors = appending global [2 x { i32, ptr, ptr }] [
  { i32, ptr, ptr } { i32 65535, ptr @init_shared, ptr @shared },
  { i32, ptr, ptr } { i32 65535, ptr @init_b, ptr null }]

define internal void @init_shared() comdat($shared) {
  %runs = load i32, ptr @keyed_runs, align 4
  %next = add i32 %runs, 1
  store i32 %next, ptr @keyed_runs, align 4
  store i32 42, ptr @shared, align 4
  ret void
}

define internal void @init_b() {
  %runs = load i32, ptr @plain_runs, align 4
  %next = add i32 %runs, 1
  store i32 %next, ptr @plain_runs, align 4
  ret void
}
