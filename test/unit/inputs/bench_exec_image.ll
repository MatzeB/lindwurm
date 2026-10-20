target triple = "x86_64-unknown-linux-gnu"
@environ = external global ptr
declare i32 @execve(ptr, ptr, ptr)
declare i32 @execveat(i32, ptr, ptr, ptr, i32)
define void @known_work() naked noinline {
 call void asm sideeffect "nop; nop; nop; retq", ""()
 unreachable
}
define i32 @main(i32 %argc, ptr %argv) {
 call void @known_work()
 %slot = getelementptr ptr, ptr %argv, i64 1
 %path = load ptr, ptr %slot
 %env = load ptr, ptr @environ
 %args = alloca [2 x ptr]
 store ptr %path, ptr %args
 %end = getelementptr ptr, ptr %args, i64 1
 store ptr null, ptr %end
 %use_at = icmp sgt i32 %argc, 2
 br i1 %use_at, label %at, label %ordinary
at:
 %status_at = call i32 @execveat(i32 -100, ptr %path, ptr %args, ptr %env, i32 0)
 ret i32 1
ordinary:
 %status = call i32 @execve(ptr %path, ptr %args, ptr %env)
 ret i32 1
}
