; Ordinary stores to a local array at a constant offset outside it would be
; undefined; combining removes them, as LLVM's SROA treats them as dead.
; Vectorized loops leave such stores on paths that a program never takes,
; unrolled beyond the array they fill (403.gcc's find_reloads). Executed,
; the store in @lost_callee_saved would overwrite the pushed R15 and R14
; right above the array, and the unwind tables could not say where their
; caller's values are at the calls after it.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @use(ptr, i64)

define void @lost_callee_saved(i64 %x, i64 %n, i1 %c) uwtable {
entry:
  %a = alloca [6 x i8], align 16
  br i1 %c, label %beyond, label %loop

beyond:
  %p = getelementptr inbounds i8, ptr %a, i64 8
  store <2 x i64> zeroinitializer, ptr %p, align 8
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ 0, %beyond ], [ %next, %loop ]
  call void @use(ptr %a, i64 %x)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; The stores up to the array's last bytes stay; those overlapping its end or
; lying before its start go.
define void @bounds() {
  %a = alloca [20 x i8], align 16
  store <2 x i64> splat (i64 1), ptr %a, align 16
  %last = getelementptr inbounds i8, ptr %a, i64 16
  store i32 2, ptr %last, align 16
  %across = getelementptr inbounds i8, ptr %a, i64 8
  store <2 x i64> splat (i64 3), ptr %across, align 8
  %end = getelementptr inbounds i8, ptr %a, i64 20
  store i8 4, ptr %end, align 4
  %before = getelementptr i8, ptr %a, i64 -8
  store i64 5, ptr %before, align 8
  call void @use(ptr %a, i64 0)
  ret void
}
