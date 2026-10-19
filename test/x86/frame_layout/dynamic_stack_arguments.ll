; With a dynamic stack, the arrays start at RSP, where the outgoing argument
; area would be: a call with stack arguments allocates its own area below
; them, stores the arguments relative to the new RSP and releases the area
; after it returns (doc/x86_isel.md, "Stack").
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i64 @many(i64, i64, i64, i64, i64, i64, i64, ptr, double)
declare ptr @llvm.stacksave.p0()
declare void @llvm.stackrestore.p0(ptr)

; The array is written before and read after the call.
define i64 @vla_args(i64 %n) {
  %a = alloca i64, i64 %n, align 8
  store i64 100, ptr %a
  %r = call i64 @many(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, ptr %a, double 5.0e-1)
  %x = load i64, ptr %a
  %s = add i64 %r, %x
  ret i64 %s
}

; A call before the first array, and one per iteration on that iteration's
; array, which the restore releases after the call.
define i64 @loop_args(i64 %n) {
entry:
  %fixed = alloca i64, align 8
  store i64 1, ptr %fixed
  %first = call i64 @many(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, ptr %fixed, double 5.0e-1)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i64 [ %first, %entry ], [ %total, %loop ]
  %sp = call ptr @llvm.stacksave.p0()
  %size = add i64 %i, 1
  %a = alloca i64, i64 %size, align 8
  store i64 %i, ptr %a
  %r = call i64 @many(i64 %i, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, ptr %a, double 5.0e-1)
  %x = load i64, ptr %a
  call void @llvm.stackrestore.p0(ptr %sp)
  %rx = add i64 %r, %x
  %total = add i64 %sum, %rx
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret i64 %total
}
