; The call frame information that the emitter reads off the final MIR
; (cfi_rows() in x86/unwind.py, doc/x86_unwind.md): the CFA, and where the
; caller's values of the callee-saved registers are. Captured for
; cfi_rows.mi.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @g(i64)
declare void @use(ptr)

; A frame, and an epilogue in the middle of the layout: the block after it
; gets the body's offset back.
define i64 @mid_epilogue(i64 %a) {
  %r = call i64 @g(i64 %a)
  %c = icmp eq i64 %r, 0
  br i1 %c, label %x, label %y
x:
  %t = tail call i64 @g(i64 %a)
  ret i64 %t
y:
  %b = add i64 %a, %r
  %s = call i64 @g(i64 %b)
  %u = add i64 %s, %a
  ret i64 %u
}

; A frame only on the path that calls: no rows on the other.
define i64 @shrink_wrapped(i64 %a) {
  %c = icmp eq i64 %a, 0
  br i1 %c, label %done, label %call, !prof !0
call:
  %r = call i64 @g(i64 %a)
  %s = call i64 @g(i64 %r)
  ret i64 %s
done:
  ret i64 0
}

; A dynamic alloca moves RSP by an unknown amount: the CFA follows RBP
; until the epilogue restores RSP.
define void @vla(i64 %n) {
  %p = alloca i64, i64 %n
  call void @use(ptr %p)
  ret void
}

; Callee-saved registers pushed, described from the push on, and back in
; their registers after the pops.
define i64 @pushes(i64 %a, i64 %b) {
  %x = call i64 @g(i64 %a)
  %y = call i64 @g(i64 %b)
  %s = add i64 %x, %a
  %t = add i64 %s, %b
  %u = add i64 %t, %y
  %z = call i64 @g(i64 %u)
  %r = add i64 %z, %x
  ret i64 %r
}

; Kept for the trap after a call that may throw: RBX stays saved.
declare void @fail(i64) noreturn
define i64 @kept(i64 %a) {
  %x = call i64 @g(i64 %a)
  %c = icmp eq i64 %x, 0
  br i1 %c, label %bad, label %good
bad:
  call void @fail(i64 %a)
  unreachable
good:
  %y = call i64 @g(i64 %x)
  %r = add i64 %y, %a
  ret i64 %r
}

; An infinite loop gets a way out that is never taken (LOOP_INFINITE), so
; the value it keeps in a callee-saved register cannot take the caller's.
define void @forever(i64 %a) {
entry:
  br label %loop
loop:
  %x = phi i64 [ %a, %entry ], [ %y, %loop ]
  %y = call i64 @g(i64 %x)
  br label %loop
}

; RBP holds the address of a local on the first iteration, which a store
; without displacement writes through: neither it nor the arrays reach the
; slots of the pushes, which stay the caller's values' locations at the
; calls. From MiBench/office-ispell's makepossibilities, reduced.
@count = external global i32

define void @stack_pointer_in_rbp(ptr %out) {
entry:
  %n = alloca i32, align 4
  %table = alloca [10 x [120 x i8]], align 16
  %word = alloca [121 x i8], align 16
  %second = getelementptr i8, ptr %word, i64 1
  %r = call ptr null(ptr %second, ptr null)
  %base = ptrtoint ptr %word to i64
  br label %loop
loop:
  %p = phi ptr [ %second, %entry ], [ null, %loop ]
  store i8 0, ptr %p, align 1
  call fastcc void null(ptr null, ptr null, i32 0, i32 0, i32 0, i32 0, ptr null, ptr null, ptr null, ptr %table, ptr %n)
  %i = ptrtoint ptr %p to i64
  %j = or i64 %i, %base
  %q = getelementptr [10 x [120 x i8]], ptr %out, i64 0, i64 0, i64 %j
  store i8 0, ptr %q, align 1
  %c = load i32, ptr @count, align 4
  br label %loop
}

; No tables: nounwind and no uwtable.
define i64 @no_tables(i64 %a) nounwind {
  %r = call i64 @g(i64 %a)
  %s = add i64 %r, 1
  ret i64 %s
}

!0 = !{!"branch_weights", i32 1, i32 100}
