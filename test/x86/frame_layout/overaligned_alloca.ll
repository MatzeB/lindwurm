; An alloca aligned beyond the stack's 16 bytes is allocated like a dynamic
; one, also in the entry block: RSP minus its size, rounded down to its
; alignment, with the frame pointer addressing the rest of the frame
; (doc/x86_isel.md, "Stack").
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @use(ptr)
declare ptr @llvm.stacksave.p0()
declare void @llvm.stackrestore.p0(ptr)

; Two over-aligned locals and an ordinary one.
define i32 @aligned(i32 %x) {
  %a = alloca i32, align 4096
  %b = alloca double, align 64
  %c = alloca i32, align 4
  store volatile i32 %x, ptr %a
  store i32 %x, ptr %c
  call void @use(ptr %a)
  call void @use(ptr %b)
  call void @use(ptr %c)
  %r = load volatile i32, ptr %a
  %s = load i32, ptr %c
  %t = add i32 %r, %s
  ret i32 %t
}

; An over-aligned variable-length array next to an over-aligned local, as
; in UnitTests/C++11/frame_layout.
define i32 @aligned_array(i32 %x, i64 %n) {
  %a = alloca i32, align 4096
  store volatile i32 %x, ptr %a
  %sp = call ptr @llvm.stacksave.p0()
  %d = alloca i8, i64 %n, align 2048
  call void @use(ptr %d)
  call void @llvm.stackrestore.p0(ptr %sp)
  call void @use(ptr %a)
  %r = load volatile i32, ptr %a
  ret i32 %r
}

; Incoming stack arguments are read through the frame pointer.
define i64 @aligned_arguments(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) {
  %slot = alloca i64, align 256
  store volatile i64 %h, ptr %slot
  call void @use(ptr %slot)
  %v = load volatile i64, ptr %slot
  %s = add i64 %v, %g
  ret i64 %s
}
