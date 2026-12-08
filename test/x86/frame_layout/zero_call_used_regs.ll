; The registers `"zero-call-used-regs"` zeroes in front of returns and tail
; calls (x86/zero_call_used_regs.py). Captured for zero_call_used_regs_asm.mi.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare i64 @callee(i64, i64)

; The GPRs it computes in, not RAX, which returns the result.
define i64 @used_gpr(i64 %a, i64 %b, i64 %c) "zero-call-used-regs"="used-gpr" {
entry:
  %x = mul i64 %a, %b
  %y = add i64 %x, %c
  %z = udiv i64 %y, %b
  ret i64 %z
}

; Every caller-saved GPR but the result's.
define i64 @all_gpr(i64 %a) "zero-call-used-regs"="all-gpr" {
entry:
  %x = add i64 %a, 1
  ret i64 %x
}

; The argument registers.
define void @all_gpr_arg() "zero-call-used-regs"="all-gpr-arg" {
entry:
  ret void
}

; The used argument registers: those it receives.
define i64 @used_gpr_arg(i64 %a, i64 %b) "zero-call-used-regs"="used-gpr-arg" {
entry:
  %x = shl i64 %a, 3
  ret i64 %x
}

; Vector registers too: not XMM0, which returns the result.
define double @used(double %a, double %b, double %c) "zero-call-used-regs"="used" {
entry:
  %x = fmul double %a, %b
  %y = fadd double %x, %c
  ret double %y
}

; A tail call keeps what it passes: RDI, RSI and the target.
define i64 @tail(i64 %a, i64 %b) "zero-call-used-regs"="used-gpr" {
entry:
  %x = mul i64 %a, %b
  %y = add i64 %x, 7
  %r = tail call i64 @callee(i64 %y, i64 %x)
  ret i64 %r
}

; skip: none.
define i64 @skip(i64 %a, i64 %b) "zero-call-used-regs"="skip" {
entry:
  %x = mul i64 %a, %b
  %y = add i64 %x, %b
  ret i64 %y
}

; With AVX, `vxorps` zeroes the whole YMM register.
define <4 x double> @used_avx(<4 x double> %a, <4 x double> %b, <4 x double> %c) "zero-call-used-regs"="used" "target-features"="+avx2" {
entry:
  %x = fmul <4 x double> %a, %b
  %y = fadd <4 x double> %x, %c
  ret <4 x double> %y
}
