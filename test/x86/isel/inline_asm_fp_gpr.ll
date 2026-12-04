target triple = "x86_64-unknown-linux-gnu"

define i64 @asm_fp_input(double %x) {
  %r = call i64 asm "movq $1, $0", "=r,r"(double %x)
  ret i64 %r
}

define double @asm_fp_output(i64 %bits) {
  %r = call double asm "movq $1, $0", "={rax},r"(i64 %bits)
  ret double %r
}

define float @asm_fp_tied(float %x) {
  %r = call float asm "xorl $$1, $0", "=r,0"(float %x)
  ret float %r
}
