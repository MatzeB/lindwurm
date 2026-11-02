; A loop phi must retain its stack home across a call preceding every use.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare i32 @overwrite(ptr)
define void @call_loop(ptr %source, ptr %out, i64 %count) #0 {
entry:
  %initial = load <8 x i32>, ptr %source, align 1
  %empty = icmp eq i64 %count, 0
  br i1 %empty, label %exit, label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %change], [%next, %keep]
  %v = phi <8 x i32> [%initial, %entry], [%adjusted, %change], [%v, %keep]
  %flag = call i32 @overwrite(ptr %source)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  %update = icmp ne i32 %flag, 0
  br i1 %update, label %change, label %keep, !prof !0
change:
  %adjusted = add <8 x i32> %v, <i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3, i32 3>
  %p = getelementptr <8 x i32>, ptr %out, i64 %i
  store <8 x i32> %adjusted, ptr %p, align 1
  br i1 %done, label %exit, label %loop
keep:
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
attributes #0 = { "target-cpu"="znver4" }

!0 = !{!"branch_weights", i32 2, i32 3}
