; Inline assembly may write what it clobbers before it reads its operands,
; so none of them, and no result, may sit in a clobbered register, unless
; the constraint fixes it there. Each value arrives from a call in RAX or
; XMM0, which the asm clobbers. inline_asm_clobbers_check.ll runs them.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i64 @source(i64)
declare i32 @source32(i32)
declare double @dsource(double)

; asm("..." : "+r"(x) :: "rax"): the tied result leaves RAX.
define i64 @tie_clobber(i64 %a) #0 {
  %x = call i64 @source(i64 %a)
  %r = call i64 asm "addq $$1, $0; movq $$99, %rax", "=r,0,~{rax},~{dirflag},~{fpsr},~{flags}"(i64 %x)
  %s = add i64 %r, 1
  ret i64 %s
}

; The same, with the input still read after the asm.
define i64 @tie_clobber_live(i64 %a) #0 {
  %x = call i64 @source(i64 %a)
  %r = call i64 asm "addq $$1, $0; movq $$99, %rax", "=r,0,~{rax},~{dirflag},~{fpsr},~{flags}"(i64 %x)
  %s = add i64 %r, %x
  ret i64 %s
}

define i64 @input_clobber(i64 %a) #0 {
  %x = call i64 @source(i64 %a)
  %r = call i64 asm "movq $$99, %rax; leaq 1($1), $0", "=r,r,~{rax},~{dirflag},~{fpsr},~{flags}"(i64 %x)
  ret i64 %r
}

define i64 @early_input_clobber(i64 %a, i64 %b) #0 {
  %x = call i64 @source(i64 %a)
  %r = call i64 asm "movq $$99, %rax; leaq 1($1), $0", "=&r,r,~{rax},~{dirflag},~{fpsr},~{flags}"(i64 %x)
  %s = add i64 %r, %b
  ret i64 %s
}

; A tied result and a result fixed to the tied input's register.
define i64 @tie_and_fixed_result(i64 %a) #0 {
  %x = call i64 @source(i64 %a)
  %r = call { i64, i64 } asm "movq $2, $0; addq $$1, $0; movq $$1000, $1", "=r,={ax},0,~{dirflag},~{fpsr},~{flags}"(i64 %x)
  %p = extractvalue { i64, i64 } %r, 0
  %q = extractvalue { i64, i64 } %r, 1
  %s = add i64 %p, %q
  ret i64 %s
}

; An early-clobber result beside a result fixed to R15, then read from R15.
define i64 @early_and_fixed_result() #0 {
  %v = call { i64, i64 } asm sideeffect "movq $$5, $0; movq $$7, $1", "=&r,={r15},~{dirflag},~{fpsr},~{flags}"()
  %e = extractvalue { i64, i64 } %v, 0
  %r = call i64 asm sideeffect "leaq 1($1), $0", "=r,{r15},~{dirflag},~{fpsr},~{flags}"(i64 %e)
  ret i64 %r
}

; One value read through a tie and a fixed RCX operand.
define i64 @tied_and_fixed_operand(i64 %a, i64 %b, i64 %c, i64 %x) #0 {
  %r = call i64 asm "leaq 1($2), $0", "=r,0,{rcx},~{dirflag},~{fpsr},~{flags}"(i64 %x, i64 %x)
  %s = add i64 %r, %a
  ret i64 %s
}

; An operand fixed to a clobbered register stays there; the value lives on.
define i64 @fixed_operand_clobbered(i64 %a) #0 {
  %x = call i64 @source(i64 %a)
  %r = call i64 asm "leaq 1(%rax), $0; movq $$99, %rax", "=r,{rax},~{rax},~{dirflag},~{fpsr},~{flags}"(i64 %x)
  %s = add i64 %r, %x
  ret i64 %s
}

; The address register of a memory operand is read after the clobbers.
define i64 @memory_address_clobbered(ptr %p) #0 {
  %r = call i64 asm "movq $$0, %rax; movq $$0, %rdi; movq $1, $0", "=r,*m,~{rax},~{rdi},~{dirflag},~{fpsr},~{flags}"(ptr elementtype(i64) %p)
  ret i64 %r
}

define i32 @subregister_clobber(i32 %a) #0 {
  %x = call i32 @source32(i32 %a)
  %r = call i32 asm "movl $$99, %eax; leal 1($1), $0", "=r,r,~{eax},~{dirflag},~{fpsr},~{flags}"(i32 %x)
  ret i32 %r
}

define double @vector_clobber(double %a) #0 {
  %x = call double @dsource(double %a)
  %r = call double asm "xorpd %xmm0, %xmm0; movapd $1, $0; addsd $1, $0", "=x,x,~{xmm0},~{dirflag},~{fpsr},~{flags}"(double %x)
  ret double %r
}

attributes #0 = { nounwind "target-cpu"="haswell" "tune-cpu"="znver4" }
