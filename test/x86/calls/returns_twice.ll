target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%struct.__jmp_buf_tag = type { [8 x i64], i32, %struct.__sigset_t }
%struct.__sigset_t = type { [16 x i64] }

@env = global [1 x %struct.__jmp_buf_tag] zeroinitializer, align 16
@env2 = global [1 x %struct.__jmp_buf_tag] zeroinitializer, align 16
@senv = global [1 x %struct.__jmp_buf_tag] zeroinitializer, align 16
@bbuf = global [5 x ptr] zeroinitializer, align 16
@__const.slots.keep = private unnamed_addr constant [4 x i32] [i32 1, i32 2, i32 3, i32 4], align 16

define void @deep2(i32 noundef %0) #0 {
  tail call void @__longjmp_chk(ptr noundef nonnull @env, i32 noundef %0) #3
  unreachable
}

declare void @__longjmp_chk(ptr noundef, i32 noundef) #1

define void @deep1(i32 noundef %0) #2 {
  %2 = icmp eq i32 %0, 0
  br i1 %2, label %4, label %3

3:                                                ; preds = %1
  tail call void @deep2(i32 noundef %0)
  unreachable

4:                                                ; preds = %1
  ret void
}

define void @jump_env(i32 noundef %0) #0 {
  tail call void @__longjmp_chk(ptr noundef nonnull @env, i32 noundef %0) #3
  unreachable
}

define void @jump_env2(i32 noundef %0) #0 {
  tail call void @__longjmp_chk(ptr noundef nonnull @env2, i32 noundef %0) #3
  unreachable
}

define void @sjump(i32 noundef %0) #0 {
  tail call void @__longjmp_chk(ptr noundef nonnull @senv, i32 noundef %0) #3
  unreachable
}

define void @bjump() #0 {
  tail call void @llvm.eh.sjlj.longjmp(ptr nonnull @bbuf)
  unreachable
}

declare void @llvm.eh.sjlj.longjmp(ptr) #3

define void @bump(ptr nofree noundef captures(none) %0, i32 noundef %1) #2 {
  %3 = load i32, ptr %0, align 4
  %4 = add i32 %3, 1
  store i32 %4, ptr %0, align 4
  %5 = icmp slt i32 %4, %1
  br i1 %5, label %7, label %6

6:                                                ; preds = %2
  tail call void @__longjmp_chk(ptr noundef nonnull @env, i32 noundef 1) #3
  unreachable

7:                                                ; preds = %2
  ret void
}

define i32 @across(i32 noundef %0, i32 noundef %1, i32 noundef %2) #4 {
  %4 = call i32 @_setjmp(ptr noundef nonnull @env) #12
  %5 = icmp eq i32 %4, 0
  br i1 %5, label %13, label %6

6:                                                ; preds = %3
  %7 = mul i32 %4, 1000
  %8 = mul i32 %0, 100
  %9 = mul i32 %1, 10
  %10 = add i32 %9, %8
  %11 = add i32 %10, %2
  %12 = add i32 %11, %7
  br label %16

13:                                               ; preds = %3
  %14 = add i32 %1, %0
  %15 = add i32 %14, %2
  call void @deep1(i32 noundef %15)
  br label %16

16:                                               ; preds = %13, %6
  %17 = phi i32 [ %12, %6 ], [ -1, %13 ]
  ret i32 %17
}

declare void @llvm.lifetime.start.p0(ptr captures(none)) #5

declare i32 @_setjmp(ptr noundef) #6

declare void @llvm.lifetime.end.p0(ptr captures(none)) #5

define i32 @pressure(i32 noundef %0) #4 {
  %2 = mul i32 %0, 3
  %3 = xor i32 %0, 5
  %4 = call i32 @_setjmp(ptr noundef nonnull @env) #12
  %5 = icmp eq i32 %4, 0
  br i1 %5, label %18, label %6

6:                                                ; preds = %1
  %7 = srem i32 %0, 7
  %8 = sdiv i32 %0, 3
  %9 = or i32 %0, 64
  %10 = add i32 %0, 37
  %11 = mul i32 %10, %0
  %12 = add i32 %3, -5
  %13 = add i32 %12, %2
  %14 = add i32 %13, %9
  %15 = add i32 %14, %8
  %16 = add i32 %15, %7
  %17 = add i32 %16, %11
  ret i32 %17

18:                                               ; preds = %1
  %19 = add i32 %2, %3
  call void @jump_env(i32 noundef %19)
  unreachable
}

define i32 @slots(i32 noundef %0) #4 {
  %2 = alloca i32, align 4
  %3 = alloca [4 x i32], align 16
  call void @llvm.lifetime.start.p0(ptr nonnull %2) #11
  store i32 0, ptr %2, align 4
  call void @llvm.lifetime.start.p0(ptr nonnull %3) #11
  call void @llvm.memcpy.p0.p0.i64(ptr noundef nonnull align 16 dereferenceable(16) %3, ptr noundef nonnull align 16 dereferenceable(16) @__const.slots.keep, i64 16, i1 false)
  %4 = call i32 @_setjmp(ptr noundef nonnull @env) #12
  %5 = icmp eq i32 %4, 0
  br i1 %5, label %7, label %6

6:                                                ; preds = %1
  %count = load i32, ptr %2, align 4
  %k0 = load i32, ptr %3, align 16
  %p1 = getelementptr inbounds i8, ptr %3, i64 4
  %k1 = load i32, ptr %p1, align 4
  %p2 = getelementptr inbounds i8, ptr %3, i64 8
  %k2 = load i32, ptr %p2, align 8
  %p3 = getelementptr inbounds i8, ptr %3, i64 12
  %k3 = load i32, ptr %p3, align 4
  %hundreds = mul i32 %count, 100
  %s1 = add i32 %hundreds, %k0
  %s2 = add i32 %s1, %k1
  %s3 = add i32 %s2, %k2
  %s4 = add i32 %s3, %k3
  call void @llvm.lifetime.end.p0(ptr nonnull %3) #11
  call void @llvm.lifetime.end.p0(ptr nonnull %2) #11
  ret i32 %s4

7:                                                ; preds = %1, %7
  %8 = phi i32 [ %14, %7 ], [ 0, %1 ]
  %9 = and i32 %8, 3
  %10 = zext nneg i32 %9 to i64
  %11 = getelementptr inbounds nuw [4 x i8], ptr %3, i64 %10
  %12 = load i32, ptr %11, align 4
  %13 = add i32 %12, 10
  store i32 %13, ptr %11, align 4
  call void @bump(ptr noundef nonnull %2, i32 noundef %0)
  %14 = load i32, ptr %2, align 4
  br label %7
}

declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly captures(none), ptr noalias readonly captures(none), i64, i1 immarg) #5

define i32 @child_path(i32 noundef %0) #4 {
  %2 = alloca i32, align 4
  %3 = call i32 @vfork() #12
  %4 = icmp eq i32 %3, 0
  br i1 %4, label %5, label %6

5:                                                ; preds = %1
  call void @_exit(i32 noundef %0) #3
  unreachable

6:                                                ; preds = %1
  %7 = mul i32 %0, 3
  call void @llvm.lifetime.start.p0(ptr nonnull %2) #11
  %8 = call i32 @waitpid(i32 noundef %3, ptr noundef nonnull %2, i32 noundef 0) #11
  %9 = load i32, ptr %2, align 4
  %10 = lshr i32 %9, 8
  %11 = and i32 %10, 255
  %12 = mul nuw nsw i32 %11, 1000
  %13 = add i32 %12, %7
  call void @llvm.lifetime.end.p0(ptr nonnull %2) #11
  ret i32 %13
}

declare i32 @vfork() #6

declare void @_exit(i32 noundef) #7

declare i32 @waitpid(i32 noundef, ptr noundef, i32 noundef) #8

define i32 @nested(i32 noundef %0) #4 {
  %2 = alloca i32, align 4
  call void @llvm.lifetime.start.p0(ptr nonnull %2)
  store volatile i32 0, ptr %2, align 4
  %3 = call i32 @_setjmp(ptr noundef nonnull @env) #12
  %4 = icmp eq i32 %3, 0
  br i1 %4, label %9, label %5

5:                                                ; preds = %1
  %6 = load volatile i32, ptr %2, align 4
  %7 = mul i32 %6, 100
  %8 = add i32 %7, %3
  call void @llvm.lifetime.end.p0(ptr nonnull %2)
  ret i32 %8

9:                                                ; preds = %1
  store volatile i32 1, ptr %2, align 4
  %10 = call i32 @_setjmp(ptr noundef nonnull @env2) #12
  %11 = icmp eq i32 %10, 0
  br i1 %11, label %14, label %12

12:                                               ; preds = %9
  store volatile i32 2, ptr %2, align 4
  %13 = add i32 %10, %0
  call void @jump_env(i32 noundef %13)
  unreachable

14:                                               ; preds = %9
  call void @jump_env2(i32 noundef %0)
  unreachable
}

define i32 @sig(i32 noundef %0) #4 {
  %2 = call i32 @__sigsetjmp(ptr noundef nonnull @senv, i32 noundef 1) #12
  %3 = icmp eq i32 %2, 0
  br i1 %3, label %7, label %4

4:                                                ; preds = %1
  %5 = shl i32 %0, 1
  %6 = add i32 %2, %5
  ret i32 %6

7:                                                ; preds = %1
  %8 = add i32 %0, 1
  call void @sjump(i32 noundef %8)
  unreachable
}

declare i32 @__sigsetjmp(ptr noundef, i32 noundef) #6

define noundef i32 @builtin(i32 noundef %0) #4 {
  %2 = tail call ptr @llvm.frameaddress.p0(i32 0)
  store ptr %2, ptr @bbuf, align 16
  %3 = tail call ptr @llvm.stacksave.p0()
  store ptr %3, ptr getelementptr inbounds nuw (i8, ptr @bbuf, i64 16), align 16
  %4 = tail call i32 @llvm.eh.sjlj.setjmp(ptr nonnull @bbuf)
  %5 = icmp eq i32 %4, 0
  br i1 %5, label %9, label %6

6:                                                ; preds = %1
  %7 = mul i32 %0, 5
  %8 = add i32 %7, 1
  ret i32 %8

9:                                                ; preds = %1
  tail call void @bjump()
  unreachable
}

declare ptr @llvm.frameaddress.p0(i32 immarg) #9

declare ptr @llvm.stacksave.p0() #10

declare i32 @llvm.eh.sjlj.setjmp(ptr) #11

define i32 @counted(i32 noundef %0) #4 {
  %2 = alloca i32, align 4
  call void @llvm.lifetime.start.p0(ptr nonnull %2)
  store volatile i32 0, ptr %2, align 4
  %3 = call i32 @_setjmp(ptr noundef nonnull @env) #12
  %4 = icmp eq i32 %3, 0
  br i1 %4, label %7, label %5

5:                                                ; preds = %1
  %6 = load volatile i32, ptr %2, align 4
  br label %19

7:                                                ; preds = %1
  store volatile i32 0, ptr %2, align 4
  %8 = load volatile i32, ptr %2, align 4
  %9 = icmp slt i32 %8, %0
  br i1 %9, label %10, label %19

10:                                               ; preds = %7, %14
  %11 = load volatile i32, ptr %2, align 4
  %12 = icmp eq i32 %11, 5
  br i1 %12, label %13, label %14

13:                                               ; preds = %10
  call void @jump_env(i32 noundef 1)
  unreachable

14:                                               ; preds = %10
  %15 = load volatile i32, ptr %2, align 4
  %16 = add i32 %15, 1
  store volatile i32 %16, ptr %2, align 4
  %17 = load volatile i32, ptr %2, align 4
  %18 = icmp slt i32 %17, %0
  br i1 %18, label %10, label %19

19:                                               ; preds = %14, %7, %5
  %20 = phi i32 [ %6, %5 ], [ -1, %7 ], [ -1, %14 ]
  call void @llvm.lifetime.end.p0(ptr nonnull %2)
  ret i32 %20
}

; A slot that does not escape, written after setjmp, read only after the
; longjmp.
define i32 @local_store(i32 %n) {
  %slot = alloca i32, align 4
  store i32 0, ptr %slot, align 4
  %r = call i32 @_setjmp(ptr @env)
  %z = icmp eq i32 %r, 0
  br i1 %z, label %go, label %back
go:
  store i32 %n, ptr %slot, align 4
  call void @jump_env(i32 1)
  unreachable
back:
  %v = load i32, ptr %slot, align 4
  ret i32 %v
}

; Two slots of disjoint lifetime: the first is read after the longjmp.
define i32 @two_slots(i32 %n) {
  %a = alloca [16 x i32], align 16
  %b = alloca [16 x i32], align 16
  call void @llvm.lifetime.start.p0(ptr %a)
  store i32 %n, ptr %a, align 4
  %r = call i32 @_setjmp(ptr @env)
  %z = icmp eq i32 %r, 0
  br i1 %z, label %go, label %back
go:
  call void @llvm.lifetime.start.p0(ptr %b)
  store i32 99, ptr %b, align 4
  call void @opaque(ptr %b)
  call void @llvm.lifetime.end.p0(ptr %b)
  call void @jump_env(i32 1)
  unreachable
back:
  %v = load i32, ptr %a, align 4
  call void @llvm.lifetime.end.p0(ptr %a)
  ret i32 %v
}

; A value defined on one path around a loop, read behind the setjmp,
; while a call on the other path may jump there first: demoted.
define i32 @demoted(i1 %c, i32 %n) {
entry:
  br label %head
head:
  %i = phi i32 [ 0, %entry ], [ %i.left, %left.arrival ], [ %i.right, %right ]
  br i1 %c, label %left, label %right
left:
  %d = add i32 %i, 3
  %r = call i32 @_setjmp(ptr @env)
  %i.left = add i32 %d, %r
  %stop = icmp sgt i32 %i.left, %n
  br i1 %stop, label %done, label %left.arrival
left.arrival:
  br label %head
right:
  call void @opaque(ptr null)
  %i.right = add i32 %i, 1
  br label %head
done:
  ret i32 %d
}

; __builtin_setjmp between two dynamic allocas: the longjmp restores the
; stack pointer, and the first allocation keeps its contents.
define i32 @builtin_dynamic(i32 %n) #4 {
  %p = alloca i8, i32 %n, align 16
  store i32 1234, ptr %p, align 16
  %fp = call ptr @llvm.frameaddress.p0(i32 0)
  store ptr %fp, ptr @bbuf, align 16
  %sp = call ptr @llvm.stacksave.p0()
  store ptr %sp, ptr getelementptr inbounds nuw (i8, ptr @bbuf, i64 16), align 16
  %r = call i32 @llvm.eh.sjlj.setjmp(ptr nonnull @bbuf)
  %z = icmp eq i32 %r, 0
  br i1 %z, label %go, label %back
go:
  %q = alloca i8, i32 %n, align 16
  call void @opaque(ptr %q)
  call void @bjump()
  unreachable
back:
  %v = load i32, ptr %p, align 16
  %after = alloca i8, i32 %n, align 16
  call void @opaque(ptr %after)
  %w = load i32, ptr %after, align 16
  %sum = add i32 %v, %w
  ret i32 %sum
}

define void @opaque(ptr %p) #2 {
  %null = icmp eq ptr %p, null
  br i1 %null, label %done, label %write
write:
  store i32 77, ptr %p, align 4
  br label %done
done:
  ret void
}

; An invoke that may jump back: a normal edge into a join, a landing pad and
; an abnormal edge.
define i32 @invoked(i32 %n) #4 personality ptr @__gcc_personality_v0 {
entry:
  %v = alloca i32, align 4
  store volatile i32 %n, ptr %v, align 4
  %r = call i32 @_setjmp(ptr @env) #12
  %z = icmp eq i32 %r, 0
  br i1 %z, label %first, label %second
first:
  %x = invoke i32 @value_or_jump(i32 %n)
          to label %join unwind label %pad
second:
  %l = load volatile i32, ptr %v, align 4
  %s = add i32 %l, %r
  br label %join
join:
  %p = phi i32 [ %x, %first ], [ %s, %second ]
  ret i32 %p
pad:
  %lp = landingpad { ptr, i32 }
          cleanup
  resume { ptr, i32 } %lp
}

define i32 @value_or_jump(i32 %n) #2 {
  %zero = icmp eq i32 %n, 0
  br i1 %zero, label %value, label %jump
value:
  ret i32 77
jump:
  %j = mul i32 %n, 10
  call void @jump_env(i32 %j)
  unreachable
}

declare i32 @__gcc_personality_v0(...)

; setjmp itself invoked.
define i32 @invoked_setjmp(i32 %n) #4 personality ptr @__gcc_personality_v0 {
entry:
  %r = invoke i32 @_setjmp(ptr @env) #12
          to label %cont unwind label %pad
cont:
  %z = icmp eq i32 %r, 0
  br i1 %z, label %first, label %second
first:
  call void @deep1(i32 %n)
  ret i32 -1
second:
  ret i32 %r
pad:
  %lp = landingpad { ptr, i32 }
          cleanup
  resume { ptr, i32 } %lp
}

; A call that may jump back and returns its result in memory.
define i32 @big_jump(i32 %n) #4 {
  %r = call i32 @_setjmp(ptr @env) #12
  %z = icmp eq i32 %r, 0
  br i1 %z, label %first, label %second
first:
  %b = call { i64, i64, i64, i64 } @big_or_jump(i32 %n)
  %b0 = extractvalue { i64, i64, i64, i64 } %b, 0
  %b1 = extractvalue { i64, i64, i64, i64 } %b, 1
  %b2 = extractvalue { i64, i64, i64, i64 } %b, 2
  %b3 = extractvalue { i64, i64, i64, i64 } %b, 3
  %s01 = add i64 %b0, %b1
  %s23 = add i64 %b2, %b3
  %s = add i64 %s01, %s23
  %t = trunc i64 %s to i32
  ret i32 %t
second:
  %u = add i32 %r, 100
  ret i32 %u
}

define { i64, i64, i64, i64 } @big_or_jump(i32 %n) #2 {
  %zero = icmp eq i32 %n, 0
  br i1 %zero, label %value, label %jump
value:
  ret { i64, i64, i64, i64 } { i64 1, i64 2, i64 3, i64 4 }
jump:
  call void @jump_env(i32 %n)
  unreachable
}

; A setjmp of our own that returns in RAX, RDX and XMM0 at once, and its
; longjmp, which sets all three: a buffer of the return address, the stack
; pointer behind it and the callee-saved registers.
define void @rt_setjmp(ptr %buf) naked noinline nounwind {
  call void asm sideeffect "movq (%rsp), %rax\0A\09movq %rax, (%rdi)\0A\09leaq 8(%rsp), %rax\0A\09movq %rax, 8(%rdi)\0A\09movq %rbx, 16(%rdi)\0A\09movq %rbp, 24(%rdi)\0A\09movq %r12, 32(%rdi)\0A\09movq %r13, 40(%rdi)\0A\09movq %r14, 48(%rdi)\0A\09movq %r15, 56(%rdi)\0A\09xorl %eax, %eax\0A\09xorl %edx, %edx\0A\09xorps %xmm0, %xmm0\0A\09retq", ""()
  unreachable
}

define void @rt_longjmp(ptr %buf, i64 %a, i64 %d, double %x) naked noinline noreturn nounwind {
  call void asm sideeffect "movq 16(%rdi), %rbx\0A\09movq 24(%rdi), %rbp\0A\09movq 32(%rdi), %r12\0A\09movq 40(%rdi), %r13\0A\09movq 48(%rdi), %r14\0A\09movq 56(%rdi), %r15\0A\09movq 8(%rdi), %rsp\0A\09movq %rsi, %rax\0A\09jmpq *(%rdi)", ""()
  unreachable
}

; Returns-twice calls returning a double, an i128 and a pair: the second
; return brings 2.5 * n, n << 64 | n + 1, { n, n + 2 }.
define i32 @twice_double(i32 %n) #4 {
  %buf = alloca [8 x i64], align 16
  %r = call double @rt_setjmp(ptr %buf) #12
  %z = fcmp oeq double %r, 0.0
  br i1 %z, label %first, label %second
first:
  %f = sitofp i32 %n to double
  %x = fmul double %f, 2.5
  call void @rt_longjmp(ptr %buf, i64 0, i64 0, double %x) #3
  unreachable
second:
  %i = fptosi double %r to i32
  ret i32 %i
}

define i32 @twice_i128(i32 %n) #4 {
  %buf = alloca [8 x i64], align 16
  %r = call i128 @rt_setjmp(ptr %buf) #12
  %z = icmp eq i128 %r, 0
  br i1 %z, label %first, label %second
first:
  %lo = zext i32 %n to i64
  %hi = add i64 %lo, 1
  call void @rt_longjmp(ptr %buf, i64 %lo, i64 %hi, double 0.0) #3
  unreachable
second:
  %h128 = lshr i128 %r, 64
  %h = trunc i128 %h128 to i32
  %l = trunc i128 %r to i32
  %m = mul i32 %h, 1000
  %s = add i32 %m, %l
  ret i32 %s
}

define i32 @twice_pair(i32 %n) #4 {
  %buf = alloca [8 x i64], align 16
  %r = call { i64, i64 } @rt_setjmp(ptr %buf) #12
  %a = extractvalue { i64, i64 } %r, 0
  %b = extractvalue { i64, i64 } %r, 1
  %z = icmp eq i64 %a, 0
  br i1 %z, label %first, label %second
first:
  %lo = zext i32 %n to i64
  %hi = add i64 %lo, 2
  call void @rt_longjmp(ptr %buf, i64 %lo, i64 %hi, double 0.0) #3
  unreachable
second:
  %m = mul i64 %b, 1000
  %s = add i64 %m, %a
  %t = trunc i64 %s to i32
  ret i32 %t
}

; A value computed between two setjmps, the first one's result unread: a
; longjmp to the second keeps it, as nothing modifies it in between.
define i32 @between(i32 %n) #4 {
  %r1 = call i32 @_setjmp(ptr @env2) #12
  %x = load volatile i32, ptr @counter, align 4
  %x2 = mul i32 %x, %n
  %r2 = call i32 @_setjmp(ptr @env) #12
  %z = icmp eq i32 %r2, 0
  br i1 %z, label %first, label %second
first:
  call void @jump_env(i32 1)
  unreachable
second:
  ret i32 %x2
}

@counter = global i32 7, align 4

; An ordinary call with stack arguments after a setjmp, in a function with
; a dynamic stack: the stack restore goes on its normal edge, not into the
; dispatch block its abnormal edge enters.
define internal i32 @seventh(i32 %a, i32 %b, i32 %c, i32 %d, i32 %e, i32 %f, i32 %g, ptr %p) noinline {
  store volatile i32 %g, ptr %p, align 4
  ret i32 %g
}

define i32 @stack_arguments(i32 %n) {
  %p = alloca i32, i32 %n, align 16
  %sj = call i32 @_setjmp(ptr @env)
  %r = call i32 @seventh(i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, ptr %p)
  ret i32 %r
}

; A __builtin_setjmp with no call after it that could jump: its receiver
; is never entered, and its address names the setjmp's continuation.
@nbuf = internal global [5 x ptr] zeroinitializer, align 16

define i32 @no_jumper() {
  %fp = call ptr @llvm.frameaddress.p0(i32 0)
  store ptr %fp, ptr @nbuf, align 8
  %sp = call ptr @llvm.stacksave.p0()
  store ptr %sp, ptr getelementptr ([5 x ptr], ptr @nbuf, i64 0, i64 2), align 8
  %r = call i32 @llvm.eh.sjlj.setjmp(ptr @nbuf)
  ret i32 %r
}

; nocallback does not hold for a function this module defines: the call of
; @local_jump may jump back, although compiled after it, @local_jump has no
; body left.
@lbuf = internal global [5 x ptr] zeroinitializer, align 16
@lvalue = internal global i32 0, align 4

define internal void @local_jump() nocallback noinline noreturn nounwind {
  store i32 2, ptr @lvalue, align 4
  call void @llvm.eh.sjlj.longjmp(ptr @lbuf)
  unreachable
}

define i32 @local_nocallback() {
entry:
  store i32 1, ptr @lvalue, align 4
  %fp = call ptr @llvm.frameaddress.p0(i32 0)
  store ptr %fp, ptr @lbuf, align 8
  %sp = call ptr @llvm.stacksave.p0()
  store ptr %sp, ptr getelementptr ([5 x ptr], ptr @lbuf, i64 0, i64 2), align 8
  %sj = call i32 @llvm.eh.sjlj.setjmp(ptr @lbuf)
  %first = icmp eq i32 %sj, 0
  br i1 %first, label %jump, label %back
jump:
  call void @local_jump()
  unreachable
back:
  %r = load i32, ptr @lvalue, align 4
  ret i32 %r
}

attributes #0 = { noinline noreturn nounwind }
attributes #1 = { noreturn nounwind }
attributes #2 = { noinline nounwind }
attributes #3 = { noreturn nounwind }
attributes #4 = { nounwind }
attributes #5 = { mustprogress nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #6 = { nounwind returns_twice }
attributes #7 = { noreturn }
attributes #8 = { nounwind }
attributes #9 = { mustprogress nocallback nofree nosync nounwind willreturn memory(none) }
attributes #10 = { mustprogress nocallback nofree nosync nounwind willreturn }
attributes #11 = { nounwind }
attributes #12 = { nounwind returns_twice }
