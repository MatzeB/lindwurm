; The program computes the loop's negative extent as 0 - %a * %n. The
; expansion of the same start writes the product %n * %a; it reuses the
; program's `mul %a, %n` and with it the `sub`, as LLVM does, instead of
; computing both again before the loop.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128"

declare void @use(ptr)

define void @back(ptr %end, ptr %sizes) {
entry:
  %a = load i64, ptr %sizes
  %np = getelementptr i8, ptr %sizes, i64 8
  %n = load i64, ptr %np
  %bytes = mul i64 %a, %n
  %start = sub i64 0, %bytes
  %base = getelementptr i8, ptr %end, i64 %start
  br label %trial
trial:
  %t = phi i64 [0, %entry], [%t.next, %next]
  br label %fill
fill:
  %i = phi i64 [0, %trial], [%i.next, %fill]
  %x0 = mul i64 %i, 2654435761
  %x1 = add i64 %x0, %t
  %byte = trunc i64 %x1 to i8
  %p = getelementptr i8, ptr %base, i64 %i
  store i8 %byte, ptr %p
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, %bytes
  br i1 %i.done, label %next, label %fill
next:
  call void @use(ptr %base)
  %t.next = add i64 %t, 1
  %t.done = icmp eq i64 %t.next, 256
  br i1 %t.done, label %exit, label %trial
exit:
  ret void
}
