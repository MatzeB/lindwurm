; Exact argument checks and observed callee frame depth. Passing an argument
; skips tail-depth checks for reproducing the pre-fix ordinary calls.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@seen_stack = internal global i64 0
@sink.tail = global i64 0
@table = global [2 x ptr] [ptr @body4, ptr @body4]
@object = global ptr @table
@slot = global ptr @body4
@slot6 = global ptr @body_varargs
declare i32 @puts(ptr)

declare i64 @indirect_reg(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_implicit(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_virtual(ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_saved_target(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_saved_address(ptr %slot, ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_after_call(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_musttail(ptr %fn, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_notail(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_disabled(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_stack_arguments(ptr %fn, i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g)

declare i64 @indirect_stack_target(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, ptr %fn)

declare i64 @indirect_variadic(ptr %slot, i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f)

declare i64 @indirect_join(i1 %choose, ptr %left, ptr %right, ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_store_barrier(ptr %slot, ptr %replacement, ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_volatile(ptr %slot, ptr %this, i64 %a, i64 %b, i64 %c)

declare i64 @indirect_alloca(ptr %fn, i64 %a, i64 %b, i64 %c)

define void @tail_touch() {
  %old = load volatile i64, ptr @sink.tail
  %next = add i64 %old, 1
  store volatile i64 %next, ptr @sink.tail
  ret void
}
define i64 @body4(ptr %this, i64 %a, i64 %b, i64 %c) noinline {
  %local = alloca i8
  %addr = ptrtoint ptr %local to i64
  store volatile i64 %addr, ptr @seen_stack
  %b3 = mul i64 %b, 3
  %c5 = mul i64 %c, 5
  %sum = add i64 %a, %b3
  %result = add i64 %sum, %c5
  ret i64 %result
}
define i64 @body_other(ptr %this, i64 %a, i64 %b, i64 %c) noinline {
  %b3 = mul i64 %b, 3
  %c5 = mul i64 %c, 5
  %sum = add i64 %a, %b3
  %r = add i64 %sum, %c5
  %result = xor i64 %r, 1024
  ret i64 %result
}

define i64 @body6(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5) noinline {
entry:
  %m1 = mul i64 %a1, 3
  %s1 = add i64 %a0, %m1
  %m2 = mul i64 %a2, 5
  %s2 = add i64 %s1, %m2
  %m3 = mul i64 %a3, 7
  %s3 = add i64 %s2, %m3
  %m4 = mul i64 %a4, 9
  %s4 = add i64 %s3, %m4
  %m5 = mul i64 %a5, 11
  %s5 = add i64 %s4, %m5
  ret i64 %s5
}

define i64 @body_varargs(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, ...) noinline {
entry:
  %m1 = mul i64 %a1, 3
  %s1 = add i64 %a0, %m1
  %m2 = mul i64 %a2, 5
  %s2 = add i64 %s1, %m2
  %m3 = mul i64 %a3, 7
  %s3 = add i64 %s2, %m3
  %m4 = mul i64 %a4, 9
  %s4 = add i64 %s3, %m4
  %m5 = mul i64 %a5, 11
  %s5 = add i64 %s4, %m5
  ret i64 %s5
}

define i64 @body7(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6) noinline {
entry:
  %m1 = mul i64 %a1, 3
  %s1 = add i64 %a0, %m1
  %m2 = mul i64 %a2, 5
  %s2 = add i64 %s1, %m2
  %m3 = mul i64 %a3, 7
  %s3 = add i64 %s2, %m3
  %m4 = mul i64 %a4, 9
  %s4 = add i64 %s3, %m4
  %m5 = mul i64 %a5, 11
  %s5 = add i64 %s4, %m5
  %m6 = mul i64 %a6, 13
  %s6 = add i64 %s5, %m6
  ret i64 %s6
}

define internal void @check(ptr %name, i1 %ok) {
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

@n.reg = private constant [4 x i8] c"reg\00"
@n.reg_depth = private constant [10 x i8] c"reg_depth\00"
@n.implicit = private constant [9 x i8] c"implicit\00"
@n.implicit_depth = private constant [15 x i8] c"implicit_depth\00"
@n.saved_target = private constant [13 x i8] c"saved_target\00"
@n.saved_target_depth = private constant [19 x i8] c"saved_target_depth\00"
@n.after_call = private constant [11 x i8] c"after_call\00"
@n.after_call_depth = private constant [17 x i8] c"after_call_depth\00"
@n.notail = private constant [7 x i8] c"notail\00"
@n.notail_depth = private constant [13 x i8] c"notail_depth\00"
@n.disabled = private constant [9 x i8] c"disabled\00"
@n.disabled_depth = private constant [15 x i8] c"disabled_depth\00"
@n.virtual = private constant [8 x i8] c"virtual\00"
@n.virtual_depth = private constant [14 x i8] c"virtual_depth\00"
@n.saved_address = private constant [14 x i8] c"saved_address\00"
@n.saved_address_depth = private constant [20 x i8] c"saved_address_depth\00"
@n.volatile = private constant [9 x i8] c"volatile\00"
@n.volatile_depth = private constant [15 x i8] c"volatile_depth\00"
@n.musttail = private constant [9 x i8] c"musttail\00"
@n.musttail_depth = private constant [15 x i8] c"musttail_depth\00"
@n.alloca = private constant [7 x i8] c"alloca\00"
@n.alloca_depth = private constant [13 x i8] c"alloca_depth\00"
@n.join_false = private constant [11 x i8] c"join_false\00"
@n.join_false_depth = private constant [17 x i8] c"join_false_depth\00"
@n.join_true = private constant [10 x i8] c"join_true\00"
@n.join_true_depth = private constant [16 x i8] c"join_true_depth\00"
@n.store_barrier = private constant [14 x i8] c"store_barrier\00"
@n.store_barrier_depth = private constant [20 x i8] c"store_barrier_depth\00"
@n.stack_arguments = private constant [16 x i8] c"stack_arguments\00"
@n.stack_target = private constant [13 x i8] c"stack_target\00"
@n.variadic = private constant [9 x i8] c"variadic\00"
define i32 @main(i32 %argc, ptr %argv) {
entry:
  %skip_depth = icmp sgt i32 %argc, 1
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = mul i64 %i, 123456789123
  %b = xor i64 %a, -123
  %c = sub i64 7, %a
  %expected = call i64 @body4(ptr @object, i64 %a, i64 %b, i64 %c)
  %depth = load volatile i64, ptr @seen_stack

  store ptr @body4, ptr @slot
  %r.reg = call i64 @indirect_reg(ptr @body4, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.reg = icmp eq i64 %r.reg, %expected
  call void @check(ptr @n.reg, i1 %eq.reg)
  %d.reg = load volatile i64, ptr @seen_stack
  %deq.reg = icmp eq i64 %d.reg, %depth
  %dok.reg = or i1 %skip_depth, %deq.reg
  call void @check(ptr @n.reg_depth, i1 %dok.reg)
  store ptr @body4, ptr @slot
  %r.implicit = call i64 @indirect_implicit(ptr @body4, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.implicit = icmp eq i64 %r.implicit, %expected
  call void @check(ptr @n.implicit, i1 %eq.implicit)
  %d.implicit = load volatile i64, ptr @seen_stack
  %deq.implicit = icmp eq i64 %d.implicit, %depth
  %dok.implicit = or i1 %skip_depth, %deq.implicit
  call void @check(ptr @n.implicit_depth, i1 %dok.implicit)
  store ptr @body4, ptr @slot
  %r.saved_target = call i64 @indirect_saved_target(ptr @body4, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.saved_target = icmp eq i64 %r.saved_target, %expected
  call void @check(ptr @n.saved_target, i1 %eq.saved_target)
  %d.saved_target = load volatile i64, ptr @seen_stack
  %deq.saved_target = icmp eq i64 %d.saved_target, %depth
  %dok.saved_target = or i1 %skip_depth, %deq.saved_target
  call void @check(ptr @n.saved_target_depth, i1 %dok.saved_target)
  store ptr @body4, ptr @slot
  %r.after_call = call i64 @indirect_after_call(ptr @body4, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.after_call = icmp eq i64 %r.after_call, %expected
  call void @check(ptr @n.after_call, i1 %eq.after_call)
  %d.after_call = load volatile i64, ptr @seen_stack
  %deq.after_call = icmp eq i64 %d.after_call, %depth
  %dok.after_call = or i1 %skip_depth, %deq.after_call
  call void @check(ptr @n.after_call_depth, i1 %dok.after_call)
  store ptr @body4, ptr @slot
  %r.notail = call i64 @indirect_notail(ptr @body4, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.notail = icmp eq i64 %r.notail, %expected
  call void @check(ptr @n.notail, i1 %eq.notail)
  %d.notail = load volatile i64, ptr @seen_stack
  %deq.notail = icmp ult i64 %d.notail, %depth
  %dok.notail = or i1 %skip_depth, %deq.notail
  call void @check(ptr @n.notail_depth, i1 %dok.notail)
  store ptr @body4, ptr @slot
  %r.disabled = call i64 @indirect_disabled(ptr @body4, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.disabled = icmp eq i64 %r.disabled, %expected
  call void @check(ptr @n.disabled, i1 %eq.disabled)
  %d.disabled = load volatile i64, ptr @seen_stack
  %deq.disabled = icmp ult i64 %d.disabled, %depth
  %dok.disabled = or i1 %skip_depth, %deq.disabled
  call void @check(ptr @n.disabled_depth, i1 %dok.disabled)
  store ptr @body4, ptr @slot
  %r.virtual = call i64 @indirect_virtual(ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.virtual = icmp eq i64 %r.virtual, %expected
  call void @check(ptr @n.virtual, i1 %eq.virtual)
  %d.virtual = load volatile i64, ptr @seen_stack
  %deq.virtual = icmp eq i64 %d.virtual, %depth
  %dok.virtual = or i1 %skip_depth, %deq.virtual
  call void @check(ptr @n.virtual_depth, i1 %dok.virtual)
  store ptr @body4, ptr @slot
  %r.saved_address = call i64 @indirect_saved_address(ptr @slot, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.saved_address = icmp eq i64 %r.saved_address, %expected
  call void @check(ptr @n.saved_address, i1 %eq.saved_address)
  %d.saved_address = load volatile i64, ptr @seen_stack
  %deq.saved_address = icmp eq i64 %d.saved_address, %depth
  %dok.saved_address = or i1 %skip_depth, %deq.saved_address
  call void @check(ptr @n.saved_address_depth, i1 %dok.saved_address)
  store ptr @body4, ptr @slot
  %r.volatile = call i64 @indirect_volatile(ptr @slot, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.volatile = icmp eq i64 %r.volatile, %expected
  call void @check(ptr @n.volatile, i1 %eq.volatile)
  %d.volatile = load volatile i64, ptr @seen_stack
  %deq.volatile = icmp eq i64 %d.volatile, %depth
  %dok.volatile = or i1 %skip_depth, %deq.volatile
  call void @check(ptr @n.volatile_depth, i1 %dok.volatile)
  store ptr @body4, ptr @slot
  %r.musttail = call i64 @indirect_musttail(ptr @body4, i64 %a, i64 %b, i64 %c)
  %eq.musttail = icmp eq i64 %r.musttail, %expected
  call void @check(ptr @n.musttail, i1 %eq.musttail)
  %d.musttail = load volatile i64, ptr @seen_stack
  %deq.musttail = icmp eq i64 %d.musttail, %depth
  %dok.musttail = or i1 %skip_depth, %deq.musttail
  call void @check(ptr @n.musttail_depth, i1 %dok.musttail)
  store ptr @body4, ptr @slot
  %r.alloca = call i64 @indirect_alloca(ptr @body4, i64 %a, i64 %b, i64 %c)
  %eq.alloca = icmp eq i64 %r.alloca, %expected
  call void @check(ptr @n.alloca, i1 %eq.alloca)
  %d.alloca = load volatile i64, ptr @seen_stack
  %deq.alloca = icmp ult i64 %d.alloca, %depth
  %dok.alloca = or i1 %skip_depth, %deq.alloca
  call void @check(ptr @n.alloca_depth, i1 %dok.alloca)
  store ptr @body4, ptr @slot
  %r.join_false = call i64 @indirect_join(i1 false, ptr @body4, ptr @body4, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.join_false = icmp eq i64 %r.join_false, %expected
  call void @check(ptr @n.join_false, i1 %eq.join_false)
  %d.join_false = load volatile i64, ptr @seen_stack
  %deq.join_false = icmp eq i64 %d.join_false, %depth
  %dok.join_false = or i1 %skip_depth, %deq.join_false
  call void @check(ptr @n.join_false_depth, i1 %dok.join_false)
  store ptr @body4, ptr @slot
  %r.join_true = call i64 @indirect_join(i1 true, ptr @body4, ptr @body4, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.join_true = icmp eq i64 %r.join_true, %expected
  call void @check(ptr @n.join_true, i1 %eq.join_true)
  %d.join_true = load volatile i64, ptr @seen_stack
  %deq.join_true = icmp eq i64 %d.join_true, %depth
  %dok.join_true = or i1 %skip_depth, %deq.join_true
  call void @check(ptr @n.join_true_depth, i1 %dok.join_true)
  store ptr @body4, ptr @slot
  %r.store_barrier = call i64 @indirect_store_barrier(ptr @slot, ptr @body_other, ptr @object, i64 %a, i64 %b, i64 %c)
  %eq.store_barrier = icmp eq i64 %r.store_barrier, %expected
  call void @check(ptr @n.store_barrier, i1 %eq.store_barrier)
  %d.store_barrier = load volatile i64, ptr @seen_stack
  %deq.store_barrier = icmp eq i64 %d.store_barrier, %depth
  %dok.store_barrier = or i1 %skip_depth, %deq.store_barrier
  call void @check(ptr @n.store_barrier_depth, i1 %dok.store_barrier)
  %expected7 = call i64 @body7(i64 %c, i64 %b, i64 %a, i64 4, i64 %c, i64 %b, i64 %a)
  %r7 = call i64 @indirect_stack_arguments(ptr @body7, i64 %a, i64 %b, i64 %c, i64 4, i64 %a, i64 %b, i64 %c)
  %ok7 = icmp eq i64 %r7, %expected7
  call void @check(ptr @n.stack_arguments, i1 %ok7)
  %expected6 = call i64 @body6(i64 %a, i64 %b, i64 %c, i64 4, i64 5, i64 6)
  %r6 = call i64 @indirect_stack_target(i64 6, i64 5, i64 4, i64 %c, i64 %b, i64 %a, ptr @body6)
  %ok6 = icmp eq i64 %r6, %expected6
  call void @check(ptr @n.stack_target, i1 %ok6)
  %rv = call i64 @indirect_variadic(ptr @slot6, i64 %a, i64 %b, i64 %c, i64 4, i64 5, i64 6)
  %okv = icmp eq i64 %rv, %expected6
  call void @check(ptr @n.variadic, i1 %okv)
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, 128
  br i1 %again, label %loop, label %end
end:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
