target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
declare i64 @fast(i64)
declare i64 @slow(i64)
define i64 @tail_without_frame(i1 %condition, i64 %value) {
entry:
  br i1 %condition, label %tail, label %body
tail:
  %a = tail call i64 @fast(i64 %value)
  ret i64 %a
body:
  %b = call i64 @slow(i64 %value)
  %result = add i64 %b, 1
  ret i64 %result
}
