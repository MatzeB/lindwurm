; Inline assembly that clobbers every allocatable general-purpose register
; and still wants one for its result: refused as llc refuses it.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @fits(i64 %x) #0 {
  %r = call i64 asm sideeffect "mov $1, $0", "=r,r,~{rax},~{rbx},~{rcx},~{rdx},~{rsi},~{rdi},~{r8},~{r9},~{r10},~{r11},~{r12},~{r13},~{dirflag},~{fpsr},~{flags}"(i64 %x)
  ret i64 %r
}

define i64 @too_many(i64 %x) #0 {
  %r = call i64 asm sideeffect "mov $$1, $0", "=r,~{rax},~{rbx},~{rcx},~{rdx},~{rsi},~{rdi},~{r8},~{r9},~{r10},~{r11},~{r12},~{r13},~{r14},~{r15},~{rbp},~{dirflag},~{fpsr},~{flags}"()
  ret i64 %r
}

attributes #0 = { nounwind "target-cpu"="haswell" "tune-cpu"="znver4" }
