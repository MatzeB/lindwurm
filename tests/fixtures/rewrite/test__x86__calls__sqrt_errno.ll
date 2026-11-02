; Calls of the C library's sqrt and sqrtf, which set errno for a negative
; argument. partially_inline_libcalls turns each into sqrtsd/sqrtss and keeps
; the call for the arguments that are negative or NaN, out of line;
; sqrt_errno_check.ll runs them.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define double @sqrt_double(double %x) {
  %r = call double @sqrt(double %x) #1
  ret double %r
}

define float @sqrt_float(float %x) {
  %r = tail call float @sqrtf(float %x) #1
  ret float %r
}

; %a and %b stay in registers on the fast path; only the library call
; spills them.
define double @sqrt_live(double %x, double %a, double %b) {
  %s = call double @sqrt(double %x) #1
  %m = fmul double %s, %a
  %r = fadd double %m, %b
  ret double %r
}

; Two calls in a loop, one feeding the other's argument, and a result that
; leaves the block through a block argument.
define double @sqrt_loop(ptr %p, i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi double [ 0.0, %entry ], [ %add, %loop ]
  %address = getelementptr inbounds double, ptr %p, i64 %i
  %v = load double, ptr %address, align 8
  %s = call double @sqrt(double %v) #1
  %t = call double @sqrt(double %s) #1
  %add = fadd double %sum, %t
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret double %add
}

declare double @sqrt(double) #0
declare float @sqrtf(float) #0

attributes #0 = { mustprogress nocallback nofree nosync nounwind willreturn memory(errnomem: write) }
attributes #1 = { nounwind }
