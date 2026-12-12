target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Runs the functions of call_sites.ll with an exception from each of their
; calls. A case fails if another int came out, the cleanups ran another
; number of times or the function returned another value. An exception from
; a call that has no entry at all terminates the program.

@_ZTIi = external constant ptr
@failures = internal global i32 0
@throw_at = internal global i32 0
@cleaned = global i32 0
@name0 = private constant [9 x i8] c"no throw\00"
@name1 = private constant [13 x i8] c"first of two\00"
@name2 = private constant [14 x i8] c"second of two\00"
@name3 = private constant [21 x i8] c"between landing pads\00"
@name4 = private constant [10 x i8] c"behind it\00"
@name5 = private constant [18 x i8] c"actions, no throw\00"
@name6 = private constant [7 x i8] c"caught\00"
@name7 = private constant [11 x i8] c"cleaned up\00"
@name8 = private constant [17 x i8] c"values, no throw\00"
@name9 = private constant [12 x i8] c"first value\00"
@name10 = private constant [13 x i8] c"second value\00"

declare i32 @puts(ptr)
declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr) noreturn
declare i32 @__gxx_personality_v0(...)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()
declare void @one_cleanup()
declare i32 @two_actions()
declare void @two_values(i32)

define void @step(i32 %n) noinline {
  %at = load i32, ptr @throw_at
  %now = icmp eq i32 %n, %at
  br i1 %now, label %throw, label %done
throw:
  %exception = call ptr @__cxa_allocate_exception(i64 4)
  store i32 %n, ptr %exception
  call void @__cxa_throw(ptr %exception, ptr @_ZTIi, ptr null)
  unreachable
done:
  ret void
}

define void @quiet() noinline nounwind {
  ret void
}

define i32 @call_one() {
  call void @one_cleanup()
  ret i32 0
}

define i32 @call_values() {
  call void @two_values(i32 5)
  ret i32 0
}

define void @check(ptr %name, ptr %function, i32 %at, i32 %thrown, i32 %cleaned, i32 %returned) noinline personality ptr @__gxx_personality_v0 {
entry:
  store i32 %at, ptr @throw_at
  store i32 0, ptr @cleaned
  %value = invoke i32 %function() to label %done unwind label %caught
caught:
  %pad = landingpad { ptr, i32 } catch ptr @_ZTIi
  %exception = extractvalue { ptr, i32 } %pad, 0
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  %int = load i32, ptr %object
  call void @__cxa_end_catch()
  br label %done
done:
  %got = phi i32 [ 0, %entry ], [ %int, %caught ]
  %result = phi i32 [ %value, %entry ], [ 0, %caught ]
  %count = load i32, ptr @cleaned
  %same_int = icmp eq i32 %got, %thrown
  %same_count = icmp eq i32 %count, %cleaned
  %same_result = icmp eq i32 %result, %returned
  %both = and i1 %same_int, %same_count
  %good = and i1 %both, %same_result
  br i1 %good, label %out, label %failed
failed:
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  call i32 @puts(ptr %name)
  br label %out
out:
  ret void
}

define i32 @main() {
  call void @check(ptr @name0, ptr @call_one, i32 0, i32 0, i32 0, i32 0)
  call void @check(ptr @name1, ptr @call_one, i32 1, i32 1, i32 1, i32 0)
  call void @check(ptr @name2, ptr @call_one, i32 2, i32 2, i32 1, i32 0)
  call void @check(ptr @name3, ptr @call_one, i32 3, i32 3, i32 0, i32 0)
  call void @check(ptr @name4, ptr @call_one, i32 4, i32 4, i32 1, i32 0)
  call void @check(ptr @name5, ptr @two_actions, i32 0, i32 0, i32 0, i32 0)
  call void @check(ptr @name6, ptr @two_actions, i32 1, i32 0, i32 0, i32 1)
  call void @check(ptr @name7, ptr @two_actions, i32 2, i32 2, i32 1, i32 0)
  call void @check(ptr @name8, ptr @call_values, i32 0, i32 0, i32 0, i32 0)
  call void @check(ptr @name9, ptr @call_values, i32 1, i32 1, i32 5, i32 0)
  call void @check(ptr @name10, ptr @call_values, i32 2, i32 2, i32 7, i32 0)
  %n = load i32, ptr @failures
  ret i32 %n
}
