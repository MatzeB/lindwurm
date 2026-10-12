; A loop counts in a register and hands the count to a call afterwards,
; where it also survives the call. The count's loop register is only
; clobbered after the loop: it must not be copied into a callee-saved
; register and back on every iteration for that.
target triple = "x86_64-unknown-linux-gnu"

declare void @report(i64)

define i64 @loop_count_call(ptr %p, i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %count = phi i64 [ 0, %entry ], [ %count.next, %loop ]
  %pa = getelementptr i64, ptr %p, i64 %i
  %a = load i64, ptr %pa
  %small = icmp slt i64 %a, 100
  %one = zext i1 %small to i64
  %count.next = add i64 %count, %one
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  call void @report(i64 %count.next)
  ret i64 %count.next
}
