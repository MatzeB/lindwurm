; For latch_above_header_asm.mi: a byte search whose switch becomes a range
; test and a bit test. A byte inside the range runs the bit test, and the
; latch then goes back to the header. Linking the latch's rare exit first
; would leave the latch falling out of the loop and the header falling into
; the latch, so that a byte inside the range took three branches. The
; latch keeps its slot for the back edge and goes above the header, which
; falls into the bit test, as llc lays it out (doc/block_layout.md, "The
; algorithm").
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i64 @find_first_of8(ptr %begin, ptr %end) {
entry:
  %empty = icmp eq ptr %begin, %end
  br i1 %empty, label %none, label %loop

loop:
  %p = phi ptr [ %begin, %entry ], [ %next, %latch ]
  %c = load i8, ptr %p, align 1
  switch i8 %c, label %latch [
    i8 48, label %found
    i8 49, label %found
    i8 50, label %found
    i8 51, label %found
    i8 52, label %found
    i8 53, label %found
    i8 54, label %found
    i8 98, label %found
  ]

latch:
  %next = getelementptr inbounds nuw i8, ptr %p, i64 1
  %done = icmp eq ptr %next, %end
  br i1 %done, label %none, label %loop

found:
  %bi = ptrtoint ptr %begin to i64
  %pi = ptrtoint ptr %p to i64
  %d = sub i64 %pi, %bi
  ret i64 %d

none:
  ret i64 -1
}
