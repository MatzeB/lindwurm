; Calls each middle function of unwind_frames.ll with values of its own in
; callee-saved registers, catches the int it throws, and checks the values:
; the unwinder restores them from the rows of the frames in between. It
; catches by type, by a catch-all, and by choosing between two types by the
; selector. A failed check prints its name, and the exit status counts the
; failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@_ZTIi = external constant ptr
@seed = global [6 x i64] [i64 101, i64 202, i64 303, i64 404, i64 505, i64 606]
@format = private constant [11 x i8] c"failed %s\0A\00"
@middle_name = private constant [7 x i8] c"middle\00"
@alloca_name = private constant [14 x i8] c"middle_alloca\00"
@loop_name = private constant [12 x i8] c"middle_loop\00"
@all_name = private constant [10 x i8] c"catch_all\00"
@typed_name = private constant [11 x i8] c"catch_type\00"
@cleanup_name = private constant [15 x i8] c"middle_cleanup\00"
@_ZTIc = external constant ptr
@cleanups = external global i64

declare void @middle(i64)
declare void @middle_alloca(i64)
declare void @middle_loop(i64)
declare void @middle_cleanup(i64)
declare i32 @llvm.eh.typeid.for.p0(ptr)
declare i32 @__gxx_personality_v0(...)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()
declare i32 @printf(ptr, ...)

; 0 when the values survived the exception and it was the int 42.
define i32 @check(ptr %function) personality ptr @__gxx_personality_v0 {
entry:
  %p1 = getelementptr i64, ptr @seed, i64 1
  %p2 = getelementptr i64, ptr @seed, i64 2
  %p3 = getelementptr i64, ptr @seed, i64 3
  %p4 = getelementptr i64, ptr @seed, i64 4
  %p5 = getelementptr i64, ptr @seed, i64 5
  %v0 = load volatile i64, ptr @seed
  %v1 = load volatile i64, ptr %p1
  %v2 = load volatile i64, ptr %p2
  %v3 = load volatile i64, ptr %p3
  %v4 = load volatile i64, ptr %p4
  %v5 = load volatile i64, ptr %p5
  invoke void %function(i64 %v0)
          to label %returned unwind label %caught

returned:
  ret i32 1

caught:
  %pad = landingpad { ptr, i32 }
          catch ptr @_ZTIi
  %exception = extractvalue { ptr, i32 } %pad, 0
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  %thrown = load i32, ptr %object
  call void @__cxa_end_catch()
  %c0 = icmp eq i64 %v0, 101
  %c1 = icmp eq i64 %v1, 202
  %c2 = icmp eq i64 %v2, 303
  %c3 = icmp eq i64 %v3, 404
  %c4 = icmp eq i64 %v4, 505
  %c5 = icmp eq i64 %v5, 606
  %c6 = icmp eq i32 %thrown, 42
  %a0 = and i1 %c0, %c1
  %a1 = and i1 %a0, %c2
  %a2 = and i1 %a1, %c3
  %a3 = and i1 %a2, %c4
  %a4 = and i1 %a3, %c5
  %a5 = and i1 %a4, %c6
  %result = select i1 %a5, i32 0, i32 1
  ret i32 %result
}

; 0 when a catch-all caught the exception and the values survived.
define i32 @check_all(ptr %function) personality ptr @__gxx_personality_v0 {
entry:
  %p1 = getelementptr i64, ptr @seed, i64 1
  %p2 = getelementptr i64, ptr @seed, i64 2
  %v0 = load volatile i64, ptr @seed
  %v1 = load volatile i64, ptr %p1
  %v2 = load volatile i64, ptr %p2
  invoke void %function(i64 %v0)
          to label %returned unwind label %caught

returned:
  ret i32 1

caught:
  %pad = landingpad { ptr, i32 }
          catch ptr null
  %exception = extractvalue { ptr, i32 } %pad, 0
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  call void @__cxa_end_catch()
  %c0 = icmp eq i64 %v0, 101
  %c1 = icmp eq i64 %v1, 202
  %c2 = icmp eq i64 %v2, 303
  %a0 = and i1 %c0, %c1
  %a1 = and i1 %a0, %c2
  %result = select i1 %a1, i32 0, i32 1
  ret i32 %result
}

; 0 when the selector names the int among a char and an int.
define i32 @check_type(ptr %function) personality ptr @__gxx_personality_v0 {
entry:
  %v0 = load volatile i64, ptr @seed
  invoke void %function(i64 %v0)
          to label %returned unwind label %caught

returned:
  ret i32 1

caught:
  %pad = landingpad { ptr, i32 }
          catch ptr @_ZTIc
          catch ptr @_ZTIi
  %exception = extractvalue { ptr, i32 } %pad, 0
  %selector = extractvalue { ptr, i32 } %pad, 1
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  call void @__cxa_end_catch()
  %int = call i32 @llvm.eh.typeid.for.p0(ptr @_ZTIi)
  %matched = icmp eq i32 %selector, %int
  %result = select i1 %matched, i32 0, i32 1
  ret i32 %result
}

define i32 @report_with(ptr %checker, ptr %function, ptr %name) {
  %failed = call i32 %checker(ptr %function)
  %bad = icmp ne i32 %failed, 0
  br i1 %bad, label %print, label %done
print:
  %n = call i32 (ptr, ...) @printf(ptr @format, ptr %name)
  br label %done
done:
  ret i32 %failed
}

define i32 @report(ptr %function, ptr %name) {
  %failed = call i32 @check(ptr %function)
  %bad = icmp ne i32 %failed, 0
  br i1 %bad, label %print, label %done
print:
  %n = call i32 (ptr, ...) @printf(ptr @format, ptr %name)
  br label %done
done:
  ret i32 %failed
}

define i32 @main() {
  %f0 = call i32 @report(ptr @middle, ptr @middle_name)
  %f1 = call i32 @report(ptr @middle_alloca, ptr @alloca_name)
  %f2 = call i32 @report(ptr @middle_loop, ptr @loop_name)
  %f3 = call i32 @report_with(ptr @check_all, ptr @middle, ptr @all_name)
  %f4 = call i32 @report_with(ptr @check_type, ptr @middle, ptr @typed_name)
  %f5 = call i32 @report(ptr @middle_cleanup, ptr @cleanup_name)
  %ran = load volatile i64, ptr @cleanups
  %once = icmp eq i64 %ran, 1
  %f6 = select i1 %once, i32 0, i32 1
  %s0 = add i32 %f0, %f1
  %s1 = add i32 %s0, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  %s4 = add i32 %s3, %f5
  %s5 = add i32 %s4, %f6
  ret i32 %s5
}
