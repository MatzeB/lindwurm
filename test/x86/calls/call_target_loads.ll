; A call through a pointer loaded from memory: Zen 2 on calls through a
; register (`fold_call_target_loads` of x86/policy.py), where `call *mem`
; slows a loop that keeps a value in a stack slot across the call; other
; CPUs, a size-optimized function and a tail call keep the memory form.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; folly's function_ref benchmarks: the callee and the counter in memory.
define void @counted_calls_zen5(ptr %slot, ptr %counter) #0 {
entry:
  br label %loop

loop:
  %f = load ptr, ptr %slot, align 8
  call void %f(ptr %counter)
  %n = load i64, ptr %counter, align 8
  %m = add i64 %n, -1
  store i64 %m, ptr %counter, align 8
  %done = icmp eq i64 %m, 0
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

define void @counted_calls_zen2(ptr %slot, ptr %counter) #1 {
entry:
  br label %loop

loop:
  %f = load ptr, ptr %slot, align 8
  call void %f(ptr %counter)
  %n = load i64, ptr %counter, align 8
  %m = add i64 %n, -1
  store i64 %m, ptr %counter, align 8
  %done = icmp eq i64 %m, 0
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

define void @counted_calls_skylake(ptr %slot, ptr %counter) #2 {
entry:
  br label %loop

loop:
  %f = load ptr, ptr %slot, align 8
  call void %f(ptr %counter)
  %n = load i64, ptr %counter, align 8
  %m = add i64 %n, -1
  store i64 %m, ptr %counter, align 8
  %done = icmp eq i64 %m, 0
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

define i32 @call_zen5_size(ptr %slot, i32 %x) #3 {
  %f = load ptr, ptr %slot, align 8
  %r = call i32 %f(i32 %x)
  %s = add i32 %r, 1
  ret i32 %s
}

define i32 @tail_call_zen5(ptr %slot, i32 %x) #0 {
  %f = load ptr, ptr %slot, align 8
  %r = tail call i32 %f(i32 %x)
  ret i32 %r
}

define i32 @invoke_zen5(ptr %slot, i32 %x) #0 personality ptr @__gxx_personality_v0 {
  %f = load ptr, ptr %slot, align 8
  %r = invoke i32 %f(i32 %x)
          to label %done unwind label %pad

done:
  ret i32 %r

pad:
  %lp = landingpad { ptr, i32 }
          cleanup
  ret i32 0
}

declare i32 @__gxx_personality_v0(...)

attributes #0 = { nounwind "target-cpu"="znver5" }
attributes #1 = { nounwind "target-cpu"="znver2" }
attributes #2 = { nounwind "target-cpu"="skylake" }
attributes #3 = { nounwind optsize "target-cpu"="znver5" }
