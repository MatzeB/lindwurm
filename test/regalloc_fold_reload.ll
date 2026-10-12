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

declare void @use()

; Bit 0 of a truncated boolean: `testb $1` reads the low byte of the slot.
define i32 @bit(i64 %x) {
  call void @use()
  %t = trunc i64 %x to i1
  br i1 %t, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 2
}

attributes #0 = { "target-features"="+avx,+fma" }
