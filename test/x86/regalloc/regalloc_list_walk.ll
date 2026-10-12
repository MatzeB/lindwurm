; A list walk carries the previous and the current node. The next node
; cannot take the current node's register, which is still to be copied
; into the previous node's: defining it in the previous node's register
; instead makes the back edge a swap of three moves rather than two.
target triple = "x86_64-unknown-linux-gnu"

define ptr @list_walk(ptr %head, ptr %sentinel, i32 %key) {
entry:
  br label %loop

loop:
  %prev = phi ptr [ %sentinel, %entry ], [ %cur, %latch ]
  %cur = phi ptr [ %head, %entry ], [ %next, %latch ]
  %v = load i32, ptr %prev
  %found = icmp eq i32 %v, %key
  br i1 %found, label %exit, label %latch

latch:
  %nextp = getelementptr i8, ptr %cur, i64 8
  %next = load ptr, ptr %nextp
  %done = icmp eq ptr %next, %sentinel
  br i1 %done, label %exit, label %loop

exit:
  %r = phi ptr [ %prev, %loop ], [ %cur, %latch ]
  ret ptr %r
}
