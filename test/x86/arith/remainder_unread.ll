; A remainder by -1 is 0, so the comparison of it folds, but the division
; stays for its state with no bit of its result read: selection keeps
; the divisor rather than narrowing it to no bits (remainder_unread_asm.mi).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i1 @unread(ptr %p) {
  %v = load i64, ptr %p
  %r = srem i64 %v, -1
  %ok = icmp eq i64 %r, 0
  ret i1 %ok
}
