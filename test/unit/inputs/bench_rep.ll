; SPDX-License-Identifier: BSD-3-Clause
; Exposes architectural REP instructions versus Callgrind iteration counting.
target triple = "x86_64-unknown-linux-gnu"
@source = global [16 x i8] c"abcdefghijklmnop"
@destination = global [16 x i8] zeroinitializer
define i32 @main() {
  call void asm sideeffect "mov $$16, %rcx; lea source(%rip), %rsi; lea destination(%rip), %rdi; rep movsb", "~{rcx},~{rsi},~{rdi},~{memory}"()
  %last = load i8, ptr getelementptr ([16 x i8], ptr @destination, i64 0, i64 15)
  %wrong = icmp ne i8 %last, 112
  %status = zext i1 %wrong to i32
  ret i32 %status
}
