; smail redirects stderr before popen. The child mode also ignores a rejected
; fork child's status, so the profiler must inspect errors beyond the root.
target triple = "x86_64-unknown-linux-gnu"
@stderr = external global ptr
@null = private constant [10 x i8] c"/dev/null\00"
@mode = private constant [2 x i8] c"w\00"
@command = private constant [5 x i8] c"true\00"
declare ptr @freopen(ptr, ptr, ptr)
declare ptr @popen(ptr, ptr)
declare i32 @pclose(ptr)
declare i32 @fork()
declare i32 @waitpid(i32, ptr, i32)
declare void @_exit(i32) noreturn

define i32 @main(i32 %argc, ptr %argv) {
  %err = load ptr, ptr @stderr
  %redirected = call ptr @freopen(ptr @null, ptr @mode, ptr %err)
  %bad = icmp eq ptr %redirected, null
  br i1 %bad, label %failure, label %start
start:
  %fork_mode = icmp sgt i32 %argc, 1
  br i1 %fork_mode, label %fork, label %open
fork:
  %pid = call i32 @fork()
  %failed = icmp slt i32 %pid, 0
  br i1 %failed, label %failure, label %forked
forked:
  %child = icmp eq i32 %pid, 0
  br i1 %child, label %open, label %wait
wait:
  %waited = call i32 @waitpid(i32 %pid, ptr null, i32 0)
  %wait_failed = icmp slt i32 %waited, 0
  %result = zext i1 %wait_failed to i32
  ret i32 %result
open:
  %pipe = call ptr @popen(ptr @command, ptr @mode)
  %no_pipe = icmp eq ptr %pipe, null
  br i1 %no_pipe, label %failure, label %close
close:
  %status = call i32 @pclose(ptr %pipe)
  %close_failed = icmp ne i32 %status, 0
  %exit_code = zext i1 %close_failed to i32
  br i1 %fork_mode, label %child_exit, label %done
child_exit:
  call void @_exit(i32 %exit_code)
  unreachable
done:
  ret i32 %exit_code
failure:
  ret i32 1
}
