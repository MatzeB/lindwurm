; Frames an exception unwinds through (doc/x86_unwind.md): each middle
; function keeps more values across a call that throws than there are
; caller-saved registers, so it uses the callee-saved ones, and the unwinder
; has to restore its caller's from the rows; middle_cleanup also runs a
; cleanup and resumes. unwind_frames_check.ll catches the exceptions and
; checks its own values in callee-saved registers.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@_ZTIi = external constant ptr
@m = global [8 x i64] [i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8]
@sink = global i64 0
@cleanups = global i64 0

declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr)

; Throws the int 42.
define void @thrower(i64 %s) {
  %e = call ptr @__cxa_allocate_exception(i64 4)
  store i32 42, ptr %e
  call void @__cxa_throw(ptr %e, ptr @_ZTIi, ptr null)
  unreachable
}

; Throws on the third call.
define void @thrower_third(i64 %i) {
  %done = icmp eq i64 %i, 3
  br i1 %done, label %throw, label %back
throw:
  call void @thrower(i64 %i)
  unreachable
back:
  ret void
}

define void @middle(i64 %s) {
  %p1 = getelementptr i64, ptr @m, i64 1
  %p2 = getelementptr i64, ptr @m, i64 2
  %p3 = getelementptr i64, ptr @m, i64 3
  %p4 = getelementptr i64, ptr @m, i64 4
  %p5 = getelementptr i64, ptr @m, i64 5
  %p6 = getelementptr i64, ptr @m, i64 6
  %p7 = getelementptr i64, ptr @m, i64 7
  %v0 = load volatile i64, ptr @m
  %v1 = load volatile i64, ptr %p1
  %v2 = load volatile i64, ptr %p2
  %v3 = load volatile i64, ptr %p3
  %v4 = load volatile i64, ptr %p4
  %v5 = load volatile i64, ptr %p5
  %v6 = load volatile i64, ptr %p6
  %v7 = load volatile i64, ptr %p7
  call void @thrower(i64 %s)
  store volatile i64 %v0, ptr @sink
  store volatile i64 %v1, ptr @sink
  store volatile i64 %v2, ptr @sink
  store volatile i64 %v3, ptr @sink
  store volatile i64 %v4, ptr @sink
  store volatile i64 %v5, ptr @sink
  store volatile i64 %v6, ptr @sink
  store volatile i64 %v7, ptr @sink
  ret void
}

; A frame pointer for a dynamic alloca, pushed before the other callee saves.
define void @use(ptr %buffer) {
  store volatile i64 0, ptr %buffer
  ret void
}

define void @middle_alloca(i64 %s) {
  %n = and i64 %s, 7
  %buffer = alloca i64, i64 %n
  call void @use(ptr %buffer)
  %v0 = load volatile i64, ptr @m
  %p1 = getelementptr i64, ptr @m, i64 1
  %v1 = load volatile i64, ptr %p1
  %p2 = getelementptr i64, ptr @m, i64 2
  %v2 = load volatile i64, ptr %p2
  %p3 = getelementptr i64, ptr @m, i64 3
  %v3 = load volatile i64, ptr %p3
  %p4 = getelementptr i64, ptr @m, i64 4
  %v4 = load volatile i64, ptr %p4
  %p5 = getelementptr i64, ptr @m, i64 5
  %v5 = load volatile i64, ptr %p5
  call void @thrower(i64 %s)
  store volatile i64 %v0, ptr %buffer
  store volatile i64 %v1, ptr %buffer
  store volatile i64 %v2, ptr %buffer
  store volatile i64 %v3, ptr %buffer
  store volatile i64 %v4, ptr %buffer
  store volatile i64 %v5, ptr %buffer
  ret void
}

; An infinite loop: nothing but its way out that is never taken keeps the
; caller's values alive in it.
define void @middle_loop(i64 %s) {
entry:
  %p1 = getelementptr i64, ptr @m, i64 1
  %p2 = getelementptr i64, ptr @m, i64 2
  %p3 = getelementptr i64, ptr @m, i64 3
  %p4 = getelementptr i64, ptr @m, i64 4
  %p5 = getelementptr i64, ptr @m, i64 5
  %v0 = load volatile i64, ptr @m
  %v1 = load volatile i64, ptr %p1
  %v2 = load volatile i64, ptr %p2
  %v3 = load volatile i64, ptr %p3
  %v4 = load volatile i64, ptr %p4
  %v5 = load volatile i64, ptr %p5
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  call void @thrower_third(i64 %i)
  %a = add i64 %v0, %v1
  %b = add i64 %a, %v2
  %c = add i64 %b, %v3
  %d = add i64 %c, %v4
  %e = add i64 %d, %v5
  store volatile i64 %e, ptr @sink
  %next = add i64 %i, 1
  br label %loop
}


; A cleanup on the way: counts itself and carries on unwinding.
declare i32 @__gxx_personality_v0(...)
define void @middle_cleanup(i64 %s) personality ptr @__gxx_personality_v0 {
entry:
  %v0 = load volatile i64, ptr @m
  invoke void @thrower(i64 %s)
          to label %done unwind label %cleanup
done:
  store volatile i64 %v0, ptr @sink
  ret void
cleanup:
  %pad = landingpad { ptr, i32 }
          cleanup
  %n = load volatile i64, ptr @cleanups
  %n1 = add i64 %n, 1
  store volatile i64 %n1, ptr @cleanups
  resume { ptr, i32 } %pad
}
