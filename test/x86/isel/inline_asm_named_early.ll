target triple = "x86_64-unknown-linux-gnu"

; Rust's CPUID sequence saves RBX in the first early-clobber output.
define { i32, i32, i32, i32 } @leaf_zero() {
  %r = call { i32, i32, i32, i32 } asm sideeffect inteldialect "mov ${0:q}, rbx\0Acpuid\0Axchg ${0:q}, rbx", "=&r,=&{ax},=&{cx},=&{dx},1,2,~{memory}"(i32 0, i32 0)
  ret { i32, i32, i32, i32 } %r
}

; The value in the fixed tied register is overwritten before its other read.
define i64 @shared_early(i64 %x) {
  %fixed = call i64 asm "movq $1, $0", "={rax},r"(i64 %x)
  %r = call i64 asm "incq $0; addq $2, $0", "=&{rax},0,r,~{flags}"(i64 %fixed, i64 %fixed)
  ret i64 %r
}

define i64 @untied_early(i64 %x) {
  %fixed = call i64 asm "movq $1, $0", "={rax},r"(i64 %x)
  %r = call i64 asm "movq $$8, $0; addq $1, $0", "=&{rax},r,~{flags}"(i64 %fixed)
  ret i64 %r
}

@failure = private constant [20 x i8] c"named early clobber\00"
declare i32 @puts(ptr)

define i32 @main() {
  %a = call i64 @shared_early(i64 41)
  %b = call i64 @untied_early(i64 34)
  %ac = icmp eq i64 %a, 83
  %bc = icmp eq i64 %b, 42
  %ok = and i1 %ac, %bc
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr @failure)
  ret i32 1
}
