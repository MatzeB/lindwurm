; Values that arrive in caller-saved registers and are read after several
; calls (TODO.md, call preservation): under the call-exchange experiment the
; allocator gives them callee-saved registers whose entry values wait only
; for the return, saved once, instead of storing them before the first call
; and reloading them after each.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @step(ptr, ptr)
declare i32 @check(ptr)

; Three pointers, each read after each of four calls in one block.
define i64 @sums(ptr %this, ptr %board, ptr %sums) {
  call void @step(ptr %this, ptr %board)
  %a = load i64, ptr %sums
  call void @step(ptr %board, ptr %this)
  %b = load i64, ptr %sums
  call void @step(ptr %this, ptr %sums)
  %c = load i64, ptr %board
  call void @step(ptr %sums, ptr %board)
  %d = load i64, ptr %this
  %ab = add i64 %a, %b
  %cd = add i64 %c, %d
  %r = add i64 %ab, %cd
  ret i64 %r
}

; A pointer read after a call on a slow path and after calls behind the
; join that follows: the exchange has to last through the join.
define i64 @grow(ptr %mem, i32 %flags) {
entry:
  %null = icmp eq ptr %mem, null
  br i1 %null, label %none, label %start
start:
  %bit = and i32 %flags, 1
  %slow = icmp ne i32 %bit, 0
  br i1 %slow, label %grow1, label %join
grow1:
  %g = call i32 @check(ptr %mem)
  %failed = icmp eq i32 %g, 0
  br i1 %failed, label %none, label %join
join:
  %e = call i32 @check(ptr %mem)
  %field = getelementptr i8, ptr %mem, i64 8
  %x = load i64, ptr %field
  %f = call i32 @check(ptr %mem)
  %y = load i64, ptr %mem
  %xy = add i64 %x, %y
  ret i64 %xy
none:
  ret i64 0
}
