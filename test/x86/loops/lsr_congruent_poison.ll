; %a and %b are both described as {-1,+,1}: %a starts at (%x - %x) - 1,
; which is -1 wherever it is not poison, and poison where %x is. %b starts
; at -1. Strength reduction must not hand %a to the call that read %b,
; neither by reusing the first matching phi for the register (LLVM 23 does)
; nor by keeping %a when it merges congruent phis: it keeps %b.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @use(i64 noundef)

define void @poison_start(i64 %x, i64 %n) {
entry:
  %zero = sub i64 %x, %x
  %minus = sub i64 %zero, 1
  br label %loop
loop:
  %a = phi i64 [%minus, %entry], [%a.next, %loop]
  %b = phi i64 [-1, %entry], [%b.next, %loop]
  call void @use(i64 noundef %b)
  %a.next = add i64 %a, 1
  %b.next = add i64 %b, 1
  %stop = icmp eq i64 %a.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}

; The same pair in a loop around the reduced one: the merge of the outer
; loop's congruent phis keeps %b too.
define void @outer_poison_start(i64 %x, i64 %n, i64 %m) {
entry:
  %zero = sub i64 %x, %x
  %minus = sub i64 %zero, 1
  br label %outer
outer:
  %a = phi i64 [%minus, %entry], [%a.next, %latch]
  %b = phi i64 [-1, %entry], [%b.next, %latch]
  call void @use(i64 noundef %b)
  br label %inner
inner:
  %i = phi i64 [0, %outer], [%i.next, %inner]
  call void @use(i64 noundef %i)
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %m
  br i1 %done, label %latch, label %inner
latch:
  %a.next = add i64 %a, 1
  %b.next = add i64 %b, 1
  %stop = icmp eq i64 %a.next, %n
  br i1 %stop, label %exit, label %outer
exit:
  ret void
}
