; Reduced from CPython's import_star (Python/intrinsics.c). Proving the
; sign extension of the counter non-negative reads the latch's comparison,
; whose operand the call computes from that extension: strength reduction's
; descriptions need themselves without end, and the cycle ends as unknown.
target triple = "x86_64-unknown-linux-gnu"
declare ptr @lookup(ptr, i64)
define ptr @recurrence_cycle(ptr %context) {
entry:
  br label %loop
loop:
  %index = phi i32 [ 0, %entry ], [ %next, %loop ]
  %next = add i32 %index, 1
  %wide = sext i32 %index to i64
  %item = call ptr @lookup(ptr %context, i64 %wide)
  %done = icmp eq ptr %item, null
  br i1 %done, label %exit, label %loop
exit:
  ret ptr null
}
