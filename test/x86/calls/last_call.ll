target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Functions and blocks that end in a call that does not return: its return
; address belongs to what comes next, another function, a landing pad or a
; block with another frame. The test also drops all alignment, which puts the
; next function directly behind the call. last_call_check.ll looks at each
; frame while the call runs and catches what the call throws.

declare void @leave(i32) noreturn
declare void @leave_stack(i32, i32, i32, i32, i32, i32, i64, i64, i64) noreturn
declare i32 @keep(i32)
declare i32 @__gxx_personality_v0(...)
@cleaned = external global i32

; No instruction, so the next function has the same address. A frame
; description of this one would hide that of the next from the unwinder with
; LLD, which keeps the first one at an address.
define void @empty() uwtable {
  unreachable
}

; The call is the last instruction of the function, which has a frame.
define void @ends_function(i32 %n) uwtable {
  %a = call i32 @keep(i32 %n)
  %b = call i32 @keep(i32 %a)
  %sum = add i32 %a, %b
  %half = lshr i32 %sum, 1
  call void @leave(i32 %half)
  unreachable
}

; What follows has another frame, and a table that covers none of this.
define i32 @follows(i32 %n) uwtable personality ptr @__gxx_personality_v0 {
entry:
  %r = invoke i32 @keep(i32 %n) to label %done unwind label %cleanup
done:
  ret i32 %r
cleanup:
  %pad = landingpad { ptr, i32 } cleanup
  store i32 -1, ptr @cleaned
  resume { ptr, i32 } %pad
}

; The return address is that of the landing pad.
define void @before_landing_pad(i32 %n) uwtable personality ptr @__gxx_personality_v0 {
entry:
  %a = call i32 @keep(i32 %n)
  invoke void @leave(i32 %a) to label %never unwind label %cleanup
never:
  unreachable
cleanup:
  %pad = landingpad { ptr, i32 } cleanup
  %old = load i32, ptr @cleaned
  %new = add i32 %old, %a
  store i32 %new, ptr @cleaned
  resume { ptr, i32 } %pad
}

; Cold paths one after the other: one passes arguments on the stack, so the
; stack pointer is elsewhere than in the blocks around it.
define i32 @cold_paths(i32 %n) uwtable {
entry:
  %a = call i32 @keep(i32 %n)
  switch i32 %a, label %fine [
    i32 1, label %first
    i32 2, label %second
    i32 3, label %third
  ]
first:
  call void @leave(i32 1)
  unreachable
second:
  call void @leave_stack(i32 2, i32 0, i32 0, i32 0, i32 0, i32 0, i64 7, i64 8, i64 9)
  unreachable
third:
  call void @leave(i32 3)
  unreachable
fine:
  %b = call i32 @keep(i32 %a)
  %sum = add i32 %a, %b
  ret i32 %sum
}
