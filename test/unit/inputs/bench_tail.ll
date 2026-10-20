target triple = "x86_64-unknown-linux-gnu"
define void @tail_a() naked noinline {
 call void asm sideeffect "nop; retq", ""()
 unreachable
}
define void @tail_b() naked noinline {
 call void asm sideeffect "nop; nop; retq", ""()
 unreachable
}
define void @tail_dispatch(i32 %x) naked noinline {
 call void asm sideeffect "test %edi, %edi; je tail_a; jmp tail_b", ""()
 unreachable
}
define i32 @main() {
 call void @tail_dispatch(i32 0)
 call void @tail_dispatch(i32 1)
 ret i32 0
}
