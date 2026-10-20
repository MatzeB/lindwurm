; vfork and libc's posix_spawn must be rejected by the instruction profiler.
target triple = "x86_64-unknown-linux-gnu"
@environ = external global ptr
@path = private constant [10 x i8] c"/bin/true\00"
declare i32 @vfork()
declare void @_exit(i32) noreturn
declare i32 @waitpid(i32, ptr, i32)
declare i32 @posix_spawn(ptr, ptr, ptr, ptr, ptr, ptr)

define i32 @main(i32 %argc, ptr %argv) {
  %spawn = icmp sgt i32 %argc, 1
  br i1 %spawn, label %spawn_call, label %vfork_call
vfork_call:
  %child = call i32 @vfork()
  %is_child = icmp eq i32 %child, 0
  br i1 %is_child, label %exit_child, label %wait
exit_child:
  call void @_exit(i32 0)
  unreachable
spawn_call:
  %pid = alloca i32
  %args = alloca [2 x ptr]
  store ptr @path, ptr %args
  %end = getelementptr ptr, ptr %args, i64 1
  store ptr null, ptr %end
  %env = load ptr, ptr @environ
  %err = call i32 @posix_spawn(ptr %pid, ptr @path, ptr null, ptr null,
                              ptr %args, ptr %env)
  %failed = icmp ne i32 %err, 0
  br i1 %failed, label %failure, label %spawned
spawned:
  %spawn_pid = load i32, ptr %pid
  br label %wait
wait:
  %waiting = phi i32 [ %child, %vfork_call ], [ %spawn_pid, %spawned ]
  %status = call i32 @waitpid(i32 %waiting, ptr null, i32 0)
  ret i32 0
failure:
  ret i32 1
}
