; The CFA rows that the emitter reads off the final MIR (cfi_rows() in
; x86/unwind.py, doc/x86_unwind.md), captured for cfa_rows.mi.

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

; No tables: nounwind and no uwtable.
define i64 @no_tables(i64 %a) nounwind {
  %r = call i64 @g(i64 %a)
  %s = add i64 %r, 1
  ret i64 %s
}

!0 = !{!"branch_weights", i32 1, i32 100}
