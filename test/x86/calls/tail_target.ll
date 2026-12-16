; Indirect tail jumps whose target is an argument of the callee as well: they
; jump through that argument's register. The callees return a value that
; depends on every argument (tail_target_check.ll).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @touch()

; Already in its place: the jump alone.
define i64 @kept(ptr %a, ptr %f) {
  %r = musttail call i64 %f(ptr %a, ptr %f)
  ret i64 %r
}

; The target moves to another argument register.
define i64 @swapped(ptr %f, ptr %a) {
  %r = tail call i64 %f(ptr %a, ptr %f)
  ret i64 %r
}

; Passed on twice.
define i64 @doubled(ptr %a, ptr %f) {
  %r = tail call i64 %f(ptr %f, ptr %f)
  ret i64 %r
}

; Not passed on: a register no argument needs.
define i64 @not_passed(ptr %a, ptr %f, ptr %b) {
  %r = tail call i64 %f(ptr %b, ptr %a)
  ret i64 %r
}

; Kept in memory or a callee-saved register across the call, and in its
; argument register after the epilogue.
define i64 @across_call(ptr %a, ptr %f) {
  call void @touch()
  %r = tail call i64 %f(ptr %a, ptr %f)
  ret i64 %r
}

; RBX is restored before the jump.
define i64 @from_rbx(ptr %a, ptr %f) {
  %held = call ptr asm sideeffect "", "={rbx},0"(ptr %f)
  %r = tail call i64 %held(ptr %a, ptr %held)
  ret i64 %r
}

; RBX is restored before the jump, and no argument holds the target.
define i64 @only_rbx(ptr %a, ptr %f) {
  %held = call ptr asm sideeffect "", "={rbx},0"(ptr %f)
  %r = tail call i64 %held(ptr %a, ptr %a)
  ret i64 %r
}

define i64 @loaded(ptr %slot) {
  %f = load ptr, ptr %slot
  %r = tail call i64 %f(ptr %slot, ptr %f)
  ret i64 %r
}

; RAX counts the vector registers.
define i64 @variadic(ptr %f, i64 %a) {
  %r = tail call i64 (ptr, ...) %f(ptr %f, i64 %a, double 2.0)
  ret i64 %r
}

; Every argument register is forwarded, RAX too.
define i64 @forwarded(ptr %f, ...) {
  %r = musttail call i64 (ptr, ...) %f(ptr %f, ...)
  ret i64 %r
}

; R10 holds the static chain.
define i64 @chained(ptr nest %chain, ptr %f) {
  %r = tail call i64 %f(ptr nest %chain, ptr %f)
  ret i64 %r
}

; The last argument register.
define i64 @sixth(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, ptr %f) {
  %r = tail call i64 %f(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, ptr %f)
  ret i64 %r
}

; Used registers are zeroed before the jump, but not the target.
define i64 @zeroed(ptr %a, ptr %f) "zero-call-used-regs"="used-gpr" {
  %x = load volatile i64, ptr %a
  %r = tail call i64 %f(ptr %a, ptr %f)
  ret i64 %r
}

; An integer, tested first.
define i64 @tested(ptr %a, i64 %f) {
  %none = icmp eq i64 %f, 0
  br i1 %none, label %skip, label %go
go:
  %p = inttoptr i64 %f to ptr
  %r = tail call i64 %p(ptr %a, i64 %f)
  ret i64 %r
skip:
  ret i64 -1
}
