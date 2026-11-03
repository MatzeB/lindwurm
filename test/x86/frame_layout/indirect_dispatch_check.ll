; Exact interpreter results, stack positions, observed accumulator order
; and canaries. The observation call must execute once for every dispatch.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
@dispatch_sp = external global ptr
@stack = global [6 x i64] [i64 12345, i64 9, i64 13, i64 0, i64 0, i64 54321]
@trace = internal global i64 0
@steps = internal global i64 0
@failures = internal global i32 0
@copy_out = global [2 x i64] zeroinitializer
@program0 = private constant [1 x i64] [i64 0]
@program1 = private constant [9 x i64] [i64 2, i64 1, i64 5, i64 2, i64 1, i64 7, i64 3, i64 3, i64 0]
@program2 = private constant [12 x i64] [i64 1, i64 -4, i64 2, i64 1, i64 9, i64 2, i64 3, i64 1, i64 -2, i64 3, i64 4, i64 0]
@program3 = private constant [2 x i64] [i64 3, i64 0]
@name0 = private constant [7 x i8] c"result\00"
@name1 = private constant [14 x i8] c"stack pointer\00"
@name2 = private constant [6 x i8] c"trace\00"
@name3 = private constant [15 x i8] c"dispatch count\00"
@name4 = private constant [11 x i8] c"low canary\00"
@name5 = private constant [12 x i8] c"high canary\00"

declare i64 @dispatch_values(ptr, ptr, i64)
declare i64 @inverse_permutation(i64, i64, i64)
declare void @overwritten_source(i64, ptr)
declare i32 @puts(ptr)

define void @observe(i64 %acc) noinline {
  %previous = load i64, ptr @trace
  %scaled = mul i64 %previous, 33
  %hash = xor i64 %scaled, %acc
  store i64 %hash, ptr @trace
  %steps = load i64, ptr @steps
  %next = add i64 %steps, 1
  store i64 %next, ptr @steps
  ret void
}

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed
failed:
  call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  store i64 0, ptr @trace
  store i64 0, ptr @steps
  store i64 9, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 1)
  store i64 13, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 2)
  %result0 = call i64 @dispatch_values(ptr @program0, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 1), i64 7)
  %result.ok0 = icmp eq i64 %result0, 7
  call void @check(i1 %result.ok0, ptr @name0)
  %sp0 = load ptr, ptr @dispatch_sp
  %sp.ok0 = icmp eq ptr %sp0, getelementptr ([6 x i64], ptr @stack, i64 0, i64 1)
  call void @check(i1 %sp.ok0, ptr @name1)
  %trace0 = load i64, ptr @trace
  %trace.ok0 = icmp eq i64 %trace0, 7
  call void @check(i1 %trace.ok0, ptr @name2)
  %steps0 = load i64, ptr @steps
  %steps.ok0 = icmp eq i64 %steps0, 1
  call void @check(i1 %steps.ok0, ptr @name3)
  store i64 0, ptr @trace
  store i64 0, ptr @steps
  store i64 9, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 1)
  store i64 13, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 2)
  %result1 = call i64 @dispatch_values(ptr @program1, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 1), i64 3)
  %result.ok1 = icmp eq i64 %result1, 4
  call void @check(i1 %result.ok1, ptr @name0)
  %sp1 = load ptr, ptr @dispatch_sp
  %sp.ok1 = icmp eq ptr %sp1, getelementptr ([6 x i64], ptr @stack, i64 0, i64 1)
  call void @check(i1 %sp.ok1, ptr @name1)
  %trace1 = load i64, ptr @trace
  %trace.ok1 = icmp eq i64 %trace1, 3766213708
  call void @check(i1 %trace.ok1, ptr @name2)
  %steps1 = load i64, ptr @steps
  %steps.ok1 = icmp eq i64 %steps1, 7
  call void @check(i1 %steps.ok1, ptr @name3)
  store i64 0, ptr @trace
  store i64 0, ptr @steps
  store i64 9, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 1)
  store i64 13, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 2)
  %result2 = call i64 @dispatch_values(ptr @program2, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 1), i64 11)
  %result.ok2 = icmp eq i64 %result2, 1
  call void @check(i1 %result.ok2, ptr @name0)
  %sp2 = load ptr, ptr @dispatch_sp
  %sp.ok2 = icmp eq ptr %sp2, getelementptr ([6 x i64], ptr @stack, i64 0, i64 1)
  call void @check(i1 %sp.ok2, ptr @name1)
  %trace2 = load i64, ptr @trace
  %trace.ok2 = icmp eq i64 %trace2, 15512428967245
  call void @check(i1 %trace.ok2, ptr @name2)
  %steps2 = load i64, ptr @steps
  %steps.ok2 = icmp eq i64 %steps2, 9
  call void @check(i1 %steps.ok2, ptr @name3)
  store i64 0, ptr @trace
  store i64 0, ptr @steps
  store i64 9, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 1)
  store i64 13, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 2)
  %result3 = call i64 @dispatch_values(ptr @program3, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 3), i64 7)
  %result.ok3 = icmp eq i64 %result3, 10
  call void @check(i1 %result.ok3, ptr @name0)
  %sp3 = load ptr, ptr @dispatch_sp
  %sp.ok3 = icmp eq ptr %sp3, getelementptr ([6 x i64], ptr @stack, i64 0, i64 2)
  call void @check(i1 %sp.ok3, ptr @name1)
  %trace3 = load i64, ptr @trace
  %trace.ok3 = icmp eq i64 %trace3, 237
  call void @check(i1 %trace.ok3, ptr @name2)
  %steps3 = load i64, ptr @steps
  %steps.ok3 = icmp eq i64 %steps3, 2
  call void @check(i1 %steps.ok3, ptr @name3)
  %copies0 = call i64 @inverse_permutation(i64 7, i64 11, i64 19)
  %copies.ok0 = icmp eq i64 %copies0, 37
  call void @check(i1 %copies.ok0, ptr @name0)
  %copies1 = call i64 @inverse_permutation(i64 -1, i64 0, i64 1)
  %copies.ok1 = icmp eq i64 %copies1, 0
  call void @check(i1 %copies.ok1, ptr @name0)
  %copies2 = call i64 @inverse_permutation(i64 9223372036854775807, i64 1, i64 0)
  %copies.ok2 = icmp eq i64 %copies2, -9223372036854775808
  call void @check(i1 %copies.ok2, ptr @name0)
  call void @overwritten_source(i64 1234567890123, ptr @copy_out)
  %changed = load i64, ptr @copy_out
  %changed.ok = icmp eq i64 %changed, 9
  call void @check(i1 %changed.ok, ptr @name0)
  %restored = load i64, ptr getelementptr ([2 x i64], ptr @copy_out, i64 0, i64 1)
  %restored.ok = icmp eq i64 %restored, 1234567890123
  call void @check(i1 %restored.ok, ptr @name0)
  %low = load i64, ptr @stack
  %low.ok = icmp eq i64 %low, 12345
  call void @check(i1 %low.ok, ptr @name4)
  %high = load i64, ptr getelementptr ([6 x i64], ptr @stack, i64 0, i64 5)
  %high.ok = icmp eq i64 %high, 54321
  call void @check(i1 %high.ok, ptr @name5)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
