; Callgrind-only fork-prefix snapshot (dumping also resets the counters). Build with clang -shared -fPIC.
target triple = "x86_64-unknown-linux-gnu"
@fork_marker = private constant [20 x i8] c"llparse-fork-prefix\00"
@request = internal constant [6 x i64] [i64 1129578499, i64 ptrtoint (ptr @fork_marker to i64), i64 0, i64 0, i64 0, i64 0]
@key = private constant [24 x i8] c"LLPARSE_CALLGRIND_IMAGE\00"
@format = private constant [8 x i8] c"%016llu\00"
@image_value = internal global ptr null
@llvm.global_ctors = appending global [1 x { i32, ptr, ptr }] [{ i32, ptr, ptr } {i32 65535, ptr @init, ptr null}]
declare void @abort() noreturn
declare i32 @pthread_atfork(ptr, ptr, ptr)
declare ptr @getenv(ptr)
declare i64 @strtoull(ptr, ptr, i32)
declare i32 @snprintf(ptr, i64, ptr, ...)
declare i32 @setenv(ptr, ptr, i32)
define internal void @reset() {
 %r = call i64 asm sideeffect "rolq $$3, %rdi; rolq $$13, %rdi; rolq $$61, %rdi; rolq $$51, %rdi; xchgq %rbx,%rbx", "={dx},{ax},0,~{cc},~{memory}"(ptr @request, i64 0)
 ; The child's first dump expands its filename using the inherited image
 ; value. Advance it in place for a subsequent exec: no allocation or locks
 ; are safe in this handler when the parent had other threads.
 %value = load ptr, ptr @image_value
 br label %digit
 digit:
 %index = phi i64 [15, %0], [%previous, %carry]
 %address = getelementptr i8, ptr %value, i64 %index
 %character = load i8, ptr %address
 %nine = icmp eq i8 %character, 57
 br i1 %nine, label %carry, label %increment
 carry:
 store i8 48, ptr %address
 %previous = sub i64 %index, 1
 %more = icmp sge i64 %previous, 0
 br i1 %more, label %digit, label %done
 increment:
 %next = add i8 %character, 1
 store i8 %next, ptr %address
 br label %done
 done:
 ret void
}
@running_request = internal constant [6 x i64] [i64 4097, i64 0, i64 0, i64 0, i64 0, i64 0]
define internal void @init() {
entry:
 %running = call i64 asm sideeffect "rolq $$3, %rdi; rolq $$13, %rdi; rolq $$61, %rdi; rolq $$51, %rdi; xchgq %rbx,%rbx", "={dx},{ax},0,~{cc},~{memory}"(ptr @running_request, i64 0)
 %active = icmp ne i64 %running, 0
 br i1 %active, label %start, label %done
start:
 %buf = alloca [32 x i8]
 %old = call ptr @getenv(ptr @key)
 %missing = icmp eq ptr %old, null
 br i1 %missing, label %write, label %read
read:
 %n = call i64 @strtoull(ptr %old, ptr null, i32 10)
 br label %write
write:
 %v = phi i64 [0, %start], [%n, %read]
 %next = add i64 %v, 1
 %printed = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %buf, i64 32, ptr @format, i64 %next)
 %env = call i32 @setenv(ptr @key, ptr %buf, i32 1)
 %value = call ptr @getenv(ptr @key)
 store ptr %value, ptr @image_value
 %registered = call i32 @pthread_atfork(ptr null, ptr null, ptr @reset)
 %env_ok = icmp eq i32 %env, 0
 %registered_ok = icmp eq i32 %registered, 0
 %ok = and i1 %env_ok, %registered_ok
 br i1 %ok, label %done, label %failed
failed:
 call void @abort()
 unreachable
done:
 ret void
}
