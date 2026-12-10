target triple = "x86_64-unknown-linux-gnu"

module asm ".section .rodata.module_asm,\22a\22,@progbits"
module asm ".globl module_asm_value"
module asm "module_asm_value: .long 40"
module asm ".globl module_asm_alias"
module asm ".set module_asm_alias, module_asm_backing"
module asm(target_cpu: "haswell", target_features: "+avx") ".macro return_two reg\0A  movl $2, \\reg\0A.endm\0A"

@module_asm_value = external dso_local constant i32
@module_asm_backing = global i32 17

define i32 @module_asm_read() {
  %delta = call i32 asm sideeffect "return_two $0", "=r"()
  %value = load i32, ptr @module_asm_value
  %result = add i32 %value, %delta
  ret i32 %result
}

define i32 @module_asm_again() {
  %delta = call i32 asm sideeffect "return_two $0", "=r"()
  ret i32 %delta
}
