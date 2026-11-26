; The chain's source %i may be poison where its increment %next_i = %i + 4
; wraps (nsw), which its description {0,+,4} is not. But the values the
; links replace, %b = %i + 1 and %c = %i + 2, are poison wherever %i is, so
; links computed from %i add no poison and the chain is generated
; (test_chain_whose_links_read_its_source_is_generated in
; test/unit/test_strength_reduction.py; lsr_chain_poison.ll has the case
; that must decline).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@zero = global i32 0
@one = global i32 0
@two = global i32 0

define void @f(i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next_i, %loop]
  %k = phi i32 [0, %entry], [%next_k, %loop]
  %b = add nsw i32 %i, 1
  %c = add nsw i32 %i, 2
  store i32 %i, ptr @zero
  store i32 %b, ptr @one
  store i32 %c, ptr @two
  %next_i = add nsw i32 %i, 4
  %next_k = add i32 %k, 1
  %again = icmp ult i32 %next_k, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
