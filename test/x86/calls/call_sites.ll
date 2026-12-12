target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Functions whose exception tables have neighbouring call sites with one
; landing pad. step(n) throws the int n where the checker asks for it, and
; quiet() is nounwind. call_sites_check.ll throws from every call in turn.

@_ZTIi = external constant ptr
@cleaned = external global i32

declare void @step(i32)
declare void @quiet() nounwind
declare i32 @__gxx_personality_v0(...)
declare i32 @llvm.eh.typeid.for.p0(ptr)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()

; The first two invokes share an entry, over the nounwind call in between.
; step(3) has none of the landing pad, so it splits the entry: its exception
; must leave without the cleanup.
define void @one_cleanup() personality ptr @__gxx_personality_v0 {
entry:
  invoke void @step(i32 1) to label %a unwind label %cleanup
a:
  call void @quiet()
  invoke void @step(i32 2) to label %b unwind label %cleanup
b:
  call void @step(i32 3)
  invoke void @step(i32 4) to label %c unwind label %cleanup
c:
  call void @quiet()
  ret void
cleanup:
  %pad = landingpad { ptr, i32 } cleanup
  %n = load i32, ptr @cleaned
  %next = add i32 %n, 1
  store i32 %next, ptr @cleaned
  resume { ptr, i32 } %pad
}

; Both landing pads lead to one block, the first with a catch and the second
; without: the entries differ in the action and stay apart. Returns whether
; the catch was chosen.
define i32 @two_actions() personality ptr @__gxx_personality_v0 {
entry:
  invoke void @step(i32 1) to label %a unwind label %catching
a:
  invoke void @step(i32 2) to label %b unwind label %cleaning
b:
  ret i32 0
catching:
  %p = landingpad { ptr, i32 } catch ptr @_ZTIi
  br label %landed
cleaning:
  %q = landingpad { ptr, i32 } cleanup
  br label %landed
landed:
  %pad = phi { ptr, i32 } [ %p, %catching ], [ %q, %cleaning ]
  %selector = extractvalue { ptr, i32 } %pad, 1
  %int = call i32 @llvm.eh.typeid.for.p0(ptr @_ZTIi)
  %is_int = icmp eq i32 %selector, %int
  br i1 %is_int, label %caught, label %out
caught:
  %exception = extractvalue { ptr, i32 } %pad, 0
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  call void @__cxa_end_catch()
  ret i32 1
out:
  %n = load i32, ptr @cleaned
  %next = add i32 %n, 1
  store i32 %next, ptr @cleaned
  resume { ptr, i32 } %pad
}

; The cleanup's block also takes a value that depends on the invoke, so one
; landing pad moves it into place and stays, the other may go.
define void @two_values(i32 %x) personality ptr @__gxx_personality_v0 {
entry:
  invoke void @step(i32 1) to label %a unwind label %first
a:
  invoke void @step(i32 2) to label %b unwind label %second
b:
  ret void
first:
  %p = landingpad { ptr, i32 } cleanup
  br label %cleanup
second:
  %q = landingpad { ptr, i32 } cleanup
  br label %cleanup
cleanup:
  %pad = phi { ptr, i32 } [ %p, %first ], [ %q, %second ]
  %by = phi i32 [ %x, %first ], [ 7, %second ]
  %n = load i32, ptr @cleaned
  %next = add i32 %n, %by
  store i32 %next, ptr @cleaned
  resume { ptr, i32 } %pad
}
