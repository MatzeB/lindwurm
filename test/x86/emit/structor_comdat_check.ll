; Linked with structor_comdat_a.ll and structor_comdat_b.ll: the initializer
; of `@shared` ran once, each module's unkeyed one ran, and the one of
; priority 101 here ran before all of them. A failed check prints its name,
; and the exit status counts the failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@shared = external global i32
@keyed_runs = global i32 0, align 4
@plain_runs = global i32 0, align 4
@early_runs = internal global i32 -1, align 4
@failures = internal global i32 0

@llvm.global_ctors = appending global [1 x { i32, ptr, ptr }] [
  { i32, ptr, ptr } { i32 101, ptr @early, ptr null }]

@name_keyed = private constant [6 x i8] c"keyed\00"
@name_shared = private constant [7 x i8] c"shared\00"
@name_plain = private constant [6 x i8] c"plain\00"
@name_early = private constant [6 x i8] c"early\00"

declare i32 @puts(ptr)

; Runs first: no other initializer has run yet.
define internal void @early() {
  %keyed = load i32, ptr @keyed_runs, align 4
  %plain = load i32, ptr @plain_runs, align 4
  %runs = add i32 %keyed, %plain
  store i32 %runs, ptr @early_runs, align 4
  ret void
}

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %fail

fail:
  call i32 @puts(ptr %name)
  %count = load i32, ptr @failures, align 4
  %next = add i32 %count, 1
  store i32 %next, ptr @failures, align 4
  br label %done

done:
  ret void
}

define i32 @main() {
  %keyed = load i32, ptr @keyed_runs, align 4
  %keyed.ok = icmp eq i32 %keyed, 1
  call void @check(i1 %keyed.ok, ptr @name_keyed)
  %shared = load i32, ptr @shared, align 4
  %shared.ok = icmp eq i32 %shared, 42
  call void @check(i1 %shared.ok, ptr @name_shared)
  %plain = load i32, ptr @plain_runs, align 4
  %plain.ok = icmp eq i32 %plain, 2
  call void @check(i1 %plain.ok, ptr @name_plain)
  %early = load i32, ptr @early_runs, align 4
  %early.ok = icmp eq i32 %early, 0
  call void @check(i1 %early.ok, ptr @name_early)
  %failed = load i32, ptr @failures, align 4
  ret i32 %failed
}
