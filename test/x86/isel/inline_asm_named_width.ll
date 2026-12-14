target triple = "x86_64-unknown-linux-gnu"

define i64 @named_input(i64 %unused, i64 %value) {
  %r = call i64 asm "movq $1, $0", "=r,{di}"(i64 %value)
  ret i64 %r
}

define i64 @named_output(i64 %value) {
  %r = call i64 asm "movq $1, $0", "={r8w},r"(i64 %value)
  ret i64 %r
}

define i64 @named_tie(i64 %value) {
  %r = call i64 asm "leaq 1($1), $0", "={dl},0"(i64 %value)
  ret i64 %r
}

define ptr @named_load(ptr %address) {
  %p = load ptr, ptr %address, align 8
  %r = call ptr asm "movq $1, $0", "=r,{edi}"(ptr %p)
  ret ptr %r
}

define i16 @named_word(i16 %value) {
  %r = call i16 asm "movw $1, $0", "={r8d},{al}"(i16 %value)
  ret i16 %r
}

define i8 @named_high_byte(i8 %value) {
  %r = call i8 asm "incb $0", "={ah},0,~{flags}"(i8 %value)
  ret i8 %r
}

define i64 @named_widened_tie(i32 %value) {
  %r = call i64 asm "leaq 1($1), $0", "={dx},0"(i32 %value)
  ret i64 %r
}

define i64 @named_xmm(i64 %value) {
  %r = call i64 asm "movq $1, $0", "={xmm0},r"(i64 %value)
  ret i64 %r
}

define <16 x i32> @named_zmm(<16 x i32> %value) "target-cpu"="skylake-avx512" {
  %r = call <16 x i32> asm "vpaddd $1, $1, $0", "={zmm3},0"(<16 x i32> %value)
  ret <16 x i32> %r
}
