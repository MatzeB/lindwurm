; Loop bounds that only the exit test reads. Strength reduction folds the
; bound into the start of a counter that runs down to zero, so the compare
; no longer reads it, and LLVM's LSR deletes what then has no uses, as
; `RecursivelyDeleteTriviallyDeadInstructions` does with the operands of
; the values it replaced: the `and` of @rounded, and in @larger the
; `mul`, the `select` and its compare.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Stores 7 to the first field of every fourth 12-byte record, up to %n
; rounded down to four records.
define void @rounded(ptr %records, i64 %n) {
entry:
  %bound = and i64 %n, -4
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %offset = mul i64 %i, 12
  %field = getelementptr i8, ptr %records, i64 %offset
  store i32 7, ptr %field, align 4
  %i.next = add nuw i64 %i, 4
  %done = icmp eq i64 %i.next, %bound
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; The same, by threes up to three times the larger of %a and %b.
define void @larger(ptr %records, i64 %a, i64 %b) {
entry:
  %a.larger = icmp ugt i64 %a, %b
  %max = select i1 %a.larger, i64 %a, i64 %b
  %bound = mul i64 %max, 3
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %offset = mul i64 %i, 12
  %field = getelementptr i8, ptr %records, i64 %offset
  store i32 7, ptr %field, align 4
  %i.next = add nuw i64 %i, 3
  %done = icmp eq i64 %i.next, %bound
  br i1 %done, label %exit, label %loop

exit:
  ret void
}
