; Qr takes Q's class, the first code's, as llc does: with RAX to RDX
; clobbered no register is left, and the input is refused like llc's.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

define i64 @first_code_full() {
  %v = call i64 asm "# $0", "=Qr,~{rax},~{rbx},~{rcx},~{rdx}"()
  ret i64 %v
}
