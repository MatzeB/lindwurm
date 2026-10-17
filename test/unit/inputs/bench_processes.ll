target triple = "x86_64-unknown-linux-gnu"
@environ = external global ptr
@child = private constant [6 x i8] c"child\00"
declare i32 @fork()
declare i32 @execve(ptr, ptr, ptr)
declare i32 @waitpid(i32, ptr, i32)
declare i32 @pthread_create(ptr, ptr, ptr, ptr)
declare i32 @pthread_join(i64, ptr)
define void @known_work() naked noinline {
 call void asm sideeffect "nop; nop; nop; retq", ""()
 unreachable
}
define ptr @thread(ptr %arg) {
 call void @known_work()
 ret ptr null
}
define i32 @main(i32 %argc, ptr %argv) {
entry:
 %is_child = icmp sgt i32 %argc, 1
 br i1 %is_child, label %exec_child, label %parent_start
exec_child:
 call void @known_work()
 %repeat = icmp eq i32 %argc, 3
 br i1 %repeat, label %do_exec, label %done
done:
 ret i32 0
parent_start:
 call void @known_work()
 %pid = call i32 @fork()
 %fork_child = icmp eq i32 %pid, 0
 br i1 %fork_child, label %before_exec, label %parent
before_exec:
 call void @known_work()
 br label %do_exec
do_exec:
 %exe = load ptr, ptr %argv
 %args = alloca [4 x ptr]
 store ptr %exe, ptr %args
 %arg1 = getelementptr [4 x ptr], ptr %args, i32 0, i32 1
 store ptr @child, ptr %arg1
 %arg2 = getelementptr [4 x ptr], ptr %args, i32 0, i32 2
 %first_exec = icmp eq i32 %argc, 1
 %next_arg = select i1 %first_exec, ptr @child, ptr null
 store ptr %next_arg, ptr %arg2
 %arg3 = getelementptr [4 x ptr], ptr %args, i32 0, i32 3
 store ptr null, ptr %arg3
 %env = load ptr, ptr @environ
 %exec = call i32 @execve(ptr %exe, ptr %args, ptr %env)
 ret i32 1
parent:
 %tid = alloca i64
 %created = call i32 @pthread_create(ptr %tid, ptr null, ptr @thread, ptr null)
 %thread_id = load i64, ptr %tid
 %joined = call i32 @pthread_join(i64 %thread_id, ptr null)
 %waited = call i32 @waitpid(i32 %pid, ptr null, i32 0)
 ret i32 0
}
