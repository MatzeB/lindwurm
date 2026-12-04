; A character class in a scanning loop, as clang writes folly's
; find_first_not_of(" \r\n\t"): the cases are the loop's continue edge,
; so the comparisons would be the hot side. One range check and one `bt`
; of the value itself (all cases are below 64) decide it, as in llc, where
; a chain of compares mispredicts on every mixed input.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i64 @first_not_space(i64 %n, ptr %p) {
entry:
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %exit, label %loop

loop:
  %i = phi i64 [ %next, %latch ], [ 0, %entry ]
  %at = getelementptr inbounds nuw i8, ptr %p, i64 %i
  %c = load i8, ptr %at, align 1
  switch i8 %c, label %exit [
    i8 32, label %latch
    i8 13, label %latch
    i8 10, label %latch
    i8 9, label %latch
  ]

latch:
  %next = add nuw i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop

exit:
  %r = phi i64 [ 0, %entry ], [ %n, %latch ], [ %i, %loop ]
  ret i64 %r
}

; The same set at an offset that does not fit a word from zero: the low
; bound is subtracted first.
define i1 @in_set_high(i8 %c) {
entry:
  switch i8 %c, label %no [
    i8 100, label %yes
    i8 109, label %yes
    i8 110, label %yes
    i8 104, label %yes
  ]
yes:
  ret i1 true
no:
  ret i1 false
}
