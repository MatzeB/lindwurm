target triple = "x86_64-unknown-linux-gnu"

; Linux x86-64/glibc layout for stack_t and struct sigaction.
%stack = type { ptr, i32, i64 }
%action = type { ptr, [16 x i64], i32, ptr }

@signal_stack = internal global [65536 x i8] zeroinitializer, align 16
@next_page = internal global ptr null
@faults = internal global i32 0
@map_error = private constant [16 x i8] c"stack map/setup\00"
@order_error = private constant [22 x i8] c"unexpected probe page\0A"
@fixed_error = private constant [18 x i8] c"fixed probe count\00"
@loop_error = private constant [17 x i8] c"loop probe count\00"
@dynamic_error = private constant [20 x i8] c"dynamic probe count\00"
@aligned_error = private constant [20 x i8] c"aligned probe count\00"
@outgoing_error = private constant [21 x i8] c"outgoing probe count\00"

declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
declare i32 @mprotect(ptr, i64, i32)
declare i32 @sigaltstack(ptr, ptr)
declare i32 @sigaction(i32, ptr, ptr)
declare i64 @write(i32, ptr, i64)
declare void @_exit(i32) noreturn
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare i32 @puts(ptr)
declare void @fixed()
declare void @large()
declare void @dynamic(i64)
declare void @aligned(i64)
declare void @outgoing(i64)

define void @consume(ptr %p, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g) {
  call void asm sideeffect "", "r,r"(ptr %p, i64 %g)
  ret void
}

define internal void @on_fault(i32 %signo, ptr %info, ptr %context) {
  %field = getelementptr i8, ptr %info, i64 16
  %address = load ptr, ptr %field
  %integer = ptrtoint ptr %address to i64
  %base = and i64 %integer, -4096
  %page = inttoptr i64 %base to ptr
  %expected = load ptr, ptr @next_page
  %correct = icmp eq ptr %page, %expected
  br i1 %correct, label %allow, label %wrong

allow:
  %previous = getelementptr i8, ptr %expected, i64 -4096
  store ptr %previous, ptr @next_page
  %count = load i32, ptr @faults
  %increment = add i32 %count, 1
  store i32 %increment, ptr @faults
  %status = call i32 @mprotect(ptr %page, i64 4096, i32 3)
  %ok = icmp eq i32 %status, 0
  br i1 %ok, label %done, label %wrong

done:
  ret void

wrong:
  call i64 @write(i32 2, ptr @order_error, i64 22)
  call void @_exit(i32 1)
  unreachable
}

define internal void @run(ptr %function, ptr %stack_top, i64 %size) naked {
  call void asm sideeffect "pushq %rbx\0Amovq %rsp, %rbx\0Amovq %rsi, %rsp\0Amovq %rdi, %rax\0Amovq %rdx, %rdi\0Acallq *%rax\0Amovq %rbx, %rsp\0Apopq %rbx\0Aretq", ""()
  unreachable
}

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %message)
  ret i32 1
}

define internal i32 @check_pages(ptr %mapping, ptr %top, ptr %function, i64 %size, i32 %expected, ptr %message) {
  %reset = call i32 @mprotect(ptr %mapping, i64 131072, i32 0)
  %entry_page = getelementptr i8, ptr %top, i64 -4096
  %writable = call i32 @mprotect(ptr %entry_page, i64 4096, i32 3)
  %status = or i32 %reset, %writable
  %ok = icmp eq i32 %status, 0
  br i1 %ok, label %start, label %fail

start:
  %first = getelementptr i8, ptr %top, i64 -8192
  store ptr %first, ptr @next_page
  store i32 0, ptr @faults
  %entry = getelementptr i8, ptr %top, i64 -32
  call void @run(ptr %function, ptr %entry, i64 %size)
  %count = load i32, ptr @faults
  %match = icmp eq i32 %count, %expected
  %result = call i32 @check(i1 %match, ptr %message)
  ret i32 %result

fail:
  %error = call i32 @check(i1 false, ptr @map_error)
  ret i32 %error
}

define i32 @main() {
  %stack = alloca %stack, align 8
  store ptr @signal_stack, ptr %stack
  %stack_flags = getelementptr %stack, ptr %stack, i32 0, i32 1
  store i32 0, ptr %stack_flags
  %stack_size = getelementptr %stack, ptr %stack, i32 0, i32 2
  store i64 65536, ptr %stack_size
  %stack_status = call i32 @sigaltstack(ptr %stack, ptr null)
  %action = alloca %action, align 8
  call void @llvm.memset.p0.i64(ptr align 8 %action, i8 0, i64 152, i1 false)
  store ptr @on_fault, ptr %action
  %action_flags = getelementptr %action, ptr %action, i32 0, i32 2
  store i32 134217732, ptr %action_flags
  %action_status = call i32 @sigaction(i32 11, ptr %action, ptr null)
  %status = or i32 %stack_status, %action_status
  %installed = icmp eq i32 %status, 0
  %mapping = call ptr @mmap(ptr null, i64 131072, i32 0, i32 34, i32 -1, i64 0)
  %mapped = icmp ne ptr %mapping, inttoptr (i64 -1 to ptr)
  %ok = and i1 %installed, %mapped
  br i1 %ok, label %run, label %fail

run:
  %end = getelementptr i8, ptr %mapping, i64 131072
  %address = ptrtoint ptr %end to i64
  %aligned_top = and i64 %address, -8192
  %top = inttoptr i64 %aligned_top to ptr
  %fixed = call i32 @check_pages(ptr %mapping, ptr %top, ptr @fixed, i64 0, i32 3, ptr @fixed_error)
  %large = call i32 @check_pages(ptr %mapping, ptr %top, ptr @large, i64 0, i32 9, ptr @loop_error)
  %dynamic = call i32 @check_pages(ptr %mapping, ptr %top, ptr @dynamic, i64 16368, i32 4, ptr @dynamic_error)
  %aligned = call i32 @check_pages(ptr %mapping, ptr %top, ptr @aligned, i64 12320, i32 3, ptr @aligned_error)
  %outgoing = call i32 @check_pages(ptr %mapping, ptr %top, ptr @outgoing, i64 4032, i32 1, ptr @outgoing_error)
  %a = add i32 %fixed, %large
  %b = add i32 %dynamic, %aligned
  %c = add i32 %a, %b
  %total = add i32 %c, %outgoing
  ret i32 %total

fail:
  %error = call i32 @check(i1 false, ptr @map_error)
  ret i32 %error
}
