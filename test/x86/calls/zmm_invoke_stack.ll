; An invoke with an argument in a ZMM register and others on the stack, in a
; function with a dynamic stack: RSP is saved before it and restored on both
; of its edges (x86/isel/_isel_dynamic_stack.py).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @__gxx_personality_v0(...)
declare i64 @callee(<8 x i64>, i64, i64, i64, i64, i64, i64, i64, i64)
declare void @use(ptr)

define i64 @zmm_and_stack(i64 %n, <8 x i64> %v) #0 personality ptr @__gxx_personality_v0 {
  %array = alloca i8, i64 %n, align 16
  call void @use(ptr %array)
  %r = invoke i64 @callee(<8 x i64> %v, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8) to label %normal unwind label %pad
normal:
  call void @use(ptr %array)
  ret i64 %r
pad:
  %e = landingpad { ptr, i32 } cleanup
  call void @use(ptr %array)
  resume { ptr, i32 } %e
}

attributes #0 = { "target-cpu"="skylake-avx512" "min-legal-vector-width"="512" }
