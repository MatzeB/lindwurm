; Inline assembly with the constraints Q (RAX, RBX, RCX or RDX, which have a
; high byte) and R (the eight legacy registers), each with clobbers that
; leave only one register of the class: inline_asm_qr_check.ll runs them.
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
