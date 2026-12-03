target triple = "x86_64-unknown-linux-gnu"

define i8 @carry(i32 %lhs, i32 %rhs) {
  %result = call i8 asm "cmpl $2, $1", "={@ccc},r,r,~{flags}"(i32 %lhs, i32 %rhs)
  ret i8 %result
}

define {i32, i8, i32} @flags_pair(i32 %lhs, i32 %rhs) {
  %result = call {i32, i8, i32} asm "addl $4, $0", "=r,={@ccc},={@cco},0,r,~{flags}"(i32 %lhs, i32 %rhs)
  ret {i32, i8, i32} %result
}

; The second asm changes the flags and the first result survives it.
define i32 @flag_across_asm(i32 %x) {
  %zero = call i32 asm sideeffect "testl $1, $1", "={@ccz},r,~{flags}"(i32 %x)
  %negative = call i32 asm sideeffect "testl $1, $1", "={@ccs},r,~{flags}"(i32 %x)
  %hi = shl i32 %negative, 1
  %result = or i32 %hi, %zero
  ret i32 %result
}

define i32 @bool_byte(i32 %raw) {
  %bit = trunc i32 %raw to i1
  %result = call i32 asm "movzbl $1, $0", "=r,q"(i1 %bit)
  ret i32 %result
}

define i32 @bool_wide(i32 %raw) {
  %bit = trunc i32 %raw to i1
  %result = call i32 asm "movl ${1:k}, $0", "=r,{eax}"(i1 %bit)
  ret i32 %result
}

define i32 @bool_tied(i32 %raw) {
  %bit = trunc i32 %raw to i1
  %flipped = call i1 asm "xorb $$1, $0", "=q,0,~{flags}"(i1 %bit)
  %result = zext i1 %flipped to i32
  ret i32 %result
}

@ip_address = dso_local global [2 x i32] [i32 123, i32 456], align 4

define i32 @ip_int() {
  %out = call i32 asm "movl $1, $0", "=r,ip"(i32 42)
  ret i32 %out
}

define ptr @ip_symbol() {
  %out = call ptr asm "leaq ${1:c}(%rip), $0", "=r,ip"(
    i64 ptrtoint (
      ptr getelementptr inbounds ([2 x i32], ptr @ip_address, i64 0, i64 1) to i64))
  ret ptr %out
}

define i32 @ip_reg(ptr %address) {
  %out = call i32 asm sideeffect "movl ${1:a}, $0", "=r,ip,~{memory}"(ptr %address)
  ret i32 %out
}
