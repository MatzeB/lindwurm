; Two nodes of a list add a weight where their key matches, which the
; profile says it all but never does: each addition goes behind a branch
; instead of feeding a conditional move through integer registers.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define float @weigh(ptr %first, ptr %second, i64 %key, float %sum, float %weight) {
  %value1 = load i64, ptr %first, align 8
  %hit1 = icmp eq i64 %value1, %key
  %added1 = fadd float %sum, %weight
  %sum1 = select i1 %hit1, float %added1, float %sum, !prof !0
  %value2 = load i64, ptr %second, align 8
  %hit2 = icmp eq i64 %value2, %key
  %added2 = fadd float %sum1, %weight
  %sum2 = select i1 %hit2, float %added2, float %sum1, !prof !0
  ret float %sum2
}

; The same choice between two integers, neither computed for it.
define i64 @pick(i64 %key, i64 %a, i64 %b) {
  %hit = icmp eq i64 %key, 7
  %chosen = select i1 %hit, i64 %a, i64 %b, !prof !0
  ret i64 %chosen
}

!0 = !{!"branch_weights", i32 1, i32 2000}
