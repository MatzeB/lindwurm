; One-slot stack adjustments become a push and a pop (x86/push_pop_adjust.py,
; doc/x86_isel.md): a call needs rsp 16-byte aligned, so a function that only
; calls subtracts 8 at the entry and adds 8 back before every return.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @g()
declare i32 @h(i32)
declare { i64, i64 } @pair()
declare double @fp(double)
declare void @k(i64)

; Nothing is returned: the pop takes rax.
define void @void_return() {
  call void @g()
  call void @g()
  ret void
}

; eax holds the result, so the pop takes rcx.
define i32 @int_return(i32 %x) {
  %r = call i32 @h(i32 %x)
  %s = add i32 %r, 1
  ret i32 %s
}

; rax and rdx hold the result.
define { i64, i64 } @pair_return() {
  %r = call { i64, i64 } @pair()
  %a = extractvalue { i64, i64 } %r, 0
  %b = extractvalue { i64, i64 } %r, 1
  %s = insertvalue { i64, i64 } %r, i64 %b, 0
  %t = insertvalue { i64, i64 } %s, i64 %a, 1
  ret { i64, i64 } %t
}

; The result is in xmm0, which leaves rax free.
define double @fp_return(double %x) {
  %r = call double @fp(double %x)
  %s = fmul double %r, %r
  ret double %s
}

; The argument of the tail call is spilled to the slot the push makes; the
; pop must leave rdi alone.
define void @tail_call(i64 %x) {
  call void @g()
  tail call void @k(i64 %x)
  ret void
}

; Two values live across the call in a loop get callee-saved registers, and
; their pushes leave rsp 8 bytes short of alignment: the slot push follows
; them, and its pop comes before theirs.
define i64 @after_saves(i64 %a) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %x = call i32 @h(i32 0)
  %w = zext i32 %x to i64
  %i1 = add i64 %i, %w
  %c = icmp ult i64 %i1, %a
  br i1 %c, label %loop, label %exit

exit:
  ret i64 %i1
}
