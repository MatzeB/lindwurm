; Tail calls that must not grow the stack: a preserve_none interpreter
; whose handlers jump to each other through a table, and recursions that
; pass stack arguments, byval memory and variadic arguments on. Millions of
; steps overflow the stack unless every musttail call is a jump.
; tail_dispatch_check.ll runs them.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

%big = type { i64, i64, i64, i64 }
%va_list = type { i32, i32, ptr, ptr }

; Defined by the checker, in C's convention: a value through a call.
declare i64 @mix(i64)
declare void @llvm.va_start.p0(ptr)
declare void @llvm.va_end.p0(ptr)

; Instructions are two words: an opcode, an operand. 0 adds the operand to
; the accumulator, 1 counts down and jumps to instruction `operand` while
; the count is not zero, 2 returns the accumulator, 3 mixes it in C.
@handlers = internal constant [4 x ptr] [ptr @op_add, ptr @op_loop, ptr @op_halt, ptr @op_mix]

define internal preserve_nonecc i64 @dispatch(ptr %program, ptr %pc, i64 %acc, i64 %count) {
  %op = load i64, ptr %pc
  %slot = getelementptr [4 x ptr], ptr @handlers, i64 0, i64 %op
  %handler = load ptr, ptr %slot
  %r = musttail call preserve_nonecc i64 %handler(ptr %program, ptr %pc, i64 %acc, i64 %count)
  ret i64 %r
}

define internal preserve_nonecc i64 @op_add(ptr %program, ptr %pc, i64 %acc, i64 %count) {
  %operand.slot = getelementptr i64, ptr %pc, i64 1
  %operand = load i64, ptr %operand.slot
  %sum = add i64 %acc, %operand
  %next = getelementptr i64, ptr %pc, i64 2
  %r = musttail call preserve_nonecc i64 @dispatch(ptr %program, ptr %next, i64 %sum, i64 %count)
  ret i64 %r
}

define internal preserve_nonecc i64 @op_loop(ptr %program, ptr %pc, i64 %acc, i64 %count) {
  %left = sub i64 %count, 1
  %done = icmp eq i64 %left, 0
  br i1 %done, label %fall, label %jump
fall:
  %next = getelementptr i64, ptr %pc, i64 2
  %r1 = musttail call preserve_nonecc i64 @dispatch(ptr %program, ptr %next, i64 %acc, i64 %left)
  ret i64 %r1
jump:
  %operand.slot = getelementptr i64, ptr %pc, i64 1
  %target = load i64, ptr %operand.slot
  %offset = mul i64 %target, 2
  %destination = getelementptr i64, ptr %program, i64 %offset
  %r2 = musttail call preserve_nonecc i64 @dispatch(ptr %program, ptr %destination, i64 %acc, i64 %left)
  ret i64 %r2
}

define internal preserve_nonecc i64 @op_halt(ptr %program, ptr %pc, i64 %acc, i64 %count) {
  ret i64 %acc
}

; The C call clobbers what C's callees may change; the handler's own
; arguments in R12 to R15 survive it untouched.
define internal preserve_nonecc i64 @op_mix(ptr %program, ptr %pc, i64 %acc, i64 %count) {
  %mixed = call i64 @mix(i64 %acc)
  %next = getelementptr i64, ptr %pc, i64 2
  %r = musttail call preserve_nonecc i64 @dispatch(ptr %program, ptr %next, i64 %mixed, i64 %count)
  ret i64 %r
}

; Runs `program` with the accumulator `acc`, counting `count` rounds.
define i64 @interpret(ptr %program, i64 %acc, i64 %count) {
  %r = call preserve_nonecc i64 @dispatch(ptr %program, ptr %program, i64 %acc, i64 %count)
  ret i64 %r
}

; Fourteen arguments, two on the stack, rotate one place a step:
; a1 <- a2, ..., a11 <- s0, s0 <- s1, s1 <- a1 + s0.
define preserve_nonecc i64 @rotate(i64 %n, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i64 %a11, i64 %s0, i64 %s1) {
  %done = icmp eq i64 %n, 0
  br i1 %done, label %result, label %step
result:
  %x = mul i64 %s0, 1000003
  %y = xor i64 %x, %s1
  %z = add i64 %y, %a1
  %w = mul i64 %a11, 7
  %r0 = add i64 %z, %w
  ret i64 %r0
step:
  %m = sub i64 %n, 1
  %new = add i64 %a1, %s0
  %r = musttail call preserve_nonecc i64 @rotate(i64 %m, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i64 %a11, i64 %s0, i64 %s1, i64 %new)
  ret i64 %r
}

; C's convention, two of the eight on the stack:
; a1 <- a2, ..., a4 <- a5, a5 <- s6, s6 <- s7, s7 <- a1 + s7.
define i64 @rotate_c(i64 %n, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %s6, i64 %s7) {
  %done = icmp eq i64 %n, 0
  br i1 %done, label %result, label %step
result:
  %x = mul i64 %s6, 31
  %y = add i64 %x, %s7
  %r0 = add i64 %y, %a1
  ret i64 %r0
step:
  %m = sub i64 %n, 1
  %new = add i64 %a1, %s7
  %r = musttail call i64 @rotate_c(i64 %m, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %s6, i64 %s7, i64 %new)
  ret i64 %r
}

; rotate_c with a slow step every 1024, which calls C: the frame is set up
; on that path alone, and the stack arguments are stored at another
; distance from RSP than on the fast one.
define i64 @rotate_mixed(i64 %n, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %s6, i64 %s7) {
  %done = icmp eq i64 %n, 0
  br i1 %done, label %result, label %step
result:
  %x = mul i64 %s6, 31
  %y = add i64 %x, %s7
  %r0 = add i64 %y, %a1
  ret i64 %r0
step:
  %m = sub i64 %n, 1
  %low = and i64 %n, 1023
  %slow = icmp eq i64 %low, 0
  br i1 %slow, label %mixed, label %fast
mixed:
  %mix = call i64 @mix(i64 %s7)
  %new1 = add i64 %a1, %mix
  %r1 = musttail call i64 @rotate_mixed(i64 %m, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %s6, i64 %s7, i64 %new1)
  ret i64 %r1
fast:
  %new2 = add i64 %a1, %s7
  %r2 = musttail call i64 @rotate_mixed(i64 %m, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %s6, i64 %s7, i64 %new2)
  ret i64 %r2
}

; A byval argument rebuilt in an alloca each step:
; (p0, p1, p2, p3) <- (p1, p2, p3, p0 + 1).
define i64 @rebuild(ptr byval(%big) %p, i64 %n) {
  %a = alloca %big
  %f1 = getelementptr i64, ptr %p, i64 1
  %f2 = getelementptr i64, ptr %p, i64 2
  %f3 = getelementptr i64, ptr %p, i64 3
  %p0 = load i64, ptr %p
  %p1 = load i64, ptr %f1
  %p2 = load i64, ptr %f2
  %p3 = load i64, ptr %f3
  %done = icmp eq i64 %n, 0
  br i1 %done, label %result, label %step
result:
  %x1 = mul i64 %p1, 2
  %x2 = mul i64 %p2, 3
  %x3 = mul i64 %p3, 4
  %s1 = add i64 %p0, %x1
  %s2 = add i64 %s1, %x2
  %s3 = add i64 %s2, %x3
  ret i64 %s3
step:
  %g1 = getelementptr i64, ptr %a, i64 1
  %g2 = getelementptr i64, ptr %a, i64 2
  %g3 = getelementptr i64, ptr %a, i64 3
  %q3 = add i64 %p0, 1
  store i64 %p1, ptr %a
  store i64 %p2, ptr %g1
  store i64 %p3, ptr %g2
  store i64 %q3, ptr %g3
  %m = sub i64 %n, 1
  %r = musttail call i64 @rebuild(ptr byval(%big) %a, i64 %m)
  ret i64 %r
}

; Two byval arguments trade places each step; the count adds up.
define i64 @swap(ptr byval(%big) %p, ptr byval(%big) %q, i64 %n, i64 %acc) {
  %done = icmp eq i64 %n, 0
  br i1 %done, label %result, label %step
result:
  %p0 = load i64, ptr %p
  %q0 = load i64, ptr %q
  %x = mul i64 %p0, 10
  %y = add i64 %x, %q0
  %r0 = add i64 %y, %acc
  ret i64 %r0
step:
  %m = sub i64 %n, 1
  %f3 = getelementptr i64, ptr %q, i64 3
  %v = load i64, ptr %f3
  %next = add i64 %acc, %v
  %r = musttail call i64 @swap(ptr byval(%big) %q, ptr byval(%big) %p, i64 %m, i64 %next)
  ret i64 %r
}

; The sum of `ints` i64 and `fps` double variadic arguments, the doubles'
; sum converted.
define i64 @variadic_sum(i32 %ints, i32 %fps, ...) {
entry:
  %list = alloca %va_list
  call void @llvm.va_start.p0(ptr %list)
  br label %int.loop
int.loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %int.body ]
  %isum = phi i64 [ 0, %entry ], [ %isum.next, %int.body ]
  %int.more = icmp slt i32 %i, %ints
  br i1 %int.more, label %int.body, label %fp.loop
int.body:
  %value = va_arg ptr %list, i64
  %isum.next = add i64 %isum, %value
  %i.next = add i32 %i, 1
  br label %int.loop
fp.loop:
  %j = phi i32 [ 0, %int.loop ], [ %j.next, %fp.body ]
  %fsum = phi double [ 0.0, %int.loop ], [ %fsum.next, %fp.body ]
  %fp.more = icmp slt i32 %j, %fps
  br i1 %fp.more, label %fp.body, label %done
fp.body:
  %fvalue = va_arg ptr %list, double
  %fsum.next = fadd double %fsum, %fvalue
  %j.next = add i32 %j, 1
  br label %fp.loop
done:
  call void @llvm.va_end.p0(ptr %list)
  %fint = fptosi double %fsum to i64
  %r = add i64 %isum, %fint
  ret i64 %r
}

; Forwards everything as it came.
define i64 @variadic_thunk(i32 %ints, i32 %fps, ...) {
  %r = musttail call i64 (i32, i32, ...) @variadic_sum(i32 %ints, i32 %fps, ...)
  ret i64 %r
}

; ... after a call that may change every argument register.
define i64 @variadic_thunk_after_call(i32 %ints, i32 %fps, ...) {
  %x = call i64 @mix(i64 1)
  %r = musttail call i64 (i32, i32, ...) @variadic_sum(i32 %ints, i32 %fps, ...)
  ret i64 %r
}
