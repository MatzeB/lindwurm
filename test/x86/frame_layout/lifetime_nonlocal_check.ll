target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"

@_ZTIi = external constant ptr
@failures = internal global i32 0
@direct = private constant [7 x i8] c"direct\00"
@indirect = private constant [9 x i8] c"indirect\00"
@normal = private constant [7 x i8] c"normal\00"
@unwind = private constant [7 x i8] c"unwind\00"

declare i32 @puts(ptr)
declare i32 @resume_direct()
declare i32 @resume_indirect(ptr)
declare i32 @_setjmp(ptr) returns_twice
declare i64 @one_sided_invoke(i1)
declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr) noreturn

define i64 @fill_and_read(ptr %slot, i64 %value) {
  store volatile i64 %value, ptr %slot, align 8
  %saved = load volatile i64, ptr %slot, align 8
  ret i64 %saved
}

define void @throw_if(ptr %slot, i1 %throws) {
  br i1 %throws, label %throw, label %normal
throw:
  %value = load volatile i32, ptr %slot, align 8
  %exception = call ptr @__cxa_allocate_exception(i64 4)
  store i32 %value, ptr %exception, align 4
  call void @__cxa_throw(ptr %exception, ptr @_ZTIi, ptr null)
  unreachable
normal:
  ret void
}

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %r = call i32 @resume_direct()
  %direct = icmp eq i32 %r, 65
  call void @check(i1 %direct, ptr @direct)
  %s = call i32 @resume_indirect(ptr @_setjmp)
  %indirect = icmp eq i32 %s, 64
  call void @check(i1 %indirect, ptr @indirect)
  %n = call i64 @one_sided_invoke(i1 false)
  %normal = icmp eq i64 %n, 11
  call void @check(i1 %normal, ptr @normal)
  %u = call i64 @one_sided_invoke(i1 true)
  %unwind = icmp eq i64 %u, 60
  call void @check(i1 %unwind, ptr @unwind)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
