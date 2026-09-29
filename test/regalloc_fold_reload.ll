; A value in its stack slot only, which nothing after the reading instruction
; in the block reads again, is read from the slot by the instruction itself
; rather than reloaded into a register (_fold_reload() in regalloc/regalloc.py,
; fold_reload() in x86/mutate.py). XMM values do not survive a call.

declare double @get()
declare double @llvm.fmuladd.f64(double, double, double)

; %b is only read by the addition: addsd from the slot.
define double @once(double %b) {
  %a = call double @get()
  %s = fadd double %a, %b
  ret double %s
}

; %b is read twice: reloaded once into a register.
define double @twice(double %b) {
  %a = call double @get()
  %s = fadd double %a, %b
  %t = fmul double %s, %b
  ret double %t
}

; The addend of a multiply-add, and a multiplicand through the `132` form.
define double @fma(double %y, double %c) #0 {
  %x = call double @get()
  %p = call double @llvm.fmuladd.f64(double %x, double %x, double %c)
  %q = call double @llvm.fmuladd.f64(double %p, double %y, double %p)
  ret double %q
}

attributes #0 = { "target-features"="+avx,+fma" }
