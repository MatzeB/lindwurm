; Inline assembly: register, fixed-register, tied, immediate and memory
; operands, modifiers, several outputs and clobbers.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@cell = global i32 5

; minisat's _FPU_GETCW and _FPU_SETCW: memory operands of a local.
define i32 @control_word() {
  %word = alloca i16, align 2
  call void asm sideeffect "fnstcw $0", "=*m,~{dirflag},~{fpsr},~{flags}"(ptr elementtype(i16) %word)
  %old = load i16, ptr %word
  call void asm sideeffect "fldcw $0", "*m,~{dirflag},~{fpsr},~{flags}"(ptr elementtype(i16) %word)
  %result = zext i16 %old to i32
  ret i32 %result
}

; The output shares the first input's register.
define i32 @add_tied(i32 %a, i32 %b) {
  %sum = call i32 asm "addl $2, $0", "=r,0,r,~{dirflag},~{fpsr},~{flags}"(i32 %a, i32 %b)
  ret i32 %sum
}

; Operands in fixed registers that the text names itself.
define i32 @fixed(i32 %a, i32 %b) {
  %sum = call i32 asm "movl %ecx, %eax\0A\09addl %edx, %eax", "={ax},{cx},{dx},~{dirflag},~{fpsr},~{flags}"(i32 %a, i32 %b)
  ret i32 %sum
}

; `${1:k}` prints the 64-bit input's low half, `$2` an immediate.
define i32 @modifier_immediate(i64 %a) {
  %shifted = call i32 asm "movl ${1:k}, $0\0A\09shll $2, $0", "=r,r,i,~{dirflag},~{fpsr},~{flags}"(i64 %a, i32 3)
  ret i32 %shifted
}

; `${1:b}` names the low byte.
define i64 @low_byte(i64 %a) {
  %byte = call i64 asm "movzbl ${1:b}, ${0:k}", "=r,r,~{dirflag},~{fpsr},~{flags}"(i64 %a)
  ret i64 %byte
}

; Two outputs make a struct; the second input is read after the first output
; is written, which works where they get different registers.
define i32 @two_outputs(i32 %a, i32 %b) {
  %pair = call { i32, i32 } asm "movl $2, $0\0A\09movl $3, $1", "=r,=r,r,r,~{dirflag},~{fpsr},~{flags}"(i32 %a, i32 %b)
  %first = extractvalue { i32, i32 } %pair, 0
  %second = extractvalue { i32, i32 } %pair, 1
  %scaled = mul i32 %first, 10
  %result = add i32 %scaled, %second
  ret i32 %result
}

; `$$` is a dollar sign; the first variant of `$(...$|...$)` is AT&T's.
define i32 @dollars() {
  %five = call i32 asm "movl $$5, $0", "=r,~{dirflag},~{fpsr},~{flags}"()
  %seven = call i32 asm "$(movl $$7, $0$|mov $0, 7$)", "=r,~{dirflag},~{fpsr},~{flags}"()
  %result = add i32 %five, %seven
  ret i32 %result
}

; Every allocatable general-purpose register but RAX clobbered: the
; values that the second assembly reads go to the stack across the first,
; and the callee-saved registers are saved.
define i64 @clobbers(i64 %a, i64 %b, i64 %c) {
  call void asm sideeffect "", "~{rbx},~{rcx},~{rdx},~{rsi},~{rdi},~{rbp},~{r8},~{r9},~{r10},~{r11},~{r12},~{r13},~{r14},~{r15},~{dirflag},~{fpsr},~{flags}"()
  %ab = call i64 asm sideeffect "imulq $2, $0", "=r,0,r,~{dirflag},~{fpsr},~{flags}"(i64 %a, i64 %b)
  %result = add i64 %ab, %c
  ret i64 %result
}

; An input tied to a memory output names that memory, as `+m` does.
define i32 @tied_memory() {
  %old = load i32, ptr @cell
  call void asm sideeffect "addl $$1, $0", "=*m,0,~{dirflag},~{fpsr},~{flags}"(ptr elementtype(i32) @cell, i32 %old)
  %new = load i32, ptr @cell
  ret i32 %new
}

; An SSE register.
define double @add_double(double %a, double %b) {
  %sum = call double asm "addsd $2, $0", "=x,0,x,~{dirflag},~{fpsr},~{flags}"(double %a, double %b)
  ret double %sum
}
