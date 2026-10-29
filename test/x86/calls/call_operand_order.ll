target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare double @observe_pair(double, double)

; The imaginary producer appears first, but the call wants real in XMM0.
; Both values live across the call and must retain their original values.
define double @call_pair(double %a, double %b, double %c, double %d, ptr %out) {
  %imag = fadd double %c, %d
  %real = fadd double %a, %b
  %r = call double @observe_pair(double %real, double %imag)
  store volatile double %real, ptr %out
  %next = getelementptr double, ptr %out, i64 1
  store volatile double %imag, ptr %next
  ret double %r
}

define double @call_pair_avx(double %a, double %b, double %c, double %d, ptr %out) #0 {
  %imag = fadd double %c, %d
  %real = fadd double %a, %b
  %r = call double @observe_pair(double %real, double %imag)
  store volatile double %real, ptr %out
  %next = getelementptr double, ptr %out, i64 1
  store volatile double %imag, ptr %next
  ret double %r
}

; The second operand depends on the first: operand preference cannot reverse it.
define double @call_pair_dependent(double %a, double %b) {
  %first = fadd double %a, %b
  %second = fmul double %first, %a
  %r = call double @observe_pair(double %second, double %first)
  ret double %r
}

; Ordered reads keep their state order even when call operands are reversed.
define double @call_pair_loads(ptr %p, ptr %q) {
  %first = load volatile double, ptr %p
  %second = load volatile double, ptr %q
  %r = call double @observe_pair(double %second, double %first)
  ret double %r
}

; One producer occupies two fixed arguments; it is scheduled once.
define double @call_pair_shared(double %a, double %b) {
  %x = fadd double %a, %b
  %r = call double @observe_pair(double %x, double %x)
  ret double %r
}

attributes #0 = { "target-features"="+avx" }
