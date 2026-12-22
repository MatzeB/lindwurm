; Inline assembly with the constraints Q (RAX, RBX, RCX or RDX, which have a
; high byte) and R (the eight legacy registers), with clobbers that leave
; one or two registers of the class, and inputs tied at the output's width
; or narrower: inline_asm_qr_check.ll runs them.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

; Bits 8 to 15 of %a, read through the high byte of a Q input.
define i8 @high_byte(i64 %a) {
  %v = call i8 asm "movb ${1:h}, $0", "=Q,Q,~{rax},~{rbx},~{rcx}"(i64 %a)
  ret i8 %v
}

; %a with bits 8 to 15 replaced by %b, written through a tied Q output.
define i64 @set_high_byte(i64 %a, i8 %b) {
  %v = call i64 asm "movb $2, ${0:h}", "=Q,0,Q,~{rax},~{rbx}"(i64 %a, i8 %b)
  ret i64 %v
}

; R leaves RBP when the other legacy registers are clobbered, never R8-R15.
define i64 @legacy(i64 %a) {
  %v = call i64 asm "leaq 1($1), $0", "=R,R,~{rax},~{rbx},~{rcx},~{rdx},~{rsi},~{rdi}"(i64 %a)
  ret i64 %v
}

; An early-clobber Q output tied to one input, beside another Q input.
define i16 @tied_sum(i16 %a, i16 %b) {
  %v = call i16 asm "addw $2, $0", "=&Q,0,Q,~{rax},~{rbx}"(i16 %a, i16 %b)
  ret i16 %v
}

; Inputs tied to a wider output: each arrives in RSI, outside Q, and is
; zero-extended to the output's width before the template reads all of it.
define i64 @tie_q_8_64(i64 %x, i8 %a) {
  %v = call i64 asm "movzbl ${0:b}, ${0:k}", "=Q,0,~{rax},~{rbx},~{rcx}"(i8 %a)
  ret i64 %v
}

define i64 @tie_q_16_64(i64 %x, i16 %a) {
  %v = call i64 asm "movzwl ${0:w}, ${0:k}", "=Q,0,~{rax},~{rbx},~{rcx}"(i16 %a)
  ret i64 %v
}

define i64 @tie_q_32_64(i64 %x, i32 %a) {
  %v = call i64 asm "movl ${0:k}, ${0:k}", "=Q,0,~{rax},~{rbx},~{rcx}"(i32 %a)
  ret i64 %v
}

define i32 @tie_q_8_32(i64 %x, i8 %a) {
  %v = call i32 asm "movzbl ${0:b}, $0", "=Q,0,~{rax},~{rbx},~{rcx}"(i8 %a)
  ret i32 %v
}

; R with RSI or RBP left, the same at each width.
define i64 @tie_r_8_64(i64 %x, i8 %a) {
  %v = call i64 asm "movzbl ${0:b}, ${0:k}", "=R,0,~{rax},~{rbx},~{rcx},~{rdx},~{rdi}"(i8 %a)
  ret i64 %v
}

define i64 @tie_r_16_64(i64 %x, i16 %a) {
  %v = call i64 asm "movzwl ${0:w}, ${0:k}", "=R,0,~{rax},~{rbx},~{rcx},~{rdx},~{rdi}"(i16 %a)
  ret i64 %v
}

define i64 @tie_r_32_64(i64 %x, i32 %a) {
  %v = call i64 asm "movl ${0:k}, ${0:k}", "=R,0,~{rax},~{rbx},~{rcx},~{rdx},~{rdi}"(i32 %a)
  ret i64 %v
}

define i32 @tie_r_8_32(i64 %x, i8 %a) {
  %v = call i32 asm "movzbl ${0:b}, $0", "=R,0,~{rax},~{rbx},~{rcx},~{rdx},~{rdi}"(i8 %a)
  ret i32 %v
}

; With several codes the first decides, as in llc: Qr is Q, so ${1:h} has a
; high byte to name, though %a arrives in RSI.
define i8 @first_code(i64 %x, i64 %a) {
  %v = call i8 asm "movb ${1:h}, $0", "=r,Qr,~{rax},~{rbx},~{rcx}"(i64 %a)
  ret i8 %v
}
