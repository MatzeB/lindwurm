target triple = "x86_64-unknown-linux-gnu"

module asm ".pushsection .text.module_intel,\22ax\22,@progbits"
module asm ".globl intel_increment"
module asm "intel_increment:"
module asm "  lea eax, [rdi + 1]"
module asm "  ret"
module asm ".popsection"

declare i32 @intel_increment(i32)

define i32 @main() {
  %result = call i32 @intel_increment(i32 41)
  %error = sub i32 %result, 42
  ret i32 %error
}
