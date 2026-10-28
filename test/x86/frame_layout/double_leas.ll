target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
define i64 @double_candidates(i64 %v, i64 %mask) {
entry:
  %double = shl i64 %v, 1
  %a = add i64 %double, 2
  %b = add i64 %double, 1
  %zero = icmp eq i64 %mask, 0
  %chosen = select i1 %zero, i64 %b, i64 %a
  ret i64 %chosen
}
