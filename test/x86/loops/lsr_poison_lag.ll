; %t takes %x on entry and then %q, one iteration late: modulo 2^64 it is
; {%x,+,-%x}, as SCEV shifts such a phi. In the second iteration it reads
; %q's start 0, defined where %x is poison, while x - x stays poison. The
; analysis keeps such a phi opaque unless the poison inputs of its start
; are among those of the other recurrence's start, so @poison_lag returns
; %t and @nested_poison_lag %late as they are. A step of an enclosing
; recurrence does not count: it is 0 in the outer loop's first iteration.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @poison_lag(i64 %x) {
entry:
  br label %loop
loop:
  %q = phi i64 [0, %entry], [%q.next, %loop]
  %t = phi i64 [%x, %entry], [%q, %loop]
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %q.next = sub i64 %q, %x
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, 2
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %t
}

define i64 @nested_poison_lag(i64 %x, i1 %again) {
entry:
  br label %outer
outer:
  %outer.q = phi i64 [0, %entry], [%outer.next, %latch]
  %initial = add i64 %outer.q, %x
  br label %inner
inner:
  %current = phi i64 [%outer.q, %outer], [%current.next, %inner]
  %late = phi i64 [%initial, %outer], [%current, %inner]
  %i = phi i8 [0, %outer], [%i.next, %inner]
  %current.next = sub i64 %current, %x
  %i.next = add i8 %i, 1
  %done = icmp eq i8 %i.next, 2
  br i1 %done, label %latch, label %inner
latch:
  %outer.next = sub i64 %outer.q, %x
  br i1 %again, label %outer, label %exit
exit:
  ret i64 %late
}
