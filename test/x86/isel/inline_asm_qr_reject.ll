; ${0:h} of an operand that got a register without a high byte is refused
; input, as llc refuses it: r here leaves only RSI and up.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

define i64 @no_high_byte() {
  %v = call i64 asm "# ${0:h}", "=r,~{rax},~{rbx},~{rcx},~{rdx}"()
  ret i64 %v
}
