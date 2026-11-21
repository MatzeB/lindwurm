; What the x86-64 calling conventions and musttail lowering refuse, each
; with its reason (cg.tail_dispatch.t).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

%big = type { i64, i64, i64, i64 }

declare x86_fp80 @long_double()
declare preserve_nonecc i64 @pn12(ptr, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64)
declare void @take_sret(ptr sret(%big))
declare i64 @c8(i64, i64, i64, i64, i64, i64, i64, i64)
declare %big @big_result()
declare ghccc void @ghc()

; The callee leaves the result on the x87 stack.
define x86_fp80 @x87_result() {
  %r = musttail call x86_fp80 @long_double()
  ret x86_fp80 %r
}

; All of RAX, RCX, RDX, RSI, RDI, R8, R9 and R11 carry arguments: none is
; left for the target, which llc 23 runs out of registers for too.
define preserve_nonecc i64 @no_target_register(ptr %table, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i64 %a11) {
  %f = load ptr, ptr %table
  %r = musttail call preserve_nonecc i64 %f(ptr %table, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i64 %a11)
  ret i64 %r
}

; The callee's sret pointer is not the caller's.
define void @other_sret(ptr sret(%big) %p) {
  %q = getelementptr i8, ptr %p, i64 8
  musttail call void @take_sret(ptr sret(%big) %q)
  ret void
}

; Stack arguments where a dynamic alloca moved the stack pointer.
define i64 @dynamic_stack(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7) {
  %n = and i64 %a0, 15
  %space = alloca i8, i64 %n
  store volatile i8 0, ptr %space
  %r = musttail call i64 @c8(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a7, i64 %a6)
  ret i64 %r
}

; A result too large for the registers.
define %big @memory_result() {
  %r = musttail call %big @big_result()
  ret %big %r
}

; The low word in RAX, the high one on the stack: llc 23 crashes on it.
define preserve_nonecc i64 @split_i128(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i128 %x) {
  %t = trunc i128 %x to i64
  ret i64 %t
}

define preserve_nonecc i64 @variadic_preserve_none(i64 %a, ...) {
  ret i64 %a
}

; coldcc callees save more than C's: a call may take it for C, a definition
; may not.
define coldcc void @cold_definition() {
  ret void
}

define void @ghc_call() {
  call ghccc void @ghc()
  ret void
}
