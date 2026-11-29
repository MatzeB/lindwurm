; A pointer that steps down from an end whose offset is a cast chain, as
; CPython's PyUnicode_FindChar finds the last match. The expander makes one
; phi for the recurrence and the compare reuses it: its own phi's
; description folds the expansion's zext(zext(trunc x)) into one extension,
; which the requested recurrence keeps, so the phi is found by the
; recurrence it was made for, not by its description; otherwise a second
; phi with the same start and step, and a second copy of the start, stay.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128"

define i64 @find_last(ptr %base, i32 %flags, i64 %width, i64 %length, i8 %c) {
entry:
  %shifted = lshr i32 %flags, 2
  %kind = and i32 %shifted, 7
  %kind64 = zext nneg i32 %kind to i64
  %skip = mul i64 %width, %kind64
  %first = getelementptr i8, ptr %base, i64 %skip
  %end = getelementptr i8, ptr %first, i64 %length
  %nonempty = icmp ugt ptr %end, %first
  br i1 %nonempty, label %loop, label %exit
loop:
  %p = phi ptr [%next, %latch], [%end, %entry]
  %next = getelementptr i8, ptr %p, i64 -1
  %byte = load i8, ptr %next
  %match = icmp eq i8 %byte, %c
  br i1 %match, label %found, label %latch
latch:
  %more = icmp ugt ptr %next, %first
  br i1 %more, label %loop, label %exit
found:
  %at = ptrtoint ptr %next to i64
  %from = ptrtoint ptr %first to i64
  %index = sub i64 %at, %from
  ret i64 %index
exit:
  ret i64 -1
}
