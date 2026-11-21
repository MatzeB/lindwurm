; An exception thrown through preserve_none frames: @outer (C) calls
; @pn_saves_rbp, which keeps the caller's RBP in its frame, calls
; @pn_jumps, which jumps to @pn_throws, which calls C that throws. The
; unwinder restores RBP from @pn_saves_rbp's rows and RBX and R12 from
; @outer's, which saves them because preserve_none callees change them;
; @main's landing pad finds its three sentinels.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@_ZTIi = external constant ptr
@name = private constant [22 x i8] c"preserve_none unwind\0A\00"
declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()
declare i32 @__gxx_personality_v0(...)
declare i32 @puts(ptr)

define i64 @throw_value(i64 %value) noinline {
  %exception = call ptr @__cxa_allocate_exception(i64 4)
  %integer = trunc i64 %value to i32
  store i32 %integer, ptr %exception
  call void @__cxa_throw(ptr %exception, ptr @_ZTIi, ptr null)
  unreachable
}

define preserve_nonecc i64 @pn_throws(i64 %value) noinline uwtable {
  %r = call i64 @throw_value(i64 %value)
  ret i64 %r
}

define preserve_nonecc i64 @pn_jumps(i64 %value) noinline uwtable {
  %r = musttail call preserve_nonecc i64 @pn_throws(i64 %value)
  ret i64 %r
}

; Its own value in RBP lives across the call, the caller's in the frame.
define preserve_nonecc i64 @pn_saves_rbp(i64 %value) noinline uwtable {
  %own = call i64 asm sideeffect "movq $$-1, %rbx; movq $$-1, %r12; movq $$7, $0", "={rbp},~{rbx},~{r12}"()
  %r = notail call preserve_nonecc i64 @pn_jumps(i64 %value)
  %kept = call i64 asm sideeffect "movq $1, $0", "=r,{rbp}"(i64 %own)
  %s = add i64 %r, %kept
  ret i64 %s
}

define i64 @outer(i64 %value) noinline uwtable {
  %r = notail call preserve_nonecc i64 @pn_saves_rbp(i64 %value)
  ret i64 %r
}

define i32 @main() personality ptr @__gxx_personality_v0 {
entry:
  %rbx = call i64 asm sideeffect "", "={rbx},0"(i64 111)
  %r12 = call i64 asm sideeffect "", "={r12},0"(i64 222)
  %rbp = call i64 asm sideeffect "", "={rbp},0"(i64 333)
  %result = invoke i64 @outer(i64 42)
          to label %failed unwind label %caught
caught:
  %pad = landingpad { ptr, i32 } catch ptr @_ZTIi
  %exception = extractvalue { ptr, i32 } %pad, 0
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  %value = load i32, ptr %object
  call void @__cxa_end_catch()
  %rbx.after = call i64 asm sideeffect "movq $1, $0", "=r,{rbx}"(i64 %rbx)
  %r12.after = call i64 asm sideeffect "movq $1, $0", "=r,{r12}"(i64 %r12)
  %rbp.after = call i64 asm sideeffect "movq $1, $0", "=r,{rbp}"(i64 %rbp)
  %value.ok = icmp eq i32 %value, 42
  %rbx.ok = icmp eq i64 %rbx.after, 111
  %r12.ok = icmp eq i64 %r12.after, 222
  %rbp.ok = icmp eq i64 %rbp.after, 333
  %ok1 = and i1 %value.ok, %rbx.ok
  %ok2 = and i1 %r12.ok, %rbp.ok
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %passed, label %failed
failed:
  call i32 @puts(ptr @name)
  ret i32 1
passed:
  ret i32 0
}
