; %head = mul nsw i32 %i, 2 wraps in the first iteration, so it is poison
; there; its only user freezes it. It is described as {-2,+,2}, as %j is,
; and heads the chain of %b = %j + 4 and %c = %j + 8. Links computed from
; the program's %head as head + 4 and + 4 would store poison where the
; program stored 2 and 6 (test_chain_from_a_flagged_head_keeps_its_links
; in test/unit/test_strength_reduction.py). The full pass links from the
; expansion of the head's operand instead, which has no flags.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@one = global i32 0
@two = global i32 0
@ignored = global i32 0

define void @f(i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [2147483647, %entry], [%next_i, %loop]
  %j = phi i32 [-2, %entry], [%next_j, %loop]
  %k = phi i32 [0, %entry], [%next_k, %loop]
  %head = mul nsw i32 %i, 2
  %frozen = freeze i32 %head
  %zero = and i32 %frozen, 0
  store i32 %zero, ptr @ignored
  %b = add i32 %j, 4
  %c = add i32 %j, 8
  store i32 %b, ptr @one
  store i32 %c, ptr @two
  %next_i = add i32 %i, 1
  %next_j = add i32 %j, 2
  %next_k = add i32 %k, 1
  %again = icmp ult i32 %next_k, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
