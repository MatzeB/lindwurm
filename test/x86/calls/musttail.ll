; musttail calls become jumps: in registers, with stack arguments stored
; over the caller's incoming ones, byval memory passed on in place or
; copied (through a temporary where it may be an incoming argument), and
; variadic arguments forwarded where they arrived. llc 23 -O2 writes the
; same code for each, up to scheduling and allocation.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

%big = type { i64, i64, i64, i64 }

declare preserve_nonecc i64 @pn14(i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64)
declare i64 @c8(i64, i64, i64, i64, i64, i64, i64, i64)
declare i64 @c1(i64)
declare void @take_big(ptr byval(%big), i64)
declare void @take_two(ptr byval(%big), ptr byval(%big))
declare i32 @variadic(ptr, ...)
declare void @escape(ptr)
declare void @c_function()

; The two stack arguments trade places: both are loaded, then stored.
define preserve_nonecc i64 @swap_stack(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i64 %a11, i64 %a12, i64 %a13) {
  %r = musttail call preserve_nonecc i64 @pn14(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i64 %a11, i64 %a13, i64 %a12)
  ret i64 %r
}

; A stack argument passed on in its own slot is not stored again.
define preserve_nonecc i64 @keep_stack(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i64 %a11, i64 %a12, i64 %a13) {
  %x = add i64 %a13, 1
  %r = musttail call preserve_nonecc i64 @pn14(i64 %a1, i64 %a0, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i64 %a11, i64 %a12, i64 %x)
  ret i64 %r
}

; C's convention: the seventh and eighth arguments on the stack.
define i64 @c_stack(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7) {
  %x = add i64 %a6, 1
  %r = musttail call i64 @c8(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a7, i64 %x)
  ret i64 %r
}

; Stack arguments live across a call: what the jump stores was loaded on
; entry, before the call, and kept in the frame.
define i64 @stack_across_call(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7) {
  call void @c_function()
  %r = musttail call i64 @c8(i64 %a1, i64 %a0, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a7, i64 %a6)
  ret i64 %r
}

; The byval memory is already where the callee looks for it.
define void @forward_byval(ptr byval(%big) %p, i64 %x) {
  %y = add i64 %x, 1
  musttail call void @take_big(ptr byval(%big) %p, i64 %y)
  ret void
}

; Each block is the other's source: copied through temporaries.
define void @swap_byval(ptr byval(%big) %p, ptr byval(%big) %q) {
  musttail call void @take_two(ptr byval(%big) %q, ptr byval(%big) %p)
  ret void
}

; An alloca is no incoming argument: copied directly, before the epilogue
; frees it.
define void @alloca_byval(ptr byval(%big) %p, i64 %x) {
  %a = alloca %big
  store i64 %x, ptr %a
  call void @escape(ptr %a)
  musttail call void @take_big(ptr byval(%big) %a, i64 %x)
  ret void
}

; The variadic arguments stay in RSI to R9, XMM0 to XMM7 and AL, and on
; the stack.
define i32 @thunk(ptr %this, ...) {
  %t = getelementptr i8, ptr %this, i64 8
  %r = musttail call i32 (ptr, ...) @variadic(ptr %t, ...)
  ret i32 %r
}

; ... and across a call, which they survive in the frame.
define i32 @thunk_after_call(ptr %this, ...) {
  call void @c_function()
  %r = musttail call i32 (ptr, ...) @variadic(ptr %this, ...)
  ret i32 %r
}

; The alloca's storage is freed before the jump: musttail promises that
; the callee does not access it.
define i64 @with_alloca(i64 %a) {
  %s = alloca i64
  call void @escape(ptr %s)
  %v = load i64, ptr %s
  %r = musttail call i64 @c1(i64 %v)
  ret i64 %r
}

; A tail-call interpreter's dispatch: the handler's address from a table,
; the jump through memory.
@handlers = global [4 x ptr] zeroinitializer

define preserve_nonecc i64 @dispatch(ptr %frame, ptr %stack, ptr %state, ptr %pc, i32 %arg) {
  %op = load i8, ptr %pc
  %next = getelementptr i8, ptr %pc, i64 2
  %index = zext i8 %op to i64
  %slot = getelementptr [4 x ptr], ptr @handlers, i64 0, i64 %index
  %handler = load ptr, ptr %slot
  %r = musttail call preserve_nonecc i64 %handler(ptr %frame, ptr %stack, ptr %state, ptr %next, i32 %arg)
  ret i64 %r
}

; A handler's slow path calls C: its five arguments live across the call
; in R12 to R15 and the frame, which nothing but RBP needs saving for.
define preserve_nonecc i64 @slow_handler(ptr %frame, ptr %stack, ptr %state, ptr %pc, i32 %arg) {
  call void @escape(ptr %stack)
  %r = musttail call preserve_nonecc i64 @dispatch(ptr %frame, ptr %stack, ptr %state, ptr %pc, i32 %arg)
  ret i64 %r
}

; Shrink-wrapped: the fast path jumps without a frame, the slow one calls
; first. Each stores the stack arguments at its own distance from RSP.
define i64 @shrink_wrapped(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7) {
  %slow = icmp eq i64 %a0, 0
  br i1 %slow, label %call, label %jump
call:
  call void @c_function()
  %r1 = musttail call i64 @c8(i64 %a1, i64 %a0, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a7, i64 %a6)
  ret i64 %r1
jump:
  %r2 = musttail call i64 @c8(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a7, i64 %a6)
  ret i64 %r2
}

; A handler with a slow path that calls C: only that path aligns the stack,
; the fast one jumps straight on.
define preserve_nonecc i64 @pn_shrink_wrapped(ptr %frame, ptr %stack, ptr %state, ptr %pc, i32 %arg) {
  %slow = icmp eq i32 %arg, 0
  br i1 %slow, label %call, label %jump
call:
  call void @escape(ptr %stack)
  %r1 = musttail call preserve_nonecc i64 @dispatch(ptr %frame, ptr %stack, ptr %state, ptr %pc, i32 %arg)
  ret i64 %r1
jump:
  %next = getelementptr i8, ptr %pc, i64 2
  %r2 = musttail call preserve_nonecc i64 @dispatch(ptr %frame, ptr %stack, ptr %state, ptr %next, i32 %arg)
  ret i64 %r2
}

; `ret undef` after a musttail call returns the callee's result.
define i64 @returns_undef(i64 %a) {
  %r = musttail call i64 @c1(i64 %a)
  ret i64 undef
}

; Blocks beyond the copy budget go through their temporaries by `rep movsq`.
%huge = type [80 x i64]
declare void @take_huge(ptr byval(%huge), ptr byval(%huge))

define void @swap_huge(ptr byval(%huge) %p, ptr byval(%huge) %q) {
  musttail call void @take_huge(ptr byval(%huge) %q, ptr byval(%huge) %p)
  ret void
}
