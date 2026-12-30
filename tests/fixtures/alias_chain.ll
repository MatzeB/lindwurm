target triple = "x86_64-unknown-linux-gnu"
@a = global i32 5
@b = alias i32, ptr @a
@c = alias i32, ptr @b
define i32 @f() { ret i32 1 }
@g = alias i32 (), ptr @f
@h = alias i32 (), ptr @g
!llvm.module.flags = !{!0}
!0 = !{i32 8, !"PIC Level", i32 2}
