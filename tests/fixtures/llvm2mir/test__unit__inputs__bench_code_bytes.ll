; Code of known encoding for --code-bytes: @spin is written in assembly, so
; its sizes do not depend on a compiler. It runs 2 instructions (4 bytes),
; the padding in front of its loop once, the 3-instruction loop (6 bytes)
; four times and its return (1 byte): 15 instructions and 29 bytes without
; the padding; statically 6 instructions and 11 bytes. The padding is 2
; instructions of 12 bytes in front of the loop and, where @main follows
; 16-byte aligned, a 9-byte nop after the return: with it 17 instructions
; and 41 bytes ran, statically 9 and 32 (--include-padding).
target triple = "x86_64-unknown-linux-gnu"

module asm "\09.text"
module asm "\09.globl\09spin"
module asm "\09.type\09spin,@function"
module asm "\09.p2align\094"
module asm "spin:"
module asm "\09movl\09%edi, %ecx"
module asm "\09xorl\09%eax, %eax"
module asm "\09.p2align\094"
module asm "1:"
module asm "\09addl\09%ecx, %eax"
module asm "\09decl\09%ecx"
module asm "\09jne\091b"
module asm "\09retq"
module asm "\09.size\09spin, .-spin"

declare i32 @spin(i32)

define i32 @main() {
entry:
  %sum = call i32 @spin(i32 4)
  %status = sub i32 %sum, 10
  ret i32 %status
}
