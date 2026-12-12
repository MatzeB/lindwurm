target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Calls the functions of last_call.ll. leave() walks the stack, as a profiler
; or a crash handler does, and notes the functions the unwinder finds, then
; throws its argument. A case fails if another function than the one called
; or its caller was found there, another int was caught, the cleanup ran
; another number of times, or a value of the checker got lost.

@_ZTIi = external constant ptr
@failures = internal global i32 0
@cleaned = global i32 0
@depth = internal global i64 0
@frames = internal global [4 x i64] zeroinitializer
@seed = global i64 1234567
@name0 = private constant [18 x i8] c"end of a function\00"
@name1 = private constant [21 x i8] c"before a landing pad\00"
@name2 = private constant [16 x i8] c"first cold path\00"
@name3 = private constant [23 x i8] c"arguments on the stack\00"
@name4 = private constant [15 x i8] c"last cold path\00"
@name5 = private constant [13 x i8] c"no exception\00"

declare i32 @puts(ptr)
declare i32 @_Unwind_Backtrace(ptr, ptr)
declare i64 @_Unwind_GetRegionStart(ptr)
declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr) noreturn
declare i32 @__gxx_personality_v0(...)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()
declare void @ends_function(i32)
declare void @before_landing_pad(i32)
declare void @cold_paths(i32)

define i32 @keep(i32 %n) noinline {
  ret i32 %n
}

define internal i32 @note(ptr %context, ptr %unused) uwtable {
  %n = load i64, ptr @depth
  %more = icmp ult i64 %n, 4
  br i1 %more, label %store, label %out
store:
  %start = call i64 @_Unwind_GetRegionStart(ptr %context)
  %slot = getelementptr i64, ptr @frames, i64 %n
  store i64 %start, ptr %slot
  %next = add i64 %n, 1
  store i64 %next, ptr @depth
  br label %out
out:
  ret i32 0
}

; The frames noted: this one, the function under test, the checker.
define void @leave(i32 %n) noinline noreturn uwtable {
  store i64 0, ptr @depth
  %code = call i32 @_Unwind_Backtrace(ptr @note, ptr null)
  %exception = call ptr @__cxa_allocate_exception(i64 4)
  store i32 %n, ptr %exception
  call void @__cxa_throw(ptr %exception, ptr @_ZTIi, ptr null)
  unreachable
}

define void @leave_stack(i32 %n, i32 %b, i32 %c, i32 %d, i32 %e, i32 %f, i64 %x, i64 %y, i64 %z) noinline noreturn uwtable {
  store i64 0, ptr @depth
  %code = call i32 @_Unwind_Backtrace(ptr @note, ptr null)
  %xy = add i64 %x, %y
  %xyz = add i64 %xy, %z
  %passed = icmp eq i64 %xyz, 24
  %thrown = select i1 %passed, i32 %n, i32 -1
  %exception = call ptr @__cxa_allocate_exception(i64 4)
  store i32 %thrown, ptr %exception
  call void @__cxa_throw(ptr %exception, ptr @_ZTIi, ptr null)
  unreachable
}

define void @check(ptr %name, ptr %function, i32 %n, i32 %thrown, i32 %cleaned) noinline uwtable personality ptr @__gxx_personality_v0 {
entry:
  store i32 0, ptr @cleaned
  %s = load volatile i64, ptr @seed
  %kept = mul i64 %s, 3
  invoke void %function(i32 %n) to label %done unwind label %caught
caught:
  %pad = landingpad { ptr, i32 } catch ptr @_ZTIi
  %exception = extractvalue { ptr, i32 } %pad, 0
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  %int = load i32, ptr %object
  call void @__cxa_end_catch()
  %f1 = load i64, ptr getelementptr (i64, ptr @frames, i64 1)
  %f2 = load i64, ptr getelementptr (i64, ptr @frames, i64 2)
  %callee = ptrtoint ptr %function to i64
  %is_callee = icmp eq i64 %f1, %callee
  %is_check = icmp eq i64 %f2, ptrtoint (ptr @check to i64)
  %walked = and i1 %is_callee, %is_check
  br label %done
done:
  %got = phi i32 [ 0, %entry ], [ %int, %caught ]
  %trace = phi i1 [ true, %entry ], [ %walked, %caught ]
  %count = load i32, ptr @cleaned
  %t = load volatile i64, ptr @seed
  %again = mul i64 %t, 3
  %same_value = icmp eq i64 %kept, %again
  %same_int = icmp eq i32 %got, %thrown
  %same_count = icmp eq i32 %count, %cleaned
  %a = and i1 %same_int, %same_count
  %b = and i1 %a, %trace
  %good = and i1 %b, %same_value
  br i1 %good, label %out, label %failed
failed:
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  call i32 @puts(ptr %name)
  br label %out
out:
  ret void
}

define i32 @main() {
  call void @check(ptr @name0, ptr @ends_function, i32 5, i32 5, i32 0)
  call void @check(ptr @name1, ptr @before_landing_pad, i32 6, i32 6, i32 6)
  call void @check(ptr @name2, ptr @cold_paths, i32 1, i32 1, i32 0)
  call void @check(ptr @name3, ptr @cold_paths, i32 2, i32 2, i32 0)
  call void @check(ptr @name4, ptr @cold_paths, i32 3, i32 3, i32 0)
  call void @check(ptr @name5, ptr @cold_paths, i32 4, i32 0, i32 0)
  %n = load i32, ptr @failures
  ret i32 %n
}
