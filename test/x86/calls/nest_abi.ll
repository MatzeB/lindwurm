; The static-chain pointer does not consume an ordinary argument register.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i64 @peer_chain(i64, ptr nest, i64)
declare i64 @peer_chain_site(i64, ptr, i64)
declare i64 @peer_stack(ptr nest, i64, i64, i64, i64, i64, i64, i64, i64)

define i64 @chain_entry(i64 %lo, ptr nest %chain, i64 %hi) {
  %base = load i64, ptr %chain
  %scaled = mul i64 %lo, 3
  %sum = add i64 %base, %scaled
  %r = add i64 %sum, %hi
  ret i64 %r
}

define i64 @decl_chain(i64 %lo, ptr %chain, i64 %hi) {
  %r = notail call i64 @peer_chain(i64 %lo, ptr %chain, i64 %hi)
  %base = load i64, ptr %chain
  %sum = add i64 %r, %base
  ret i64 %sum
}

define i64 @site_chain(i64 %lo, ptr %chain, i64 %hi) {
  %r = tail call i64 @peer_chain_site(i64 %lo, ptr nest %chain, i64 %hi)
  ret i64 %r
}

define i64 @indirect_chain(ptr %callee, i64 %lo, ptr %chain, i64 %hi) {
  %r = notail call i64 %callee(i64 %lo, ptr nest %chain, i64 %hi)
  ret i64 %r
}

define i64 @tail_indirect_chain(ptr %slot, i64 %lo, ptr %chain, i64 %hi) {
  %callee = load ptr, ptr %slot
  %r = tail call i64 %callee(i64 %lo, ptr nest %chain, i64 %hi)
  ret i64 %r
}

define i64 @musttail_chain(ptr nest %chain, i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7) {
  %r = musttail call i64 @peer_stack(ptr nest %chain, i64 %a1, i64 %a0, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a7, i64 %a6)
  ret i64 %r
}

define i64 @stack_entry(ptr nest %chain, i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7) {
  %base = load i64, ptr %chain
  %p1 = mul i64 %a1, 2
  %p2 = mul i64 %a2, 3
  %p3 = mul i64 %a3, 4
  %p4 = mul i64 %a4, 5
  %p5 = mul i64 %a5, 6
  %p6 = mul i64 %a6, 7
  %p7 = mul i64 %a7, 8
  %s0 = add i64 %base, %a0
  %s1 = add i64 %s0, %p1
  %s2 = add i64 %s1, %p2
  %s3 = add i64 %s2, %p3
  %s4 = add i64 %s3, %p4
  %s5 = add i64 %s4, %p5
  %s6 = add i64 %s5, %p6
  %r = add i64 %s6, %p7
  ret i64 %r
}

; An inreg marker on the seventh integer does not keep it off the stack.
define inreg double @inreg_boundary(i64 inreg %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 inreg %a6, double inreg %x) {
  %sum = add i64 %a0, %a6
  %f = sitofp i64 %sum to double
  %r = fadd double %f, %x
  ret double %r
}
