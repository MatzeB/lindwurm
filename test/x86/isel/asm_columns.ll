target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i64 @columns(i64 %a, i64 %b) {
  %slot = alloca i64
  store i64 %a, ptr %slot
  call void asm sideeffect "", "=*r|m,0,~{memory},~{dirflag},~{fpsr},~{flags}"(ptr elementtype(i64) %slot, i64 %a)
  call void asm sideeffect "incq $0", "=*&r|m,0,~{flags}"(ptr elementtype(i64) %slot, i64 %a)
  %n = load i64, ptr %slot
  call void asm sideeffect "movq $1, $0", "=*r|m,rm|r"(ptr elementtype(i64) %slot, i64 %b)
  %v = load i64, ptr %slot
  %c = call i64 asm "addq $2, $0", "=r|r,0,r|i,~{flags}"(i64 %n, i64 7)
  %r = call i64 asm "addq $2, $0", "=r|r,0,r|m,~{flags}"(i64 %c, i64 %v)
  ret i64 %r
}


define i64 @choices(i64 %v, double %d) {
  call void asm sideeffect "# $0", "r|m"(i64 %v)
  call void asm sideeffect "# $0", "x|m"(double %d)
  call void asm sideeffect "# $0", "{ax}|r"(i64 %v)
  call void asm sideeffect "# $0", "i|r"(i64 9)
  call void asm sideeffect "# $0", "I|r"(i64 79)
  %x = call i64 asm "movq $1, $0; addq $2, $0", "=&r|r,r|r,r|m,~{flags}"(i64 5, i64 %v)
  ret i64 %x
}

define i64 @jump(i64 %v) {
  callbr void asm sideeffect "testq $0,$0; jz ${1:l}", "r|m,!i,~{flags}"(i64 %v)
    to label %next [label %taken]
next:
  ret i64 1
taken:
  ret i64 2
}
