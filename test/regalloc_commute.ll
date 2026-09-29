; A two-address instruction overwrites its first operand. Where that operand
; lives on and another one dies in the instruction, the allocator swaps the
; two (can_commute in x86/mutate.py), and the result takes the dying operand's
; register over instead of a copy of the live one.

; Horner steps with the live %x first: each multiply overwrites the dying
; partial sum rather than a copy of %x. SSE2 only, so `mulsd` and `addsd`
; are the tied two-address forms.
define double @horner(double %x, double %c0, double %c1, double %c2) #0 {
  %m1 = fmul double %x, %c2
  %a1 = fadd double %c1, %m1
  %m2 = fmul double %x, %a1
  %a2 = fadd double %c0, %m2
  %r = fadd double %a2, %x
  ret double %r
}

; The same for a 64-bit `and` whose first operand is used again.
define void @and_live_first(i64 %x, i64 %y, ptr %p) {
  %a = and i64 %x, %y
  %b = xor i64 %a, %x
  store i64 %b, ptr %p
  ret void
}

; `vfmadd213ss` would tie the result to the squared %a, which lives on and
; is read twice; `vfmadd231ss` ties it to the dying addend instead.
define float @fma_square(float %a, float %b, float %c) #1 {
  %s = fadd float %b, %c
  %r = call float @llvm.fmuladd.f32(float %a, float %a, float %s)
  %t = fadd float %r, %a
  ret float %t
}

declare float @llvm.fmuladd.f32(float, float, float)

; A Horner chain over x*x, as in flops: fmuladd(x2, p, c) puts the live x2 in
; the tied first factor of `vfmadd213sd`. The coefficients live on as well, so
; tying the addend (`231`) needs a copy just the same; swapping x2 with the
; dying partial sum, the other factor, keeps the opcode and needs none.
define double @horner_fma(double %x, double %c0, double %c1, double %c2, double %c3) #1 {
  %x2 = fmul double %x, %x
  %p1 = call double @llvm.fmuladd.f64(double %x2, double %c3, double %c2)
  %p2 = call double @llvm.fmuladd.f64(double %x2, double %p1, double %c1)
  %p3 = call double @llvm.fmuladd.f64(double %x2, double %p2, double %c0)
  %r = fmul double %p3, %x2
  %s1 = fadd double %r, %c0
  %s2 = fadd double %s1, %c1
  %s3 = fadd double %s2, %c2
  ret double %s3
}

declare double @llvm.fmuladd.f64(double, double, double)

; The same for a packed multiply-add: `vfmadd231pd`.
define void @fma_square_packed(ptr %p, ptr %q, ptr %out) #1 {
  %a = load <2 x double>, ptr %p
  %b = load <2 x double>, ptr %q
  %s = fadd <2 x double> %b, %b
  %r = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %a, <2 x double> %a, <2 x double> %s)
  %t = fadd <2 x double> %r, %a
  store <2 x double> %t, ptr %out
  ret void
}

declare <2 x double> @llvm.fmuladd.v2f64(<2 x double>, <2 x double>, <2 x double>)

attributes #0 = { "target-features"="+sse2,-avx" }
attributes #1 = { "target-cpu"="haswell" }
