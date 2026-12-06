target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare x86_fp80 @llvm.sqrt.f80(x86_fp80)
; Simultaneously live values: the second load uses the local fp80 spill
; while the first stays in ST0 across sqrt. Source accesses remain volatile.
define double @spill(ptr %a, ptr %b) {
  %x = load volatile x86_fp80, ptr %a
  %y = load volatile x86_fp80, ptr %b
  %first = call x86_fp80 @llvm.sqrt.f80(x86_fp80 %x)
  %r = fadd x86_fp80 %first, %y
  %out = fptrunc x86_fp80 %r to double
  ret double %out
}
; Unsigned draw, scale and conversion back, as in generate_canonical.
define i64 @canonical(i64 %raw, double %divisor) {
  %a = uitofp i64 %raw to x86_fp80
  %d = fpext double %divisor to x86_fp80
  %scaled = fdiv x86_fp80 %a, %d
  %r = fptoui x86_fp80 %scaled to i64
  ret i64 %r
}

define i64 @canonical_sse3(i64 %raw, double %divisor) "target-features"="+sse3" {
  %a = uitofp i64 %raw to x86_fp80
  %d = fpext double %divisor to x86_fp80
  %scaled = fdiv x86_fp80 %a, %d
  %r = fptoui x86_fp80 %scaled to i64
  ret i64 %r
}
