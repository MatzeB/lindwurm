; An indirect sibling call after a frame-bearing helper and a fixed RBX
; target. The target throws; the removed wrapper must leave its caller's
; frame and saved registers available to the unwinder.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@_ZTIi = external constant ptr
@name = private constant [21 x i8] c"indirect tail unwind\00"
declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()
declare i32 @__gxx_personality_v0(...)
declare i32 @puts(ptr)

define void @helper() noinline {
  call void asm sideeffect "", "~{memory}"()
  ret void
}

define i64 @throw_value(i64 %value) noinline {
  %exception = call ptr @__cxa_allocate_exception(i64 4)
  %integer = trunc i64 %value to i32
  store i32 %integer, ptr %exception
  call void @__cxa_throw(ptr %exception, ptr @_ZTIi, ptr null)
  unreachable
}

define i64 @indirect_unwind(ptr %fn, i64 %value) noinline {
  %held = call ptr asm sideeffect "", "={rbx},0"(ptr %fn)
  call void @helper()
  %result = tail call i64 %held(i64 %value)
  ret i64 %result
}

define i32 @main() personality ptr @__gxx_personality_v0 {
entry:
  %sentinel = call i64 asm sideeffect "", "={rbx},0"(i64 123456789)
  %result = invoke i64 @indirect_unwind(ptr @throw_value, i64 42)
          to label %failed unwind label %caught
caught:
  %pad = landingpad { ptr, i32 } catch ptr @_ZTIi
  %exception = extractvalue { ptr, i32 } %pad, 0
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  %value = load i32, ptr %object
  call void @__cxa_end_catch()
  %preserved = call i64 asm sideeffect "movq $1, $0", "=r,{rbx}"(i64 %sentinel)
  %integer.ok = icmp eq i32 %value, 42
  %saved.ok = icmp eq i64 %preserved, 123456789
  %ok = and i1 %integer.ok, %saved.ok
  br i1 %ok, label %passed, label %failed
failed:
  call i32 @puts(ptr @name)
  ret i32 1
passed:
  ret i32 0
}
