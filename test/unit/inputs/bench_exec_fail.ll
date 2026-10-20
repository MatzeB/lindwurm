target triple = "x86_64-unknown-linux-gnu"
@bad = private constant [26 x i8] c"/no/such/llparse-program!\00"
declare i32 @execve(ptr, ptr, ptr)
declare i32 @execveat(i32, ptr, ptr, ptr, i32)
define void @known_work() naked noinline {
 call void asm sideeffect "nop; nop; nop; retq", ""()
 unreachable
}
define i32 @main(i32 %argc, ptr %argv) {
 call void @known_work()
 %args = alloca ptr
 store ptr null, ptr %args
 %a = call i32 @execve(ptr @bad, ptr %args, ptr %args)
 call void @known_work()
 %b = call i32 @execveat(i32 -100, ptr @bad, ptr %args, ptr %args, i32 0)
 call void @known_work()
 %exit7 = icmp sgt i32 %argc, 1
 %status = select i1 %exit7, i32 7, i32 0
 ret i32 %status
}
