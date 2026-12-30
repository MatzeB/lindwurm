target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
declare i32 @personality(...)
declare void @may_throw()
declare i32 @returns_again(ptr) returns_twice
define void @landing() personality ptr @personality {
  call void asm sideeffect "", "~{rbx},~{rax},~{rcx},~{rdx},~{rsi},~{rdi},~{r8},~{r9},~{r10},~{r11}"()
  invoke void @may_throw() to label %exit unwind label %pad
pad:
  %p = landingpad { ptr, i32 } cleanup
  call void asm sideeffect "", "~{rbx},~{rax},~{rcx},~{rdx},~{rsi},~{rdi},~{r8},~{r9},~{r10},~{r11}"()
  resume { ptr, i32 } %p
exit:
  ret void
}
define i32 @twice(ptr %p) {
  %v = call i32 @returns_again(ptr %p) returns_twice
  call void asm sideeffect "", "~{rbx},~{rax},~{rcx},~{rdx},~{rsi},~{rdi},~{r8},~{r9},~{r10},~{r11}"()
  ret i32 %v
}
define void @clobber() {
  call void asm sideeffect "", "~{rbx},~{rax},~{rcx},~{rdx},~{rsi},~{rdi},~{r8},~{r9},~{r10},~{r11}"()
  notail call void @may_throw()
  ret void
}
define void @low() {
  %b = call i8 asm sideeffect "movb $$0, $0", "={bl},~{rax},~{rcx},~{rdx},~{rsi},~{rdi},~{r8},~{r9},~{r10},~{r11}"()
  notail call void @may_throw()
  ret void
}
define void @high() {
  %b = call i8 asm sideeffect "movb $$0, $0", "={bh},~{rax},~{rcx},~{rdx},~{rsi},~{rdi},~{r8},~{r9},~{r10},~{r11}"()
  notail call void @may_throw()
  ret void
}
define void @fp() "frame-pointer"="all" {
  call void @may_throw()
  ret void
}
