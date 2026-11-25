; A phi in an invoke's normal destination takes its value on the edge from
; the invoke's block. Strength reduction expands a phi's operand at the end
; of the incoming block, here in front of the invoke; a formula that reads
; the invoke's result must go behind it, on the normal edge
; (test_rewrite_behind_an_invoke_whose_result_it_reads in
; test/unit/test_strength_reduction.py).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @produce(i32)
declare i32 @personality(...)

define i32 @f(i32 %x) personality ptr @personality {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%next, %join]
  %value = invoke i32 @produce(i32 %x) to label %join unwind label %unwind
join:
  %result = phi i32 [%value, %loop]
  %next = add i8 %i, 1
  %again = icmp ult i8 %next, 2
  br i1 %again, label %loop, label %exit
unwind:
  %exception = landingpad {ptr, i32} cleanup
  resume {ptr, i32} %exception
exit:
  ret i32 %result
}
