; Ordinary direct/indirect calls, a builtin and inline assembly share arguments
; through SSA, while the special callee information lives in MIR properties.
target triple = "x86_64-unknown-linux-gnu"
declare i32 @llvm.bswap.i32(i32)

define i32 @ordinary(i32 %x) {
  %r = add i32 %x, 1
  ret i32 %r
}

define i32 @calls(i32 %x, ptr %fp) {
  %a = call i32 @ordinary(i32 %x)
  %b = call i32 %fp(i32 %a)
  %c = call i32 @llvm.bswap.i32(i32 %b)
  %d = call i32 asm sideeffect "", "=r,0"(i32 %c)
  ret i32 %d
}
