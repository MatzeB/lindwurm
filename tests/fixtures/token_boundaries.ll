source_filename="token-boundaries.c"
target	datalayout="e-p:64:64"
target	triple="x86_64-unknown-linux-gnu"
module	asm"nop"
declare	cc42 i32 @callee(i32)
define	cc42 i32 @f(ptr %p, i32 %x) {
entry:
  %v = load volatile<2 x i32>, ptr %p
  store volatile<2 x i32> %v, ptr %p
  %r = tail	call	cc42 i32 @callee(i32 %x)
  ret i32 %r
}
